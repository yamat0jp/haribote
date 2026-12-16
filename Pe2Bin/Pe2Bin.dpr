program Pe2Bin;

{$APPTYPE CONSOLE}

uses
  Winapi.Windows,
  System.SysUtils,
  System.Classes;

type
  PInt32 = ^Int32;

function RvaToFileOffset(Rva: DWORD; NtHeaders: PImageNtHeaders64): DWORD;
var
  Section: PImageSectionHeader;
  I: Integer;
begin
  Section := PImageSectionHeader(NativeUInt(NtHeaders) + SizeOf(TImageNtHeaders64));
  for I := 0 to NtHeaders^.FileHeader.NumberOfSections - 1 do
  begin
    if (Rva >= Section^.VirtualAddress) and
       (Rva < Section^.VirtualAddress + Section^.Misc.VirtualSize) then
    begin
      Exit(Rva - Section^.VirtualAddress + Section^.PointerToRawData);
    end;
    Inc(Section);
  end;
  Result := 0;
end;

procedure ConvertExeToFlatBin(const InputExe, OutputBin: string);
const
  TRAMPOLINE_SIZE = 16; // 16バイトアライメント維持用の先頭ジャンプ領域
var
  InStream: TMemoryStream;
  Base: PByte;
  DosHeader: PImageDosHeader;
  NtHeaders: PImageNtHeaders64;
  ExportDirData: TImageDataDirectory;
  ExportDir: PImageExportDirectory;
  Names, Functions: PDWORD;
  Ordinals: PWORD;
  FuncName: PAnsiChar;
  EntryRva: DWORD;
  Section: PImageSectionHeader;
  I: Integer;
  MinRva, MaxRva, SecEnd, CopySize: DWORD;
  OutBuf: TBytes;
  TargetOffset: DWORD;
  RelJump: Int32;
