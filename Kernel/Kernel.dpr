program Kernel;

{$APPTYPE CONSOLE}

uses
  PhysMem in 'PhysMem.pas',
  Console in 'Console.pas',
  Keyboard in 'Keyboard.pas',
  Idt in 'Idt.pas',
  Mouse in 'Mouse.pas',
  Window in 'Window.pas',
  Assembler in 'Assembler.pas',
  Timer in 'Timer.pas',
  Rtc in 'Rtc.pas',
  RamFs in 'RamFs.pas',
  ModAbi in 'ModAbi.pas';

type
  PBootInfo = ^TBootInfo;
  TBootInfo = record
    FrameBufferBase: UInt64;
    FrameBufferSize: NativeUInt;
    HorizontalResolution: Cardinal;
    VerticalResolution: Cardinal;
    PixelsPerScanLine: Cardinal;
    PixelFormat: Cardinal;
    MemoryMap: Pointer;
    MemoryMapSize: NativeUInt;
    DescriptorSize: NativeUInt;
  end;

const
  WIN_ID_FILER    = 2;
  WIN_ID_VIEWER   = 3;
  BTN_ID_SAVE     = 4;
  BTN_ID_DELETE   = 98;
  BTN_ID_REFRESH  = 99;
  BTN_ID_FILEBASE = 100;
  MAX_FILER_BTNS  = 8; // Delete 分で固定ボタンが2個になるため、MAX_BUTTONS の上限に注意

  S_EMPTY: array[0..0] of AnsiChar = #0;

  S_BTN_CLICKED:       array[0..15] of AnsiChar = 'Button clicked!'#0;
  S_FILE_DELETED:      array[0..13] of AnsiChar = 'File deleted.'#0;
  S_DELETE_FAILED:     array[0..14] of AnsiChar = 'Delete failed.'#0;
  S_SELECT_FILE_FIRST: array[0..20] of AnsiChar = 'Select a file first.'#0;
  S_SAVED_TO_RAMFS:    array[0..15] of AnsiChar = 'Saved to RamFS.'#0;
  S_EDITING_IN_VIEWER: array[0..18] of AnsiChar = 'Editing in viewer.'#0;
  S_BTN_REFRESH:       array[0..7]  of AnsiChar = 'Refresh'#0;
  S_BTN_DELETE:        array[0..6]  of AnsiChar = 'Delete'#0;
  S_RAMFS_NOT_INIT:    array[0..22] of AnsiChar = 'RamFS not initialized.'#0;
  S_NO_FILES:          array[0..10] of AnsiChar = '(No files)'#0;
  S_CLICK_FILE_BTN:    array[0..20] of AnsiChar = 'Click a file button.'#0;

  S_WIN1_TITLE: array[0..8]  of AnsiChar = 'Window 1'#0;
  S_WIN1_LINE1: array[0..22] of AnsiChar = 'DelphiOS OOP-Style GUI'#0;
  S_WIN1_LINE2: array[0..24] of AnsiChar = 'Click to bring to front.'#0;
  S_BTN_CLICK:  array[0..5]  of AnsiChar = 'Click'#0;
  S_BTN_CLOSE:  array[0..5]  of AnsiChar = 'Close'#0;
  S_BTN_REBOOT: array[0..6]  of AnsiChar = 'Reboot'#0;

  S_WIN2_TITLE: array[0..8]  of AnsiChar = 'Window 2'#0;
  S_WIN2_LINE1: array[0..23] of AnsiChar = 'Drag title bar to move.'#0;
  S_WIN2_LINE2: array[0..25] of AnsiChar = 'Click [X] to hide window.'#0;

  S_FILER_TITLE:   array[0..11] of AnsiChar = 'RamFS Filer'#0;
  S_NOTEPAD_TITLE: array[0..7]  of AnsiChar = 'Notepad'#0;
  S_BTN_SAVE:      array[0..4]  of AnsiChar = 'Save'#0;

  S_FILE_README:    array[0..10] of AnsiChar = 'readme.txt'#0;
  S_CONTENT_README: array[0..26] of AnsiChar = 'Welcome to DelphiOS RamFS!'#0;
  S_FILE_HELLO:     array[0..9]  of AnsiChar = 'hello.txt'#0;
  S_CONTENT_HELLO:  array[0..29] of AnsiChar = 'Hello from bare-metal Delphi.'#0;

  // ミニシェルコマンド・ラベル
  S_CMD_HELP:   array[0..4] of AnsiChar = 'help'#0;
  S_CMD_MEM:    array[0..3] of AnsiChar = 'mem'#0;
  S_CMD_CLEAR:  array[0..5] of AnsiChar = 'clear'#0;
  S_CMD_ECHO:   array[0..5] of AnsiChar = 'echo '#0;
  S_CMD_LS:     array[0..2] of AnsiChar = 'ls'#0;
  S_CMD_CAT:    array[0..4] of AnsiChar = 'cat '#0;
  S_CMD_RM:     array[0..3] of AnsiChar = 'rm '#0;
  S_CMD_WRITE:  array[0..6] of AnsiChar = 'write '#0;
  S_CMD_GUI:    array[0..3] of AnsiChar = 'gui'#0;
  S_CMD_DEMO:   array[0..4] of AnsiChar = 'demo'#0;
  S_CMD_REBOOT: array[0..6] of AnsiChar = 'reboot'#0;
  S_CMD_HALT:   array[0..4] of AnsiChar = 'halt'#0;

  // RunDemo 用文字列定数
  S_DEMO_START:         array[0..24] of AnsiChar = '=== RamFs Demo Start ==='#0;
  S_DEMO_END:           array[0..22] of AnsiChar = '=== RamFs Demo End ==='#0;
  S_DEMO_ERR_INIT:      array[0..20] of AnsiChar = '[ERR] FS.Init failed'#0;
  S_DEMO_OK_INIT:       array[0..13] of AnsiChar = '[OK]  FS.Init'#0;
  S_DEMO_ERR_WRITE:     array[0..22] of AnsiChar = '[ERR] WriteText failed'#0;
  S_DEMO_FILE_TEST:     array[0..13] of AnsiChar = 'demo_test.txt'#0;
  S_DEMO_TEXT1:         array[0..28] of AnsiChar = 'Hello, Multi-Indirect RamFs!'#0;
  S_DEMO_TEXT2:         array[0..8]  of AnsiChar = 'Updated!'#0;
  S_DEMO_OK_READ:       array[0..17] of AnsiChar = '[OK]  Read back: '#0;
  S_DEMO_OK_OVERWRITE:  array[0..31] of AnsiChar = '[OK]  Overwrite, FreePageCount='#0;
  S_DEMO_OK_DELETE:     array[0..41] of AnsiChar = '[OK]  Delete & page returned to freelist'#0;
  S_DEMO_ERR_DELETE:    array[0..32] of AnsiChar = '[ERR] Delete verification failed'#0;

  S_DEMO_FILE_SPARSE:   array[0..10] of AnsiChar = 'sparse.bin'#0;
  S_DEMO_BOUNDARY_MSG:  array[0..15] of AnsiChar = 'BOUNDARY_TEST_!'#0;
  S_DEMO_ERR_SPARSE_CR: array[0..30] of AnsiChar = '[ERR] Create sparse.bin failed'#0;
  S_DEMO_OK_IND2:       array[0..26] of AnsiChar = '[OK]  Indirect2 readback: '#0;
  S_DEMO_ERR_IND2:      array[0..31] of AnsiChar = '[ERR] Indirect2 readback failed'#0;
  S_DEMO_OK_ZERO:       array[0..31] of AnsiChar = '[OK]  Sparse gap returned zeros'#0;
  S_DEMO_ERR_ZERO:      array[0..34] of AnsiChar = '[ERR] Sparse gap was not zero-fill'#0;
  S_DEMO_ERR_COPY:      array[0..43] of AnsiChar = '[ERR] CopyToFile across boundaries failed'#0;
  S_DEMO_INFO_ALLOC:    array[0..23] of AnsiChar = '[INFO] AllocatedBytes: '#0;
  S_DEMO_ARROW:         array[0..4]  of AnsiChar = ' -> '#0;
  S_DEMO_INFO_FREE:     array[0..22] of AnsiChar = '[INFO] FreePageCount: '#0;

