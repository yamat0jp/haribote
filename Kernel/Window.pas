unit Window;

interface

type
  // 指定ピクセル座標 (PX, PY) に1文字描くコールバック型
  TDrawCharPxProc = procedure(PX, PY: Integer; Ch: AnsiChar; FgColor, BgColor: Cardinal);

  TWindow = record
    X, Y: Integer;
    W, H: Integer;
    Title: PAnsiChar;
    TitleHeight: Integer;
    BodyColor: Cardinal;
    TitleColor: Cardinal;
    BorderColor: Cardinal;
    TextColor: Cardinal;
    Visible: Boolean;
    Dragging: Boolean;
    DragOffsetX: Integer;
    DragOffsetY: Integer;
  end;

// 描画先フレームバッファ情報を設定
procedure GuiInit(BackBuf: PCardinal; Width, Height, Stride: Integer; DrawCharProc: TDrawCharPxProc);

// 基本図形描画
procedure FillRect(X, Y, W, H: Integer; Color: Cardinal);
procedure DrawRectBorder(X, Y, W, H: Integer; Color: Cardinal);
procedure DrawTextPx(X, Y: Integer; S: PAnsiChar; FgColor, BgColor: Cardinal);

// ウィンドウ描画
procedure DrawWindow(const Win: TWindow);

// マウス状態からドラッグ移動・閉じるボタン判定を行う
// 戻り値: 画面の再描画が必要なら True
function UpdateWindowMouse(var Win: TWindow; MX, MY: Integer; Buttons, PrevButtons: Byte): Boolean;

implementation

var
  GBackBuf: PCardinal = nil;
  GWidth: Integer = 0;
  GHeight: Integer = 0;
  GStride: Integer = 0;
  GDrawChar: TDrawCharPxProc = nil;

procedure GuiInit(BackBuf: PCardinal; Width, Height, Stride: Integer; DrawCharProc: TDrawCharPxProc);
begin
  GBackBuf := BackBuf;
  GWidth := Width;
  GHeight := Height;
  GStride := Stride;
  GDrawChar := DrawCharProc;
end;

procedure PutPixel(X, Y: Integer; Color: Cardinal);
var
  P: PCardinal;
begin
  if (GBackBuf = nil) or (X < 0) or (Y < 0) or (X >= GWidth) or (Y >= GHeight) then
    Exit;
  P := GBackBuf;
  Inc(P, Y * GStride + X);
  P^ := Color;
end;

procedure FillRect(X, Y, W, H: Integer; Color: Cardinal);
var
  X1, Y1, X2, Y2, CX, CY: Integer;
  RowPtr: PCardinal;
begin
  if GBackBuf = nil then
    Exit;

  X1 := X; Y1 := Y;
  X2 := X + W; Y2 := Y + H;
  if X1 < 0 then X1 := 0;
  if Y1 < 0 then Y1 := 0;
  if X2 > GWidth then X2 := GWidth;
  if Y2 > GHeight then Y2 := GHeight;

  for CY := Y1 to Y2 - 1 do
  begin
    RowPtr := GBackBuf;
    Inc(RowPtr, CY * GStride + X1);
    for CX := X1 to X2 - 1 do
    begin
      RowPtr^ := Color;
      Inc(RowPtr);
    end;
  end;
end;

procedure DrawRectBorder(X, Y, W, H: Integer; Color: Cardinal);
var
  I: Integer;
begin
  for I := 0 to W - 1 do
  begin
    PutPixel(X + I, Y, Color);
    PutPixel(X + I, Y + H - 1, Color);
  end;
  for I := 0 to H - 1 do
  begin
    PutPixel(X, Y + I, Color);
    PutPixel(X + W - 1, Y + I, Color);
  end;
end;

procedure DrawTextPx(X, Y: Integer; S: PAnsiChar; FgColor, BgColor: Cardinal);
var
  CX, Count: Integer;
