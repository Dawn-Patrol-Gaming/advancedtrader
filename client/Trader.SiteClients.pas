unit Trader.SiteClients;

{
  Trader.SiteClients - starts the programs of ESO-Hub and Tamriel Trade Centre when their prices are old or when the game starts, waits for the new
  files and closes the programs again.

  Only what was started here is ever closed. Each program runs in a job object of its own, which also holds everything the program starts: ESO-Hub's
  .exe only starts its javaw.exe and ends, and TTC's program can replace itself through its AutoUpdate.exe.

  NOTE: the times of the sites' files are no use for telling their age; both sites deliver them hours off. The age comes from the date in the data.
}

interface

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.Generics.Collections, Trader.Log;

const
  MAX_PRICE_AGE_HOURS = 20;

type
  // stGameStart: once each time the game is started, however old the prices are.
  TSiteTrigger = (stOldPrices, stGameStart);
  TSiteTriggers = set of TSiteTrigger;

  // Notices that the game has been started.
  TGameWatch = class
  private
    FProcessId: Cardinal; // of the running game; 0 when it is not running
  public
    class var GameFileName: string;
    class constructor Create;
    // A game that is running already does not count as started.
    constructor Create;
    // True once for each start of the game. To be called every few seconds.
    function HasStarted: Boolean;
  end;

  TSiteClient = record
    Site: string;
    FileName: string;
    Parameters: string;
    PriceFolder: string; // the program is done when the .lua files in here have changed
    function Installed: Boolean;
    // Any program running from the same folder, whoever started it.
    function IsRunning: Boolean;
    function FileStamps: string;
  end;

  TSiteClientTimes = record
    LeastRunMs: Cardinal; // TTC's program also uploads the user's listings; closing it at the first new file would cut that short
    SettleMs: Cardinal; // the files have to stay unchanged this long
    MostRunMs: Cardinal;
    MostSelfUpdateMs: Cardinal;
    RetryMs: Cardinal; // both sites publish about once a day, so there can be nothing new yet
  end;

  TRunningClient = class
  private
    FJob: THandle;
    FStarted: UInt64;
    FChanged: UInt64;
    FStampsAtStart: string;
    FStamps: string;
    FStampsHandedOver: string;
    function ProcessIds: TArray<Cardinal>;
  public
    constructor Create(const AClient: TSiteClient);
    destructor Destroy; override;
    procedure LookAtFiles(const AClient: TSiteClient);
    function HasEnded: Boolean;
    function HasNewFiles: Boolean;
    // True once for each set of new files.
    function HandOverFiles: Boolean;
    function IsUpdatingItself: Boolean;
    procedure Quit;
    property Started: UInt64 read FStarted;
    property Changed: UInt64 read FChanged;
  end;

  TSiteRefresh = class
  private type
    TSiteState = record
      Client: TSiteClient;
      Running: TRunningClient; // nil when not started by us
      Attempted: Boolean;
      LastAttempt: UInt64;
      ToldRunning: Boolean; // that somebody else's is running; once is enough in the log
      ForOldPrices: Boolean; // what it was started for, else for the start of the game
    end;
  private
    FLog: TTraderLog;
    FSites: TArray<TSiteState>;
    procedure StartSite(var ASite: TSiteState; const AReason: string);
    function StepSite(var ASite: TSiteState): Boolean;
  public
    class var Times: TSiteClientTimes;
    class constructor Create;
    constructor Create(ALog: TTraderLog; const AClients: TArray<TSiteClient>);
    // Closes what is still running.
    destructor Destroy; override;
    // AUpdated: unix time of the prices at hand, 0 when there are none.
    procedure StartIfOld(const ASite: string; AUpdated: Int64);
    procedure StartForGame;
    // To be called about every second while Active. Returns True when there are new files to read. That is long before the program is closed: the
    // user may be logging in right now, and the game reads the price file only then.
    function Step: Boolean;
    function Active: Boolean;
    function ActiveSites: string;
  end;

const
  SITE_ESO_HUB = 'ESO-Hub';
  SITE_TTC = 'Tamriel Trade Centre';

