unit dmmain;

{
  dmmain - the client's SQLite database: everything the game's history files hold, and the list of all items.

    sales         every guild sale once, by its event id
    guild_events  the events of all other categories
    items         every item ever seen in a sale, a guild bank or a site's prices. The ones without a name are what the game is asked for.
    item_facts    the game's answers, as they came
    guild_names   names and order of the guilds

  NOTE: the module is created, used and freed by the worker thread only. The Sales page reads the same file through a connection of its own (dmsales).
  NOTE: sales and events have the names of other players. They stay in this file: they are not logged, sent anywhere or written for the game.
}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, Data.DB, MemDS, DBAccess, Uni, UniProvider, SQLiteUniProvider,
  Trader.HistoryFile, Trader.GameFiles, Trader.Prices, Trader.ItemFacts;

type
  TKnownSale = set of (ksOwn, ksComplete); // complete: with everything the file says; sales from before schema 5 were stored without

  TItemRow = record
    Name: string;
    Fact: TItemFact; // its name is not used
    State: TNameState;
    Sales: Integer;
    LastSold: Int64; // unix time; 0: never
    FirstSeen: Int64;
  end;

  TStoreResult = record
    Added: Integer;
    AlreadyKnown: Integer;
    Own: Integer; // added sales by the user
    MarkedOwn: Integer; // known sales now recognized as the user's
    Completed: Integer; // known sales that lacked something the file has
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
    UniQueryGuildNames: TUniQuery;
    UniQueryStoreGuildName: TUniQuery;
    UniQuerySchemaVersion: TUniQuery;
    UniQueryInsertFact: TUniQuery;
    UniQueryFacts: TUniQuery;
    UniQueryCompleteSale: TUniQuery;
    UniQueryInsertEvent: TUniQuery;
    UniQueryItems: TUniQuery;
    UniQueryItemSales: TUniQuery;
    UniQueryStoreItem: TUniQuery;
    UniQueryWaitingItems: TUniQuery;
  private
    // Per server, by event id. Saves asking the database about thousands of known sales on every read.
    FKnown: TObjectDictionary<string, TDictionary<Int64, TKnownSale>>;
    FItems: TDictionary<string, TItemRow>; // what the table items holds; read when it is first needed
    FItemsLoaded: Boolean;
    procedure CreateSchema;
    procedure CreateSalesTable;
    procedure CreateFullTables;
    function KnownSales(const AServer: string): TDictionary<Int64, TKnownSale>;
    procedure SetSaleDetails(AQuery: TUniQuery; const ASale: TSaleRecord);
    procedure InsertSale(AFile: THistoryFile; const ASale: TSaleRecord; AOwn: Boolean);
    // Adds what a stored sale lacks; returns False when there is nothing to add.
    function UpdateSale(const AServer: string; const ASale: TSaleRecord; AOwn: Boolean; var AFlags: TKnownSale; var AResult: TStoreResult): Boolean;
    procedure LoadItems;
    procedure StoreItem(const AItemKey: string; const ARow: TItemRow);
    procedure StoreGuildNames(const AGuildName: TFunc<Int64, string>; const AGuildPlace: TFunc<Int64, Integer>; var AChanged: Integer);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure OpenDatabase(const AFileName: string);
    function StoreSales(AFile: THistoryFile; AFacts: TAddonFacts; AAddedKeys: TStrings = nil;
      AItemFacts: TItemFacts = nil): TStoreResult;
    // Returns the number of events not known before.
    function StoreEvents(AFile: THistoryFile): Integer;
    procedure LoadItemFacts(AItemFacts: TItemFacts);
    // Returns the number of answers not known before; AUnread counts lines that are no answers.
    function StoreItemFacts(AAnswers: TStrings; AItemFacts: TItemFacts; out AUnread: Integer): Integer;
    // Returns the number of sales handed over.
    function CollectSales(ASince: Int64; ACalculator: TPriceCalculator): Integer;
    function CountGuildSales(const AServer: string; AGuildId: Int64): Integer;
    // Brings the item list up to date: everything in sales and guild banks, and AItemKeys. Returns the number of items that are new or have changed.
    function StoreItems(AItemFacts: TItemFacts; const AItemKeys: TArray<string>): Integer;
    // Item list and guild names, for the pages that show them. Returns the number of changes.
    function StoreNames(AItemFacts: TItemFacts; const AGuildName: TFunc<Int64, string>; const AGuildPlace: TFunc<Int64, Integer>): Integer;
    function ItemCount: Integer;
    // Items on the list that the game has not named yet.
    function WaitingItemKeys: TArray<string>;
    // Every sold item once, the user's own first and then the last sold ones.
    function SoldItemKeys: TArray<string>;
  end;