var
  SelectedFileSlot: Integer = -1;
  EditorFileSlot: Integer = -1;
  EditorBuf: array[0..PAGE_SIZE - 1] of AnsiChar;
  EditorLen: Integer = 0;

  CmdBuf: array[0..127] of AnsiChar;

  PrevMouseX: Integer = -1;
  PrevMouseY: Integer = -1;

  GuiCanvas: TCanvas;
  WinMgr: TWindowManager;

  GOsApi: TOsApi;

// バックバッファの該当領域（12x12）を実画面へ戻してカーソルを消す
procedure RestoreMouseBg(MX, MY: Integer);
var
  DX, DY, SX, SY: Integer;
  Dst, Src: PCardinal;
begin
  if (MX < 0) or (MY < 0) then
    Exit;
  for DY := 0 to 11 do
  begin
    SY := MY + DY;
    if (SY < 0) or (SY >= Integer(Con.Height)) then
      Continue;
    for DX := 0 to 11 do
    begin
      SX := MX + DX;
      if (SX < 0) or (SX >= Integer(Con.Width)) then
        Continue;
      Src := Con.BackBuf;
      Inc(Src, SY * Integer(Con.Stride) + SX);
      Dst := Con.HWFB;
      Inc(Dst, SY * Integer(Con.Stride) + SX);
      Dst^ := Src^;
    end;
  end;
end;

// 実画面（HWFB）上にマウスカーソル（白い矢印／クリック時は赤）を描く
procedure DrawMouseCursor(MX, MY: Integer; Buttons: Byte);
const
  CursorShape: array[0..11] of Word = (
    %100000000000,
    %110000000000,
    %111000000000,
    %111100000000,
    %111110000000,
    %111111000000,
    %111111100000,
    %111111110000,
    %111110000000,
    %110110000000,
    %100011000000,
    %000011000000
  );
var
  DX, DY, SX, SY: Integer;
  Color: Cardinal;
  Dst: PCardinal;
begin
  RestoreMouseBg(PrevMouseX, PrevMouseY);

  if (Buttons and $01) <> 0 then
    Color := MakeColor(Con.PixelFormat, 255, 80, 80)   // 左クリック中は赤
  else if (Buttons and $02) <> 0 then
    Color := MakeColor(Con.PixelFormat, 80, 255, 80)   // 右クリック中は緑
  else
    Color := MakeColor(Con.PixelFormat, 255, 255, 255); // 通常は白

  for DY := 0 to 11 do
  begin
    SY := MY + DY;
    if (SY < 0) or (SY >= Integer(Con.Height)) then
      Continue;
    for DX := 0 to 11 do
    begin
      SX := MX + DX;
      if (SX < 0) or (SX >= Integer(Con.Width)) then
        Continue;
      if (CursorShape[DY] and (1 shl (11 - DX))) <> 0 then
      begin
        Dst := Con.HWFB;
        Inc(Dst, SY * Integer(Con.Stride) + SX);
        Dst^ := Color;
      end;
    end;
  end;

  PrevMouseX := MX;
  PrevMouseY := MY;
end;

procedure PopulateFilerWindow(var W: TWindow); forward;

procedure LoadFileToEditor(SlotIdx: Integer);
var
  BytesRead: Cardinal;
begin
  EditorFileSlot := SlotIdx;
  EditorLen := 0;
  EditorBuf[0] := #0;

  if (FS.Files = nil) or (SlotIdx < 0) or (SlotIdx >= MAX_FILES) or (not FS.Files^[SlotIdx].Used) then
    Exit;

  if TRamFs.CopyFromFile(FS.Files^[SlotIdx], 0, PByte(@EditorBuf[0]), PAGE_SIZE - 1, BytesRead) then
  begin
    EditorBuf[BytesRead] := #0;
    EditorLen := Integer(BytesRead);
  end;
end;

