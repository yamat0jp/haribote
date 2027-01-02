program Pe2Dmod;

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  System.Classes,
  Winapi.Windows,
  System.AnsiStrings,
  ModAbi in 'ModAbi.pas';

const
  IMAGE_NT_OPTIONAL_HDR64_MAGIC = $020B;
  IMAGE_DIRECTORY_ENTRY_EXPORT  = 0;

type
  PUInt16 = ^UInt16;

  TMyExportDirectory = packed record
    Characteristics: UInt32;
    TimeDateStamp: UInt32;
    MajorVersion: UInt16;
    MinorVersion: UInt16;
    Name: UInt32;
    Base: UInt32;
    NumberOfFunctions: UInt32;
    NumberOfNames: UInt32;
    AddressOfFunctions: UInt32;     // RVA
    AddressOfNames: UInt32;         // RVA
    AddressOfNameOrdinals: UInt32;  // RVA
  end;
  PMyExportDirectory = ^TMyExportDirectory;

  PMyOptionalHeader64 = ^TImageOptionalHeader64;

function FindExportRva(const ImageBuf: TBytes; ImageSize: UInt32;
  ExportDirRva, ExportDirSize: UInt32; const TargetName: AnsiString): UInt32;
var
  ExpDir: PMyExportDirectory;
  NamesBase, OrdinalsBase, FuncsBase: PByte;
  I: UInt32;
  NameRva: UInt32;
  FuncOrd: UInt16;
  FuncRva: UInt32;
  ExpName: PAnsiChar;
begin
  Result := 0;
  if (ExportDirRva = 0) or (ExportDirSize = 0) then
    raise Exception.Create('Export directory not found in PE64.');
  if ExportDirRva + SizeOf(TMyExportDirectory) > ImageSize then
    raise Exception.Create('Export directory is out of image bounds.');

  ExpDir := PMyExportDirectory(@ImageBuf[ExportDirRva]);
  if (ExpDir^.AddressOfNames = 0) or
     (ExpDir^.AddressOfNameOrdinals = 0) or
     (ExpDir^.AddressOfFunctions = 0) then
    raise Exception.Create('Invalid export table RVAs.');

  NamesBase    := @ImageBuf[ExpDir^.AddressOfNames];
  OrdinalsBase := @ImageBuf[ExpDir^.AddressOfNameOrdinals];
  FuncsBase    := @ImageBuf[ExpDir^.AddressOfFunctions];

  for I := 0 to ExpDir^.NumberOfNames - 1 do
  begin
    NameRva := PUInt32(NamesBase + I * SizeOf(UInt32))^;
    if NameRva >= ImageSize then
      Continue;

    ExpName := PAnsiChar(@ImageBuf[NameRva]);
    if System.AnsiStrings.StrComp(ExpName, PAnsiChar(TargetName)) = 0 then
    begin
      FuncOrd := PUInt16(OrdinalsBase + I * SizeOf(UInt16))^;
      if FuncOrd >= ExpDir^.NumberOfFunctions then
        raise Exception.Create('Export ordinal out of range.');

      FuncRva := PUInt32(FuncsBase + FuncOrd * SizeOf(UInt32))^;
      if FuncRva = 0 then
        raise Exception.Create('Export function RVA is zero.');

      // 転送エクスポート（Export Directory内を指すもの）を弾く
      if (FuncRva >= ExportDirRva) and (FuncRva < ExportDirRva + ExportDirSize) then
        raise Exception.Create('Forwarded export is not supported.');

      Result := FuncRva;
      Exit;
    end;
  end;
end;

procedure ConvertPe64ToDmod(const InDll, OutDmod: string; const ExportName: AnsiString);
var
  PeBuf, ImageBuf: TBytes;
  FS: TFileStream;
  DosHdr: PImageDosHeader;
  NtSig: PUInt32;
  FileHdr: PImageFileHeader;
  OptHdr: PMyOptionalHeader64;
  SecHdr: PImageSectionHeader;
  I: Integer;
  SizeOfImage: UInt32;
  CopySize: UInt32;
  RawOffset, RawSize, VirtAddr: UInt32;
  ExpDirRva, ExpDirSize: UInt32;
  EntryRva: UInt32;
  Hdr: TModHeader;