function EsoHubClient(const ALiveFolder: string): TSiteClient;
function TtcClient(const ALiveFolder: string): TSiteClient;

implementation

uses
  Winapi.TlHelp32, System.IOUtils, System.DateUtils, System.Win.Registry, Trader.GameFiles;

{$WARN SYMBOL_PLATFORM OFF} // Windows only

const
  PROCESS_QUERY_LIMITED_INFORMATION = $1000; // missing in Winapi.Windows
  JOB_PROCESS_ID_LIST = 3; // JobObjectBasicProcessIdList
  MAX_JOB_PROCESSES = 64;
  SECONDS_PER_HOUR = 60 * 60;

type
  TJobProcessIdList = record
    Assigned: DWORD;
    InList: DWORD;
    Ids: array [0 .. MAX_JOB_PROCESSES - 1] of NativeUInt;
  end;

function QueryFullProcessImageName(AProcess: THandle; AFlags: DWORD; AFileName: PChar; var ASize: DWORD): BOOL; stdcall;
  external kernel32 name 'QueryFullProcessImageNameW';

// Empty when the process has ended or belongs to someone else.
function ProcessFileName(AProcessId: Cardinal): string;
var
  Process: THandle;
  Buffer: array [0 .. 1023] of Char;
  Size: DWORD;
begin
  Result := '';
  Process := OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, False, AProcessId);
  if Process = 0 then
    Exit;
  try
    Size := Length(Buffer);
    if QueryFullProcessImageName(Process, 0, Buffer, Size) then
      SetString(Result, Buffer, Size);
  finally
    CloseHandle(Process);
  end;
end;

// Returns 0 when no program with this file name is running.
function FindProcess(const AFileName: string): Cardinal;
var
  Snapshot: THandle;
  Entry: TProcessEntry32;
  Found: Boolean;
begin
  Result := 0;
  Snapshot := CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if Snapshot = INVALID_HANDLE_VALUE then
    Exit;
  try
    Entry.dwSize := SizeOf(Entry);
    Found := Process32First(Snapshot, Entry);
    while Found and (Result = 0) do
    begin
      if SameText(Entry.szExeFile, AFileName) then
        Result := Entry.th32ProcessID;
      Found := Process32Next(Snapshot, Entry);
    end; // while Found and (Result = 0) do
  finally
    CloseHandle(Snapshot);
  end;
end;

{ TGameWatch }

class constructor TGameWatch.Create;
begin
  GameFileName := 'eso64.exe'; // the game itself, not its launcher
end;

constructor TGameWatch.Create;
begin
  inherited Create;
  FProcessId := FindProcess(GameFileName);
end;

function TGameWatch.HasStarted: Boolean;
var
  ProcessId: Cardinal;
begin
  ProcessId := FindProcess(GameFileName);
  // Another number means that the game was closed and started again since the last look.
  Result := (ProcessId <> 0) and (ProcessId <> FProcessId);
  FProcessId := ProcessId;
end;

{ TSiteClient }

function TSiteClient.Installed: Boolean;
begin
  Result := (FileName <> '') and TFile.Exists(FileName);
end;

function TSiteClient.IsRunning: Boolean;
var
  Snapshot: THandle;
  Entry: TProcessEntry32;
  Folder: string;
  Found: Boolean;
begin
  Result := False;
  Folder := IncludeTrailingPathDelimiter(TPath.GetDirectoryName(FileName));
  Snapshot := CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if Snapshot = INVALID_HANDLE_VALUE then
    Exit;
  try
    Entry.dwSize := SizeOf(Entry);
    Found := Process32First(Snapshot, Entry);
    while Found and (not Result) do
    begin
      Result := ProcessFileName(Entry.th32ProcessID).StartsWith(Folder, True);
      Found := Process32Next(Snapshot, Entry);
    end; // while Found and (not Result) do
  finally
    CloseHandle(Snapshot);
  end;
end;

function TSiteClient.FileStamps: string;
var
  Search: TSearchRec;
