program Kernel;

{$APPTYPE CONSOLE}

uses
  PhysMem in 'PhysMem.pas';

type
  PCardinal = ^Cardinal;
  PAnsiChar = ^AnsiChar;
  {$POINTERMATH ON}
  PByte = ^Byte;
  {$POINTERMATH OFF}

  // ブートローダーから RCX レジスタ経由で受け取るブート情報構造体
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
    FB: PCardinal;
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

var
  Con: TConsole;

function MakeColor(PixelFormat: Cardinal; R, G, B: Byte): Cardinal;
begin
  if PixelFormat = PixelRedGreenBlueReserved8BitPerColor then
    Result := Cardinal(R) or (Cardinal(G) shl 8) or (Cardinal(B) shl 16)
  else
    Result := Cardinal(B) or (Cardinal(G) shl 8) or (Cardinal(R) shl 16);
end;

procedure ConsoleClear;
var
  Y, X: Cardinal;
  RowPtr: PCardinal;
begin
  for Y := 0 to Con.Height - 1 do
  begin
    RowPtr := Con.FB;
    Inc(RowPtr, Y * Con.Stride);
    for X := 0 to Con.Width - 1 do
    begin
      RowPtr^ := Con.BgColor;
      Inc(RowPtr);
    end;
  end;
  Con.CursorX := 0;
  Con.CursorY := 0;
end;

procedure ConsoleInit(BootInfo: PBootInfo; FgR, FgG, FgB, BgR, BgG, BgB: Byte);
begin
  Con.FB := PCardinal(BootInfo^.FrameBufferBase);
  Con.Width := BootInfo^.HorizontalResolution;
  Con.Height := BootInfo^.VerticalResolution;
  Con.Stride := BootInfo^.PixelsPerScanLine;
  Con.PixelFormat := BootInfo^.PixelFormat;
  Con.Cols := (Con.Width - MARGIN_X * 2) div FONT_W;
  Con.Rows := (Con.Height - MARGIN_Y * 2) div FONT_H;
  Con.FgColor := MakeColor(Con.PixelFormat, FgR, FgG, FgB);
  Con.BgColor := MakeColor(Con.PixelFormat, BgR, BgG, BgB);
  ConsoleClear;
end;

// 1行分（FONT_H スキャンライン）上へスクロールし、最下行を背景色で消去
procedure ConsoleScroll;
var
  TotalTextHeight, Y, X: Cardinal;
  DstRow, SrcRow: PCardinal;
begin
  TotalTextHeight := Con.Rows * FONT_H;
  if TotalTextHeight <= FONT_H then
    Exit;

  // 2行目以降を1行分上へコピー
  for Y := 0 to TotalTextHeight - FONT_H - 1 do
  begin
    DstRow := Con.FB;
    Inc(DstRow, (MARGIN_Y + Y) * Con.Stride + MARGIN_X);
    SrcRow := Con.FB;
    Inc(SrcRow, (MARGIN_Y + Y + FONT_H) * Con.Stride + MARGIN_X);

    for X := 0 to Con.Cols * FONT_W - 1 do
    begin
      DstRow^ := SrcRow^;
      Inc(DstRow);
      Inc(SrcRow);
    end;
  end;

  // 最下行を背景色で塗りつぶし
  for Y := TotalTextHeight - FONT_H to TotalTextHeight - 1 do
  begin
    DstRow := Con.FB;
    Inc(DstRow, (MARGIN_Y + Y) * Con.Stride + MARGIN_X);
    for X := 0 to Con.Cols * FONT_W - 1 do
    begin
      DstRow^ := Con.BgColor;
      Inc(DstRow);
    end;
  end;
end;

procedure DrawGlyph(Col, Row: Cardinal; Ch: AnsiChar);
var
  GlyphIdx: Byte;
  Bits: Byte;
  GY, GX: Cardinal;
  BaseX, BaseY: Cardinal;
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
    #13:
      Con.CursorX := 0;
    #10:
      ConsoleNewLine;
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

procedure ConsoleWriteDec(Value: UInt64);
var
  Buf: array[0..20] of AnsiChar;
  Idx: Integer;
begin
  if Value = 0 then
  begin
    ConsolePutChar('0');
    Exit;
  end;

  Idx := 20;
  Buf[Idx] := #0;
  while Value > 0 do
  begin
    Dec(Idx);
    Buf[Idx] := AnsiChar(Ord('0') + (Value mod 10));
    Value := Value div 10;
  end;
  ConsoleWrite(Buf[Idx]);