begin
  InStream := TMemoryStream.Create;
  try
    InStream.LoadFromFile(InputExe);
    Base := InStream.Memory;

    DosHeader := PImageDosHeader(Base);
    if DosHeader^.e_magic <> IMAGE_DOS_SIGNATURE then
      raise Exception.Create('Invalid DOS signature');

    NtHeaders := PImageNtHeaders64(Base + DosHeader^._lfanew);
    if (NtHeaders^.Signature <> IMAGE_NT_SIGNATURE) or
       (NtHeaders^.OptionalHeader.Magic <> IMAGE_NT_OPTIONAL_HDR64_MAGIC) then
      raise Exception.Create('64-bit PE32+ executable is required');

    // 1. エクスポートテーブルから "KernelMain" の RVA を検索
    ExportDirData := NtHeaders^.OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_EXPORT];
    if ExportDirData.VirtualAddress = 0 then
      raise Exception.Create('Export directory not found (KernelMain must be exported)');

    ExportDir := PImageExportDirectory(Base + RvaToFileOffset(ExportDirData.VirtualAddress, NtHeaders));
    Names := PDWORD(Base + RvaToFileOffset(ExportDir^.AddressOfNames, NtHeaders));
    Ordinals := PWORD(Base + RvaToFileOffset(ExportDir^.AddressOfNameOrdinals, NtHeaders));
    Functions := PDWORD(Base + RvaToFileOffset(ExportDir^.AddressOfFunctions, NtHeaders));

    EntryRva := 0;
    for I := 0 to ExportDir^.NumberOfNames - 1 do
    begin
      inc(Names,I);
      FuncName := PAnsiChar(Base + RvaToFileOffset(Names^, NtHeaders));
      if string(AnsiString(FuncName)) = 'KernelMain' then
      begin
        inc(Ordinals,I);
        inc(Functions,Ordinals^);
        EntryRva := Functions^;
        Break;
      end;
    end;

    if EntryRva = 0 then
      raise Exception.Create('KernelMain not found in exports');

    // 2. 全セクションの仮想アドレス範囲（MinRva ～ MaxRva）を算出
    Section := PImageSectionHeader(NativeUInt(NtHeaders) + SizeOf(TImageNtHeaders64));
    MinRva := $FFFFFFFF;
    MaxRva := 0;

    for I := 0 to NtHeaders^.FileHeader.NumberOfSections - 1 do
    begin
      // 再配置情報(.reloc)やリソース(.rsrc)はカーネル本体に不要なため除外
      if (AnsiString(PAnsiChar(@Section^.Name[0])) <> '.reloc') and
         (AnsiString(PAnsiChar(@Section^.Name[0])) <> '.rsrc') then
      begin
        if Section^.VirtualAddress < MinRva then
          MinRva := Section^.VirtualAddress;

        if Section^.Misc.VirtualSize > Section^.SizeOfRawData then
          SecEnd := Section^.VirtualAddress + Section^.Misc.VirtualSize
        else
          SecEnd := Section^.VirtualAddress + Section^.SizeOfRawData;

        if SecEnd > MaxRva then
          MaxRva := SecEnd;
      end;
      Inc(Section);
    end;

    if (MinRva = $FFFFFFFF) or (MaxRva <= MinRva) then
      raise Exception.Create('No valid code/data sections found');

    // 3. 出力バッファを確保（0クリアにより .bss 領域も自動初期化）
    SetLength(OutBuf, TRAMPOLINE_SIZE + (MaxRva - MinRva));
    FillChar(OutBuf[0], Length(OutBuf), 0);

    // 4. 各セクションを仮想アドレスの相対位置どおりにコピー（RIP相対参照を維持）
    Section := PImageSectionHeader(NativeUInt(NtHeaders) + SizeOf(TImageNtHeaders64));
    for I := 0 to NtHeaders^.FileHeader.NumberOfSections - 1 do
    begin
      if (AnsiString(PAnsiChar(@Section^.Name[0])) <> '.reloc') and
         (AnsiString(PAnsiChar(@Section^.Name[0])) <> '.rsrc') then
      begin
        if (Section^.SizeOfRawData > 0) and (Section^.PointerToRawData > 0) then
        begin
          CopySize := Section^.SizeOfRawData;
          if (Section^.Misc.VirtualSize > 0) and (Section^.Misc.VirtualSize < CopySize) then
            CopySize := Section^.Misc.VirtualSize;

          Move((Base + Section^.PointerToRawData)^,
               OutBuf[TRAMPOLINE_SIZE + (Section^.VirtualAddress - MinRva)],
               CopySize);
        end;
      end;
      Inc(Section);
    end;

    // 5. 先頭(オフセット0)に x86-64 "JMP rel32" (E9 xx xx xx xx) を配置
    TargetOffset := TRAMPOLINE_SIZE + (EntryRva - MinRva);
    RelJump := Int32(TargetOffset) - 5; // JMP命令自体が5バイトのため -5

    OutBuf[0] := $E9;
    PInt32(@OutBuf[1])^ := RelJump;
    // 残りのトランプオリン領域(5..15)は NOP ($90) で埋める
    for I := 5 to TRAMPOLINE_SIZE - 1 do
      OutBuf[I] := $90;

    ForceDirectories(ExtractFileDir(ExpandFileName(OutputBin)));
    with TFileStream.Create(OutputBin, fmCreate) do
    try
      WriteBuffer(OutBuf[0], Length(OutBuf));
    finally
      Free;
    end;

    Writeln(Format('Success: %s -> %s (Size: %d bytes, JumpOffset: +0x%x)',
      [InputExe, OutputBin, Length(OutBuf), TargetOffset]));
  finally
    InStream.Free;
  end;
end;

begin
  try
    if ParamCount < 2 then
    begin
      Writeln('Usage: Pe2Bin.exe <Kernel.exe> <KERNEL.BIN>');
      Halt(1);
    end;
    ConvertExeToFlatBin(ParamStr(1), ParamStr(2));
  except
    on E: Exception do
    begin
      Writeln('Error: ', E.Message);
      Halt(1);
    end;
  end;
end.