procedure OnWindowButtonClick(WinId, BtnId: Integer);
var
  I: Integer;
begin
  case BtnId of
    1: // 「Click」ボタン: クリックしたウィンドウの文言を切り替える
      begin
        for I := 0 to WinMgr.Count - 1 do
          if WinMgr.Wins[I].Id = WinId then
          begin
            WinMgr.Wins[I].Line2 := @S_BTN_CLICKED[0];
            Break;
          end;
      end;

    2: // 「Close」ボタン: そのウィンドウを非表示にする
      for I := 0 to WinMgr.Count - 1 do
        if WinMgr.Wins[I].Id = WinId then
        begin
          WinMgr.Wins[I].Visible := False;
          Break;
        end;

    3: // 「Reboot」ボタン: システム再起動
      SystemReboot;

    BTN_ID_REFRESH:
      begin
        SelectedFileSlot := -1;
        for I := 0 to WinMgr.Count - 1 do
          if WinMgr.Wins[I].Id = WinId then
          begin
            PopulateFilerWindow(WinMgr.Wins[I]);
            Break;
          end;
      end;

    BTN_ID_DELETE:
      begin
        for I := 0 to WinMgr.Count - 1 do
          if WinMgr.Wins[I].Id = WinId then
          begin
            if (FS.Files <> nil) and
               (SelectedFileSlot >= 0) and (SelectedFileSlot < MAX_FILES) and
               FS.Files^[SelectedFileSlot].Used then
            begin
              if FS.Delete(@FS.Files^[SelectedFileSlot].Name[0]) then
              begin
                if SelectedFileSlot = EditorFileSlot then
                begin
                  EditorFileSlot := -1;
                  EditorLen := 0;
                  EditorBuf[0] := #0;
                end;

                SelectedFileSlot := -1;
                PopulateFilerWindow(WinMgr.Wins[I]);
                WinMgr.Wins[I].Line1 := @S_FILE_DELETED[0];
                WinMgr.Wins[I].Line2 := @S_EMPTY[0];
              end
              else
                WinMgr.Wins[I].Line2 := @S_DELETE_FAILED[0];
            end
            else
              WinMgr.Wins[I].Line1 := @S_SELECT_FILE_FIRST[0];
            Break;
          end;
      end;

    BTN_ID_SAVE:
      begin
        if (WinId = WIN_ID_VIEWER) and (FS.Files <> nil) and
           (EditorFileSlot >= 0) and (EditorFileSlot < MAX_FILES) and
           FS.Files^[EditorFileSlot].Used and
           (EditorLen >= 0) and (EditorLen < PAGE_SIZE) then
        begin
          EditorBuf[EditorLen] := #0;
          if FS.WriteText(@FS.Files^[EditorFileSlot].Name[0], @EditorBuf[0]) then
          begin
            for I := 0 to WinMgr.Count - 1 do
              if WinMgr.Wins[I].Id = WIN_ID_FILER then
              begin
                WinMgr.Wins[I].Line2 := @S_SAVED_TO_RAMFS[0];
                Break;
              end;
          end;
        end;
      end;

    else
      if (WinId = WIN_ID_FILER) and (BtnId >= BTN_ID_FILEBASE) then
      begin
        var SlotIdx := BtnId - BTN_ID_FILEBASE;
        if (FS.Files <> nil) and (SlotIdx >= 0) and (SlotIdx < MAX_FILES) and FS.Files^[SlotIdx].Used then
        begin
          SelectedFileSlot := SlotIdx;
          LoadFileToEditor(SlotIdx);

          for I := 0 to WinMgr.Count - 1 do
          begin
            if WinMgr.Wins[I].Id = WIN_ID_FILER then
            begin
              WinMgr.Wins[I].Line1 := @FS.Files^[SlotIdx].Name[0];
              WinMgr.Wins[I].Line2 := @S_EDITING_IN_VIEWER[0];
            end
            else if WinMgr.Wins[I].Id = WIN_ID_VIEWER then
            begin
              WinMgr.Wins[I].Title := @FS.Files^[SlotIdx].Name[0];
              WinMgr.Wins[I].TextBody := @EditorBuf[0];
              WinMgr.Wins[I].Visible := True;
            end;
          end;
        end;
      end;
  end;
end;

procedure PopulateFilerWindow(var W: TWindow);
var
  I, Shown: Integer;
begin
  W.ClearButtons;
  W.AddButton(BTN_ID_REFRESH, 16, 122, 88, 26, @S_BTN_REFRESH[0], @OnWindowButtonClick);
  W.AddButton(BTN_ID_DELETE,  112, 122, 88, 26, @S_BTN_DELETE[0], @OnWindowButtonClick);

  if FS.Files = nil then
  begin
    W.Line1 := @S_RAMFS_NOT_INIT[0];
    W.Line2 := @S_EMPTY[0];
    Exit;
  end;

  Shown := 0;
  for I := 0 to MAX_FILES - 1 do
  begin
    if FS.Files^[I].Used then
    begin
      W.AddButton(
        BTN_ID_FILEBASE + I,
        16,
        32 + Shown * 22,
        140,
        20,
        @FS.Files^[I].Name[0],
        @OnWindowButtonClick
      );
      Inc(Shown);
      if Shown >= MAX_FILER_BTNS then
        Break;
    end;
  end;

  if Shown = 0 then
    W.Line1 := @S_NO_FILES[0]
  else
    W.Line1 := @S_CLICK_FILE_BTN[0];
  W.Line2 := @S_EMPTY[0];
end;

procedure RunGuiDemo;
var
  ExitGui: Boolean;
  W: TWindow;
  Kind: Byte;
  Ch: AnsiChar;
  MState: TMouseState;
  PrevButtons: Byte;
  DesktopColor: Cardinal;
  LastSec, CurSec: UInt64;
  DT: TRtcDateTime;
  ClockBuf: array[0..19] of AnsiChar;

  CaretOn, MouseMoved, KeyEdited: Boolean;
  I: Integer;
  NeedFullRedraw, NeedCaretRedraw, NeedClockRedraw: Boolean;
  RX, RY, RW, RH: Integer;
  TopVisIdx, ViewerIdx: Integer;

  LastCaretTick, CurTicks: UInt64;
