unit Trader.Worker;

{
  Trader.Worker - the background thread that does all the work: waits for the game to save its history files, reads the changed ones, stores new
  sales, calculates prices, adds those of ESO-Hub and Tamriel Trade Centre and writes the price file.

  The game writes the files on loading screens and on /reloadui, and loads the price file at login and on /reloadui.
}

interface

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.SyncObjs, System.Generics.Collections, Trader.Log, Trader.HistoryFile, Trader.GameFiles,
  Trader.Prices, Trader.Sites, Trader.ItemFacts, Trader.OwnSales, Trader.SiteClients, dmmain;

type
  TGuildStatus = record
    GuildId: Int64;
    Name: string;
    InFile: Integer; // sales the game currently keeps
    Stored: Integer; // sales in the database
    NewestSale: TDateTime; // local time; 0 when there is none
    Holes: Integer; // in the last 30 days
    LastRead: TDateTime;
    Problem: string;
  end;

  TWorkerStatus = record
    Busy: Boolean;
    Summary: string;
    Guilds: TArray<TGuildStatus>;
  end;

  TTraderWorker = class(TThread)
  private type
    TFileStamp = record
      Size: Int64;
      Modified: TDateTime;
    end;
  private
    FLog: TTraderLog;
    FLiveFolder: string;
    FDatabaseName: string;
    FStopEvent: TEvent;
    FReadEvent: TEvent;
    FReadAll: Boolean; // set with FReadEvent: also read files that have not changed
    FStatusLock: TCriticalSection;
    FStatus: TWorkerStatus;
    FGuilds: TDictionary<Int64, TGuildStatus>;
    FStamps: TDictionary<string, TFileStamp>;
    FFacts: TAddonFacts;
    FFactsStamp: TFileStamp;
    FItemFacts: TItemFacts;
    FSiteStamps: string; // names, sizes and times of the sites' files that the current price file was made from
    FEsoHubUpdated: Int64; // unix time of the prices last read; 0 when there are none
    FTtcUpdated: Int64;
    FSiteRefresh: TSiteRefresh;
    FSiteTriggers: TSiteTriggers;
    FGameWatch: TGameWatch; // nil without stGameStart
    FData: TDataModuleMain;
    FOwnSales: TArray<TOwnSaleRow>; // guarded by FStatusLock; replaced as a whole, never changed in place
    FOwnSalesVersion: Integer; // guarded by FStatusLock
    FOwnSalesChanged: Boolean; // sales, item names or guild names have changed since the last PublishOwnSales
    procedure PublishStatus(ABusy: Boolean; const ASummary: string);
    function StampOf(const AFileName: string): TFileStamp;
    function WaitOrStop(AMilliseconds: Cardinal): Boolean;
    // Returns True when an account or a guild name was added, so that known sales have to be looked at again.
    function LoadFacts(out ANewItems: Integer): Boolean;
    function CurrentSiteStamps: string;
    // Both return False when the files are there but could not be read. The object is nil when the site's files are not there.
    function LoadEsoHub(out APrices: TEsoHubPrices): Boolean;
    function LoadTtc(out APrices: TTtcPrices): Boolean;
    function GuildName(AGuildId: Int64): string;
    procedure PublishOwnSales;
    function OwnItemKeys: TArray<string>;
    // Returns nil when the file could not be read; the reason is in the log and in the guild's status.
    function ReadHistoryFile(const AFileName: string): THistoryFile;
    function ProcessFile(const AFileName: string; out AAdded: Integer): Boolean;
    // Returns False when the price file could not be brought up to date and has to be tried again.
    function UpdatePrices: Boolean;
    procedure Process(AReadAll: Boolean);
    procedure TryProcess(AReadAll: Boolean);
    procedure RefreshOldSites;
    procedure CheckGameStart;
    procedure WatchLoop;
  protected
    procedure Execute; override;
  public
    // ASiteClients: the programs that may be started to update a site's prices; none by default. ATriggers: what they are started for.
    constructor Create(ALog: TTraderLog; const ALiveFolder, ADatabaseName: string; const ASiteClients: TArray<TSiteClient> = nil;
      ATriggers: TSiteTriggers = [stOldPrices]);
    destructor Destroy; override;
    procedure ReadNow;
    procedure Stop;
    function Status: TWorkerStatus;
    // Returns False when nothing has changed since AVersion, which starts at 0 and is moved on here.
    function OwnSales(var AVersion: Integer; out ASales: TArray<TOwnSaleRow>): Boolean;
  end;

