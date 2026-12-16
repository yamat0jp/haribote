program BootLoader;

{$APPTYPE CONSOLE}

type
  EFI_STATUS = NativeUInt;
  EFI_HANDLE = Pointer;
  PNativeUInt = ^NativeUInt;

const
  EFI_SUCCESS = 0;
  EFI_BUFFER_TOO_SMALL = EFI_STATUS($8000000000000005);

  // プロトコルGUID定義
  EFI_LOADED_IMAGE_PROTOCOL_GUID: TGUID = (
    D1: $5B1B31A1; D2: $9562; D3: $11D2;
    D4: ($8E, $3F, $00, $A0, $C9, $69, $72, $3B)
  );
  EFI_SIMPLE_FILE_SYSTEM_PROTOCOL_GUID: TGUID = (
    D1: $0964E5B22; D2: $6459; D3: $11D2;
    D4: ($8E, $39, $00, $A0, $C9, $69, $72, $3B)
  );
  EFI_FILE_INFO_ID: TGUID = (
    D1: $09576E92; D2: $6D3F; D3: $11D2;
    D4: ($8E, $39, $00, $A0, $C9, $69, $72, $3B)
  );
  EFI_GRAPHICS_OUTPUT_PROTOCOL_GUID: TGUID = (
    D1: $9042A9DE; D2: $23DC; D3: $4A38;
    D4: ($96, $FB, $7A, $DE, $D0, $80, $51, $6A)
  );

  // メモリ割り当て・ファイル定数
  AllocateAnyPages = 0;
  EfiLoaderData = 2;
  EFI_FILE_MODE_READ = $0000000000000001;

