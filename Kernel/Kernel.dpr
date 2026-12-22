program Kernel;

{$APPTYPE CONSOLE}

uses
  PhysMem in 'PhysMem.pas',
  Keyboard in 'Keyboard.pas',
  Idt in 'Idt.pas',
  Mouse in 'Mouse.pas',
  Window in 'Window.pas',
  Assembler in 'Assembler.pas',
  Timer in 'Timer.pas',
  Rtc in 'Rtc.pas',
  RamFs in 'RamFs.pas';

type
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

  TConsole = record
    HWFB: PCardinal;        // 実画面のVRAM (BootInfo^.FrameBufferBase)
    BackBuf: PCardinal;     // システムRAM上のバックバッファ
    FB: PCardinal;          // 現在の描画先（通常は BackBuf を指す）
    BufferBytes: NativeUInt;// 1画面分のバイトサイズ
    Width: Cardinal;
    Height: Cardinal;
    Stride: Cardinal;
    PixelFormat: Cardinal;
    Cols: Cardinal;
    Rows: Cardinal;
    CursorX: Cardinal;
    CursorY: Cardinal;
    FgColor: Cardinal;
    BgColor: Cardinal;
  end;

const
  PixelRedGreenBlueReserved8BitPerColor = 0;

  FONT_W = 8;
  FONT_H = 8;
  MARGIN_X = 16;
  MARGIN_Y = 16;

  // ASCII 0x20 (' ') ～ 0x7E ('~') の 8x8 ビットマップフォント (全95文字)
  Font8x8: array[$20..$7E, 0..7] of Byte = (
    ($00, $00, $00, $00, $00, $00, $00, $00), // 0x20 ' '
    ($18, $3C, $3C, $18, $18, $00, $18, $00), // 0x21 '!'
    ($6C, $6C, $24, $00, $00, $00, $00, $00), // 0x22 '"'
    ($6C, $6C, $FE, $6C, $FE, $6C, $6C, $00), // 0x23 '#'
    ($18, $3E, $60, $3C, $06, $7C, $18, $00), // 0x24 '$'
    ($00, $C6, $CC, $18, $30, $66, $C6, $00), // 0x25 '%'
    ($38, $6C, $38, $76, $DC, $CC, $76, $00), // 0x26 '&'
    ($18, $18, $30, $00, $00, $00, $00, $00), // 0x27 '''
    ($0C, $18, $30, $30, $30, $18, $0C, $00), // 0x28 '('
    ($30, $18, $0C, $0C, $0C, $18, $30, $00), // 0x29 ')'
    ($00, $66, $3C, $FF, $3C, $66, $00, $00), // 0x2A '*'
    ($00, $18, $18, $7E, $18, $18, $00, $00), // 0x2B '+'
    ($00, $00, $00, $00, $00, $18, $18, $30), // 0x2C ','
    ($00, $00, $00, $7E, $00, $00, $00, $00), // 0x2D '-'
    ($00, $00, $00, $00, $00, $18, $18, $00), // 0x2E '.'
    ($06, $0C, $18, $30, $60, $C0, $80, $00), // 0x2F '/'
    ($7C, $C6, $CE, $D6, $E6, $C6, $7C, $00), // 0x30 '0'
    ($18, $38, $18, $18, $18, $18, $7E, $00), // 0x31 '1'
    ($7C, $C6, $06, $1C, $30, $66, $FE, $00), // 0x32 '2'
    ($7C, $C6, $06, $3C, $06, $C6, $7C, $00), // 0x33 '3'
    ($1C, $3C, $6C, $CC, $FE, $0C, $1E, $00), // 0x34 '4'
    ($FE, $C0, $FC, $06, $06, $C6, $7C, $00), // 0x35 '5'
    ($38, $60, $C0, $FC, $C6, $C6, $7C, $00), // 0x36 '6'
    ($FE, $C6, $0C, $18, $30, $30, $30, $00), // 0x37 '7'
    ($7C, $C6, $C6, $7C, $C6, $C6, $7C, $00), // 0x38 '8'
    ($7C, $C6, $C6, $7E, $06, $0C, $78, $00), // 0x39 '9'
    ($00, $18, $18, $00, $00, $18, $18, $00), // 0x3A ':'
    ($00, $18, $18, $00, $00, $18, $18, $30), // 0x3B ';'
    ($06, $0C, $18, $30, $18, $0C, $06, $00), // 0x3C '<'
    ($00, $00, $7E, $00, $00, $7E, $00, $00), // 0x3D '='
    ($60, $30, $18, $0C, $18, $30, $60, $00), // 0x3E '>'
    ($7C, $C6, $0C, $18, $18, $00, $18, $00), // 0x3F '?'
    ($7C, $C6, $DE, $DE, $DE, $C0, $78, $00), // 0x40 '@'
    ($38, $6C, $C6, $FE, $C6, $C6, $C6, $00), // 0x41 'A'
    ($FC, $66, $66, $7C, $66, $66, $FC, $00), // 0x42 'B'
    ($3C, $66, $C0, $C0, $C0, $66, $3C, $00), // 0x43 'C'
    ($F8, $6C, $66, $66, $66, $6C, $F8, $00), // 0x44 'D'
    ($FE, $62, $68, $78, $68, $62, $FE, $00), // 0x45 'E'
    ($FE, $62, $68, $78, $68, $60, $F0, $00), // 0x46 'F'
    ($3C, $66, $C0, $C0, $CE, $66, $3E, $00), // 0x47 'G'
    ($C6, $C6, $C6, $FE, $C6, $C6, $C6, $00), // 0x48 'H'
    ($3C, $18, $18, $18, $18, $18, $3C, $00), // 0x49 'I'
    ($1E, $0C, $0C, $0C, $CC, $CC, $78, $00), // 0x4A 'J'
    ($E6, $66, $6C, $78, $6C, $66, $E6, $00), // 0x4B 'K'
    ($F0, $60, $60, $60, $62, $66, $FE, $00), // 0x4C 'L'
    ($C6, $EE, $FE, $FE, $D6, $C6, $C6, $00), // 0x4D 'M'
    ($C6, $E6, $F6, $DE, $CE, $C6, $C6, $00), // 0x4E 'N'
    ($7C, $C6, $C6, $C6, $C6, $C6, $7C, $00), // 0x4F 'O'
    ($FC, $66, $66, $7C, $60, $60, $F0, $00), // 0x50 'P'
    ($7C, $C6, $C6, $C6, $D6, $DE, $7C, $06), // 0x51 'Q'
    ($FC, $66, $66, $7C, $6C, $66, $E6, $00), // 0x52 'R'
    ($7C, $C6, $60, $38, $0C, $C6, $7C, $00), // 0x53 'S'
    ($7E, $7E, $5A, $18, $18, $18, $3C, $00), // 0x54 'T'
    ($C6, $C6, $C6, $C6, $C6, $C6, $7C, $00), // 0x55 'U'
    ($C6, $C6, $C6, $C6, $C6, $6C, $38, $00), // 0x56 'V'
    ($C6, $C6, $C6, $D6, $FE, $EE, $C6, $00), // 0x57 'W'
    ($C6, $C6, $6C, $38, $6C, $C6, $C6, $00), // 0x58 'X'
    ($66, $66, $66, $3C, $18, $18, $3C, $00), // 0x59 'Y'
    ($FE, $C6, $8C, $18, $32, $66, $FE, $00), // 0x5A 'Z'
    ($3C, $30, $30, $30, $30, $30, $3C, $00), // 0x5B '['
    ($C0, $60, $30, $18, $0C, $06, $02, $00), // 0x5C '\'
    ($3C, $0C, $0C, $0C, $0C, $0C, $3C, $00), // 0x5D ']'
    ($10, $38, $6C, $C6, $00, $00, $00, $00), // 0x5E '^'
    ($00, $00, $00, $00, $00, $00, $00, $FF), // 0x5F '_'
    ($30, $18, $0C, $00, $00, $00, $00, $00), // 0x60 '`'
    ($00, $00, $78, $0C, $7C, $CC, $76, $00), // 0x61 'a'
    ($E0, $60, $7C, $66, $66, $66, $DC, $00), // 0x62 'b'
    ($00, $00, $7C, $C6, $C0, $C6, $7C, $00), // 0x63 'c'
    ($1C, $0C, $7C, $CC, $CC, $CC, $76, $00), // 0x64 'd'
    ($00, $00, $7C, $C6, $FE, $C0, $7C, $00), // 0x65 'e'
    ($3C, $66, $60, $F8, $60, $60, $F0, $00), // 0x66 'f'
    ($00, $00, $76, $CC, $CC, $7C, $0C, $F8), // 0x67 'g'
    ($E0, $60, $6C, $76, $66, $66, $E6, $00), // 0x68 'h'
    ($18, $00, $38, $18, $18, $18, $3C, $00), // 0x69 'i'
    ($06, $00, $06, $06, $06, $66, $66, $3C), // 0x6A 'j'
    ($E0, $60, $66, $6C, $78, $6C, $E6, $00), // 0x6B 'k'
    ($38, $18, $18, $18, $18, $18, $3C, $00), // 0x6C 'l'
    ($00, $00, $EC, $FE, $D6, $D6, $C6, $00), // 0x6D 'm'
    ($00, $00, $DC, $66, $66, $66, $66, $00), // 0x6E 'n'
    ($00, $00, $7C, $C6, $C6, $C6, $7C, $00), // 0x6F 'o'
    ($00, $00, $DC, $66, $66, $7C, $60, $F0), // 0x70 'p'
    ($00, $00, $76, $CC, $CC, $7C, $0C, $1E), // 0x71 'q'
    ($00, $00, $DC, $76, $60, $60, $F0, $00), // 0x72 'r'
    ($00, $00, $7E, $C0, $7C, $06, $FC, $00), // 0x73 's'
    ($30, $30, $FC, $30, $30, $36, $1C, $00), // 0x74 't'
    ($00, $00, $CC, $CC, $CC, $CC, $76, $00), // 0x75 'u'
    ($00, $00, $C6, $C6, $C6, $6C, $38, $00), // 0x76 'v'
    ($00, $00, $C6, $D6, $D6, $FE, $6C, $00), // 0x77 'w'
    ($00, $00, $C6, $6C, $38, $6C, $C6, $00), // 0x78 'x'
    ($00, $00, $C6, $C6, $C6, $7E, $06, $FC), // 0x79 'y'
    ($00, $00, $FE, $8C, $18, $32, $FE, $00), // 0x7A 'z'
    ($0E, $18, $18, $70, $18, $18, $0E, $00), // 0x7B '{'
    ($18, $18, $18, $00, $18, $18, $18, $00), // 0x7C '|'
    ($70, $18, $18, $0E, $18, $18, $70, $00), // 0x7D '}'
    ($76, $DC, $00, $00, $00, $00, $00, $00)  // 0x7E '~'
  );

  WIN_ID_FILER    = 2;
  BTN_ID_DELETE   = 98;
  BTN_ID_REFRESH  = 99;
  BTN_ID_FILEBASE = 100;
  MAX_FILER_BTNS  = 4; // Delete 分で固定ボタンが2個になるため、MAX_BUTTONS の上限に注意

