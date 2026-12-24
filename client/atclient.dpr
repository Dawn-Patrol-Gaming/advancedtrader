program atclient;

uses
  Winapi.Windows,
  System.SysUtils,
  Vcl.Forms,
  frmmain in 'frmmain.pas' {FormMain},
  dmmain in 'dmmain.pas' {DataModuleMain: TDataModule},
  dmsales in 'dmsales.pas' {DataModuleSales: TDataModule},
  Trader.Worker in 'Trader.Worker.pas',
  Trader.HistoryFile in 'Trader.HistoryFile.pas',
  Trader.Prices in 'Trader.Prices.pas',
  Trader.GameFiles in 'Trader.GameFiles.pas',
  Trader.LuaText in 'Trader.LuaText.pas',
  Trader.ItemFacts in 'Trader.ItemFacts.pas',
  Trader.Sites in 'Trader.Sites.pas',
  Trader.Market in 'Trader.Market.pas',
  Trader.SiteClients in 'Trader.SiteClients.pas',
  Trader.GuildSales in 'Trader.GuildSales.pas',
  Trader.Log in 'Trader.Log.pas';

{$R *.res}

const
  ANY_PROCESS = DWORD(-1); // ASFW_ANY, which Winapi.Windows does not have
{$IFDEF DEBUG}
  INSTANCE_NAME = 'AdvancedTraderClient.Debug';
{$ELSE}
  INSTANCE_NAME = 'AdvancedTraderClient';
{$ENDIF}

var
  InstanceMutex: THandle;

begin
  // Two programs writing the same database and price file would only get in each other's way. A second start shows the first one.
  ShowMessageId := RegisterWindowMessage(INSTANCE_NAME + '.Show');
  InstanceMutex := CreateMutex(nil, False, INSTANCE_NAME);
  if GetLastError = ERROR_ALREADY_EXISTS then
  begin
    AllowSetForegroundWindow(ANY_PROCESS);
    PostMessage(HWND_BROADCAST, ShowMessageId, 0, 0);
    Exit;
  end; // if GetLastError = ERROR_ALREADY_EXISTS then

  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.Title := 'AdvancedTrader Client';
  Application.ShowMainForm := False;
  Application.CreateForm(TFormMain, FormMain);
  if not FindCmdLineSwitch(Copy(TRAY_PARAMETER, 2)) then
    FormMain.ShowWindowNow;
  Application.Run;
  FormMain.Shutdown;
  CloseHandle(InstanceMutex);
end.
