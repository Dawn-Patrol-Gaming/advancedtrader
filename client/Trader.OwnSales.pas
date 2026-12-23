unit Trader.OwnSales;

{
  Trader.OwnSales - the user's own sales as the My sales page shows them: names, filter, order and totals. No database and no window in here.
}

interface

uses
  System.SysUtils, System.Generics.Collections, Trader.ItemFacts;

const
  HOUSE_CUT_PERCENT = 7; // what the game keeps of every trader sale; half of it goes to the guild

type
  TOwnSaleRow = record
    SoldAt: TDateTime; // local time
    ItemKey: string;
    ItemName: string;
    Quality: Integer; // as in TItemFact; 0 while the item has no name
    Quantity: Integer;
    Price: Int64; // whole stack
    GuildId: Int64;
    GuildName: string;
    function PricePerUnit: Double;
    // What arrives by mail. The listing fee (1%) was paid when the item was listed and is not part of it.
    function Received: Int64;
  end;

  TSalesPeriod = (spToday, spLast7Days, spLast30Days, spAll);

  TSalesColumn = (scSoldAt, scItem, scQuality, scQuantity, scPrice, scPricePerUnit, scReceived, scGuild);

  TSalesFilter = record
    Since: TDateTime; // 0: no limit
    GuildId: Int64; // 0: all guilds
    Search: string; // words that all have to be in the item name, in any order
  end;

  TSalesTotals = record
    Sales: Integer;
    Price: Int64;
    Received: Int64;
  end;

function PeriodStart(APeriod: TSalesPeriod; ANow: TDateTime): TDateTime;
function SaleItemName(AFacts: TItemFacts; const AItemKey: string; out AQuality: Integer): string;
function QualityName(AQuality: Integer): string;
// Rows that are equal in the chosen column follow with the newest first, whatever the direction.
function SelectSales(const ARows: TArray<TOwnSaleRow>; const AFilter: TSalesFilter; AColumn: TSalesColumn;
  ADescending: Boolean): TArray<TOwnSaleRow>;
function TotalSales(const ARows: TArray<TOwnSaleRow>): TSalesTotals;
function SaleCellText(const ARow: TOwnSaleRow; AColumn: TSalesColumn): string;

implementation

uses
  System.Math, System.DateUtils, System.Generics.Defaults;

{ TOwnSaleRow }

function TOwnSaleRow.PricePerUnit: Double;
begin
  Result := Price / Max(Quantity, 1);
end;

function TOwnSaleRow.Received: Int64;
begin
  Result := Price - Price * HOUSE_CUT_PERCENT div 100;
end;

function PeriodStart(APeriod: TSalesPeriod; ANow: TDateTime): TDateTime;
begin
  case APeriod of
    spToday:
      Result := DateOf(ANow);
    spLast7Days:
      Result := ANow - 7;
    spLast30Days:
      Result := ANow - 30;
  else
    Result := 0;
  end; // case APeriod of
end;

function SaleItemName(AFacts: TItemFacts; const AItemKey: string; out AQuality: Integer): string;
var
  Fact: TItemFact;
  Numbers: TKeyNumbers;
  Named: Boolean;
  Wanted: string;
  Vouchers: Integer;
begin
  AQuality := 0;
  Named := AFacts.TryGetItem(AItemKey, Fact);
  if Named then
    AQuality := Fact.Quality;
  if not ParseItemKey(AItemKey, Numbers) then
    Exit(AItemKey);

  if not IsWrit(Numbers) then
  begin
    if Named then
      Exit(Fact.Name);
    Exit(Format('Item %u (no name yet)', [Numbers[0]]));
  end; // if not IsWrit(Numbers) then

  if Named then
    Result := Fact.Name
  else
    Result := Format('Sealed writ %u (no name yet)', [Numbers[0]]);
  if AFacts.Writs.TryGetValue(WritQuestion(Numbers), Wanted) and (Wanted <> '') then
    Result := Result + ': ' + Wanted;
  Vouchers := (Numbers[High(Numbers)] + 4999) div 10000; // rounds as the game does, a half down
  if Vouchers = 1 then
    Result := Result + ', 1 voucher'
  else
    Result := Result + Format(', %d vouchers', [Vouchers]);
end;

