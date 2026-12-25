unit Trader.Market;

{
  Trader.Market - puts ESO-Hub, Tamriel Trade Centre and the user's own guilds together, one line per item, and lists what the game has to name.

  Every line starts with the finished prices, so that the game only has to look them up.
}

interface

uses
  System.SysUtils, System.Generics.Collections, Trader.Prices, Trader.Sites, Trader.ItemFacts;

type
  TPriceLine = record
    Key: string;
    Value: string; // EncodeResult, then the sources one after the other, each as TSourcePrice.Encode gives it, then EncodeSpreads
  end;

  TMarket = record
    Items: TArray<TPriceLine>; // by item key, sorted
    // TTC's prices for sealed master writs, by WritQuestion, trait type (0 for none) and vouchers. TTC does not look at set and style, so these also
    // cover writs that nobody has listed before.
    Writs: TArray<TPriceLine>;
    Wanted: TArray<string>; // questions for the addon, the most traded items first
    Open: Integer; // all open questions; Wanted has the first of them
    Keys: TArray<string>; // every item of all sources, for the item list
    FromEsoHub, FromTtc, FromGuilds: Integer; // items with a price from this source
  end;

// The finished prices of an item, e.g. Pr722.5-640-800s1603: what they are based on, average, lowest, highest and the number of sales (s) or listings
// (l). One number stands for all three when they are the same. The basis is the first of these that any source has:
//   r suggested ranges: middle of the range middles, lowest low end, highest high end
//   a average sale prices of the sites
//   g the user's own guilds
//   l average asking prices; last, because they are usually far above real sales
// The sites are not weighted by their number of sales, because ESO-Hub's would drown out TTC's.
// NOTE: Price.lua has the same order for items that are not in the file.
function EncodeResult(const ATtc, AEsoHub: TSourcePrice; const AGuild: TGuildPrice): string;

// For the tooltip: average, lowest and highest of all sales and of all asking prices, e.g. |s171-39-900c123|l1200-39-15000c231. Every source counts the
// same for the average, as in EncodeResult; the guilds have sales only. Older versions of the addon ignore this part.
// NOTE: Price.lua blends in the same way for items that are not in the file.
function EncodeSpreads(const ATtc, AEsoHub: TSourcePrice; const AGuild: TGuildPrice): string;

// AEsoHub and ATtc may be nil.
// ASoldKeys: the items on the Sales page; the game is asked for their names first, in this order.
// AWaiting: items on the item list without a name. They are asked for last, unless they are among the others.
function BuildMarket(const AGuild: TArray<TGuildPrice>; AEsoHub: TEsoHubPrices; ATtc: TTtcPrices; AFacts: TItemFacts;
  const ASoldKeys: TArray<string> = nil; const AWaiting: TArray<string> = nil): TMarket;

implementation

uses
  System.Generics.Defaults, System.Math;

type
  TRankedKey = record
    Key: string;
    GuildSales: Integer;
    Count: Integer;
  end;

function EncodeResult(const ATtc, AEsoHub: TSourcePrice; const AGuild: TGuildPrice): string;
var
  Average, Lowest, Highest: Double;
  Sales, Listings: Integer;

  function Combine(AKind: TPriceKind): Boolean;
  var
    Source: TSourcePrice;
    Found: Integer;
  begin
    Found := 0;
    Average := 0;
    for Source in [ATtc, AEsoHub] do
      if Source.Kind = AKind then
      begin
        if (Found = 0) or (Source.Low < Lowest) then
          Lowest := Source.Low;
        if (Found = 0) or (Source.High > Highest) then
          Highest := Source.High;
        Average := Average + (Source.Low + Source.High) / 2;
        Inc(Found);
      end; // if Source.Kind = AKind then
    Result := Found > 0;
    if Result then
      Average := Average / Found;
  end;

  procedure AddCount(const ASource: TSourcePrice);
  begin
    if ASource.CountIsSales then
      Inc(Sales, ASource.Count)
    else
      Inc(Listings, ASource.Count);
  end;

var
  Basis: Char;
  AverageText, LowestText, HighestText: string;
begin
  Sales := 0;
  Listings := 0;
  Lowest := 0;
  Highest := 0;
  AddCount(ATtc);
  AddCount(AEsoHub);
  if Combine(pkSuggested) then
    Basis := 'r'
  else if Combine(pkAverage) then
    Basis := 'a'
  else if AGuild.Price > 0 then
  begin
    Basis := 'g';
    Average := AGuild.Price;
    Lowest := AGuild.Low;
    Highest := AGuild.High;
    Sales := AGuild.Sales;
  end // else if AGuild.Price > 0 then
  else if Combine(pkAsking) then
    Basis := 'l'
  else
    Exit('');

  AverageText := FormatPrice(Average);
  LowestText := FormatPrice(Lowest);
  HighestText := FormatPrice(Highest);
  Result := 'P' + Basis + AverageText;
  if (LowestText <> AverageText) or (HighestText <> AverageText) then
    Result := Result + '-' + LowestText + '-' + HighestText;
  if Sales > 0 then
    Result := Result + 's' + IntToStr(Sales)
  else
    Result := Result + 'l' + IntToStr(Listings);
