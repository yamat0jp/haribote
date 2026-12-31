unit Timer;

interface

const
  PIC1_CMD  = $20;
  PIC1_DATA = $21;
  PIC2_CMD  = $A0;
  PIC2_DATA = $A1;
  PIC_EOI   = $20;

  PIT_CMD   = $43;
  PIT_CH0   = $40;
  PIT_FREQ  = 1193182;

  TIMER_HZ  = 100; // 1秒間に100回（10ms間隔）

var
  TimerTicks: UInt64 = 0;

procedure PicInit;
procedure PitInit(FreqHz: Cardinal);
procedure TimerOnTick;
function UptimeSeconds: UInt64;
procedure FormatUptime(Buf: PAnsiChar); //最低9バイトのバッファを渡す ("00:00:00"#0)
function GetTimerTicks: UInt64;

implementation

uses Assembler;

function GetTimerTicks: UInt64;
begin
  Result := TimerTicks;
end;

procedure IoWait;
asm
  .NOFRAME
  xor eax, eax
  out $80, al
end;

// 8259A PIC を再初期化し、IRQ0..7 を Vector 32..39 へ、IRQ8..15 を Vector 40..47 へ割り当てる
procedure PicInit;
begin
  // ICW1: 初期化開始
  OutPortByte(PIC1_CMD, $11); IoWait;
  OutPortByte(PIC2_CMD, $11); IoWait;

  // ICW2: ベクタオフセット設定（CPU例外 0..31 との衝突を回避）
  OutPortByte(PIC1_DATA, $20); IoWait; // Master: Vector 32 (0x20)
  OutPortByte(PIC2_DATA, $28); IoWait; // Slave : Vector 40 (0x28)

  // ICW3: カスケード接続設定
  OutPortByte(PIC1_DATA, $04); IoWait; // IRQ2 にスレーブ接続
  OutPortByte(PIC2_DATA, $02); IoWait; // スレーブID = 2

  // ICW4: 8086モード
  OutPortByte(PIC1_DATA, $01); IoWait;
  OutPortByte(PIC2_DATA, $01); IoWait;

  // IMR: IRQ0（タイマー）のみ有効化（bit0=0）、その他はマスク
  OutPortByte(PIC1_DATA, $FE);
  OutPortByte(PIC2_DATA, $FF);
end;

// PIT チャネル0を指定周波数（例: 100Hz）で周期割り込み設定
procedure PitInit(FreqHz: Cardinal);
var
  Divisor: Word;
begin
  if FreqHz = 0 then
    Exit;
  Divisor := Word(PIT_FREQ div FreqHz);

  // チャネル0 / 下位→上位バイト / モード3(矩形波) / バイナリ
  OutPortByte(PIT_CMD, $36);
  OutPortByte(PIT_CH0, Byte(Divisor and $FF));
  OutPortByte(PIT_CH0, Byte((Divisor shr 8) and $FF));
end;

// IRQ0 割り込みハンドラ本体（アセンブラスタブから呼ばれる）
procedure TimerOnTick;
begin
  Inc(TimerTicks);
  // Master PIC へ割り込み終了通知（EOI）を送る
  OutPortByte(PIC1_CMD, PIC_EOI);
end;

function UptimeSeconds: UInt64;
begin
  Result := TimerTicks div TIMER_HZ;
end;

procedure FormatUptime(Buf: PAnsiChar);
var
  TotalSec, Sec, Min, Hr: UInt64;
begin
  TotalSec := UptimeSeconds;
  Sec := TotalSec mod 60;
  Min := (TotalSec div 60) mod 60;
  Hr  := (TotalSec div 3600) mod 100;

  Buf[0] := AnsiChar(Ord('0') + (Hr div 10));
  Buf[1] := AnsiChar(Ord('0') + (Hr mod 10));
  Buf[2] := ':';
  Buf[3] := AnsiChar(Ord('0') + (Min div 10));
  Buf[4] := AnsiChar(Ord('0') + (Min mod 10));
  Buf[5] := ':';
  Buf[6] := AnsiChar(Ord('0') + (Sec div 10));
  Buf[7] := AnsiChar(Ord('0') + (Sec mod 10));
  Buf[8] := #0;
end;

end.