end;

procedure PrintMemorySummary(BootInfo: PBootInfo);
var
  Stats: TMemoryStats;
  CurPtr, EndPtr: PByte;
  Desc: PEFI_MEMORY_DESCRIPTOR;
  ShownCount: Integer;
  P1, P2: Pointer;
begin
  PhysMemInit(BootInfo^.MemoryMap, BootInfo^.MemoryMapSize, BootInfo^.DescriptorSize);
  Stats := GetMemoryStats;

  ConsoleWrite('Total RAM        : ');
  ConsoleWriteDec((Stats.TotalRamPages * PAGE_SIZE) div (1024 * 1024));
  ConsoleWriteln(' MB');

  ConsoleWrite('Usable Free RAM  : ');
  ConsoleWriteDec((Stats.FreePages * PAGE_SIZE) div (1024 * 1024));
  ConsoleWrite(' MB (');
  ConsoleWriteDec(Stats.FreePages);
  ConsoleWriteln(' pages)');

  ConsoleWrite('Bitmap Location  : ');
  ConsoleWriteHex(Stats.BitmapPhysAddr);
  ConsoleWrite(' (');
  ConsoleWriteDec(Stats.BitmapSizeBytes);
  ConsoleWriteln(' bytes)');
  ConsoleWriteln('');

  // 空きRAM領域（EfiConventionalMemory）の一覧を表示
  ConsoleWriteln('--- Conventional Memory Regions ---');
  CurPtr := PByte(BootInfo^.MemoryMap);
  EndPtr := CurPtr + BootInfo^.MemoryMapSize;
  ShownCount := 0;

  while (CurPtr < EndPtr) and (ShownCount < 12) do
  begin
    Desc := PEFI_MEMORY_DESCRIPTOR(CurPtr);
    if Desc^.MemType = EfiConventionalMemory then
    begin
      ConsoleWrite('  Base: ');
      ConsoleWriteHex(Desc^.PhysicalStart);
      ConsoleWrite(' | Pages: ');
      ConsoleWriteDec(Desc^.NumberOfPages);
      ConsoleWrite(' (');
      ConsoleWriteDec((Desc^.NumberOfPages * PAGE_SIZE) div 1024);
      ConsoleWriteln(' KB)');
      Inc(ShownCount);
    end;
    Inc(CurPtr, BootInfo^.DescriptorSize);
  end;

  // 4KB物理ページアロケータの動作テスト
  ConsoleWriteln('');
  ConsoleWriteln('--- Page Allocator Test ---');
  P1 := AllocPage;
  P2 := AllocPage;
  ConsoleWrite('AllocPage #1     : ');
  ConsoleWriteHex(UInt64(P1));
  ConsoleWriteln('');

  ConsoleWrite('AllocPage #2     : ');
  ConsoleWriteHex(UInt64(P2));
  ConsoleWriteln('');

  FreePage(P1);
  ConsoleWrite('Free #1 -> Free Pages: ');
  ConsoleWriteDec(GetMemoryStats.FreePages);
  ConsoleWriteln('');

  P1 := AllocPage;
  ConsoleWrite('Re-Alloc Page    : ');
  ConsoleWriteHex(UInt64(P1));
  ConsoleWriteln('');
end;

// カーネルエントリポイント
procedure KernelMain(BootInfo: PBootInfo); stdcall;
  procedure cli;
  asm
    cli;
  end;
  procedure err_halt;
  asm
    @err_halt:
      hlt
      jmp @err_halt
  end;
  procedure loop;
  asm
   @main_loop:
      hlt
      jmp @main_loop
  end;
begin
  cli;

  if (BootInfo = nil) or (BootInfo^.FrameBufferBase = 0) then
  err_halt;

  ConsoleInit(BootInfo, 255, 255, 255, 15, 50, 85);

  ConsoleWriteln('====================================================');
  ConsoleWriteln(' Pure Delphi 64-bit OS Kernel - Physical Memory Mgr');
  ConsoleWriteln('====================================================');
  ConsoleWriteln('');

  PrintMemorySummary(BootInfo);

  loop;
end;

exports
  KernelMain;

begin
end.

