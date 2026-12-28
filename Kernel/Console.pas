unit Console;

interface

uses
  PhysMem;

const
  PixelRedGreenBlueReserved8BitPerColor = 0;

  FONT_W = 8;
  FONT_H = 8;
  MARGIN_X = 16;
  MARGIN_Y = 16;

type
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

    procedure Init(
      FrameBufferBase: UInt64;
      Width, Height, Stride, PixelFormat: Cardinal;
      FgR, FgG, FgB, BgR, BgG, BgB: Byte
    );
    procedure Flush;
    procedure Clear;
    procedure Scroll;

    procedure DrawGlyph(Col, Row: Cardinal; Ch: AnsiChar);

    procedure Backspace;
    procedure NewLine;
    procedure PutChar(Ch: AnsiChar);
    procedure Write(S: PAnsiChar);
    procedure Writeln(S: PAnsiChar);
    procedure WriteHex(Value: UInt64);
    procedure WriteHexByte(Value: Byte);
    procedure WriteSafe(S: PAnsiChar; MaxLen: Integer);
    procedure WriteDec(Value: UInt64);
    procedure FlushRect(X, Y, W, H: Integer);
  end;

var
  Con: TConsole;

function MakeColor(PixelFormat: Cardinal; R, G, B: Byte): Cardinal;
procedure FastCopyBytes(Dst, Src: Pointer; ByteCount: NativeUInt);
function GetFontRow(CharIdx, Row: Integer): Byte;

const
  HexDigits: array[0..15] of AnsiChar = '0123456789ABCDEF';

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

implementation

// implementation 部
function GetFontRow(CharIdx, Row: Integer): Byte;
begin
  if (CharIdx < $20) or (CharIdx > $7E) then
    CharIdx := Ord('?');
  if (Row < 0) or (Row > 7) then
    Exit(0);
  Result := Font8x8[CharIdx, Row];
end;

procedure DrawCharPx(PX, PY: Integer; Ch: AnsiChar; FgColor,
  BgColor: Cardinal);
var
  GlyphIdx, Bits: Byte;
  GY, GX, SX, SY: Integer;
  PixelPtr: PCardinal;
begin
  if Con.FB = nil then
    Exit;

  GlyphIdx := Ord(Ch);
  if (GlyphIdx < $20) or (GlyphIdx > $7E) then
    GlyphIdx := Ord('?');

  for GY := 0 to FONT_H - 1 do
  begin
    SY := PY + GY;
    if (SY < 0) or (SY >= Integer(Con.Height)) then
      Continue;
    Bits := Font8x8[GlyphIdx, GY];
    PixelPtr := Con.FB;
    for GX := 0 to FONT_W - 1 do
    begin
      SX := PX + GX;
      if (SX >= 0) and (SX < Integer(Con.Width)) then
      begin
        if (Bits and ($80 shr GX)) <> 0 then
          PixelPtr^ := FgColor
        else
          PixelPtr^ := BgColor;
      end;
      Inc(PixelPtr);
    end;
  end;
end;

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

function MakeColor(PixelFormat: Cardinal; R, G, B: Byte): Cardinal;
begin
  if PixelFormat = PixelRedGreenBlueReserved8BitPerColor then
    Result := Cardinal(R) or (Cardinal(G) shl 8) or (Cardinal(B) shl 16)
  else
    Result := Cardinal(B) or (Cardinal(G) shl 8) or (Cardinal(R) shl 16);
end;

{ TConsole }

procedure TConsole.Backspace;
begin
  if CursorX > 0 then
  begin
    Dec(CursorX);
    DrawGlyph(CursorX, CursorY, ' ');
  end;
end;

procedure TConsole.Clear;
var
  TotalQWords: NativeUInt;
  Color64: UInt64;
  P: PUInt64;
