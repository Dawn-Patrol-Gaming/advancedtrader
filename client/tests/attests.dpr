program attests;

{
  Tests for the client, without a window:
    attests                       made-up history files, prices, price file and database, in a temporary folder
    attests -real <live folder>   also reads the real history files; nothing in that folder is changed

  NOTE: real history files hold other players' names and are never added to the repository. The made-up files are built in code below.
}

{$APPTYPE CONSOLE}

uses
  System.SysUtils, System.Classes, System.IOUtils, System.DateUtils, System.Generics.Collections,
  Trader.HistoryFile in '..\Trader.HistoryFile.pas',
  Trader.Prices in '..\Trader.Prices.pas',
  Trader.GameFiles in '..\Trader.GameFiles.pas',
  dmmain in '..\dmmain.pas' {DataModuleMain: TDataModule};

type
  // Writes the file format from scratch, so the reader is not tested with its own understanding of a real file alone.
  TFileBuilder = class
  private
    FStream: TBytesStream;
  public
    constructor Create;
    destructor Destroy; override;
    function Number(AValue: Int64; ASize: Integer): TFileBuilder;
    function Text(const AValue: string): TFileBuilder;
    function Account(ANumber: Integer; const AName: string): TFileBuilder;
    function Range(ANewestTime, AOldestTime, ANewestId, AOldestId: Int64): TFileBuilder;
    function Item(AItemId, ASubtype, ALevel, ALast: Integer; const AExtra: TArray<Integer>): TFileBuilder;
    function Sale(AId, ATime: Int64; const ASeller, ABuyer: string; AItemId, ASubtype, ALevel, ALast: Integer; const AExtra: TArray<Integer>;
      AQuantity, APrice: Integer; AHidden: Integer = 0): TFileBuilder;
    function EmptyCategories(ACount: Integer): TFileBuilder;
    function Bytes: TBytes;
  end;

var
  Failures: Integer = 0;
  Passed: Integer = 0;

procedure Check(const AWhat: string; AOk: Boolean; const ADetail: string = '');
begin
  if AOk then
    Inc(Passed)
  else
  begin
    Inc(Failures);
    Writeln('FAIL  ', AWhat, '  ', ADetail);
  end;
end;

procedure CheckText(const AWhat, AGot, AWanted: string);
begin
  Check(AWhat, AGot = AWanted, Format('got "%s", expected "%s"', [AGot, AWanted]));
end;

procedure CheckNumber(const AWhat: string; AGot, AWanted: Double);
begin
  Check(AWhat, Abs(AGot - AWanted) < 0.0001, Format('got %g, expected %g', [AGot, AWanted]));
end;

{ TFileBuilder }

constructor TFileBuilder.Create;
begin
  inherited Create;
  FStream := TBytesStream.Create;
end;

destructor TFileBuilder.Destroy;
begin
  FStream.Free;
  inherited Destroy;
end;

function TFileBuilder.Number(AValue: Int64; ASize: Integer): TFileBuilder;
var
  I: Integer;
  B: Byte;
begin
  for I := ASize - 1 downto 0 do
  begin
    B := (AValue shr (I * 8)) and $FF;
    FStream.WriteBuffer(B, 1);
  end; // for I := ASize - 1 downto 0 do
  Result := Self;
end;

function TFileBuilder.Text(const AValue: string): TFileBuilder;
var
  Data: TBytes;
begin
  Data := TEncoding.UTF8.GetBytes(AValue);
  Number(Length(Data), 2);
  if Length(Data) > 0 then
    FStream.WriteBuffer(Data[0], Length(Data));
  Result := Number(0, 1);
end;

function TFileBuilder.Account(ANumber: Integer; const AName: string): TFileBuilder;
begin
  Result := Number(ANumber, 4).Text(AName);
end;

function TFileBuilder.Range(ANewestTime, AOldestTime, ANewestId, AOldestId: Int64): TFileBuilder;
begin
  Result := Number(ANewestTime, 8).Number(AOldestTime, 8).Number(ANewestId, 8).Number(AOldestId, 8).Number(0, 1);
end;

