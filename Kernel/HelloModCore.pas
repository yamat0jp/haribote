unit HelloModCore;

interface

uses
  ModAbi;

function ModMain(Api: POsApi; Arg: PAnsiChar): Int64;

implementation

// Pe2Bin対策：文字列リテラルではなく固定長 AnsiChar 配列を使う
const
  S_HELLO: array[0..33] of AnsiChar = 'Hello from external RamFS module!'#0;
  S_ARG:   array[0..5] of AnsiChar  = 'Arg: '#0;
  S_TICKS: array[0..7] of AnsiChar  = 'Ticks: '#0;
  S_NL:    array[0..0] of AnsiChar  = #0;

function ModMain(Api: POsApi; Arg: PAnsiChar): Int64;
begin
  Api^.ConWriteln(@S_HELLO[0]);
  if (Arg <> nil) and (Arg^ <> #0) then
  begin
    Api^.ConWrite(@S_ARG[0]);
    Api^.ConWriteln(Arg);
  end;
  Api^.ConWrite(@S_TICKS[0]);
  Api^.ConWriteDec(Api^.GetTicks());
  Api^.ConWriteln(@S_NL[0]);
  Result := 0;
end;

end.
