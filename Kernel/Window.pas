unit Window;

interface

type
  TDrawCharPxProc  = procedure(PX, PY: Integer; Ch: AnsiChar; FgColor, BgColor: Cardinal);
  TButtonClickProc = procedure(WinId, BtnId: Integer);

const
  MAX_WINDOWS    = 2;// 8;
  MAX_BUTTONS    = 1;//6;
  TASKBAR_HEIGHT = 28;

type
  { --- 描画キャンバス --- }
  TCanvas = record
    BackBuf: PCardinal;
    Width: Integer;
    Height: Integer;
    Stride: Integer;
    DrawCharProc: TDrawCharPxProc;

    procedure Init(ABackBuf: PCardinal; AWidth, AHeight, AStride: Integer; ADrawCharProc: TDrawCharPxProc);
    procedure PutPixel(X, Y: Integer; Color: Cardinal);
    procedure FillRect(X, Y, W, H: Integer; Color: Cardinal);
    procedure DrawRectBorder(X, Y, W, H: Integer; Color: Cardinal);
    procedure DrawText(X, Y: Integer; S: PAnsiChar; FgColor, BgColor: Cardinal);
  end;

  { --- ボタン部品 --- }
  TButton = record
    Id: Integer;
    X, Y: Integer;          // ウィンドウ本文左上（タイトルバー直下）からの相対座標
    W, H: Integer;
    Caption: PAnsiChar;
    BgColor: Cardinal;
    PressedColor: Cardinal;
    TextColor: Cardinal;
    BorderColor: Cardinal;
    Visible: Boolean;
    Pressed: Boolean;
    OnClick: TButtonClickProc;

    procedure Draw(var Canvas: TCanvas; OriginX, OriginY: Integer);
    function HitTest(OriginX, OriginY, MX, MY: Integer): Boolean;
  end;

  { --- 単一ウィンドウ --- }
  TWindow = record
    Id: Integer;
    X, Y: Integer;
    W, H: Integer;
    Title: PAnsiChar;
    Line1: PAnsiChar;
    Line2: PAnsiChar;
    TitleHeight: Integer;
    BodyColor: Cardinal;
    ActiveTitleColor: Cardinal;
    InactiveTitleColor: Cardinal;
    BorderColor: Cardinal;
    TextColor: Cardinal;
    Visible: Boolean;
    Dragging: Boolean;
    DragOffsetX: Integer;
    DragOffsetY: Integer;

    Buttons: array[0..MAX_BUTTONS - 1] of TButton;
    ButtonCount: Integer;

    procedure ClearButtons;
    function AddButton(BtnId, AX, AY, AW, AH: Integer; ACaption: PAnsiChar; AOnClick: TButtonClickProc): Integer;
    function ContentOriginX: Integer;
    function ContentOriginY: Integer;

    procedure Draw(var Canvas: TCanvas; IsActive: Boolean);
    function HitTest(MX, MY: Integer): Boolean;
    function HitCloseButton(MX, MY: Integer): Boolean;
    function HitTitleBar(MX, MY: Integer): Boolean;
    procedure StartDrag(MX, MY: Integer);
    procedure StopDrag;
    procedure DragTo(MX, MY, MaxWidth, MaxY: Integer);
  end;

  { --- ウィンドウマネージャ --- }
  TWindowManager = record
    Wins: array[0..MAX_WINDOWS - 1] of TWindow;
    Count: Integer;
    DraggingIndex: Integer;
    PressedWinIndex: Integer;
    PressedBtnIndex: Integer;

    // TWindowManager レコードに追加
    ClockText: PAnsiChar;

    procedure Clear;
    function Add(const AWin: TWindow): Integer;
    procedure BringToFront(Index: Integer);
    procedure DrawTaskbar(var Canvas: TCanvas);
    procedure DrawAll(var Canvas: TCanvas; DesktopColor: Cardinal);
    function UpdateMouse(const Canvas: TCanvas; MX, MY: Integer; Buttons, PrevButtons: Byte; out RequestExit: Boolean): Boolean;
  end;

implementation

