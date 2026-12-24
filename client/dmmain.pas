unit dmmain;

{
  dmmain - the client's SQLite database: every guild sale once, by its event id, what the game said about items, and the names of the
  sold items and the guilds.

  NOTE: the module is created, used and freed by the worker thread only. The Sales page reads the same file through a connection of its own (dmsales).
  NOTE: other players' names are not stored. A sale only records whether it was the user's own.
}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, Data.DB, MemDS, DBAccess, Uni, UniProvider, SQLiteUniProvider,
  Trader.HistoryFile, Trader.GameFiles, Trader.Prices, Trader.ItemFacts;

type
  TStoreResult = record
    Added: Integer;
    AlreadyKnown: Integer;
    Own: Integer; // added sales by the user
    MarkedOwn: Integer; // known sales now recognized as the user's
  end;

  TDataModuleMain = class(TDataModule)
    SQLiteUniProvider: TSQLiteUniProvider;
    UniConnection: TUniConnection;
    UniQueryInsertSale: TUniQuery;
    UniQueryMarkOwn: TUniQuery;
    UniQueryRecentSales: TUniQuery;
    UniQueryKnownSales: TUniQuery;
    UniQueryGuildCount: TUniQuery;
    UniQuerySoldItems: TUniQuery;
    UniQueryItemNames: TUniQuery;
    UniQueryStoreItemName: TUniQuery;
    UniQueryGuildNames: TUniQuery;
    UniQueryStoreGuildName: TUniQuery;
    UniQuerySchemaVersion: TUniQuery;
    UniQueryInsertFact: TUniQuery;
    UniQueryFacts: TUniQuery;
  private
    // Per server: event id -> own sale. Saves asking the database about thousands of known sales on every read.
    FKnown: TObjectDictionary<string, TDictionary<Int64, Boolean>>;
    procedure CreateSchema;
    procedure CreateSalesTable;
    procedure CreateNameTables;
    function KnownSales(const AServer: string): TDictionary<Int64, Boolean>;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure OpenDatabase(const AFileName: string);
    function StoreSales(AFile: THistoryFile; AFacts: TAddonFacts; AAddedKeys: TStrings = nil;
      AItemFacts: TItemFacts = nil): TStoreResult;
    procedure LoadItemFacts(AItemFacts: TItemFacts);
    // Returns the number of answers not known before; AUnread counts lines that are no answers.
    function StoreItemFacts(AAnswers: TStrings; AItemFacts: TItemFacts; out AUnread: Integer): Integer;
    // Returns the number of sales handed over.
    function CollectSales(ASince: Int64; ACalculator: TPriceCalculator): Integer;
    function CountGuildSales(const AServer: string; AGuildId: Int64): Integer;
    // Names for the Sales page, which searches and sorts by them. Returns the number of names that have changed.
    function StoreSaleNames(AItemFacts: TItemFacts; const AGuildName: TFunc<Int64, string>; const AGuildPlace: TFunc<Int64, Integer>): Integer;
    // Every sold item once, the user's own first and then the last sold ones.
    function SoldItemKeys: TArray<string>;
  end;

implementation

uses
  System.IOUtils, Trader.GuildSales;

{%CLASSGROUP 'Vcl.Controls.TControl'}

{$R *.dfm}

const
  SCHEMA_VERSION = 4;

constructor TDataModuleMain.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FKnown := TObjectDictionary<string, TDictionary<Int64, Boolean>>.Create([doOwnsValues]);
end;

destructor TDataModuleMain.Destroy;
begin
  UniConnection.Close;
  FKnown.Free;
  inherited Destroy;
end;

procedure TDataModuleMain.OpenDatabase(const AFileName: string);
begin
  TDirectory.CreateDirectory(TPath.GetDirectoryName(AFileName));
  UniConnection.Close;
  FKnown.Clear;
  UniConnection.ProviderName := 'SQLite';
  UniConnection.Database := AFileName;
  UniConnection.SpecificOptions.Values['Direct'] := 'True';
  UniConnection.SpecificOptions.Values['ForceCreateDatabase'] := 'True';
  UniConnection.SpecificOptions.Values['UseUnicode'] := 'True';
  UniConnection.SpecificOptions.Values['IntegerAsLargeInt'] := 'True';
  // NOTE: UniDAC locks the file for one connection alone unless told otherwise; the Sales page would wait forever. With the write-ahead log (WAL),
  // reading and writing do not wait for each other. dmsales has to have the same settings.
  UniConnection.SpecificOptions.Values['LockingMode'] := 'lmNormal';
  UniConnection.SpecificOptions.Values['JournalMode'] := 'jmWAL';
  UniConnection.SpecificOptions.Values['BusyTimeout'] := '10000';
  UniConnection.LoginPrompt := False;
  UniConnection.Open;
  CreateSchema;
