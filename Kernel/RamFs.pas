unit RamFs;

interface

const
  MAX_FILES     = 16;
  MAX_NAME_LEN  = 23;   // ファイル名最大23文字 + #0
  MAX_FILE_SIZE = 4096; // 1ファイル最大4KB

type
  TRamFile = record
    Used: Boolean;
    Name: array[0..MAX_NAME_LEN] of AnsiChar;
    Data: array[0..MAX_FILE_SIZE - 1] of Byte;
    Size: Cardinal;
  end;

  TRamFileArray = array[0..MAX_FILES - 1] of TRamFile;
  PRamFileArray = ^TRamFileArray;

  TRamFs = record
    Files: PRamFileArray;
    AllocatedBytes: UInt64;

    function Init: Boolean;
    function Find(Name: PAnsiChar): Integer;
    function WriteText(Name, Content: PAnsiChar): Boolean;
    function Delete(Name: PAnsiChar): Boolean;
    function ReadPtr(Name: PAnsiChar; out Size: Cardinal): PAnsiChar;
  end;

var
  FS: TRamFs;

implementation

uses PhysMem;

function NameEqual(A, B: PAnsiChar): Boolean;
begin
  while (A^ <> #0) and (B^ <> #0) do
  begin
    if A^ <> B^ then
      Exit(False);
    Inc(A);
    Inc(B);
  end;
  Result := (A^ = #0) and (B^ = #0);
end;

procedure CopyName(Dst, Src: PAnsiChar);
var
  I: Integer;
begin
  I := 0;
  while (Src^ <> #0) and (I < MAX_NAME_LEN) do
  begin
    Dst[I] := Src^;
    Inc(Src);
    Inc(I);
  end;
  Dst[I] := #0;
end;

function TRamFs.Init: Boolean;
var
  NeededPages: UInt64;
  I: Integer;
begin
  AllocatedBytes := UInt64(SizeOf(TRamFileArray));
  NeededPages := (AllocatedBytes + PAGE_SIZE - 1) div PAGE_SIZE;

  Files := PRamFileArray(AllocPages(NeededPages));
  if Files = nil then
  begin
    AllocatedBytes := 0;
    Exit(False);
  end;

  for I := 0 to MAX_FILES - 1 do
  begin
    Files^[I].Used := False;
    Files^[I].Name[0] := #0;
    Files^[I].Size := 0;
  end;

  Result := True;
end;

function TRamFs.Find(Name: PAnsiChar): Integer;
var
  I: Integer;
begin
  if (Files = nil) or (Name = nil) then
    Exit(-1);

  for I := 0 to MAX_FILES - 1 do
    if Files^[I].Used and NameEqual(@Files^[I].Name[0], Name) then
      Exit(I);

  Result := -1;
end;

function TRamFs.WriteText(Name, Content: PAnsiChar): Boolean;
var
  Idx, I: Integer;
begin
  if (Files = nil) or (Name = nil) or (Name^ = #0) then
    Exit(False);

  Idx := Find(Name);
  if Idx < 0 then
  begin
    for I := 0 to MAX_FILES - 1 do
      if not Files^[I].Used then
      begin
        Idx := I;
        Break;
      end;
  end;

  if Idx < 0 then
    Exit(False);

  Files^[Idx].Used := True;
  CopyName(@Files^[Idx].Name[0], Name);

  I := 0;
  if Content <> nil then
  begin
    while (Content^ <> #0) and (I < MAX_FILE_SIZE - 1) do
    begin
      Files^[Idx].Data[I] := Byte(Content^);
      Inc(Content);
      Inc(I);
    end;
  end;
  Files^[Idx].Data[I] := 0;
  Files^[Idx].Size := Cardinal(I);
  Result := True;
end;

function TRamFs.Delete(Name: PAnsiChar): Boolean;
var
  Idx: Integer;
begin
  if Files = nil then
    Exit(False);

  Idx := Find(Name);
  if Idx < 0 then
    Exit(False);

  Files^[Idx].Used := False;
  Files^[Idx].Name[0] := #0;
  Files^[Idx].Size := 0;
  Result := True;
end;

function TRamFs.ReadPtr(Name: PAnsiChar; out Size: Cardinal): PAnsiChar;
var
  Idx: Integer;
begin
  Size := 0;
  if Files = nil then
    Exit(nil);

  Idx := Find(Name);
  if Idx < 0 then
    Exit(nil);

  Size := Files^[Idx].Size;
  Result := PAnsiChar(@Files^[Idx].Data[0]);
end;

end.