function TFileBuilder.Item(AItemId, ASubtype, ALevel, ALast: Integer; const AExtra: TArray<Integer>): TFileBuilder;
var
  Value: Integer;
begin
  Number(AItemId, 4).Number(ASubtype, 4).Number(ALevel, 1).Number(ALast, 4).Number(Length(AExtra), 1);
  for Value in AExtra do
    Number(Value, 4);
  Result := Self;
end;

function TFileBuilder.Sale(AId, ATime: Int64; const ASeller, ABuyer: string; AItemId, ASubtype, ALevel, ALast: Integer; const AExtra: TArray<Integer>;
  AQuantity, APrice: Integer; AHidden: Integer = 0): TFileBuilder;
begin
  Number(AId, 8).Number(ATime, 8).Number(0, 1).Account(11, ASeller).Account(12, ABuyer);
  Item(AItemId, ASubtype, ALevel, ALast, AExtra);
  Result := Number(45870, 4).Number(359, 4).Number(50, 1).Number(AQuantity, 2).Number(APrice, 4).Number(Round(APrice * 0.035), 4).Number(AHidden, 1);
end;

function TFileBuilder.EmptyCategories(ACount: Integer): TFileBuilder;
begin
  Result := Number(0, 12 * ACount);
end;

function TFileBuilder.Bytes: TBytes;
begin
  Result := Copy(FStream.Bytes, 0, FStream.Size);
end;

// One guild with something in every category the user's real files have.
function SampleFile(ANow: Int64; AVersion: Integer = 5): TBytes;
var
  B: TFileBuilder;
begin
  B := TFileBuilder.Create;
  try
    B.Number(AVersion, 1);
    // roster: one visible, one hidden
    B.Number(1, 4).Range(ANow, ANow - 100, 20, 10).Number(1, 4).Number(1, 4);
    B.Number(20, 8).Number(ANow, 8).Number(2, 1).Account(1, 'Someone').Account(0, '').Number(3, 1).Number(0, 1);
    B.Number(10, 8).Number(ANow - 100, 8).Number(2, 1).Account(0, '').Account(0, '').Number(0, 1).Number(1, 1);
    // bank items
    B.Number(0, 4).Number(1, 4).Number(0, 4);
    B.Number(21, 8).Number(ANow, 8).Number(1, 1).Account(1, 'Someone').Item(1370, 0, 1, 0, []).Number(5, 2).Number(0, 1);
    // bank gold
    B.Number(0, 4).Number(1, 4).Number(0, 4);
    B.Number(22, 8).Number(ANow, 8).Number(0, 1).Account(1, 'Someone').Number(0, 1).Number(10000, 4).Text('').Number(0, 1);
    // trader: two ranges with a hole between them, a stack, a master writ and a name that is not plain ASCII
    B.Number(2, 4).Range(ANow - 10, ANow - 20, 1000, 990).Range(ANow - 5000, ANow - 6000, 500, 400).Number(4, 4).Number(1, 4);
    B.Sale(1000, ANow - 10, 'Me', 'Buyer', 71198, 30, 1, 0, [], 50, 2500);
    B.Sale(990, ANow - 20, 'Other', 'Me', 119680, 5, 1, 72000, [49, 188, 4, 161, 11, 59], 1, 2000);
    B.Sale(500, ANow - 5000, 'Zoë', 'Buyer', 71198, 30, 1, 0, [], 100, 5200);
    B.Sale(400, ANow - 6000, 'Other', 'Buyer', 76827, 308, 50, 197376, [], 4, 800);
    B.Sale(399, ANow - 6001, '', '', 0, 0, 0, 0, [], 0, 0, 1);
    B.EmptyCategories(2);
    // alliance war
    B.Number(0, 4).Number(1, 4).Number(0, 4);
    B.Number(23, 8).Number(ANow, 8).Number(1, 1).Account(0, '').Number(8, 4).Number(102, 4).Number(0, 1);
    Result := B.Bytes;
  finally
    B.Free;
  end;
end;

procedure TestHistoryFile;
var
  History: THistoryFile;
  Data, Short: TBytes;
  Now64, GuildId: Int64;
  Size, Understood: Integer;
  Server, Problem: string;
