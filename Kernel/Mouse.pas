unit Mouse;

interface

uses Assembler;

type
  TMouseState = record
    X: Integer;
    Y: Integer;
    Buttons: Byte; // bit0: 左, bit1: 右, bit2: 中
    Moved: Boolean;
  end;

// PS/2 マウスを初期化する
procedure MouseInit(ScreenWidth, ScreenHeight: Integer);

// ポート 0x64 / 0x60 を確認し、マウスデータが届いていれば読み取って更新する
// 戻り値: 新しい移動・クリックが確定したら True
function MousePoll(var State: TMouseState): Boolean;

// キーボード側からも安全に共有できるよう、データ種別を返すヘルパー
// 0: データなし, 1: キーボード, 2: マウス
function PS2DataKind: Byte;

implementation

uses
  Keyboard;

const
  PS2_DATA_PORT   = $60;
  PS2_STATUS_PORT = $64;

var
  MaxX: Integer = 1023;
  MaxY: Integer = 767;
  CurX: Integer = 512;
  CurY: Integer = 384;
  CurButtons: Byte = 0;

  PacketIdx: Integer = 0;
  Packet: array[0..2] of Byte;

// 書き込み可能（bit 1 = 0）になるまで待つ
procedure WaitWrite;
var
  Timeout: Cardinal;
begin
  Timeout := 100000;
  while (Timeout > 0) and ((InPortByte(PS2_STATUS_PORT) and $02) <> 0) do
    Dec(Timeout);
end;

// 読み込み可能（bit 0 = 1）になるまで待つ
procedure WaitRead;
var
  Timeout: Cardinal;
begin
  Timeout := 100000;
  while (Timeout > 0) and ((InPortByte(PS2_STATUS_PORT) and $01) = 0) do
    Dec(Timeout);
end;

procedure MouseWrite(Value: Byte);
begin
  WaitWrite;
  OutPortByte(PS2_STATUS_PORT, $D4); // 次のバイトをマウスへ送る
  WaitWrite;
  OutPortByte(PS2_DATA_PORT, Value);
end;

function MouseRead: Byte;
begin
  WaitRead;
  Result := InPortByte(PS2_DATA_PORT);
end;

function PS2DataKind: Byte;
var
  Status: Byte;
begin
  Status := InPortByte(PS2_STATUS_PORT);
  if (Status and $01) = 0 then
    Exit(0); // データなし
  if (Status and $20) <> 0 then
    Exit(2); // マウスデータ (AUX)
  Result := 1; // キーボードデータ
end;

procedure MouseInit(ScreenWidth, ScreenHeight: Integer);
var
  CompaqStatus: Byte;
begin
  MaxX := ScreenWidth - 1;
  MaxY := ScreenHeight - 1;
  CurX := ScreenWidth div 2;
  CurY := ScreenHeight div 2;
  PacketIdx := 0;

  // 1. Auxiliary Device (マウス) を有効化
  WaitWrite;
  OutPortByte(PS2_STATUS_PORT, $A8);

  // 2. コントローラの設定バイトを読み取り、マウス側を有効化
  WaitWrite;
  OutPortByte(PS2_STATUS_PORT, $20);
  WaitRead;
  CompaqStatus := InPortByte(PS2_DATA_PORT);
  CompaqStatus := CompaqStatus and (not $20); // bit 5 = 0 (マウスクロック有効)

  WaitWrite;
  OutPortByte(PS2_STATUS_PORT, $60);
  WaitWrite;
  OutPortByte(PS2_DATA_PORT, CompaqStatus);

  // 3. デフォルト設定 ($F6) → ACK ($FA) 消費
  MouseWrite($F6);
  MouseRead;

  // 4. データレポート開始 ($F4) → ACK ($FA) 消費
  MouseWrite($F4);
  MouseRead;
end;

function MousePoll(var State: TMouseState): Boolean;
var
  B: Byte;
  DX, DY: Integer;
begin
  Result := False;
  B := InPortByte(PS2_DATA_PORT);

  // 1バイト目は必ず bit 3 が 1（同期ずれ防止）
  if (PacketIdx = 0) and ((B and $08) = 0) then
    Exit;

  Packet[PacketIdx] := B;
  Inc(PacketIdx);

  if PacketIdx < 3 then
    Exit;

  PacketIdx := 0;

  // オーバーフローは無視
  if (Packet[0] and $C0) <> 0 then
    Exit;

  // 符号拡張して相対移動量を計算
  DX := Integer(Packet[1]);
  if (Packet[0] and $10) <> 0 then
    DX := DX or Integer($FFFFFF00);

  DY := Integer(Packet[2]);
  if (Packet[0] and $20) <> 0 then
    DY := DY or Integer($FFFFFF00);

  // PS/2 マウスの Y軸は上が正なので、画面座標（下が正）に合わせて反転
  CurX := CurX + DX;
  CurY := CurY - DY;

  if CurX < 0 then CurX := 0;
  if CurX > MaxX then CurX := MaxX;
  if CurY < 0 then CurY := 0;
  if CurY > MaxY then CurY := MaxY;

  CurButtons := Packet[0] and $07;

  State.X := CurX;
  State.Y := CurY;
  State.Buttons := CurButtons;
  State.Moved := True;
  Result := True;
end;

end.

