unit Trader.Market;

{
  Trader.Market - puts ESO-Hub, Tamriel Trade Centre and the user's own guilds together, one line per item, and lists what the game has to name.
}

interface

uses
  System.SysUtils, System.Generics.Collections, Trader.Prices, Trader.Sites, Trader.ItemFacts;

type
  TPriceLine = record
    Key: string;
    Value: string; // the sources one after the other, each as TSourcePrice.Encode gives it
  end;

  TMarket = record
    Items: TArray<TPriceLine>; // by item key, sorted
    // TTC's prices for sealed master writs, by WritQuestion, trait type (0 for none) and vouchers. TTC does not look at set and style, so these also
    // cover writs that nobody has listed before.
    Writs: TArray<TPriceLine>;
    Wanted: TArray<string>; // questions for the addon, the most traded items first
    Open: Integer; // all open questions; Wanted has the first of them
    FromEsoHub, FromTtc, FromGuilds: Integer; // items with a price from this source
  end;

// AEsoHub and ATtc may be nil.
function BuildMarket(const AGuild: TArray<TGuildPrice>; AEsoHub: TEsoHubPrices; ATtc: TTtcPrices; AFacts: TItemFacts): TMarket;

implementation

uses
  System.Generics.Defaults, System.Math;

type
  TRankedKey = record
    Key: string;
    GuildSales: Integer;
    Count: Integer;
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

function BuildWrits(const AKeys: TArray<string>; ATtc: TTtcPrices; AFacts: TItemFacts): TArray<TPriceLine>;
var
  Done: TDictionary<string, Boolean>;
  Lines: TList<TPriceLine>;
  Line: TPriceLine;
  Key, Question, Wanted: string;
  Numbers: TKeyNumbers;
  Fact: TItemFact;
  Found: TList<TTtcWritPrice>;
  Writ: TTtcWritPrice;
  Traits: TArray<Integer>;
  Trait: Integer;
begin
  Done := TDictionary<string, Boolean>.Create;
  Lines := TList<TPriceLine>.Create;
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
        begin
          Line.Key := Format('%s:%d:%d', [Question, Trait, Writ.Vouchers]);
          Line.Value := Writ.Price.Encode('T');
          Lines.Add(Line);
        end; // for Trait in Traits do
      end; // for Writ in Found do
    end; // for Key in AKeys do
    SortLines(Lines);
    Result := Lines.ToArray;
  finally
    Lines.Free;
    Done.Free;
  end;
end;

function BuildMarket(const AGuild: TArray<TGuildPrice>; AEsoHub: TEsoHubPrices; ATtc: TTtcPrices; AFacts: TItemFacts): TMarket;
var
  Guild: TDictionary<string, TGuildPrice>;
  Lines: TList<TPriceLine>;
  Line: TPriceLine;
  Keys: TArray<string>;
  Key: string;
  GuildPrice: TGuildPrice;
  Price: TSourcePrice;
  Fact: TItemFact;
begin
  Result := Default(TMarket);
  Guild := TDictionary<string, TGuildPrice>.Create;
  Lines := TList<TPriceLine>.Create;
  try
    for GuildPrice in AGuild do
      if GuildPrice.Price > 0 then
        Guild.Add(GuildPrice.ItemKey, GuildPrice);
    Keys := RankKeys(Guild, AEsoHub);

    for Key in Keys do
    begin
      Line.Key := Key;
      Line.Value := '';
      if Assigned(ATtc) and AFacts.TryGetItem(Key, Fact) and ATtc.TryGetPrice(Key, Fact, Price) then
      begin
        Line.Value := Price.Encode('T');
        Inc(Result.FromTtc);
      end; // if Assigned(ATtc) and ...
      if Assigned(AEsoHub) and AEsoHub.Prices.TryGetValue(Key, Price) then
      begin
        Line.Value := Line.Value + Price.Encode('H');
        Inc(Result.FromEsoHub);
      end; // if Assigned(AEsoHub) and ...
      if Guild.TryGetValue(Key, GuildPrice) then
      begin
        Line.Value := Line.Value + TSourcePrice.Build(0, 0, GuildPrice.Price, GuildPrice.Sales, 0, 0).Encode('G');
        Inc(Result.FromGuilds);
      end; // if Guild.TryGetValue(Key, GuildPrice) then
      Lines.Add(Line);
    end; // for Key in Keys do
    SortLines(Lines);
    Result.Items := Lines.ToArray;

    // Names are only needed to find an item in TTC's file.
    if Assigned(ATtc) then
    begin
      Result.Writs := BuildWrits(Keys, ATtc, AFacts);
      Result.Wanted := AFacts.OpenQuestions(Keys, MAX_WANTED, Result.Open);
    end; // if Assigned(ATtc) then
  finally
    Lines.Free;
    Guild.Free;
  end;
end;

end.
