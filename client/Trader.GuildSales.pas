unit Trader.GuildSales;

{
  Trader.GuildSales - rules of the Sales page: item names, periods, and what arrives by mail. The sales themselves come from dmsales.
}

interface

uses
  System.SysUtils, Trader.ItemFacts;

const
  HOUSE_CUT_PERCENT = 7; // what the game keeps of every trader sale; half of it goes to the guild

type
  TSalesPeriod = (spToday, spLast7Days, spLast30Days, spAll);

  TSalesFilter = record
    Since: TDateTime; // local time; 0: no limit
    GuildId: Int64; // 0: all guilds
    OnlyOwn: Boolean;
    Search: string; // words that all have to be in the item name or the seller's or buyer's account, in any order
  end;

  TSalesTotals = record
    Sales: Int64;
    Price: Int64;
    OwnSales: Int64;
    OwnPrice: Int64;
    Received: Int64; // for the user's own sales
  end;

function PeriodStart(APeriod: TSalesPeriod; ANow: TDateTime): TDateTime;
function SaleItemName(AFacts: TItemFacts; const AItemKey: string; out AQuality: Integer): string;
function QualityName(AQuality: Integer): string;
// What arrives by mail. The listing fee (1%) was paid when the item was listed and is not part of it.
function ReceivedGold(APrice: Int64): Int64;

implementation

uses
  System.Math, System.DateUtils;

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

function ReceivedGold(APrice: Int64): Int64;
begin
  Result := APrice - APrice * HOUSE_CUT_PERCENT div 100;
end;

end.