implementation

uses
  System.IOUtils, System.DateUtils, Trader.GuildSales;

{%CLASSGROUP 'Vcl.Controls.TControl'}

{$R *.dfm}

const
  SCHEMA_VERSION = 5;

constructor TDataModuleMain.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FKnown := TObjectDictionary<string, TDictionary<Int64, TKnownSale>>.Create([doOwnsValues]);
  FItems := TDictionary<string, TItemRow>.Create;
end;

destructor TDataModuleMain.Destroy;
begin
  UniConnection.Close;
  FItems.Free;
  FKnown.Free;
  inherited Destroy;
end;

procedure TDataModuleMain.OpenDatabase(const AFileName: string);
begin
  TDirectory.CreateDirectory(TPath.GetDirectoryName(AFileName));
  UniConnection.Close;
  FKnown.Clear;
  FItems.Clear;
  FItemsLoaded := False;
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
    UniConnection.ExecSQL('CREATE TABLE IF NOT EXISTS guild_names (guild_id INTEGER NOT NULL PRIMARY KEY, name VARCHAR(100) NOT NULL)');
  if Version < 4 then // place in the game's guild menu
    UniConnection.ExecSQL('ALTER TABLE guild_names ADD COLUMN place INTEGER NOT NULL DEFAULT 0');
  if Version < 5 then
    CreateFullTables;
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
procedure TDataModuleMain.CreateFullTables;
const
  // Empty for sales that were stored without them and are no longer in the game's files.
  SALE_DETAILS: array [0 .. 7] of string = ('event_type INTEGER', 'seller_number INTEGER', 'seller VARCHAR(100)', 'buyer_number INTEGER',
    'buyer VARCHAR(100)', 'enchantment_id INTEGER', 'enchantment_subtype INTEGER', 'enchantment_level INTEGER');
var
  Column: string;
begin
  for Column in SALE_DETAILS do
    UniConnection.ExecSQL('ALTER TABLE sales ADD COLUMN ' + Column);
  UniConnection.ExecSQL('CREATE TABLE guild_events (' + // see TGuildEvent
    'server VARCHAR(20) NOT NULL, ' +
    'event_id INTEGER NOT NULL, ' +
    'guild_id INTEGER NOT NULL, ' +
    'category VARCHAR(20) NOT NULL, ' + // as in CATEGORY_NAMES
    'event_time INTEGER NOT NULL, ' + // unix time, UTC
    'event_type INTEGER NOT NULL, ' +
    'account_number INTEGER NOT NULL, ' +
    'account VARCHAR(100) NOT NULL, ' +
    'other_account_number INTEGER NOT NULL, ' +
    'other_account VARCHAR(100) NOT NULL, ' +
    'rank INTEGER NOT NULL, ' +
    'item_key VARCHAR(100) NOT NULL, ' +
    'quantity INTEGER NOT NULL, ' +
    'currency INTEGER NOT NULL, ' +
    'amount INTEGER NOT NULL, ' +
    'kiosk VARCHAR(255) NOT NULL, ' +
    'keep_id INTEGER NOT NULL, ' +
    'campaign_id INTEGER NOT NULL, ' +
    'PRIMARY KEY (server, event_id)) WITHOUT ROWID');
  UniConnection.ExecSQL('CREATE INDEX guild_events_time ON guild_events (category, event_time)');
  UniConnection.ExecSQL('CREATE TABLE items (' +
    'item_key VARCHAR(100) NOT NULL PRIMARY KEY, ' +
    'item_id INTEGER NOT NULL, ' +
    'name VARCHAR(255) NOT NULL, ' + // of an item without a name: a text that says so
    'quality INTEGER NOT NULL, ' + // this and the next five are the game's own numbers
    'level INTEGER NOT NULL, ' +
    'special_type INTEGER NOT NULL, ' +
    'item_type INTEGER NOT NULL, ' +
    'trait INTEGER NOT NULL, ' +
    'armor_weight INTEGER NOT NULL, ' +
    'name_state INTEGER NOT NULL, ' + // TNameState
    'sales INTEGER NOT NULL, ' + // in the user's guilds
    'last_sold INTEGER NOT NULL, ' + // unix time; 0: never
    'first_seen INTEGER NOT NULL) WITHOUT ROWID');
  UniConnection.ExecSQL('CREATE INDEX items_state ON items (name_state)');
  UniConnection.ExecSQL('DROP TABLE IF EXISTS item_names'); // of schema 3 and 4; items has it all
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