function QualityName(AQuality: Integer): string;
const
  NAMES: array [1 .. 6] of string = ('Normal', 'Fine', 'Superior', 'Epic', 'Legendary', 'Mythic');
begin
  Result := '';
  if InRange(AQuality, Low(NAMES), High(NAMES)) then
    Result := NAMES[AQuality];
end;

function CompareColumn(const ALeft, ARight: TOwnSaleRow; AColumn: TSalesColumn): Integer;
begin
  case AColumn of
    scSoldAt:
      Result := CompareValue(ALeft.SoldAt, ARight.SoldAt, 0);
    scItem:
      Result := AnsiCompareText(ALeft.ItemName, ARight.ItemName);
    scQuality:
      Result := CompareValue(ALeft.Quality, ARight.Quality);
    scQuantity:
      Result := CompareValue(ALeft.Quantity, ARight.Quantity);
    scPrice:
      Result := CompareValue(ALeft.Price, ARight.Price);
    scPricePerUnit:
      Result := CompareValue(ALeft.PricePerUnit, ARight.PricePerUnit);
    scReceived:
      Result := CompareValue(ALeft.Received, ARight.Received);
    scGuild:
      Result := AnsiCompareText(ALeft.GuildName, ARight.GuildName);
  else
    Result := 0;
  end; // case AColumn of
end;

function MatchesWords(const AName: string; const AWords: TArray<string>): Boolean;
var
  Word: string;
begin
  for Word in AWords do
    if not AName.Contains(Word) then
      Exit(False);
  Result := True;
end;

function SelectSales(const ARows: TArray<TOwnSaleRow>; const AFilter: TSalesFilter; AColumn: TSalesColumn;
  ADescending: Boolean): TArray<TOwnSaleRow>;
var
  Words: TArray<string>;
  Row: TOwnSaleRow;
  List: TList<TOwnSaleRow>;
begin
  Words := AFilter.Search.ToLower.Split([' '], TStringSplitOptions.ExcludeEmpty);
  List := TList<TOwnSaleRow>.Create;
  try
    for Row in ARows do
      if (Row.SoldAt >= AFilter.Since) and ((AFilter.GuildId = 0) or (Row.GuildId = AFilter.GuildId)) and
        MatchesWords(Row.ItemName.ToLower, Words) then
        List.Add(Row);
    List.Sort(TComparer<TOwnSaleRow>.Construct(
      function(const ALeft, ARight: TOwnSaleRow): Integer
      begin
        Result := CompareColumn(ALeft, ARight, AColumn);
        if ADescending then
          Result := -Result;
        if Result = 0 then
          Result := CompareColumn(ARight, ALeft, scSoldAt);
        if Result = 0 then
          Result := CompareText(ALeft.ItemKey, ARight.ItemKey);
      end));
    Result := List.ToArray;
  finally
    List.Free;
  end;
end;

function TotalSales(const ARows: TArray<TOwnSaleRow>): TSalesTotals;
var
  Row: TOwnSaleRow;
begin
  Result := Default(TSalesTotals);
  for Row in ARows do
  begin
    Inc(Result.Sales);
    Inc(Result.Price, Row.Price);
    Inc(Result.Received, Row.Received);
  end; // for Row in ARows do
end;

function SaleCellText(const ARow: TOwnSaleRow; AColumn: TSalesColumn): string;
const
  WHOLE_GOLD = '#,##0';
begin
  Result := '';
  case AColumn of
    scSoldAt:
      Result := FormatDateTime('ddddd t', ARow.SoldAt);
    scItem:
      Result := ARow.ItemName;
    scQuality:
      Result := QualityName(ARow.Quality);
    scQuantity:
      Result := FormatFloat(WHOLE_GOLD, ARow.Quantity);
    scPrice:
      Result := FormatFloat(WHOLE_GOLD, ARow.Price);
    scPricePerUnit:
      if (ARow.PricePerUnit > 0) and (ARow.PricePerUnit < 1) then
        Result := '< 1'
      else
        Result := FormatFloat(WHOLE_GOLD, ARow.PricePerUnit);
    scReceived:
      Result := FormatFloat(WHOLE_GOLD, ARow.Received);
    scGuild:
      Result := ARow.GuildName;
  end; // case AColumn of
end;

end.
