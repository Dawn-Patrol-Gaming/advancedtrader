unit Trader.Sites;

{
  Trader.Sites - the price files that the desktop programs of ESO-Hub and Tamriel Trade Centre (TTC) keep in the AddOns folder.

  Either site may be missing. The files are read on the user's own computer only; none of their data belongs in the repository.

  ESO-Hub: LibEsoHubPrices\PriceDataNA*.lua, one text per item link:   ["71198:30:1:0:0:0:0:0:0:0"]="tl:7,a:45,sltl:3,sla:44,slsl:40,slsm:48"
    tl/a/sl/sm listings, average and suggested range, l/m lowest and highest; sltl/sla/slsl/slsm/sll/slm the same for sales.
  TTC: TamrielTradeCentre\PriceTableNA.lua, nested tables by TTC's item number, quality, level, trait and then
    armor weight, or potion effects ("0|2"), or for writs wanted item, quality, vouchers and trait; -1 stands for none.
    A average asking price, N/X lowest and highest, EC listings, SA/SE average and number of sales, S the low end of the suggested range.
    ItemLookUpTable_EN.lua has the item numbers by name and special type.
}

interface

uses
  System.SysUtils, System.Generics.Collections, Trader.LuaText, Trader.ItemFacts;

type
  TPriceKind = (pkNone, pkSuggested, pkAverage, pkAsking);

  // What sales or listings of an item went for: average, lowest and highest per piece. Average is 0 when nothing is known.
  TPriceSpread = record
    Average, Low, High: Double;
    Count: Integer;
    // A source without a lowest or highest price (TTC has none for sales) has its average there.
    class function Build(AAverage, ALow, AHigh: Double; ACount: Integer): TPriceSpread; static;
    // For the price file, e.g. |s171-39-900c123; see Price.lua
    function Encode(AKind: Char): string;
  end;

  // The best a source has to say about an item: its suggested range, else its average sale, else its average asking price. The price order never needs
  // the lesser ones; Sold and Asked are for the tooltip only.
  TSourcePrice = record
    Kind: TPriceKind;
    Low, High: Double; // the same unless Kind is pkSuggested
    Count: Integer; // sales, or listings when no sale is known
    CountIsSales: Boolean;
    Sold, Asked: TPriceSpread; // not filled by Build
    class function Build(ALow, AHigh, ASale: Double; ASaleCount: Integer; AAsking: Double; AAskingCount: Integer): TSourcePrice; static;
    // For the price file, e.g. Tr640-800s1483; see Price.lua
    function Encode(ASource: Char): string;
  end;

  // The numbers of one item as a site gives them; 0 for what it does not say.
  TSiteNumbers = record
    SuggestedLow, SuggestedHigh: Double;
    Sale, SaleLow, SaleHigh: Double; // average, lowest and highest
    Asking, AskingLow, AskingHigh: Double;
    Sales, Listings: Integer;
    function Price: TSourcePrice;
  end;

  TEsoHubPrices = class
  private
    FPrices: TDictionary<string, TSourcePrice>;
    FUpdated: Int64;
  public
    constructor Create;
    destructor Destroy; override;
    procedure LoadFromBytes(const AData: TBytes);
    property Prices: TDictionary<string, TSourcePrice> read FPrices; // by item key
    property Updated: Int64 read FUpdated; // unix time
  end;

  TTtcWritPrice = record
    Vouchers: Integer;
    Trait: Integer; // TTC's number, -1 for none
    Price: TSourcePrice;
  end;

  TTtcPrices = class
  private
    FPrices: TDictionary<string, TSourcePrice>;
    FWrits: TObjectDictionary<string, TList<TTtcWritPrice>>;
    FNames: TDictionary<string, Integer>;
    FAnyType: TDictionary<string, Integer>;
    FUpdated: Int64;
    procedure ReadNode(AReader: TLuaReader; const APath: string);
    procedure AddPrice(const APath: string; const APrice: TSourcePrice);
    function FindNumber(const AName: string; ASpecialType: Integer): Integer;
  public
    constructor Create;
    destructor Destroy; override;
    procedure LoadPrices(const AData: TBytes);
    procedure LoadNames(const AData: TBytes);
    // Not for writs.
    function TryGetPrice(const AItemKey: string; const AFact: TItemFact; out APrice: TSourcePrice): Boolean;
    // All prices for writs with this question: AFact is the writ itself, AWanted the name of what it wants made. nil when there are none.
    function WritPrices(const ANumbers: TKeyNumbers; const AFact: TItemFact; const AWanted: string): TList<TTtcWritPrice>;
    property Prices: TDictionary<string, TSourcePrice> read FPrices; // by path, e.g. 1818:3:210:-1:4
    property Updated: Int64 read FUpdated;
  end;

