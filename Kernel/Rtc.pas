unit Rtc;

interface

type
  TRtcDateTime = record
    Year: Word;
    Month: Byte;
    Day: Byte;
    Hour: Byte;
    Minute: Byte;
    Second: Byte;
  end;

// RTC から現在の日時を読み取る
procedure RtcRead(out DT: TRtcDateTime);

// "YYYY-MM-DD HH:MM:SS"#0 形式に整形する（Buf は最低20バイト確保すること）
procedure RtcFormatDateTime(const DT: TRtcDateTime; Buf: PAnsiChar);
// UTC の日時を JST（+9時間）へ変換する

procedure RtcUtcToJst(var DT: TRtcDateTime);


implementation

uses Assembler;

const
  CMOS_ADDR = $70;
  CMOS_DATA = $71;

  RTC_SEC   = $00;
  RTC_MIN   = $02;
  RTC_HOUR  = $04;
  RTC_DAY   = $07;
  RTC_MONTH = $08;
  RTC_YEAR  = $09;
  RTC_CENT  = $32; // 存在しない環境では 0 が返る
  RTC_REGA  = $0A;
  RTC_REGB  = $0B;

function IsLeapYear(Year: Word): Boolean;
begin
  Result := ((Year mod 4) = 0) and (((Year mod 100) <> 0) or ((Year mod 400) = 0));
end;

function DaysInMonth(Year: Word; Month: Byte): Byte;
begin
  case Month of
    1, 3, 5, 7, 8, 10, 12: Result := 31;
    4, 6, 9, 11:           Result := 30;
    2:
      if IsLeapYear(Year) then
        Result := 29
      else
        Result := 28;
  else
    Result := 31;
  end;
end;

procedure RtcUtcToJst(var DT: TRtcDateTime);
var
  MaxDay: Byte;
begin
  Inc(DT.Hour, 9);

  while DT.Hour >= 24 do
  begin
    Dec(DT.Hour, 24);
    Inc(DT.Day);

    MaxDay := DaysInMonth(DT.Year, DT.Month);
    if DT.Day > MaxDay then
    begin
      DT.Day := 1;
      Inc(DT.Month);

      if DT.Month > 12 then
      begin
        DT.Month := 1;
        Inc(DT.Year);
      end;
    end;
  end;
end;

function CmosRead(Reg: Byte): Byte;
begin
  // bit 7 ($80) は NMI 無効化ビット。通常は 0 のまま指定する
  OutPortByte(CMOS_ADDR, Reg);
  Result := InPortByte(CMOS_DATA);
end;

function RtcIsUpdating: Boolean;
begin
  Result := (CmosRead(RTC_REGA) and $80) <> 0;
end;

function BcdToBin(Val: Byte): Byte;
begin
  Result := ((Val shr 4) * 10) + (Val and $0F);
end;

procedure RtcReadRaw(out DT: TRtcDateTime; out RegB: Byte; out Century: Byte);
begin
  while RtcIsUpdating do
    pause;

  DT.Second := CmosRead(RTC_SEC);
  DT.Minute := CmosRead(RTC_MIN);
  DT.Hour   := CmosRead(RTC_HOUR);
  DT.Day    := CmosRead(RTC_DAY);
  DT.Month  := CmosRead(RTC_MONTH);
  DT.Year   := CmosRead(RTC_YEAR);
  Century   := CmosRead(RTC_CENT);
  RegB      := CmosRead(RTC_REGB);
end;

procedure RtcRead(out DT: TRtcDateTime);
var
  LastDT: TRtcDateTime;
  RegB, Century, LastCentury: Byte;
  IsBinary, Is24Hour, IsPM: Boolean;
begin
  // 2回連続で同じ値が取れるまで読み直して、秒の切り替わり跨ぎを防ぐ
  RtcReadRaw(DT, RegB, Century);
  repeat
    LastDT := DT;
    LastCentury := Century;
    RtcReadRaw(DT, RegB, Century);
  until (DT.Second = LastDT.Second) and
        (DT.Minute = LastDT.Minute) and
        (DT.Hour   = LastDT.Hour)   and
        (DT.Day    = LastDT.Day)    and
        (DT.Month  = LastDT.Month)  and
        (DT.Year   = LastDT.Year)   and
        (Century   = LastCentury);

  IsBinary := (RegB and $04) <> 0;
  Is24Hour := (RegB and $02) <> 0;
  IsPM     := (DT.Hour and $80) <> 0;

  if not IsBinary then
  begin
    DT.Second := BcdToBin(DT.Second);
    DT.Minute := BcdToBin(DT.Minute);
    DT.Hour   := BcdToBin(DT.Hour and $7F); // PMビット($80)を除外して変換
    DT.Day    := BcdToBin(DT.Day);
    DT.Month  := BcdToBin(DT.Month);
    DT.Year   := BcdToBin(Byte(DT.Year));
    if Century <> 0 then
      Century := BcdToBin(Century);
  end
  else
    DT.Hour := DT.Hour and $7F;

  // 12時間制なら24時間制へ変換
  if not Is24Hour then
  begin
    if IsPM and (DT.Hour < 12) then
      Inc(DT.Hour, 12)
    else if (not IsPM) and (DT.Hour = 12) then
      DT.Hour := 0;
  end;

  // 世紀レジスタ($32)が読めない場合は 2000年代として扱う
  if Century <> 0 then
    DT.Year := Word(Century) * 100 + DT.Year
  else
    DT.Year := 2000 + DT.Year;
end;

procedure Write2Digits(Buf: PAnsiChar; Offset: Integer; Value: Word);
begin
  Buf[Offset]     := AnsiChar(Ord('0') + ((Value div 10) mod 10));
  Buf[Offset + 1] := AnsiChar(Ord('0') + (Value mod 10));
end;

procedure RtcFormatDateTime(const DT: TRtcDateTime; Buf: PAnsiChar);
begin
  // YYYY-MM-DD HH:MM:SS (19文字 + #0)
  Write2Digits(Buf, 0, DT.Year div 100);
  Write2Digits(Buf, 2, DT.Year mod 100);
  Buf[4] := '-';
  Write2Digits(Buf, 5, DT.Month);
  Buf[7] := '-';
  Write2Digits(Buf, 8, DT.Day);
  Buf[10] := ' ';
  Write2Digits(Buf, 11, DT.Hour);
  Buf[13] := ':';
  Write2Digits(Buf, 14, DT.Minute);
  Buf[16] := ':';
  Write2Digits(Buf, 17, DT.Second);
  Buf[19] := #0;
end;

end.