var
  SelectedFileSlot: Integer = -1;

var
  Con: TConsole;
  CmdBuf: array [0..127] of AnsiChar;

  PrevMouseX: Integer = -1;
  PrevMouseY: Integer = -1;

  GuiCanvas: TCanvas;
  WinMgr: TWindowManager;

function PP(const str: string): PAnsiChar; inline;
var
  data: AnsiString;
begin
  data:=str;
  result:=PAnsiChar(data);
end;

function MakeColor(PixelFormat: Cardinal; R, G, B: Byte): Cardinal;
begin
  if PixelFormat = PixelRedGreenBlueReserved8BitPerColor then
    Result := Cardinal(R) or (Cardinal(G) shl 8) or (Cardinal(B) shl 16)
  else
    Result := Cardinal(B) or (Cardinal(G) shl 8) or (Cardinal(R) shl 16);
end;

// バックバッファの該当領域（12x12）を実画面へ戻してカーソルを消す
procedure RestoreMouseBg(MX, MY: Integer);
var
  DX, DY, SX, SY: Integer;
  Dst, Src: PCardinal;
begin
  if (MX < 0) or (MY < 0) then
    Exit;
  for DY := 0 to 11 do
  begin
    SY := MY + DY;
    if (SY < 0) or (SY >= Integer(Con.Height)) then
      Continue;
    for DX := 0 to 11 do
    begin
      SX := MX + DX;
      if (SX < 0) or (SX >= Integer(Con.Width)) then
        Continue;
      Src := Con.BackBuf;
      Inc(Src, SY * Integer(Con.Stride) + SX);
      Dst := Con.HWFB;
      Inc(Dst, SY * Integer(Con.Stride) + SX);
      Dst^ := Src^;
    end;
  end;
