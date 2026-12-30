unit Trader.Worker;

{
  Trader.Worker - the background thread that does all the work: waits for the game to save its history files, reads the changed ones, stores new
  sales, calculates prices, adds those of ESO-Hub and Tamriel Trade Centre and writes the price file.

  The game writes the files on loading screens and on /reloadui, and loads the price file at login and on /reloadui.
}

interface

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.SyncObjs, System.Generics.Collections, Trader.Log, Trader.HistoryFile, Trader.GameFiles,
  Trader.Prices, Trader.Sites, Trader.ItemFacts, Trader.SiteClients, dmmain;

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
    SalesVersion: Integer; // counts on whenever the Sales page has something new to read; 0 while the database is not ready
  end;

  TTraderWorker = class(TThread)
  private type
    TFileStamp = record
      Size: Int64;
      Modified: TDateTime;
      class operator Equal(const ALeft, ARight: TFileStamp): Boolean;
    end;

    // Why the thread stopped waiting.
    TWakeUp = (wuStop, wuReadNow, wuFolderChanged, wuFailed, wuTime);
  private
    FLog: TTraderLog;
    FLiveFolder: string;
    FDatabaseName: string;
    FStopEvent: TEvent;
    FReadEvent: TEvent;
    FReadAll: Boolean; // set with FReadEvent: also read files that have not changed
    FFolderWatch: THandle; // Windows signals it when a history file changes; INVALID_HANDLE_VALUE while there is no folder to watch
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
    FSalesChanged: Boolean; // sales, item names or guild names have changed since the last PublishSales
    procedure PublishStatus(ABusy: Boolean; const ASummary: string);
    function StampOf(const AFileName: string): TFileStamp;
    function WaitOrStop(AMilliseconds: Cardinal): Boolean;
    // Returns True when an account or a guild name was added, so that known sales have to be looked at again.
    function LoadFacts(out ANewItems: Integer): Boolean;
    function CurrentSiteStamps: string;
    procedure WarnUnreadable(const ASite, AProblem: string);
    // Both return False when the files are there but could not be read. The object is nil when the site's files are not there; the caller frees it
    // in any case.
    function LoadEsoHub(out APrices: TEsoHubPrices): Boolean;
    function LoadTtc(out APrices: TTtcPrices): Boolean;
    function GuildName(AGuildId: Int64): string;
    procedure PublishSales;
    // Returns nil when the file could not be read; the reason is in the log and in the guild's status.
    function ReadHistoryFile(const AFileName: string): THistoryFile;
    procedure LogContents(AHistory: THistoryFile);
    procedure LogStored(const AGuild: TGuildStatus; const AStored: TStoreResult; AEvents: Integer; AAddedKeys: TStrings);
    function ProcessFile(const AFileName: string; out AAdded: Integer): Boolean;
    // Returns False when the price file could not be brought up to date and has to be tried again.
    function UpdatePrices: Boolean;
    procedure Process(AReadAll: Boolean);
    procedure TryProcess(AReadAll: Boolean);
    procedure RefreshOldSites;
    procedure CheckGameStart;
    procedure OpenFolderWatch;
    procedure CloseFolderWatch;
    function WaitTime: Cardinal;
    function WaitForWakeUp(ATimeout: Cardinal): TWakeUp;
    // Returns False when the thread has to stop.
    function PrepareToRead(AWakeUp: TWakeUp; out AReadAll: Boolean): Boolean;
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
  end;

implementation

uses
  System.IOUtils, System.DateUtils, System.Types, System.Math, System.Generics.Defaults, Trader.LuaText, Trader.Market;

const
  SETTLE_MS = 2000; // the game writes several files one after the other
  RECHECK_MS = 60000; // look anyway, in case Windows did not report a change
  REFRESH_MS = 1000; // while a site's program is running
  GAME_CHECK_MS = 5000; // how often to look whether the game has been started
  READ_ATTEMPTS = 5;
  RETRY_MS = 1000;
  SECONDS_PER_DAY = 24 * 60 * 60;

// Whether reading failed because of the file, which can be half written, and not because of a mistake in this program.
function IsFileProblem(AError: Exception): Boolean;
begin
  Result := (AError is EHistoryFormat) or (AError is ELuaText) or (AError is EStreamError) or (AError is EOSError);
end;

{ TTraderWorker.TFileStamp }

class operator TTraderWorker.TFileStamp.Equal(const ALeft, ARight: TFileStamp): Boolean;
begin
  Result := (ALeft.Size = ARight.Size) and (ALeft.Modified = ARight.Modified);
end;

