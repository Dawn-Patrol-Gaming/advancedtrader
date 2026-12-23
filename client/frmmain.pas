unit frmmain;

{
  frmmain - tray icon, log, own sales, guild overview and options. All work is done by the worker thread (Trader.Worker); a timer takes over
  its messages, its status and the sales.
}

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes, Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls, Vcl.ComCtrls,
  Vcl.ExtCtrls, Vcl.Menus, options_comp, Trader.Log, Trader.OwnSales, Trader.Worker, Trader.SiteClients;

type
  TFormMain = class(TForm)
    PageControl: TPageControl;
    TabSheetLog: TTabSheet;
    TabSheetSales: TTabSheet;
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
    EditSearch: TEdit;
    ListViewSales: TListView;
    PanelSalesTotal: TPanel;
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
    procedure ListViewSalesData(Sender: TObject; Item: TListItem);
    procedure ListViewSalesColumnClick(Sender: TObject; Column: TListColumn);
    procedure ListViewSalesResize(Sender: TObject);
  private
    FLog: TTraderLog;
    FWorker: TTraderWorker;
    FExiting: Boolean;
    FLogFileFailed: Boolean;
    FShownGuilds: string;
    FSales: TArray<TOwnSaleRow>; // all of them
    FSalesVersion: Integer;
    FShownSales: TArray<TOwnSaleRow>; // after filter and order
    FSaleGuilds: TArray<Int64>; // the guilds in ComboBoxGuild, after "All guilds"
    FSalesColumn: TSalesColumn;
    FSalesDescending: Boolean;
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
    procedure ShowSortArrow;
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
  Winapi.CommCtrl, System.IOUtils, System.UITypes, System.Win.Registry, System.Generics.Collections, Common.App, Common.Options, Common.Shell,
  Trader.GameFiles;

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
  FWorker := TTraderWorker.Create(FLog, LiveFolder, TPath.Combine(DataFolder, 'sales.db'), [EsoHubClient(LiveFolder), TtcClient(LiveFolder)],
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
  FSalesColumn := scSoldAt;
  FSalesDescending := True;
  ShowSales;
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

procedure TFormMain.TakeSales;
var
  Sales: TArray<TOwnSaleRow>;
begin
  if (not Assigned(FWorker)) or (not FWorker.OwnSales(FSalesVersion, Sales)) then
    Exit;
  FSales := Sales;
  FillSaleGuilds;
  ShowSales;
end;

// The chosen guild stays chosen; its name can have become known in the meantime.
procedure TFormMain.FillSaleGuilds;
var
  Sale: TOwnSaleRow;
  Chosen: Int64;
  Names: TStringList;
  Guilds: TDictionary<string, Int64>;
  I: Integer;
begin
  Chosen := 0;
  if ComboBoxGuild.ItemIndex > 0 then
    Chosen := FSaleGuilds[ComboBoxGuild.ItemIndex - 1];
  Names := TStringList.Create;
  Guilds := TDictionary<string, Int64>.Create;
  try
    for Sale in FSales do
      if Guilds.TryAdd(Sale.GuildName, Sale.GuildId) then
        Names.Add(Sale.GuildName);
    Names.Sort;
    SetLength(FSaleGuilds, Names.Count);
    ComboBoxGuild.Items.BeginUpdate;
    try
      ComboBoxGuild.Items.Clear;
      ComboBoxGuild.Items.Add('All guilds');
      ComboBoxGuild.ItemIndex := 0;
      for I := 0 to Names.Count - 1 do
      begin
        FSaleGuilds[I] := Guilds[Names[I]];
        ComboBoxGuild.Items.Add(Names[I]);
        if FSaleGuilds[I] = Chosen then
          ComboBoxGuild.ItemIndex := I + 1;
      end; // for I := 0 to Names.Count - 1 do
    finally
      ComboBoxGuild.Items.EndUpdate;
    end;
  finally
    Guilds.Free;
    Names.Free;
  end;
end;

procedure TFormMain.ShowSales;
var
  Filter: TSalesFilter;
  Totals: TSalesTotals;
begin
  Filter := Default(TSalesFilter);
  Filter.Since := PeriodStart(TSalesPeriod(ComboBoxPeriod.ItemIndex), Now);
  if ComboBoxGuild.ItemIndex > 0 then
    Filter.GuildId := FSaleGuilds[ComboBoxGuild.ItemIndex - 1];
  Filter.Search := EditSearch.Text;
  FShownSales := SelectSales(FSales, Filter, FSalesColumn, FSalesDescending);

  ListViewSales.ClearSelection;
  ListViewSales.Items.Count := Length(FShownSales);
  ListViewSales.Invalidate;
  ShowSortArrow;
  ListViewSalesResize(ListViewSales);

  Totals := TotalSales(FShownSales);
  if Length(FSales) = 0 then
    PanelSalesTotal.Caption := 'None of your sales are stored yet. They show up here after the game has saved its guild history.'
  else if Totals.Sales = 0 then
    PanelSalesTotal.Caption := 'No sales match.'
  else
    PanelSalesTotal.Caption := Format('Sales: %.0n, for %.0n gold; %.0n gold received after the trader''s %d%% cut',
      [Totals.Sales + 0.0, Totals.Price + 0.0, Totals.Received + 0.0, HOUSE_CUT_PERCENT]);
end;

procedure TFormMain.ShowSortArrow;
var
  Header: HWND;
  Item: THDItem;
  I: Integer;
begin
  Header := ListView_GetHeader(ListViewSales.Handle);
  for I := 0 to ListViewSales.Columns.Count - 1 do
  begin
    Item := Default(THDItem);
    Item.Mask := HDI_FORMAT;
    Header_GetItem(Header, I, Item);
    Item.fmt := Item.fmt and not (HDF_SORTUP or HDF_SORTDOWN);
    if I = Ord(FSalesColumn) then
      if FSalesDescending then
        Item.fmt := Item.fmt or HDF_SORTDOWN
      else
        Item.fmt := Item.fmt or HDF_SORTUP;
    Header_SetItem(Header, I, Item);
  end; // for I := 0 to ListViewSales.Columns.Count - 1 do
end;

procedure TFormMain.SalesFilterChange(Sender: TObject);
begin
  ShowSales;
end;

procedure TFormMain.ListViewSalesData(Sender: TObject; Item: TListItem);
var
  Column: TSalesColumn;
begin
  if Item.Index > High(FShownSales) then
    Exit;
  Item.Caption := SaleCellText(FShownSales[Item.Index], Low(TSalesColumn));
  for Column := Succ(Low(TSalesColumn)) to High(TSalesColumn) do
    Item.SubItems.Add(SaleCellText(FShownSales[Item.Index], Column));
end;

// The item name gets the room the other columns leave; names of writs are long.
// NOTE: the list is also resized while it is being created, before Windows has its columns. Reading a width at that moment gives 0, and the VCL
// keeps the 0 as the column's width; the column is gone from then on.
procedure TFormMain.ListViewSalesResize(Sender: TObject);
const
  MIN_WIDTH = 150;
  SCROLL_BAR_AND_BORDER = 22; // always left free, or a horizontal scroll bar shows up together with the vertical one
var
  I, Room: Integer;
begin
  if (not ListViewSales.HandleAllocated) or
    (Header_GetItemCount(ListView_GetHeader(ListViewSales.Handle)) < ListViewSales.Columns.Count) then
    Exit;
  Room := ListViewSales.Width - ListViewSales.ScaleValue(SCROLL_BAR_AND_BORDER);
  for I := 0 to ListViewSales.Columns.Count - 1 do
    if I <> Ord(scItem) then
      Dec(Room, ListViewSales.Columns[I].Width);
  if Room < MIN_WIDTH then
    Room := MIN_WIDTH;
  if ListViewSales.Columns[Ord(scItem)].Width <> Room then
    ListViewSales.Columns[Ord(scItem)].Width := Room;
end;

// Names start at A, everything else at the largest or newest; a second click turns the order around.
procedure TFormMain.ListViewSalesColumnClick(Sender: TObject; Column: TListColumn);
var
  Clicked: TSalesColumn;
begin
  Clicked := TSalesColumn(Column.Index);
  if Clicked = FSalesColumn then
    FSalesDescending := not FSalesDescending
  else
    FSalesDescending := not (Clicked in [scItem, scGuild]);
  FSalesColumn := Clicked;
  ShowSales;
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
