unit Window;

interface

uses
  Console;

type
  TButtonClickProc = procedure(WinId, BtnId: Integer);

const
  MAX_WINDOWS    = 8;
  MAX_BUTTONS    = 6;
  TASKBAR_HEIGHT = 28;

type
  { --- 描画キャンバス --- }
  TCanvas = record
    BackBuf: PCardinal;
    Width: Integer;
    Height: Integer;
    Stride: Integer;

    procedure Init(ABackBuf: PCardinal; AWidth, AHeight, AStride: Integer);
    procedure PutPixel(X, Y: Integer; Color: Cardinal);
    procedure FillRect(X, Y, W, H: Integer; Color: Cardinal);
    procedure DrawRectBorder(X, Y, W, H: Integer; Color: Cardinal);
    procedure DrawText(X, Y: Integer; S: PAnsiChar; FgColor, BgColor: Cardinal);
    procedure DrawWrappedText(X, Y, MaxW, MaxH: Integer; S: PAnsiChar; FgColor, BgColor: Cardinal; ShowCaret: Boolean = False);
    procedure DrawCharPx(X, Y: Integer; Ch: AnsiChar; FgColor,
      BgColor: Cardinal);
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

    TextBody: PAnsiChar; // nil 以外なら複数行折り返しで描画する
    ShowCaret: Boolean;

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
    ClockText: PAnsiChar;

    procedure Clear;
    function Add(const AWin: TWindow): Integer;
    procedure BringToFront(Index: Integer);
    procedure DrawTaskbar(var Canvas: TCanvas);
    procedure DrawAll(var Canvas: TCanvas; DesktopColor: Cardinal);
    function UpdateMouse(const Canvas: TCanvas; MX, MY: Integer; Buttons, PrevButtons: Byte; out RequestExit: Boolean): Boolean;
    procedure DrawClock(var Canvas: TCanvas; out RX, RY, RW, RH: Integer);
  end;

implementation

const
  // リロケーション非依存の静的配列定数（RIP 相対アドレッシングで安全に参照）
  S_CLOSE_X:   array[0..1] of AnsiChar = 'X'#0;
  S_EXIT_MARK: array[0..1] of AnsiChar = '+'#0;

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

procedure TCanvas.Init(ABackBuf: PCardinal; AWidth, AHeight, AStride: Integer);
var
  NeededPages: UInt64;
  BufferBytes: UInt64;
begin
  Width := AWidth;
  Height := AHeight;
  Stride := AStride;
  BackBuf:=ABackBuf;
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
  X1, Y1, X2, Y2, CY, Span, PairCount: Integer;
  Color64: UInt64;
  RowPtr: PCardinal;
  P64: PUInt64;
begin
  if (BackBuf = nil) or (W <= 0) or (H <= 0) then
    Exit;

  X1 := X;
  Y1 := Y;
  X2 := X + W;
  Y2 := Y + H;

  if X1 < 0 then X1 := 0;
  if Y1 < 0 then Y1 := 0;
  if X2 > Width then X2 := Width;
  if Y2 > Height then Y2 := Height;

  if (X1 >= X2) or (Y1 >= Y2) then
    Exit;

  Color64 := UInt64(Color) or (UInt64(Color) shl 32);

  for CY := Y1 to Y2 - 1 do
  begin
    RowPtr := BackBuf;
    Inc(RowPtr, CY * Stride + X1);
    Span := X2 - X1;

    // 先頭アドレスが 8 バイト境界でなければ 1 ピクセルだけ先に塗って揃える
    if (Span > 0) and ((NativeUInt(RowPtr) and 4) <> 0) then
    begin
      RowPtr^ := Color;
      Inc(RowPtr);
      Dec(Span);
    end;

    // 2 ピクセル（8 バイト）ずつ一括書き込み
    P64 := PUInt64(RowPtr);
    PairCount := Span shr 1;
    while PairCount > 0 do
    begin
      P64^ := Color64;
      Inc(P64);
      Dec(PairCount);
    end;

    // 端数が 1 ピクセル残った場合は最後に塗る
    if (Span and 1) <> 0 then
      PCardinal(P64)^ := Color;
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