implementation

uses
  System.IOUtils, System.DateUtils, System.Types, Trader.LuaText, Trader.Market;

const
  SETTLE_MS = 2000; // the game writes several files one after the other
  RECHECK_MS = 60000; // look anyway, in case Windows did not report a change
  REFRESH_MS = 1000; // while a site's program is running
  GAME_CHECK_MS = 5000; // how often to look whether the game has been started
  READ_ATTEMPTS = 5;
  RETRY_MS = 1000;
  SECONDS_PER_DAY = 24 * 60 * 60;

constructor TTraderWorker.Create(ALog: TTraderLog; const ALiveFolder, ADatabaseName: string; const ASiteClients: TArray<TSiteClient> = nil;
  ATriggers: TSiteTriggers = [stOldPrices]);
begin
  FSiteRefresh := TSiteRefresh.Create(ALog, ASiteClients);
  FSiteTriggers := ATriggers;
  if stGameStart in ATriggers then
    FGameWatch := TGameWatch.Create;
  FLog := ALog;
  FLiveFolder := ALiveFolder;
  FDatabaseName := ADatabaseName;
  FStopEvent := TEvent.Create(nil, True, False, '');
  FReadEvent := TEvent.Create(nil, False, False, '');
  FStatusLock := TCriticalSection.Create;
  FGuilds := TDictionary<Int64, TGuildStatus>.Create;
  FStamps := TDictionary<string, TFileStamp>.Create;
  FFacts := TAddonFacts.Create;
  FItemFacts := TItemFacts.Create;
  FStatus.Summary := 'Starting';
  FOwnSalesChanged := True;
  inherited Create(False);
end;

destructor TTraderWorker.Destroy;
begin
  Stop;
  WaitFor;
  FSiteRefresh.Free; // closes the sites' programs that are still running
  FGameWatch.Free;
  FItemFacts.Free;
  FFacts.Free;
  FStamps.Free;
  FGuilds.Free;
  FStatusLock.Free;
  FReadEvent.Free;
  FStopEvent.Free;
  inherited Destroy;
end;

procedure TTraderWorker.Stop;
begin
  Terminate;
  if Assigned(FStopEvent) then
    FStopEvent.SetEvent;
end;

procedure TTraderWorker.ReadNow;
begin
  FReadAll := True;
  FReadEvent.SetEvent;
end;

function TTraderWorker.Status: TWorkerStatus;
begin
  FStatusLock.Enter;
  try
    Result := FStatus;
    Result.Guilds := Copy(FStatus.Guilds);
  finally
    FStatusLock.Leave;
  end;
end;

function TTraderWorker.OwnSales(var AVersion: Integer; out ASales: TArray<TOwnSaleRow>): Boolean;
begin
  ASales := nil;
  FStatusLock.Enter;
  try
    Result := FOwnSalesVersion <> AVersion;
    if Result then
    begin
      ASales := FOwnSales;
      AVersion := FOwnSalesVersion;
    end; // if Result then
  finally
    FStatusLock.Leave;
  end;
end;

procedure TTraderWorker.PublishOwnSales;
var
  Stored: TArray<TOwnSale>;
  Rows: TArray<TOwnSaleRow>;
  I: Integer;
