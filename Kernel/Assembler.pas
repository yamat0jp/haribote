unit Assembler;

interface

procedure forever;
procedure cli;
procedure err_halt;
procedure loop;
procedure halt_exc;
procedure pause;
procedure sti;
function InPortByte(Port: Word): Byte;
procedure OutPortByte(Port:Word; Value: Byte);
function GetCS: Word;
procedure LoadIdt(Desc: Pointer);
procedure Isr0_DivideError;
procedure Isr13_GeneralProtection;
procedure Isr14_PageFault;
procedure IsrDefault;
procedure Irq0Stub;

implementation

uses Idt, Timer;

procedure forever;
asm
  cli
@hlt_forever:
  hlt
  jmp @hlt_forever
end;

procedure cli;
asm
  cli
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

procedure halt_exc;
asm
  cli
@halt_exc:
  hlt
  jmp @halt_exc
end;

procedure pause;
asm
  pause
end;

function InPortByte(Port: Word): Byte;
asm
  mov dx, cx
  xor eax, eax
  in al, dx
end;

procedure OutPortByte(Port: Word; Value: Byte);
asm
  .NOFRAME
  mov al, dl
  mov dx, cx
  out dx, al
end;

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

procedure sti;
asm
  sti
end;

// Timer ユニットを uses に追加するか、外部手続きとして呼び出し
procedure Irq0Stub;
asm
  .NOFRAME
  // 割り込み突入時はエラーコードなしのため RSP mod 16 = 8
  // 7個 push（56バイト）で RSP mod 16 = 0（16バイト境界）になる
  push rax
  push rcx
  push rdx
  push r8
  push r9
  push r10
  push r11

  sub  rsp, 32       // Win64 ABI シャドウスペース
  call TimerOnTick
  add  rsp, 32

  pop  r11
  pop  r10
  pop  r9
  pop  r8
  pop  rdx
  pop  rcx
  pop  rax
  iretq
end;

end.