{ 補助：文字列長を最大128文字まで取得 }
function SafeStrLen(S: PAnsiChar): Integer;
begin
  Result := 0;
  if S = nil then
    Exit;
  while (S^ <> #0) and (Result < 128) do
  begin
    Inc(Result);
    Inc(S);
  end;
end;

{ === TCanvas === }

procedure TCanvas.Init(ABackBuf: PCardinal; AWidth, AHeight, AStride: Integer; ADrawCharProc: TDrawCharPxProc);
begin
  BackBuf := ABackBuf;
  Width := AWidth;
  Height := AHeight;
  Stride := AStride;
  DrawCharProc := ADrawCharProc;
end;

procedure TCanvas.PutPixel(X, Y: Integer; Color: Cardinal);
var
  P: PCardinal;
begin
  if (BackBuf = nil) or (X < 0) or (Y < 0) or (X >= Width) or (Y >= Height) then
    Exit;
  P := BackBuf;
  Inc(P, Y * Stride + X);
  P^ := Color;
end;

procedure TCanvas.FillRect(X, Y, W, H: Integer; Color: Cardinal);
var
  X1, Y1, X2, Y2, CX, CY: Integer;
  RowPtr: PCardinal;
begin
  if BackBuf = nil then
    Exit;

  X1 := X; Y1 := Y;
  X2 := X + W; Y2 := Y + H;
  if X1 < 0 then X1 := 0;
  if Y1 < 0 then Y1 := 0;
  if X2 > Width then X2 := Width;
  if Y2 > Height then Y2 := Height;

  for CY := Y1 to Y2 - 1 do
  begin
    RowPtr := BackBuf;
    Inc(RowPtr, CY * Stride + X1);
    for CX := X1 to X2 - 1 do
    begin
      RowPtr^ := Color;
      Inc(RowPtr);
    end;
  end;
end;

procedure TCanvas.DrawRectBorder(X, Y, W, H: Integer; Color: Cardinal);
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

procedure TCanvas.DrawText(X, Y: Integer; S: PAnsiChar; FgColor, BgColor: Cardinal);
var
  CX, Cnt: Integer;
begin
  if (S = nil) or (not Assigned(DrawCharProc)) then
    Exit;

  CX := X;
  Cnt := 0;
  while (S^ <> #0) and (Cnt < 128) do
  begin
    DrawCharProc(CX, Y, S^, FgColor, BgColor);
    Inc(CX, 8);
    Inc(S);
    Inc(Cnt);
  end;
end;

{ === TButton === }

procedure TButton.Draw(var Canvas: TCanvas; OriginX, OriginY: Integer);
var
  AbsX, AbsY, TextX, TextY, Len: Integer;
  FillCol: Cardinal;
begin
  if not Visible then
    Exit;

  AbsX := OriginX + X;
  AbsY := OriginY + Y;

  if Pressed then
    FillCol := PressedColor
  else
    FillCol := BgColor;

  Canvas.FillRect(AbsX, AbsY, W, H, FillCol);
  Canvas.DrawRectBorder(AbsX, AbsY, W, H, BorderColor);

  // キャプションを中央揃えで描画（押下中は1px右下へずらす）
  Len := SafeStrLen(Caption);
  TextX := AbsX + (W - Len * 8) div 2;
  TextY := AbsY + (H - 8) div 2;
  if Pressed then
  begin
    Inc(TextX);
    Inc(TextY);
  end;

  Canvas.DrawText(TextX, TextY, Caption, TextColor, FillCol);
end;

function TButton.HitTest(OriginX, OriginY, MX, MY: Integer): Boolean;
var
  AbsX, AbsY: Integer;
begin
  AbsX := OriginX + X;
  AbsY := OriginY + Y;
  Result := Visible and (MX >= AbsX) and (MX < AbsX + W) and (MY >= AbsY) and (MY < AbsY + H);
end;

{ === TWindow === }

procedure TWindow.ClearButtons;
begin
  ButtonCount := 0;
end;

function TWindow.AddButton(BtnId, AX, AY, AW, AH: Integer; ACaption: PAnsiChar; AOnClick: TButtonClickProc): Integer;
begin
  if ButtonCount >= MAX_BUTTONS then
    Exit(-1);

  Buttons[ButtonCount].Id := BtnId;
  Buttons[ButtonCount].X := AX;
  Buttons[ButtonCount].Y := AY;
  Buttons[ButtonCount].W := AW;
  Buttons[ButtonCount].H := AH;
  Buttons[ButtonCount].Caption := ACaption;
  Buttons[ButtonCount].BgColor := $00D1D5DB;
  Buttons[ButtonCount].PressedColor := $009CA3AF;
  Buttons[ButtonCount].TextColor := $00111827;
  Buttons[ButtonCount].BorderColor := $00374151;
  Buttons[ButtonCount].Visible := True;
  Buttons[ButtonCount].Pressed := False;
  Buttons[ButtonCount].OnClick := AOnClick;

  Result := ButtonCount;
  Inc(ButtonCount);
end;

function TWindow.ContentOriginX: Integer;
begin
  Result := X;
end;

function TWindow.ContentOriginY: Integer;
begin
  Result := Y + TitleHeight;
end;

procedure TWindow.Draw(var Canvas: TCanvas; IsActive: Boolean);
var
  TitleColor: Cardinal;
  CloseX, CloseY, I: Integer;
begin
  if not Visible then
    Exit;

  if IsActive then
    TitleColor := ActiveTitleColor
  else
    TitleColor := InactiveTitleColor;

  // 影
  Canvas.FillRect(X + 4, Y + 4, W, H, $00101820);

  // 本体とタイトルバー
  Canvas.FillRect(X, Y, W, H, BodyColor);
  Canvas.FillRect(X, Y, W, TitleHeight, TitleColor);

  // 外枠とタイトル下線
  Canvas.DrawRectBorder(X, Y, W, H, BorderColor);
  Canvas.FillRect(X, Y + TitleHeight, W, 1, BorderColor);

  // タイトル文字
  Canvas.DrawText(X + 8, Y + (TitleHeight - 8) div 2, Title, $00FFFFFF, TitleColor);

  // 閉じるボタン [X]
  CloseX := X + W - 20;
  CloseY := Y + 3;
  Canvas.FillRect(CloseX, CloseY, 16, TitleHeight - 6, $00C0392B);
  Canvas.DrawRectBorder(CloseX, CloseY, 16, TitleHeight - 6, $00FFFFFF);
  Canvas.DrawText(CloseX + 4, CloseY + (TitleHeight - 14) div 2, PAnsiChar('X'), $00FFFFFF, $00C0392B);

  // 本文
  if Line1 <> nil then
    Canvas.DrawText(X + 12, Y + TitleHeight + 16, Line1, TextColor, BodyColor);
  if Line2 <> nil then
    Canvas.DrawText(X + 12, Y + TitleHeight + 36, Line2, TextColor, BodyColor);

  // 配置されたボタン群を描画
  for I := 0 to ButtonCount - 1 do
    Buttons[I].Draw(Canvas, ContentOriginX, ContentOriginY);
end;

function TWindow.HitTest(MX, MY: Integer): Boolean;
begin
  Result := Visible and (MX >= X) and (MX < X + W) and (MY >= Y) and (MY < Y + H);
end;

function TWindow.HitCloseButton(MX, MY: Integer): Boolean;
var
  CloseX, CloseY: Integer;
begin
  CloseX := X + W - 20;
  CloseY := Y + 3;
  Result := (MX >= CloseX) and (MX < CloseX + 16) and
            (MY >= CloseY) and (MY < CloseY + TitleHeight - 6);
end;

function TWindow.HitTitleBar(MX, MY: Integer): Boolean;
begin
  Result := (MX >= X) and (MX < X + W) and (MY >= Y) and (MY < Y + TitleHeight);
end;

procedure TWindow.StartDrag(MX, MY: Integer);
begin
  Dragging := True;
  DragOffsetX := MX - X;
  DragOffsetY := MY - Y;
end;

procedure TWindow.StopDrag;
begin
  Dragging := False;
end;

procedure TWindow.DragTo(MX, MY, MaxWidth, MaxY: Integer);
begin
  X := MX - DragOffsetX;
  Y := MY - DragOffsetY;

  if X < 0 then X := 0;
  if Y < 0 then Y := 0;
  if X + W > MaxWidth then X := MaxWidth - W;
  if Y > MaxY then Y := MaxY;
end;

{ === TWindowManager === }

procedure TWindowManager.Clear;
begin
  Count := 0;
  DraggingIndex := -1;
  PressedWinIndex := -1;
  PressedBtnIndex := -1;
end;

function TWindowManager.Add(const AWin: TWindow): Integer;
begin
  if Count >= MAX_WINDOWS then
    Exit(-1);
  Wins[Count] := AWin;
  Wins[Count].Dragging := False;
  Result := Count;
  Inc(Count);
end;

procedure TWindowManager.BringToFront(Index: Integer);
var
  Temp: TWindow;
  I: Integer;
begin
  if (Index < 0) or (Index >= Count - 1) then
    Exit;

  Temp := Wins[Index];
  for I := Index to Count - 2 do
    Wins[I] := Wins[I + 1];
  Wins[Count - 1] := Temp;
end;

procedure TWindowManager.DrawTaskbar(var Canvas: TCanvas);
var
  BarY, I, BtnX, BtnW: Integer;
  BtnColor: Cardinal;
  IsActive: Boolean;
  ClockX: integer;
begin
  BarY := Canvas.Height - TASKBAR_HEIGHT;

  Canvas.FillRect(0, BarY, Canvas.Width, TASKBAR_HEIGHT, $001E293B);
  Canvas.FillRect(0, BarY, Canvas.Width, 1, $0064748B);

  // [Exit] ボタン
  Canvas.FillRect(6, BarY + 4, 52, TASKBAR_HEIGHT - 8, $00B91C1C);
  Canvas.DrawRectBorder(6, BarY + 4, 52, TASKBAR_HEIGHT - 8, $00FFFFFF);
  Canvas.DrawText(16, BarY + 10, PAnsiChar('+'), $00FFFFFF, $00B91C1C);

  if ClockText <> nil then
  begin
    ClockX := Canvas.Width - 78;
    Canvas.FillRect(ClockX - 4, BarY + 4, 76, TASKBAR_HEIGHT - 8, $000F172A);
    Canvas.DrawRectBorder(ClockX - 4, BarY + 4, 76, TASKBAR_HEIGHT - 8, $0064748B);
    Canvas.DrawText(ClockX, BarY + 10, ClockText, $00FFFFFF, $000F172A);
  end;

  BtnW := 120;
  for I := 0 to Count - 1 do
  begin
    BtnX := 66 + (Wins[I].Id * (BtnW + 6));
    if BtnX + BtnW > Canvas.Width - 6 then
      Continue;

    IsActive := (I = Count - 1) and Wins[I].Visible;
    if IsActive then
      BtnColor := $002563EB
    else if Wins[I].Visible then
      BtnColor := $00475569
    else
      BtnColor := $000F172A;

    Canvas.FillRect(BtnX, BarY + 4, BtnW, TASKBAR_HEIGHT - 8, BtnColor);
    Canvas.DrawRectBorder(BtnX, BarY + 4, BtnW, TASKBAR_HEIGHT - 8, $00CBD5E1);
    Canvas.DrawText(BtnX + 6, BarY + 10, Wins[I].Title, $00FFFFFF, BtnColor);
  end;
end;

procedure TWindowManager.DrawAll(var Canvas: TCanvas; DesktopColor: Cardinal);
var
  I: Integer;
begin
  Canvas.FillRect(0, 0, Canvas.Width, Canvas.Height - TASKBAR_HEIGHT, DesktopColor);

  for I := 0 to Count - 1 do
    Wins[I].Draw(Canvas, I = Count - 1);

  DrawTaskbar(Canvas);
end;

function TWindowManager.UpdateMouse(const Canvas: TCanvas; MX, MY: Integer; Buttons, PrevButtons: Byte; out RequestExit: Boolean): Boolean;
var
  LeftDown, LeftPressed, LeftReleased: Boolean;
  BarY, I, J, BtnX, BtnW, MaxWinY: Integer;
  OX, OY: Integer;
  WinId, BtnId: Integer;
  ClickProc: TButtonClickProc;
begin
  Result := False;
  RequestExit := False;

  LeftDown := (Buttons and $01) <> 0;
  LeftPressed := LeftDown and ((PrevButtons and $01) = 0);
  LeftReleased := (not LeftDown) and ((PrevButtons and $01) <> 0);
  BarY := Canvas.Height - TASKBAR_HEIGHT;

  // 1. 左ボタン押下
  if LeftPressed then
  begin
    // タスクバー判定
    if MY >= BarY then
    begin
      if (MX >= 6) and (MX < 58) and (MY >= BarY + 4) and (MY < BarY + TASKBAR_HEIGHT - 4) then
      begin
        RequestExit := True;
        Exit(False);
      end;

      BtnW := 120;
      for I := 0 to Count - 1 do
      begin
        BtnX := 66 + (Wins[I].Id * (BtnW + 6));
        if (MX >= BtnX) and (MX < BtnX + BtnW) and (MY >= BarY + 4) and (MY < BarY + TASKBAR_HEIGHT - 4) then
        begin
          Wins[I].Visible := True;
          BringToFront(I);
          Exit(True);
        end;
      end;

      Exit(False);
    end;

    // ウィンドウ判定（最前面から背面へ）
    for I := Count - 1 downto 0 do
    begin
      if not Wins[I].HitTest(MX, MY) then
        Continue;

      if Wins[I].HitCloseButton(MX, MY) then
      begin
        Wins[I].Visible := False;
        Wins[I].StopDrag;
        DraggingIndex := -1;
        Exit(True);
      end;

      if I < Count - 1 then
      begin
        BringToFront(I);
//        I := Count - 1;
        Result := True;
      end;

      // ウィンドウ内のボタン押下判定
      OX := Wins[I].ContentOriginX;
      OY := Wins[I].ContentOriginY;
      for J := 0 to Wins[I].ButtonCount - 1 do
      begin
        if Wins[I].Buttons[J].HitTest(OX, OY, MX, MY) then
        begin
          Wins[I].Buttons[J].Pressed := True;
          PressedWinIndex := I;
          PressedBtnIndex := J;
          Exit(True);
        end;
      end;

      // タイトルバーならドラッグ開始
      if Wins[I].HitTitleBar(MX, MY) then
      begin
        Wins[I].StartDrag(MX, MY);
        DraggingIndex := I;
      end;

      Exit(Result);
    end;
  end;

  // 2. ボタン押下からのリリース（クリック確定）
  if LeftReleased and (PressedWinIndex >= 0) and (PressedBtnIndex >= 0) then
  begin
    I := PressedWinIndex;
    J := PressedBtnIndex;
    PressedWinIndex := -1;
    PressedBtnIndex := -1;

    if (I < Count) and (J < Wins[I].ButtonCount) then
    begin
      Wins[I].Buttons[J].Pressed := False;
      OX := Wins[I].ContentOriginX;
      OY := Wins[I].ContentOriginY;
      if Wins[I].Buttons[J].HitTest(OX, OY, MX, MY) and Assigned(Wins[I].Buttons[J].OnClick) then
      begin
        WinId := Wins[I].Id;
        BtnId := Wins[I].Buttons[J].Id;
        ClickProc := Wins[I].Buttons[J].OnClick;
        ClickProc(WinId, BtnId);
      end;
      Result := True;
    end;
  end;

  // 3. ドラッグ中の移動処理
  if DraggingIndex >= 0 then
  begin
    if LeftDown then
    begin
      MaxWinY := Canvas.Height - TASKBAR_HEIGHT - Wins[DraggingIndex].TitleHeight;
      Wins[DraggingIndex].DragTo(MX, MY, Canvas.Width, MaxWinY);
      Result := True;
    end
    else
    begin
      Wins[DraggingIndex].StopDrag;
      DraggingIndex := -1;
    end;
  end;
end;

end.