begin
  if not FOwnSalesChanged then
    Exit;
  Stored := FData.OwnSales(0);
  SetLength(Rows, Length(Stored));
  for I := 0 to High(Stored) do
  begin
    Rows[I].SoldAt := UnixToDateTime(Stored[I].SaleTime, False);
    Rows[I].ItemKey := Stored[I].ItemKey;
    Rows[I].ItemName := SaleItemName(FItemFacts, Stored[I].ItemKey, Rows[I].Quality);
    Rows[I].Quantity := Stored[I].Quantity;
    Rows[I].Price := Stored[I].Price;
    Rows[I].GuildId := Stored[I].GuildId;
    Rows[I].GuildName := GuildName(Stored[I].GuildId);
  end; // for I := 0 to High(Stored) do

  FStatusLock.Enter;
  try
    FOwnSales := Rows;
    Inc(FOwnSalesVersion);
  finally
    FStatusLock.Leave;
  end;
  FOwnSalesChanged := False;
  FLog.Detail(Format('My sales: %d', [Length(Rows)]));
end;

// Only this thread replaces FOwnSales, so it can read it without the lock.
function TTraderWorker.OwnItemKeys: TArray<string>;
var
  I: Integer;
begin
  SetLength(Result, Length(FOwnSales));
  for I := 0 to High(FOwnSales) do
    Result[I] := FOwnSales[I].ItemKey;
end;

procedure TTraderWorker.PublishStatus(ABusy: Boolean; const ASummary: string);
var
  Guilds: TArray<TGuildStatus>;
begin
  Guilds := FGuilds.Values.ToArray;
  FStatusLock.Enter;
  try
    FStatus.Busy := ABusy;
    FStatus.Summary := ASummary;
    FStatus.Guilds := Guilds;
  finally
    FStatusLock.Leave;
  end;
end;

function TTraderWorker.WaitOrStop(AMilliseconds: Cardinal): Boolean;
begin
  Result := FStopEvent.WaitFor(AMilliseconds) <> wrSignaled;
end;

function TTraderWorker.StampOf(const AFileName: string): TFileStamp;
var
  Search: TSearchRec;
begin
  Result := Default(TFileStamp);
  if FindFirst(AFileName, faAnyFile, Search) = 0 then
  begin
    Result.Size := Search.Size;
    Result.Modified := Search.TimeStamp;
    System.SysUtils.FindClose(Search);
  end; // if FindFirst(AFileName, faAnyFile, Search) = 0 then
end;

function TTraderWorker.LoadFacts(out ANewItems: Integer): Boolean;
var
  FileName, AccountsBefore: string;
  Stamp: TFileStamp;
  I, NamesBefore, Unread: Integer;
begin
  Result := False;
  ANewItems := 0;
  FileName := SavedVariablesFile(FLiveFolder);
  Stamp := StampOf(FileName);
  if (Stamp.Size = FFactsStamp.Size) and (Stamp.Modified = FFactsStamp.Modified) then
    Exit;
  if Stamp.Size = 0 then
  begin
    FLog.Warning('AdvancedTrader has not saved anything yet (' + FileName + '), so own sales and guild names are not known.');
    Exit;
  end; // if Stamp.Size = 0 then
  try
    AccountsBefore := FFacts.Accounts.Text;
    NamesBefore := FFacts.GuildNames.Count;
    FFacts.LoadFromFile(FileName);
    FFactsStamp := Stamp;
    Result := (FFacts.Accounts.Text <> AccountsBefore) or (FFacts.GuildNames.Count <> NamesBefore);
    FLog.Detail(Format('Read %s: %d account(s), %d guild name(s)', [FileName, FFacts.Accounts.Count, FFacts.GuildNames.Count]));
    for I := 0 to FFacts.Accounts.Count - 1 do
      FLog.Detail('  Own account: @' + FFacts.Accounts[I]);
    if FFacts.ItemAnswers.Count > 0 then
    begin
      ANewItems := FData.StoreItemFacts(FFacts.ItemAnswers, FItemFacts, Unread);
      FLog.Detail(Format('  %d answer(s) about items, %d of them new', [FFacts.ItemAnswers.Count, ANewItems]));
      if ANewItems > 0 then
        FLog.Info(Format('The game named %.0n item(s); %.0n known now', [ANewItems + 0.0, FItemFacts.Items.Count + 0.0]));
      if Unread > 0 then
        FLog.Warning(Format('%d answer(s) about items were not understood', [Unread]));
    end; // if FFacts.ItemAnswers.Count > 0 then
    if FFacts.Accounts.Count = 0 then
      FLog.Warning('No account found in ' + FileName + ', so own sales cannot be recognized.');
  except
    on E: Exception do
      FLog.Warning('Could not read ' + FileName + ': ' + E.Message);
  end;
