unit frmmain;

{
  frmmain - tray icon, log, sales, item list, guild overview and options. All work is done by the worker thread (Trader.Worker); a timer takes over
  its messages and its status. The Sales and Items pages read the database themselves (dmsales).
}

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes, Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls, Vcl.ComCtrls,
  Vcl.ExtCtrls, Vcl.Menus, Vcl.Grids, Vcl.DBGrids, Data.DB, options_comp, Trader.Log, Trader.Worker, Trader.SiteClients, dmsales;

type
  TFormMain = class(TForm)
    PageControl: TPageControl;
    TabSheetLog: TTabSheet;
    TabSheetSales: TTabSheet;
    TabSheetItems: TTabSheet;
    TabSheetGuilds: TTabSheet;
    TabSheetOptions: TTabSheet;
    MemoLog: TMemo;
    PanelLog: TPanel;
    ButtonReadNow: TButton;
    ButtonClearLog: TButton;
    ButtonOpenLogFolder: TButton;
    PanelSalesFilter: TPanel;
    ComboBoxPeriod: TComboBox;
    ComboBoxGuild: TComboBox;
    CheckBoxOnlyOwn: TCheckBox;
    EditSearch: TEdit;
    ButtonExport: TButton;
    DBGridSales: TDBGrid;
    DataSourceSales: TDataSource;
    PanelSalesTotal: TPanel;
    PanelItemsFilter: TPanel;
    EditItemSearch: TEdit;
    CheckBoxOnlyUnnamed: TCheckBox;
    DBGridItems: TDBGrid;
    DataSourceItems: TDataSource;
    PanelItemsTotal: TPanel;
    ListViewGuilds: TListView;
    CheckBoxVerbose: TCheckBox;
    CheckBoxLogToFile: TCheckBox;
    CheckBoxStartWithWindows: TCheckBox;
    CheckBoxCloseToTray: TCheckBox;
    CheckBoxUpdateSites: TCheckBox;
    CheckBoxUpdateSitesAtGameStart: TCheckBox;
    LabelEsoFolder: TLabel;
    EditEsoFolder: TEdit;
    ButtonBrowse: TButton;
    LabelEsoFolderHint: TLabel;
    ButtonSave: TButton;
    StatusBar: TStatusBar;
    TrayIcon: TTrayIcon;
    PopupMenuTray: TPopupMenu;
    MenuItemShow: TMenuItem;
    MenuItemReadNow: TMenuItem;
    N1: TMenuItem;
    MenuItemExit: TMenuItem;
    TimerRefresh: TTimer;
    Options: TOptionObject;
    FileOpenDialogFolder: TFileOpenDialog;
    FileSaveDialogExport: TFileSaveDialog;
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
    procedure TimerRefreshTimer(Sender: TObject);
    procedure MenuItemShowClick(Sender: TObject);
    procedure MenuItemReadNowClick(Sender: TObject);
    procedure MenuItemExitClick(Sender: TObject);
    procedure ButtonClearLogClick(Sender: TObject);
    procedure ButtonOpenLogFolderClick(Sender: TObject);
    procedure ButtonBrowseClick(Sender: TObject);
    procedure ButtonSaveClick(Sender: TObject);
    procedure CheckBoxVerboseClick(Sender: TObject);
    procedure SalesFilterChange(Sender: TObject);
    procedure ButtonExportClick(Sender: TObject);
    procedure TabSheetSalesResize(Sender: TObject);
    procedure DBGridSalesTitleClick(Column: TColumn);
    procedure DBGridSalesDrawColumnCell(Sender: TObject; const Rect: TRect; DataCol: Integer; Column: TColumn; State: TGridDrawState);
    procedure ItemsFilterChange(Sender: TObject);
    procedure TabSheetItemsResize(Sender: TObject);
    procedure DBGridItemsTitleClick(Column: TColumn);
    procedure FormShow(Sender: TObject);
  private
    FLog: TTraderLog;
    FWorker: TTraderWorker;
    FExiting: Boolean;
    FLogFileFailed: Boolean;
    FShownGuilds: string;
    FSalesData: TDataModuleSales;
    FSalesVersion: Integer; // of the sales shown
    FSortField: string;
    FSortDescending: Boolean;
    FItemsVersion: Integer; // of the items shown
    FItemSortField: string;
    FItemSortDescending: Boolean;
    procedure LoadOptions;
    function SiteTriggers: TSiteTriggers;
    procedure StartWorker;
    procedure StopWorker;
    function LiveFolder: string;
    procedure ShowLines(const ALines: TArray<string>);
    procedure WriteLogFile(const ALines: TArray<string>);
    procedure ShowStatus;
    procedure TakeSales;
    procedure FillSaleGuilds;
    procedure ShowSales;
    procedure TakeItems;
    procedure ShowItems;
  protected
    procedure WndProc(var Message: TMessage); override;
  public
    procedure ShowWindowNow;
    // Has to be called before the form is destroyed. While a form is being destroyed, the VCL holds a lock that the worker needs to free its data
    // module; waiting for the worker in OnDestroy never ends.
    procedure Shutdown;
  end;

