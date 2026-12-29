unit RamFs;

interface

const
  MAX_FILES       = 64;   // メタデータが軽くなったので増やせる
  MAX_NAME_LEN    = 23;
  MAX_FILE_PAGES  = 64;   // 1ファイル最大 64 * 4KB = 256KB（配列サイズは 512バイト）

type
  PFreePage = ^TFreePage;
  TFreePage = record
    Next: PFreePage; // 空きページの先頭にだけ置く「次へのポインタ」
  end;

  PPagePtr = Pointer;

  TRamFile = record
    Used: Boolean;
    Name: array[0..MAX_NAME_LEN] of AnsiChar;
    Size: Cardinal;                                 // 実際のデータ長（バイト）
    PageCount: Cardinal;                            // 確保済みページ数
    Pages: array[0..MAX_FILE_PAGES - 1] of PPagePtr; // 各4KBデータページへのポインタ
  end;

  TRamFileArray = array[0..MAX_FILES - 1] of TRamFile;
  PRamFileArray = ^TRamFileArray;

  TRamFs = record
    Files: PRamFileArray;
    AllocatedBytes: UInt64;
    class var FreeListHead: PFreePage;  // 空きページリストの先頭
    class var FreePageCount: Cardinal;  // 再利用待ちのページ数（統計用）

    function Init: Boolean;
    function Find(Name: PAnsiChar): Integer;
    function WriteText(Name, Content: PAnsiChar): Boolean;
    function Delete(Name: PAnsiChar): Boolean;
    function ReadPtr(Name: PAnsiChar; out Size: Cardinal): PAnsiChar;
    class function EnsurePages(var F: TRamFile; TargetPages: Cardinal):Boolean; static;
    class procedure ReleaseAllPages(var F: TRamFile); static;
    class function CopyToFile(var F: TRamFile; Offset: Cardinal; Src: PByte;
      Len: Cardinal): Boolean; static;
  private
    function AllocDataPage: Pointer;
    class procedure FreeDataPage(P: Pointer); static;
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

function TRamFs.AllocDataPage: Pointer;
var
  Node: PFreePage;
begin
  // 1. まずフリーリストに空きがあれば再利用する
  if FreeListHead <> nil then
  begin
    Node := FreeListHead;
    FreeListHead := Node^.Next;
    Dec(FreePageCount);

    // 前のファイルの残りデータが見えないようゼロクリア（任意だが安全）
    FillChar(Node^, PAGE_SIZE, 0);
    Exit(Pointer(Node));
  end;

  // 2. 空きがなければ PhysMem から新規に1ページ確保する
  Result := AllocDataPage;
  if Result <> nil then
  begin
    AllocatedBytes := AllocatedBytes + PAGE_SIZE;
    FillChar(Result^, PAGE_SIZE, 0);
  end;
end;

class procedure TRamFs.FreeDataPage(P: Pointer);
var
  Node: PFreePage;
begin
  if P = nil then
    Exit;

  // ページの先頭に現在の先頭ポインタを書き込み、リストの先頭に積む（LIFO）
  Node := PFreePage(P);
  Node^.Next := FreeListHead;
  FreeListHead := Node;
  Inc(FreePageCount);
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

class function TRamFs.EnsurePages(var F: TRamFile; TargetPages: Cardinal): Boolean;
var
  P: Pointer;
begin
  if TargetPages > MAX_FILE_PAGES then
    Exit(False);

  while F.PageCount < TargetPages do
  begin
    P := AllocPages(1);
    if P = nil then
      Exit(False);

    F.Pages[F.PageCount] := P;
    Inc(F.PageCount);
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
    while (Content^ <> #0) and (I < MAX_FILES - 1) do
    begin
      Files^[Idx].Pages[I] := Pointer(Content^);
      Inc(Content);
      Inc(I);
    end;
  end;
  Files^[Idx].Pages[I] := nil;
  Files^[Idx].Size := Cardinal(I);
  Result := True;
end;

class function TRamFs.CopyToFile(var F: TRamFile; Offset: Cardinal; Src: PByte; Len: Cardinal): Boolean;
var
  Remaining, PageIdx, PageOff, Chunk: Cardinal;
  NeededPages: Cardinal;
  Dst: PByte;
begin
  if (Src = nil) and (Len > 0) then
    Exit(False);
  if Len = 0 then
    Exit(True);

  // 必要なページ数を計算（オーバーフロー防止のため64bit推奨）
  NeededPages := (UInt64(Offset) + UInt64(Len) + PAGE_SIZE - 1) div PAGE_SIZE;
  if not EnsurePages(F, NeededPages) then
    Exit(False);

  Remaining := Len;
  while Remaining > 0 do
  begin
    PageIdx := Offset div PAGE_SIZE;
    PageOff := Offset mod PAGE_SIZE;
    Chunk := PAGE_SIZE - PageOff;
    if Chunk > Remaining then
      Chunk := Remaining;

    Dst := PByte(F.Pages[PageIdx]) + PageOff;
    Move(Src^, Dst^, Chunk); // 独自memcpyに置き換えてOK

    Inc(Src, Chunk);
    Inc(Offset, Chunk);
    Dec(Remaining, Chunk);
  end;

  if Offset > F.Size then
    F.Size := Offset;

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
  Result := PAnsiChar(@Files^[Idx].Pages[0]);
end;

class procedure TRamFs.ReleaseAllPages(var F: TRamFile);
var
  I: Cardinal;
begin
  for I := 0 to F.PageCount - 1 do
  begin
    if F.Pages[I] <> nil then
    begin
      FreeDataPage(F.Pages[I]);
      F.Pages[I] := nil;
    end;
  end;
  F.PageCount := 0;
  F.Size := 0;
end;

end.