end;

function TTraderWorker.GuildName(AGuildId: Int64): string;
begin
  if not FFacts.GuildNames.TryGetValue(AGuildId, Result) then
    Result := 'Guild ' + IntToStr(AGuildId);
end;

function TTraderWorker.ReadHistoryFile(const AFileName: string): THistoryFile;
var
  Attempt: Integer;
  Problem, Server: string;
  GuildId: Int64;
  Guild: TGuildStatus;
begin
  Problem := '';
  for Attempt := 1 to READ_ATTEMPTS do
  begin
    Result := THistoryFile.Create;
    try
      Result.LoadFromFile(AFileName);
      Exit;
    except
      on E: Exception do
      begin
        FreeAndNil(Result);
        if not ((E is EHistoryFormat) or (E is EStreamError) or (E is EOSError)) then
          raise;
        Problem := E.Message;
        FLog.Detail(Format('  Attempt %d of %d failed: %s', [Attempt, READ_ATTEMPTS, Problem]));
      end; // on E: Exception do
    end;
    // Most likely the game is still writing it.
    if (Attempt < READ_ATTEMPTS) and (not WaitOrStop(RETRY_MS)) then
      Exit(nil);
  end; // for Attempt := 1 to READ_ATTEMPTS do

  Result := nil;
  FLog.Error(TPath.GetFileName(AFileName) + ': ' + Problem + ' Its stored sales and the prices stay as they are.');
  if ParseHistoryFileName(AFileName, Server, GuildId) then
  begin
    if not FGuilds.TryGetValue(GuildId, Guild) then
      Guild := Default(TGuildStatus);
    Guild.GuildId := GuildId;
    Guild.Name := GuildName(GuildId);
    Guild.Problem := Problem;
    FGuilds.AddOrSetValue(GuildId, Guild);
  end; // if ParseHistoryFileName(AFileName, Server, GuildId) then
end;

function TTraderWorker.ProcessFile(const AFileName: string; out AAdded: Integer): Boolean;
var
  History: THistoryFile;
  Category: THistoryCategory;
  Range: THistoryRange;
  Stored: TStoreResult;
  AddedKeys: TStringList;
  Guild: TGuildStatus;
  Since: Int64;
  Outside: Integer;
  Key: string;