function TDataModuleMain.KnownSales(const AServer: string): TDictionary<Int64, TKnownSale>;
var
  Flags: TKnownSale;
begin
  if FKnown.TryGetValue(AServer, Result) then
    Exit;
  Result := TDictionary<Int64, TKnownSale>.Create;
  FKnown.Add(AServer, Result);
  UniQueryKnownSales.ParamByName('server').AsString := AServer;
  UniQueryKnownSales.Open;
  try
    while not UniQueryKnownSales.Eof do
    begin
      Flags := [];
      if UniQueryKnownSales.Fields[1].AsInteger <> 0 then
        Include(Flags, ksOwn);
      if not UniQueryKnownSales.Fields[2].IsNull then
        Include(Flags, ksComplete);
      Result.Add(UniQueryKnownSales.Fields[0].AsLargeInt, Flags);
      UniQueryKnownSales.Next;
    end; // while not UniQueryKnownSales.Eof do
  finally
    UniQueryKnownSales.Close;
  end;
end;

procedure TDataModuleMain.SetSaleDetails(AQuery: TUniQuery; const ASale: TSaleRecord);
begin
  AQuery.ParamByName('event_type').AsInteger := ASale.EventType;
  AQuery.ParamByName('seller_number').AsLargeInt := ASale.SellerNumber;
  AQuery.ParamByName('seller').AsString := ASale.Seller;
  AQuery.ParamByName('buyer_number').AsLargeInt := ASale.BuyerNumber;
  AQuery.ParamByName('buyer').AsString := ASale.Buyer;
  AQuery.ParamByName('enchantment_id').AsLargeInt := ASale.EnchantmentId;
  AQuery.ParamByName('enchantment_subtype').AsLargeInt := ASale.EnchantmentSubtype;
  AQuery.ParamByName('enchantment_level').AsInteger := ASale.EnchantmentLevel;
end;

procedure TDataModuleMain.InsertSale(AFile: THistoryFile; const ASale: TSaleRecord; AOwn: Boolean);
begin
  UniQueryInsertSale.ParamByName('server').AsString := AFile.Server;
  UniQueryInsertSale.ParamByName('event_id').AsLargeInt := ASale.EventId;
  UniQueryInsertSale.ParamByName('guild_id').AsLargeInt := AFile.GuildId;
  UniQueryInsertSale.ParamByName('sale_time').AsLargeInt := ASale.SaleTime;
  UniQueryInsertSale.ParamByName('item_id').AsLargeInt := ASale.ItemId;
  UniQueryInsertSale.ParamByName('item_key').AsString := ASale.ItemKey;
  UniQueryInsertSale.ParamByName('quantity').AsInteger := ASale.Quantity;
  UniQueryInsertSale.ParamByName('price').AsLargeInt := ASale.Price;
  UniQueryInsertSale.ParamByName('tax').AsLargeInt := ASale.Tax;
  UniQueryInsertSale.ParamByName('own').AsInteger := Ord(AOwn);
  SetSaleDetails(UniQueryInsertSale, ASale);
  UniQueryInsertSale.ExecSQL;
end;

function TDataModuleMain.UpdateSale(const AServer: string; const ASale: TSaleRecord; AOwn: Boolean; var AFlags: TKnownSale;
  var AResult: TStoreResult): Boolean;