end;

procedure TDataModuleMain.CreateSchema;
var
  Version: Integer;
begin
  UniQuerySchemaVersion.Open;
  try
    Version := UniQuerySchemaVersion.Fields[0].AsInteger;
  finally
    UniQuerySchemaVersion.Close;
  end;
  if Version > SCHEMA_VERSION then
    raise Exception.CreateFmt('The database was made by a newer version of this program (schema %d, this program knows %d)',
      [Version, SCHEMA_VERSION]);
  if Version < 1 then
    CreateSalesTable;
  if Version < 2 then
    UniConnection.ExecSQL('CREATE TABLE item_facts (answer TEXT NOT NULL PRIMARY KEY) WITHOUT ROWID'); // lines as in Trader.ItemFacts
  if Version < 3 then
    CreateNameTables;
  if Version < 4 then // place in the game's guild menu
    UniConnection.ExecSQL('ALTER TABLE guild_names ADD COLUMN place INTEGER NOT NULL DEFAULT 0');
  if Version < SCHEMA_VERSION then
    UniConnection.ExecSQL('PRAGMA user_version = ' + IntToStr(SCHEMA_VERSION));
end;

procedure TDataModuleMain.CreateSalesTable;
begin
  UniConnection.ExecSQL('CREATE TABLE sales (' +
    'server TEXT NOT NULL, ' +
    'event_id INTEGER NOT NULL, ' +
    'guild_id INTEGER NOT NULL, ' +
    'sale_time INTEGER NOT NULL, ' + // unix time, UTC
    'item_id INTEGER NOT NULL, ' +
    'item_key TEXT NOT NULL, ' +
    'quantity INTEGER NOT NULL, ' +
    'price INTEGER NOT NULL, ' + // whole stack
    'tax INTEGER NOT NULL, ' +
    'own INTEGER NOT NULL DEFAULT 0, ' +
    'PRIMARY KEY (server, event_id)) WITHOUT ROWID');
  UniConnection.ExecSQL('CREATE INDEX sales_time ON sales (sale_time)');
  UniConnection.ExecSQL('CREATE INDEX sales_guild ON sales (server, guild_id)');
  UniConnection.ExecSQL('CREATE INDEX sales_own ON sales (sale_time) WHERE own = 1');
end;

// NOTE: VARCHAR and not TEXT, which data-aware controls show as a memo.
procedure TDataModuleMain.CreateNameTables;
begin
  UniConnection.ExecSQL('CREATE TABLE IF NOT EXISTS item_names (item_key VARCHAR(100) NOT NULL PRIMARY KEY, name VARCHAR(255) NOT NULL, ' +
    'quality INTEGER NOT NULL) WITHOUT ROWID');
  UniConnection.ExecSQL('CREATE TABLE IF NOT EXISTS guild_names (guild_id INTEGER NOT NULL PRIMARY KEY, name VARCHAR(100) NOT NULL)');
end;

procedure TDataModuleMain.LoadItemFacts(AItemFacts: TItemFacts);
var
  IsNew: Boolean;
begin
  UniQueryFacts.Open;
  try
    while not UniQueryFacts.Eof do
    begin
      AItemFacts.AddAnswer(UniQueryFacts.Fields[0].AsString, IsNew);
      UniQueryFacts.Next;
    end; // while not UniQueryFacts.Eof do
  finally
    UniQueryFacts.Close;
  end;
end;

function TDataModuleMain.StoreItemFacts(AAnswers: TStrings; AItemFacts: TItemFacts; out AUnread: Integer): Integer;
var
  Answer: string;
  IsNew: Boolean;