begin
  AAdded := 0;
  Result := False;
  FLog.Detail(Format('Reading %s (%.0n bytes)', [TPath.GetFileName(AFileName), StampOf(AFileName).Size + 0.0]));
  History := ReadHistoryFile(AFileName);
  if not Assigned(History) then
    Exit;

  AddedKeys := nil;
  try
    if FLog.Verbose then
    begin
      AddedKeys := TStringList.Create;
      FLog.Detail(Format('  %s, format version %d', [GuildName(History.GuildId), History.Version]));
      for Category := Low(THistoryCategory) to High(THistoryCategory) do
        FLog.Detail(Format('  %-12s %5d event(s), %3d hidden, %3d stretch(es)', [CATEGORY_NAMES[Category], History.Summary[Category].Visible,
          History.Summary[Category].Hidden, History.Summary[Category].Ranges]));
      for Range in History.Ranges do
        FLog.Detail(Format('  Sales complete from %s to %s', [DateTimeToStr(UnixToDateTime(Range.OldestTime, False)),
          DateTimeToStr(UnixToDateTime(Range.NewestTime, False))]));
    end; // if FLog.Verbose then

    if History.TrailingProblem <> '' then
      FLog.Warning(GuildName(History.GuildId) + ': something after the sales was not understood (' + History.TrailingProblem +
        '). The sales are complete, but the game may have changed its format.');
    Outside := History.CountSalesOutsideRanges;
    if Outside > 0 then
      FLog.Warning(Format('%s: %d sale(s) lie outside the periods the file says it covers', [GuildName(History.GuildId), Outside]));

    Stored := FData.StoreSales(History, FFacts, AddedKeys, FItemFacts);
    AAdded := Stored.Added;
    if (Stored.Own > 0) or (Stored.MarkedOwn > 0) then
      FOwnSalesChanged := True;
    Since := DateTimeToUnix(Now, False) - PRICE_DAYS * SECONDS_PER_DAY;

    Guild := Default(TGuildStatus);
    Guild.GuildId := History.GuildId;
    Guild.Name := GuildName(History.GuildId);
    Guild.InFile := Length(History.Sales);
    Guild.Stored := FData.CountGuildSales(History.Server, History.GuildId);
    if Length(History.Sales) > 0 then
      Guild.NewestSale := UnixToDateTime(History.Sales[0].SaleTime, False);
    Guild.Holes := History.CountHoles(Since);
    Guild.LastRead := Now;
    FGuilds.AddOrSetValue(Guild.GuildId, Guild);

    if Assigned(AddedKeys) then
      for Key in AddedKeys do
        FLog.Detail('  New sale: ' + Key);
    FLog.Detail(Format('  %d sale(s) in the file: %d new, %d already stored, %d hole(s) in the last %d days', [Guild.InFile, Stored.Added,
      Stored.AlreadyKnown, Guild.Holes, PRICE_DAYS]));
    if Stored.Added > 0 then
      FLog.Info(Format('%s: %.0n new sale(s), %d of them yours; %.0n stored', [Guild.Name, Stored.Added + 0.0, Stored.Own, Guild.Stored + 0.0]));
    if Stored.MarkedOwn > 0 then
      FLog.Info(Format('%s: %d stored sale(s) recognized as yours', [Guild.Name, Stored.MarkedOwn]));
    Result := True;
  finally
    AddedKeys.Free;
    History.Free;
  end;
end;

function TTraderWorker.CurrentSiteStamps: string;
var
  FileName: string;
  Stamp: TFileStamp;
begin
  // Never empty, so that it differs from the start value even when neither site is there.
  Result := FFacts.Region;
  for FileName in EsoHubPriceFiles(FLiveFolder, FFacts.Region) + [TtcPriceFile(FLiveFolder, FFacts.Region), TtcNameFile(FLiveFolder)] do
  begin
    Stamp := StampOf(FileName);
    Result := Result + Format('|%s;%d;%s', [TPath.GetFileName(FileName), Stamp.Size, DateToISO8601(Stamp.Modified)]);
  end; // for FileName in ... do
end;

function TTraderWorker.LoadEsoHub(out APrices: TEsoHubPrices): Boolean;
var
  FileName: string;
  Files: TArray<string>;
begin
  Result := True;
  APrices := nil;
  FEsoHubUpdated := 0;
  Files := EsoHubPriceFiles(FLiveFolder, FFacts.Region);
  if Length(Files) = 0 then
  begin
    FLog.Detail('No ESO-Hub price files; going on without them');
    Exit;
  end; // if Length(Files) = 0 then
  APrices := TEsoHubPrices.Create;
  try
    for FileName in Files do
    begin
      FLog.Detail('Reading ' + FileName);
      APrices.LoadFromBytes(LoadSharedFile(FileName));
    end; // for FileName in Files do
    FEsoHubUpdated := APrices.Updated;
    FLog.Detail(Format('  ESO-Hub: %d item price(s) of %s', [APrices.Prices.Count, DateTimeToStr(UnixToDateTime(APrices.Updated, False))]));
  except
    on E: Exception do
    begin
      FreeAndNil(APrices);
      if not ((E is ELuaText) or (E is EStreamError) or (E is EOSError)) then
        raise;
      FLog.Warning('Could not read ESO-Hub''s prices: ' + E.Message + '. Most likely their program is just writing them; the next check tries again.');
      Result := False;
    end; // on E: Exception do
  end;
end;

function TTraderWorker.LoadTtc(out APrices: TTtcPrices): Boolean;
var
  PriceName, ItemName: string;