begin
  GuiCanvas.Init(Con.BackBuf, Con.Width, Con.Height, Con.Stride);
  WinMgr.Clear;

  DesktopColor := MakeColor(Con.PixelFormat, 20, 60, 100);

  W.Id := 0;
  W.X := 80;  W.Y := 60;  W.W := 320; W.H := 160;
  W.Title := @S_WIN1_TITLE[0];
  W.Line1 := @S_WIN1_LINE1[0];
  W.Line2 := @S_WIN1_LINE2[0];
  W.TitleHeight := 22;
  W.BodyColor := MakeColor(Con.PixelFormat, 235, 238, 242);
  W.ActiveTitleColor := MakeColor(Con.PixelFormat, 30, 90, 160);
  W.InactiveTitleColor := MakeColor(Con.PixelFormat, 90, 105, 120);
  W.BorderColor := MakeColor(Con.PixelFormat, 255, 255, 255);
  W.TextColor := MakeColor(Con.PixelFormat, 20, 20, 20);
  W.Visible := True;
  W.TextBody := nil;
  W.ShowCaret := False;
  W.ClearButtons;
  W.AddButton(1, 16, 80, 88, 28, @S_BTN_CLICK[0], @OnWindowButtonClick);
  W.AddButton(2, 116, 80, 88, 28, @S_BTN_CLOSE[0], @OnWindowButtonClick);
  W.AddButton(3, 216, 80, 88, 28, @S_BTN_REBOOT[0], @OnWindowButtonClick);
  WinMgr.Add(W);

  W.Id := 1;
  W.X := 220; W.Y := 140;
  W.Title := @S_WIN2_TITLE[0];
  W.Line1 := @S_WIN2_LINE1[0];
  W.Line2 := @S_WIN2_LINE2[0];
  W.ActiveTitleColor := MakeColor(Con.PixelFormat, 20, 120, 90);
  W.ClearButtons;
  W.TextBody := nil;
  W.ShowCaret := False;
  WinMgr.Add(W);

  W.Id := WIN_ID_FILER;
  W.X := 320; W.Y := 90; W.W := 360; W.H := 200;
  W.Title := @S_FILER_TITLE[0];
  W.ActiveTitleColor := MakeColor(Con.PixelFormat, 140, 80, 20);
  W.Visible := True;
  W.TextBody := nil;
  W.ShowCaret := False;
  SelectedFileSlot := -1;
  PopulateFilerWindow(W);
  WinMgr.Add(W);

  // 簡易メモ帳（旧 Text Viewer）
  W.Id := WIN_ID_VIEWER;
  W.X := 160; W.Y := 110; W.W := 420; W.H := 260;
  W.Title := @S_NOTEPAD_TITLE[0];
  W.Line1 := nil;
  W.Line2 := nil;
  W.TextBody := @EditorBuf[0];
  W.ActiveTitleColor := MakeColor(Con.PixelFormat, 60, 80, 140);
  W.Visible := False;
  W.ShowCaret := True;
  W.ClearButtons;
  W.AddButton(BTN_ID_SAVE, 16, 204, 88, 26, @S_BTN_SAVE[0], @OnWindowButtonClick);
  WinMgr.Add(W);

  PrevButtons := 0;
  MState.X := Con.Width div 2;
  MState.Y := Con.Height div 2;
  MState.Buttons := 0;

  LastSec := UptimeSeconds;
  RtcRead(DT);
  RtcUtcToJst(DT); // 初回表示から JST に揃える
  RtcFormatDateTime(DT, @ClockBuf[0]);
  WinMgr.ClockText := @ClockBuf[0];

  PrevMouseX := -1;
  PrevMouseY := -1;

  // 初回描画の前
  CaretOn := True;
  LastCaretTick := GetTimerTicks;

  // 初回描画
  WinMgr.DrawAll(GuiCanvas, DesktopColor);
  Con.Flush;
  DrawMouseCursor(MState.X, MState.Y, MState.Buttons);

  while True do
  begin
    NeedFullRedraw := False;
    NeedClockRedraw := False;
    NeedCaretRedraw := False;
    MouseMoved := False;

    // 1. タスクバーの時計を1秒ごとに更新（部分再描画フラグ）
    CurSec := UptimeSeconds;
    if CurSec <> LastSec then
    begin
      LastSec := CurSec;
      RtcRead(DT);
      RtcUtcToJst(DT);
      RtcFormatDateTime(DT, @ClockBuf[0]);
      WinMgr.ClockText := @ClockBuf[0];
      NeedClockRedraw := True;
    end;