begin
  Result := '';
  if FindFirst(TPath.Combine(PriceFolder, '*.lua'), faAnyFile, Search) <> 0 then
    Exit;
  try
    repeat
      // The creation time also tells about a file that was replaced by one with the same time and size.
      Result := Result + Format('%s;%d;%d;%d|', [Search.Name, Search.Size, Int64(Search.FindData.ftLastWriteTime),
        Int64(Search.FindData.ftCreationTime)]);
    until FindNext(Search) <> 0;
  finally
    System.SysUtils.FindClose(Search);
  end;
end;

{ TRunningClient }

constructor TRunningClient.Create(const AClient: TSiteClient);
var
  Startup: TStartupInfo;
  Process: TProcessInformation;
  CommandLine: string;
begin
  inherited Create;
  FStampsAtStart := AClient.FileStamps;
  FStamps := FStampsAtStart;
  FStampsHandedOver := FStampsAtStart;
  FStarted := GetTickCount64;
  FJob := CreateJobObject(nil, nil);
  if FJob = 0 then
    RaiseLastOSError;

  Startup := Default(TStartupInfo);
  Startup.cb := SizeOf(Startup);
  Startup.dwFlags := STARTF_USESHOWWINDOW;
  Startup.wShowWindow := SW_SHOWMINNOACTIVE; // must not take the keyboard away from the game
  CommandLine := Trim('"' + AClient.FileName + '" ' + AClient.Parameters);
  UniqueString(CommandLine); // CreateProcess writes into it
  // Suspended, so that nothing can be started before the job holds the program.
  if not CreateProcess(PChar(AClient.FileName), PChar(CommandLine), nil, nil, False, CREATE_SUSPENDED or CREATE_NO_WINDOW, nil,
    PChar(TPath.GetDirectoryName(AClient.FileName)), Startup, Process) then
    RaiseLastOSError;
  try
    if not AssignProcessToJobObject(FJob, Process.hProcess) then
    begin
      TerminateProcess(Process.hProcess, 1);
      RaiseLastOSError;
    end; // if not AssignProcessToJobObject(FJob, Process.hProcess) then
    ResumeThread(Process.hThread);
  finally
    CloseHandle(Process.hThread);
    CloseHandle(Process.hProcess);
  end;
end;

destructor TRunningClient.Destroy;
begin
  if FJob <> 0 then
    CloseHandle(FJob);
  inherited Destroy;
end;

function TRunningClient.ProcessIds: TArray<Cardinal>;
var
  List: TJobProcessIdList;
  I: Integer;
begin
  List := Default(TJobProcessIdList);
  if not QueryInformationJobObject(FJob, TJobObjectInfoClass(JOB_PROCESS_ID_LIST), @List, SizeOf(List), nil) then
    RaiseLastOSError;
  SetLength(Result, List.InList);
  for I := 0 to High(Result) do
    Result[I] := List.Ids[I];
end;

function TRunningClient.HasEnded: Boolean;
begin
  Result := Length(ProcessIds) = 0;
end;

function TRunningClient.IsUpdatingItself: Boolean;
var
  ProcessId: Cardinal;
begin
  Result := False;
  for ProcessId in ProcessIds do
    if TPath.GetFileName(ProcessFileName(ProcessId)).StartsWith('AutoUpdate', True) then
      Exit(True);
end;

procedure TRunningClient.LookAtFiles(const AClient: TSiteClient);
var
  Stamps: string;
begin
  Stamps := AClient.FileStamps;
  if Stamps = FStamps then
    Exit;
  FStamps := Stamps;
  FChanged := GetTickCount64;
end;

function TRunningClient.HasNewFiles: Boolean;
begin
  Result := FStamps <> FStampsAtStart;
end;

function TRunningClient.HandOverFiles: Boolean;
begin
  Result := FStamps <> FStampsHandedOver;
  FStampsHandedOver := FStamps;
end;

// Ends everything in the job at once. It is only called when the price files have been unchanged for a while, or when the time is up.
procedure TRunningClient.Quit;
begin
  TerminateJobObject(FJob, 0);
end;

{ TSiteRefresh }

class constructor TSiteRefresh.Create;
begin
  Times.LeastRunMs := 60 * 1000;
  Times.SettleMs := 5 * 1000;
  Times.MostRunMs := 5 * 60 * 1000;
  Times.MostSelfUpdateMs := 15 * 60 * 1000;
  Times.RetryMs := 2 * 60 * 60 * 1000;
