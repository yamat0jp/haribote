unit PhysMem;

interface

const
  PAGE_SIZE = 4096;

  EfiReservedMemoryType      = 0;
  EfiLoaderCode              = 1;
  EfiLoaderData              = 2;
  EfiBootServicesCode        = 3;
  EfiBootServicesData        = 4;
  EfiRuntimeServicesCode     = 5;
  EfiRuntimeServicesData     = 6;
  EfiConventionalMemory      = 7;
  EfiUnusableMemory          = 8;
  EfiACPIReclaimMemory       = 9;
  EfiACPIMemoryNVS           = 10;
  EfiMemoryMappedIO          = 11;
  EfiMemoryMappedIOPortSpace = 12;
  EfiPalCode                 = 13;
  EfiPersistentMemory        = 14;

type
  PEFI_MEMORY_DESCRIPTOR = ^EFI_MEMORY_DESCRIPTOR;
  EFI_MEMORY_DESCRIPTOR = record
    MemType: Cardinal;
    Pad: Cardinal;
    PhysicalStart: UInt64;
    VirtualStart: UInt64;
    NumberOfPages: UInt64;
    Attribute: UInt64;
  end;

  TMemoryStats = record
    TotalDescriptors: Cardinal;
    TotalRamPages: UInt64;
    UsableRamPages: UInt64;
    FreePages: UInt64;
    BitmapPhysAddr: UInt64;
    BitmapSizeBytes: UInt64;
  end;

var
  MemStats: TMemoryStats;

procedure PhysMemInit(MemoryMap: Pointer; MemoryMapSize, DescriptorSize: NativeUInt);
function AllocPage: Pointer;
procedure FreePage(PageAddr: Pointer);
function AllocPages(PageCount: UInt64): Pointer; // ← 追加

implementation

type
  {$POINTERMATH ON}
  PByte = ^Byte;
  {$POINTERMATH OFF}
  PUInt64 = ^UInt64;

const
  MAX_MANAGED_PAGES = 4194304;
  MIN_USABLE_ADDR   = $100000;

var
  Bitmap: PByte;
  TotalManagedPages: UInt64;
  LastAllocHint: UInt64;

procedure SetBit(PageIdx: UInt64); inline;
var
  P: PByte;
begin
  P := Bitmap;
  Inc(P, PageIdx shr 3);
  P^ := P^ or Byte(1 shl (PageIdx and 7));
end;

procedure ClearBit(PageIdx: UInt64); inline;
var
  P: PByte;
begin
  P := Bitmap;
  Inc(P, PageIdx shr 3);
  P^ := P^ and not Byte(1 shl (PageIdx and 7));
end;

function TestBit(PageIdx: UInt64): Boolean; inline;
var
  P: PByte;
begin
  P := Bitmap;
  Inc(P, PageIdx shr 3);
  Result := (P^ and Byte(1 shl (PageIdx and 7))) <> 0;
end;

procedure MarkRangeUsed(StartAddr, PageCount: UInt64);
var
  StartPage, EndPage, I: UInt64;
begin
  StartPage := StartAddr div PAGE_SIZE;
  EndPage := StartPage + PageCount;
  if EndPage > TotalManagedPages then
    EndPage := TotalManagedPages;

  for I := StartPage to EndPage - 1 do
  begin
    if not TestBit(I) then
    begin
      SetBit(I);
      if MemStats.FreePages > 0 then
        Dec(MemStats.FreePages);
    end;
  end;
end;

procedure MarkRangeFree(StartAddr, PageCount: UInt64);
var
  StartPage, EndPage, I: UInt64;
begin
  StartPage := StartAddr div PAGE_SIZE;
  EndPage := StartPage + PageCount;
  if EndPage > TotalManagedPages then
    EndPage := TotalManagedPages;

  for I := StartPage to EndPage - 1 do
  begin
    if (I * PAGE_SIZE >= MIN_USABLE_ADDR) and TestBit(I) then
    begin
      ClearBit(I);
      Inc(MemStats.FreePages);
    end;
  end;
end;

procedure PhysMemInit(MemoryMap: Pointer; MemoryMapSize, DescriptorSize: NativeUInt);
var
  CurPtr, EndPtr: PByte;
  Desc: PEFI_MEMORY_DESCRIPTOR;
  HighestAddr, RegionEnd: UInt64;
  BitmapBytes, BitmapPages, I: UInt64;