type
  // --- カーネルへ引き渡すブート情報構造体 ---
  PBootInfo = ^TBootInfo;
  TBootInfo = record
    FrameBufferBase: UInt64;
    FrameBufferSize: NativeUInt;
    HorizontalResolution: Cardinal;
    VerticalResolution: Cardinal;
    PixelsPerScanLine: Cardinal;
    PixelFormat: Cardinal;
    MemoryMap: Pointer;
    MemoryMapSize: NativeUInt;
    DescriptorSize: NativeUInt;
  end;

  // カーネルエントリポイント型（Win64/UEFI ABI: 第1引数は RCX レジスタで渡される）
  TKernelEntry = procedure(BootInfo: PBootInfo); stdcall;

  // --- Simple Text Output ---
  PEFI_SIMPLE_TEXT_OUTPUT_PROTOCOL = ^EFI_SIMPLE_TEXT_OUTPUT_PROTOCOL;
  EFI_TEXT_STRING = function(This: PEFI_SIMPLE_TEXT_OUTPUT_PROTOCOL;
    Str: PWideChar): EFI_STATUS; stdcall;

  EFI_SIMPLE_TEXT_OUTPUT_PROTOCOL = record
    Reset: Pointer;
    OutputString: EFI_TEXT_STRING;
  end;

  // --- Graphics Output Protocol (GOP) ---
  PEFI_GRAPHICS_OUTPUT_MODE_INFORMATION = ^EFI_GRAPHICS_OUTPUT_MODE_INFORMATION;
  EFI_GRAPHICS_OUTPUT_MODE_INFORMATION = record
    Version: Cardinal;
    HorizontalResolution: Cardinal;
    VerticalResolution: Cardinal;
    PixelFormat: Cardinal;
    PixelInformation: array[0..3] of Cardinal;
    PixelsPerScanLine: Cardinal;
  end;

  PEFI_GRAPHICS_OUTPUT_PROTOCOL_MODE = ^EFI_GRAPHICS_OUTPUT_PROTOCOL_MODE;
  EFI_GRAPHICS_OUTPUT_PROTOCOL_MODE = record
    MaxMode: Cardinal;
    Mode: Cardinal;
    Info: PEFI_GRAPHICS_OUTPUT_MODE_INFORMATION;
    SizeOfInfo: NativeUInt;
    FrameBufferBase: UInt64;
    FrameBufferSize: NativeUInt;
  end;

  PEFI_GRAPHICS_OUTPUT_PROTOCOL = ^EFI_GRAPHICS_OUTPUT_PROTOCOL;
  EFI_GRAPHICS_OUTPUT_PROTOCOL = record
    QueryMode: Pointer;
    SetMode: Pointer;
    Blt: Pointer;
    Mode: PEFI_GRAPHICS_OUTPUT_PROTOCOL_MODE;
  end;

  // --- File Protocol & Simple File System Protocol ---
  PEFI_FILE_PROTOCOL = ^EFI_FILE_PROTOCOL;

  EFI_FILE_OPEN = function(This: PEFI_FILE_PROTOCOL;
    out NewHandle: PEFI_FILE_PROTOCOL; FileName: PWideChar;
    OpenMode: UInt64; Attributes: UInt64): EFI_STATUS; stdcall;

  EFI_FILE_CLOSE = function(This: PEFI_FILE_PROTOCOL): EFI_STATUS; stdcall;

  EFI_FILE_READ = function(This: PEFI_FILE_PROTOCOL;
    var BufferSize: NativeUInt; Buffer: Pointer): EFI_STATUS; stdcall;

  EFI_FILE_GET_INFO = function(This: PEFI_FILE_PROTOCOL;
    const InformationType: TGUID; var BufferSize: NativeUInt;
    Buffer: Pointer): EFI_STATUS; stdcall;

  EFI_FILE_PROTOCOL = record
    Revision: UInt64;
    Open: EFI_FILE_OPEN;
    Close: EFI_FILE_CLOSE;
    Delete: Pointer;
    Read: EFI_FILE_READ;
    Write: Pointer;
    GetPosition: Pointer;
    SetPosition: Pointer;
    GetInfo: EFI_FILE_GET_INFO;
  end;

  PEFI_SIMPLE_FILE_SYSTEM_PROTOCOL = ^EFI_SIMPLE_FILE_SYSTEM_PROTOCOL;
  EFI_SIMPLE_FILE_SYSTEM_OPEN_VOLUME = function(
    This: PEFI_SIMPLE_FILE_SYSTEM_PROTOCOL;
    out Root: PEFI_FILE_PROTOCOL): EFI_STATUS; stdcall;

  EFI_SIMPLE_FILE_SYSTEM_PROTOCOL = record
    Revision: UInt64;
    OpenVolume: EFI_SIMPLE_FILE_SYSTEM_OPEN_VOLUME;
  end;

  // --- Loaded Image Protocol ---
  PEFI_LOADED_IMAGE_PROTOCOL = ^EFI_LOADED_IMAGE_PROTOCOL;
  EFI_LOADED_IMAGE_PROTOCOL = record
    Revision: Cardinal;
    ParentHandle: EFI_HANDLE;
    SystemTable: Pointer;
    DeviceHandle: EFI_HANDLE;
  end;

  // --- Boot Services ---
  EFI_ALLOCATE_PAGES = function(AllocType: Cardinal; MemoryType: Cardinal;
    Pages: NativeUInt; var Memory: UInt64): EFI_STATUS; stdcall;

  EFI_GET_MEMORY_MAP = function(var MemoryMapSize: NativeUInt;
    MemoryMap: Pointer; out MapKey: NativeUInt; out DescriptorSize: NativeUInt;
    out DescriptorVersion: Cardinal): EFI_STATUS; stdcall;

  EFI_ALLOCATE_POOL = function(PoolType: Cardinal; Size: NativeUInt;
    out Buffer: Pointer): EFI_STATUS; stdcall;

  EFI_FREE_POOL = function(Buffer: Pointer): EFI_STATUS; stdcall;

  EFI_HANDLE_PROTOCOL = function(Handle: EFI_HANDLE; const Protocol: TGUID;
    out Interface_: Pointer): EFI_STATUS; stdcall;

  EFI_EXIT_BOOT_SERVICES = function(ImageHandle: EFI_HANDLE;
    MapKey: NativeUInt): EFI_STATUS; stdcall;

  EFI_LOCATE_PROTOCOL = function(const Protocol: TGUID;
    Registration: Pointer; out Interface_: Pointer): EFI_STATUS; stdcall;

  PEFI_BOOT_SERVICES = ^EFI_BOOT_SERVICES;
  EFI_BOOT_SERVICES = record
    Hdr: array[0..23] of Byte;
    RaiseTPL: Pointer;
    RestoreTPL: Pointer;
    AllocatePages: EFI_ALLOCATE_PAGES;
    FreePages: Pointer;
    GetMemoryMap: EFI_GET_MEMORY_MAP;
    AllocatePool: EFI_ALLOCATE_POOL;
    FreePool: EFI_FREE_POOL;
    CreateEvent: Pointer;
    SetTimer: Pointer;
    WaitForEvent: Pointer;
    SignalEvent: Pointer;
    CloseEvent: Pointer;
    CheckEvent: Pointer;
    InstallProtocolInterface: Pointer;
    ReinstallProtocolInterface: Pointer;
    UninstallProtocolInterface: Pointer;
    HandleProtocol: EFI_HANDLE_PROTOCOL;
    Reserved: Pointer;
    RegisterProtocolNotify: Pointer;
    LocateHandle: Pointer;
    LocateDevicePath: Pointer;
    InstallConfigurationTable: Pointer;
    LoadImage: Pointer;
    StartImage: Pointer;
    Exit: Pointer;
    UnloadImage: Pointer;
    ExitBootServices: EFI_EXIT_BOOT_SERVICES;
    GetNextMonotonicCount: Pointer;
    Stall: Pointer;
    SetWatchdogTimer: Pointer;
    ConnectController: Pointer;
    DisconnectController: Pointer;
    OpenProtocol: Pointer;
    CloseProtocol: Pointer;
    OpenProtocolInformation: Pointer;
    ProtocolsPerHandle: Pointer;
    LocateHandleBuffer: Pointer;
    LocateProtocol: EFI_LOCATE_PROTOCOL;
  end;

  // --- System Table ---
  PEFI_SYSTEM_TABLE = ^EFI_SYSTEM_TABLE;
  EFI_SYSTEM_TABLE = record
    Hdr: array[0..23] of Byte;
    FirmwareVendor: PWideChar;
    FirmwareRevision: Cardinal;
    ConsoleInHandle: EFI_HANDLE;
    ConIn: Pointer;
    ConsoleOutHandle: EFI_HANDLE;
    ConOut: PEFI_SIMPLE_TEXT_OUTPUT_PROTOCOL;
    StandardErrorHandle: EFI_HANDLE;
    StdErr: Pointer;
    RuntimeServices: Pointer;
    BootServices: PEFI_BOOT_SERVICES;
  end;

  // ファイルサイズ取得用の先頭構造体（FileSize は先頭から8バイト目）
  PEFI_FILE_INFO_HEADER = ^EFI_FILE_INFO_HEADER;
  EFI_FILE_INFO_HEADER = record
    Size: UInt64;
    FileSize: UInt64;
  end;