end;

// 実画面（HWFB）上にマウスカーソル（白い矢印／クリック時は赤）を描く
procedure DrawMouseCursor(MX, MY: Integer; Buttons: Byte);
const
  CursorShape: array[0..11] of Word = (
    %100000000000,
    %110000000000,
    %111000000000,
    %111100000000,
    %111110000000,
    %111111000000,
    %111111100000,
    %111111110000,
    %111110000000,
    %110110000000,
    %100011000000,
    %000011000000
  );
var
  DX, DY, SX, SY: Integer;
  Color: Cardinal;
  Dst: PCardinal;
begin
  RestoreMouseBg(PrevMouseX, PrevMouseY);

  if (Buttons and $01) <> 0 then
    Color := MakeColor(Con.PixelFormat, 255, 80, 80)   // 左クリック中は赤
  else if (Buttons and $02) <> 0 then
    Color := MakeColor(Con.PixelFormat, 80, 255, 80)   // 右クリック中は緑
  else
    Color := MakeColor(Con.PixelFormat, 255, 255, 255); // 通常は白

  for DY := 0 to 11 do
  begin
    SY := MY + DY;
    if (SY < 0) or (SY >= Integer(Con.Height)) then
      Continue;
    for DX := 0 to 11 do
    begin
      SX := MX + DX;
      if (SX < 0) or (SX >= Integer(Con.Width)) then
        Continue;
      if (CursorShape[DY] and (1 shl (11 - DX))) <> 0 then
      begin
        Dst := Con.HWFB;
        Inc(Dst, SY * Integer(Con.Stride) + SX);
        Dst^ := Color;
      end;
    end;
  end;

  PrevMouseX := MX;
  PrevMouseY := MY;
end;

// 安全な高速メモリコピー（8バイト単位の純粋なPascal実装）
procedure FastCopyBytes(Dst, Src: Pointer; ByteCount: NativeUInt);
var
  QWordCount, RemBytes: NativeUInt;
  D64, S64: PUInt64;
  D8, S8: PByte;
begin
  QWordCount := ByteCount shr 3;
  RemBytes := ByteCount and 7;

  D64 := PUInt64(Dst);
  S64 := PUInt64(Src);
  while QWordCount > 0 do
  begin
    D64^ := S64^;
    Inc(D64);
    Inc(S64);
    Dec(QWordCount);
  end;

  if RemBytes > 0 then
  begin
    D8 := PByte(D64);
    S8 := PByte(S64);
    while RemBytes > 0 do
    begin
      D8^ := S8^;
      Inc(D8);
      Inc(S8);
      Dec(RemBytes);
    end;
  end;
end;

// バックバッファの内容をVRAM（実画面）へ一括転送
procedure ConsoleFlush;
begin
  if (Con.BackBuf <> nil) and (Con.HWFB <> nil) then
    FastCopyBytes(Con.HWFB, Con.BackBuf, Con.BufferBytes);
  if PrevMouseX >= 0 then DrawMouseCursor(PrevMouseX, PrevMouseY, 0);
end;

// 画面を背景色で塗りつぶし（64bit単位で高速クリア）
procedure ConsoleClear;
var
  TotalQWords: NativeUInt;
  Color64: UInt64;
  P: PUInt64;
begin
  Color64 := UInt64(Con.BgColor) or (UInt64(Con.BgColor) shl 32);
  TotalQWords := Con.BufferBytes shr 3;
  P := PUInt64(Con.FB);

  while TotalQWords > 0 do
  begin
    P^ := Color64;
    Inc(P);
    Dec(TotalQWords);
  end;

  Con.CursorX := 0;
  Con.CursorY := 0;
end;

// バックバッファ上の1行分（FONT_H スキャンライン）を高速スクロール
procedure ConsoleScroll;
var
  TotalTextHeight, RowBytes, Y, X: Cardinal;
  DstRow, SrcRow, ClearPtr: PCardinal;
begin
  TotalTextHeight := Con.Rows * FONT_H;
  if TotalTextHeight <= FONT_H then
    Exit;

  RowBytes := Con.Cols * FONT_W * 4;

  // 2行目以降を1行分上へ高速コピー
  for Y := 0 to TotalTextHeight - FONT_H - 1 do
  begin
    DstRow := Con.FB;
    Inc(DstRow, (MARGIN_Y + Y) * Con.Stride + MARGIN_X);
    SrcRow := Con.FB;
    Inc(SrcRow, (MARGIN_Y + Y + FONT_H) * Con.Stride + MARGIN_X);
    FastCopyBytes(DstRow, SrcRow, RowBytes);
  end;

  // 最下行を背景色で消去
  for Y := TotalTextHeight - FONT_H to TotalTextHeight - 1 do
  begin
    ClearPtr := Con.FB;
    Inc(ClearPtr, (MARGIN_Y + Y) * Con.Stride + MARGIN_X);
    for X := 0 to Con.Cols * FONT_W - 1 do
    begin
      ClearPtr^ := Con.BgColor;
      Inc(ClearPtr);
    end;
  end;