// The game's trait types with this TTC number, companion gear left out (there are no writs for it).
function TraitTypesOf(ATtcTrait: Integer): TArray<Integer>;
function FormatPrice(AValue: Double): string;

implementation

const
  TTC_RANGE = 1.25; // TTC stores the low end and shows "low to low x 1.25"
  WRIT_PATH_PARTS = 8;

  // Index: the game's trait type. The game's numbers were checked against 5,990 items in Master Merchant's old files.
  TTC_TRAITS: array [1 .. 60] of Integer = (
    0, 1, 2, 3, 4, 5, 6, 7, 15, 16, // weapon: powered to decisive as in the game, intricate, ornate
    8, 9, 10, 11, 5, 3, 12, 13, 16, 15, // armor: sturdy, impenetrable, reinforced, well-fitted, training, infused, invigorating, divines, ornate,
    // intricate
    18, 17, 19, 16, 14, 14, 15, // healthy, arcane, robust, ornate jewelry, nirnhoned armor, nirnhoned weapon, intricate jewelry
    24, 22, 25, 21, 23, 3, // jewelry: swift, harmony, triune, bloodthirsty, protective, infused
    31, 30, 29, 32, 26, 33, 27, 28, 34, // companion weapon: quickened, prolific, focused, shattering, aggressive, soothing, augmented, ...
    31, 30, 29, 32, 26, 33, 27, 28, 34, // companion armor
    31, 30, 29, 32, 26, 33, 27, 28, 34); // companion jewelry
  LAST_PLAYER_TRAIT = 33;

  // Index: the game's effect number, in pairs restore/ravage etc.
  TTC_POTION_EFFECTS: array [1 .. 30] of Integer = (0, 13, 1, 14, 2, 15, 7, 20, 8, 21, 5, 17, 6, 18, 3, 58, 4, 16, 12, 23, 9, 10, 11, 22, 24, 28, 25,
    27, 19, 26);
  TTC_POISON_EFFECTS: array [1 .. 30] of Integer = (29, 42, 30, 43, 31, 44, 36, 49, 37, 50, 34, 46, 35, 47, 32, 59, 33, 45, 41, 52, 38, 39, 40, 51, 53,
    57, 54, 56, 48, 55);

function FormatPrice(AValue: Double): string;
begin
  Result := FormatFloat('0.##', AValue, TFormatSettings.Invariant);
end;

function TraitTypesOf(ATtcTrait: Integer): TArray<Integer>;
var
  Trait: Integer;
begin
  Result := nil;
  for Trait := Low(TTC_TRAITS) to LAST_PLAYER_TRAIT do
    if TTC_TRAITS[Trait] = ATtcTrait then
      Result := Result + [Trait];
end;

function TtcTrait(ATraitType: Integer): Integer;
begin
  if (ATraitType >= Low(TTC_TRAITS)) and (ATraitType <= High(TTC_TRAITS)) then
    Result := TTC_TRAITS[ATraitType]
  else
    Result := -1;
end;

