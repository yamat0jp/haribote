unit PhysMem;

interface

const
  PAGE_SIZE = 4096;

  // UEFI メモリタイプ定数
  EfiReservedMemoryType      = 0;
  EfiLoaderCode              = 1;
  EfiLoaderData              = 2;
  EfiBootServicesCode        = 3;
  EfiBootServicesData        = 4;
  EfiRuntimeServicesCode     = 5;
  EfiRuntimeServicesData     = 6;
  EfiConventionalMemory      = 7; // OSが自由に使える空きRAM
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

procedure PhysMemInit(MemoryMap: Pointer; MemoryMapSize, DescriptorSize: NativeUInt);
function AllocPage: Pointer;
procedure FreePage(PageAddr: Pointer);
function GetMemoryStats: TMemoryStats;
function GetMemoryTypeName(MemType: Cardinal): PAnsiChar;

implementation

type
  {$POINTERMATH ON}
  PByte = ^Byte;
  {$POINTERMATH OFF}
  PUInt64 = ^UInt64;

const
  // 最大 16GB (4,194,304 ページ = ビットマップ 512KB) まで管理可能
  MAX_MANAGED_PAGES = 4194304;
  MIN_USABLE_ADDR   = $100000; // 1MB未満は予約領域として保護

var
  Bitmap: PByte;
  TotalManagedPages: UInt64;
  LastAllocHint: UInt64;
  Stats: TMemoryStats;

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
      if Stats.FreePages > 0 then
        Dec(Stats.FreePages);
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
      Inc(Stats.FreePages);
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
  Stats.TotalDescriptors := 0;
  Stats.TotalRamPages := 0;
  Stats.UsableRamPages := 0;
  Stats.FreePages := 0;
  Stats.BitmapPhysAddr := 0;
  Stats.BitmapSizeBytes := 0;
  Bitmap := nil;
  LastAllocHint := MIN_USABLE_ADDR div PAGE_SIZE;

  if (MemoryMap = nil) or (MemoryMapSize = 0) or (DescriptorSize = 0) then
    Exit;

  // パス1: 搭載RAMの最大アドレスと総ページ数を集計
  HighestAddr := 0;
  CurPtr := PByte(MemoryMap);
  EndPtr := CurPtr + MemoryMapSize;

  while CurPtr < EndPtr do
  begin
    Desc := PEFI_MEMORY_DESCRIPTOR(CurPtr);
    Inc(Stats.TotalDescriptors);

    // RAMに該当するメモリタイプを集計
    case Desc^.MemType of
      EfiLoaderCode, EfiLoaderData,
      EfiBootServicesCode, EfiBootServicesData,
      EfiRuntimeServicesCode, EfiRuntimeServicesData,
      EfiConventionalMemory, EfiACPIReclaimMemory, EfiACPIMemoryNVS:
        begin
          Inc(Stats.TotalRamPages, Desc^.NumberOfPages);
          RegionEnd := Desc^.PhysicalStart + (Desc^.NumberOfPages * PAGE_SIZE);
          if RegionEnd > HighestAddr then
            HighestAddr := RegionEnd;
        end;
    end;

    if Desc^.MemType = EfiConventionalMemory then
      Inc(Stats.UsableRamPages, Desc^.NumberOfPages);

    Inc(CurPtr, DescriptorSize);
  end;

  TotalManagedPages := HighestAddr div PAGE_SIZE;
  if TotalManagedPages > MAX_MANAGED_PAGES then
    TotalManagedPages := MAX_MANAGED_PAGES;

  BitmapBytes := (TotalManagedPages + 7) div 8;
  BitmapPages := (BitmapBytes + PAGE_SIZE - 1) div PAGE_SIZE;

  // パス2: ビットマップ自身を格納できる空きRAM領域（1MB以降）を探す
  CurPtr := PByte(MemoryMap);
  while CurPtr < EndPtr do
  begin
    Desc := PEFI_MEMORY_DESCRIPTOR(CurPtr);
    if (Desc^.MemType = EfiConventionalMemory) and
       (Desc^.PhysicalStart >= MIN_USABLE_ADDR) and
       (Desc^.NumberOfPages >= BitmapPages) then
    begin
      Stats.BitmapPhysAddr := Desc^.PhysicalStart;
      Stats.BitmapSizeBytes := BitmapPages * PAGE_SIZE;
      Bitmap := PByte(Stats.BitmapPhysAddr);
      Break;
    end;
    Inc(CurPtr, DescriptorSize);
  end;

  if Bitmap = nil then
    Exit;

  // 全ビットを「1（使用済み）」で初期化
  for I := 0 to Stats.BitmapSizeBytes - 1 do
    PByte(NativeUInt(Bitmap) + I)^ := $FF;

  // パス3: 空きRAM領域（EfiConventionalMemory）のビットを「0（空き）」に解放
  CurPtr := PByte(MemoryMap);
  while CurPtr < EndPtr do
  begin
    Desc := PEFI_MEMORY_DESCRIPTOR(CurPtr);
    if Desc^.MemType = EfiConventionalMemory then
      MarkRangeFree(Desc^.PhysicalStart, Desc^.NumberOfPages);
    Inc(CurPtr, DescriptorSize);
  end;

  // ビットマップ自身が占有しているページを使用済みに戻す
  MarkRangeUsed(Stats.BitmapPhysAddr, BitmapPages);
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
      Dec(Stats.FreePages);
      LastAllocHint := I + 1;

      Result := Pointer(I * PAGE_SIZE);
      // 割り当てた4KBページをゼロクリア
      P := PUInt64(Result);
      for K := 0 to (PAGE_SIZE div 8) - 1 do
      begin
        P^ := 0;
        Inc(P);
      end;
      Exit;
    end;
  end;

  Result := nil; // メモリ不足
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
    Inc(Stats.FreePages);
    if PageIdx < LastAllocHint then
      LastAllocHint := PageIdx;
  end;
end;

function GetMemoryStats: TMemoryStats;
begin
  Result := Stats;
end;

function GetMemoryTypeName(MemType: Cardinal): PAnsiChar;
begin
  case MemType of
    EfiReservedMemoryType:      Result := 'Reserved';
    EfiLoaderCode:              Result := 'LoaderCode';
    EfiLoaderData:              Result := 'LoaderData';
    EfiBootServicesCode:        Result := 'BootSvcCode';
    EfiBootServicesData:        Result := 'BootSvcData';
    EfiRuntimeServicesCode:     Result := 'RuntimeCode';
    EfiRuntimeServicesData:     Result := 'RuntimeData';
    EfiConventionalMemory:      Result := 'Conventional (Free)';
    EfiUnusableMemory:          Result := 'Unusable';
    EfiACPIReclaimMemory:       Result := 'ACPI Reclaim';
    EfiACPIMemoryNVS:           Result := 'ACPI NVS';
    EfiMemoryMappedIO:          Result := 'MMIO';
    EfiMemoryMappedIOPortSpace: Result := 'MMIO Port';
    EfiPalCode:                 Result := 'PAL Code';
    EfiPersistentMemory:        Result := 'Persistent';
  else
    Result := 'Unknown';
  end;
end;

end.