begin
  Result := True;
  APrices := nil;
  FTtcUpdated := 0;
  PriceName := TtcPriceFile(FLiveFolder, FFacts.Region);
  ItemName := TtcNameFile(FLiveFolder);
  if not (TFile.Exists(PriceName) and TFile.Exists(ItemName)) then
  begin
    FLog.Detail('No Tamriel Trade Centre price files; going on without them');
    Exit;
  end; // if not (TFile.Exists(PriceName) and TFile.Exists(ItemName)) then
  APrices := TTtcPrices.Create;
  try
    FLog.Detail('Reading ' + PriceName);
    APrices.LoadPrices(LoadSharedFile(PriceName));
    FLog.Detail('Reading ' + ItemName);
    APrices.LoadNames(LoadSharedFile(ItemName));
    FTtcUpdated := APrices.Updated;
    FLog.Detail(Format('  Tamriel Trade Centre: %d price(s) of %s', [APrices.Prices.Count, DateTimeToStr(UnixToDateTime(APrices.Updated, False))]));
  except
    on E: Exception do
    begin
      FreeAndNil(APrices);
      if not ((E is ELuaText) or (E is EStreamError) or (E is EOSError)) then
        raise;
      FLog.Warning('Could not read Tamriel Trade Centre''s prices: ' + E.Message +
        '. Most likely their program is just writing them; the next check tries again.');
      Result := False;
    end; // on E: Exception do
  end;
end;

function TTraderWorker.UpdatePrices: Boolean;
var
  Calculator: TPriceCalculator;
  Prices: TArray<TGuildPrice>;
  Price: TGuildPrice;
  Sales, Dropped: Integer;
  EsoHub: TEsoHubPrices;
  Ttc: TTtcPrices;
  Content: TPriceFileContent;
begin
  Calculator := TPriceCalculator.Create;
  try
    Sales := FData.CollectSales(DateTimeToUnix(Now, False) - PRICE_DAYS * SECONDS_PER_DAY, Calculator);
    Prices := Calculator.Calculate;
  finally
    Calculator.Free;
  end;

  Dropped := 0;
  for Price in Prices do
  begin
    Inc(Dropped, Price.Dropped);
    if FLog.Verbose then
      FLog.Detail(Format('  Your guilds: %s %.2f from %d sale(s), median %.2f, %d extreme(s) left out', [FItemFacts.Describe(Price.ItemKey),
        Price.Price, Price.Sales, Price.Median, Price.Dropped]));
  end; // for Price in Prices do

  EsoHub := nil;
  Ttc := nil;
  try
    // The sites' data is not kept in memory; it is only needed here, and reading it takes less than a second.
    // Both are always read, so that the age of both is known.
    Result := LoadEsoHub(EsoHub);
    Result := LoadTtc(Ttc) and Result;
    if not Result then
      Exit; // the last price file stays; it is better than one without that site
    Content.Region := FFacts.Region;
    Content.Market := BuildMarket(Prices, EsoHub, Ttc, FItemFacts, OwnItemKeys);
  finally
    Ttc.Free;
    EsoHub.Free;
  end;

  if WritePriceFile(FLiveFolder, Content, Now) then
  begin
    FLog.Info(Format('Prices written: %.0n item(s); %.0n priced by ESO-Hub, %.0n by TTC, %.0n by your guilds (%.0n sale(s) of the last %d days, ' +
      '%d extreme one(s) left out). The game loads them at the next login or /reloadui.', [Length(Content.Market.Items) + 0.0,
      Content.Market.FromEsoHub + 0.0, Content.Market.FromTtc + 0.0, Content.Market.FromGuilds + 0.0, Sales + 0.0, PRICE_DAYS, Dropped]));
    if Content.Market.Open > 0 then
      FLog.Info(Format('%.0n item(s) have no name yet, which TTC''s prices and the My sales page need. The game will be asked for %.0n of them.',
        [Content.Market.Open + 0.0, Length(Content.Market.Wanted) + 0.0]));
  end // if WritePriceFile(FLiveFolder, Content, Now) then
  else
    FLog.Detail(Format('Prices unchanged: %d item(s)', [Length(Content.Market.Items)]));