begin
  Result := False;
  // The account can be unknown when the sale is first read, before the addon has saved anything.
  if AOwn and (not (ksOwn in AFlags)) then
  begin
    UniQueryMarkOwn.ParamByName('server').AsString := AServer;
    UniQueryMarkOwn.ParamByName('event_id').AsLargeInt := ASale.EventId;
    UniQueryMarkOwn.ExecSQL;
    Include(AFlags, ksOwn);
    Inc(AResult.MarkedOwn);
    Result := True;
  end; // if AOwn and (not (ksOwn in AFlags)) then
  if not (ksComplete in AFlags) then
  begin
    SetSaleDetails(UniQueryCompleteSale, ASale);
    UniQueryCompleteSale.ParamByName('server').AsString := AServer;
    UniQueryCompleteSale.ParamByName('event_id').AsLargeInt := ASale.EventId;
    UniQueryCompleteSale.ExecSQL;
    Include(AFlags, ksComplete);
    Inc(AResult.Completed);
    Result := True;
  end; // if not (ksComplete in AFlags) then
end;

function TDataModuleMain.StoreSales(AFile: THistoryFile; AFacts: TAddonFacts; AAddedKeys: TStrings = nil;
  AItemFacts: TItemFacts = nil): TStoreResult;
var
  Known: TDictionary<Int64, TKnownSale>;
  Sale: TSaleRecord;
  Own: Boolean;
  Flags: TKnownSale;
  ItemName: string;
begin
  Result := Default(TStoreResult);
  Known := KnownSales(AFile.Server);
  UniConnection.StartTransaction;
  try
    for Sale in AFile.Sales do
    begin
      Own := AFacts.IsOwnAccount(Sale.Seller);
      if Known.TryGetValue(Sale.EventId, Flags) then
      begin
        Inc(Result.AlreadyKnown);
        if UpdateSale(AFile.Server, Sale, Own, Flags, Result) then
          Known[Sale.EventId] := Flags;
        Continue;
      end; // if Known.TryGetValue(Sale.EventId, Flags) then

      InsertSale(AFile, Sale, Own);
      Flags := [ksComplete];
      Inc(Result.Added);
      if Own then
      begin
        Include(Flags, ksOwn);
        Inc(Result.Own);
      end; // if Own then
      Known.Add(Sale.EventId, Flags);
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

function TDataModuleMain.StoreEvents(AFile: THistoryFile): Integer;
var
  Event: TGuildEvent;
begin
  Result := 0;
  UniConnection.StartTransaction;
  try
    for Event in AFile.Events do
    begin
      UniQueryInsertEvent.ParamByName('server').AsString := AFile.Server;
      UniQueryInsertEvent.ParamByName('event_id').AsLargeInt := Event.EventId;
      UniQueryInsertEvent.ParamByName('guild_id').AsLargeInt := AFile.GuildId;
      UniQueryInsertEvent.ParamByName('category').AsString := CATEGORY_NAMES[Event.Category];
      UniQueryInsertEvent.ParamByName('event_time').AsLargeInt := Event.EventTime;
      UniQueryInsertEvent.ParamByName('event_type').AsInteger := Event.EventType;
      UniQueryInsertEvent.ParamByName('account_number').AsLargeInt := Event.AccountNumber;
      UniQueryInsertEvent.ParamByName('account').AsString := Event.Account;
      UniQueryInsertEvent.ParamByName('other_account_number').AsLargeInt := Event.OtherAccountNumber;
      UniQueryInsertEvent.ParamByName('other_account').AsString := Event.OtherAccount;
      UniQueryInsertEvent.ParamByName('rank').AsInteger := Event.Rank;
      UniQueryInsertEvent.ParamByName('item_key').AsString := Event.ItemKey;
      UniQueryInsertEvent.ParamByName('quantity').AsInteger := Event.Quantity;
      UniQueryInsertEvent.ParamByName('currency').AsInteger := Event.Currency;
      UniQueryInsertEvent.ParamByName('amount').AsLargeInt := Event.Amount;
      UniQueryInsertEvent.ParamByName('kiosk').AsString := Event.Kiosk;
      UniQueryInsertEvent.ParamByName('keep_id').AsLargeInt := Event.KeepId;
      UniQueryInsertEvent.ParamByName('campaign_id').AsLargeInt := Event.CampaignId;
      UniQueryInsertEvent.ExecSQL;
      Inc(Result, UniQueryInsertEvent.RowsAffected); // 0 for an event that is already there
    end; // for Event in AFile.Events do
    UniConnection.Commit;
  except
    UniConnection.Rollback;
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