var
  FormMain: TFormMain;
  ShowMessageId: Cardinal; // sent by a second start of the program, so that the running one shows itself

const
  TRAY_PARAMETER = '/tray'; // start without showing the window; used when Windows starts the program

function DataFolder: string;
function LogFolder: string;

implementation

uses
  System.Math, System.StrUtils, System.IOUtils, System.UITypes, System.Win.Registry, Common.App, Common.Grids, Common.Options, Common.Shell,
  Trader.GameFiles, Trader.GuildSales;

{$R *.dfm}

const
{$IFDEF DEBUG}
  APP_OPTIONS_KEY = 'Software\RandomDesigns\AdvancedTraderClient\Debug';
  APP_FOLDER = 'AdvancedTrader Client (Debug)';
{$ELSE}
  APP_OPTIONS_KEY = 'Software\RandomDesigns\AdvancedTraderClient\Release';
  APP_FOLDER = 'AdvancedTrader Client';
{$ENDIF}
  APP_RUN_NAME = 'AdvancedTrader Client';
  MAX_LOG_LINES = 20000;
  KEEP_LOG_LINES = 15000;
  KEEP_LOG_FILES_DAYS = 14;

  // NOTE: not Common.Shell.SetWindowsStartup, which cannot pass a parameter. Without /tray the window would open at every logon.
procedure SetAutoStart(AEnabled: Boolean);
var
  Reg: TRegistry;
begin
  Reg := TRegistry.Create;
  try
    Reg.RootKey := HKEY_CURRENT_USER;
    if Reg.OpenKey('Software\Microsoft\Windows\CurrentVersion\Run', True) then
      if AEnabled then
        Reg.WriteString(APP_RUN_NAME, '"' + Application.ExeName + '" ' + TRAY_PARAMETER)
      else if Reg.ValueExists(APP_RUN_NAME) then
        Reg.DeleteValue(APP_RUN_NAME);
  finally
    Reg.Free;
  end;
end;

function DataFolder: string;
begin
  // Local, never the roaming profile or a synchronized folder: SQLite files break when something copies them while they are open.
  Result := TPath.Combine(TPath.GetCachePath, APP_FOLDER);
end;

function DatabaseFile: string;
begin
  Result := TPath.Combine(DataFolder, 'sales.db');
end;

function LogFolder: string;
begin
  Result := TPath.Combine(DataFolder, 'logs');
end;

procedure TFormMain.WndProc(var Message: TMessage);
begin
  if (ShowMessageId <> 0) and (Message.Msg = ShowMessageId) then
  begin
    ShowWindowNow;
    Exit;
  end; // if (ShowMessageId <> 0) and (Message.Msg = ShowMessageId) then

  case Message.Msg of
    WM_QUERYENDSESSION:
      begin
        FExiting := True;
        Message.Result := 1;
        Exit;
      end; // WM_QUERYENDSESSION
    WM_ENDSESSION:
      begin
        FExiting := Message.WParam <> 0;
        if FExiting then
          Shutdown; // Windows may end the process as soon as this message is answered
      end; // WM_ENDSESSION
  end; // case Message.Msg of
  inherited WndProc(Message);