begin
  if FB = nil then Exit;

  Color64 := UInt64(BgColor) or (UInt64(BgColor) shl 32);
  TotalQWords := BufferBytes shr 3;
  P := PUInt64(FB);

  while TotalQWords > 0 do
  begin
    P^ := Color64;
    Inc(P);
    Dec(TotalQWords);
  end;

  // Height * Stride が奇数の場合に余る末尾 4 バイト（1 ピクセル）を消去
  if (BufferBytes and 4) <> 0 then
    PCardinal(P)^ := BgColor;

  CursorX := 0;
  CursorY := 0;
end;

procedure TConsole.Flush;
begin
  if (BackBuf <> nil) and (HWFB <> nil) then
    FastCopyBytes(HWFB, BackBuf, BufferBytes);
end;

// Console.pas の TConsole に追加
procedure TConsole.FlushRect(X, Y, W, H: Integer);
var
  X1, Y1, X2, Y2, CY, RowBytes: Integer;
  SrcRow, DstRow: PCardinal;
begin
  if (BackBuf = nil) or (HWFB = nil) or (W <= 0) or (H <= 0) then
    Exit;

  X1 := X; Y1 := Y;
  X2 := X + W; Y2 := Y + H;
  if X1 < 0 then X1 := 0;
  if Y1 < 0 then Y1 := 0;
  if X2 > Integer(Width) then X2 := Integer(Width);
  if Y2 > Integer(Height) then Y2 := Integer(Height);
  if (X1 >= X2) or (Y1 >= Y2) then
    Exit;

  RowBytes := (X2 - X1) * 4;
  for CY := Y1 to Y2 - 1 do
  begin
    SrcRow := BackBuf;
    Inc(SrcRow, CY * Integer(Stride) + X1);
    DstRow := HWFB;
    Inc(DstRow, CY * Integer(Stride) + X1);
    FastCopyBytes(DstRow, SrcRow, RowBytes);
  end;
end;

procedure TConsole.Init(FrameBufferBase: UInt64; Width, Height, Stride,
  PixelFormat: Cardinal; FgR, FgG, FgB, BgR, BgG, BgB: Byte);
var
  NeededPages: UInt64;
begin
  HWFB := PCardinal(FrameBufferBase);
  Self.Width := Width;
  Self.Height := Height;
  Self.Stride := Stride;
  Self.PixelFormat := PixelFormat;
  BufferBytes := NativeUInt(Height) * NativeUInt(Stride) * 4;

  // 物理メモリマネージャから1画面分の連続RAMを確保
  NeededPages := (BufferBytes + PAGE_SIZE - 1) div PAGE_SIZE;
  BackBuf := PCardinal(AllocPages(NeededPages));

  // 確保に成功すれば BackBuf を描画先に、失敗時は VRAM 直書きにフォールバック
  if BackBuf <> nil then
    FB := BackBuf
  else
    FB := HWFB;

  Cols := (Width - MARGIN_X * 2) div FONT_W;
  Rows := (Height - MARGIN_Y * 2) div FONT_H;
  FgColor := MakeColor(PixelFormat, FgR, FgG, FgB);
  BgColor := MakeColor(PixelFormat, BgR, BgG, BgB);
  Clear;
end;

procedure TConsole.NewLine;
begin
  CursorX := 0;
  Inc(CursorY);
  if CursorY >= Rows then
  begin
    Scroll;
    CursorY := Rows - 1;
  end;
end;

procedure TConsole.PutChar(Ch: AnsiChar);
begin
  case Ch of
    #8:  Backspace;
    #13: CursorX := 0;
    #10: NewLine;
  else
    DrawGlyph(CursorX, CursorY, Ch);
    Inc(CursorX);
    if CursorX >= Cols then
      NewLine;
  end;
end;

procedure TConsole.Scroll;
var
  TotalTextHeight, RowBytes, Y, X: Cardinal;
  DstRow, SrcRow, ClearPtr: PCardinal;