function ReadKeys(AQuery: TUniQuery): TArray<string>;
var
  Keys: TList<string>;
begin
  Keys := TList<string>.Create;
  try
    AQuery.Open;
    try
      while not AQuery.Eof do
      begin
        Keys.Add(AQuery.Fields[0].AsString);
        AQuery.Next;
      end; // while not AQuery.Eof do
    finally
      AQuery.Close;
    end;
    Result := Keys.ToArray;
  finally
    Keys.Free;
  end;
end;

procedure TDataModuleMain.LoadItems;
var
  Row: TItemRow;
begin
  if FItemsLoaded then
    Exit;
  FItems.Clear;
  UniQueryItems.Open;
  try
    while not UniQueryItems.Eof do
    begin
      Row := Default(TItemRow);
      Row.Name := UniQueryItems.FieldByName('name').AsString;
      Row.Fact.Quality := UniQueryItems.FieldByName('quality').AsInteger;
      Row.Fact.Level := UniQueryItems.FieldByName('level').AsInteger;
      Row.Fact.SpecialType := UniQueryItems.FieldByName('special_type').AsInteger;
      Row.Fact.ItemType := UniQueryItems.FieldByName('item_type').AsInteger;
      Row.Fact.Trait := UniQueryItems.FieldByName('trait').AsInteger;
      Row.Fact.ArmorWeight := UniQueryItems.FieldByName('armor_weight').AsInteger;
      Row.State := TNameState(UniQueryItems.FieldByName('name_state').AsInteger);
      Row.Sales := UniQueryItems.FieldByName('sales').AsInteger;
      Row.LastSold := UniQueryItems.FieldByName('last_sold').AsLargeInt;
      Row.FirstSeen := UniQueryItems.FieldByName('first_seen').AsLargeInt;
      FItems.Add(UniQueryItems.FieldByName('item_key').AsString, Row);
      UniQueryItems.Next;
    end; // while not UniQueryItems.Eof do
  finally
    UniQueryItems.Close;
  end;
  FItemsLoaded := True;
end;

procedure TDataModuleMain.StoreItem(const AItemKey: string; const ARow: TItemRow);
var
  Numbers: TKeyNumbers;
begin
  ParseItemKey(AItemKey, Numbers);
  UniQueryStoreItem.ParamByName('item_key').AsString := AItemKey;
  UniQueryStoreItem.ParamByName('item_id').AsLargeInt := Numbers[0];
  UniQueryStoreItem.ParamByName('name').AsString := ARow.Name;
  UniQueryStoreItem.ParamByName('quality').AsInteger := ARow.Fact.Quality;
  UniQueryStoreItem.ParamByName('level').AsInteger := ARow.Fact.Level;
  UniQueryStoreItem.ParamByName('special_type').AsInteger := ARow.Fact.SpecialType;
  UniQueryStoreItem.ParamByName('item_type').AsInteger := ARow.Fact.ItemType;
  UniQueryStoreItem.ParamByName('trait').AsInteger := ARow.Fact.Trait;
  UniQueryStoreItem.ParamByName('armor_weight').AsInteger := ARow.Fact.ArmorWeight;
  UniQueryStoreItem.ParamByName('name_state').AsInteger := Ord(ARow.State);
  UniQueryStoreItem.ParamByName('sales').AsInteger := ARow.Sales;
  UniQueryStoreItem.ParamByName('last_sold').AsLargeInt := ARow.LastSold;
  UniQueryStoreItem.ParamByName('first_seen').AsLargeInt := ARow.FirstSeen;
  UniQueryStoreItem.ExecSQL;
end;

function IsSameItem(const ALeft, ARight: TItemRow): Boolean;
begin
  Result := (ALeft.Name = ARight.Name) and (ALeft.State = ARight.State) and (ALeft.Sales = ARight.Sales) and (ALeft.LastSold = ARight.LastSold) and
    (ALeft.Fact.Quality = ARight.Fact.Quality) and (ALeft.Fact.Level = ARight.Fact.Level) and
    (ALeft.Fact.SpecialType = ARight.Fact.SpecialType) and (ALeft.Fact.ItemType = ARight.Fact.ItemType) and
    (ALeft.Fact.Trait = ARight.Fact.Trait) and (ALeft.Fact.ArmorWeight = ARight.Fact.ArmorWeight);