begin
  if (S = nil) or (not Assigned(GDrawChar)) then
    Exit;

  CX := X;
  Count := 0;
  while (S^ <> #0) and (Count < 128) do
  begin
    GDrawChar(CX, Y, S^, FgColor, BgColor);
    Inc(CX, 8);
    Inc(S);
    Inc(Count);
  end;
end;

procedure DrawWindow(const Win: TWindow);
var
  CloseX, CloseY: Integer;
  function convert(const str: string): PAnsiChar; inline;
  var
    data: AnsiString;
  begin
    data:=str;
    result:=PAnsiChar(data);
  end;
begin
  if not Win.Visible then
    Exit;

  // 影（ドロップシャドウ）
  FillRect(Win.X + 4, Win.Y + 4, Win.W, Win.H, $00101820);

  // 本体とタイトルバー
  FillRect(Win.X, Win.Y, Win.W, Win.H, Win.BodyColor);
  FillRect(Win.X, Win.Y, Win.W, Win.TitleHeight, Win.TitleColor);

  // 外枠とタイトル下線
  DrawRectBorder(Win.X, Win.Y, Win.W, Win.H, Win.BorderColor);
  FillRect(Win.X, Win.Y + Win.TitleHeight, Win.W, 1, Win.BorderColor);

  // タイトル文字
  DrawTextPx(Win.X + 8, Win.Y + (Win.TitleHeight - 8) div 2, Win.Title, $00FFFFFF, Win.TitleColor);

  // 右上の閉じるボタン [X]
  CloseX := Win.X + Win.W - 20;
  CloseY := Win.Y + 3;
  FillRect(CloseX, CloseY, 16, Win.TitleHeight - 6, $00C0392B);
  DrawRectBorder(CloseX, CloseY, 16, Win.TitleHeight - 6, $00FFFFFF);
  DrawTextPx(CloseX + 4, CloseY + (Win.TitleHeight - 14) div 2, convert('X'), $00FFFFFF, $00C0392B);

  // ウィンドウ本文のサンプルテキスト
  DrawTextPx(Win.X + 12, Win.Y + Win.TitleHeight + 16, convert('Hello from DelphiOS GUI!'), Win.TextColor, Win.BodyColor);
  DrawTextPx(Win.X + 12, Win.Y + Win.TitleHeight + 36, convert('Drag title bar to move.'), Win.TextColor, Win.BodyColor);
  DrawTextPx(Win.X + 12, Win.Y + Win.TitleHeight + 56, convert('Click [X] or press ESC to exit.'), Win.TextColor, Win.BodyColor);
end;

function UpdateWindowMouse(var Win: TWindow; MX, MY: Integer; Buttons, PrevButtons: Byte): Boolean;
var
  LeftDown, LeftPressed: Boolean;
  CloseX, CloseY, CloseW, CloseH: Integer;
begin
  Result := False;
  if not Win.Visible then
    Exit;

  LeftDown := (Buttons and $01) <> 0;
  LeftPressed := LeftDown and ((PrevButtons and $01) = 0);

  if LeftPressed then
  begin
    // 閉じるボタン [X] の当たり判定
    CloseX := Win.X + Win.W - 20;
    CloseY := Win.Y + 3;
    CloseW := 16;
    CloseH := Win.TitleHeight - 6;

    if (MX >= CloseX) and (MX < CloseX + CloseW) and
       (MY >= CloseY) and (MY < CloseY + CloseH) then
    begin
      Win.Visible := False;
      Win.Dragging := False;
      Exit(True);
    end;

    // タイトルバー上の押下ならドラッグ開始
    if (MX >= Win.X) and (MX < Win.X + Win.W) and
       (MY >= Win.Y) and (MY < Win.Y + Win.TitleHeight) then
    begin
      Win.Dragging := True;
      Win.DragOffsetX := MX - Win.X;
      Win.DragOffsetY := MY - Win.Y;
    end;
  end;

  if Win.Dragging then
  begin
    if LeftDown then
    begin
      Win.X := MX - Win.DragOffsetX;
      Win.Y := MY - Win.DragOffsetY;

      // 画面外に完全に消えないようクランプ
      if Win.X < 0 then Win.X := 0;
      if Win.Y < 0 then Win.Y := 0;
      if Win.X + Win.W > GWidth then Win.X := GWidth - Win.W;
      if Win.Y + Win.H > GHeight then Win.Y := GHeight - Win.H;

      Result := True;
    end
    else
      Win.Dragging := False;
  end;
end;

end.

