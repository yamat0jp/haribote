unit Idt;

interface

// 画面に例外メッセージを出すためのコールバック型
type
  TExceptionPrintProc = procedure(Vector: UInt64; ErrorCode: UInt64; RipAddr: UInt64);

procedure CommonExceptionHandler(Vector, ErrorCode, RipAddr: UInt64);

// IDT を初期化して CPU にロード（LIDT）する
procedure IdtInit(PrintProc: TExceptionPrintProc);

// 動作確認用：わざとゼロ除算例外を発生させる
procedure TriggerDivideByZero;

implementation

uses Assembler;

type
  TIdtEntry = packed record
    OffsetLow: Word;
    Selector: Word;
    IST: Byte;
    TypeAttr: Byte;
    OffsetMid: Word;
    OffsetHigh: Cardinal;
    Reserved: Cardinal;
  end;

  TIdtPtr = packed record
    Limit: Word;
    Base: UInt64;
  end;

var
  IdtTable: array[0..255] of TIdtEntry;
  IdtDesc: TIdtPtr;
  ExceptionPrinter: TExceptionPrintProc = nil;

// 例外発生時に呼ばれる共通処理（割り込みスタックから情報を受け取る）
procedure CommonExceptionHandler(Vector, ErrorCode, RipAddr: UInt64);
begin
  if Assigned(ExceptionPrinter) then
    ExceptionPrinter(Vector, ErrorCode, RipAddr);

  halt_exc;
end;

procedure SetIdtGate(Index: Byte; Handler: Pointer; Selector: Word; TypeAttr: Byte);
var
  Addr: UInt64;
begin
  Addr := UInt64(Handler);
  IdtTable[Index].OffsetLow  := Word(Addr and $FFFF);
  IdtTable[Index].Selector   := Selector;
  IdtTable[Index].IST        := 0;
  IdtTable[Index].TypeAttr   := TypeAttr; // $8E = Present, DPL0, 64-bit Interrupt Gate
  IdtTable[Index].OffsetMid  := Word((Addr shr 16) and $FFFF);
  IdtTable[Index].OffsetHigh := Cardinal((Addr shr 32) and $FFFFFFFF);
  IdtTable[Index].Reserved   := 0;
end;

procedure IdtInit(PrintProc: TExceptionPrintProc);
var
  I: Integer;
  CS: Word;
begin
  ExceptionPrinter := PrintProc;
  CS := GetCS;

  for I := 0 to 255 do
    SetIdtGate(Byte(I), @IsrDefault, CS, $8E);

  SetIdtGate(0,  @Isr0_DivideError,        CS, $8E);
  SetIdtGate(13, @Isr13_GeneralProtection, CS, $8E);
  SetIdtGate(14, @Isr14_PageFault,         CS, $8E);

  SetIdtGate(32, @Irq0Stub, CS, $8E);

  IdtDesc.Limit := SizeOf(IdtTable) - 1;
  IdtDesc.Base  := UInt64(@IdtTable[0]);
  LoadIdt(@IdtDesc);
end;

procedure TriggerDivideByZero;
asm
  .NOFRAME
  xor edx, edx
  mov eax, 1
  xor ecx, ecx
  div ecx
end;

end.