procedure HaltWithMsg(ConOut: PEFI_SIMPLE_TEXT_OUTPUT_PROTOCOL; Msg: PWideChar);
begin
  ConOut^.OutputString(ConOut, Msg);
  while True do;
end;

function EfiMain(ImageHandle: EFI_HANDLE;
  SystemTable: PEFI_SYSTEM_TABLE): EFI_STATUS; stdcall;
var
  BS: PEFI_BOOT_SERVICES;
  ConOut: PEFI_SIMPLE_TEXT_OUTPUT_PROTOCOL;
  Status: EFI_STATUS;

  LoadedImagePtr, FsPtr, GopPtr: Pointer;
  LoadedImage: PEFI_LOADED_IMAGE_PROTOCOL;
  FileSystem: PEFI_SIMPLE_FILE_SYSTEM_PROTOCOL;
  RootDir, KernelFile: PEFI_FILE_PROTOCOL;

  FileInfoBuf: array[0..511] of Byte;
  FileInfoSize: NativeUInt;
  KernelSize, ReadSize, Pages: NativeUInt;
  KernelAddr: UInt64;

  Gop: PEFI_GRAPHICS_OUTPUT_PROTOCOL;
  BootInfo: TBootInfo;

  MemMapSize, MapKey, DescriptorSize, BufferCapacity: NativeUInt;
  DescriptorVersion: Cardinal;
  MemMapBuf: Pointer;

  KernelEntry: TKernelEntry;