end;

procedure TFormMain.LoadOptions;
begin
  Options.RegistryKey := APP_OPTIONS_KEY;
  Options.UseRegistry := True;
  Options.OverwriteRegistry := True;
  Options.SuppressError := True;
  InitializeApp(Options, EmptyStr, APP_OPTIONS_KEY);
  Options.LoadFromRegistry;

  if not Options.OptionExists('CloseToTray') then // first start
  begin
    Options.OptionByName('CloseToTray').AsBoolean := True;
    Options.OptionByName('LogToFile').AsBoolean := True;
    Options.OptionByName('Verbose').AsBoolean := False;
    Options.OptionByName('StartWithWindows').AsBoolean := False;
    Options.OptionByName('EsoFolder').AsString := EmptyStr;
    Options.SaveToRegistry;
  end; // if not Options.OptionExists('CloseToTray') then
  if not Options.OptionExists('UpdateSites') then // added later
  begin
    Options.OptionByName('UpdateSites').AsBoolean := True;
    Options.SaveToRegistry;
  end; // if not Options.OptionExists('UpdateSites') then
  if not Options.OptionExists('UpdateSitesAtGameStart') then // added later
  begin
    Options.OptionByName('UpdateSitesAtGameStart').AsBoolean := True;
    Options.SaveToRegistry;
  end; // if not Options.OptionExists('UpdateSitesAtGameStart') then
  DisplayOptions(TabSheetOptions, Options);
end;

function TFormMain.LiveFolder: string;
begin
  Result := Trim(Options.OptionByName('EsoFolder').AsString);
  if Result = EmptyStr then
    Result := DefaultLiveFolder;
end;

function TFormMain.SiteTriggers: TSiteTriggers;
begin
  Result := [];
  if Options.OptionByName('UpdateSites').AsBoolean then
    Include(Result, stOldPrices);
  if Options.OptionByName('UpdateSitesAtGameStart').AsBoolean then
    Include(Result, stGameStart);
end;

procedure TFormMain.StartWorker;
begin
  FSalesVersion := 0;
  FItemsVersion := 0;
  FWorker := TTraderWorker.Create(FLog, LiveFolder, DatabaseFile, [EsoHubClient(LiveFolder), TtcClient(LiveFolder)],
    SiteTriggers);
end;

procedure TFormMain.StopWorker;
begin
  FreeAndNil(FWorker);
end;

procedure TFormMain.FormCreate(Sender: TObject);
begin
  FLog := TTraderLog.Create;
  LoadOptions;
  FLog.Verbose := Options.OptionByName('Verbose').AsBoolean;
  LabelEsoFolderHint.Caption := 'Leave empty for ' + DefaultLiveFolder;
  FSalesData := TDataModuleSales.Create(Self);
  DataSourceSales.DataSet := FSalesData.UniQuerySales;
  DataSourceItems.DataSet := FSalesData.UniQueryItems;
  FSortField := 'sold_at';
  FSortDescending := True;
  FItemSortField := 'sales';
  FItemSortDescending := True;
  TrayIcon.Icon := Application.Icon;
  TrayIcon.Visible := True;
  FLog.Info('AdvancedTrader client started');
  if FLog.Verbose then
    FLog.Detail('Verbose log is on');
  StartWorker;
  TimerRefresh.Enabled := True;
end;

procedure TFormMain.Shutdown;
begin
  TimerRefresh.Enabled := False;
  if not Assigned(FWorker) then
    Exit;
  StopWorker;
  FLog.Info('AdvancedTrader client closed');
  WriteLogFile(FLog.TakeLines);
end;

procedure TFormMain.FormDestroy(Sender: TObject);
begin
  FreeAndNil(FLog);
end;

procedure TFormMain.FormShow(Sender: TObject);
begin
  PageControl.ActivePageIndex := 0;
end;

procedure TFormMain.FormCloseQuery(Sender: TObject; var CanClose: Boolean);
begin
  CanClose := FExiting or (not Options.OptionByName('CloseToTray').AsBoolean);
  if not CanClose then
    Hide;