end;

constructor TSiteRefresh.Create(ALog: TTraderLog; const AClients: TArray<TSiteClient>);
var
  I: Integer;
begin
  inherited Create;
  FLog := ALog;
  SetLength(FSites, Length(AClients));
  for I := 0 to High(AClients) do
    FSites[I].Client := AClients[I];
end;

destructor TSiteRefresh.Destroy;
var
  I: Integer;
begin
  for I := 0 to High(FSites) do
    if Assigned(FSites[I].Running) then
    begin
      if not FSites[I].Running.IsUpdatingItself then
        FSites[I].Running.Quit;
      FSites[I].Running.Free;
    end; // if Assigned(FSites[I].Running) then
  inherited Destroy;
end;

procedure TSiteRefresh.StartSite(var ASite: TSiteState; const AReason: string);
begin
  ASite.ToldRunning := False;
  ASite.Attempted := True;
  ASite.LastAttempt := GetTickCount64;
  FLog.Info(AReason);
  FLog.Detail('  ' + ASite.Client.FileName + ' ' + ASite.Client.Parameters);
  try
    ASite.Running := TRunningClient.Create(ASite.Client);
  except
    on E: EOSError do
      FLog.Warning(ASite.Client.FileName + ' could not be started: ' + E.Message);
  end;
end;

procedure TSiteRefresh.StartForGame;
var
  I: Integer;