end;

function BlendSpreads(const ASpreads: array of TPriceSpread): TPriceSpread;
var
  Spread: TPriceSpread;
  Found: Integer;
begin
  Result := Default(TPriceSpread);
  Found := 0;
  for Spread in ASpreads do
    if Spread.Average > 0 then
    begin
      if (Found = 0) or (Spread.Low < Result.Low) then
        Result.Low := Spread.Low;
      if Spread.High > Result.High then
        Result.High := Spread.High;
      Result.Average := Result.Average + Spread.Average;
      Inc(Result.Count, Spread.Count);
      Inc(Found);
    end; // if Spread.Average > 0 then
  if Found > 0 then
    Result.Average := Result.Average / Found;
end;

function EncodeSpreads(const ATtc, AEsoHub: TSourcePrice; const AGuild: TGuildPrice): string;
begin
  Result := BlendSpreads([ATtc.Sold, AEsoHub.Sold, TPriceSpread.Build(AGuild.Price, AGuild.Low, AGuild.High, AGuild.Sales)]).Encode('s') +
    BlendSpreads([ATtc.Asked, AEsoHub.Asked]).Encode('l');
end;

// What TTC tells writs apart by: WritQuestion, the game's trait type (0 for none) and the vouchers. GetKeys in Price.lua builds the same.
function WritPriceKey(const ANumbers: TKeyNumbers): string;
var
  Trait: Cardinal;
begin
  if IsAlchemyWrit(ANumbers) then
    Trait := 0
  else
    Trait := ANumbers[7];
  // Vouchers are rounded as the game does it, a half down.
  Result := Format('%s:%u:%u', [WritQuestion(ANumbers), Trait, (ANumbers[High(ANumbers)] + 4999) div 10000]);
end;

procedure SortLines(ALines: TList<TPriceLine>);
begin
  ALines.Sort(TComparer<TPriceLine>.Construct(
    function(const Left, Right: TPriceLine): Integer
    begin
      Result := CompareStr(Left.Key, Right.Key);
    end));
end;

// Own guilds first, then by the number of sales or listings.
function RankKeys(AGuild: TDictionary<string, TGuildPrice>; AEsoHub: TEsoHubPrices): TArray<string>;
var
  Ranked: TList<TRankedKey>;
  Item: TRankedKey;
  Guild: TPair<string, TGuildPrice>;
  Hub: TPair<string, TSourcePrice>;
  I: Integer;
begin
  Ranked := TList<TRankedKey>.Create;
  try
    for Guild in AGuild do
    begin
      Item.Key := Guild.Key;
      Item.GuildSales := Guild.Value.Sales;
      Item.Count := 0;
      Ranked.Add(Item);
    end; // for Guild in AGuild do
    if Assigned(AEsoHub) then
      for Hub in AEsoHub.Prices do
        if not AGuild.ContainsKey(Hub.Key) then
        begin
          Item.Key := Hub.Key;
          Item.GuildSales := 0;
          Item.Count := Hub.Value.Count;
          Ranked.Add(Item);
        end; // if not AGuild.ContainsKey(Hub.Key) then
    Ranked.Sort(TComparer<TRankedKey>.Construct(
      function(const Left, Right: TRankedKey): Integer
      begin
        Result := CompareValue(Right.GuildSales, Left.GuildSales);
        if Result = 0 then
          Result := CompareValue(Right.Count, Left.Count);
        if Result = 0 then
          Result := CompareStr(Left.Key, Right.Key);
      end));
    SetLength(Result, Ranked.Count);
    for I := 0 to Ranked.Count - 1 do
      Result[I] := Ranked[I].Key;
  finally
    Ranked.Free;
  end;
end;

// TTC's prices for writs, by WritPriceKey.
procedure CollectWrits(const AKeys: TArray<string>; ATtc: TTtcPrices; AFacts: TItemFacts; AWrits: TDictionary<string, TSourcePrice>);
var
  Done: TDictionary<string, Boolean>;
  Key, Question, Wanted: string;
  Numbers: TKeyNumbers;
  Fact: TItemFact;
  Found: TList<TTtcWritPrice>;
  Writ: TTtcWritPrice;
  Traits: TArray<Integer>;
  Trait: Integer;