end;

procedure TFormMain.ShowWindowNow;
begin
  Show;
  if WindowState = wsMinimized then
    WindowState := wsNormal;
  Application.Restore;
  Application.BringToFront;
  SetForegroundWindow(Handle);
end;

procedure TFormMain.MenuItemShowClick(Sender: TObject);
begin
  ShowWindowNow;
end;

procedure TFormMain.MenuItemReadNowClick(Sender: TObject);
begin
  if Assigned(FWorker) then
    FWorker.ReadNow;
end;

procedure TFormMain.MenuItemExitClick(Sender: TObject);
begin
  FExiting := True;
  Close;
  // The main form was never shown when the program went straight to the tray; Close alone would only hide it then.
  Application.Terminate;
end;

procedure TFormMain.TimerRefreshTimer(Sender: TObject);
var
  Lines: TArray<string>;
begin
  Lines := FLog.TakeLines;
  if Length(Lines) > 0 then
  begin
    ShowLines(Lines);
    WriteLogFile(Lines);
  end; // if Length(Lines) > 0 then
  ShowStatus;
  TakeSales;
  TakeItems;
end;

procedure TFormMain.ShowLines(const ALines: TArray<string>);
var
  Kept: TStringList;
  I, First: Integer;
begin
  if MemoLog.Lines.Count + Length(ALines) > MAX_LOG_LINES then
  begin
    // Deleting lines one by one from a memo this long takes seconds; build the shortened text instead.
    Kept := TStringList.Create;
    try
      Kept.Assign(MemoLog.Lines);
      Kept.AddStrings(ALines);
      First := Kept.Count - KEEP_LOG_LINES;
      for I := 0 to KEEP_LOG_LINES - 1 do
        Kept.Exchange(I, First + I);
      while Kept.Count > KEEP_LOG_LINES do
        Kept.Delete(Kept.Count - 1);
      MemoLog.Text := Kept.Text;
    finally
      Kept.Free;
    end;
  end // if MemoLog.Lines.Count + Length(ALines) > MAX_LOG_LINES then
  else
  begin
    MemoLog.SelStart := MemoLog.GetTextLen;
    MemoLog.SelText := string.Join(sLineBreak, ALines) + sLineBreak;
  end;
  MemoLog.SelStart := MemoLog.GetTextLen;
  SendMessage(MemoLog.Handle, EM_SCROLLCARET, 0, 0);
end;

procedure TFormMain.WriteLogFile(const ALines: TArray<string>);
var
  FileName, OldFile: string;
begin
  if (Length(ALines) = 0) or FLogFileFailed or (not Options.OptionByName('LogToFile').AsBoolean) then
    Exit;
  try
    FileName := TPath.Combine(LogFolder, FormatDateTime('yyyy-mm-dd', Date) + '.log');
    if not TFile.Exists(FileName) then
    begin
      TDirectory.CreateDirectory(LogFolder);
      for OldFile in TDirectory.GetFiles(LogFolder, '*.log') do
        if TFile.GetLastWriteTime(OldFile) < Now - KEEP_LOG_FILES_DAYS then
          TFile.Delete(OldFile);
    end; // if not TFile.Exists(FileName) then
    TFile.AppendAllText(FileName, string.Join(sLineBreak, ALines) + sLineBreak, TEncoding.UTF8);
  except
    on E: Exception do
    begin
      FLogFileFailed := True; // once is enough; the window still shows everything
      FLog.Warning('The log file cannot be written: ' + E.Message);
    end; // on E: Exception do
  end;
end;

procedure TFormMain.ShowStatus;
var
  Status: TWorkerStatus;
  Guild: TGuildStatus;
  Item: TListItem;
  Shown, Newest: string;
