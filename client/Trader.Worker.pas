unit Trader.Worker;

{
  Trader.Worker - the background thread that does all the work: waits for the game to save its history files, reads the changed ones, stores new
  sales, calculates prices and writes the price file.

  The game writes the files on loading screens and on /reloadui, and loads the price file at login and on /reloadui.
}

interface

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.SyncObjs, System.Generics.Collections, Trader.Log, Trader.HistoryFile, Trader.GameFiles,
  Trader.Prices, dmmain;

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
    FData: TDataModuleMain;
    procedure PublishStatus(ABusy: Boolean; const ASummary: string);
    function StampOf(const AFileName: string): TFileStamp;
    function WaitOrStop(AMilliseconds: Cardinal): Boolean;
    // Returns True when an account or a guild name was added, so that known sales have to be looked at again.
    function LoadFacts: Boolean;
    function GuildName(AGuildId: Int64): string;
    // Returns nil when the file could not be read; the reason is in the log and in the guild's status.
    function ReadHistoryFile(const AFileName: string): THistoryFile;
    function ProcessFile(const AFileName: string; out AAdded: Integer): Boolean;
    procedure UpdatePrices;
    procedure Process(AReadAll: Boolean);
    procedure WatchLoop;
  protected
    procedure Execute; override;
  public
    constructor Create(ALog: TTraderLog; const ALiveFolder, ADatabaseName: string);
    destructor Destroy; override;
    procedure ReadNow;
    procedure Stop;
    function Status: TWorkerStatus;
  end;

implementation

uses
  System.IOUtils, System.DateUtils, System.Types;

const
  SETTLE_MS = 2000; // the game writes several files one after the other
  RECHECK_MS = 60000; // look anyway, in case Windows did not report a change
  READ_ATTEMPTS = 5;
  RETRY_MS = 1000;
  SECONDS_PER_DAY = 24 * 60 * 60;

constructor TTraderWorker.Create(ALog: TTraderLog; const ALiveFolder, ADatabaseName: string);
begin
  FLog := ALog;
  FLiveFolder := ALiveFolder;
  FDatabaseName := ADatabaseName;
  FStopEvent := TEvent.Create(nil, True, False, '');
  FReadEvent := TEvent.Create(nil, False, False, '');
  FStatusLock := TCriticalSection.Create;
  FGuilds := TDictionary<Int64, TGuildStatus>.Create;
  FStamps := TDictionary<string, TFileStamp>.Create;
  FFacts := TAddonFacts.Create;
  FStatus.Summary := 'Starting';
  inherited Create(False);
end;

destructor TTraderWorker.Destroy;
begin
  Stop;
  WaitFor;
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

function TTraderWorker.LoadFacts: Boolean;
var
  FileName, AccountsBefore: string;
  Stamp: TFileStamp;
  I, NamesBefore: Integer;
begin
  Result := False;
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

    Stored := FData.StoreSales(History, FFacts, AddedKeys);
    AAdded := Stored.Added;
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

procedure TTraderWorker.UpdatePrices;
var
  Calculator: TPriceCalculator;
  Prices: TArray<TGuildPrice>;
  Price: TGuildPrice;
  Sales, Frequent, Dropped: Integer;
begin
  Calculator := TPriceCalculator.Create;
  try
    Sales := FData.CollectSales(DateTimeToUnix(Now, False) - PRICE_DAYS * SECONDS_PER_DAY, Calculator);
    Prices := Calculator.Calculate;
  finally
    Calculator.Free;
  end;

  Frequent := 0;
  Dropped := 0;
  for Price in Prices do
  begin
    if Price.Sales >= 5 then
      Inc(Frequent);
    Inc(Dropped, Price.Dropped);
    if FLog.Verbose then
      FLog.Detail(Format('  Price %s: %.2f from %d sale(s), median %.2f, %d extreme(s) left out', [Price.ItemKey, Price.Price, Price.Sales,
        Price.Median, Price.Dropped]));
  end; // for Price in Prices do

  if WritePriceFile(FLiveFolder, Prices, Now) then
    FLog.Info(Format('Prices written: %.0n item(s) from %.0n sale(s) of the last %d days, %.0n item(s) with 5 or more sales, ' +
      '%d extreme sale(s) left out. The game loads them at the next login or /reloadui.',
      [Length(Prices) + 0.0, Sales + 0.0, PRICE_DAYS, Frequent + 0.0, Dropped]))
  else
    FLog.Detail(Format('Prices unchanged: %d item(s) from %d sale(s)', [Length(Prices), Sales]));
end;

procedure TTraderWorker.Process(AReadAll: Boolean);
var
  FileName: string;
  Files: TStringDynArray;
  Stamp, Before: TFileStamp;
  Added, TotalAdded, ReadCount: Integer;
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
  if LoadFacts then
    AReadAll := True;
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

  if ReadCount > 0 then
    UpdatePrices;
  FLog.Detail(Format('Done in %d ms: %d of %d file(s) read, %d new sale(s)', [GetTickCount64 - Started, ReadCount, Length(Files), TotalAdded]));
  PublishStatus(False, Format('Last checked %s', [TimeToStr(Now)]));
end;

procedure TTraderWorker.WatchLoop;
var
  Change: THandle;
  Handles: array [0 .. 2] of THandle;
  Count, Signal: Cardinal;
  ReadAll: Boolean;
begin
  Change := INVALID_HANDLE_VALUE;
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
      Signal := WaitForMultipleObjects(Count, @Handles, False, RECHECK_MS);
      if Terminated or (Signal = WAIT_OBJECT_0) then
        Break;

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

      try
        Process(ReadAll);
      except
        on E: Exception do
        begin
          FLog.Error(E.ClassName + ': ' + E.Message);
          PublishStatus(False, 'Error; see the log');
        end; // on E: Exception do
      end;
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
      try
        Process(True);
      except
        on E: Exception do
        begin
          FLog.Error(E.ClassName + ': ' + E.Message);
          PublishStatus(False, 'Error; see the log');
        end; // on E: Exception do
      end;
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