begin
  for I := 0 to High(FSites) do
  begin
    if Assigned(FSites[I].Running) or (not FSites[I].Client.Installed) then
      Continue;
    if FSites[I].Client.IsRunning then
    begin
      FLog.Info('The game has started. ' + FSites[I].Client.Site + '''s program is already running and is left alone.');
      Continue;
    end; // if FSites[I].Client.IsRunning then
    FSites[I].ForOldPrices := False;
    StartSite(FSites[I], 'The game has started; starting the program of ' + FSites[I].Client.Site);
  end; // for I := 0 to High(FSites) do
end;

procedure TSiteRefresh.StartIfOld(const ASite: string; AUpdated: Int64);
var
  I: Integer;
  AgeHours: Int64;
  Age: string;
begin
  AgeHours := (DateTimeToUnix(Now, False) - AUpdated) div SECONDS_PER_HOUR;
  if AgeHours < MAX_PRICE_AGE_HOURS then
    Exit;
  Age := Format('%s''s prices are %d hours old', [ASite, AgeHours]);
  if AUpdated = 0 then
    Age := 'There are no prices of ' + ASite;

  for I := 0 to High(FSites) do
  begin
    if (FSites[I].Client.Site <> ASite) or Assigned(FSites[I].Running) or (not FSites[I].Client.Installed) then
      Continue;
    if FSites[I].Attempted and (GetTickCount64 - FSites[I].LastAttempt < Times.RetryMs) then
      Continue;
    if FSites[I].Client.IsRunning then
    begin
      if not FSites[I].ToldRunning then
        FLog.Info(Age + ', but its program is already running. It is left alone.');
      FSites[I].ToldRunning := True;
      Continue;
    end; // if FSites[I].Client.IsRunning then

    FSites[I].ForOldPrices := True;
    StartSite(FSites[I], Age + '; starting its program to update them');
  end; // for I := 0 to High(FSites) do
end;

function TSiteRefresh.StepSite(var ASite: TSiteState): Boolean;
var
  Ran: UInt64;
  Settled: Boolean;
  Outcome: string;
begin
  ASite.Running.LookAtFiles(ASite.Client);
  Ran := GetTickCount64 - ASite.Running.Started;
  Settled := ASite.Running.HasNewFiles and (GetTickCount64 - ASite.Running.Changed >= Times.SettleMs);
  Result := Settled and ASite.Running.HandOverFiles;
  if Result then
    FLog.Info(Format('%s''s program has brought new prices after %d seconds', [ASite.Client.Site, Ran div 1000]));

  if ASite.Running.HasEnded then
    Outcome := 'it has ended by itself'
  else if ASite.Running.IsUpdatingItself then
  begin
    if Ran < Times.MostSelfUpdateMs then
      Exit;
    // Closing it now could leave a half-replaced program behind.
    Outcome := 'it is still updating itself and is left running';
  end // else if ASite.Running.IsUpdatingItself then
  else if (Ran >= Times.MostRunMs) or (Settled and (Ran >= Times.LeastRunMs)) then
  begin
    ASite.Running.Quit;
    Outcome := 'it has been closed';
  end // else if (Ran >= Times.MostRunMs) or ...
  else
    Exit;

  if ASite.Running.HandOverFiles then
    Result := True;
  if ASite.Running.HasNewFiles then
    FLog.Info(Format('%s''s program is done; %s after %d seconds', [ASite.Client.Site, Outcome, Ran div 1000]))
  else
  begin
    Outcome := Format('%s''s program had nothing new; %s after %d seconds.', [ASite.Client.Site, Outcome, Ran div 1000]);
    if ASite.ForOldPrices then
      Outcome := Outcome + Format(' The next try is in %d minutes at the earliest.', [Times.RetryMs div 60000]);
    FLog.Info(Outcome);
  end; // else
  FreeAndNil(ASite.Running);
end;

function TSiteRefresh.Step: Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 0 to High(FSites) do
    if Assigned(FSites[I].Running) and StepSite(FSites[I]) then
      Result := True;
end;

function TSiteRefresh.Active: Boolean;
begin
  Result := ActiveSites <> '';
end;

function TSiteRefresh.ActiveSites: string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to High(FSites) do
    if Assigned(FSites[I].Running) then
    begin
      if Result <> '' then
        Result := Result + ' and ';
      Result := Result + FSites[I].Client.Site;
    end; // if Assigned(FSites[I].Running) then
end;

function EsoHubInstallFolder: string;
const
  UNINSTALL_KEY = 'Software\Microsoft\Windows\CurrentVersion\Uninstall';
  ROOTS: array [0 .. 1] of HKEY = (HKEY_LOCAL_MACHINE, HKEY_CURRENT_USER);
var
  Root: HKEY;
  Reg: TRegistry;
  Names: TStringList;
  Name: string;
begin
  Result := TPath.Combine(GetEnvironmentVariable('ProgramFiles(x86)'), 'ESO-Hub-Client');
  Names := TStringList.Create;
  try
    for Root in ROOTS do
    begin
      Reg := TRegistry.Create(KEY_READ or KEY_WOW64_32KEY);
      try
        Reg.RootKey := Root;
        Names.Clear;
        if Reg.OpenKeyReadOnly(UNINSTALL_KEY) then
          Reg.GetKeyNames(Names);
        Reg.CloseKey;
        for Name in Names do
        begin
          if Reg.OpenKeyReadOnly(UNINSTALL_KEY + '\' + Name) and Reg.ValueExists('DisplayName') and Reg.ValueExists('InstallLocation') and
            Reg.ReadString('DisplayName').StartsWith('ESO-Hub Client', True) then
            Exit(Reg.ReadString('InstallLocation'));
          Reg.CloseKey;
        end; // for Name in Names do
      finally
        Reg.Free;
      end;
    end; // for Root in ROOTS do
  finally
    Names.Free;
  end;
end;

function EsoHubClient(const ALiveFolder: string): TSiteClient;
begin
  Result.Site := SITE_ESO_HUB;
  Result.FileName := TPath.Combine(EsoHubInstallFolder, 'eso_hub_client.exe');
  Result.Parameters := '-minimized';
  Result.PriceFolder := TPath.Combine(AddOnsFolder(ALiveFolder), 'LibEsoHubPrices');
end;

function TtcClient(const ALiveFolder: string): TSiteClient;
begin
  Result.Site := SITE_TTC;
  Result.PriceFolder := TPath.Combine(AddOnsFolder(ALiveFolder), 'TamrielTradeCentre');
  Result.FileName := TPath.Combine(Result.PriceFolder, 'Client\Client.exe');
  Result.Parameters := 'Silent';
end;

end.