{ TTraderWorker }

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
  FFolderWatch := INVALID_HANDLE_VALUE;
  FStatus.Summary := 'Starting';
  FSalesChanged := True;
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

procedure TTraderWorker.PublishSales;
var
  Changed: Integer;
begin
  if not FSalesChanged then
    Exit;
  Changed := FData.StoreNames(FItemFacts, GuildName, FFacts.GuildPlace);
  FStatusLock.Enter;
  try
    Inc(FStatus.SalesVersion);
  finally
    FStatusLock.Leave;
  end;
  FSalesChanged := False;
  FLog.Detail(Format('Sales and item list: %d item(s) or guild(s) new or changed', [Changed]));
end;

procedure TTraderWorker.PublishStatus(ABusy: Boolean; const ASummary: string);
var
  Guilds: TArray<TGuildStatus>;
begin
  Guilds := FGuilds.Values.ToArray;
  TArray.Sort<TGuildStatus>(Guilds, TComparer<TGuildStatus>.Construct(
    function(const ALeft, ARight: TGuildStatus): Integer
    begin
      Result := CompareValue(FFacts.GuildPlace(ALeft.GuildId), FFacts.GuildPlace(ARight.GuildId));
      if Result = 0 then
        Result := CompareText(ALeft.Name, ARight.Name);
    end));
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
  FileName, AccountsBefore, OrderBefore: string;
  Stamp: TFileStamp;
  I, NamesBefore, Unread: Integer;
begin
  Result := False;
  ANewItems := 0;
  FileName := SavedVariablesFile(FLiveFolder);
  Stamp := StampOf(FileName);
  if Stamp = FFactsStamp then
    Exit;
  if Stamp.Size = 0 then
  begin
    FLog.Warning('AdvancedTrader has not saved anything yet (' + FileName + '), so own sales and guild names are not known.');
    Exit;
  end; // if Stamp.Size = 0 then
  try
    AccountsBefore := FFacts.Accounts.Text;
    OrderBefore := FFacts.GuildOrder;
    NamesBefore := FFacts.GuildNames.Count;
    FFacts.LoadFromFile(FileName);
    FFactsStamp := Stamp;
    Result := (FFacts.Accounts.Text <> AccountsBefore) or (FFacts.GuildNames.Count <> NamesBefore) or
      (FFacts.GuildOrder <> OrderBefore);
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
        if not IsFileProblem(E) then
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

// What the file says about itself, and what is odd about it.
procedure TTraderWorker.LogContents(AHistory: THistoryFile);
var
  Category: THistoryCategory;
  Range: THistoryRange;
  Outside: Integer;
begin
  if FLog.Verbose then
  begin
    FLog.Detail(Format('  %s, format version %d', [GuildName(AHistory.GuildId), AHistory.Version]));
    for Category := Low(THistoryCategory) to High(THistoryCategory) do
      FLog.Detail(Format('  %-12s %5d event(s), %3d hidden, %3d stretch(es)', [CATEGORY_NAMES[Category], AHistory.Summary[Category].Visible,
        AHistory.Summary[Category].Hidden, AHistory.Summary[Category].Ranges]));
    for Range in AHistory.Ranges do
      FLog.Detail(Format('  Sales complete from %s to %s', [DateTimeToStr(UnixToDateTime(Range.OldestTime, False)),
        DateTimeToStr(UnixToDateTime(Range.NewestTime, False))]));
  end; // if FLog.Verbose then

  if AHistory.TrailingProblem <> '' then
    FLog.Warning(GuildName(AHistory.GuildId) + ': something after the sales was not understood (' + AHistory.TrailingProblem +
      '). The sales are complete, but the game may have changed its format.');
  Outside := AHistory.CountSalesOutsideRanges;
  if Outside > 0 then
    FLog.Warning(Format('%s: %d sale(s) lie outside the periods the file says it covers', [GuildName(AHistory.GuildId), Outside]));
end;

procedure TTraderWorker.LogStored(const AGuild: TGuildStatus; const AStored: TStoreResult; AEvents: Integer; AAddedKeys: TStrings);
var
  Key: string;
