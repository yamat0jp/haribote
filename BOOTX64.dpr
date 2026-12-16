program BOOTX64;

{$APPTYPE CONSOLE}

type
  EFI_STATUS = NativeUInt;
  EFI_HANDLE = Pointer;

  PEFI_SIMPLE_TEXT_OUTPUT_PROTOCOL = ^EFI_SIMPLE_TEXT_OUTPUT_PROTOCOL;
  EFI_TEXT_STRING = function(This: PEFI_SIMPLE_TEXT_OUTPUT_PROTOCOL;
    Str: PWideChar): EFI_STATUS; stdcall;

  EFI_SIMPLE_TEXT_OUTPUT_PROTOCOL = record
    Reset: Pointer;
    OutputString: EFI_TEXT_STRING;
    // 以降のフィールドは省略可
  end;

  PEFI_SYSTEM_TABLE = ^EFI_SYSTEM_TABLE;
  EFI_SYSTEM_TABLE = record
    Hdr: array[0..23] of Byte;
    FirmwareVendor: PWideChar;
    FirmwareRevision: Cardinal;
    ConsoleInHandle: EFI_HANDLE;
    ConIn: Pointer;
    ConsoleOutHandle: EFI_HANDLE;
    ConOut: PEFI_SIMPLE_TEXT_OUTPUT_PROTOCOL;
  end;

// UEFIファームウェアから最初に呼ばれるエントリポイント
function EfiMain(ImageHandle: EFI_HANDLE;
  SystemTable: PEFI_SYSTEM_TABLE): EFI_STATUS; stdcall;
begin
  SystemTable^.ConOut^.OutputString(SystemTable^.ConOut, 'Hello from Pure Delphi Bootloader!');
  while True do; // 動作確認のため無限ループで停止
  Result := 0;
end;

exports
  EfiMain;

begin
end.