end;

function TDataModuleMain.StoreItems(AItemFacts: TItemFacts; const AItemKeys: TArray<string>): Integer;
var
  Changed: TDictionary<string, TItemRow>;
  Sold: TDictionary<string, TItemRow>; // only the sales are filled in
  Row: TItemRow;
  Item: TPair<string, TItemRow>;
  ItemKey: string;
  Started: Int64;

  procedure Take(const AItemKey: string);
  var
    Before, After, Sales: TItemRow;
    Quality: Integer;
  begin
    if not FItems.TryGetValue(AItemKey, Before) then
    begin
      Before := Default(TItemRow);
      Before.FirstSeen := Started;
    end; // if not FItems.TryGetValue(AItemKey, Before) then
    After := Before;
    After.Name := SaleItemName(AItemFacts, AItemKey, Quality);
    AItemFacts.TryGetItem(AItemKey, After.Fact);
    After.State := AItemFacts.NameState(AItemKey);
    if Sold.TryGetValue(AItemKey, Sales) then
    begin
      After.Sales := Sales.Sales;
      After.LastSold := Sales.LastSold;
    end; // if Sold.TryGetValue(AItemKey, Sales) then
    if not IsSameItem(Before, After) then
      Changed.AddOrSetValue(AItemKey, After);
  end;

begin
  LoadItems;
  Started := DateTimeToUnix(Now, False);
  Sold := nil;
  Changed := TDictionary<string, TItemRow>.Create;
  try
    Sold := TDictionary<string, TItemRow>.Create;
    UniQueryItemSales.Open;
    try
      while not UniQueryItemSales.Eof do
      begin
        Row := Default(TItemRow);
        Row.Sales := UniQueryItemSales.Fields[1].AsInteger;
        Row.LastSold := StrToInt64Def(UniQueryItemSales.Fields[2].AsString, 0);
        Sold.Add(UniQueryItemSales.Fields[0].AsString, Row);
        UniQueryItemSales.Next;
      end; // while not UniQueryItemSales.Eof do
    finally
      UniQueryItemSales.Close;
    end;

    // Items that are on the list already are looked at as well: the game may have named them since.
    for ItemKey in FItems.Keys do
      Take(ItemKey);
    for ItemKey in Sold.Keys do
      Take(ItemKey);
    for ItemKey in AItemKeys do
      Take(ItemKey);

    if Changed.Count > 0 then
    begin
      UniConnection.StartTransaction;
      try
        for Item in Changed do
          StoreItem(Item.Key, Item.Value);
        UniConnection.Commit;
      except
        UniConnection.Rollback;
        raise;
      end;
      for Item in Changed do
        FItems.AddOrSetValue(Item.Key, Item.Value);
    end; // if Changed.Count > 0 then
    Result := Changed.Count;
  finally
    Sold.Free;
    Changed.Free;
  end;
end;

procedure TDataModuleMain.StoreGuildNames(const AGuildName: TFunc<Int64, string>; const AGuildPlace: TFunc<Int64, Integer>; var AChanged: Integer);
var
  Name: string;
  GuildId: Int64;
  Place: Integer;
begin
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
        Inc(AChanged);
      end; // if (UniQueryGuildNames.Fields[1].AsString <> Name) or ...
      UniQueryGuildNames.Next;
    end; // while not UniQueryGuildNames.Eof do
  finally
    UniQueryGuildNames.Close;
  end;
end;

function TDataModuleMain.StoreNames(AItemFacts: TItemFacts; const AGuildName: TFunc<Int64, string>;
  const AGuildPlace: TFunc<Int64, Integer>): Integer;
begin
  Result := StoreItems(AItemFacts, nil);
  StoreGuildNames(AGuildName, AGuildPlace, Result);
end;

function TDataModuleMain.ItemCount: Integer;
begin
  LoadItems;
  Result := FItems.Count;
end;

function TDataModuleMain.WaitingItemKeys: TArray<string>;
begin
  Result := ReadKeys(UniQueryWaitingItems);
end;

function TDataModuleMain.SoldItemKeys: TArray<string>;
begin
  Result := ReadKeys(UniQuerySoldItems);
end;

end.