begin
  if FB = nil then Exit;

  TotalTextHeight := Rows * FONT_H;
  if TotalTextHeight <= FONT_H then
    Exit;

  RowBytes := Cols * FONT_W * 4;

  // 2行目以降を1行分上へ高速コピー
  for Y := 0 to TotalTextHeight - FONT_H - 1 do
  begin
    DstRow := FB;
    Inc(DstRow, (MARGIN_Y + Y) * Stride + MARGIN_X);
    SrcRow := FB;
    Inc(SrcRow, (MARGIN_Y + Y + FONT_H) * Stride + MARGIN_X);
    FastCopyBytes(DstRow, SrcRow, RowBytes);
  end;

  // 最下行を背景色で消去
  for Y := TotalTextHeight - FONT_H to TotalTextHeight - 1 do
  begin
    ClearPtr := FB;
    Inc(ClearPtr, (MARGIN_Y + Y) * Stride + MARGIN_X);
    for X := 0 to Cols * FONT_W - 1 do
    begin
      ClearPtr^ := BgColor;
      Inc(ClearPtr);
    end;
  end;
end;

procedure TConsole.Write(S: PAnsiChar);
begin
  if S = nil then
    Exit;
  while S^ <> #0 do
  begin
    PutChar(S^);
    Inc(S);
  end;
end;

procedure TConsole.WriteDec(Value: UInt64);
var
  Divisor: UInt64;
  Digit: Byte;
  Started: Boolean;
begin
  if Value = 0 then
  begin
    PutChar('0');
    Exit;
  end;

  Divisor := UInt64($8AC7230489E80000); // 10^19
  Started := False;

  while Divisor > 0 do
  begin
    Digit := 0;
    while Value >= Divisor do
    begin
      Value := Value - Divisor;
      Inc(Digit);
    end;

    if (Digit > 0) or Started then
    begin
      PutChar(AnsiChar(Ord('0') + Digit));
      Started := True;
    end;

    if Divisor = 1 then
      Break;
    Divisor := Divisor div 10;
  end;
end;

procedure TConsole.WriteHex(Value: UInt64);
var
  I: Integer;
  Nibble: Byte;
begin
  PutChar('0');
  PutChar('x');
  for I := 15 downto 0 do
  begin
    Nibble := (Value shr (I * 4)) and $0F;
    PutChar(HexDigits[Nibble]);
  end;
end;

procedure TConsole.WriteHexByte(Value: Byte);
begin
  PutChar(HexDigits[(Value shr 4) and $0F]);
  PutChar(HexDigits[Value and $0F]);
end;

procedure TConsole.Writeln(S: PAnsiChar);
begin
  Write(S);
  NewLine;
end;

procedure TConsole.WriteSafe(S: PAnsiChar; MaxLen: Integer);
var
  Count: Integer;
begin
  if S = nil then
    Exit;
  Count := 0;
  while (S^ <> #0) and (Count < MaxLen) do
  begin
    PutChar(S^);
    Inc(S);
    Inc(Count);
  end;
end;

procedure TConsole.DrawGlyph(Col, Row: Cardinal; Ch: AnsiChar);
var
  GlyphIdx, Bits: Byte;
  GY, GX, BaseX, BaseY: Cardinal;
  PixelPtr: PCardinal;
begin
  if (FB = nil) or (Col >= Cols) or (Row >= Rows) then
    Exit;

  GlyphIdx := Ord(Ch);
  if (GlyphIdx < $20) or (GlyphIdx > $7E) then
    GlyphIdx := Ord('?');

  BaseX := MARGIN_X + Col * FONT_W;
  BaseY := MARGIN_Y + Row * FONT_H;

  for GY := 0 to FONT_H - 1 do
  begin
    Bits := Font8x8[GlyphIdx, GY];
    PixelPtr := FB;
    Inc(PixelPtr, (BaseY + GY) * Stride + BaseX);
    for GX := 0 to FONT_W - 1 do
    begin
      if (Bits and ($80 shr GX)) <> 0 then
        PixelPtr^ := FgColor
      else
        PixelPtr^ := BgColor;
      Inc(PixelPtr);
    end;
  end;
end;

end.

