program Pe2Efi;

{$APPTYPE CONSOLE}

uses
  Winapi.Windows,
  System.SysUtils,
  System.Classes;

const
  IMAGE_SUBSYSTEM_EFI_APPLICATION = 10;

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

procedure ConvertExeToEfi(const InputExe, OutputEfi: string);
var
  Stream: TMemoryStream;
  Base: PByte;
  DosHeader: PImageDosHeader;
  NtHeaders: PImageNtHeaders64;
  ExportDirData: TImageDataDirectory;
  ExportOffset: DWORD;
  ExportDir: PImageExportDirectory;
  Names: PDWORD;
  Ordinals: PWORD;
  Functions: PDWORD;
  I: DWORD;
  FuncName: PAnsiChar;
  EntryRva: DWORD;
begin
  Stream := TMemoryStream.Create;
  try
    Stream.LoadFromFile(InputExe);
    Base := Stream.Memory;

    // 1. DOSヘッダ検証
    DosHeader := PImageDosHeader(Base);
    if DosHeader^.e_magic <> IMAGE_DOS_SIGNATURE then
      raise Exception.Create('Invalid DOS signature');

    // 2. PE32+ (64bit) ヘッダ検証
    NtHeaders := PImageNtHeaders64(Base + DosHeader^._lfanew);
    if NtHeaders^.Signature <> IMAGE_NT_SIGNATURE then
      raise Exception.Create('Invalid PE signature');
    if NtHeaders^.OptionalHeader.Magic <> IMAGE_NT_OPTIONAL_HDR64_MAGIC then
      raise Exception.Create('64-bit PE32+ executable is required');

    // 3. エクスポートテーブルから "EfiMain" のRVAを取得
    ExportDirData := NtHeaders^.OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_EXPORT];
    if ExportDirData.VirtualAddress = 0 then
      raise Exception.Create('Export directory not found (EfiMain must be exported)');

    ExportOffset := RvaToFileOffset(ExportDirData.VirtualAddress, NtHeaders);
    ExportDir := PImageExportDirectory(Base + ExportOffset);

    Names := PDWORD(Base + RvaToFileOffset(ExportDir^.AddressOfNames, NtHeaders));
    Ordinals := PWORD(Base + RvaToFileOffset(ExportDir^.AddressOfNameOrdinals, NtHeaders));
    Functions := PDWORD(Base + RvaToFileOffset(ExportDir^.AddressOfFunctions, NtHeaders));

    EntryRva := 0;
    for I := 0 to ExportDir^.NumberOfNames - 1 do
    begin
      inc(Names,I);
      FuncName := PAnsiChar(Base + RvaToFileOffset(Names^, NtHeaders));
      if string(AnsiString(FuncName)) = 'EfiMain' then
      begin
        inc(Ordinals,I);
        inc(Functions,Ordinals^);
        EntryRva := Functions^;
        Break;
      end;
    end;

    if EntryRva = 0 then
      raise Exception.Create('EfiMain function not found in exports');

    // 4. SubsystemとEntryPointをUEFI仕様に書き換え
    NtHeaders^.OptionalHeader.Subsystem := IMAGE_SUBSYSTEM_EFI_APPLICATION;
    NtHeaders^.OptionalHeader.AddressOfEntryPoint := EntryRva;

    // エクスポートディレクトリ情報をクリア（純粋なUEFIアプリ化）
    NtHeaders^.OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_EXPORT].VirtualAddress := 0;
    NtHeaders^.OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_EXPORT].Size := 0;

    ForceDirectories(ExtractFileDir(ExpandFileName(OutputEfi)));
    Stream.SaveToFile(OutputEfi);
    Writeln(Format('Success: %s -> %s (EntryRVA: 0x%x)', [InputExe, OutputEfi, EntryRva]));
  finally
    Stream.Free;
  end;
end;

begin
  try
    if ParamCount < 2 then
    begin
      Writeln('Usage: Pe2Efi.exe <Input.exe> <Output.efi>');
      Halt(1);
    end;
    ConvertExeToEfi(ParamStr(1), ParamStr(2));
  except
    on E: Exception do
    begin
      Writeln('Error: ', E.Message);
      Halt(1);
    end;
  end;
end.