begin
  Now64 := DateTimeToUnix(Now, False);
  Data := SampleFile(Now64);
  History := THistoryFile.Create;
  try
    History.LoadFromBytes(Data);
    CheckText('nothing left over', History.TrailingProblem, '');
    CheckNumber('visible sales only', Length(History.Sales), 4);
    CheckNumber('sale id', History.Sales[0].EventId, 1000);
    CheckNumber('sale time', History.Sales[0].SaleTime, Now64 - 10);
    CheckText('seller', History.Sales[0].Seller, 'Me');
    CheckNumber('quantity', History.Sales[0].Quantity, 50);
    CheckNumber('price', History.Sales[0].Price, 2500);
    CheckNumber('tax', History.Sales[0].Tax, 88);
    CheckText('item key', History.Sales[0].ItemKey, '71198:30:1');
    CheckText('master writ key', History.Sales[1].ItemKey, '119680:5:1:49:188:4:161:11:59:72000');
    CheckText('name in UTF-8', History.Sales[2].Seller, 'Zoë');
    CheckText('potion key', History.Sales[3].ItemKey, '76827:308:50:0:0:0:0:0:0:197376');
    CheckNumber('ranges', Length(History.Ranges), 2);
    CheckNumber('one hole', History.CountHoles(Now64 - 86400), 1);
    CheckNumber('hole before the limit does not count', History.CountHoles(Now64 - 5), 0);
    CheckNumber('all sales inside ranges', History.CountSalesOutsideRanges, 0);
    CheckNumber('hidden roster event', History.Summary[hcRoster].Hidden, 1);
    CheckNumber('alliance war event', History.Summary[hcAllianceWar].Visible, 1);

    // A half-written file, cut at every possible place: always a clean error, or all sales when only the end is missing.
    Understood := 0;
    for Size := 0 to Length(Data) - 1 do
    begin
      Short := Copy(Data, 0, Size);
      try
        History.LoadFromBytes(Short);
        if (Length(History.Sales) = 4) and (History.TrailingProblem <> '') then
          Inc(Understood)
        else
          Check('cut file', False, Format('accepted at %d bytes with %d sales', [Size, Length(History.Sales)]));
      except
        on E: EHistoryFormat do
          Inc(Understood);
      end;
    end; // for Size := 0 to Length(Data) - 1 do
    CheckNumber('every cut file is recognized', Understood, Length(Data));

    Problem := '';
    try
      History.LoadFromBytes(SampleFile(Now64, 6));
    except
      on E: EHistoryFormat do
        Problem := E.Message;
    end;
    Check('newer format version is refused', Problem.Contains('version 6'), Problem);

    SetLength(Data, Length(Data) + 3);
    History.LoadFromBytes(Data);
    CheckText('extra bytes are reported', History.TrailingProblem, '3 bytes left over at the end');
  finally
    History.Free;
  end;

  Check('file name', ParseHistoryFileName('C:\x\4000_44082509_1_610555.dat', Server, GuildId) and (Server = '4000') and (GuildId = 610555));
  Check('other file name', not ParseHistoryFileName('notes.dat', Server, GuildId));
end;

procedure TestPrices;
var
  Calculator: TPriceCalculator;
  Prices: TArray<TGuildPrice>;
begin
  Calculator := TPriceCalculator.Create;
  try
    Calculator.AddSale('b', 100, 1000); // 10 each
    Calculator.AddSale('b', 50, 600); // 12 each
    Calculator.AddSale('b', 1, 11);
    Calculator.AddSale('b', 1, 5000); // typing error
    Calculator.AddSale('b', 200, 200); // 1 each, given away
    Calculator.AddSale('a', 2, 30);
    Calculator.AddSale('far', 1, 1);
    Calculator.AddSale('far', 1, 1000);
    Calculator.AddSale('none', 0, 10);
    Prices := Calculator.Calculate;
    CheckNumber('items', Length(Prices), 3);
    CheckText('sorted', Prices[0].ItemKey, 'a');
    CheckNumber('one sale', Prices[0].Price, 15);
    CheckNumber('weighted, without extremes', Prices[1].Price, (1000 + 600 + 11) / 151);
    CheckNumber('sales counted', Prices[1].Sales, 3);
    CheckNumber('extremes left out', Prices[1].Dropped, 2);
    CheckNumber('median', Prices[1].Median, 11);
    CheckNumber('two sales far apart: both count, middle price', Prices[2].Price, 500.5);
    CheckNumber('  both counted', Prices[2].Sales, 2);
  finally
    Calculator.Free;
  end;