end;

procedure TTraderWorker.Process(AReadAll: Boolean);
var
  FileName: string;
  Files: TStringDynArray;
  Stamp, Before: TFileStamp;
  Added, TotalAdded, ReadCount, NewItems: Integer;
  SiteStamps: string;
  Started: UInt64;
begin
  if not TDirectory.Exists(HistoryFolder(FLiveFolder)) then
  begin
    FLog.Warning('No history folder: ' + HistoryFolder(FLiveFolder) + '. Check the ESO folder on the Options page.');
    PublishStatus(False, 'History folder not found');
    Exit;
  end; // if not TDirectory.Exists(HistoryFolder(FLiveFolder)) then

  Started := GetTickCount64;
  PublishStatus(True, 'Reading');
  if LoadFacts(NewItems) then
  begin
    AReadAll := True;
    FOwnSalesChanged := True;
  end; // if LoadFacts(NewItems) then
  if NewItems > 0 then
    FOwnSalesChanged := True;
  TotalAdded := 0;
  ReadCount := 0;
  Files := TDirectory.GetFiles(HistoryFolder(FLiveFolder), '*.dat');
  for FileName in Files do
  begin
    if Terminated then
      Exit;
    Stamp := StampOf(FileName);
    if (not AReadAll) and FStamps.TryGetValue(FileName, Before) and (Before.Size = Stamp.Size) and (Before.Modified = Stamp.Modified) then
    begin
      FLog.Detail(TPath.GetFileName(FileName) + ' has not changed');
      Continue;
    end; // if (not AReadAll) and ...
    if ProcessFile(FileName, Added) then
    begin
      Inc(ReadCount);
      Inc(TotalAdded, Added);
      FStamps.AddOrSetValue(FileName, Stamp);
    end; // if ProcessFile(FileName, Added) then
  end; // for FileName in Files do

  PublishOwnSales; // before the prices, which can fail when a site's file cannot be read
  SiteStamps := CurrentSiteStamps;
  if (ReadCount > 0) or (NewItems > 0) or (SiteStamps <> FSiteStamps) then
  begin
    if UpdatePrices then
      FSiteStamps := SiteStamps
    else
      FSiteStamps := ''; // so that the next check tries again
  end; // if (ReadCount > 0) or ...
  FLog.Detail(Format('Done in %d ms: %d of %d file(s) read, %d new sale(s)', [GetTickCount64 - Started, ReadCount, Length(Files), TotalAdded]));
  PublishStatus(False, Format('Last checked %s', [TimeToStr(Now)]));
end;

procedure TTraderWorker.TryProcess(AReadAll: Boolean);
begin
  try
    Process(AReadAll);
    RefreshOldSites;
  except
    on E: Exception do
    begin
      FLog.Error(E.ClassName + ': ' + E.Message);
      PublishStatus(False, 'Error; see the log');
    end; // on E: Exception do
  end;
end;

procedure TTraderWorker.RefreshOldSites;
begin
  if Terminated then
    Exit;
  if stOldPrices in FSiteTriggers then
  begin
    FSiteRefresh.StartIfOld(SITE_ESO_HUB, FEsoHubUpdated);
    FSiteRefresh.StartIfOld(SITE_TTC, FTtcUpdated);
  end; // if stOldPrices in FSiteTriggers then
  if FSiteRefresh.Active then
    PublishStatus(True, 'Updating the prices of ' + FSiteRefresh.ActiveSites);
end;

procedure TTraderWorker.CheckGameStart;
begin
  if (not Assigned(FGameWatch)) or (not FGameWatch.HasStarted) then
    Exit;
  FSiteRefresh.StartForGame;
  if FSiteRefresh.Active then
    PublishStatus(True, 'Updating the prices of ' + FSiteRefresh.ActiveSites);
end;

procedure TTraderWorker.WatchLoop;
var
  Change: THandle;
  Handles: array [0 .. 2] of THandle;
  Count, Signal, Timeout: Cardinal;
  ReadAll, SitesChanged: Boolean;
  LastProcess: UInt64;