procedure TCanvas.DrawCharPx(X, Y: Integer; Ch: AnsiChar; FgColor, BgColor: Cardinal);
var
  Row, Col: Integer;
  X0, X1, Y0, Y1: Integer;
  GlyphRow: Byte;
  BitMask: Byte;
  RowPtr: PCardinal;
  PixelPtr: PCardinal;
  CharIdx: Integer;
begin
  // 1. 文字全体が画面外（またはクリップ領域外）なら即終了
  if (X + FONT_W <= 0) or (X >= Width) or (Y + FONT_H <= 0) or (Y >= Height) then
    Exit;

  if BackBuf = nil then Exit;

  // 制御文字や未定義文字のガード（例：ASCII 32..126 のみ収録している場合）
  CharIdx := Ord(Ch);
  if (CharIdx < $20) or (CharIdx > $7E) then
    CharIdx := Ord('?');

  // 2. クリップ済み描画範囲を先に確定（内側ループで if を回さない）
  X0 := 0;
  if X < 0 then
    X0 := -X;

  X1 := FONT_W - 1;
  if X + X1 >= Width then
    X1 := Width - 1 - X;

  Y0 := 0;
  if Y < 0 then
    Y0 := -Y;

  Y1 := FONT_H - 1;
  if Y + Y1 >= Height then
    Y1 := Height - 1 - Y;

  // 3. 最初の行の先頭アドレスを計算（Pitch がバイト幅なら PByte で加算）
  RowPtr := Backbuf;
  inc(RowPtr,(Y + Y0) * Stride + (X + X0));

  for Row := Y0 to Y1 do
  begin
    GlyphRow := GetFontRow(CharIdx, Row);

    PixelPtr := RowPtr;
    BitMask := Byte($80 shr X0);

    for Col := X0 to X1 do
    begin
      if (GlyphRow and BitMask) <> 0 then
        PixelPtr^ := FgColor
      else
        PixelPtr^ := BgColor;

      Inc(PixelPtr);
      BitMask := BitMask shr 1;
    end;

    // 次の行の先頭へ移動
    Inc(RowPtr, Stride);
  end;
end;

procedure TCanvas.DrawText(X, Y: Integer; S: PAnsiChar; FgColor, BgColor: Cardinal);
var
  CX, Cnt: Integer;
