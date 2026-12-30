unit RamFs;

interface

uses PhysMem;

const
  MAX_FILES     = 64;
  MAX_NAME_LEN  = 23;
  PTRS_PER_PAGE = PAGE_SIZE div SizeOf(Pointer); // 64bit環境では 512
  DIRECT_PAGES  = 12;                            // 直接参照: 12 * 4KB = 48KB
  INDIRECT1_CAP = UInt64(PTRS_PER_PAGE);         // 1段間接: 512 * 4KB = 2MB
  INDIRECT2_CAP = UInt64(PTRS_PER_PAGE) * UInt64(PTRS_PER_PAGE); // 2段間接: 512^2 * 4KB = 1GB
  MAX_FILE_PAGES: UInt64 = DIRECT_PAGES + INDIRECT1_CAP + INDIRECT2_CAP;

type
  PFreePage = ^TFreePage;
  TFreePage = record
    Next: PFreePage; // 空きページの先頭に置く次へのポインタ
  end;

  PPagePtrArray = ^TPagePtrArray;
  TPagePtrArray = array[0..PTRS_PER_PAGE - 1] of Pointer;

  TRamFile = record
    Used: Boolean;
    Name: array[0..MAX_NAME_LEN] of AnsiChar;
    Size: UInt64;          // 実際のデータ長（バイト）
    PageCount: Cardinal;   // 確保済みデータページ数（インデックスページは含まない）

    Direct: array[0..DIRECT_PAGES - 1] of Pointer; // 最大 48KB
    Indirect1: PPagePtrArray;                      // +2MB
    Indirect2: PPagePtrArray;                      // +1GB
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
    function GetDataPage(var F: TRamFile; PageIdx: UInt64;
      CreateIfMissing: Boolean): Pointer;
    function CopyToFile(var F: TRamFile; Offset: UInt64; Src: PByte;
      Len: Cardinal): Boolean;
    class function LookupDataPage(const F: TRamFile; PageIdx: UInt64): Pointer; static;
    class function CopyFromFile(const F: TRamFile; Offset: UInt64; Dst: PByte;
      Len: Cardinal; out BytesRead: Cardinal): Boolean; static;
    class procedure ReleaseAllPages(var F: TRamFile); static;
  private
    function AllocDataPage: Pointer;
    class procedure FreeDataPage(P: Pointer); static;
    class procedure FreeIndirectTable(Table: PPagePtrArray; Level: Integer); static;
  end;

var
  FS: TRamFs;

implementation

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

function StrLenA(S: PAnsiChar): Cardinal;
var
  P: PAnsiChar;
begin
  Result := 0;
  if S = nil then
    Exit;

  P := S;
  while P^ <> #0 do
  begin
    Inc(P);
    Inc(Result);
  end;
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
  // 1. フリーリストに空きがあれば再利用する
  if FreeListHead <> nil then
  begin
    Node := FreeListHead;
    FreeListHead := Node^.Next;
    Dec(FreePageCount);

    // インデックスページとしても使うためゼロクリア必須
    FillChar(Node^, PAGE_SIZE, 0);
    Exit(Pointer(Node));
  end;

  // 2. 空きがなければ PhysMem から新規に1ページ確保する
  Result := AllocPages(1);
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

  Node := PFreePage(P);
  Node^.Next := FreeListHead;
  FreeListHead := Node;
  Inc(FreePageCount);
end;

// Level = 0: エントリはデータページ（直接解放）
// Level >= 1: エントリは下位インダイレクトテーブル（再帰解放）
class procedure TRamFs.FreeIndirectTable(Table: PPagePtrArray; Level: Integer);
var
  I: Cardinal;
begin
  if Table = nil then
    Exit;

  for I := 0 to PTRS_PER_PAGE - 1 do
  begin
    if Table^[I] <> nil then
    begin
      if Level <= 0 then
        FreeDataPage(Table^[I])
      else
        FreeIndirectTable(PPagePtrArray(Table^[I]), Level - 1);

      Table^[I] := nil;
    end;
  end;

  // インデックスページ自身もフリーリストへ返却
  FreeDataPage(Pointer(Table));
end;

function TRamFs.Init: Boolean;
var
  NeededPages: UInt64;