begin
  if Assigned(AAddedKeys) then
    for Key in AAddedKeys do
      FLog.Detail('  New sale: ' + Key);
  FLog.Detail(Format('  %d sale(s) in the file: %d new, %d already stored, %d hole(s) in the last %d days', [AGuild.InFile, AStored.Added,
    AStored.AlreadyKnown, AGuild.Holes, PRICE_DAYS]));
  if AStored.Added > 0 then
    FLog.Info(Format('%s: %.0n new sale(s), %d of them yours; %.0n stored', [AGuild.Name, AStored.Added + 0.0, AStored.Own, AGuild.Stored + 0.0]));
  if AStored.Completed > 0 then
    FLog.Info(Format('%s: %.0n stored sale(s) completed with seller, buyer and enchantment', [AGuild.Name, AStored.Completed + 0.0]));
  if AEvents > 0 then
    FLog.Info(Format('%s: %.0n new event(s) from the guild''s roster, bank and other lists stored', [AGuild.Name, AEvents + 0.0]));
  if AStored.MarkedOwn > 0 then
    FLog.Info(Format('%s: %d stored sale(s) recognized as yours', [AGuild.Name, AStored.MarkedOwn]));
end;

function TTraderWorker.ProcessFile(const AFileName: string; out AAdded: Integer): Boolean;
var
  History: THistoryFile;
  Stored: TStoreResult;
  AddedKeys: TStringList;
  Guild: TGuildStatus;
  Events: Integer;
begin
  AAdded := 0;
  FLog.Detail(Format('Reading %s (%.0n bytes)', [TPath.GetFileName(AFileName), StampOf(AFileName).Size + 0.0]));
  History := ReadHistoryFile(AFileName);
  if not Assigned(History) then
    Exit(False);

  AddedKeys := nil;
  try
    LogContents(History);
    if FLog.Verbose then
      AddedKeys := TStringList.Create;
    Stored := FData.StoreSales(History, FFacts, AddedKeys, FItemFacts);
    Events := FData.StoreEvents(History);
    AAdded := Stored.Added;
    if (Stored.Added > 0) or (Stored.MarkedOwn > 0) or (Stored.Completed > 0) or (Events > 0) then
      FSalesChanged := True;

    Guild := Default(TGuildStatus);
    Guild.GuildId := History.GuildId;
    Guild.Name := GuildName(History.GuildId);
    Guild.InFile := Length(History.Sales);
    Guild.Stored := FData.CountGuildSales(History.Server, History.GuildId);
    if Length(History.Sales) > 0 then
      Guild.NewestSale := UnixToDateTime(History.Sales[0].SaleTime, False);
    Guild.Holes := History.CountHoles(DateTimeToUnix(Now, False) - PRICE_DAYS * SECONDS_PER_DAY);
    Guild.LastRead := Now;
    FGuilds.AddOrSetValue(Guild.GuildId, Guild);

    LogStored(Guild, Stored, Events, AddedKeys);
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