begin
  FS := TFileStream.Create(InDll, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(PeBuf, FS.Size);
    if FS.Size > 0 then
      FS.ReadBuffer(PeBuf[0], FS.Size);
  finally
    FS.Free;
  end;

  if Length(PeBuf) < SizeOf(TImageDosHeader) then
    raise Exception.Create('Input file is too small.');

  DosHdr := PImageDosHeader(@PeBuf[0]);
  if DosHdr^.e_magic <> IMAGE_DOS_SIGNATURE then
    raise Exception.CreateFmt('Not a DOS/PE file (magic=$%.4x).', [DosHdr^.e_magic]);

  if (DosHdr^._lfanew < 0) or (DosHdr^._lfanew + 4 + SizeOf(TImageFileHeader) > Length(PeBuf)) then
    raise Exception.Create('Invalid e_lfanew offset.');

  NtSig := PUInt32(@PeBuf[DosHdr^._lfanew]);
  if NtSig^ <> IMAGE_NT_SIGNATURE then
    raise Exception.CreateFmt('Invalid NT signature ($%.8x).', [NtSig^]);

  FileHdr := PImageFileHeader(@PeBuf[DosHdr^._lfanew + 4]);
  OptHdr  := PMyOptionalHeader64(@PeBuf[DosHdr^._lfanew + 4 + SizeOf(TImageFileHeader)]);

  if OptHdr^.Magic <> IMAGE_NT_OPTIONAL_HDR64_MAGIC then
    raise Exception.CreateFmt('Not a PE64 (PE32+) DLL (opt magic=$%.4x).', [OptHdr^.Magic]);

  SizeOfImage := OptHdr^.SizeOfImage;
  if SizeOfImage = 0 then
    raise Exception.Create('SizeOfImage is zero.');

  // フラット展開用バッファ（ゼロクリア）
  SetLength(ImageBuf, SizeOfImage);
  FillChar(ImageBuf[0], SizeOfImage, 0);

  // 各セクションを VirtualAddress の位置へコピー
  SecHdr := PImageSectionHeader(
    PByte(OptHdr) + FileHdr^.SizeOfOptionalHeader
  );

  Writeln(Format('Sections: %d, SizeOfImage: %d bytes', [FileHdr^.NumberOfSections, SizeOfImage]));
  for I := 0 to FileHdr^.NumberOfSections - 1 do
  begin
    VirtAddr  := SecHdr^.VirtualAddress;
    RawOffset := SecHdr^.PointerToRawData;
    RawSize   := SecHdr^.SizeOfRawData;

    if (RawSize > 0) and (RawOffset > 0) then
    begin
      if RawOffset >= UInt32(Length(PeBuf)) then
        raise Exception.CreateFmt('Section %d raw offset out of bounds.', [I]);

      CopySize := RawSize;
      if RawOffset + CopySize > UInt32(Length(PeBuf)) then
        CopySize := UInt32(Length(PeBuf)) - RawOffset;
      if VirtAddr + CopySize > SizeOfImage then
        CopySize := SizeOfImage - VirtAddr;

      Move(PeBuf[RawOffset], ImageBuf[VirtAddr], CopySize);
      Writeln(Format('  [%d] RVA=$%.8x Raw=$%.8x Size=%d', [I, VirtAddr, RawOffset, CopySize]));
    end;
    Inc(SecHdr);
  end;

  // Export Directory から ModMain の RVA を検索
  ExpDirRva  := OptHdr^.DataDirectory[IMAGE_DIRECTORY_ENTRY_EXPORT].VirtualAddress;
  ExpDirSize := OptHdr^.DataDirectory[IMAGE_DIRECTORY_ENTRY_EXPORT].Size;

  EntryRva := FindExportRva(ImageBuf, SizeOfImage, ExpDirRva, ExpDirSize, ExportName);
  if EntryRva = 0 then
    raise Exception.CreateFmt('Export "%s" not found.', [string(ExportName)]);

  // TModHeader を組み立て
  Hdr.Magic       := MOD_MAGIC;
  Hdr.Version     := 1;
  Hdr.Flags       := 0;
  Hdr.EntryOffset := UInt32(SizeOf(TModHeader)) + EntryRva;
  Hdr.ImageSize   := SizeOfImage;

  // .dmod 出力
  FS := TFileStream.Create(OutDmod, fmCreate);
  try
    FS.WriteBuffer(Hdr, SizeOf(TModHeader));
    FS.WriteBuffer(ImageBuf[0], SizeOfImage);
  finally
    FS.Free;
  end;

  Writeln(Format('Done: %s (EntryOffset=$%.8x, EntryRva=$%.8x, Total=%d bytes)',
    [OutDmod, Hdr.EntryOffset, EntryRva, SizeOf(TModHeader) + SizeOfImage]));
end;

var
  InFile, OutFile: string;
  ExportName: AnsiString;
begin
  try
    if ParamCount < 2 then
    begin
      Writeln('Usage: Pe2Dmod.exe <input.dll> <output.dmod> [ExportName]');
      Writeln('Example: Pe2Dmod.exe HelloMod.dll hello.dmod ModMain');
      Halt(1);
    end;

    InFile  := ParamStr(1);
    OutFile := ParamStr(2);
    if ParamCount >= 3 then
      ExportName := AnsiString(ParamStr(3))
    else
      ExportName := 'ModMain';

    ConvertPe64ToDmod(InFile, OutFile, ExportName);
  except
    on E: Exception do
    begin
      Writeln('Error: ', E.Message);
      Halt(1);
    end;
  end;
end.