begin
  Change := INVALID_HANDLE_VALUE;
  LastProcess := GetTickCount64;
  try
    while not Terminated do
    begin
      if Change = INVALID_HANDLE_VALUE then
      begin
        Change := FindFirstChangeNotification(PChar(HistoryFolder(FLiveFolder)), False,
          FILE_NOTIFY_CHANGE_LAST_WRITE or FILE_NOTIFY_CHANGE_SIZE or FILE_NOTIFY_CHANGE_FILE_NAME);
        if Change <> INVALID_HANDLE_VALUE then
          FLog.Info('Watching ' + HistoryFolder(FLiveFolder));
      end; // if Change = INVALID_HANDLE_VALUE then

      Handles[0] := FStopEvent.Handle;
      Handles[1] := FReadEvent.Handle;
      Handles[2] := Change;
      Count := 2;
      if Change <> INVALID_HANDLE_VALUE then
        Count := 3;
      Timeout := RECHECK_MS;
      if FSiteRefresh.Active then
        Timeout := REFRESH_MS
      else if Assigned(FGameWatch) then
        Timeout := GAME_CHECK_MS;
      Signal := WaitForMultipleObjects(Count, @Handles, False, Timeout);
      if Terminated or (Signal = WAIT_OBJECT_0) then
        Break;
      // While a site's program is running, only its files are looked at every second; everything else keeps its pace.
      SitesChanged := FSiteRefresh.Active and (FSiteRefresh.Step or (not FSiteRefresh.Active));
      CheckGameStart;
      if (Signal = WAIT_TIMEOUT) and (Timeout < RECHECK_MS) and (not SitesChanged) and (GetTickCount64 - LastProcess < RECHECK_MS) then
        Continue;

      ReadAll := False;
      if Signal = WAIT_OBJECT_0 + 1 then
      begin
        ReadAll := FReadAll;
        FReadAll := False;
        FLog.Info('Reading all files again');
      end // if Signal = WAIT_OBJECT_0 + 1 then
      else if Signal = WAIT_OBJECT_0 + 2 then
      begin
        FLog.Detail('Windows reports a change in the history folder');
        if not WaitOrStop(SETTLE_MS) then
          Break;
        FindNextChangeNotification(Change);
      end // else if Signal = WAIT_OBJECT_0 + 2 then
      else if Signal = WAIT_FAILED then
      begin
        FLog.Warning('Waiting for changes failed: ' + SysErrorMessage(GetLastError));
        if Change <> INVALID_HANDLE_VALUE then
          FindCloseChangeNotification(Change);
        Change := INVALID_HANDLE_VALUE;
        if not WaitOrStop(RETRY_MS) then
          Break;
      end // else if Signal = WAIT_FAILED then
      else
        FLog.Detail('Regular check');

      TryProcess(ReadAll);
      LastProcess := GetTickCount64;
    end; // while not Terminated do
  finally
    if Change <> INVALID_HANDLE_VALUE then
      FindCloseChangeNotification(Change);
  end;
end;

procedure TTraderWorker.Execute;
begin
  NameThreadForDebugging('Trader worker');
  try
    FLog.Info('ESO folder: ' + FLiveFolder);
    FLog.Info('Database: ' + FDatabaseName);
    FData := TDataModuleMain.Create(nil);
    try
      FData.OpenDatabase(FDatabaseName);
      FData.LoadItemFacts(FItemFacts);
      FLog.Detail(Format('%d item name(s) in the database', [FItemFacts.Items.Count]));
      PublishOwnSales; // at once, and also when the game's folder is not found
      TryProcess(True);
      WatchLoop;
    finally
      FreeAndNil(FData);
    end;
    FLog.Detail('Worker stopped');
  except
    on E: Exception do
    begin
      FLog.Error('The program cannot continue: ' + E.ClassName + ': ' + E.Message);
      PublishStatus(False, 'Stopped after an error; see the log');
    end; // on E: Exception do
  end;
end;

end.