end;

procedure ConsoleInit(BootInfo: PBootInfo; FgR, FgG, FgB, BgR, BgG, BgB: Byte);
var
  NeededPages: UInt64;
begin
  Con.HWFB := PCardinal(BootInfo^.FrameBufferBase);
  Con.Width := BootInfo^.HorizontalResolution;
  Con.Height := BootInfo^.VerticalResolution;
  Con.Stride := BootInfo^.PixelsPerScanLine;
  Con.PixelFormat := BootInfo^.PixelFormat;
  Con.BufferBytes := NativeUInt(Con.Height) * NativeUInt(Con.Stride) * 4;

  // 物理メモリマネージャから1画面分の連続RAMを確保
  NeededPages := (Con.BufferBytes + PAGE_SIZE - 1) div PAGE_SIZE;
  Con.BackBuf := PCardinal(AllocPages(NeededPages));

  // 確保に成功すれば BackBuf を描画先に、失敗時は VRAM 直書きにフォールバック
  if Con.BackBuf <> nil then
    Con.FB := Con.BackBuf
  else
    Con.FB := Con.HWFB;

  Con.Cols := (Con.Width - MARGIN_X * 2) div FONT_W;
  Con.Rows := (Con.Height - MARGIN_Y * 2) div FONT_H;
  Con.FgColor := MakeColor(Con.PixelFormat, FgR, FgG, FgB);
  Con.BgColor := MakeColor(Con.PixelFormat, BgR, BgG, BgB);
  ConsoleClear;
end;

procedure DrawGlyph(Col, Row: Cardinal; Ch: AnsiChar);
var
  GlyphIdx, Bits: Byte;
  GY, GX, BaseX, BaseY: Cardinal;
  PixelPtr: PCardinal;
begin
  GlyphIdx := Ord(Ch);
  if (GlyphIdx < $20) or (GlyphIdx > $7E) then
    GlyphIdx := Ord('?');

  BaseX := MARGIN_X + Col * FONT_W;
  BaseY := MARGIN_Y + Row * FONT_H;

  for GY := 0 to FONT_H - 1 do
  begin
    Bits := Font8x8[GlyphIdx, GY];
    PixelPtr := Con.FB;
    Inc(PixelPtr, (BaseY + GY) * Con.Stride + BaseX);
    for GX := 0 to FONT_W - 1 do
    begin
      if (Bits and ($80 shr GX)) <> 0 then
        PixelPtr^ := Con.FgColor
      else
        PixelPtr^ := Con.BgColor;
      Inc(PixelPtr);
    end;
  end;
end;

procedure DrawCharPx(PX, PY: Integer; Ch: AnsiChar; FgColor, BgColor: Cardinal);
var
  GlyphIdx, Bits: Byte;
  GY, GX, SX, SY: Integer;
  PixelPtr: PCardinal;
begin
  GlyphIdx := Ord(Ch);
  if (GlyphIdx < $20) or (GlyphIdx > $7E) then
    GlyphIdx := Ord('?');

  for GY := 0 to FONT_H - 1 do
  begin
    SY := PY + GY;
    if (SY < 0) or (SY >= Integer(Con.Height)) then
      Continue;
    Bits := Font8x8[GlyphIdx, GY];
    for GX := 0 to FONT_W - 1 do
    begin
      SX := PX + GX;
      if (SX < 0) or (SX >= Integer(Con.Width)) then
        Continue;
      PixelPtr := Con.FB;
      Inc(PixelPtr, SY * Integer(Con.Stride) + SX);
      if (Bits and ($80 shr GX)) <> 0 then
        PixelPtr^ := FgColor
      else
        PixelPtr^ := BgColor;
    end;
  end;
end;

procedure ConsoleBackspace;
begin
  if Con.CursorX > 0 then
  begin
    Dec(Con.CursorX);
    DrawGlyph(Con.CursorX, Con.CursorY, ' ');
  end;
end;

procedure ConsoleNewLine;
begin
  Con.CursorX := 0;
  Inc(Con.CursorY);
  if Con.CursorY >= Con.Rows then
  begin
    ConsoleScroll;
    Con.CursorY := Con.Rows - 1;
  end;
end;


procedure ConsolePutChar(Ch: AnsiChar);
begin
  case Ch of
    #8:  ConsoleBackspace;
    #13: Con.CursorX := 0;
    #10: ConsoleNewLine;
  else
    DrawGlyph(Con.CursorX, Con.CursorY, Ch);
    Inc(Con.CursorX);
    if Con.CursorX >= Con.Cols then
      ConsoleNewLine;
  end;
end;

procedure ConsoleWrite(const param: AnsiString);
var
  S: PAnsiChar;
begin
  S:=PAnsiChar(param);
  if S = nil then
    Exit;
  while S^ <> #0 do
  begin
    ConsolePutChar(S^);
    Inc(S);
  end;
end;

procedure ConsoleWriteln(const S: AnsiString);
begin
  ConsoleWrite(S);
  ConsoleNewLine;
end;

procedure ConsoleWriteHex(Value: UInt64);
const
  HexDigits: array[0..15] of AnsiChar = '0123456789ABCDEF';
var
  I: Integer;
  Nibble: Byte;
begin
  ConsoleWrite('0x');
  for I := 15 downto 0 do
  begin
    Nibble := (Value shr (I * 4)) and $0F;
    ConsolePutChar(HexDigits[Nibble]);
  end;