// The last number of the link holds up to three effects, one per byte.
function TtcEffects(AIsPoison: Boolean; ALast: Cardinal): string;
var
  Found: TList<Integer>;
  I, Effect: Integer;
begin
  Result := '';
  Found := TList<Integer>.Create;
  try
    for I := 0 to 2 do
    begin
      Effect := (ALast shr (I * 8)) and $FF;
      if (Effect >= Low(TTC_POTION_EFFECTS)) and (Effect <= High(TTC_POTION_EFFECTS)) then
        if AIsPoison then
          Found.Add(TTC_POISON_EFFECTS[Effect])
        else
          Found.Add(TTC_POTION_EFFECTS[Effect]);
    end; // for I := 0 to 2 do
    Found.Sort;
    for Effect in Found do
      if Result = '' then
        Result := IntToStr(Effect)
      else
        Result := Result + '|' + IntToStr(Effect);
  finally
    Found.Free;
  end;
end;

{ TPriceSpread }

class function TPriceSpread.Build(AAverage, ALow, AHigh: Double; ACount: Integer): TPriceSpread;
begin
  Result := Default(TPriceSpread);
  if AAverage <= 0 then
    Exit;
  Result.Average := AAverage;
  Result.Low := AAverage;
  Result.High := AAverage;
  if (ALow > 0) and (ALow < AAverage) then
    Result.Low := ALow;
  if AHigh > AAverage then
    Result.High := AHigh;
  Result.Count := ACount;
end;

function TPriceSpread.Encode(AKind: Char): string;

  // The tooltip shows whole gold, so decimals only matter for the cheapest items.
  function Text(AValue: Double): string;
  begin
    if AValue < 10 then
      Result := FormatPrice(AValue)
    else
      Result := FormatFloat('0', AValue, TFormatSettings.Invariant);
  end;

begin
  if Average <= 0 then
    Exit('');
  Result := '|' + AKind + Text(Average);
  if Text(Low) <> Text(High) then
    Result := Result + '-' + Text(Low) + '-' + Text(High);
  Result := Result + 'c' + IntToStr(Count);
end;

{ TSourcePrice }

class function TSourcePrice.Build(ALow, AHigh, ASale: Double; ASaleCount: Integer; AAsking: Double; AAskingCount: Integer): TSourcePrice;
begin
  Result := Default(TSourcePrice);
  // One end stands for both when the other is missing.
  if ALow <= 0 then
    ALow := AHigh;
  if AHigh <= 0 then
    AHigh := ALow;
  if ALow > 0 then
  begin
    Result.Kind := pkSuggested;
    Result.Low := ALow;
    Result.High := AHigh;
  end // if ALow > 0 then
  else if ASale > 0 then
  begin
    Result.Kind := pkAverage;
    Result.Low := ASale;
    Result.High := ASale;
  end // else if ASale > 0 then
  else if AAsking > 0 then
  begin
    Result.Kind := pkAsking;
    Result.Low := AAsking;
    Result.High := AAsking;
  end // else if AAsking > 0 then
  else
    Exit;
  Result.CountIsSales := ASaleCount > 0;
  if Result.CountIsSales then
    Result.Count := ASaleCount
  else
    Result.Count := AAskingCount;
end;

function TSourcePrice.Encode(ASource: Char): string;
const
  KIND_LETTERS: array [TPriceKind] of Char = ('-', 'r', 'a', 'l');
  COUNT_LETTERS: array [Boolean] of Char = ('l', 's');
var
  LowText, HighText: string;
begin
  if Kind = pkNone then
    Exit('');
  LowText := FormatPrice(Low);
  HighText := FormatPrice(High);
  Result := ASource + KIND_LETTERS[Kind] + LowText;
  if HighText <> LowText then
    Result := Result + '-' + HighText;
  Result := Result + COUNT_LETTERS[CountIsSales] + IntToStr(Count);
end;

{ TSiteNumbers }

