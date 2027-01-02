unit ModAbi;

interface

const
  MOD_MAGIC: UInt32 = $444F4D44; // 'DMOD'

type
  PModHeader = ^TModHeader;
  TModHeader = packed record
    Magic: UInt32;        // $444F4D44
    Version: UInt16;      // 1
    Flags: UInt16;        // 予約
    EntryOffset: UInt32;  // ファイル先頭からのエントリ相対位置
    ImageSize: UInt32;    // ロード対象サイズ
  end;

  POsApi = ^TOsApi;
  TOsApi = record
    Version: UInt32;
    Reserved: UInt32;
    ConWrite: procedure(S: PAnsiChar);
    ConWriteln: procedure(S: PAnsiChar);
    ConWriteDec: procedure(V: UInt64);
    AllocPages: function(Pages: UInt64): Pointer;
    FreePages: procedure(Addr: Pointer; Pages: UInt64);
    GetTicks: function: UInt64;
  end;

  // 外部モジュールのエントリ関数シグネチャ
  TModEntry = function(Api: POsApi; Arg: PAnsiChar): Int64;

implementation
end.