begin
  if not Assigned(FWorker) then
    Exit;
  Status := FWorker.Status;
  if StatusBar.SimpleText <> Status.Summary then
  begin
    StatusBar.SimpleText := Status.Summary;
    TrayIcon.Hint := 'AdvancedTrader client' + sLineBreak + Status.Summary;
  end; // if StatusBar.SimpleText <> Status.Summary then

  Shown := EmptyStr;
  for Guild in Status.Guilds do
    Shown := Shown + Format('%d|%s|%d|%d|%d|%f|%s;', [Guild.GuildId, Guild.Name, Guild.InFile, Guild.Stored, Guild.Holes, Guild.LastRead,
        Guild.Problem]);
  if Shown = FShownGuilds then
    Exit;
  FShownGuilds := Shown;

  ListViewGuilds.Items.BeginUpdate;
  try
    ListViewGuilds.Items.Clear;
    for Guild in Status.Guilds do
    begin
      Newest := EmptyStr;
      if Guild.NewestSale > 0 then
        Newest := DateTimeToStr(Guild.NewestSale);
      Item := ListViewGuilds.Items.Add;
      Item.Caption := Guild.Name;
      Item.SubItems.Add(FormatFloat('#,##0', Guild.Stored));
      Item.SubItems.Add(FormatFloat('#,##0', Guild.InFile));
      Item.SubItems.Add(Newest);
      Item.SubItems.Add(IntToStr(Guild.Holes));
      Item.SubItems.Add(Guild.Problem);
    end; // for Guild in Status.Guilds do
  finally
    ListViewGuilds.Items.EndUpdate;
  end;
end;