function TSiteNumbers.Price: TSourcePrice;
begin
  Result := TSourcePrice.Build(SuggestedLow, SuggestedHigh, Sale, Sales, Asking, Listings);
  Result.Sold := TPriceSpread.Build(Sale, SaleLow, SaleHigh, Sales);
  Result.Asked := TPriceSpread.Build(Asking, AskingLow, AskingHigh, Listings);
end;

{ TEsoHubPrices }

constructor TEsoHubPrices.Create;
begin
  inherited Create;
  FPrices := TDictionary<string, TSourcePrice>.Create;
end;

destructor TEsoHubPrices.Destroy;
begin
  FPrices.Free;
  inherited Destroy;
end;

// "tl:7,a:34524,sltl:3"
function ParseEsoHubPrice(const AText: string): TSourcePrice;
var
  Part, Name: string;
  Colon: Integer;
  Value, ListingsLow, ListingsHigh: Double;
  Numbers: TSiteNumbers;
begin
  Numbers := Default(TSiteNumbers);
  ListingsLow := 0;
  ListingsHigh := 0;
  for Part in AText.Split([',']) do
  begin
    Colon := Pos(':', Part);
    if (Colon = 0) or (not TryStrToFloat(Copy(Part, Colon + 1), Value, TFormatSettings.Invariant)) then
      raise ELuaText.CreateFmt('Not understood: "%s"', [AText]);
    Name := Copy(Part, 1, Colon - 1);
    if Name = 'slsl' then
      Numbers.SuggestedLow := Value
    else if Name = 'slsm' then
      Numbers.SuggestedHigh := Value
    else if Name = 'sl' then
      ListingsLow := Value
    else if Name = 'sm' then
      ListingsHigh := Value
    else if Name = 'sla' then
      Numbers.Sale := Value
    else if Name = 'sll' then
      Numbers.SaleLow := Value
    else if Name = 'slm' then
      Numbers.SaleHigh := Value
    else if Name = 'a' then
      Numbers.Asking := Value
    else if Name = 'l' then
      Numbers.AskingLow := Value
    else if Name = 'm' then
      Numbers.AskingHigh := Value
    else if Name = 'sltl' then
      Numbers.Sales := Trunc(Value)
    else if Name = 'tl' then
      Numbers.Listings := Trunc(Value);
  end; // for Part in AText.Split([',']) do

  // The range from sales comes first. The one from listings is still closer to real sales than the sale average, for items that only have that one.
  if (Numbers.SuggestedLow <= 0) and (Numbers.SuggestedHigh <= 0) then
  begin
    Numbers.SuggestedLow := ListingsLow;
    Numbers.SuggestedHigh := ListingsHigh;
  end; // if (Numbers.SuggestedLow <= 0) and (Numbers.SuggestedHigh <= 0) then
  Result := Numbers.Price;
end;

procedure TEsoHubPrices.LoadFromBytes(const AData: TBytes);
const
  NOTHING_MORE = ':0:0:0:0:0:0:0';
var
  Reader: TLuaReader;
  Key: string;
  Price: TSourcePrice;
  Time: Int64;
begin
  Reader := TLuaReader.Create(AData);
  try
    Reader.NeedPast('["data"]');
    Reader.Need('=');
    Reader.Need('{');
    while not Reader.Take('}') do
    begin
      Key := Reader.ReadKey;
      Price := ParseEsoHubPrice(Reader.ReadText);
      if Key.EndsWith(NOTHING_MORE) then
        SetLength(Key, Length(Key) - Length(NOTHING_MORE)); // the same as MakeItemKey
      if Price.Kind <> pkNone then
        FPrices.AddOrSetValue(Key, Price);
      if not Reader.Take(',') then
      begin
        Reader.Need('}');
        Break;
      end; // if not Reader.Take(',') then
    end; // while not Reader.Take('}') do
    Reader.NeedPast('["ts"]');
    Reader.Need('=');
    Time := Trunc(Reader.ReadNumber);
    if Time > FUpdated then
      FUpdated := Time;
    // The very end, so that a file that is still being written is noticed.
    Reader.Take(',');
    Reader.Need('}');
    Reader.Need(')');
  finally
    Reader.Free;
  end;