begin
  Done := TDictionary<string, Boolean>.Create;
  try
    for Key in AKeys do
    begin
      if (not ParseItemKey(Key, Numbers)) or (not IsWrit(Numbers)) then
        Continue;
      Question := WritQuestion(Numbers);
      if (not Done.TryAdd(Question, True)) or (not AFacts.Writs.TryGetValue(Question, Wanted)) or (not AFacts.TryGetItem(Key, Fact)) then
        Continue;
      Found := ATtc.WritPrices(Numbers, Fact, Wanted);
      if not Assigned(Found) then
        Continue;
      for Writ in Found do
      begin
        // TTC has one number for, say, Infused on weapons, armor and jewelry; the link has three.
        Traits := TraitTypesOf(Writ.Trait);
        if Length(Traits) = 0 then
          Traits := [0];
        for Trait in Traits do
          AWrits.AddOrSetValue(Format('%s:%d:%d', [Question, Trait, Writ.Vouchers]), Writ.Price);
      end; // for Writ in Found do
    end; // for Key in AKeys do
  finally
    Done.Free;
  end;
end;

function WritLines(AWrits: TDictionary<string, TSourcePrice>): TArray<TPriceLine>;
var
  Lines: TList<TPriceLine>;
  Line: TPriceLine;
  Writ: TPair<string, TSourcePrice>;
begin
  Lines := TList<TPriceLine>.Create;
  try
    for Writ in AWrits do
    begin
      Line.Key := Writ.Key;
      Line.Value := EncodeResult(Writ.Value, Default(TSourcePrice), Default(TGuildPrice)) + Writ.Value.Encode('T') +
        EncodeSpreads(Writ.Value, Default(TSourcePrice), Default(TGuildPrice));
      Lines.Add(Line);
    end; // for Writ in AWrits do
    SortLines(Lines);
    Result := Lines.ToArray;
  finally
    Lines.Free;
  end;
end;

function BuildMarket(const AGuild: TArray<TGuildPrice>; AEsoHub: TEsoHubPrices; ATtc: TTtcPrices; AFacts: TItemFacts;
  const ASoldKeys: TArray<string> = nil; const AWaiting: TArray<string> = nil): TMarket;
var
  Guild: TDictionary<string, TGuildPrice>;
  Writs: TDictionary<string, TSourcePrice>;
  Lines: TList<TPriceLine>;
  Line: TPriceLine;
  Keys, Questions: TArray<string>;
  Key: string;
  GuildPrice: TGuildPrice;
  TtcPrice, HubPrice: TSourcePrice;

  function FindTtcPrice: Boolean;
  var
    Numbers: TKeyNumbers;
    Fact: TItemFact;
  begin
    if not Assigned(ATtc) then
      Exit(False);
    if ParseItemKey(Key, Numbers) and IsWrit(Numbers) then
      Result := Writs.TryGetValue(WritPriceKey(Numbers), TtcPrice)
    else
      Result := AFacts.TryGetItem(Key, Fact) and ATtc.TryGetPrice(Key, Fact, TtcPrice);
  end;

begin
  Result := Default(TMarket);
  Guild := TDictionary<string, TGuildPrice>.Create;
  Writs := TDictionary<string, TSourcePrice>.Create;
  Lines := TList<TPriceLine>.Create;
  try
    for GuildPrice in AGuild do
      if GuildPrice.Price > 0 then
        Guild.Add(GuildPrice.ItemKey, GuildPrice);
    Keys := RankKeys(Guild, AEsoHub);
    if Assigned(ATtc) then
      CollectWrits(Keys, ATtc, AFacts, Writs);

    for Key in Keys do
    begin
      Line.Key := Key;
      // A source without a price leaves its part empty.
      if FindTtcPrice then
        Inc(Result.FromTtc)
      else
        TtcPrice := Default(TSourcePrice);
      if Assigned(AEsoHub) and AEsoHub.Prices.TryGetValue(Key, HubPrice) then
        Inc(Result.FromEsoHub)
      else
        HubPrice := Default(TSourcePrice);
      if Guild.TryGetValue(Key, GuildPrice) then
        Inc(Result.FromGuilds)
      else
        GuildPrice := Default(TGuildPrice);
      Line.Value := EncodeResult(TtcPrice, HubPrice, GuildPrice) + TtcPrice.Encode('T') + HubPrice.Encode('H') +
        TSourcePrice.Build(0, 0, GuildPrice.Price, GuildPrice.Sales, 0, 0).Encode('G') + EncodeSpreads(TtcPrice, HubPrice, GuildPrice);
      if Line.Value <> '' then
        Lines.Add(Line);
    end; // for Key in Keys do
    SortLines(Lines);
    Result.Items := Lines.ToArray;

    if Assigned(ATtc) then
      Result.Writs := WritLines(Writs);
    Result.Keys := Keys;
    Questions := ASoldKeys + Keys + AWaiting;
    Result.Wanted := AFacts.OpenQuestions(Questions, MAX_WANTED, Result.Open);
  finally
    Lines.Free;
    Writs.Free;
    Guild.Free;
  end;
end;

end.
