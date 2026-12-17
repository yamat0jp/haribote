unit Keyboard;

interface

// ポート I/O（Win64 ABI: 第1引数 RCX, 第2引数 RDX, 戻り値 RAX）
function InPortByte(Port: Word): Byte;
procedure OutPortByte(Port: Word; Value: Byte);

// PS/2 キーボードのキー入力を1文字待つ（ブロッキング・ASCIIを返す）
function KbdReadChar: AnsiChar;

// PS/2 コントローラ経由でCPUをリセット（再起動）
procedure SystemReboot;

implementation

const
  KBD_DATA_PORT   = $60;
  KBD_STATUS_PORT = $64;

  // スキャンコードセット1（US配列）: Shiftなし
  ScanCodeTable: array[0..$58] of AnsiChar = (
    #0,  #27, '1', '2', '3', '4', '5', '6', '7', '8', '9', '0', '-', '=', #8,  #9,  // 00-0F
    'q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p', '[', ']', #10, #0,  'a', 's', // 10-1F
    'd', 'f', 'g', 'h', 'j', 'k', 'l', ';', '''','`', #0,  '\', 'z', 'x', 'c', 'v', // 20-2F
    'b', 'n', 'm', ',', '.', '/', #0,  '*', #0,  ' ', #0,  #0,  #0,  #0,  #0,  #0,  // 30-3F
    #0,  #0,  #0,  #0,  #0,  #0,  #0,  '7', '8', '9', '-', '4', '5', '6', '+', '1', // 40-4F
    '2', '3', '0', '.', #0,  #0,  #0,  #0,  #0                                      // 50-58
  );

  // スキャンコードセット1（US配列）: Shiftあり
  ScanCodeTableShift: array[0..$58] of AnsiChar = (
    #0,  #27, '!', '@', '#', '$', '%', '^', '&', '*', '(', ')', '_', '+', #8,  #9,  // 00-0F
    'Q', 'W', 'E', 'R', 'T', 'Y', 'U', 'I', 'O', 'P', '{', '}', #10, #0,  'A', 'S', // 10-1F
    'D', 'F', 'G', 'H', 'J', 'K', 'L', ':', '"', '~', #0,  '|', 'Z', 'X', 'C', 'V', // 20-2F
    'B', 'N', 'M', '<', '>', '?', #0,  '*', #0,  ' ', #0,  #0,  #0,  #0,  #0,  #0,  // 30-3F
    #0,  #0,  #0,  #0,  #0,  #0,  #0,  '7', '8', '9', '-', '4', '5', '6', '+', '1', // 40-4F
    '2', '3', '0', '.', #0,  #0,  #0,  #0,  #0                                      // 50-58
  );

  SC_LSHIFT = $2A;
  SC_RSHIFT = $36;

var
  ShiftPressed: Boolean = False;

function InPortByte(Port: Word): Byte;
asm
  mov dx, cx
  xor eax, eax
  in al, dx
end;

procedure OutPortByte(Port: Word; Value: Byte);
asm
  mov al, dl
  mov dx, cx
  out dx, al
end;

function KbdReadChar: AnsiChar;
var
  ScanCode: Byte;
  IsRelease: Boolean;
  Ch: AnsiChar;
  procedure pause;
  asm
    pause
  end;
begin
  while True do
  begin
    // bit 0 (Output Buffer Full) が 1 になるまで待機
    while (InPortByte(KBD_STATUS_PORT) and $01) = 0 do
      pause;

    ScanCode := InPortByte(KBD_DATA_PORT);

    // 拡張キープレフィックス (0xE0) は今回は読み飛ばす
    if ScanCode = $E0 then
      Continue;

    IsRelease := (ScanCode and $80) <> 0;
    ScanCode := ScanCode and $7F;

    // Shift キーの押下・解放を管理
    if (ScanCode = SC_LSHIFT) or (ScanCode = SC_RSHIFT) then
    begin
      ShiftPressed := not IsRelease;
      Continue;
    end;

    // キー解放（Break）イベントは無視
    if IsRelease then
      Continue;

    if ScanCode <= $58 then
    begin
      if ShiftPressed then
        Ch := ScanCodeTableShift[ScanCode]
      else
        Ch := ScanCodeTable[ScanCode];

      if Ch <> #0 then
        Exit(Ch);
    end;
  end;
end;

procedure SystemReboot;
var
  Good: Byte;
  procedure loop;
  asm
  @halt_loop:
    hlt
    jmp @halt_loop
  end;
begin
  // 入力バッファが空になるのを待って CPU リセットコマンド (0xFE) を送信
  repeat
    Good := InPortByte(KBD_STATUS_PORT);
  until (Good and $02) = 0;
  OutPortByte(KBD_STATUS_PORT, $FE);
  loop;
end;

end.

