unit Trader.Prices;

{
  Trader.Prices - one price per item from the sales in the user's own guilds.

  The price per unit is weighted by quantity, after dropping sales above three times or below a third of the median. A plain average is not safe:
  in the first files read, 12 of 221 items with five or more sales had an average above 1.5 times their median.
}

interface

uses
  System.SysUtils, System.Generics.Collections;

const
  PRICE_DAYS = 30; // how far back sales count
  EXTREME_FACTOR = 3;
  EXTREME_MIN_SALES = 3; // with two sales, nobody can tell which one is the extreme

type
  TSaleLine = record
    Quantity: Integer;
    Price: Int64; // for the whole stack
    function UnitPrice: Double;
  end;

  TGuildPrice = record
    ItemKey: string;
    Price: Double; // per unit
    Low, High: Double; // cheapest and dearest of the counted sales, per unit
    Median: Double;
    Sales: Integer; // counted
    Dropped: Integer; // left out as extremes
  end;

  // Collects sales per item, then calculates all prices.
  TPriceCalculator = class
  private
    FItems: TObjectDictionary<string, TList<TSaleLine>>;
  public
    constructor Create;
    destructor Destroy; override;
    procedure AddSale(const AItemKey: string; AQuantity: Integer; APrice: Int64);
    // Sorted by item key, so the same sales always give the same file.
    function Calculate: TArray<TGuildPrice>;
  end;

function CalculatePrice(const AItemKey: string; ALines: TList<TSaleLine>): TGuildPrice;

implementation

uses
  System.Generics.Defaults, System.Math;

function TSaleLine.UnitPrice: Double;
begin
  Result := Price / Quantity;
end;

function CalculatePrice(const AItemKey: string; ALines: TList<TSaleLine>): TGuildPrice;
var
  Line: TSaleLine;
  Middle: Integer;
  TotalPrice, TotalQuantity: Int64;
begin
  Result := Default(TGuildPrice);
  Result.ItemKey := AItemKey;
  if ALines.Count = 0 then
    Exit;

  ALines.Sort(TComparer<TSaleLine>.Construct(
    function(const Left, Right: TSaleLine): Integer
    begin
      Result := CompareValue(Left.UnitPrice, Right.UnitPrice);
    end));
  Middle := ALines.Count div 2;
  Result.Median := ALines[Middle].UnitPrice;
  if not Odd(ALines.Count) then
    Result.Median := (Result.Median + ALines[Middle - 1].UnitPrice) / 2;

  TotalPrice := 0;
  TotalQuantity := 0;
  for Line in ALines do
    if (ALines.Count < EXTREME_MIN_SALES)
      or ((Line.UnitPrice <= Result.Median * EXTREME_FACTOR) and (Line.UnitPrice >= Result.Median / EXTREME_FACTOR)) then
    begin
      Inc(TotalPrice, Line.Price);
      Inc(TotalQuantity, Line.Quantity);
      if Result.Sales = 0 then
        Result.Low := Line.UnitPrice; // the lines are sorted
      Result.High := Line.UnitPrice;
      Inc(Result.Sales);
    end // if (ALines.Count < EXTREME_MIN_SALES) or ...
    else
      Inc(Result.Dropped);

  // Never zero: the sale just above the median is at most twice the median.
  Result.Price := TotalPrice / TotalQuantity;
end;

{ TPriceCalculator }

constructor TPriceCalculator.Create;
begin
  inherited Create;
  FItems := TObjectDictionary<string, TList<TSaleLine>>.Create([doOwnsValues]);
end;

destructor TPriceCalculator.Destroy;
begin
  FItems.Free;
  inherited Destroy;
end;

procedure TPriceCalculator.AddSale(const AItemKey: string; AQuantity: Integer; APrice: Int64);
var
  Lines: TList<TSaleLine>;
  Line: TSaleLine;
begin
  if (AQuantity <= 0) or (APrice <= 0) then
    Exit;
  if not FItems.TryGetValue(AItemKey, Lines) then
  begin
    Lines := TList<TSaleLine>.Create;
    FItems.Add(AItemKey, Lines);
  end; // if not FItems.TryGetValue(AItemKey, Lines) then
  Line.Quantity := AQuantity;
  Line.Price := APrice;
  Lines.Add(Line);
end;

function TPriceCalculator.Calculate: TArray<TGuildPrice>;
var
  Keys: TArray<string>;
  I: Integer;
begin
  Keys := FItems.Keys.ToArray;
  TArray.Sort<string>(Keys, TStringComparer.Ordinal);
  SetLength(Result, Length(Keys));
  for I := 0 to High(Keys) do
    Result[I] := CalculatePrice(Keys[I], FItems[Keys[I]]);
end;

end.