begin
  Result := 0;
  AUnread := 0;
  UniConnection.StartTransaction;
  try
    for Answer in AAnswers do
      if not AItemFacts.AddAnswer(Answer, IsNew) then
        Inc(AUnread)
      else if IsNew then
      begin
        UniQueryInsertFact.ParamByName('answer').AsString := Answer;
        UniQueryInsertFact.ExecSQL;
        Inc(Result);
      end; // else if IsNew then
    UniConnection.Commit;
  except
    UniConnection.Rollback;
    raise;
  end;
end;

function TDataModuleMain.KnownSales(const AServer: string): TDictionary<Int64, Boolean>;
begin
  if FKnown.TryGetValue(AServer, Result) then
    Exit;
  Result := TDictionary<Int64, Boolean>.Create;
  FKnown.Add(AServer, Result);
  UniQueryKnownSales.ParamByName('server').AsString := AServer;
  UniQueryKnownSales.Open;
  try
    while not UniQueryKnownSales.Eof do
    begin
      Result.Add(UniQueryKnownSales.Fields[0].AsLargeInt, UniQueryKnownSales.Fields[1].AsInteger <> 0);
      UniQueryKnownSales.Next;
    end; // while not UniQueryKnownSales.Eof do
  finally
    UniQueryKnownSales.Close;
  end;
end;

function TDataModuleMain.StoreSales(AFile: THistoryFile; AFacts: TAddonFacts; AAddedKeys: TStrings = nil;
  AItemFacts: TItemFacts = nil): TStoreResult;
var
  Known: TDictionary<Int64, Boolean>;
  Sale: TSaleRecord;
  Own, WasOwn: Boolean;
  ItemName: string;
begin
  Result := Default(TStoreResult);
  Known := KnownSales(AFile.Server);
  UniConnection.StartTransaction;
  try
    for Sale in AFile.Sales do
    begin
      Own := AFacts.IsOwnAccount(Sale.Seller);
      if Known.TryGetValue(Sale.EventId, WasOwn) then
      begin
        Inc(Result.AlreadyKnown);
        // The account can be unknown when the sale is first read, before the addon has saved anything.
        if Own and (not WasOwn) then
        begin
          UniQueryMarkOwn.ParamByName('server').AsString := AFile.Server;
          UniQueryMarkOwn.ParamByName('event_id').AsLargeInt := Sale.EventId;
          UniQueryMarkOwn.ExecSQL;
          Known[Sale.EventId] := True;
          Inc(Result.MarkedOwn);
        end; // if Own and (not WasOwn) then
        Continue;
      end; // if Known.TryGetValue(Sale.EventId, WasOwn) then

      UniQueryInsertSale.ParamByName('server').AsString := AFile.Server;
      UniQueryInsertSale.ParamByName('event_id').AsLargeInt := Sale.EventId;
      UniQueryInsertSale.ParamByName('guild_id').AsLargeInt := AFile.GuildId;
      UniQueryInsertSale.ParamByName('sale_time').AsLargeInt := Sale.SaleTime;
      UniQueryInsertSale.ParamByName('item_id').AsLargeInt := Sale.ItemId;
      UniQueryInsertSale.ParamByName('item_key').AsString := Sale.ItemKey;
      UniQueryInsertSale.ParamByName('quantity').AsInteger := Sale.Quantity;
      UniQueryInsertSale.ParamByName('price').AsLargeInt := Sale.Price;
      UniQueryInsertSale.ParamByName('tax').AsLargeInt := Sale.Tax;
      UniQueryInsertSale.ParamByName('own').AsInteger := Ord(Own);
      UniQueryInsertSale.ExecSQL;
      Known.Add(Sale.EventId, Own);
      Inc(Result.Added);
      if Own then
        Inc(Result.Own);
      if Assigned(AAddedKeys) then
      begin
        ItemName := Sale.ItemKey;
        if Assigned(AItemFacts) then
          ItemName := AItemFacts.Describe(Sale.ItemKey);
        AAddedKeys.Add(Format('%d x %s for %d', [Sale.Quantity, ItemName, Sale.Price]));
      end; // if Assigned(AAddedKeys) then
    end; // for Sale in AFile.Sales do
    UniConnection.Commit;
  except
    UniConnection.Rollback;
    // The dictionary may now name sales that were rolled back; read it again next time.
    FKnown.Remove(AFile.Server);
    raise;
  end;
