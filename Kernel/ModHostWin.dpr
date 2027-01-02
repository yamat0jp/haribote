program ModHostWin;

{$APPTYPE CONSOLE}

uses
  Winapi.Windows,
  System.SysUtils,
  System.Classes,
  HelloModCore in 'HelloModCore.pas',
  ModAbi in 'ModAbi.pas';

var
  GWinApi: TOsApi;

procedure WinConWrite(S: PAnsiChar);
begin
  if S <> nil then
    Write(string(AnsiString(S)));
end;

procedure WinConWriteln(S: PAnsiChar);
begin
  if S <> nil then
    Writeln(string(AnsiString(S)))
  else
    Writeln;
end;

procedure WinConWriteDec(V: UInt64);
begin
  Write(V);
end;

function WinAllocPages(Pages: UInt64): Pointer;
begin
  // DelphiOSと同じ4KBページ単位で確保
  Result := VirtualAlloc(nil, Pages * 4096, MEM_COMMIT or MEM_RESERVE, PAGE_READWRITE);
end;

procedure WinFreePages(Addr: Pointer; Pages: UInt64);
begin
  if Addr <> nil then
    VirtualFree(Addr, 0, MEM_RELEASE);
end;

function WinGetTicks: UInt64;
begin
  Result := GetTickCount64;
end;

procedure InitWinApi;
begin
  GWinApi.Version     := 1;
  GWinApi.Reserved    := 0;
  GWinApi.ConWrite    := @WinConWrite;
  GWinApi.ConWriteln  := @WinConWriteln;
  GWinApi.ConWriteDec := @WinConWriteDec;
  GWinApi.AllocPages  := @WinAllocPages;
  GWinApi.FreePages   := @WinFreePages;
  GWinApi.GetTicks    := @WinGetTicks;
end;

function ExecDmodFile(const FileName: string; Arg: PAnsiChar): Int64;
var
  FS: TFileStream;
  FileSize, AllocSize: NativeUInt;
  Buf: PByte;
  Hdr: PModHeader;
  Entry: TModEntry;
begin
  Result := -1;

  if not FileExists(FileName) then
  begin
    Writeln('host: file not found: ', FileName);
    Exit;
  end;

  FS := TFileStream.Create(FileName, fmOpenRead or fmShareDenyWrite);
  try
    if FS.Size < SizeOf(TModHeader) then
    begin
      Writeln('host: file too small (', FS.Size, ' bytes)');
      Exit;
    end;

    FileSize := NativeUInt(FS.Size);
    // 4KBページ単位に切り上げ
    AllocSize := (FileSize + 4095) and (not NativeUInt(4095));

    // 実行・読み書き可能なメモリを確保
    Buf := PByte(VirtualAlloc(nil, AllocSize, MEM_COMMIT or MEM_RESERVE,
      PAGE_EXECUTE_READWRITE));
    if Buf = nil then
    begin
      Writeln('host: VirtualAlloc failed (err=', GetLastError, ')');
      Exit;
    end;

    try
      // .dmod 全体をバッファへ読み込み
      FS.Position := 0;
      FS.ReadBuffer(Buf^, FileSize);

      // ヘッダ検証
      Hdr := PModHeader(Buf);
      if Hdr^.Magic <> MOD_MAGIC then
      begin
        Writeln('host: bad magic: $', IntToHex(Hdr^.Magic, 8));
        Exit;
      end;

      if Hdr^.Version <> 1 then
      begin
        Writeln('host: unsupported version: ', Hdr^.Version);
        Exit;
      end;

      if (Hdr^.EntryOffset < SizeOf(TModHeader)) or (Hdr^.EntryOffset >= FileSize) then
      begin
        Writeln('host: bad entry offset: $', IntToHex(Hdr^.EntryOffset, 8));
        Exit;
      end;

      Writeln(Format('host: loaded %d bytes at %p, entry=%p',
        [FileSize, Buf, Buf + Hdr^.EntryOffset]));

      // 命令キャッシュを同期（Windows上の動的コード実行の定石）
      FlushInstructionCache(GetCurrentProcess, Buf, FileSize);

      // エントリポイントを実行
      Entry := TModEntry(Buf + Hdr^.EntryOffset);
      Result := Entry(@GWinApi, Arg);
    finally
      VirtualFree(Buf, 0, MEM_RELEASE);
    end;
  finally
    FS.Free;
  end;
end;

var
  Ret: Int64;
  DmodPath: string;
  ArgA: AnsiString;
begin
  InitWinApi;

  if ParamCount >= 1 then
    DmodPath := ParamStr(1)
  else
    DmodPath := 'hellomod.dmod';

  if ParamCount >= 2 then
    ArgA := AnsiString(ParamStr(2))
  else
    ArgA := '';

  // ここにブレークポイントを置き、CPUビュー(Ctrl+Alt+C)で F7 を押すと
  // ロード先の機械語を1命令ずつステップ実行できます
  Ret := ExecDmodFile(DmodPath, PAnsiChar(ArgA));
  Writeln('Exit code: ', Ret);
  Readln;
end.