begin
  FreeListHead := nil;
  FreePageCount := 0;

  NeededPages := (UInt64(SizeOf(TRamFileArray)) + PAGE_SIZE - 1) div PAGE_SIZE;
  AllocatedBytes := NeededPages * PAGE_SIZE;

  Files := PRamFileArray(AllocPages(NeededPages));
  if Files = nil then
  begin
    AllocatedBytes := 0;
    Exit(False);
  end;

  // Used, Name, Size, PageCount, Direct, Indirect1, Indirect2 をまとめてゼロ初期化
  FillChar(Files^, AllocatedBytes, 0);
  Result := True;
end;

class function TRamFs.LookupDataPage(const F: TRamFile; PageIdx: UInt64): Pointer;
var
  Idx1, Idx2: Cardinal;
  Table: PPagePtrArray;
begin
  // 1. 直接ページ
  if PageIdx < DIRECT_PAGES then
    Exit(F.Direct[PageIdx]);
  Dec(PageIdx, DIRECT_PAGES);

  // 2. 1段間接ページ
  if PageIdx < INDIRECT1_CAP then
  begin
    if F.Indirect1 = nil then
      Exit(nil);
    Exit(F.Indirect1^[PageIdx]);
  end;
  Dec(PageIdx, INDIRECT1_CAP);

  // 3. 2段間接ページ
  if PageIdx < INDIRECT2_CAP then
  begin
    if F.Indirect2 = nil then
      Exit(nil);

    Idx1 := Cardinal(PageIdx div PTRS_PER_PAGE);
    Idx2 := Cardinal(PageIdx mod PTRS_PER_PAGE);
    Table := PPagePtrArray(F.Indirect2^[Idx1]);
    if Table = nil then
      Exit(nil);

    Exit(Table^[Idx2]);
  end;

  Result := nil;
end;

function TRamFs.GetDataPage(var F: TRamFile; PageIdx: UInt64;
  CreateIfMissing: Boolean): Pointer;
var
  Idx1, Idx2: Cardinal;
  Table: PPagePtrArray;
  P: Pointer;
begin
  // 1. 直接ページ (0 .. 11)
  if PageIdx < DIRECT_PAGES then
  begin
    if (F.Direct[PageIdx] = nil) and CreateIfMissing then
    begin
      P := AllocDataPage;
      if P = nil then
        Exit(nil);
      F.Direct[PageIdx] := P;
      Inc(F.PageCount);
    end;
    Exit(F.Direct[PageIdx]);
  end;
  Dec(PageIdx, DIRECT_PAGES);

  // 2. 1段間接 (0 .. PTRS_PER_PAGE - 1)
  if PageIdx < INDIRECT1_CAP then
  begin
    if F.Indirect1 = nil then
    begin
      if not CreateIfMissing then
        Exit(nil);
      F.Indirect1 := PPagePtrArray(AllocDataPage);
      if F.Indirect1 = nil then
        Exit(nil);
    end;

    if (F.Indirect1^[PageIdx] = nil) and CreateIfMissing then
    begin
      P := AllocDataPage;
      if P = nil then
        Exit(nil);
      F.Indirect1^[PageIdx] := P;
      Inc(F.PageCount);
    end;
    Exit(F.Indirect1^[PageIdx]);
  end;
  Dec(PageIdx, INDIRECT1_CAP);

  // 3. 2段間接 (0 .. PTRS_PER_PAGE^2 - 1)
  if PageIdx < INDIRECT2_CAP then
  begin
    if F.Indirect2 = nil then
    begin
      if not CreateIfMissing then
        Exit(nil);
      F.Indirect2 := PPagePtrArray(AllocDataPage);
      if F.Indirect2 = nil then
        Exit(nil);
    end;

    Idx1 := Cardinal(PageIdx div PTRS_PER_PAGE);
    Idx2 := Cardinal(PageIdx mod PTRS_PER_PAGE);

    if F.Indirect2^[Idx1] = nil then
    begin
      if not CreateIfMissing then
        Exit(nil);
      F.Indirect2^[Idx1] := AllocDataPage;
      if F.Indirect2^[Idx1] = nil then
        Exit(nil);
    end;

    Table := PPagePtrArray(F.Indirect2^[Idx1]);
    if (Table^[Idx2] = nil) and CreateIfMissing then
    begin
      P := AllocDataPage;
      if P = nil then
        Exit(nil);
      Table^[Idx2] := P;
      Inc(F.PageCount);
    end;
    Exit(Table^[Idx2]);
  end;

  Result := nil;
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
  Len: Cardinal;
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

  if Files^[Idx].Used then
    ReleaseAllPages(Files^[Idx]);

  Files^[Idx].Used := True;
  CopyName(@Files^[Idx].Name[0], Name);

  if Content = nil then
    Exit(True);

  Len := StrLenA(Content);
  if Len = 0 then
    Exit(True);

  if not CopyToFile(Files^[Idx], 0, PByte(Content), Len) then
  begin
    ReleaseAllPages(Files^[Idx]);
    Files^[Idx].Used := False;
    Files^[Idx].Name[0] := #0;
    Exit(False);
  end;

  Result := True;