end;

procedure ConsoleWriteSafe(S: PAnsiChar; MaxLen: Integer);
var
  Count: Integer;
begin
  if S = nil then
    Exit;
  Count := 0;
  while (S^ <> #0) and (Count < MaxLen) do
  begin
    ConsolePutChar(S^);
    Inc(S);
    Inc(Count);
  end;
end;

// ローカル配列を使わず上位桁から直接出力する 10進数表示
procedure ConsoleWriteDec(Value: UInt64);
var
  Divisor: UInt64;
  Digit: Byte;
  Started: Boolean;
begin
  if Value = 0 then
  begin
    ConsolePutChar('0');
    Exit;
  end;

  Divisor := 10000000000000000000; // 10^19 (UInt64の最大桁)
  Started := False;

  while Divisor > 0 do
  begin
    Digit := Byte(Value div Divisor);
    if (Digit > 0) or Started then
    begin
      ConsolePutChar(AnsiChar(Ord('0') + Digit));
      Started := True;
    end;
    Value := Value mod Divisor;
    Divisor := Divisor div 10;
  end;
end;

procedure PopulateFilerWindow(var W: TWindow); forward;

procedure OnWindowButtonClick(WinId, BtnId: Integer);
var
  I: Integer;
begin
  case BtnId of
    1: // 「Msg」ボタン: クリックしたウィンドウの文言を切り替える
      begin
        for I := 0 to WinMgr.Count - 1 do
          if WinMgr.Wins[I].Id = WinId then
          begin
            WinMgr.Wins[I].Line2 := PP('Button clicked!');
            Break;
          end;
      end;

    2: // 「Close」ボタン: そのウィンドウを非表示にする
      for I := 0 to WinMgr.Count - 1 do
        if WinMgr.Wins[I].Id = WinId then
        begin
          WinMgr.Wins[I].Visible := False;
          Break;
      end;

    3: // 「Reboot」ボタン: システム再起動
      SystemReboot;
    BTN_ID_REFRESH:
      begin
        SelectedFileSlot := -1;
        for I := 0 to WinMgr.Count - 1 do
          if WinMgr.Wins[I].Id = WinId then
          begin
            PopulateFilerWindow(WinMgr.Wins[I]);
            Break;
          end;
      end;
    BTN_ID_DELETE:
      begin
        for I := 0 to WinMgr.Count - 1 do
          if WinMgr.Wins[I].Id = WinId then
          begin
            if (FS.Files <> nil) and
               (SelectedFileSlot >= 0) and (SelectedFileSlot < MAX_FILES) and
               FS.Files^[SelectedFileSlot].Used then
            begin
              if FS.Delete(@FS.Files^[SelectedFileSlot].Name[0]) then
              begin
                SelectedFileSlot := -1;
                PopulateFilerWindow(WinMgr.Wins[I]);
                WinMgr.Wins[I].Line1 := PP('File deleted.');
                WinMgr.Wins[I].Line2 := PP('');
              end
              else
                WinMgr.Wins[I].Line2 := PP('Delete failed.');
            end
            else
              WinMgr.Wins[I].Line1 := PP('Select a file first.');
            Break;
          end;
      end;
    else
      if (WinId = WIN_ID_FILER) and (BtnId >= BTN_ID_FILEBASE) then
      begin
        var SlotIdx := BtnId - BTN_ID_FILEBASE;
        if (FS.Files <> nil) and (SlotIdx >= 0) and (SlotIdx < MAX_FILES) and FS.Files^[SlotIdx].Used then
        begin
          var FileSize: Cardinal;
          var ContentPtr := FS.ReadPtr(@FS.Files^[SlotIdx].Name[0], FileSize);
          SelectedFileSlot:=SlotIdx;
          for I := 0 to WinMgr.Count - 1 do
            if WinMgr.Wins[I].Id = WinId then
            begin
              WinMgr.Wins[I].Line1 := @FS.Files^[SlotIdx].Name[0];
              if ContentPtr <> nil then
                WinMgr.Wins[I].Line2 := ContentPtr
              else
                WinMgr.Wins[I].Line2 := PP('(empty)');
              Break;
            end;
        end;
      end;
  end;
end;

procedure PopulateFilerWindow(var W: TWindow);
var
  I, Shown: Integer;
begin
  W.ClearButtons;
  W.AddButton(BTN_ID_REFRESH, 16, 122, 88, 26, PP('Refresh'), @OnWindowButtonClick);
  W.AddButton(BTN_ID_DELETE,  112, 122, 88, 26, PP('Delete'),  @OnWindowButtonClick);

  if FS.Files = nil then
  begin
    W.Line1 := PP('RamFS not initialized.');
    W.Line2 := PP('');
    Exit;
  end;

  Shown := 0;
  for I := 0 to MAX_FILES - 1 do
  begin
    if FS.Files^[I].Used then
    begin
      W.AddButton(
        BTN_ID_FILEBASE + I,
        16,
        32 + Shown * 22,
        140,
        20,
        @FS.Files^[I].Name[0],
        @OnWindowButtonClick
      );
      Inc(Shown);
      if Shown >= MAX_FILER_BTNS then
        Break;
    end;
  end;

  if Shown = 0 then
    W.Line1 := PP('(No files)')
  else
    W.Line1 := PP('Click a file button.');
  W.Line2 := PP('');
end;

procedure RunGuiDemo;
var
  bool: Boolean;
  W: TWindow;
  Kind: Byte;
  Ch: AnsiChar;
  MState: TMouseState;
  PrevButtons: Byte;
  NeedRedraw: Boolean;
  DesktopColor: Cardinal;
  LastSec, CurSec: UInt64;
  DT: TRtcDateTime;
  ClockBuf: array[0..19] of AnsiChar;
begin
  GuiCanvas.Init(Con.BackBuf, Con.Width, Con.Height, Con.Stride, @DrawCharPx);
  WinMgr.Clear;

  DesktopColor := MakeColor(Con.PixelFormat, 20, 60, 100);

  W.Id := 0;
  W.X := 80;  W.Y := 60;  W.W := 320; W.H := 160;
  W.Title := PP('Window 1');
  W.Line1 := PP('DelphiOS OOP-Style GUI');
  W.Line2 := PP('Click to bring to front.');
  W.TitleHeight := 22;
  W.BodyColor := MakeColor(Con.PixelFormat, 235, 238, 242);
  W.ActiveTitleColor := MakeColor(Con.PixelFormat, 30, 90, 160);
  W.InactiveTitleColor := MakeColor(Con.PixelFormat, 90, 105, 120);
  W.BorderColor := MakeColor(Con.PixelFormat, 255, 255, 255);
  W.TextColor := MakeColor(Con.PixelFormat, 20, 20, 20);
  W.Visible := True;
  W.ClearButtons;
  W.AddButton(1, 16, 80, 88, 28, PP('Click'), @OnWindowButtonClick);
  W.AddButton(2, 116, 80, 88, 28, PP('Close'), @OnWindowButtonClick);
  W.AddButton(3, 216, 80, 88, 28, PP('Reboot'), @OnWindowButtonClick);
  WinMgr.Add(W);

  W.Id := 1;
  W.X := 220; W.Y := 140;
  W.Title := PP('Window 2');
  W.Line1 := PP('Drag title bar to move.');
  W.Line2 := PP('Click [X] to hide window.');
  W.ActiveTitleColor := MakeColor(Con.PixelFormat, 20, 120, 90);
  W.ClearButtons;
  WinMgr.Add(W);

  W.Id := WIN_ID_FILER;
  W.X := 320; W.Y := 90; W.W := 360; W.H := 200;
  W.Title := PP('RamFS Filer');
  W.ActiveTitleColor := MakeColor(Con.PixelFormat, 140, 80, 20);
  W.Visible := True;
  SelectedFileSlot:=-1;
  PopulateFilerWindow(W);
  WinMgr.Add(W);


  PrevButtons := 0;
  MState.X := Con.Width div 2;
  MState.Y := Con.Height div 2;
  MState.Buttons := 0;

  LastSec := UptimeSeconds;
  RtcRead(DT);
  RtcFormatDateTime(DT, @ClockBuf[0]);
  WinMgr.ClockText := @ClockBuf[0];


  PrevMouseX := -1;
  PrevMouseY := -1;

  // 初回描画
  WinMgr.DrawAll(GuiCanvas,DeskTopColor);
  ConsoleFlush;
  DrawMouseCursor(MState.X, MState.Y, MState.Buttons);

  while true do
  begin
    CurSec := UptimeSeconds;
    if CurSec <> LastSec then
    begin
      LastSec := CurSec;
      RtcRead(DT);
      RtcUtcToJst(DT);
      RtcFormatDateTime(DT, @ClockBuf[0]);
      WinMgr.ClockText := @ClockBuf[0];
      PrevMouseX := -1;
      PrevMouseY := -1;
      WinMgr.DrawAll(GuiCanvas, DesktopColor);
      ConsoleFlush;
      DrawMouseCursor(MState.X, MState.Y, MState.Buttons);
    end;

    Kind := PS2DataKind;
    if Kind = 2 then
    begin
      if MousePoll(MState) then
      begin
        NeedRedraw := WinMgr.UpdateMouse(GuiCanvas, MState.X, MState.Y, MState.Buttons, PrevButtons, bool);
        PrevButtons := MState.Buttons;

        if bool then
          Exit;

        if NeedRedraw then
        begin
          PrevMouseX := -1; // 画面全体を描き直した直後は古い位置の復元をスキップ
          PrevMouseY := -1;
          WinMgr.DrawAll(GuiCanvas,DesktopColor);
          ConsoleFlush;
        end;

        DrawMouseCursor(MState.X, MState.Y, MState.Buttons);
      end;
    end
    else if Kind = 1 then
    begin
      Ch := KbdReadChar;
      if Ch = #27 then // ESCキーで終了してシェルに戻る
        Break;
    end
    else
      pause;
  end;

  // シェルに戻る前に画面をクリア
  PrevMouseX := -1;
  PrevMouseY := -1;
  ConsoleClear;
  ConsoleFlush;
end;

procedure OnCpuException(Vector, ErrorCode, RipAddr: UInt64);
var
  I: Integer;
  CodePtr: PByte;
begin
  ConsoleWriteln('');
  ConsoleWriteln('*** CPU EXCEPTION ***');
  ConsoleWrite('Vector     : ');
  ConsoleWriteDec(Vector);
  ConsoleWriteln('');
  ConsoleWrite('Error Code : ');
  ConsoleWriteHex(ErrorCode);
  ConsoleWriteln('');
  ConsoleWrite('RIP        : ');
  ConsoleWriteHex(RipAddr);
  ConsoleWriteln('');
  ConsoleFlush;

  // 既存の Vector / Error Code / RIP 表示のあと
  ConsoleWrite('Bytes      : ');
  CodePtr := PByte(RipAddr);
  for I := 0 to 15 do
  begin
    ConsoleWriteHex(CodePtr^); // 1バイト表示用ヘルパーがあればそれを使用
    ConsolePutChar(' ');
    Inc(CodePtr);
  end;
  ConsoleWriteln('');
  ConsoleFlush;
end;

procedure PrintMemorySummary(BootInfo: PBootInfo);
var
  CurPtr, EndPtr: PByte;
  Desc: PEFI_MEMORY_DESCRIPTOR;
  ShownCount: Integer;
  P1, P2: Pointer;
begin
  PhysMemInit(BootInfo^.MemoryMap, BootInfo^.MemoryMapSize, BootInfo^.DescriptorSize);

  ConsoleWrite('[1] Total RAM        : ');
  ConsoleWriteDec(MemStats.TotalRamPages div 256); // 1MB = 256ページ
  ConsoleWriteln(' MB');

  ConsoleWrite('[2] Usable Free RAM  : ');
  ConsoleWriteDec(MemStats.FreePages div 256);
  ConsoleWrite(' MB (');
  ConsoleWriteDec(MemStats.FreePages);
  ConsoleWriteln(' pages)');

  ConsoleWrite('[3] Bitmap Location  : ');
  ConsoleWriteHex(MemStats.BitmapPhysAddr);
  ConsoleWrite(' (');
  ConsoleWriteDec(MemStats.BitmapSizeBytes);
  ConsoleWriteln(' bytes)');
  ConsoleWriteln('');

  ConsoleWriteln('[4] Conventional Memory Regions:');
  CurPtr := PByte(BootInfo^.MemoryMap);
  EndPtr := CurPtr + BootInfo^.MemoryMapSize;
  ShownCount := 0;

  while (CurPtr < EndPtr) and (ShownCount < 10) do
  begin
    Desc := PEFI_MEMORY_DESCRIPTOR(CurPtr);
    if Desc^.MemType = EfiConventionalMemory then
    begin
      ConsoleWrite('  Base: ');
      ConsoleWriteHex(Desc^.PhysicalStart);
      ConsoleWrite(' | Pages: ');
      ConsoleWriteDec(Desc^.NumberOfPages);
      ConsoleWrite(' (');
      ConsoleWriteDec(Desc^.NumberOfPages * 4);
      ConsoleWriteln(' KB)');
      Inc(ShownCount);
    end;
    Inc(CurPtr, BootInfo^.DescriptorSize);
  end;

  ConsoleWriteln('');
  ConsoleWriteln('[5] Page Allocator Test:');
  P1 := AllocPage;
  P2 := AllocPage;
  ConsoleWrite('  AllocPage #1 : ');
  ConsoleWriteHex(UInt64(P1));
  ConsoleWriteln('');

  ConsoleWrite('  AllocPage #2 : ');
  ConsoleWriteHex(UInt64(P2));
  ConsoleWriteln('');

  FreePage(P1);
  P1 := AllocPage;
  ConsoleWrite('  Re-Alloc #1  : ');
  ConsoleWriteHex(UInt64(P1));
  ConsoleWriteln('');
end;

function StrEqual(A, B: PAnsiChar): Boolean;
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

function StrStartsWith(S, Prefix: PAnsiChar): Boolean;
begin
  while Prefix^ <> #0 do
  begin
    if S^ <> Prefix^ then
      Exit(False);
    Inc(S);
    Inc(Prefix);
  end;
  Result := True;
end;

procedure ExecuteCommand;
begin
  if CmdBuf[0] = #0 then
    Exit;

  if StrEqual(@CmdBuf, PP('help')) then
  begin
    ConsoleWriteln('Available commands:');
    ConsoleWriteln('  help        - Show this help message');
    ConsoleWriteln('  mem         - Show physical memory statistics');
    ConsoleWriteln('  clear       - Clear the screen');
    ConsoleWriteln('  echo <text> - Print text to console');
    ConsoleWriteln('  reboot      - Reboot the system');
    ConsoleWriteln('  halt        - Halt the CPU');
  end
  else if StrEqual(@CmdBuf, PP('mem')) then
  begin
    ConsoleWrite('Total RAM    : ');
    ConsoleWriteDec(MemStats.TotalRamPages div 256);
    ConsoleWriteln(' MB');
    ConsoleWrite('Free RAM     : ');
    ConsoleWriteDec(MemStats.FreePages div 256);
    ConsoleWrite(' MB (');
    ConsoleWriteDec(MemStats.FreePages);
    ConsoleWriteln(' pages)');
    ConsoleWrite('Bitmap Addr  : ');
    ConsoleWriteHex(MemStats.BitmapPhysAddr);
    ConsoleWriteln('');
    ConsoleWrite('BackBuf Addr : ');
    ConsoleWriteHex(UInt64(Con.BackBuf));
    ConsoleWriteln('');
  end
  else if StrEqual(@CmdBuf, PP('clear')) then
    ConsoleClear
  else if StrStartsWith(@CmdBuf, PP('echo ')) then
  begin
    ConsoleWriteSafe(@CmdBuf[5],122);
    ConsoleNewLine;
  end
  else if StrEqual(@CmdBuf, PP('reboot')) then
  begin
    ConsoleWriteln('Rebooting...');
    ConsoleFlush;
    SystemReboot;
  end
  else if StrEqual(@CmdBuf, PP('halt')) then
  begin
    ConsoleWriteln('System halted.');
    ConsoleFlush;
    forever;
  end
  else if StrEqual(@CmdBuf[0], PP('ls')) then
  begin
    if FS.Files <> nil then
      for var I := 0 to MAX_FILES - 1 do
        if FS.Files^[I].Used then
        begin
          ConsoleWriteSafe(@FS.Files^[I].Name[0], MAX_NAME_LEN);
          ConsoleWrite('  ');
          ConsoleWriteDec(FS.Files^[I].Size);
          ConsoleWriteln(' bytes');
        end;
  end
  else if StrStartsWith(@CmdBuf[0], PP('cat ')) then
  begin
    var FileSize: Cardinal;
    var P := FS.ReadPtr(@CmdBuf[4], FileSize);
    if P <> nil then
    begin
      ConsoleWriteSafe(P, Integer(FileSize));
      ConsoleNewLine;
    end
    else
      ConsoleWriteln('File not found.');
  end
  else if StrStartsWith(@CmdBuf[0], PP('rm ')) then
  begin
    if FS.Delete(@CmdBuf[3]) then
      ConsoleWriteln('Deleted.')
    else
      ConsoleWriteln('File not found.');
  end
  else if StrStartsWith(@CmdBuf[0], PP('write ')) then
  begin
    var NamePtr, TextPtr: PAnsiChar;
    NamePtr := @CmdBuf[6]; // 'write ' (6文字) の直後がファイル名先頭

    // ファイル名の後ろの最初のスペースを探す
    var I := 6;
    while (CmdBuf[I] <> #0) and (CmdBuf[I] <> ' ') do
      Inc(I);

    if CmdBuf[I] = ' ' then
    begin
      CmdBuf[I] := #0; // ファイル名を NULL 終端で区切る
      TextPtr := @CmdBuf[I + 1];
    end
    else
      TextPtr := PP(''); // テキスト省略時は空ファイル

    if NamePtr^ = #0 then
      ConsoleWriteln('Usage: write <filename> <text>')
    else if FS.WriteText(NamePtr, TextPtr) then
      ConsoleWriteln('Saved.')
    else
      ConsoleWriteln('Failed to write file (FS full or not init).');
  end
  else if StrEqual(@CmdBuf[0], PP('gui')) then
    RunGuiDemo
  else
  begin
    ConsoleWrite('Unknown command: ');
    ConsoleWriteSafe(@CmdBuf,127);
    ConsoleNewLine;
    ConsoleWriteln('Type "help" for available commands.');
  end;

end;

procedure KernelEntry(BootInfo: PBootInfo); forward;

procedure RunMiniShell;
var
  Len: Integer;
  Ch: AnsiChar;

  Kind: Byte;
  MState: TMouseState;
begin
  ConsoleWriteln('');
  ConsoleWriteln('Welcome to DelphiOS Mini Shell! Type "help" for commands.');

  while True do
  begin
    ConsoleWrite('delphi> ');
    ConsoleFlush;

    Len := 0;
    CmdBuf[0] := #0;

    while True do
    begin
      Kind := PS2DataKind;

      if Kind = 2 then
      begin
        // マウスデータが届いたらカーソルを更新
        if MousePoll(MState) then
          DrawMouseCursor(MState.X, MState.Y, MState.Buttons);
        Continue;
      end
      else if Kind = 1 then
      begin
        // キーボードデータが届いたときだけ読み取る（即座に返る）
        Ch := KbdReadChar;
        // 既存の Enter / Backspace / 通常文字処理...

        if (Ch = #10)or(Ch = #13) then // Enter
        begin
          CmdBuf[Len] := #0;
          ConsoleNewLine;
          ConsoleFlush;
          Break;
        end
        else if Ch = #8 then // Backspace
        begin
          if Len > 0 then
          begin
            Dec(Len);
            CmdBuf[Len] := #0;
            ConsoleBackspace;
            ConsoleFlush;
          end;
        end
        else if (Ch >= ' ') and (Ch <= '~') and (Len < 127) then
        begin
          CmdBuf[Len] := Ch;
          Inc(Len);
          ConsolePutChar(Ch);
          ConsoleFlush;
        end;
      end
      else
        pause;
    end;

    ExecuteCommand;
    ConsoleFlush;
  end;
end;

procedure KernelMain(BootInfo: PBootInfo); stdcall;
var
  I: integer;
begin
  cli;

  if (BootInfo = nil) or (BootInfo^.FrameBufferBase = 0) then
    err_halt;

  // 1. バックバッファを確保できるよう、先に物理メモリマネージャを初期化
  PhysMemInit(BootInfo^.MemoryMap, BootInfo^.MemoryMapSize, BootInfo^.DescriptorSize);

  // 2. RAMバックバッファ付きコンソールを初期化
  ConsoleInit(BootInfo, 255, 255, 255, 15, 50, 85);
  MouseInit(con.Width,con.Height);

  FS.Init;
  FS.WriteText(PP('readme.txt'), PP('Welcome to DelphiOS RamFS!'));
  FS.WriteText(PP('hello.txt'),  PP('Hello from bare-metal Delphi.'));

  IdtInit(@OnCpuException);

  PicInit;
  PitInit(TIMER_HZ);
  sti;

  ConsoleWriteln('====================================================');
  ConsoleWriteln(' Pure Delphi 64-bit OS Kernel - Fast Double Buffer');
  ConsoleWriteln('====================================================');
  ConsoleWriteln('');

  ConsoleWrite('BackBuffer Addr  : ');
  ConsoleWriteHex(UInt64(Con.BackBuf));
  ConsoleWriteln('');

  ConsoleWrite('Buffer Size      : ');
  ConsoleWriteDec(Con.BufferBytes div 1024);
  ConsoleWriteln(' KB');

  ConsoleWrite('Free RAM Remain  : ');
  ConsoleWriteDec(MemStats.FreePages div 256);
  ConsoleWriteln(' MB');
  ConsoleWriteln('');

  // 以前は重かった150行スクロールを一気に描画
  for I := 1 to 150 do
  begin
    ConsoleWrite('Fast BackBuffer scroll log line #');
    ConsoleWriteDec(I);
    ConsoleWriteln(' - OK');
  end;

  // 3. 完成した画面をVRAMへ一括転送
  ConsoleFlush;

  RunMiniShell;

  loop;
end;

// Pe2Bin.exe / BootLoader から直接ジャンプされる純粋アセンブラ入口
procedure KernelEntry(BootInfo: PBootInfo);
asm
  .NOFRAME
  cli
  and rsp, -16      // RSP を確実に 16バイト境界 (mod 16 = 0) へ揃える
  sub rsp, 32       // Win64 ABI 必須のシャドウスペース 32バイトを確保
  call KernelMain   // リターンアドレス8バイトを積み、KernelMain 入口で mod 16 = 8 にする
  add rsp, 32
@halt:
  hlt
  jmp @halt
end;

exports
  KernelEntry name 'KernelMain';

begin
end.