procedure ShowSortArrow(AGrid: TDBGrid; const ASortField: string; ADescending: Boolean);
const
  ARROWS: array[Boolean] of string = (' '#$25B2, ' '#$25BC);
var
  I: Integer;
  Column: TColumn;
begin
  for I := 0 to AGrid.Columns.Count - 1 do
  begin
    Column := AGrid.Columns[I];
    Column.Title.Caption := Column.Title.Caption.TrimRight([' ', #$25B2, #$25BC]);
    if Column.FieldName = ASortField then
      Column.Title.Caption := Column.Title.Caption + ARROWS[ADescending];
  end; // for I := 0 to AGrid.Columns.Count - 1 do
end;

// Only while the page is on the screen; it catches up when it is opened.
procedure TFormMain.TakeSales;
var
  Version: Integer;
begin
  if (not Assigned(FWorker)) or (not DBGridSales.Showing) then
    Exit;
  Version := FWorker.Status.SalesVersion;
  if Version = FSalesVersion then
    Exit;
  FSalesVersion := Version; // before reading, so that an error is reported once and not with every timer event
  FSalesData.OpenDatabase(DatabaseFile);
  FillSaleGuilds;
  ShowSales;
end;

// The chosen guild stays chosen; its name can have become known in the meantime.
procedure TFormMain.FillSaleGuilds;
var
  Chosen: TObject;
begin
  Chosen := nil;
  if ComboBoxGuild.ItemIndex > 0 then
    Chosen := ComboBoxGuild.Items.Objects[ComboBoxGuild.ItemIndex];
  ComboBoxGuild.Items.BeginUpdate;
  try
    ComboBoxGuild.Items.Clear;
    ComboBoxGuild.Items.Add('All guilds');
    FSalesData.ListGuilds(ComboBoxGuild.Items);
    ComboBoxGuild.ItemIndex := Max(ComboBoxGuild.Items.IndexOfObject(Chosen), 0);
  finally
    ComboBoxGuild.Items.EndUpdate;
  end;
end;

procedure TFormMain.ShowSales;
var
  Filter: TSalesFilter;
  Totals: TSalesTotals;
  Everyone: string;
begin
  if FSalesVersion = 0 then
    Exit; // the database is not ready
  Filter.Since := PeriodStart(TSalesPeriod(ComboBoxPeriod.ItemIndex), Now);
  Filter.GuildId := NativeInt(ComboBoxGuild.Items.Objects[ComboBoxGuild.ItemIndex]);
  Filter.OnlyOwn := CheckBoxOnlyOwn.Checked;
  Filter.Search := EditSearch.Text;
  FSalesData.ShowSales(Filter, FSortField, FSortDescending);
  ShowSortArrow(DBGridSales, FSortField, FSortDescending);
  FitGrid(DBGridSales);

  Totals := FSalesData.Totals(Filter);
  ButtonExport.Enabled := Totals.Sales > 0;
  if Totals.Sales = 0 then
  begin
    PanelSalesTotal.Caption := 'No sales match. New ones show up here after the game has saved its guild history.';
    Exit;
  end; // if Totals.Sales = 0 then
  Everyone := EmptyStr;
  if not Filter.OnlyOwn then
    Everyone := Format('Sales: %.0n, for %.0n gold.   ', [Totals.Sales + 0.0, Totals.Price + 0.0]);
  PanelSalesTotal.Caption := Everyone + Format('Yours: %.0n, for %.0n gold; %.0n gold received after the trader''s %d%% cut',
    [Totals.OwnSales + 0.0, Totals.OwnPrice + 0.0, Totals.Received + 0.0, HOUSE_CUT_PERCENT]);
end;

procedure TFormMain.SalesFilterChange(Sender: TObject);
begin
  ShowSales;
end;

// Exports what the filters show, in the order shown.
procedure TFormMain.ButtonExportClick(Sender: TObject);
const
  NAMES: array[Boolean] of string = ('Guild sales', 'My sales');
var
  FileName: string;
  Count: Integer;
begin
  FileSaveDialogExport.FileName := NAMES[CheckBoxOnlyOwn.Checked] + FormatDateTime(' yyyy-mm-dd', Now) + '.csv';
  if not FileSaveDialogExport.Execute then
    Exit;
  FileName := FileSaveDialogExport.FileName;
  Screen.Cursor := crHourGlass;
  try
    try
      Count := FSalesData.ExportSales(FileName);
    finally
      Screen.Cursor := crDefault;
    end;
  except
    on E: EStreamError do
    begin
      MessageDlg('The sales could not be exported. If the file is open in another program, close it there first.' + sLineBreak + sLineBreak +
        E.Message, mtError, [mbOK], 0);
      Exit;
    end; // on E: EStreamError do
  end;
  FLog.Info(Format('%.0n sale(s) exported to %s', [Count + 0.0, FileName]));
  MessageDlg(Format('%.0n sale(s) exported to %s', [Count + 0.0, FileName]), mtInformation, [mbOK], 0);
end;

procedure TFormMain.TabSheetSalesResize(Sender: TObject);
begin
  if Assigned(FSalesData) and FSalesData.UniQuerySales.Active then
    FitGrid(DBGridSales);
end;

// Names start at A, everything else at the largest or newest; a second click turns the order around.
procedure TFormMain.DBGridSalesTitleClick(Column: TColumn);
begin
  if Column.FieldName = FSortField then
    FSortDescending := not FSortDescending
  else
    FSortDescending := not MatchText(Column.FieldName, ['item_name', 'guild_name', 'seller', 'buyer']);
  FSortField := Column.FieldName;
  ShowSales;
end;

// Like TakeSales, for the Items page.
procedure TFormMain.TakeItems;
var
  Version: Integer;
begin
  if (not Assigned(FWorker)) or (not DBGridItems.Showing) then
    Exit;
  Version := FWorker.Status.SalesVersion;
  if Version = FItemsVersion then
    Exit;
  FItemsVersion := Version;
  FSalesData.OpenDatabase(DatabaseFile);
  ShowItems;
end;

procedure TFormMain.ShowItems;
var
  Count, Waiting: Integer;
begin
  if FItemsVersion = 0 then
    Exit; // the database is not ready
  FSalesData.ShowItems(EditItemSearch.Text, CheckBoxOnlyUnnamed.Checked, FItemSortField, FItemSortDescending);
  ShowSortArrow(DBGridItems, FItemSortField, FItemSortDescending);
  FitGrid(DBGridItems);

  FSalesData.CountItems(EditItemSearch.Text, CheckBoxOnlyUnnamed.Checked, Count, Waiting);
  PanelItemsTotal.Caption := Format('Items: %.0n', [Count + 0.0]);
  if Count > MOST_ITEMS then
    PanelItemsTotal.Caption := PanelItemsTotal.Caption + Format(', the first %.0n are shown', [MOST_ITEMS + 0.0]);
  if Waiting > 0 then
    PanelItemsTotal.Caption := PanelItemsTotal.Caption +
      Format('.   Waiting for a name: %.0n. The addon asks the game for them after the next login or /reloadui.', [Waiting + 0.0]);
end;

procedure TFormMain.ItemsFilterChange(Sender: TObject);
begin
  ShowItems;
end;

procedure TFormMain.TabSheetItemsResize(Sender: TObject);
begin
  if Assigned(FSalesData) and FSalesData.UniQueryItems.Active then
    FitGrid(DBGridItems);
end;

procedure TFormMain.DBGridItemsTitleClick(Column: TColumn);
begin
  if Column.FieldName = FItemSortField then
    FItemSortDescending := not FItemSortDescending
  else
    FItemSortDescending := not MatchText(Column.FieldName, ['item_name', 'item_id', 'state_name']);
  FItemSortField := Column.FieldName;
  ShowItems;
end;

// The user's own sales stand out among everyone's.
procedure TFormMain.DBGridSalesDrawColumnCell(Sender: TObject; const Rect: TRect; DataCol: Integer; Column: TColumn; State: TGridDrawState);
const
  OWN_SALE_COLOR = $00D8F3DC; // light green
begin
  if (not CheckBoxOnlyOwn.Checked) and (not (gdSelected in State)) and (FSalesData.FieldOwn.AsInteger <> 0) then
    DBGridSales.Canvas.Brush.Color := OWN_SALE_COLOR;
  DBGridSales.DefaultDrawColumnCell(Rect, DataCol, Column, State);
end;

procedure TFormMain.ButtonClearLogClick(Sender: TObject);
begin
  MemoLog.Clear;
end;

procedure TFormMain.ButtonOpenLogFolderClick(Sender: TObject);
begin
  TDirectory.CreateDirectory(LogFolder);
  OpenDirectory(LogFolder);
end;

procedure TFormMain.ButtonBrowseClick(Sender: TObject);
begin
  FileOpenDialogFolder.DefaultFolder := LiveFolder;
  if FileOpenDialogFolder.Execute then
    EditEsoFolder.Text := FileOpenDialogFolder.FileName;
end;

// Verbose works at once, without Save: it is usually switched on because something is happening right now.
procedure TFormMain.CheckBoxVerboseClick(Sender: TObject);
begin
  if (not Assigned(FLog)) or (FLog.Verbose = CheckBoxVerbose.Checked) then
    Exit;
  FLog.Verbose := CheckBoxVerbose.Checked;
  Options.OptionByName('Verbose').AsBoolean := CheckBoxVerbose.Checked;
  Options.SaveToRegistry;
  if CheckBoxVerbose.Checked then
    FLog.Info('Verbose log switched on')
  else
    FLog.Info('Verbose log switched off');
end;

procedure TFormMain.ButtonSaveClick(Sender: TObject);
var
  OldFolder, NewFolder: string;
  OldTriggers: TSiteTriggers;
begin
  NewFolder := Trim(EditEsoFolder.Text);
  if (NewFolder <> EmptyStr) and (not TDirectory.Exists(HistoryFolder(NewFolder))) then
  begin
    MessageDlg('There is no GuildHistory folder in ' + NewFolder + '.' + sLineBreak + sLineBreak +
      'Choose the folder named "live" inside "Elder Scrolls Online".', mtWarning, [mbOK], 0);
    Exit;
  end; // if (NewFolder <> EmptyStr) and ...

  OldFolder := LiveFolder;
  OldTriggers := SiteTriggers;
  SaveOptions(TabSheetOptions, Options);
  Options.SaveToRegistry;
  SetAutoStart(CheckBoxStartWithWindows.Checked);
  FLogFileFailed := False;
  FLog.Info('Options saved');
  if (not SameText(OldFolder, LiveFolder)) or (OldTriggers <> SiteTriggers) then
  begin
    StopWorker;
    StartWorker;
  end; // if (not SameText(OldFolder, LiveFolder)) or ...
end;

end.