end;

function TRamFs.CopyToFile(var F: TRamFile; Offset: UInt64; Src: PByte;
  Len: Cardinal): Boolean;
var
  Remaining, PageOff, Chunk: Cardinal;
  PageIdx, LastPageIdx: UInt64;
  PagePtr: Pointer;
  Dst: PByte;
begin
  if (Src = nil) and (Len > 0) then
    Exit(False);
  if Len = 0 then
    Exit(True);

  // 最大ファイルサイズ（約1GB）の上限チェック
  LastPageIdx := (Offset + UInt64(Len) - 1) div PAGE_SIZE;
  if LastPageIdx >= MAX_FILE_PAGES then
    Exit(False);

  Remaining := Len;
  while Remaining > 0 do
  begin
    PageIdx := Offset div PAGE_SIZE;
    PageOff := Cardinal(Offset mod PAGE_SIZE);
    Chunk := PAGE_SIZE - PageOff;
    if Chunk > Remaining then
      Chunk := Remaining;

    PagePtr := GetDataPage(F, PageIdx, True);
    if PagePtr = nil then
      Exit(False);

    Dst := PByte(PagePtr) + PageOff;
    Move(Src^, Dst^, Chunk);

    Inc(Src, Chunk);
    Inc(Offset, Chunk);
    Dec(Remaining, Chunk);
  end;

  if Offset > F.Size then
    F.Size := Offset;

  Result := True;
end;

class function TRamFs.CopyFromFile(const F: TRamFile; Offset: UInt64;
  Dst: PByte; Len: Cardinal; out BytesRead: Cardinal): Boolean;
var
  Available: UInt64;
  Remaining, PageOff, Chunk: Cardinal;
  PageIdx: UInt64;
  PagePtr: Pointer;
  Src: PByte;
begin
  BytesRead := 0;
  if (Dst = nil) and (Len > 0) then
    Exit(False);
  if (Len = 0) or (Offset >= F.Size) then
    Exit(True);

  Available := F.Size - Offset;
  if UInt64(Len) > Available then
    Remaining := Cardinal(Available)
  else
    Remaining := Len;

  while Remaining > 0 do
  begin
    PageIdx := Offset div PAGE_SIZE;
    PageOff := Cardinal(Offset mod PAGE_SIZE);
    Chunk := PAGE_SIZE - PageOff;
    if Chunk > Remaining then
      Chunk := Remaining;

    PagePtr := LookupDataPage(F, PageIdx);
    if PagePtr = nil then
      // スパース（未割り当て）領域はゼロデータとして返す
      FillChar(Dst^, Chunk, 0)
    else
    begin
      Src := PByte(PagePtr) + PageOff;
      Move(Src^, Dst^, Chunk);
    end;

    Inc(Dst, Chunk);
    Inc(Offset, Chunk);
    Dec(Remaining, Chunk);
    Inc(BytesRead, Chunk);
  end;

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

  ReleaseAllPages(Files^[Idx]);
  Files^[Idx].Used := False;
  Files^[Idx].Name[0] := #0;
  Result := True;
end;

class procedure TRamFs.ReleaseAllPages(var F: TRamFile);
var
  I: Cardinal;
begin
  // 1. 直接ページを解放
  for I := 0 to DIRECT_PAGES - 1 do
  begin
    if F.Direct[I] <> nil then
    begin
      FreeDataPage(F.Direct[I]);
      F.Direct[I] := nil;
    end;
  end;

  // 2. 1段間接テーブルを解放（Level = 0）
  if F.Indirect1 <> nil then
  begin
    FreeIndirectTable(F.Indirect1, 0);
    F.Indirect1 := nil;
  end;

  // 3. 2段間接テーブルを再帰的に解放（Level = 1）
  if F.Indirect2 <> nil then
  begin
    FreeIndirectTable(F.Indirect2, 1);
    F.Indirect2 := nil;
  end;

  F.PageCount := 0;
  F.Size := 0;
end;

end.