// 2. メモ帳のキャレットを0.5秒（50ティック）ごとに点滅
    CurTicks := GetTimerTicks;
    if (CurTicks - LastCaretTick) >= (TIMER_HZ div 2) then
    begin
      LastCaretTick := CurTicks;
      CaretOn := not CaretOn;

      if EditorFileSlot >= 0 then
      begin
        for I := 0 to WinMgr.Count - 1 do
          if (WinMgr.Wins[I].Id = WIN_ID_VIEWER) and WinMgr.Wins[I].Visible then
          begin
            WinMgr.Wins[I].ShowCaret := CaretOn;
            NeedCaretRedraw := True;
            Break;
          end;
      end;
    end;

    // 3. PS/2 入力（マウス / キーボード）
    Kind := PS2DataKind;
    if Kind = 2 then
    begin
      if MousePoll(MState) then
      begin
        if WinMgr.UpdateMouse(GuiCanvas, MState.X, MState.Y, MState.Buttons, PrevButtons, ExitGui) then
          NeedFullRedraw := True;
        PrevButtons := MState.Buttons;

        if ExitGui then
          Exit;

        MouseMoved := True;
      end;
    end
    else if Kind = 1 then
    begin
      Ch := KbdReadChar;
      if Ch = #27 then // ESCキーで GUI を終了してシェルに戻る
        Break;

      // ビューア（メモ帳）が表示中ならキー入力を EditorBuf へ反映
      if EditorFileSlot >= 0 then
      begin
        KeyEdited := False;

        if Ch = #8 then // Backspace
        begin
          if EditorLen > 0 then
          begin
            Dec(EditorLen);
            EditorBuf[EditorLen] := #0;
            KeyEdited := True;
          end;
        end
        else if (Ch = #10) or (Ch = #13) then // Enter で改行
        begin
          if EditorLen < PAGE_SIZE - 1 then
          begin
            EditorBuf[EditorLen] := #10;
            Inc(EditorLen);
            EditorBuf[EditorLen] := #0;
            KeyEdited := True;
          end;
        end
        else if (Ch >= ' ') and (Ch <= '~') then // 印字可能ASCII文字
        begin
          if EditorLen < PAGE_SIZE - 1 then
          begin
            EditorBuf[EditorLen] := Ch;
            Inc(EditorLen);
            EditorBuf[EditorLen] := #0;
            KeyEdited := True;
          end;
        end;

        if KeyEdited then
        begin
          // キー入力直後はキャレットを表示状態にリセットして全体再描画
          LastCaretTick := GetTimerTicks;
          CaretOn:=true;
          for I := 0 to WinMgr.Count - 1 do
            if WinMgr.Wins[I].Id = WIN_ID_VIEWER then
            begin
              WinMgr.Wins[I].ShowCaret := True;
              Break;
            end;

          NeedFullRedraw := True;
        end;
      end;
    end
    else
      pause;

    // 4. 再描画とカーソル更新（優先度順に1ループ最大1回）
    if NeedFullRedraw then
    begin
      PrevMouseX := -1;
      PrevMouseY := -1;
      WinMgr.DrawAll(GuiCanvas, DesktopColor);
      Con.Flush;
      DrawMouseCursor(MState.X, MState.Y, MState.Buttons);
    end
    else
    begin
      // 時計の部分再描画
      if NeedClockRedraw then
      begin
        RestoreMouseBg(PrevMouseX, PrevMouseY);
        PrevMouseX := -1;
        PrevMouseY := -1;
        WinMgr.DrawClock(GuiCanvas, RX, RY, RW, RH);
        Con.FlushRect(RX, RY, RW, RH);
        DrawMouseCursor(MState.X, MState.Y, MState.Buttons);
      end;

      // キャレットの部分再描画（メモ帳が最前面の表示中ウィンドウのときのみ）
      if NeedCaretRedraw then
      begin
        TopVisIdx := -1;
        ViewerIdx := -1;
        for I := WinMgr.Count - 1 downto 0 do
        begin
          if WinMgr.Wins[I].Visible and (TopVisIdx = -1) then
            TopVisIdx := I;
          if WinMgr.Wins[I].Id = WIN_ID_VIEWER then
            ViewerIdx := I;
        end;

        if (ViewerIdx >= 0) and (ViewerIdx = TopVisIdx) then
        begin
          RestoreMouseBg(PrevMouseX, PrevMouseY);
          PrevMouseX := -1;
          PrevMouseY := -1;

          WinMgr.Wins[ViewerIdx].Draw(GuiCanvas, True);
          Con.FlushRect(
            WinMgr.Wins[ViewerIdx].X,
            WinMgr.Wins[ViewerIdx].Y,
            WinMgr.Wins[ViewerIdx].W + 4,
            WinMgr.Wins[ViewerIdx].H + 4
          );
          DrawMouseCursor(MState.X, MState.Y, MState.Buttons);
        end;
      end;

      if MouseMoved and (not NeedClockRedraw) and (not NeedCaretRedraw) then
        DrawMouseCursor(MState.X, MState.Y, MState.Buttons);
    end;
  end;
end;

procedure OnCpuException(Vector, ErrorCode, RipAddr: UInt64);
var
  I: Integer;
  CodePtr: PByte;
begin
  with Con do
  begin
    Writeln('');
    Writeln('*** CPU EXCEPTION ***');
    Write('Vector     : ');
    WriteDec(Vector);
    Writeln('');
    Write('Error Code : ');
    WriteHex(ErrorCode);
    Writeln('');
    Write('RIP        : ');
    WriteHex(RipAddr);
    Writeln('');
    Flush;

    Write('Bytes      : ');
    CodePtr := PByte(RipAddr);
    for I := 0 to 15 do
    begin
      WriteHexByte(CodePtr^);
      PutChar(' ');
      Inc(CodePtr);
    end;
    Writeln('');
    Flush;
  end;
end;

procedure PrintMemorySummary(BootInfo: PBootInfo);
var
  CurPtr, EndPtr: PByte;
  Desc: PEFI_MEMORY_DESCRIPTOR;
  ShownCount: Integer;
  P1, P2: Pointer;
begin
  PhysMemInit(BootInfo^.MemoryMap, BootInfo^.MemoryMapSize, BootInfo^.DescriptorSize);

  with Con do
  begin
    Write('[1] Total RAM        : ');
    WriteDec(MemStats.TotalRamPages div 256); // 1MB = 256ページ
    Writeln(' MB');

    Write('[2] Usable Free RAM  : ');
    WriteDec(MemStats.FreePages div 256);
    Write(' MB (');
    WriteDec(MemStats.FreePages);
    Writeln(' pages)');

    Write('[3] Bitmap Location  : ');
    WriteHex(MemStats.BitmapPhysAddr);
    Write(' (');
    WriteDec(MemStats.BitmapSizeBytes);
    Writeln(' bytes)');
    Writeln('');

    Writeln('[4] Conventional Memory Regions:');
  end;
  CurPtr := PByte(BootInfo^.MemoryMap);
  EndPtr := CurPtr + BootInfo^.MemoryMapSize;
  ShownCount := 0;

  while (CurPtr < EndPtr) and (ShownCount < 10) do
  begin
    Desc := PEFI_MEMORY_DESCRIPTOR(CurPtr);
    if Desc^.MemType = EfiConventionalMemory then
    with Con do
    begin
      Write('  Base: ');
      WriteHex(Desc^.PhysicalStart);
      Write(' | Pages: ');
      WriteDec(Desc^.NumberOfPages);
      Write(' (');
      WriteDec(Desc^.NumberOfPages * 4);
      Writeln(' KB)');
      Inc(ShownCount);
    end;
    Inc(CurPtr, BootInfo^.DescriptorSize);
  end;

  Con.Writeln('');
  Con.Writeln('[5] Page Allocator Test:');
  P1 := AllocPage;
  P2 := AllocPage;
  Con.Write('  AllocPage #1 : ');
  Con.WriteHex(UInt64(P1));
  Con.Writeln('');

  Con.Write('  AllocPage #2 : ');
  Con.WriteHex(UInt64(P2));
  Con.Writeln('');

  FreePage(P1);
  P1 := AllocPage;
  Con.Write('  Re-Alloc #1  : ');
  Con.WriteHex(UInt64(P1));
  Con.Writeln('');
end;

function StrEqual(A, B: PAnsiChar): Boolean;
begin
  while (A^ <> #0) and (B^ <> #0) do
  begin
    if A^ <> B^ then
      Exit(False);
    Inc(A);
    Inc(B);
  end;
  Result := (A^ = #0) and (B^ = #0);
end;

function StrStartsWith(S, Prefix: PAnsiChar): Boolean;
begin
  while Prefix^ <> #0 do
  begin
    if S^ <> Prefix^ then
      Exit(False);
    Inc(S);
    Inc(Prefix);
  end;
  Result := True;
end;

procedure RunDemo;
var
  Idx, I: Integer;
  BytesRead: Cardinal;
  FreeBefore, FreeAfter: Cardinal;
  AllocBefore, AllocAfter: UInt64;
  Ok: Boolean;
  Buf: array[0..4095] of AnsiChar;
  ReadBack: array[0..15] of AnsiChar;
begin
  Con.Writeln(@S_DEMO_START[0]);

  // 0. 未初期化の場合のみ初期化（既存ファイルを保護）
  if FS.Files = nil then
  begin
    if not FS.Init then
    begin
      Con.Writeln(@S_DEMO_ERR_INIT[0]);
      Con.Flush;
      Exit;
    end;
    Con.Writeln(@S_DEMO_OK_INIT[0]);
  end;

  // 1. Direct 領域への書き込みと読み込み
  if not FS.WriteText(@S_DEMO_FILE_TEST[0], @S_DEMO_TEXT1[0]) then
  begin
    Con.Writeln(@S_DEMO_ERR_WRITE[0]);
    Con.Flush;
    Exit;
  end;

  Idx := FS.Find(@S_DEMO_FILE_TEST[0]);
  if Idx >= 0 then
  begin
    if TRamFs.CopyFromFile(FS.Files^[Idx], 0, PByte(@Buf[0]), SizeOf(Buf) - 1, BytesRead) then
    begin
      Buf[BytesRead] := #0;
      Con.Write(@S_DEMO_OK_READ[0]);
      Con.Writeln(@Buf[0]);
    end;
  end;

  // 2. 上書き（旧ページをフリーリストへ返却）
  if FS.WriteText(@S_DEMO_FILE_TEST[0], @S_DEMO_TEXT2[0]) then
  begin
    Con.Write(@S_DEMO_OK_OVERWRITE[0]);
    Con.WriteDec(TRamFs.FreePageCount);
    Con.NewLine;
  end;

  // 3. 削除（FreePageCount の増加を確認）
  FreeBefore := TRamFs.FreePageCount;
  FS.Delete(@S_DEMO_FILE_TEST[0]);
  FreeAfter := TRamFs.FreePageCount;

  if (FS.Find(@S_DEMO_FILE_TEST[0]) < 0) and (FreeAfter > FreeBefore) then
    Con.Writeln(@S_DEMO_OK_DELETE[0])
  else
    Con.Writeln(@S_DEMO_ERR_DELETE[0]);

  // 4. 多段インダイレクト境界テスト（スパース書き込みで省メモリ検証）
  AllocBefore := FS.AllocatedBytes;

  if not FS.WriteText(@S_DEMO_FILE_SPARSE[0], @S_EMPTY[0]) then
  begin
    Con.Writeln(@S_DEMO_ERR_SPARSE_CR[0]);
    Con.Flush;
    Exit;
  end;

  Idx := FS.Find(@S_DEMO_FILE_SPARSE[0]);
  if Idx >= 0 then
  begin
    // Direct 先頭 (0)
    Ok := FS.CopyToFile(FS.Files^[Idx], 0, PByte(@S_DEMO_BOUNDARY_MSG[0]), 15);

    // Indirect1 先頭 (48KB)
    if Ok then
      Ok := FS.CopyToFile(
        FS.Files^[Idx],
        UInt64(DIRECT_PAGES) * PAGE_SIZE,
        PByte(@S_DEMO_BOUNDARY_MSG[0]),
        15
      );

    // Indirect2 先頭 (48KB + 2MB)
    if Ok then
      Ok := FS.CopyToFile(
        FS.Files^[Idx],
        (UInt64(DIRECT_PAGES) + INDIRECT1_CAP) * PAGE_SIZE,
        PByte(@S_DEMO_BOUNDARY_MSG[0]),
        15
      );

    if Ok then
    begin
      // Indirect2 の読み戻し確認
      for I := 0 to 15 do
        ReadBack[I] := #0;

      if TRamFs.CopyFromFile(
        FS.Files^[Idx],
        (UInt64(DIRECT_PAGES) + INDIRECT1_CAP) * PAGE_SIZE,
        PByte(@ReadBack[0]),
        15,
        BytesRead
      ) and (BytesRead = 15) then
      begin
        ReadBack[15] := #0;
        Con.Write(@S_DEMO_OK_IND2[0]);
        Con.Writeln(@ReadBack[0]);
      end
      else
        Con.Writeln(@S_DEMO_ERR_IND2[0]);

      // 未書き込みのスパース領域（4KB地点）がゼロ埋めされて返るか確認
      for I := 0 to 15 do
        Buf[I] := AnsiChar($FF);

      if TRamFs.CopyFromFile(FS.Files^[Idx], 4096, PByte(@Buf[0]), 16, BytesRead) then
      begin
        Ok := True;
        for I := 0 to 15 do
          if Buf[I] <> #0 then
            Ok := False;

        if Ok then
          Con.Writeln(@S_DEMO_OK_ZERO[0])
        else
          Con.Writeln(@S_DEMO_ERR_ZERO[0]);
      end;
    end
    else
      Con.Writeln(@S_DEMO_ERR_COPY[0]);
  end;

  // 5. 後片付けと統計表示
  FS.Delete(@S_DEMO_FILE_SPARSE[0]);
  AllocAfter := FS.AllocatedBytes;

  Con.Write(@S_DEMO_INFO_ALLOC[0]);
  Con.WriteDec(AllocBefore);
  Con.Write(@S_DEMO_ARROW[0]);
  Con.WriteDec(AllocAfter);
  Con.NewLine;

  Con.Write(@S_DEMO_INFO_FREE[0]);
  Con.WriteDec(TRamFs.FreePageCount);
  Con.NewLine;

  Con.Writeln(@S_DEMO_END[0]);
  Con.Flush;
end;

procedure ExecuteCommand;
var
  I, Idx: Integer;
  NamePtr, TextPtr: PAnsiChar;
  Offset: UInt64;
  BytesRead: Cardinal;
  CatBuf: array[0..4095] of AnsiChar;
begin
  if CmdBuf[0] = #0 then
    Exit;

  if StrEqual(@CmdBuf[0], @S_CMD_HELP[0]) then
  with Con do
  begin
    Writeln('Available commands:');
    Writeln('  help        - Show this help message');
    Writeln('  mem         - Show physical memory & RamFs statistics');
    Writeln('  clear       - Clear the screen');
    Writeln('  echo <text> - Print text to console');
    Writeln('  ls          - List files in RamFs');
    Writeln('  cat <file>  - Print file contents');
    Writeln('  rm <file>   - Delete a file from RamFs');
    Writeln('  write <f> <t> - Write text to a file');
    Writeln('  demo        - Run multi-indirect RamFs demo');
    Writeln('  gui         - Launch OOP-style GUI demo');
    Writeln('  reboot      - Reboot the system');
    Writeln('  halt        - Halt the CPU');
  end
  else if StrEqual(@CmdBuf[0], @S_CMD_MEM[0]) then
  with Con do
  begin
    Write('Total RAM    : ');
    WriteDec(MemStats.TotalRamPages div 256);
    Writeln(' MB');
    Write('Free RAM     : ');
    WriteDec(MemStats.FreePages div 256);
    Write(' MB (');
    WriteDec(MemStats.FreePages);
    Writeln(' pages)');
    Write('Bitmap Addr  : ');
    WriteHex(MemStats.BitmapPhysAddr);
    Writeln('');
    Write('BackBuf Addr : ');
    WriteHex(UInt64(Con.BackBuf));
    Writeln('');
    Write('RamFs Alloc  : ');
    WriteDec(FS.AllocatedBytes);
    Writeln(' bytes');
    Write('RamFs FreePg : ');
    WriteDec(TRamFs.FreePageCount);
    Writeln(' pages');
  end
  else if StrEqual(@CmdBuf[0], @S_CMD_CLEAR[0]) then
  begin
    PrevMouseX := -1;
    PrevMouseY := -1;
    Con.Clear;
  end
  else if StrStartsWith(@CmdBuf[0], @S_CMD_ECHO[0]) then
  begin
    Con.WriteSafe(@CmdBuf[5], 122);
    Con.NewLine;
  end
  else if StrEqual(@CmdBuf[0], @S_CMD_REBOOT[0]) then
  begin
    Con.Writeln('Rebooting...');
    Con.Flush;
    SystemReboot;
  end
  else if StrEqual(@CmdBuf[0], @S_CMD_HALT[0]) then
  begin
    Con.Writeln('System halted.');
    Con.Flush;
    forever;
  end
  else if StrEqual(@CmdBuf[0], @S_CMD_LS[0]) then
  begin
    if FS.Files <> nil then
      for I := 0 to MAX_FILES - 1 do
        if FS.Files^[I].Used then
        with Con do
        begin
          WriteSafe(@FS.Files^[I].Name[0], MAX_NAME_LEN);
          Write('  ');
          WriteDec(FS.Files^[I].Size);
          Writeln(' bytes');
        end;
  end
  else if StrStartsWith(@CmdBuf[0], @S_CMD_CAT[0]) then
  begin
    Idx := FS.Find(@CmdBuf[4]);
    if Idx >= 0 then
    begin
      Offset := 0;
      while Offset < FS.Files^[Idx].Size do
      begin
        if not TRamFs.CopyFromFile(
          FS.Files^[Idx],
          Offset,
          PByte(@CatBuf[0]),
          SizeOf(CatBuf),
          BytesRead
        ) then
          Break;

        if BytesRead = 0 then
          Break;

        Con.WriteSafe(@CatBuf[0], Integer(BytesRead));
        Inc(Offset, BytesRead);
      end;
      Con.NewLine;
    end
    else
      Con.Writeln('File not found.');
  end
  else if StrStartsWith(@CmdBuf[0], @S_CMD_RM[0]) then
  begin
    if FS.Delete(@CmdBuf[3]) then
      Con.Writeln('Deleted.')
    else
      Con.Writeln('File not found.');
  end
  else if StrStartsWith(@CmdBuf[0], @S_CMD_WRITE[0]) then
  begin
    NamePtr := @CmdBuf[6]; // 'write ' (6文字) の直後がファイル名先頭

    // ファイル名の後ろの最初のスペースを探す
    I := 6;
    while (CmdBuf[I] <> #0) and (CmdBuf[I] <> ' ') do
      Inc(I);

    if CmdBuf[I] = ' ' then
    begin
      CmdBuf[I] := #0; // ファイル名を NULL 終端で区切る
      TextPtr := @CmdBuf[I + 1];
    end
    else
      TextPtr := @S_EMPTY[0]; // テキスト省略時は空ファイル

    if NamePtr^ = #0 then
      Con.Writeln('Usage: write <filename> <text>')
    else if FS.WriteText(NamePtr, TextPtr) then
      Con.Writeln('Saved.')
    else
      Con.Writeln('Failed to write file (FS full or not init).');
  end
  else if StrEqual(@CmdBuf[0], @S_CMD_DEMO[0]) then
    RunDemo
  else if StrEqual(@CmdBuf[0], @S_CMD_GUI[0]) then
    RunGuiDemo
  else
  with Con do
  begin
    Write('Unknown command: ');
    WriteSafe(@CmdBuf[0], 127);
    NewLine;
    Writeln('Type "help" for available commands.');
  end;
end;

procedure KernelEntry(BootInfo: PBootInfo); forward;

procedure RunMiniShell;
var
  Len: Integer;
  Ch: AnsiChar;
  Kind: Byte;
  MState: TMouseState;
begin
  Con.Writeln('');
  Con.Writeln('Welcome to DelphiOS Mini Shell! Type "help" for commands.');

  while True do
  begin
    Con.Write('delphi> ');
    Con.Flush;

    Len := 0;
    CmdBuf[0] := #0;

    while True do
    begin
      Kind := PS2DataKind;

      if Kind = 2 then
      begin
        // マウスデータが届いたらカーソルを更新
        if MousePoll(MState) then
          DrawMouseCursor(MState.X, MState.Y, MState.Buttons);
        Continue;
      end
      else if Kind = 1 then
      begin
        // キーボードデータが届いたときだけ読み取る（即座に返る）
        Ch := KbdReadChar;

        if (Ch = #10) or (Ch = #13) then // Enter
        begin
          CmdBuf[Len] := #0;
          Con.NewLine;
          Con.Flush;
          Break;
        end
        else if Ch = #8 then // Backspace
        begin
          if Len > 0 then
          begin
            Dec(Len);
            CmdBuf[Len] := #0;
            Con.Backspace;
            Con.Flush;
          end;
        end
        else if (Ch >= ' ') and (Ch <= '~') and (Len < 127) then
        begin
          CmdBuf[Len] := Ch;
          Inc(Len);
          Con.PutChar(Ch);
          Con.Flush;
        end;
      end
      else
        pause;
    end;

    ExecuteCommand;
    Con.Flush;
  end;
end;

procedure KernelMain(BootInfo: PBootInfo); stdcall;
var
  I: Integer;
begin
  cli;

  if (BootInfo = nil) or (BootInfo^.FrameBufferBase = 0) then
    err_halt;

  // KernelMain の cli; 直後、BootInfo チェックの後
  PCardinal(BootInfo^.FrameBufferBase)^ := $00FFFFFF;

  // 1. バックバッファを確保できるよう、先に物理メモリマネージャを初期化
  PhysMemInit(BootInfo^.MemoryMap, BootInfo^.MemoryMapSize, BootInfo^.DescriptorSize);

  // 2. RAMバックバッファ付きコンソールを初期化
  Con.Init(
    BootInfo^.FrameBufferBase,
    BootInfo^.HorizontalResolution,
    BootInfo^.VerticalResolution,
    BootInfo^.PixelsPerScanLine,
    BootInfo^.PixelFormat,
    255, 255, 255, 15, 50, 85
  );

  MouseInit(Con.Width, Con.Height);

  if not FS.Init then Exit;
  if not FS.WriteText(@S_FILE_README[0], @S_CONTENT_README[0]) then Exit;
  FS.WriteText(@S_FILE_HELLO[0], @S_CONTENT_HELLO[0]);

  IdtInit(@OnCpuException);

  PicInit;
  PitInit(TIMER_HZ);
  sti;

  with Con do
  begin
    Writeln('====================================================');
    Writeln(' Pure Delphi 64-bit OS Kernel - Fast Double Buffer');
    Writeln('====================================================');
    Writeln('');

    Write('BackBuffer Addr  : ');
    WriteHex(UInt64(Con.BackBuf));
    Writeln('');

    Write('Buffer Size      : ');
    WriteDec(Con.BufferBytes div 1024);
    Writeln(' KB');

    Write('Free RAM Remain  : ');
    WriteDec(MemStats.FreePages div 256);
    Writeln(' MB');
    Writeln('');

    // 以前は重かった150行スクロールを一気に描画
    for I := 1 to 150 do
    begin
      Write('Fast BackBuffer scroll log line #');
      WriteDec(I);
      Writeln(' - OK');
    end;
  end;

  // 3. 完成した画面をVRAMへ一括転送
  Con.Flush;

  RunMiniShell;

  loop;
end;

// Pe2Bin.exe / BootLoader から直接ジャンプされる純粋アセンブラ入口
procedure KernelEntry(BootInfo: PBootInfo);
asm
  .NOFRAME
  cli
  and rsp, -16      // RSP を確実に 16バイト境界 (mod 16 = 0) へ揃える
  sub rsp, 32       // Win64 ABI 必須のシャドウスペース 32バイトを確保
  call KernelMain   // リターンアドレス8バイトを積み、KernelMain 入口で mod 16 = 8 にする
  add rsp, 32
@halt:
  hlt
  jmp @halt
end;

procedure ApiConWrite(S: PAnsiChar);
begin
  Con.Write(S);
end;

procedure ApiConWriteln(S: PAnsiChar);
begin
  Con.Writeln(S);
end;

procedure ApiConWriteDec(V: UInt64);
begin
  Con.WriteDec(V);
end;

procedure InitOsApi;
begin
  GOsApi.Version := 1;
  GOsApi.Reserved := 0;
  GOsApi.ConWrite := @ApiConWrite;
  GOsApi.ConWriteln := @ApiConWriteln;
  GOsApi.ConWriteDec := @ApiConWriteDec;
  GOsApi.AllocPages := @PhysMem.AllocPage;
  GOsApi.FreePages := @PhysMem.FreePage;
  GOsApi.GetTicks := @GetTimerTicks;
end;

exports
  KernelEntry name 'KernelMain';

begin
end.