end;

{ TTtcPrices }

constructor TTtcPrices.Create;
begin
  inherited Create;
  FPrices := TDictionary<string, TSourcePrice>.Create;
  FWrits := TObjectDictionary<string, TList<TTtcWritPrice>>.Create([doOwnsValues]);
  FNames := TDictionary<string, Integer>.Create;
  FAnyType := TDictionary<string, Integer>.Create;
end;

destructor TTtcPrices.Destroy;
begin
  FAnyType.Free;
  FNames.Free;
  FWrits.Free;
  FPrices.Free;
  inherited Destroy;
end;

procedure TTtcPrices.AddPrice(const APath: string; const APrice: TSourcePrice);
var
  Parts: TArray<string>;
  Question: string;
  List: TList<TTtcWritPrice>;
  Writ: TTtcWritPrice;
begin
  FPrices.AddOrSetValue(APath, APrice);
  Parts := APath.Split([':']);
  if Length(Parts) <> WRIT_PATH_PARTS then
    Exit;
  Question := string.Join(':', Copy(Parts, 0, WRIT_PATH_PARTS - 2));
  if not FWrits.TryGetValue(Question, List) then
  begin
    List := TList<TTtcWritPrice>.Create;
    FWrits.Add(Question, List);
  end; // if not FWrits.TryGetValue(Question, List) then
  Writ.Vouchers := StrToInt(Parts[WRIT_PATH_PARTS - 2]);
  Writ.Trait := StrToInt(Parts[WRIT_PATH_PARTS - 1]);
  Writ.Price := APrice;
  List.Add(Writ);
end;

procedure TTtcPrices.ReadNode(AReader: TLuaReader; const APath: string);
var
  Key: string;
  Value: Double;
  Numbers: TSiteNumbers;
begin
  Numbers := Default(TSiteNumbers);
  AReader.Need('{');
  while not AReader.Take('}') do
  begin
    Key := AReader.ReadKey;
    if AReader.NextIs('{') then
    begin
      if APath = '' then
        ReadNode(AReader, Key)
      else
        ReadNode(AReader, APath + ':' + Key);
    end // if AReader.NextIs('{') then
    else
    begin
      Value := AReader.ReadNumber;
      // TTC reads both the long and the short names.
      if (Key = 'A') or (Key = 'Avg') then
        Numbers.Asking := Value
      else if (Key = 'N') or (Key = 'Min') then
        Numbers.AskingLow := Value
      else if (Key = 'X') or (Key = 'Max') then
        Numbers.AskingHigh := Value
      else if (Key = 'S') or (Key = 'SuggestedPrice') then
      begin
        Numbers.SuggestedLow := Value;
        Numbers.SuggestedHigh := Value * TTC_RANGE;
      end // else if (Key = 'S') or (Key = 'SuggestedPrice') then
      else if (Key = 'SA') or (Key = 'SaleAvg') then
        Numbers.Sale := Value
      else if (Key = 'SE') or (Key = 'SaleEntryCount') then
        Numbers.Sales := Trunc(Value)
      else if (Key = 'EC') or (Key = 'EntryCount') then
        Numbers.Listings := Trunc(Value);
    end; // else if AReader.NextIs('{') then
    if not AReader.Take(',') then
    begin
      AReader.Need('}');
      Break;
    end; // if not AReader.Take(',') then
  end; // while not AReader.Take('}') do
  // TTC itself ignores an entry without an average asking price.
  if Numbers.Asking > 0 then
    AddPrice(APath, Numbers.Price);
end;

