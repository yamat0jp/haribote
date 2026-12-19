unit System;

interface

type
  TObject = class
  end;

  IInterface = interface
    ['{00000000-0000-0000-C000-000000000046}']
    function QueryInterface(const IID: TGUID; out Obj): HResult; stdcall;
    function _AddRef: Integer; stdcall;
    function _Release: Integer; stdcall;
  end;

  TGUID = record
    D1: Cardinal;
    D2: Word;
    D3: Word;
    D4: array[0..7] of Byte;
  end;
  PGUID = ^TGUID;

  HResult = LongInt;
  _AnsiChr = AnsiChar;
  WideChar = Char;
  PWideChar = ^WideChar;

  PCardinal = ^Cardinal;
  PAnsiChar = ^AnsiChar;


procedure _InitExe;
procedure _Halt0;

implementation

procedure _InitExe;
begin
end;

procedure _Halt0;
begin
  asm
    cli
  @halt:
    hlt
    jmp @halt
  end;
end;

end.