end;

function TDataModuleMain.CollectSales(ASince: Int64; ACalculator: TPriceCalculator): Integer;
begin
  Result := 0;
  UniQueryRecentSales.ParamByName('since').AsLargeInt := ASince;
  UniQueryRecentSales.Open;
  try
    while not UniQueryRecentSales.Eof do
    begin
      ACalculator.AddSale(UniQueryRecentSales.Fields[0].AsString, UniQueryRecentSales.Fields[1].AsInteger, UniQueryRecentSales.Fields[2].AsLargeInt);
      Inc(Result);
      UniQueryRecentSales.Next;
    end; // while not UniQueryRecentSales.Eof do
  finally
    UniQueryRecentSales.Close;
  end;
end;

function TDataModuleMain.CountGuildSales(const AServer: string; AGuildId: Int64): Integer;
begin
  UniQueryGuildCount.ParamByName('server').AsString := AServer;
  UniQueryGuildCount.ParamByName('guild_id').AsLargeInt := AGuildId;
  UniQueryGuildCount.Open;
  try
    Result := UniQueryGuildCount.Fields[0].AsInteger;
  finally
    UniQueryGuildCount.Close;
  end;
end;

function TDataModuleMain.StoreSaleNames(AItemFacts: TItemFacts; const AGuildName: TFunc<Int64, string>;
  const AGuildPlace: TFunc<Int64, Integer>): Integer;
var
  ItemKey, Name: string;
  GuildId: Int64;
  Quality, Place: Integer;
begin
  Result := 0;
  UniConnection.StartTransaction;
  try
    UniQueryItemNames.Open;
    try
      while not UniQueryItemNames.Eof do
      begin
        ItemKey := UniQueryItemNames.Fields[0].AsString;
        Name := SaleItemName(AItemFacts, ItemKey, Quality);
        if (UniQueryItemNames.Fields[1].AsString <> Name) or (UniQueryItemNames.Fields[2].AsInteger <> Quality) then
        begin
          UniQueryStoreItemName.ParamByName('item_key').AsString := ItemKey;
          UniQueryStoreItemName.ParamByName('name').AsString := Name;
          UniQueryStoreItemName.ParamByName('quality').AsInteger := Quality;
          UniQueryStoreItemName.ExecSQL;
          Inc(Result);
        end; // if (UniQueryItemNames.Fields[1].AsString <> Name) or ...
        UniQueryItemNames.Next;
      end; // while not UniQueryItemNames.Eof do
    finally
      UniQueryItemNames.Close;
    end;

    UniQueryGuildNames.Open;
    try
      while not UniQueryGuildNames.Eof do
      begin
        GuildId := UniQueryGuildNames.Fields[0].AsLargeInt;
        Name := AGuildName(GuildId);
        Place := AGuildPlace(GuildId);
        if (UniQueryGuildNames.Fields[1].AsString <> Name) or (UniQueryGuildNames.Fields[2].AsLargeInt <> Place) then
        begin
          UniQueryStoreGuildName.ParamByName('guild_id').AsLargeInt := GuildId;
          UniQueryStoreGuildName.ParamByName('name').AsString := Name;
          UniQueryStoreGuildName.ParamByName('place').AsInteger := Place;
          UniQueryStoreGuildName.ExecSQL;
          Inc(Result);
        end; // if (UniQueryGuildNames.Fields[1].AsString <> Name) or ...
        UniQueryGuildNames.Next;
      end; // while not UniQueryGuildNames.Eof do
    finally
      UniQueryGuildNames.Close;
    end;
    UniConnection.Commit;
  except
    UniConnection.Rollback;
    raise;
  end;
end;

function TDataModuleMain.SoldItemKeys: TArray<string>;
var
  Keys: TList<string>;
begin
  Keys := TList<string>.Create;
  try
    UniQuerySoldItems.Open;
    try
      while not UniQuerySoldItems.Eof do
      begin
        Keys.Add(UniQuerySoldItems.Fields[0].AsString);
        UniQuerySoldItems.Next;
      end; // while not UniQuerySoldItems.Eof do
    finally
      UniQuerySoldItems.Close;
    end;
    Result := Keys.ToArray;
  finally
    Keys.Free;
  end;
end;

end.
