unit dmmain;

{
  dmmain - the client's SQLite database: every guild sale once, by its event id, and what the game said about items.

  NOTE: the module is created, used and freed by the worker thread only. The window gets its numbers from the worker, never from here.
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

  TOwnSale = record
    SaleTime: Int64;
    GuildId: Int64;
    ItemKey: string;
    Quantity: Integer;
    Price: Int64;
    Tax: Int64;
  end;

  TDataModuleMain = class(TDataModule)
    SQLiteUniProvider: TSQLiteUniProvider;
    UniConnection: TUniConnection;
    UniQueryInsertSale: TUniQuery;
    UniQueryMarkOwn: TUniQuery;
    UniQueryRecentSales: TUniQuery;
    UniQueryKnownSales: TUniQuery;
    UniQueryGuildCount: TUniQuery;
    UniQueryOwnSales: TUniQuery;
    UniQuerySchemaVersion: TUniQuery;
    UniQueryInsertFact: TUniQuery;
    UniQueryFacts: TUniQuery;
  private
    // Per server: event id -> own sale. Saves asking the database about thousands of known sales on every read.
    FKnown: TObjectDictionary<string, TDictionary<Int64, Boolean>>;
    procedure CreateSchema;
    procedure CreateSalesTable;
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
    function OwnSales(ASince: Int64): TArray<TOwnSale>;
  end;

implementation

uses
  System.IOUtils;

{%CLASSGROUP 'Vcl.Controls.TControl'}

{$R *.dfm}

const
  SCHEMA_VERSION = 2;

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

function TDataModuleMain.OwnSales(ASince: Int64): TArray<TOwnSale>;
var
  List: TList<TOwnSale>;
  Sale: TOwnSale;
begin
  List := TList<TOwnSale>.Create;
  try
    UniQueryOwnSales.ParamByName('since').AsLargeInt := ASince;
    UniQueryOwnSales.Open;
    try
      while not UniQueryOwnSales.Eof do
      begin
        Sale.SaleTime := UniQueryOwnSales.Fields[0].AsLargeInt;
        Sale.GuildId := UniQueryOwnSales.Fields[1].AsLargeInt;
        Sale.ItemKey := UniQueryOwnSales.Fields[2].AsString;
        Sale.Quantity := UniQueryOwnSales.Fields[3].AsInteger;
        Sale.Price := UniQueryOwnSales.Fields[4].AsLargeInt;
        Sale.Tax := UniQueryOwnSales.Fields[5].AsLargeInt;
        List.Add(Sale);
        UniQueryOwnSales.Next;
      end; // while not UniQueryOwnSales.Eof do
    finally
      UniQueryOwnSales.Close;
    end;
    Result := List.ToArray;
  finally
    List.Free;
  end;
end;

end.
