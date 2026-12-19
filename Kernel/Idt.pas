unit Idt;

interface

// 画面に例外メッセージを出すためのコールバック型
type
  TExceptionPrintProc = procedure(Vector: UInt64; ErrorCode: UInt64; RipAddr: UInt64);

// IDT を初期化して CPU にロード（LIDT）する
procedure IdtInit(PrintProc: TExceptionPrintProc);

// 動作確認用：わざとゼロ除算例外を発生させる
procedure TriggerDivideByZero;

implementation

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

// 現在のコードセグメント（CS）を取得（UEFIのGDTをそのまま流用）
function GetCS: Word;
asm
  .NOFRAME
  mov ax, cs
end;

procedure LoadIdt(Desc: Pointer);
asm
  .NOFRAME
  lidt [rcx]
end;

// 例外発生時に呼ばれる共通処理（割り込みスタックから情報を受け取る）
procedure CommonExceptionHandler(Vector, ErrorCode, RipAddr: UInt64);
  procedure halt_exc;
  asm
    cli
  @halt_exc:
    hlt
    jmp @halt_exc
  end;
begin
  if Assigned(ExceptionPrinter) then
    ExceptionPrinter(Vector, ErrorCode, RipAddr);

  halt_exc;
end;

// 0: ゼロ除算例外 (#DE) スタブ（エラーコードなし）
procedure Isr0_DivideError;
asm
  .NOFRAME
  cli
  mov rcx, 0          // 第1引数: Vector = 0
  xor rdx, rdx        // 第2引数: ErrorCode = 0
  mov r8, [rsp]       // 第3引数: 戻り先 RIP（例外が起きた命令アドレス）
  and rsp, -16        // Win64 ABI 16バイト境界を保証
  sub rsp, 32         // シャドウスペース
  call CommonExceptionHandler
@spin:
  hlt
  jmp @spin
end;

// 13: 一般保護例外 (#GP) スタブ（エラーコードあり）
procedure Isr13_GeneralProtection;
asm
  .NOFRAME
  cli
  mov rcx, 13         // Vector = 13
  mov rdx, [rsp]      // ErrorCode
  mov r8, [rsp + 8]   // RIP
  and rsp, -16
  sub rsp, 32
  call CommonExceptionHandler
@spin:
  hlt
  jmp @spin
end;

// 14: ページフォルト (#PF) スタブ（エラーコードあり）
procedure Isr14_PageFault;
asm
  .NOFRAME
  cli
  mov rcx, 14         // Vector = 14
  mov rdx, [rsp]      // ErrorCode
  mov r8, [rsp + 8]   // RIP
  and rsp, -16
  sub rsp, 32
  call CommonExceptionHandler
@spin:
  hlt
  jmp @spin
end;

// 未登録の割り込みが来たときの安全ネット
procedure IsrDefault;
asm
  .NOFRAME
  cli
  mov rcx, $FF
  xor rdx, rdx
  mov r8, [rsp]
  and rsp, -16
  sub rsp, 32
  call CommonExceptionHandler
@spin:
  hlt
  jmp @spin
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