begin
  if S = nil then
    Exit;

  CX := X;
  Cnt := 0;
  while (S^ <> #0) and (Cnt < 128) do
  begin
    DrawCharPx(CX, Y, S^, FgColor, BgColor);
    Inc(CX, FONT_W);
    Inc(S);
    Inc(Cnt);
  end;
end;

procedure TCanvas.DrawWrappedText(X, Y, MaxW, MaxH: Integer; S: PAnsiChar; FgColor, BgColor: Cardinal; ShowCaret: Boolean = False);
const
  CHAR_W = FONT_W;
  LINE_H = 10; // 8px フォント + 行間 2px
var
  CurX, CurY, EndY: Integer;
  MaxChars, Len: Integer;
  LineStart, LineEnd, P, LastSpace: PAnsiChar;
  EndedWithNewLine: Boolean;
begin
  if S = nil then
    Exit;

  MaxChars := MaxW div CHAR_W;
  if MaxChars <= 0 then
    Exit;

  CurX := X;
  CurY := Y;
  EndY := Y + MaxH - LINE_H;

  while (S^ <> #0) and (CurY <= EndY) do
  begin
    LineStart := S;
    P := S;
    Len := 0;
    LastSpace := nil;

    // 1行に収まる範囲を先読みし、最後のスペース位置を記録
    while (P^ <> #0) and (P^ <> #10) and (P^ <> #13) and (Len < MaxChars) do
    begin
      if P^ = ' ' then
        LastSpace := P;
      Inc(P);
      Inc(Len);
    end;

    // 改行位置を決定
    if (P^ = #0) or (P^ = #10) or (P^ = #13) or (P^ = ' ') then
      LineEnd := P
    else if LastSpace <> nil then
      LineEnd := LastSpace
    else
      LineEnd := P;

    // 1行分を描画
    CurX := X;
    P := LineStart;
    while P < LineEnd do
    begin
      DrawCharPx(CurX, CurY, P^, FgColor, BgColor);
      Inc(CurX, CHAR_W);
      Inc(P);
    end;

    // 次の行の先頭へ進める
    S := LineEnd;
    EndedWithNewLine := False;

    if S^ = ' ' then
    begin
      while S^ = ' ' do
        Inc(S);
    end;
    if S^ = #13 then
      Inc(S);
    if S^ = #10 then
    begin
      Inc(S);
      EndedWithNewLine := True;
    end;

    // まだ文字が続く、または末尾が改行なら次の行へ
    if (S^ <> #0) or EndedWithNewLine then
    begin
      CurX := X;
      Inc(CurY, LINE_H);
    end;
  end;

  // 末尾にキャレット（2x8 の縦線）を描画
  if ShowCaret and (CurY <= EndY) then
  begin
    // 行幅ちょうどで折り返された場合は次行先頭へ
    if CurX > X + MaxW - 2 then
    begin
      CurX := X;
      Inc(CurY, LINE_H);
    end;
    if CurY <= EndY then
      FillRect(CurX, CurY, 2, 8, FgColor);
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
  Canvas.DrawText(CloseX + 4, CloseY + (TitleHeight - 14) div 2, @S_CLOSE_X[0], $00FFFFFF, $00C0392B);

  // 本文描画
  if TextBody <> nil then
    Canvas.DrawWrappedText(
      X + 8,
      Y + TitleHeight + 8,
      W - 16,
      H - TitleHeight - 16,
      TextBody,
      TextColor,
      BodyColor,
      ShowCaret
    )
  else
  begin
    if Line1 <> nil then
      Canvas.DrawText(X + 8, Y + TitleHeight + 8, Line1, TextColor, BodyColor);
    if Line2 <> nil then
      Canvas.DrawText(X + 8, Y + TitleHeight + 22, Line2, TextColor, BodyColor);
  end;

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

  if X + W > MaxWidth then X := MaxWidth - W;
  if X < 0 then X := 0;
  if Y > MaxY then Y := MaxY;
  if Y < 0 then Y := 0;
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

// Window.pas の TWindowManager に追加
procedure TWindowManager.DrawClock(var Canvas: TCanvas; out RX, RY, RW, RH: Integer);
var
  BarY, ClockX: Integer;
begin
  if ClockText = nil then
  begin
    RX := 0; RY := 0; RW := 0; RH := 0;
    Exit;
  end;

  BarY := Canvas.Height - TASKBAR_HEIGHT;
  ClockX := Canvas.Width - 166;
  RX := ClockX - 4;
  RY := BarY + 4;
  RW := 162;
  RH := TASKBAR_HEIGHT - 8;

  Canvas.FillRect(RX, RY, RW, RH, $000F172A);
  Canvas.DrawRectBorder(RX, RY, RW, RH, $0064748B);
  Canvas.DrawText(ClockX, BarY + 10, ClockText, $00FFFFFF, $000F172A);
end;

procedure TWindowManager.DrawTaskbar(var Canvas: TCanvas);
var
  BarY, I, BtnX, BtnW, MaxRight: Integer;
  BtnColor: Cardinal;
  IsActive: Boolean;
  ClockX: Integer;
  TopVisibleIdx: integer;
begin
  BarY := Canvas.Height - TASKBAR_HEIGHT;

  Canvas.FillRect(0, BarY, Canvas.Width, TASKBAR_HEIGHT, $001E293B);
  Canvas.FillRect(0, BarY, Canvas.Width, 1, $0064748B);

  // [Exit] ボタン
  Canvas.FillRect(6, BarY + 4, 52, TASKBAR_HEIGHT - 8, $00B91C1C);
  Canvas.DrawRectBorder(6, BarY + 4, 52, TASKBAR_HEIGHT - 8, $00FFFFFF);
  Canvas.DrawText(16, BarY + 10, @S_EXIT_MARK[0], $00FFFFFF, $00B91C1C);

  MaxRight := Canvas.Width - 6;
  if ClockText <> nil then
  begin
    ClockX := Canvas.Width - 166;
    MaxRight := ClockX - 8; // 時計枠（ClockX - 4）と重ならないように余白を確保
    Canvas.FillRect(ClockX - 4, BarY + 4, 162, TASKBAR_HEIGHT - 8, $000F172A);
    Canvas.DrawRectBorder(ClockX - 4, BarY + 4, 162, TASKBAR_HEIGHT - 8, $0064748B);
    Canvas.DrawText(ClockX, BarY + 10, ClockText, $00FFFFFF, $000F172A);
  end;

    // DrawTaskbar 内の BtnW := 120; の直前に追加
  TopVisibleIdx := -1;
  for I := Count - 1 downto 0 do
  begin
    if Wins[I].Visible then
    begin
      TopVisibleIdx := I;
      Break;
    end;
  end;


  BtnW := 120;
  for I := 0 to Count - 1 do
  begin
    if Wins[I].Id < 0 then
      Continue;
    BtnX := 66 + (Wins[I].Id * (BtnW + 6));
    if BtnX + BtnW > MaxRight then
      Continue;

    // ループ内の IsActive 判定を差し替え
    IsActive := (I = TopVisibleIdx);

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
  I, TopVisibleIdx: Integer;
begin
  Canvas.FillRect(0, 0, Canvas.Width, Canvas.Height - TASKBAR_HEIGHT, DesktopColor);

  TopVisibleIdx := -1;
  for I := Count - 1 downto 0 do
  begin
    if Wins[I].Visible then
    begin
      TopVisibleIdx := I;
      Break;
    end;
  end;

  for I := 0 to Count - 1 do
    Wins[I].Draw(Canvas, I = TopVisibleIdx);

  DrawTaskbar(Canvas);
end;

function TWindowManager.UpdateMouse(const Canvas: TCanvas; MX, MY: Integer; Buttons, PrevButtons: Byte; out RequestExit: Boolean): Boolean;
var
  LeftDown, LeftPressed, LeftReleased: Boolean;
  BarY, I, J, ActiveIdx, BtnX, BtnW, MaxRight, MaxWinY: Integer;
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

      MaxRight := Canvas.Width - 6;
      if ClockText <> nil then
        MaxRight := Canvas.Width - 166 - 8;

      BtnW := 120;
      for I := 0 to Count - 1 do
      begin
        if Wins[I].Id < 0 then
          Continue;
        BtnX := 66 + (Wins[I].Id * (BtnW + 6));
        if BtnX + BtnW > MaxRight then
          Continue;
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
        PressedWinIndex := -1;
        PressedBtnIndex := -1;
        Exit(True);
      end;

      ActiveIdx := I;
      if I < Count - 1 then
      begin
        BringToFront(I);
        ActiveIdx := Count - 1;
        Result := True;
      end;

      // ウィンドウ内のボタン押下判定
      OX := Wins[ActiveIdx].ContentOriginX;
      OY := Wins[ActiveIdx].ContentOriginY;
      for J := 0 to Wins[ActiveIdx].ButtonCount - 1 do
      begin
        if Wins[ActiveIdx].Buttons[J].HitTest(OX, OY, MX, MY) then
        begin
          Wins[ActiveIdx].Buttons[J].Pressed := True;
          PressedWinIndex := ActiveIdx;
          PressedBtnIndex := J;
          Exit(True);
        end;
      end;

      // タイトルバーならドラッグ開始
      if Wins[ActiveIdx].HitTitleBar(MX, MY) then
      begin
        Wins[ActiveIdx].StartDrag(MX, MY);
        DraggingIndex := ActiveIdx;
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