begin
  MemStats.TotalDescriptors := 0;
  MemStats.TotalRamPages := 0;
  MemStats.UsableRamPages := 0;
  MemStats.FreePages := 0;
  MemStats.BitmapPhysAddr := 0;
  MemStats.BitmapSizeBytes := 0;
  Bitmap := nil;
  LastAllocHint := MIN_USABLE_ADDR div PAGE_SIZE;

  if (MemoryMap = nil) or (MemoryMapSize = 0) or (DescriptorSize = 0) then
    Exit;

  HighestAddr := 0;
  CurPtr := PByte(MemoryMap);
  EndPtr := CurPtr + MemoryMapSize;

  while CurPtr < EndPtr do
  begin
    Desc := PEFI_MEMORY_DESCRIPTOR(CurPtr);
    Inc(MemStats.TotalDescriptors);

    case Desc^.MemType of
      EfiLoaderCode, EfiLoaderData,
      EfiBootServicesCode, EfiBootServicesData,
      EfiRuntimeServicesCode, EfiRuntimeServicesData,
      EfiConventionalMemory, EfiACPIReclaimMemory, EfiACPIMemoryNVS:
        begin
          Inc(MemStats.TotalRamPages, Desc^.NumberOfPages);
          RegionEnd := Desc^.PhysicalStart + (Desc^.NumberOfPages * PAGE_SIZE);
          if RegionEnd > HighestAddr then
            HighestAddr := RegionEnd;
        end;
    end;

    if Desc^.MemType = EfiConventionalMemory then
      Inc(MemStats.UsableRamPages, Desc^.NumberOfPages);

    Inc(CurPtr, DescriptorSize);
  end;

  TotalManagedPages := HighestAddr div PAGE_SIZE;
  if TotalManagedPages > MAX_MANAGED_PAGES then
    TotalManagedPages := MAX_MANAGED_PAGES;

  BitmapBytes := (TotalManagedPages + 7) div 8;
  BitmapPages := (BitmapBytes + PAGE_SIZE - 1) div PAGE_SIZE;

  CurPtr := PByte(MemoryMap);
  while CurPtr < EndPtr do
  begin
    Desc := PEFI_MEMORY_DESCRIPTOR(CurPtr);
    if (Desc^.MemType = EfiConventionalMemory) and
       (Desc^.PhysicalStart >= MIN_USABLE_ADDR) and
       (Desc^.NumberOfPages >= BitmapPages) then
    begin
      MemStats.BitmapPhysAddr := Desc^.PhysicalStart;
      MemStats.BitmapSizeBytes := BitmapPages * PAGE_SIZE;
      Bitmap := PByte(MemStats.BitmapPhysAddr);
      Break;
    end;
    Inc(CurPtr, DescriptorSize);
  end;

  if Bitmap = nil then
    Exit;

  for I := 0 to MemStats.BitmapSizeBytes - 1 do
    PByte(NativeUInt(Bitmap) + I)^ := $FF;

  CurPtr := PByte(MemoryMap);
  while CurPtr < EndPtr do
  begin
    Desc := PEFI_MEMORY_DESCRIPTOR(CurPtr);
    if Desc^.MemType = EfiConventionalMemory then
      MarkRangeFree(Desc^.PhysicalStart, Desc^.NumberOfPages);
    Inc(CurPtr, DescriptorSize);
  end;

  MarkRangeUsed(MemStats.BitmapPhysAddr, BitmapPages);
end;

function AllocPage: Pointer;
var
  I: UInt64;
  P: PUInt64;
  K: Integer;
begin
  if Bitmap = nil then
    Exit(nil);

  for I := LastAllocHint to TotalManagedPages - 1 do
  begin
    if not TestBit(I) then
    begin
      SetBit(I);
      Dec(MemStats.FreePages);
      LastAllocHint := I + 1;

      Result := Pointer(I * PAGE_SIZE);
      P := PUInt64(Result);
      for K := 0 to (PAGE_SIZE div 8) - 1 do
      begin
        P^ := 0;
        Inc(P);
      end;
      Exit;
    end;
  end;

  Result := nil;
end;

// 連続する PageCount 枚の 4KB 物理ページを確保（バックバッファやDMAバッファ用）
function AllocPages(PageCount: UInt64): Pointer;
var
  StartIdx, RunLen, I, J: UInt64;
  P: PUInt64;
  QWordCount: UInt64;
begin
  if (Bitmap = nil) or (PageCount = 0) then
    Exit(nil);

  StartIdx := MIN_USABLE_ADDR div PAGE_SIZE;
  RunLen := 0;

  for I := MIN_USABLE_ADDR div PAGE_SIZE to TotalManagedPages - 1 do
  begin
    if not TestBit(I) then
    begin
      if RunLen = 0 then
        StartIdx := I;
      Inc(RunLen);

      if RunLen = PageCount then
      begin
        // 見つかった連続領域を使用済みにマーク
        for J := StartIdx to StartIdx + PageCount - 1 do
        begin
          SetBit(J);
          Dec(MemStats.FreePages);
        end;

        Result := Pointer(StartIdx * PAGE_SIZE);

        // 確保領域をゼロクリア（64bit単位）
        P := PUInt64(Result);
        QWordCount := (PageCount * PAGE_SIZE) div 8;
        while QWordCount > 0 do
        begin
          P^ := 0;
          Inc(P);
          Dec(QWordCount);
        end;
        Exit;
      end;
    end
    else
      RunLen := 0;
  end;

  Result := nil; // 連続した空きページが不足
end;

procedure FreePage(PageAddr: Pointer);
var
  PageIdx: UInt64;
begin
  if (Bitmap = nil) or (PageAddr = nil) then
    Exit;

  PageIdx := UInt64(PageAddr) div PAGE_SIZE;
  if (PageIdx * PAGE_SIZE < MIN_USABLE_ADDR) or (PageIdx >= TotalManagedPages) then
    Exit;

  if TestBit(PageIdx) then
  begin
    ClearBit(PageIdx);
    Inc(MemStats.FreePages);
    if PageIdx < LastAllocHint then
      LastAllocHint := PageIdx;
  end;
end;

end.

