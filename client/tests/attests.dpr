program attests;

{
  Tests for the client, without a window:
    attests                       made-up history files, prices, price file and database, in a temporary folder
    attests -sites <live folder>  runs the real programs of ESO-Hub and Tamriel Trade Centre as if their prices were old, and closes them
    attests -real <live folder> [saved variables file]
                                  also reads the real history and price files; nothing in that folder is changed. The price file is left in the
                                  temporary folder for scripts\test_market.lua. The other file can stand in for the addon's answers about items.

  NOTE: real history files hold other players' names and are never added to the repository. The made-up files are built in code below.
}

{$APPTYPE CONSOLE}

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.IOUtils, System.DateUtils, System.Generics.Collections,
  Trader.HistoryFile in '..\Trader.HistoryFile.pas',
  Trader.Prices in '..\Trader.Prices.pas',
  Trader.GameFiles in '..\Trader.GameFiles.pas',
  Trader.LuaText in '..\Trader.LuaText.pas',
  Trader.ItemFacts in '..\Trader.ItemFacts.pas',
  Trader.Sites in '..\Trader.Sites.pas',
  Trader.Market in '..\Trader.Market.pas',
  Trader.SiteClients in '..\Trader.SiteClients.pas',
  Trader.GuildSales in '..\Trader.GuildSales.pas',
  Trader.Log in '..\Trader.Log.pas',
  Trader.Worker in '..\Trader.Worker.pas',
  dmmain in '..\dmmain.pas' {DataModuleMain: TDataModule},
  dmsales in '..\dmsales.pas' {DataModuleSales: TDataModule};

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
    CheckText('buyer', History.Sales[0].Buyer, 'Buyer');
    CheckNumber('  numbers of both', History.Sales[0].SellerNumber * 100 + History.Sales[0].BuyerNumber, 1112);
    CheckText('enchantment', Format('%d %d %d', [History.Sales[0].EnchantmentId, History.Sales[0].EnchantmentSubtype,
      History.Sales[0].EnchantmentLevel]), '45870 359 50');
    CheckNumber('other events, hidden ones left out', Length(History.Events), 4);
    CheckText('  roster', Format('%s %d %s %d', [History.Events[0].Account, History.Events[0].AccountNumber, CATEGORY_NAMES[History.Events[0].Category],
      History.Events[0].Rank]), 'Someone 1 roster 3');
    CheckText('  bank item', History.Events[1].ItemKey + ' ' + IntToStr(History.Events[1].Quantity), '1370:0:1 5');
    CheckNumber('  bank gold', History.Events[2].Amount, 10000);
    CheckText('  alliance war', Format('%d %d', [History.Events[3].KeepId, History.Events[3].CampaignId]), '8 102');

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
    CheckNumber('  lowest', Prices[1].Low, 10);
    CheckNumber('  highest', Prices[1].High, 12);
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
    CheckNumber('guild without an order', Facts.GuildPlace(610555), MaxInt);
    Facts.LoadFromText('["guildOrder"] = '#10' { ["NA Megaserver"] = "7,610555,3", ["EU Megaserver"] = "9,7", }, ["lastPrices"] = { ["1,2"] = 5 }');
    CheckText('guild order', Format('%d %d %d', [Facts.GuildPlace(7), Facts.GuildPlace(610555), Facts.GuildPlace(9)]), '0 1 3');
  finally
    Facts.Free;
  end;
end;

const
  // Made-up prices in the sites' own formats.
  SAMPLE_HUB = 'if LibEsoHubPrices == nil then return end'#10'LibEsoHubPrices.internal.AddPriceData("PriceDataNA", '#10'{'#10'["data"] = {'#10 +
    '["71198:30:1:0:0:0:0:0:0:0"]="tl:7,a:90,m:99,l:1,sl:80,sm:85,sltl:120,sla:70,slm:80,sll:38,slsl:58,slsm:60",' +
    '["500:363:50:0:0:0:0:0:0:0"]="tl:2,a:500,m:900,l:100,sltl:3,sla:400,slm:500,sll:300",' +
    '["501:363:50:0:0:0:0:0:0:0"]="tl:9,a:700,m:900,l:100,sl:600,sm:650,sltl:3,sla:400",' +
    '["502:3:1:0:0:0:0:0:0:0"]="tl:1,a:15,m:15,l:15",' +
    '["119694:5:1:28:194:4:48:16:26:78000"]="tl:4,a:5000,m:5000,l:5000",' +
    '["119705:5:1:199:19:3:1:0:0:50000"]="tl:1,a:900,m:900,l:900",' +
    '["54339:308:50:0:0:0:0:0:0:66309"]="tl:2,a:20,m:25,l:15",'#10'},'#10'["ts"] = 1700000000,'#10'})';
  SAMPLE_TTC = '--Version = 1'#10'function TamrielTradeCentrePrice:LoadPriceTableNA()'#10'self.PriceTable={["Data"]={' +
    '[10]={[0]={[1]={[-1]={["A"]=90.5,["X"]=100,["N"]=80,["EC"]=14,["AC"]=1110,["S"]=60,["SAC"]=49,["SE"]=1483,["SA"]=70,},},},},' + // material
    '[20]={[3]={[210]={[13]={[3]={["A"]=901,["X"]=901,["N"]=901,["EC"]=5,["AC"]=5,["SA"]=801.25,["SE"]=2,},},},},},' + // medium, divines
    '[30]={[3]={[1]={[-1]={[31]={[3]={[8]={[3]={["A"]=4000,["EC"]=2,},[1]={["A"]=4100,["EC"]=1,},},},},},},},},' + // writ
    '[31]={[3]={[1]={[-1]={[32]={[-1]={[5]={[-1]={["A"]=700,["EC"]=2,},},},},},},},},' + // alchemy writ
    '[40]={[0]={[200]={[-1]={["0|1|2"]={["A"]=22,["EC"]=3,},[""]={["A"]=5,["EC"]=9,},},},},},' + // potion
    '},["TimeStamp"]=1700000001,}'#10'end'#10;
  SAMPLE_NAMES = '--Version = 1'#10'function TamrielTradeCentre:LoadItemLookUpTable()'#10'self.ItemLookUpTable={["rough \"test\" maple"]={[5]=10,},' +
    '["jack of tests"]={[300]=20,},["master clothier writ"]={[2000]=30,},["rubedo test bracers"]={[250]=31,},["master alchemy writ"]={[2001]=31,},' +
    '["essence of tests"]={[450]=32,[451]=40,},}'#10'end'#10;
  SAMPLE_ANSWERS = '71198:30:1;5;1;0;0;1;1;Rough \"Test\" Maple^500:363:50;300;2;18;2;4;210;Jack of Tests^119694:5:1;2000;60;0;0;4;1;' +
    'Master Clothier Writ^w119694:5:1:28:194:4:48:16:26:78000;Rubedo Test Bracers';
  SAMPLE_ANSWERS_2 = '119705:5:1;2001;60;0;0;4;1;Master Alchemy Writ^w119705:5:1:199:19:3:1:0:0:50000;Essence of Tests^' +
    '54339:308:50:0:0:0:0:0:0:66309;451;7;0;0;1;200;Essence of Tests^broken line^502:3:1;0;0;0;0;0;0;';

function MarketText(const ALines: TArray<TPriceLine>): string;
var
  Line: TPriceLine;
begin
  Result := '';
  for Line in ALines do
    Result := Result + Line.Key + '=' + Line.Value + #10;
end;

procedure TestSites;
var
  Hub: TEsoHubPrices;
  Ttc: TTtcPrices;
  Facts: TItemFacts;
  Addon: TAddonFacts;
  Market: TMarket;
  Guild: TArray<TGuildPrice>;
  Data: TBytes;
  Size, Refused, Unread: Integer;
  Text, Answer: string;
  IsNew: Boolean;
  Content: TPriceFileContent;
begin
  Hub := TEsoHubPrices.Create;
  Ttc := TTtcPrices.Create;
  Facts := TItemFacts.Create;
  Addon := TAddonFacts.Create;
  try
    // A file that is still being written must be refused, wherever it ends.
    Data := TEncoding.UTF8.GetBytes(SAMPLE_HUB);
    Refused := 0;
    for Size := 0 to Length(Data) - 1 do
      try
        Hub.LoadFromBytes(Copy(Data, 0, Size));
      except
        on E: ELuaText do
          Inc(Refused);
      end;
    CheckNumber('ESO-Hub: every cut file is refused', Refused, Length(Data));
    Data := TEncoding.UTF8.GetBytes(SAMPLE_TTC);
    Refused := 0;
    for Size := 0 to Length(Data) - Length('}'#10'end'#10) - 1 do
      try
        Ttc.LoadPrices(Copy(Data, 0, Size));
      except
        on E: ELuaText do
          Inc(Refused);
      end;
    CheckNumber('TTC: every cut file is refused', Refused, Length(Data) - Length('}'#10'end'#10));
    Ttc.Free;
    Ttc := TTtcPrices.Create; // the cut writs above were added several times

    Hub.LoadFromBytes(TEncoding.UTF8.GetBytes(SAMPLE_HUB));
    Ttc.LoadPrices(TEncoding.UTF8.GetBytes(SAMPLE_TTC));
    Ttc.LoadNames(TEncoding.UTF8.GetBytes(SAMPLE_NAMES));
    CheckNumber('ESO-Hub: items', Hub.Prices.Count, 7);
    CheckNumber('ESO-Hub: time', Hub.Updated, 1700000000);
    CheckText('ESO-Hub: range from sales', Hub.Prices['71198:30:1'].Encode('H'), 'Hr58-60s120');
    CheckText('ESO-Hub: sale average', Hub.Prices['500:363:50'].Encode('H'), 'Ha400s3');
    CheckText('ESO-Hub: range from listings', Hub.Prices['501:363:50'].Encode('H'), 'Hr600-650s3');
    CheckText('ESO-Hub: asking price', Hub.Prices['502:3:1'].Encode('H'), 'Hl15l1');
    CheckNumber('TTC: prices', Ttc.Prices.Count, 7);
    CheckNumber('TTC: time', Ttc.Updated, 1700000001);

    SetLength(Guild, 2);
    Guild[0].ItemKey := '71198:30:1';
    Guild[0].Price := 55.555;
    Guild[0].Low := 40;
    Guild[0].High := 70;
    Guild[0].Sales := 4;
    Guild[1].ItemKey := '900:30:1';
    Guild[1].Price := 1000;
    Guild[1].Low := 900;
    Guild[1].High := 1100;
    Guild[1].Sales := 9;

    // Before the addon has answered anything.
    Market := BuildMarket(Guild, Hub, Ttc, Facts);
    CheckNumber('all items of both', Length(Market.Items), 8);
    CheckNumber('no TTC price without names', Market.FromTtc, 0);
    CheckText('questions: own guilds first, then by count', string.Join(' ', Market.Wanted),
      '900:30:1 71198:30:1 119694:5:1 w119694:5:1:28:194:4:48:16:26:78000 500:363:50 501:363:50 54339:308:50:0:0:0:0:0:0:66309 119705:5:1 ' +
      'w119705:5:1:199:19:3:1:0:0:50000 502:3:1');
    CheckNumber('open questions', Market.Open, 10);

    Addon.LoadFromText('["@Me"] = { ["itemFactsFor"] = 5, ["itemFacts"] = '#10'{'#10' [1] = "' + SAMPLE_ANSWERS + '",'#10' [2] = "' +
      SAMPLE_ANSWERS_2 + '",'#10'}, ["guildNames"] = { ["NA Megaserver:5"] = "x" } }');
    CheckNumber('answers read', Addon.ItemAnswers.Count, 9);
    CheckText('region', Addon.Region, 'NA');
    CheckNumber('guild name next to answers', Addon.GuildNames.Count, 1);
    Unread := 0;
    for Answer in Addon.ItemAnswers do
      if not Facts.AddAnswer(Answer, IsNew) then
        Inc(Unread);
    CheckNumber('broken answers', Unread, 1);
    CheckText('name in the log', Facts.Describe('71198:30:1'), 'Rough "Test" Maple (71198:30:1)');
    CheckText('nameless item in the log', Facts.Describe('502:3:1'), '502:3:1');

    Market := BuildMarket(Guild, Hub, Ttc, Facts);
    Text := MarketText(Market.Items);
    Check('three sources', Text.Contains('71198:30:1=Pr63.25-58-75s1603Tr60-75s1483Hr58-60s120Ga55.56s4|s65-38-80c1607|l90-1-100c21'#10), Text);
    Check('armor with trait and weight', Text.Contains('500:363:50=Pa600.63-400-801.25s5Ta801.25s2Ha400s3|s601-300-801c5|l701-100-901c7'#10), Text);
    Check('potion by its effects', Text.Contains('54339:308:50:0:0:0:0:0:0:66309=Pl21-20-22l5Tl22l3Hl20l2|l21-15-25c5'#10), Text);
    Check('guild sales only', Text.Contains('900:30:1=Pg1000-900-1100s9Ga1000s9|s1000-900-1100c9'#10), Text);
    Check('one price: written once', Text.Contains('502:3:1=Pl15l1Hl15l1|l15c1'#10), Text);
    Check('writ with both prices', Text.Contains('119694:5:1:28:194:4:48:16:26:78000=Pl4500-4000-5000l6Tl4000l2Hl5000l4|l4500-4000-5000c6'#10), Text);
    Check('alchemy writ with both prices', Text.Contains('119705:5:1:199:19:3:1:0:0:50000=Pl800-700-900l3Tl700l2Hl900l1|l800-700-900c3'#10), Text);
    CheckNumber('priced by TTC', Market.FromTtc, 5);
    CheckText('questions left', string.Join(' ', Market.Wanted), '900:30:1 501:363:50');
    // Infused on weapons, armor and jewelry is one trait for TTC and three for the game; Charged exists on weapons only.
    CheckText('writs', MarketText(Market.Writs), '119694:5:1:28:194:4:16:8=Pl4000l2Tl4000l2|l4000c2'#10 +
      '119694:5:1:28:194:4:2:8=Pl4100l1Tl4100l1|l4100c1'#10'119694:5:1:28:194:4:33:8=Pl4000l2Tl4000l2|l4000c2'#10 +
      '119694:5:1:28:194:4:4:8=Pl4000l2Tl4000l2|l4000c2'#10'119705:5:1:199:19:3:1:0:5=Pl700l2Tl700l2|l700c2'#10);
    CheckText('decimals only below 10 gold', TPriceSpread.Build(1.455, 0.25, 10.4, 3).Encode('s'), '|s1.46-0.25-10c3');
    CheckText('a lowest price above the average is left out', TPriceSpread.Build(20, 21, 0, 1).Encode('s'), '|s20c1');
    CheckText('no average, nothing to show', TPriceSpread.Build(0, 1, 2, 3).Encode('s'), '');
    CheckText('guild sales before asking prices', EncodeResult(TSourcePrice.Build(0, 0, 0, 0, 90, 8), Default(TSourcePrice), Guild[1]),
      'Pg1000-900-1100s9');
    CheckText('a sale average before guild sales', EncodeResult(Default(TSourcePrice), TSourcePrice.Build(0, 0, 700, 2, 0, 0), Guild[1]),
      'Pa700s2');
    CheckText('no price', EncodeResult(Default(TSourcePrice), Default(TSourcePrice), Default(TGuildPrice)), '');

    Content.Region := 'NA';
    Content.Market := Market;
    Text := BuildPriceFile(Content);
    Check('subtypes at level 1, writs left out', Text.Contains('subtypes = "3 30"'), Copy(Text, 1, 200));
    Check('questions in the file', Text.Contains(#10'"900:30:1 501:363:50",'#10), Copy(Text, 1, 300));
    Check('  with the number of all open ones', Text.Contains(#10'    wantedOpen = ' + IntToStr(Market.Open) + ','#10), Copy(Text, 1, 300));
    Check('item in the file', Text.Contains(#10'p["900:30:1"]="Pg1000-900-1100s9Ga1000s9|s1000-900-1100c9"'#10));

    Market := BuildMarket(Guild, Hub, nil, Facts);
    Check('without TTC no writ prices', (Length(Market.Writs) = 0) and (Market.FromEsoHub = 7));
    CheckText('  names are asked for all the same', string.Join(' ', Market.Wanted), '900:30:1 501:363:50');
    CheckNumber('  every item is handed to the item list', Length(Market.Keys), 8);
    Market := BuildMarket(nil, nil, nil, Facts, ['501:363:50'], ['77:1:1', '501:363:50', '71198:30:1']);
    CheckText('items waiting on the list come last', string.Join(' ', Market.Wanted), '501:363:50 77:1:1');
    Market := BuildMarket(Guild, nil, nil, Facts);
    CheckNumber('own guilds alone', Length(Market.Items), 2);
  finally
    Addon.Free;
    Facts.Free;
    Ttc.Free;
    Hub.Free;
  end;
end;

procedure TestSaleNames;
const
  WRIT = '119694:5:1:28:194:4:48:16:26:';
var
  Facts: TItemFacts;
  Market: TMarket;
  IsNew: Boolean;
  Quality: Integer;
begin
  Facts := TItemFacts.Create;
  try
    CheckText('sale without a name', SaleItemName(Facts, '71198:30:1', Quality), 'Item 71198 (no name yet)');
    CheckText('writ without a name', SaleItemName(Facts, WRIT + '78000', Quality), 'Sealed writ 119694 (no name yet), 8 vouchers');

    // The items on the Sales page are asked for first, and without TTC too.
    Market := BuildMarket(nil, nil, nil, Facts, ['71198:30:1', WRIT + '78000', '71198:30:1']);
    CheckText('names wanted for sold items', string.Join(' ', Market.Wanted), '71198:30:1 119694:5:1 w' + WRIT + '78000');
    CheckNumber('  open', Market.Open, 3);

    Facts.AddAnswer('71198:30:1;5;1;0;0;2;1;Rough Maple', IsNew);
    Facts.AddAnswer('119694:5:1;2000;60;0;0;4;1;Master Clothier Writ', IsNew);
    Facts.AddAnswer('w' + WRIT + '78000;Bracers of Tests', IsNew);
    CheckText('sale with a name', SaleItemName(Facts, '71198:30:1', Quality), 'Rough Maple');
    CheckText('  quality', QualityName(Quality), 'Fine');
    CheckText('writ with a name', SaleItemName(Facts, WRIT + '78000', Quality), 'Master Clothier Writ: Bracers of Tests, 8 vouchers');
    CheckText('  half a voucher rounds down', SaleItemName(Facts, WRIT + '15000', Quality), 'Master Clothier Writ: Bracers of Tests, 1 voucher');
    CheckText('no quality', QualityName(0), '');
  finally
    Facts.Free;
  end;
  CheckNumber('received', ReceivedGold(2500), 2325);
  CheckNumber('  small price', ReceivedGold(100), 93);
end;

// The Sales page: everything it asks the database, on a database made here.
procedure TestSalesPage(const AFolder: string);
var
  Data: TDataModuleMain;
  Page: TDataModuleSales;
  Facts: TItemFacts;
  Filter: TSalesFilter;
  Totals: TSalesTotals;
  Guilds: TStringList;
  IsNew: Boolean;
  FileName: string;
  Today: TDateTime;
  Lines: TArray<string>;
  ExportName: string;
  GuildName: TFunc<Int64, string>;
  GuildPlace: TFunc<Int64, Integer>;
  FirstGuild: Int64;
  Count, Waiting: Integer;

  procedure AddSale(ASoldAt: TDateTime; const AItemKey: string; AQuantity, APrice, AGuildId, AOwn: Integer; const ABuyer: string = 'Buyer.One');
  begin
    Data.UniConnection.ExecSQL(Format('INSERT INTO sales (server, event_id, guild_id, sale_time, item_id, item_key, quantity, price, tax, own, ' +
      'seller, buyer) VALUES (''4000'', %d, %d, %d, 1, ''%s'', %d, %d, 0, %d, ''Seller%d'', ''%s'')', [APrice, AGuildId,
      DateTimeToUnix(ASoldAt, False), AItemKey, AQuantity, APrice, AOwn, AGuildId, ABuyer]));
  end;

  function Items(const ASearch: string; AOnlyUnnamed: Boolean; const ASortField: string; ADescending: Boolean): string;
  begin
    Result := '';
    Page.ShowItems(ASearch, AOnlyUnnamed, ASortField, ADescending);
    while not Page.UniQueryItems.Eof do
    begin
      Result := Result + Page.FieldItemId.AsString + ' ';
      Page.UniQueryItems.Next;
    end; // while not Page.UniQueryItems.Eof do
    Page.UniQueryItems.First;
  end;

  function Shown(const ASortField: string; ADescending: Boolean): string;
  begin
    Result := '';
    Page.ShowSales(Filter, ASortField, ADescending);
    while not Page.UniQuerySales.Eof do
    begin
      Result := Result + Page.FieldPrice.AsString + ' ';
      Page.UniQuerySales.Next;
    end; // while not Page.UniQuerySales.Eof do
    Page.UniQuerySales.First;
  end;

begin
  FileName := TPath.Combine(AFolder, 'page\sales.db');
  Today := EncodeDate(2026, 12, 23) + EncodeTime(18, 0, 0, 0);
  GuildName :=
    function(AGuildId: Int64): string
    begin
      Result := 'alpha';
      if AGuildId = 1 then
        Result := 'I''Beta';
    end;
  FirstGuild := 1;
  GuildPlace :=
    function(AGuildId: Int64): Integer
    begin
      Result := 0;
      if AGuildId <> FirstGuild then
        Result := MaxInt;
    end;
  Facts := TItemFacts.Create;
  Guilds := TStringList.Create;
  Data := TDataModuleMain.Create(nil);
  Page := TDataModuleSales.Create(nil);
  try
    Data.OpenDatabase(FileName);
    Page.OpenDatabase(FileName);
    Filter := Default(TSalesFilter);
    CheckText('sales page: empty database', Shown('sold_at', True), '');
    CheckNumber('  totals', Page.Totals(Filter).Price, 0);

    Facts.AddAnswer('1:30:1;5;1;0;0;1;1;Rough Maple', IsNew);
    Facts.AddAnswer('2:30:1;5;1;0;0;5;1;Knight''s Sword: 50% & more', IsNew);
    Facts.AddAnswer('3:30:1;5;1;0;0;1;1;rough oak', IsNew);
    AddSale(Today - 0.5, '1:30:1', 200, 2500, 1, 1);
    AddSale(Today - 1, '2:30:1', 1, 100, 2, 1);
    AddSale(Today - 10, '3:30:1', 200, 143, 1, 1);
    AddSale(Today - 100, '1:30:1', 1, 8000, 2, 0, 'Buyer-Two');
    CheckNumber('names stored', Data.StoreNames(Facts, GuildName, GuildPlace), 5);
    CheckNumber('  and only when they change', Data.StoreNames(Facts, GuildName, GuildPlace), 0);
    CheckText('sold items, own first', string.Join(' ', Data.SoldItemKeys), '1:30:1 2:30:1 3:30:1');

    CheckText('newest first', Shown('sold_at', True), '2500 100 143 8000 ');
    // 2,325 gold for 2,500 is what a real mail held.
    CheckText('  item', Page.FieldItemName.DisplayText, 'Rough Maple');
    CheckText('  quality', Page.FieldQualityName.DisplayText, 'Normal');
    CheckText('  price', Page.FieldPrice.DisplayText, '2,500');
    CheckText('  per unit', Page.FieldPerUnit.DisplayText, '13');
    CheckText('  received', Page.FieldReceived.DisplayText, '2,325');
    CheckText('  guild', Page.FieldGuildName.DisplayText, 'I''Beta');
    Check('  time', Abs(Page.FieldSoldAt.AsDateTime - (Today - 0.5)) < 1 / SecsPerDay, Page.FieldSoldAt.DisplayText);
    CheckText('oldest first', Shown('sold_at', False), '8000 143 100 2500 ');
    CheckText('  what others received is not shown', Page.FieldReceived.DisplayText, '');
    CheckText('by item, same name newest first', Shown('item_name', False), '100 2500 8000 143 ');
    CheckText('by quality', Shown('quality_name', True), '100 2500 143 8000 ');
    CheckText('by quantity', Shown('quantity', True), '2500 143 100 8000 ');
    CheckText('by price', Shown('price', True), '8000 2500 143 100 ');
    CheckText('by price per unit', Shown('per_unit', False), '143 2500 100 8000 ');
    CheckText('  under one gold', Page.FieldPerUnit.DisplayText, '< 1');
    CheckText('by received', Shown('received', True), '2500 143 100 8000 ');
    CheckText('by guild, whatever the case', Shown('guild_name', False), '100 8000 2500 143 ');

    Totals := Page.Totals(Filter);
    CheckNumber('totals: sales', Totals.Sales, 4);
    CheckNumber('  gold', Totals.Price, 10743);
    CheckNumber('  own sales', Totals.OwnSales, 3);
    CheckNumber('  own gold', Totals.OwnPrice, 2743);
    CheckNumber('  received', Totals.Received, 2325 + 93 + 133);

    Filter.Since := PeriodStart(spToday, Today);
    CheckText('today', Shown('sold_at', True), '2500 ');
    Filter.Since := PeriodStart(spLast7Days, Today);
    CheckText('last 7 days', Shown('sold_at', True), '2500 100 ');
    Filter.Since := PeriodStart(spLast30Days, Today);
    CheckText('last 30 days', Shown('sold_at', True), '2500 100 143 ');
    Filter.Since := PeriodStart(spAll, Today);
    CheckText('all', Shown('sold_at', True), '2500 100 143 8000 ');
    Filter.GuildId := 2;
    CheckText('one guild', Shown('sold_at', True), '100 8000 ');
    Filter.OnlyOwn := True;
    CheckText('  only own sales', Shown('sold_at', True), '100 ');
    Filter.GuildId := 0;
    CheckText('only own sales', Shown('sold_at', True), '2500 100 143 ');
    Filter.OnlyOwn := False;
    Filter.Search := '  ROUGH ';
    CheckText('search', Shown('sold_at', True), '2500 143 8000 ');
    Filter.Search := 'maple rough';
    CheckText('search for two words', Shown('sold_at', True), '2500 8000 ');
    CheckNumber('  totals', Page.Totals(Filter).Price, 10500);
    Filter.Search := 'knight''s 50% & sword:';
    CheckText('search with signs that mean something in SQL', Shown('sold_at', True), '100 ');
    CheckNumber('  totals', Page.Totals(Filter).Price, 100);
    Filter.Search := 'buyer-two';
    CheckText('search for a buyer', Shown('sold_at', True), '8000 ');
    Filter.Search := '@SELLER1 maple';
    CheckText('search for a seller and an item', Shown('sold_at', True), '2500 ');
    CheckNumber('  totals', Page.Totals(Filter).Price, 2500);
    CheckText('  shown as an account', Page.FieldSeller.DisplayText + ' ' + Page.FieldBuyer.DisplayText, '@Seller1 @Buyer.One');
    Filter.Search := '';
    CheckText('by buyer', Shown('buyer', False), '8000 2500 100 143 ');
    CheckText('by seller', Shown('seller', True), '100 8000 2500 143 ');
    Filter.Search := '%';
    CheckText('  a percent sign is just that', Shown('sold_at', True), '100 ');

    Page.ListGuilds(Guilds);
    CheckText('guilds in the order of the game''s menu', Guilds.CommaText, 'I''Beta,alpha');
    CheckNumber('  with their id', NativeInt(Guilds.Objects[0]), 1);
    FirstGuild := 2;
    CheckNumber('  another order is stored', Data.StoreNames(Facts, GuildName, GuildPlace), 2);
    Guilds.Clear;
    Page.ListGuilds(Guilds);
    CheckText('  and shown', Guilds.CommaText, 'alpha,I''Beta');

    // The page stays open while the worker writes.
    Filter.Search := '';
    Page.ShowSales(Filter, 'sold_at', True);
    AddSale(Today, '4:30:1', 1, 7, 1, 0);
    CheckNumber('writing while the page is open', Data.StoreNames(Facts, GuildName, GuildPlace), 1);
    CheckText('  shown the next time', Shown('sold_at', True), '7 2500 100 143 8000 ');
    CheckText('  item without a name', Page.FieldItemName.DisplayText, 'Item 4 (no name yet)');

    // The item list
    CheckText('items: most sold first', Items('', False, 'sales', True), '1 4 2 3 ');
    CheckText('  sales', Page.FieldSales.DisplayText + ' ' + Page.FieldLastSoldAt.DisplayText, '2 ' + Page.FieldLastSoldAt.DisplayText);
    CheckText('  state', Page.FieldStateName.DisplayText, 'Named');
    CheckText('  without a name', Items('', True, 'item_name', False), '4 ');
    CheckText('    state', Page.FieldStateName.DisplayText, 'Waiting for the game');
    Page.CountItems('', False, Count, Waiting);
    CheckNumber('  count', Count, 4);
    CheckNumber('  waiting', Waiting, 1);
    CheckText('  search', Items('rough', False, 'item_name', False), '1 3 ');
    CheckText('  queue for the game', string.Join(' ', Data.WaitingItemKeys), '4:30:1');
    CheckNumber('items of a site: added once', Data.StoreItems(Facts, ['7:363:50', '1:30:1', '7:363:50']), 1);
    CheckNumber('  and kept when the site drops them', Data.StoreItems(Facts, nil), 0);
    CheckText('  in the queue too', string.Join(' ', Data.WaitingItemKeys), '4:30:1 7:363:50');
    Facts.AddAnswer('7:363:50;5;1;18;2;4;210;Odd Hat', IsNew);
    Facts.AddAnswer('8:30:1;0;0;0;0;0;0;', IsNew);
    CheckNumber('  named, and one the game does not know', Data.StoreItems(Facts, ['8:30:1']), 2);
    CheckText('  no longer in the queue', string.Join(' ', Data.WaitingItemKeys), '4:30:1');
    Items('hat', False, 'level_name', True);
    CheckText('  level and quality', Page.FieldLevelName.DisplayText + ' ' + Page.FieldListQualityName.DisplayText, 'CP 160 Epic');
    CheckText('  never sold', Page.FieldLastSoldAt.DisplayText, '');
    CheckText('  by state', Items('', True, 'state_name', True), '8 4 ');
    CheckText('    unknown', Page.FieldStateName.DisplayText, 'Unknown to the game');
    Data.OpenDatabase(FileName);
    CheckNumber('  all there after opening again', Data.StoreItems(Facts, nil), 0);
    CheckNumber('    number', Data.ItemCount, 6);
    Data.UniConnection.ExecSQL('INSERT INTO items (item_key, item_id, name, quality, level, special_type, item_type, trait, armor_weight, ' +
      'name_state, sales, last_sold, first_seen) WITH RECURSIVE n(i) AS (SELECT 1000 UNION ALL SELECT i + 1 FROM n WHERE i < 5999) ' +
      'SELECT ''many:'' || i, i, ''Many '' || i, 1, 1, 0, 0, 0, 0, 1, 0, 0, 0 FROM n');
    Page.ShowItems('many', False, 'item_id', False);
    CheckNumber('  a long list is shown whole', Page.UniQueryItems.RecordCount, 5000);
    Page.UniQueryItems.Last;
    CheckText('    to its end', Page.FieldListName.DisplayText, 'Many 5999');
    Data.UniConnection.ExecSQL('DELETE FROM items WHERE item_key LIKE ''many:%''');

    // Export: what the page shows, in its order.
    Data.UniConnection.ExecSQL('UPDATE items SET name = ''Röugh, "Red" Maple'' WHERE item_key = ''4:30:1''');
    ExportName := TPath.Combine(AFolder, 'page\sales.csv');
    Page.ShowSales(Filter, 'sold_at', True);
    Page.UniQuerySales.Next;
    CheckNumber('export: all that is shown', Page.ExportSales(ExportName), 5);
    CheckNumber('  the grid stays where it was', Page.FieldPrice.AsLargeInt, 2500);
    CheckText('  marked as UTF-8', IntToHex(TFile.ReadAllBytes(ExportName)[0]) + IntToHex(TFile.ReadAllBytes(ExportName)[1]), 'EFBB');
    Lines := TFile.ReadAllLines(ExportName, TEncoding.UTF8);
    CheckText('  headings', Lines[0], 'Sold,Item,Quality,Quantity,Price,Price per unit,Received,Guild,Seller,Buyer,My sale');
    CheckText('  comma, quotes and umlaut in a name', Lines[1], '2026-12-23 18:00:00,"Röugh, ""Red"" Maple",,1,7,7,,I''Beta,Seller1,Buyer.One,No');
    CheckText('  an own sale', Lines[2], '2026-12-23 06:00:00,Rough Maple,Normal,200,2500,12.5,2325,I''Beta,Seller1,Buyer.One,Yes');
    CheckNumber('  a line for each', Length(Lines), 6);
    Filter.OnlyOwn := True;
    Page.ShowSales(Filter, 'price', False);
    Page.ExportSales(ExportName);
    CheckNumber('  the filter counts, and the file is replaced', Length(TFile.ReadAllLines(ExportName)),
      Page.Totals(Filter).Sales + 1);
  finally
    Page.Free;
    Data.Free;
    Guilds.Free;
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
  ItemFacts: TItemFacts;
  Answers: TStringList;
  Unread: Integer;
  Content: TPriceFileContent;
  Column: string;
begin
  Now64 := DateTimeToUnix(Now, False);
  FileName := TPath.Combine(AFolder, '4000_1_1_610555.dat');
  TFile.WriteAllBytes(FileName, SampleFile(Now64));
  TDirectory.CreateDirectory(TPath.Combine(AFolder, 'AddOns\AdvancedTrader'));
  TFile.WriteAllText(TPath.Combine(AFolder, 'AddOns\AdvancedTrader\AdvancedTrader.txt'),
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
    CheckText('the own sale is asked for first', Data.SoldItemKeys[0], '71198:30:1');
    CheckNumber('guild count', Data.CountGuildSales('4000', 610555), 4);

    // Everything still there after closing and opening again.
    Data.OpenDatabase(TPath.Combine(AFolder, 'db\sales.db'));
    Stored := Data.StoreSales(History, Facts);
    CheckNumber('after reopening: nothing new', Stored.Added, 0);
    CheckNumber('  own mark kept', Stored.MarkedOwn, 0);

    CheckNumber('other events stored', Data.StoreEvents(History), 4);
    CheckNumber('  and only once', Data.StoreEvents(History), 0);

    // A database of the first version has neither the game's answers nor names, and only the numbers of a sale.
    for Column in ['event_type', 'seller_number', 'seller', 'buyer_number', 'buyer', 'enchantment_id', 'enchantment_subtype', 'enchantment_level'] do
      Data.UniConnection.ExecSQL('ALTER TABLE sales DROP COLUMN ' + Column);
    Data.UniConnection.ExecSQL('DROP TABLE guild_events');
    Data.UniConnection.ExecSQL('DROP TABLE items');
    Data.UniConnection.ExecSQL('DROP TABLE item_facts');
    Data.UniConnection.ExecSQL('DROP TABLE guild_names');
    Data.UniConnection.ExecSQL('PRAGMA user_version = 1');
    Data.OpenDatabase(TPath.Combine(AFolder, 'db\sales.db'));
    CheckNumber('first version database: sales kept', Data.CountGuildSales('4000', 610555), 4);
    Stored := Data.StoreSales(History, Facts);
    CheckNumber('  completed from the game''s file', Stored.Completed, 4);
    CheckNumber('  nothing added', Stored.Added, 0);
    CheckNumber('  done once', Data.StoreSales(History, Facts).Completed, 0);
    CheckNumber('  events', Data.StoreEvents(History), 4);
    Data.UniQueryGuildCount.SQL.Text := 'SELECT COUNT(*) FROM sales WHERE seller = ''Zoë'' AND buyer = ''Buyer'' AND buyer_number = 12 ' +
      'AND enchantment_id = 45870 AND :server <> '''' AND :guild_id > 0';
    CheckNumber('  with names and enchantment', Data.CountGuildSales('4000', 610555), 1);
    ItemFacts := TItemFacts.Create;
    Answers := TStringList.Create;
    try
      Answers.Text := '71198:30:1;5;1;0;0;1;1;Rough Maple'#10'nonsense'#10'w119694:5:1:28:194:4:48:16:26:78000;Bracers';
      CheckNumber('answers stored', Data.StoreItemFacts(Answers, ItemFacts, Unread), 2);
      CheckNumber('  not understood', Unread, 1);
      CheckNumber('same answers again', Data.StoreItemFacts(Answers, ItemFacts, Unread), 0);
      ItemFacts.Free;
      ItemFacts := TItemFacts.Create;
      Data.LoadItemFacts(ItemFacts);
      CheckNumber('answers loaded', ItemFacts.Items.Count + ItemFacts.Writs.Count, 2);
      Check('names for the Sales page after the upgrade', Data.StoreNames(ItemFacts,
        function(AGuildId: Int64): string
        begin
          Result := 'Guild';
        end,
        function(AGuildId: Int64): Integer
        begin
          Result := 0;
        end) > 1);
    finally
      Answers.Free;
      ItemFacts.Free;
    end;

    Calculator := TPriceCalculator.Create;
    try
      CheckNumber('sales of the last hour', Data.CollectSales(Now64 - 3600, Calculator), 2);
      Data.CollectSales(Now64 - 7200, Calculator);
      Prices := Calculator.Calculate;
    finally
      Calculator.Free;
    end;
    ItemFacts := TItemFacts.Create;
    try
      Content.Region := 'NA';
      Content.Market := BuildMarket(Prices, nil, nil, ItemFacts);
    finally
      ItemFacts.Free;
    end;
    Check('price file written', WritePriceFile(AFolder, Content, Now));
    Check('same prices: file left alone', not WritePriceFile(AFolder, Content, Now + 1));
    PriceName := TPath.Combine(AFolder, 'AddOns\AdvancedTraderData\Prices.lua');
    Text := TFile.ReadAllText(PriceName, TEncoding.UTF8);
    Check('no byte order mark', TFile.ReadAllBytes(PriceName)[0] = Ord('-'));
    Check('price line', Text.Contains('p["71198:30:1"]="Pg51'), Text);
    Text := TFile.ReadAllText(TPath.Combine(AFolder, 'AddOns\AdvancedTraderData\AdvancedTraderData.addon'));
    Check('API version taken from AdvancedTrader', Text.Contains('## APIVersion: 101060 101061'));
    Check('no temporary file left', Length(TDirectory.GetFiles(TPath.Combine(AFolder, 'AddOns\AdvancedTraderData'))) = 2);
  finally
    Data.Free;
    History.Free;
    Facts.Free;
  end;
end;

const
  STAND_IN = '-standin';

// This program, copied and started again as one of the sites' programs: -standin <what to do> <file to write>
procedure ActAsSiteClient(const AAction, AFileName: string);
const
  LIFE_MS = 20000; // ends by itself if a test fails to close it
var
  Client: TSiteClient;
begin
  if AAction = 'launch' then // like ESO-Hub's program: starts the real one and ends
  begin
    Client := Default(TSiteClient);
    Client.FileName := ParamStr(0);
    Client.Parameters := STAND_IN + ' update "' + AFileName + '"';
    TRunningClient.Create(Client).Free;
    Exit;
  end; // if AAction = 'launch' then
  Sleep(300);
  if AAction = 'update' then
    TFile.WriteAllText(AFileName, SAMPLE_TTC);
  if AAction <> 'end' then
    Sleep(LIFE_MS);
end;

procedure TestSiteClients(const AFolder: string);
const
  OLD = 21 * 60 * 60;
var
  Log: TTraderLog;
  RealTimes: TSiteClientTimes;
  Yesterday: Int64;
  Lines: string;

  function StandIn(const AName, AAction: string): TSiteClient;
  begin
    Result.Site := AName;
    Result.PriceFolder := TPath.Combine(AFolder, AName);
    Result.FileName := TPath.Combine(Result.PriceFolder, 'Client\Client.exe');
    Result.Parameters := Format('%s %s "%s"', [STAND_IN, AAction, TPath.Combine(Result.PriceFolder, 'PriceTableNA.lua')]);
    TDirectory.CreateDirectory(TPath.GetDirectoryName(Result.FileName));
    TFile.WriteAllText(TPath.Combine(Result.PriceFolder, 'PriceTableNA.lua'), 'old');
    TFile.Copy(ParamStr(0), Result.FileName);
  end;

  // Returns how often new files were reported.
  function RunToEnd(ARefresh: TSiteRefresh): Integer;
  var
    Started: UInt64;
  begin
    Result := 0;
    Started := TThread.GetTickCount64;
    while ARefresh.Active and (TThread.GetTickCount64 - Started < 10000) do
    begin
      Sleep(50);
      if ARefresh.Step then
        Inc(Result);
    end; // while ARefresh.Active and ...
    Lines := string.Join(#10, Log.TakeLines);
  end;

  procedure TestOne(const AName, AAction, AWanted: string; ANewFiles: Integer);
  var
    Client: TSiteClient;
    Refresh: TSiteRefresh;
  begin
    Client := StandIn(AName, AAction);
    Refresh := TSiteRefresh.Create(Log, [Client]);
    try
      Refresh.StartIfOld(AName, DateTimeToUnix(Now, False) - 19 * 60 * 60);
      Check(AName + ': 19 hours is not old', not Refresh.Active);
      Refresh.StartIfOld('Another site', 0);
      Check(AName + ': only its own site', not Refresh.Active);
      Refresh.StartIfOld(AName, Yesterday);
      Check(AName + ': started', Refresh.Active and Client.IsRunning);
      CheckNumber(AName + ': new files', RunToEnd(Refresh), ANewFiles);
      Check(AName + ': log', Lines.Contains(AWanted), Lines);
      Sleep(100);
      Check(AName + ': nothing left running', (not Refresh.Active) and (not Client.IsRunning));
      Refresh.StartIfOld(AName, Yesterday);
      Check(AName + ': not again right away', not Refresh.Active);
    finally
      Refresh.Free;
    end;
  end;

var
  Client, Game: TSiteClient;
  Refresh: TSiteRefresh;
  Other: TRunningClient;
  Watch: TGameWatch;
begin
  RealTimes := TSiteRefresh.Times;
  TSiteRefresh.Times.LeastRunMs := 1200;
  TSiteRefresh.Times.SettleMs := 300;
  TSiteRefresh.Times.MostRunMs := 2500;
  Yesterday := DateTimeToUnix(Now, False) - OLD;
  Log := TTraderLog.Create;
  try
    TestOne('updates', 'update', 'it has been closed', 1);
    TestOne('launcher', 'launch', 'it has been closed', 1);
    TestOne('nothing new', 'wait', 'had nothing new; it has been closed', 0);
    TestOne('ends', 'end', 'it has ended by itself', 0);

    // Somebody else's is left alone.
    Client := StandIn('others', 'wait');
    Other := TRunningClient.Create(Client);
    Refresh := TSiteRefresh.Create(Log, [Client]);
    try
      Refresh.StartIfOld('others', Yesterday);
      Refresh.StartIfOld('others', Yesterday);
      Check('running already: not started again', not Refresh.Active);
      Lines := string.Join(#10, Log.TakeLines);
      Check('  told once', Lines.Contains('already running') and (Lines.IndexOf('already running') = Lines.LastIndexOf('already running')), Lines);
      FreeAndNil(Refresh);
      Check('  and not closed', not Other.HasEnded);
    finally
      Refresh.Free;
      Other.Quit;
      Other.Free;
    end;

    // Closing the client also closes what it has started.
    Client := StandIn('client closed', 'wait');
    Refresh := TSiteRefresh.Create(Log, [Client]);
    Refresh.StartIfOld('client closed', 0);
    Check('no prices at all: started', Client.IsRunning);
    Refresh.Free;
    Sleep(200);
    Check('  closed together with the client', not Client.IsRunning);

    // The start of the game: once per start, whatever the age of the prices.
    Client := StandIn('game start', 'wait');
    Game := StandIn('game', 'wait');
    TGameWatch.GameFileName := 'attests-game.exe';
    Game.FileName := TPath.Combine(AFolder, TGameWatch.GameFileName);
    TFile.Copy(ParamStr(0), Game.FileName);
    Refresh := TSiteRefresh.Create(Log, [Client]);
    Watch := TGameWatch.Create;
    try
      Check('game not running', not Watch.HasStarted);
      Other := TRunningClient.Create(Game);
      Check('game started: noticed', Watch.HasStarted);
      Check('  once', not Watch.HasStarted);
      FreeAndNil(Watch);
      Watch := TGameWatch.Create;
      Check('  not when it was running before', not Watch.HasStarted);
      Refresh.StartForGame;
      Check('  the site''s program is started', Client.IsRunning);
      CheckNumber('  nothing new', RunToEnd(Refresh), 0);
      Check('  no next try announced', Lines.Contains('The game has started; starting the program of game start') and
        Lines.Contains('had nothing new') and (not Lines.Contains('The next try')), Lines);
      Other.Quit;
      Other.Free;
      Sleep(200);
      Check('game closed', not Watch.HasStarted);
      Other := TRunningClient.Create(Game);
      Check('game started again: noticed', Watch.HasStarted);
      Refresh.StartForGame;
      Check('  and the site''s program again, although it had just run', Refresh.Active);
    finally
      Watch.Free;
      Refresh.Free;
      Other.Quit;
      Other.Free;
    end;

    Client.FileName := TPath.Combine(AFolder, 'not there.exe');
    Refresh := TSiteRefresh.Create(Log, [Client]);
    Refresh.StartIfOld(Client.Site, 0);
    Refresh.StartForGame;
    Check('not installed: nothing happens', not Refresh.Active);
    Refresh.Free;
  finally
    Log.Free;
    TSiteRefresh.Times := RealTimes;
  end;
end;

// The worker notices that there are no prices, has them fetched, and reads them before the program is closed.
procedure TestWorkerRefresh(const AFolder: string);
var
  Live, Lines, Text: string;
  Log: TTraderLog;
  Worker: TTraderWorker;
  Client: TSiteClient;
  RealTimes: TSiteClientTimes;
  Started: UInt64;
begin
  Live := TPath.Combine(AFolder, 'live');
  TDirectory.CreateDirectory(TPath.Combine(Live, 'GuildHistory'));
  Client := TtcClient(Live);
  TDirectory.CreateDirectory(TPath.GetDirectoryName(Client.FileName));
  TFile.Copy(ParamStr(0), Client.FileName);
  Client.Parameters := Format('%s update "%s"', [STAND_IN, TtcPriceFile(Live, 'NA')]);
  TFile.WriteAllText(TtcNameFile(Live), SAMPLE_NAMES);

  RealTimes := TSiteRefresh.Times;
  TSiteRefresh.Times.LeastRunMs := 3500;
  TSiteRefresh.Times.SettleMs := 300;
  Log := TTraderLog.Create;
  Log.Verbose := True;
  Worker := TTraderWorker.Create(Log, Live, TPath.Combine(AFolder, 'sales.db'), [Client]);
  try
    Lines := '';
    Started := TThread.GetTickCount64;
    repeat
      Sleep(50);
      Lines := Lines + string.Join(#10, Log.TakeLines) + #10;
    until Lines.Contains('is done; it has been closed') or (TThread.GetTickCount64 - Started > 12000);
    for Text in ['There are no prices of Tamriel Trade Centre; starting', 'has brought new prices', 'Tamriel Trade Centre: ',
      'is done; it has been closed'] do
    begin
      Check('worker fetches prices: ' + Text, Lines.Contains(Text), Lines);
      Lines := Lines.Substring(Lines.IndexOf(Text)); // in this order
    end; // for Text in ... do
    Sleep(100);
    Check('  nothing left running', not Client.IsRunning);
  finally
    Worker.Free;
    Log.Free;
    TSiteRefresh.Times := RealTimes;
  end;
end;

// The worker notices the game and runs the site's program, although the prices are new.
procedure TestWorkerGameStart(const AFolder: string);
var
  Live, Lines: string;
  Log: TTraderLog;
  Worker: TTraderWorker;
  Client, Game: TSiteClient;
  RunningGame: TRunningClient;
  RealTimes: TSiteClientTimes;

  function WaitForLine(const AText: string; ATimeoutMs: Cardinal): Boolean;
  var
    Started: UInt64;
  begin
    Started := TThread.GetTickCount64;
    repeat
      Lines := Lines + string.Join(#10, Log.TakeLines) + #10;
      Result := Lines.Contains(AText);
      if not Result then
        Sleep(50);
    until Result or (TThread.GetTickCount64 - Started > ATimeoutMs);
  end;

begin
  Live := TPath.Combine(AFolder, 'live');
  TDirectory.CreateDirectory(TPath.Combine(Live, 'GuildHistory'));
  Client := TtcClient(Live);
  TDirectory.CreateDirectory(TPath.GetDirectoryName(Client.FileName));
  TFile.Copy(ParamStr(0), Client.FileName);
  Client.Parameters := Format('%s update "%s"', [STAND_IN, TtcPriceFile(Live, 'NA')]);
  TFile.WriteAllText(TtcNameFile(Live), SAMPLE_NAMES);
  TFile.WriteAllText(TtcPriceFile(Live, 'NA'), StringReplace(SAMPLE_TTC, '1700000001', IntToStr(DateTimeToUnix(Now, False)), []));
  TGameWatch.GameFileName := 'attests-worker-game.exe';
  Game := Client;
  Game.FileName := TPath.Combine(AFolder, TGameWatch.GameFileName);
  Game.Parameters := STAND_IN + ' wait';
  TFile.Copy(ParamStr(0), Game.FileName);

  RealTimes := TSiteRefresh.Times;
  TSiteRefresh.Times.LeastRunMs := 1500;
  TSiteRefresh.Times.SettleMs := 300;
  RunningGame := nil;
  Lines := '';
  Log := TTraderLog.Create;
  Worker := TTraderWorker.Create(Log, Live, TPath.Combine(AFolder, 'sales.db'), [Client], [stGameStart]);
  try
    Check('worker, game start: watching', WaitForLine('Watching', 5000), Lines);
    Check('  nothing started before', not Client.IsRunning);
    RunningGame := TRunningClient.Create(Game);
    Check('  game noticed', WaitForLine('The game has started; starting the program of Tamriel Trade Centre', 8000), Lines);
    Check('  new prices read', WaitForLine('has brought new prices', 5000), Lines);
    Check('  program closed', WaitForLine('is done; it has been closed', 8000), Lines);
    Lines := '';
    Check('  not started again while the game runs', (not WaitForLine('The game has started', 7000)) and (not RunningGame.HasEnded), Lines);
  finally
    Worker.Free;
    if Assigned(RunningGame) then
      RunningGame.Quit;
    RunningGame.Free;
    Log.Free;
    TSiteRefresh.Times := RealTimes;
  end;
end;

// The real programs. They are started exactly as the client does it; only the prices count as old.
procedure RunRealSites(const ALiveFolder: string);
var
  Log: TTraderLog;
  Refresh: TSiteRefresh;
  Started: UInt64;
  Line: string;
  Before, After: HWND;
begin
  Log := TTraderLog.Create;
  Log.Verbose := True;
  Refresh := TSiteRefresh.Create(Log, [EsoHubClient(ALiveFolder), TtcClient(ALiveFolder)]);
  try
    Before := GetForegroundWindow;
    Refresh.StartIfOld(SITE_ESO_HUB, DateTimeToUnix(Now, False) - 21 * 60 * 60);
    Refresh.StartIfOld(SITE_TTC, DateTimeToUnix(Now, False) - 21 * 60 * 60);
    Started := TThread.GetTickCount64;
    repeat
      Sleep(1000);
      Refresh.Step;
      for Line in Log.TakeLines do
        Writeln(Line);
      After := GetForegroundWindow;
      if After <> Before then
        Writeln('  window in front changed after ', TThread.GetTickCount64 - Started, ' ms');
      Before := After;
    until not Refresh.Active;
    Sleep(500);
    Check('ESO-Hub closed', not EsoHubClient(ALiveFolder).IsRunning);
    Check('Tamriel Trade Centre closed', not TtcClient(ALiveFolder).IsRunning);
  finally
    Refresh.Free;
    Log.Free;
  end;
end;

// The whole program without its window: files of the game and the sites change, and the price file follows.
procedure TestWorker(const AFolder: string);
const
  TIMEOUT_MS = 15000;
var
  Live, PriceName, HubName: string;
  Log: TTraderLog;
  Worker: TTraderWorker;
  Lines: string;
  Triggers, SalesVersion: Integer;
  Page: TDataModuleSales;
  Filter: TSalesFilter;

  procedure WriteFile(const AName, AText: string);
  begin
    TDirectory.CreateDirectory(TPath.GetDirectoryName(TPath.Combine(Live, AName)));
    TFile.WriteAllBytes(TPath.Combine(Live, AName), TEncoding.UTF8.GetBytes(AText));
  end;

  // Any change in the history folder makes the worker look at everything.
  procedure Trigger;
  begin
    Inc(Triggers);
    WriteFile('GuildHistory\note' + IntToStr(Triggers) + '.txt', '');
  end;

  function PriceFile: string;
  begin
    Result := '';
    if TFile.Exists(PriceName) then
      Result := TEncoding.UTF8.GetString(LoadSharedFile(PriceName));
  end;

  procedure WaitFor(const AWhat, AText: string; AInLog: Boolean);
  var
    Started: UInt64;
    Found: Boolean;
  begin
    Started := TThread.GetTickCount64;
    repeat
      Lines := Lines + string.Join(#10, Log.TakeLines);
      if AInLog then
        Found := Lines.Contains(AText)
      else
        Found := PriceFile.Contains(AText);
      if not Found then
        Sleep(50);
    until Found or (TThread.GetTickCount64 - Started > TIMEOUT_MS);
    Check('worker: ' + AWhat, Found, Lines);
  end;

begin
  Live := TPath.Combine(AFolder, 'live');
  PriceName := TPath.Combine(Live, 'AddOns\AdvancedTraderData\Prices.lua');
  HubName := 'AddOns\LibEsoHubPrices\PriceDataNA1.lua';
  Triggers := 0;
  Lines := '';
  WriteFile(HubName, SAMPLE_HUB);
  WriteFile('AddOns\LibEsoHubPrices\PriceDataEU1.lua', 'not ours');
  WriteFile('AddOns\TamrielTradeCentre\PriceTableNA.lua', SAMPLE_TTC);
  WriteFile('AddOns\TamrielTradeCentre\ItemLookUpTable_EN.lua', SAMPLE_NAMES);
  TDirectory.CreateDirectory(TPath.Combine(Live, 'GuildHistory'));
  TFile.WriteAllBytes(TPath.Combine(Live, 'GuildHistory\4000_1_1_610555.dat'), SampleFile(DateTimeToUnix(Now, False)));

  Log := TTraderLog.Create;
  Page := TDataModuleSales.Create(nil);
  Worker := TTraderWorker.Create(Log, Live, TPath.Combine(AFolder, 'worker\sales.db'));
  try
    WaitFor('prices at the start', 'p["71198:30:1"]="Pr59-58-60s120Hr58-60s120Ga', False);
    WaitFor('watching', 'Watching', True);
    Filter := Default(TSalesFilter);
    Page.OpenDatabase(TPath.Combine(AFolder, 'worker\sales.db'));
    SalesVersion := Worker.Status.SalesVersion;
    Check('worker: sales ready for the page', SalesVersion > 0);
    CheckNumber('  everyone''s', Page.Totals(Filter).Sales, 4);
    CheckNumber('  none is the user''s while the account is not known', Page.Totals(Filter).OwnSales, 0);
    WriteFile('SavedVariables\AdvancedTrader.lua', '["@Me"] = { ["itemFacts"] = { [1] = "' + SAMPLE_ANSWERS + '", } }');
    Trigger;
    WaitFor('TTC''s prices once the game has named the items', 'p["71198:30:1"]="Pr63.25-58-75s1603Tr60-75s1483Hr58-60s120Ga', False);
    Check('worker: sales change with the account', Worker.Status.SalesVersion > SalesVersion);
    CheckNumber('  own ones', Page.Totals(Filter).OwnSales, 1);
    Filter.OnlyOwn := True;
    Page.ShowSales(Filter, 'sold_at', True);
    CheckText('  item', Page.FieldItemName.AsString, 'Rough "Test" Maple');
    CheckText('  guild without a name', Page.FieldGuildName.AsString, 'Guild 610555');
    CheckNumber('  price', Page.FieldPrice.AsLargeInt, 2500);
    Check('  local time', Abs(Page.FieldSoldAt.AsDateTime - Now) < 5 / MinsPerDay, Page.FieldSoldAt.DisplayText);
    WriteFile(HubName, Copy(SAMPLE_HUB, 1, 400));
    Trigger;
    WaitFor('half a file is noticed', 'Could not read ESO-Hub', True);
    Check('worker: and the prices stay', PriceFile.Contains('p["71198:30:1"]="Pr63.25-58-75s1603Tr60-75s1483Hr58-60s120Ga'));
    WriteFile(HubName, StringReplace(SAMPLE_HUB, 'slsl:58', 'slsl:57', []));
    Trigger;
    WaitFor('new prices of a site', 'p["71198:30:1"]="Pr63-57-75s1603Tr60-75s1483Hr57-60s120Ga', False);
  finally
    Worker.Free;
    Page.Free;
    Log.Free;
  end;
end;

procedure TestRealFiles(const ALiveFolder, AFolder, AAnswerFile: string);
var
  FileName: string;
  History: THistoryFile;
  Data: TDataModuleMain;
  Facts: TAddonFacts;
  Stored: TStoreResult;
  Calculator: TPriceCalculator;
  Prices: TArray<TGuildPrice>;
  Started: UInt64;
  EsoHub: TEsoHubPrices;
  Ttc: TTtcPrices;
  ItemFacts: TItemFacts;
  Unread: Integer;
  Content: TPriceFileContent;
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
        CheckNumber('all other events stored', Data.StoreEvents(History), Length(History.Events));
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

    Started := TThread.GetTickCount64;
    EsoHub := TEsoHubPrices.Create;
    Ttc := TTtcPrices.Create;
    ItemFacts := TItemFacts.Create;
    try
      if AAnswerFile <> '' then
        Facts.LoadFromFile(AAnswerFile);
      Writeln('  answers about items: ', Facts.ItemAnswers.Count, ', new: ', Data.StoreItemFacts(Facts.ItemAnswers, ItemFacts, Unread),
        ', not understood: ', Unread);
      for FileName in EsoHubPriceFiles(ALiveFolder, Facts.Region) do
        EsoHub.LoadFromBytes(LoadSharedFile(FileName));
      Writeln('  ESO-Hub: ', EsoHub.Prices.Count, ' prices after ', TThread.GetTickCount64 - Started, ' ms');
      if TFile.Exists(TtcPriceFile(ALiveFolder, Facts.Region)) then
      begin
        Ttc.LoadPrices(LoadSharedFile(TtcPriceFile(ALiveFolder, Facts.Region)));
        Ttc.LoadNames(LoadSharedFile(TtcNameFile(ALiveFolder)));
      end; // if TFile.Exists(...) then
      Writeln('  TTC: ', Ttc.Prices.Count, ' prices after ', TThread.GetTickCount64 - Started, ' ms');
      Content.Region := Facts.Region;
      Content.Market := BuildMarket(Prices, EsoHub, Ttc, ItemFacts);
      Started := TThread.GetTickCount64;
      Writeln('  item list: ', Data.StoreItems(ItemFacts, Content.Market.Keys), ' item(s) stored after ', TThread.GetTickCount64 - Started, ' ms');
      Started := TThread.GetTickCount64;
      CheckNumber('item list: nothing to do the second time', Data.StoreItems(ItemFacts, Content.Market.Keys), 0);
      Writeln('    which took ', TThread.GetTickCount64 - Started, ' ms');
      WritePriceFile(TPath.Combine(AFolder, 'real'), Content, Now);
      Writeln(Format('  %d items (%d ESO-Hub, %d TTC, %d guilds), %d writ prices, %d open questions; written after %d ms to %s',
        [Length(Content.Market.Items), Content.Market.FromEsoHub, Content.Market.FromTtc, Content.Market.FromGuilds, Length(Content.Market.Writs),
        Content.Market.Open, TThread.GetTickCount64 - Started, TPath.Combine(AFolder, 'real\AddOns')]));
    finally
      ItemFacts.Free;
      Ttc.Free;
      EsoHub.Free;
    end;
  finally
    Data.Free;
    Facts.Free;
  end;
end;

var
  Folder, Part: string;

// -part <name> runs one part only, each in a folder of its own, so that the slow parts can run at the same time.
function Wanted(const APart: string): Boolean;
begin
  Result := (Part = '') or SameText(Part, APart);
end;

begin
  if ParamStr(1) = STAND_IN then
  begin
    ActAsSiteClient(ParamStr(2), ParamStr(3));
    Exit;
  end; // if ParamStr(1) = STAND_IN then
  ReportMemoryLeaksOnShutdown := True;
  if SameText(ParamStr(1), '-part') then
    Part := ParamStr(2);
  Folder := TPath.Combine(TPath.GetTempPath, 'attests' + Part);
  try
    if TDirectory.Exists(Folder) then
      TDirectory.Delete(Folder, True);
    TDirectory.CreateDirectory(Folder);
    if Wanted('data') then
    begin
      TestHistoryFile;
      TestPrices;
      TestFacts;
      TestSites;
      TestSaleNames;
      TestSalesPage(Folder);
      TestStoreAndPriceFile(Folder);
      TestWorker(Folder); // continues with the folder of the test before
    end; // if Wanted('data') then
    if Wanted('clients') then
      TestSiteClients(TPath.Combine(Folder, 'clients'));
    if Wanted('refresh') then
      TestWorkerRefresh(TPath.Combine(Folder, 'refresh'));
    if Wanted('game') then
      TestWorkerGameStart(TPath.Combine(Folder, 'game'));
    if (ParamCount = 2) and SameText(ParamStr(1), '-sites') then
      RunRealSites(ParamStr(2));
    if (ParamCount >= 2) and SameText(ParamStr(1), '-real') then
      TestRealFiles(ParamStr(2), Folder, ParamStr(3));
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