end;

procedure TestFacts;
var
  Facts: TAddonFacts;
begin
  Facts := TAddonFacts.Create;
  try
    Facts.LoadFromText('AdvancedTraderVars =' + #10 + '{ ["Default"] = { ["@Me"] = { ["$AccountWide"] = ' +
      '{ ["historyDone"] = { ["NA Megaserver:610555"] = 1797944771, }, ' +
      '["guildNames"] = { ["NA Megaserver:610555"] = "I''kiia \"Home\"", }, }, }, ["@Other.One"] = {}, } }');
    CheckNumber('accounts', Facts.Accounts.Count, 2);
    Check('own account', Facts.IsOwnAccount('Me') and Facts.IsOwnAccount('Other.One') and (not Facts.IsOwnAccount('Buyer')));
    CheckNumber('guild names', Facts.GuildNames.Count, 1);
    CheckText('guild name', Facts.GuildNames[610555], 'I''kiia "Home"');
  finally
    Facts.Free;
  end;
end;

procedure TestStoreAndPriceFile(const AFolder: string);
var
  Data: TDataModuleMain;
  History: THistoryFile;
  Facts: TAddonFacts;
  Stored: TStoreResult;
  Calculator: TPriceCalculator;
  Prices: TArray<TGuildPrice>;
  Now64: Int64;
  FileName, PriceName, Text: string;