procedure TTtcPrices.LoadPrices(const AData: TBytes);
var
  Reader: TLuaReader;
begin
  Reader := TLuaReader.Create(AData);
  try
    Reader.NeedPast('["Data"]');
    Reader.Need('=');
    ReadNode(Reader, '');
    Reader.NeedPast('["TimeStamp"]');
    Reader.Need('=');
    FUpdated := Trunc(Reader.ReadNumber);
    Reader.Take(',');
    Reader.Need('}');
  finally
    Reader.Free;
  end;
end;

procedure TTtcPrices.LoadNames(const AData: TBytes);
var
  Reader: TLuaReader;
  Name, SpecialType: string;
  Number: Integer;
begin
  Reader := TLuaReader.Create(AData);
  try
    Reader.NeedPast('ItemLookUpTable=');
    Reader.Need('{');
    while not Reader.Take('}') do
    begin
      Name := Reader.ReadKey;
      Reader.Need('{');
      while not Reader.Take('}') do
      begin
        SpecialType := Reader.ReadKey;
        Number := Trunc(Reader.ReadNumber);
        FNames.AddOrSetValue(SpecialType + ':' + Name, Number);
        FAnyType.TryAdd(Name, Number);
        Reader.Take(',');
      end; // while not Reader.Take('}') do
      Reader.Take(',');
    end; // while not Reader.Take('}') do
  finally
    Reader.Free;
  end;
end;

function TTtcPrices.FindNumber(const AName: string; ASpecialType: Integer): Integer;
begin
  // LowerCase changes A to Z only, as the game does.
  if not FNames.TryGetValue(IntToStr(ASpecialType) + ':' + LowerCase(AName), Result) then
    Result := 0;
end;

// Item number, quality, level and trait.
function StartOfPath(ANumber: Integer; const AFact: TItemFact): string;
var
  Quality: Integer;
begin
  Quality := AFact.Quality - 1;
  if Quality < 0 then
    Quality := 0;
  Result := Format('%d:%d:%d:%d', [ANumber, Quality, AFact.Level, TtcTrait(AFact.Trait)]);
end;

function TTtcPrices.TryGetPrice(const AItemKey: string; const AFact: TItemFact; out APrice: TSourcePrice): Boolean;
var
  Number: Integer;
  Path: string;
  Numbers: TKeyNumbers;
begin
  APrice := Default(TSourcePrice);
  Number := FindNumber(AFact.Name, AFact.SpecialType);
  if (Number = 0) or (not ParseItemKey(AItemKey, Numbers)) then
    Exit(False);
  Path := StartOfPath(Number, AFact);
  if AFact.ArmorWeight > 0 then
    Path := Path + ':' + IntToStr(AFact.ArmorWeight + 1)
  else if (AFact.ItemType = ITEM_TYPE_POTION) or (AFact.ItemType = ITEM_TYPE_POISON) then
    Path := Path + ':' + TtcEffects(AFact.ItemType = ITEM_TYPE_POISON, Numbers[9]);
  Result := FPrices.TryGetValue(Path, APrice);
end;

function TTtcPrices.WritPrices(const ANumbers: TKeyNumbers; const AFact: TItemFact; const AWanted: string): TList<TTtcWritPrice>;
var
  Number, Wanted, Quality: Integer;
  Name: string;
begin
  Result := nil;
  Number := FindNumber(AFact.Name, AFact.SpecialType);
  if (Number = 0) or (not FAnyType.TryGetValue(LowerCase(AWanted), Wanted)) then
    Exit;
  Name := LowerCase(AFact.Name);
  Quality := Integer(ANumbers[5]) - 1;
  if (Quality < 0) or Name.Contains('alchemy') or Name.Contains('provisioning') then
    Quality := -1;
  if not FWrits.TryGetValue(Format('%s:%d:%d', [StartOfPath(Number, AFact), Wanted, Quality]), Result) then
    Result := nil;
end;

end.