begin
  BS := SystemTable^.BootServices;
  ConOut := SystemTable^.ConOut;

  // 1. 自身の LoadedImageProtocol を取得し、起動デバイスハンドルを特定
  Status := BS^.HandleProtocol(ImageHandle, EFI_LOADED_IMAGE_PROTOCOL_GUID, LoadedImagePtr);
  if Status <> EFI_SUCCESS then
    HaltWithMsg(ConOut, 'Error: HandleProtocol(LoadedImage) failed'#13#10);
  LoadedImage := PEFI_LOADED_IMAGE_PROTOCOL(LoadedImagePtr);

  // 2. 起動デバイスの SimpleFileSystemProtocol を取得してルートを開く
  Status := BS^.HandleProtocol(LoadedImage^.DeviceHandle,
    EFI_SIMPLE_FILE_SYSTEM_PROTOCOL_GUID, FsPtr);
  if Status <> EFI_SUCCESS then
    HaltWithMsg(ConOut, 'Error: HandleProtocol(SimpleFileSystem) failed'#13#10);
  FileSystem := PEFI_SIMPLE_FILE_SYSTEM_PROTOCOL(FsPtr);

  Status := FileSystem^.OpenVolume(FileSystem, RootDir);
  if Status <> EFI_SUCCESS then
    HaltWithMsg(ConOut, 'Error: OpenVolume failed'#13#10);

  // 3. ESP内の \KERNEL.BIN を開く
  Status := RootDir^.Open(RootDir, KernelFile, 'KERNEL.BIN', EFI_FILE_MODE_READ, 0);
  if Status <> EFI_SUCCESS then
    HaltWithMsg(ConOut, 'Error: KERNEL.BIN not found on ESP'#13#10);

  // 4. ファイルサイズを取得し、4KBページ単位でメモリを確保
  FileInfoSize := SizeOf(FileInfoBuf);
  Status := KernelFile^.GetInfo(KernelFile, EFI_FILE_INFO_ID, FileInfoSize, @FileInfoBuf[0]);
  if Status <> EFI_SUCCESS then
    HaltWithMsg(ConOut, 'Error: GetInfo(KERNEL.BIN) failed'#13#10);

  KernelSize := NativeUInt(PEFI_FILE_INFO_HEADER(@FileInfoBuf[0])^.FileSize);
  Pages := (KernelSize + 4095) div 4096;

  Status := BS^.AllocatePages(AllocateAnyPages, EfiLoaderData, Pages, KernelAddr);
  if Status <> EFI_SUCCESS then
    HaltWithMsg(ConOut, 'Error: AllocatePages for Kernel failed'#13#10);

  // 5. カーネルバイナリをメモリへ読み込み、ファイルを閉じる
  ReadSize := KernelSize;
  Status := KernelFile^.Read(KernelFile, ReadSize, Pointer(KernelAddr));
  if (Status <> EFI_SUCCESS) or (ReadSize <> KernelSize) then
    HaltWithMsg(ConOut, 'Error: Read(KERNEL.BIN) failed'#13#10);

  KernelFile^.Close(KernelFile);
  RootDir^.Close(RootDir);

  // 6. カーネルへ引き渡す GOP フレームバッファ情報を収集
  Status := BS^.LocateProtocol(EFI_GRAPHICS_OUTPUT_PROTOCOL_GUID, nil, GopPtr);
  if Status = EFI_SUCCESS then
  begin
    Gop := PEFI_GRAPHICS_OUTPUT_PROTOCOL(GopPtr);
    BootInfo.FrameBufferBase := Gop^.Mode^.FrameBufferBase;
    BootInfo.FrameBufferSize := Gop^.Mode^.FrameBufferSize;
    BootInfo.HorizontalResolution := Gop^.Mode^.Info^.HorizontalResolution;
    BootInfo.VerticalResolution := Gop^.Mode^.Info^.VerticalResolution;
    BootInfo.PixelsPerScanLine := Gop^.Mode^.Info^.PixelsPerScanLine;
    BootInfo.PixelFormat := Gop^.Mode^.Info^.PixelFormat;
  end;

  // 7. メモリマップ取得用のバッファを確保（余裕を持たせる）
  MemMapSize := 0;
  MemMapBuf := nil;
  BS^.GetMemoryMap(MemMapSize, MemMapBuf, MapKey, DescriptorSize, DescriptorVersion);
  BufferCapacity := MemMapSize + (DescriptorSize * 8);
  Status := BS^.AllocatePool(EfiLoaderData, BufferCapacity, MemMapBuf);
  if Status <> EFI_SUCCESS then
    HaltWithMsg(ConOut, 'Error: AllocatePool(MemoryMap) failed'#13#10);

  // 8. 最新メモリマップの取得と ExitBootServices の実行（成功するまでリトライ）
  repeat
    MemMapSize := BufferCapacity;
    Status := BS^.GetMemoryMap(MemMapSize, MemMapBuf, MapKey,
      DescriptorSize, DescriptorVersion);
    if Status <> EFI_SUCCESS then
      HaltWithMsg(ConOut, 'Error: GetMemoryMap failed'#13#10);

    Status := BS^.ExitBootServices(ImageHandle, MapKey);
  until Status = EFI_SUCCESS;

  // --- ここから下は UEFI ブートサービス使用不可（OSカーネルの領域） ---
  BootInfo.MemoryMap := MemMapBuf;
  BootInfo.MemoryMapSize := MemMapSize;
  BootInfo.DescriptorSize := DescriptorSize;

  // 9. ロードしたカーネルの先頭アドレスへジャンプ（RCX に @BootInfo が渡る）
  KernelEntry := TKernelEntry(KernelAddr);
  KernelEntry(@BootInfo);

  while True do;
  Result := EFI_SUCCESS;
end;

exports
  EfiMain;

begin
end.