begin
  Now64 := DateTimeToUnix(Now, False);
  FileName := TPath.Combine(AFolder, '4000_1_1_610555.dat');
  TFile.WriteAllBytes(FileName, SampleFile(Now64));
  TDirectory.CreateDirectory(TPath.Combine(AFolder, 'AddOns\AdvancedTrader'));
  TFile.WriteAllText(TPath.Combine(AFolder, 'AddOns\AdvancedTrader\AdvancedTrader.addon'),
    '## Title: AdvancedTrader'#13#10'## APIVersion: 101060 101061'#13#10);

  Facts := TAddonFacts.Create;
  History := THistoryFile.Create;
  Data := TDataModuleMain.Create(nil);
  try
    Data.OpenDatabase(TPath.Combine(AFolder, 'db\sales.db'));
    History.LoadFromFile(FileName);
    Stored := Data.StoreSales(History, Facts);
    CheckNumber('sales added', Stored.Added, 4);
    CheckNumber('own not known yet', Stored.Own, 0);
    Facts.LoadFromText('["@Me"] = {');
    Stored := Data.StoreSales(History, Facts);
    CheckNumber('same file again adds nothing', Stored.Added, 0);
    CheckNumber('all known', Stored.AlreadyKnown, 4);
    CheckNumber('own sale recognized later', Stored.MarkedOwn, 1);
    CheckNumber('own sales', Length(Data.OwnSales(0)), 1);
    CheckText('  item', Data.OwnSales(0)[0].ItemKey, '71198:30:1');
    CheckNumber('guild count', Data.CountGuildSales('4000', 610555), 4);

    // Everything still there after closing and opening again.
    Data.OpenDatabase(TPath.Combine(AFolder, 'db\sales.db'));
    Stored := Data.StoreSales(History, Facts);
    CheckNumber('after reopening: nothing new', Stored.Added, 0);
    CheckNumber('  own mark kept', Stored.MarkedOwn, 0);

    Calculator := TPriceCalculator.Create;
    try
      CheckNumber('sales of the last hour', Data.CollectSales(Now64 - 3600, Calculator), 2);
      Data.CollectSales(Now64 - 7200, Calculator);
      Prices := Calculator.Calculate;
    finally
      Calculator.Free;
    end;
    Check('price file written', WritePriceFile(AFolder, Prices, Now));
    Check('same prices: file left alone', not WritePriceFile(AFolder, Prices, Now + 1));
    PriceName := TPath.Combine(AFolder, 'AddOns\AdvancedTraderData\Prices.lua');
    Text := TFile.ReadAllText(PriceName, TEncoding.UTF8);
    Check('no byte order mark', TFile.ReadAllBytes(PriceName)[0] = Ord('-'));
    Check('price line', Text.Contains('["71198:30:1"]="51'), Text);
    Text := TFile.ReadAllText(TPath.Combine(AFolder, 'AddOns\AdvancedTraderData\AdvancedTraderData.addon'));
    Check('API version taken from AdvancedTrader', Text.Contains('## APIVersion: 101060 101061'));
    Check('no temporary file left', Length(TDirectory.GetFiles(TPath.Combine(AFolder, 'AddOns\AdvancedTraderData'))) = 2);
  finally
    Data.Free;
    History.Free;
    Facts.Free;
  end;
end;

procedure TestRealFiles(const ALiveFolder, AFolder: string);
var
  FileName: string;
  History: THistoryFile;
  Data: TDataModuleMain;
  Facts: TAddonFacts;
  Stored: TStoreResult;
  Calculator: TPriceCalculator;
  Prices: TArray<TGuildPrice>;
  Started: UInt64;
begin
  Writeln('Real files in ', HistoryFolder(ALiveFolder));
  TDirectory.CreateDirectory(TPath.Combine(AFolder, 'real\AddOns'));
  Facts := TAddonFacts.Create;
  Data := TDataModuleMain.Create(nil);
  try
    if TFile.Exists(SavedVariablesFile(ALiveFolder)) then
      Facts.LoadFromFile(SavedVariablesFile(ALiveFolder));
    Writeln('  accounts found: ', Facts.Accounts.Count, ', guild names: ', Facts.GuildNames.Count);
    Data.OpenDatabase(TPath.Combine(AFolder, 'real\sales.db'));
    for FileName in TDirectory.GetFiles(HistoryFolder(ALiveFolder), '*.dat') do
    begin
      History := THistoryFile.Create;
      try
        Started := TThread.GetTickCount64;
        History.LoadFromFile(FileName);
        Stored := Data.StoreSales(History, Facts);
        Writeln(Format('  %-10d %6d sales  %3d ranges  %3d own  %4d ms  %s', [History.GuildId, Length(History.Sales), Length(History.Ranges),
          Stored.Own, TThread.GetTickCount64 - Started, History.TrailingProblem]));
        CheckText('nothing left over in ' + TPath.GetFileName(FileName), History.TrailingProblem, '');
        CheckNumber('sales outside ranges', History.CountSalesOutsideRanges, 0);
        CheckNumber('all stored', Stored.Added, Length(History.Sales));
      finally
        History.Free;
      end;
    end; // for FileName in TDirectory.GetFiles(...) do
    Calculator := TPriceCalculator.Create;
    try
      Data.CollectSales(0, Calculator);
      Prices := Calculator.Calculate;
    finally
      Calculator.Free;
    end;
    WritePriceFile(TPath.Combine(AFolder, 'real'), Prices, Now);
    Writeln('  ', Length(Prices), ' prices, written to ', TPath.Combine(AFolder, 'real\AddOns'));
  finally
    Data.Free;
    Facts.Free;
  end;
end;

var
  Folder: string;
begin
  ReportMemoryLeaksOnShutdown := True;
  Folder := TPath.Combine(TPath.GetTempPath, 'attests');
  try
    if TDirectory.Exists(Folder) then
      TDirectory.Delete(Folder, True);
    TDirectory.CreateDirectory(Folder);
    TestHistoryFile;
    TestPrices;
    TestFacts;
    TestStoreAndPriceFile(Folder);
    if (ParamCount >= 2) and SameText(ParamStr(1), '-real') then
      TestRealFiles(ParamStr(2), Folder);
  except
    on E: Exception do
    begin
      Inc(Failures);
      Writeln('ERROR ', E.ClassName, ': ', E.Message);
    end; // on E: Exception do
  end;
  Writeln(Passed, ' passed, ', Failures, ' failed');
  if Failures > 0 then
    ExitCode := 1;
end.