procedure TTraderWorker.WarnUnreadable(const ASite, AProblem: string);
begin
  FLog.Warning('Could not read ' + ASite + '''s prices: ' + AProblem +
    '. Most likely their program is just writing them; the next check tries again.');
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
      if not IsFileProblem(E) then
        raise;
      WarnUnreadable('ESO-Hub', E.Message);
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
      if not IsFileProblem(E) then
        raise;
      WarnUnreadable('Tamriel Trade Centre', E.Message);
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
    Content.Market := BuildMarket(Prices, EsoHub, Ttc, FItemFacts, FData.SoldItemKeys, FData.WaitingItemKeys);
  finally
    Ttc.Free;
    EsoHub.Free;
  end;

  if FData.StoreItems(FItemFacts, Content.Market.Keys) > 0 then
  begin
    FLog.Info(Format('Item list: %.0n item(s), %.0n of them without a name', [FData.ItemCount + 0.0, Length(FData.WaitingItemKeys) + 0.0]));
    FSalesChanged := True;
    PublishSales;
  end; // if FData.StoreItems(FItemFacts, Content.Market.Keys) > 0 then

  if WritePriceFile(FLiveFolder, Content, Now) then
  begin
    FLog.Info(Format('Prices written: %.0n item(s); %.0n priced by ESO-Hub, %.0n by TTC, %.0n by your guilds (%.0n sale(s) of the last %d days, ' +
      '%d extreme one(s) left out). The game loads them at the next login or /reloadui.', [Length(Content.Market.Items) + 0.0,
      Content.Market.FromEsoHub + 0.0, Content.Market.FromTtc + 0.0, Content.Market.FromGuilds + 0.0, Sales + 0.0, PRICE_DAYS, Dropped]));
    if Content.Market.Open > 0 then
      FLog.Info(Format('%.0n question(s) about items without a name are open. The game will be asked %.0n of them at the next login or /reloadui.',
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
    FSalesChanged := True;
  end; // if LoadFacts(NewItems) then
  if NewItems > 0 then
    FSalesChanged := True;
  TotalAdded := 0;
  ReadCount := 0;
  Files := TDirectory.GetFiles(HistoryFolder(FLiveFolder), '*.dat');
  for FileName in Files do
  begin
    if Terminated then
      Exit;
    Stamp := StampOf(FileName);
    if (not AReadAll) and FStamps.TryGetValue(FileName, Before) and (Before = Stamp) then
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

  PublishSales; // before the prices, which can fail when a site's file cannot be read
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

procedure TTraderWorker.OpenFolderWatch;
begin
  if FFolderWatch <> INVALID_HANDLE_VALUE then
    Exit;
  FFolderWatch := FindFirstChangeNotification(PChar(HistoryFolder(FLiveFolder)), False,
    FILE_NOTIFY_CHANGE_LAST_WRITE or FILE_NOTIFY_CHANGE_SIZE or FILE_NOTIFY_CHANGE_FILE_NAME);
  if FFolderWatch <> INVALID_HANDLE_VALUE then
    FLog.Info('Watching ' + HistoryFolder(FLiveFolder));
end;

procedure TTraderWorker.CloseFolderWatch;
begin
  if FFolderWatch <> INVALID_HANDLE_VALUE then
    FindCloseChangeNotification(FFolderWatch);
  FFolderWatch := INVALID_HANDLE_VALUE;
end;

function TTraderWorker.WaitTime: Cardinal;
begin
  if FSiteRefresh.Active then
    Result := REFRESH_MS
  else if Assigned(FGameWatch) then
    Result := GAME_CHECK_MS
  else
    Result := RECHECK_MS;
end;

function TTraderWorker.WaitForWakeUp(ATimeout: Cardinal): TWakeUp;
var
  Handles: array [0 .. 2] of THandle;
  Count: Cardinal;
begin
  Handles[0] := FStopEvent.Handle;
  Handles[1] := FReadEvent.Handle;
  Handles[2] := FFolderWatch;
  Count := 2;
  if FFolderWatch <> INVALID_HANDLE_VALUE then
    Count := 3;
  case WaitForMultipleObjects(Count, @Handles, False, ATimeout) of
    WAIT_OBJECT_0:
      Result := wuStop;
    WAIT_OBJECT_0 + 1:
      Result := wuReadNow;
    WAIT_OBJECT_0 + 2:
      Result := wuFolderChanged;
    WAIT_FAILED:
      begin
        FLog.Warning('Waiting for changes failed: ' + SysErrorMessage(GetLastError));
        Result := wuFailed;
      end; // WAIT_FAILED
  else
    Result := wuTime;
  end; // case WaitForMultipleObjects(Count, @Handles, False, ATimeout) of
end;

function TTraderWorker.PrepareToRead(AWakeUp: TWakeUp; out AReadAll: Boolean): Boolean;
begin
  Result := True;
  AReadAll := False;
  case AWakeUp of
    wuReadNow:
      begin
        AReadAll := FReadAll;
        FReadAll := False;
        FLog.Info('Reading all files again');
      end; // wuReadNow
    wuFolderChanged:
      begin
        FLog.Detail('Windows reports a change in the history folder');
        Result := WaitOrStop(SETTLE_MS);
        if Result then
          FindNextChangeNotification(FFolderWatch);
      end; // wuFolderChanged
    wuFailed:
      begin
        CloseFolderWatch;
        Result := WaitOrStop(RETRY_MS);
      end; // wuFailed
  else
    FLog.Detail('Regular check');
  end; // case AWakeUp of
end;

procedure TTraderWorker.WatchLoop;
var
  Timeout: Cardinal;
  WakeUp: TWakeUp;
  ReadAll, SitesChanged: Boolean;
  LastProcess: UInt64;
begin
  LastProcess := GetTickCount64;
  try
    while not Terminated do
    begin
      OpenFolderWatch;
      Timeout := WaitTime;
      WakeUp := WaitForWakeUp(Timeout);
      if Terminated or (WakeUp = wuStop) then
        Break;
      // While a site's program is running, only its files are looked at every second; everything else keeps its pace.
      SitesChanged := FSiteRefresh.Active and (FSiteRefresh.Step or (not FSiteRefresh.Active));
      CheckGameStart;
      if (WakeUp = wuTime) and (Timeout < RECHECK_MS) and (not SitesChanged) and (GetTickCount64 - LastProcess < RECHECK_MS) then
        Continue;

      if not PrepareToRead(WakeUp, ReadAll) then
        Break;
      TryProcess(ReadAll);
      LastProcess := GetTickCount64;
    end; // while not Terminated do
  finally
    CloseFolderWatch;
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
      PublishSales; // at once, and also when the game's folder is not found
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
