unit dmsales;

{
  dmsales - what the Sales page shows. Reads the worker's database through a connection of its own and never writes to it.
}

interface

uses
  System.SysUtils, System.Classes, Data.DB, MemDS, DBAccess, Uni, Trader.GuildSales;

type
  TDataModuleSales = class(TDataModule)
    UniConnection: TUniConnection;
    UniQuerySales: TUniQuery;
    FieldSaleTime: TLargeintField;
    FieldSoldAt: TDateTimeField;
    FieldItemName: TWideStringField;
    FieldQuality: TLargeintField;
    FieldQualityName: TStringField;
    FieldQuantity: TLargeintField;
    FieldPrice: TLargeintField;
    FieldPerUnit: TFloatField;
    FieldReceived: TLargeintField;
    FieldGuildName: TWideStringField;
    FieldOwn: TLargeintField;
    UniQueryTotals: TUniQuery;
    UniQueryGuilds: TUniQuery;
    procedure UniQuerySalesCalcFields(DataSet: TDataSet);
    procedure FieldPerUnitGetText(Sender: TField; var Text: string; DisplayText: Boolean);
  private
    procedure SetFilter(AQuery: TUniQuery; const AFilter: TSalesFilter);
  public
    procedure OpenDatabase(const AFileName: string);
    // ASortField is one of the fields above. Rows that are equal in it follow with the newest first, whatever the direction.
    procedure ShowSales(const AFilter: TSalesFilter; const ASortField: string; ADescending: Boolean);
    function Totals(const AFilter: TSalesFilter): TSalesTotals;
    // Adds the name and, as the object, the id of every guild with sales, in the order of the game's guild menu.
    procedure ListGuilds(AItems: TStrings);
    // Writes the sales shown, in their order, as comma-separated text for a spreadsheet. Returns how many.
    function ExportSales(const AFileName: string): Integer;
  end;

implementation

uses
  System.Math, System.DateUtils;

{%CLASSGROUP 'Vcl.Controls.TControl'}

{$R *.dfm}

procedure TDataModuleSales.OpenDatabase(const AFileName: string);
begin
  if UniConnection.Connected and SameText(UniConnection.Database, AFileName) then
    Exit;
  UniConnection.Close;
  UniConnection.Database := AFileName;
  UniConnection.Open;
end;

// Every word has to be in the name. The words are part of the SQL text because their number varies.
function SearchCondition(const ASearch: string): string;
var
  Word: string;
begin
  Result := '1 = 1';
  for Word in ASearch.ToLower.Split([' '], TStringSplitOptions.ExcludeEmpty) do
    Result := Result + ' AND instr(lower(n.name), ' + QuotedStr(Word) + ') > 0';
end;

function SortExpression(const AField: string): string;
const
  EXPRESSIONS: array [0 .. 7, 0 .. 1] of string = (('sold_at', 's.sale_time'), ('item_name', 'n.name COLLATE NOCASE'), ('quality_name', 'n.quality'),
    ('quantity', 's.quantity'), ('price', 's.price'), ('per_unit', '1.0 * s.price / max(s.quantity, 1)'), ('received', 's.own * s.price'),
    ('guild_name', 'g.name COLLATE NOCASE'));
var
  I: Integer;
begin
  for I := Low(EXPRESSIONS) to High(EXPRESSIONS) do
    if SameText(EXPRESSIONS[I, 0], AField) then
      Exit(EXPRESSIONS[I, 1]);
  raise Exception.Create('The Sales page cannot be sorted by ' + AField);
end;

procedure TDataModuleSales.SetFilter(AQuery: TUniQuery; const AFilter: TSalesFilter);
var
  Since: Int64;
begin
  Since := 0;
  if AFilter.Since > 0 then
    Since := DateTimeToUnix(AFilter.Since, False);
  AQuery.MacroByName('words').Value := SearchCondition(AFilter.Search);
  AQuery.ParamByName('since').AsLargeInt := Since;
  AQuery.ParamByName('guild_id').AsLargeInt := AFilter.GuildId;
  AQuery.ParamByName('only_own').AsInteger := Ord(AFilter.OnlyOwn);
end;

procedure TDataModuleSales.ShowSales(const AFilter: TSalesFilter; const ASortField: string; ADescending: Boolean);
var
  Order: string;
begin
  Order := SortExpression(ASortField);
  if ADescending then
    Order := Order + ' DESC';
  UniQuerySales.DisableControls;
  try
    UniQuerySales.Close;
    UniQuerySales.MacroByName('order').Value := Order + ', s.sale_time DESC, s.event_id DESC';
    SetFilter(UniQuerySales, AFilter);
    UniQuerySales.Open;
  finally
    UniQuerySales.EnableControls;
  end;
end;

function TDataModuleSales.Totals(const AFilter: TSalesFilter): TSalesTotals;

  // A sum over no sales is empty and has no number type.
  function Number(AIndex: Integer): Int64;
  begin
    Result := StrToInt64Def(UniQueryTotals.Fields[AIndex].AsString, 0);
  end;

begin
  SetFilter(UniQueryTotals, AFilter);
  UniQueryTotals.ParamByName('cut').AsInteger := HOUSE_CUT_PERCENT;
  UniQueryTotals.Open;
  try
    Result.Sales := Number(0);
    Result.Price := Number(1);
    Result.OwnSales := Number(2);
    Result.OwnPrice := Number(3);
    Result.Received := Number(4);
  finally
    UniQueryTotals.Close;
  end;
end;

procedure TDataModuleSales.ListGuilds(AItems: TStrings);
begin
  UniQueryGuilds.Open;
  try
    while not UniQueryGuilds.Eof do
    begin
      AItems.AddObject(UniQueryGuilds.Fields[1].AsString, TObject(NativeInt(UniQueryGuilds.Fields[0].AsLargeInt)));
      UniQueryGuilds.Next;
    end; // while not UniQueryGuilds.Eof do
  finally
    UniQueryGuilds.Close;
  end;
end;

function CsvText(const AText: string): string;
begin
  Result := AText;
  if AText.IndexOfAny([',', '"', #13, #10]) >= 0 then
    Result := '"' + AText.Replace('"', '""') + '"';
end;

// Numbers and times are written the same way in every country: a point for decimals, nothing between thousands. The mark at the start of the file
// tells Excel that it is UTF-8; without it, letters such as the umlaut in some item names come out wrong.
function TDataModuleSales.ExportSales(const AFileName: string): Integer;
const
  YES_NO: array [Boolean] of string = ('No', 'Yes');
var
  Writer: TStreamWriter;
  Place: TBookmark;
begin
  Result := 0;
  Writer := TStreamWriter.Create(AFileName, False, TEncoding.UTF8);
  try
    Writer.WriteLine('Sold,Item,Quality,Quantity,Price,Price per unit,Received,Guild,My sale');
    Place := UniQuerySales.Bookmark;
    UniQuerySales.DisableControls;
    try
      UniQuerySales.First;
      while not UniQuerySales.Eof do
      begin
        Writer.WriteLine(string.Join(',', [FormatDateTime('yyyy-mm-dd hh":"nn":"ss', FieldSoldAt.AsDateTime), CsvText(FieldItemName.AsString),
          FieldQualityName.AsString, FieldQuantity.AsString, FieldPrice.AsString,
          FormatFloat('0.##', FieldPerUnit.AsFloat, TFormatSettings.Invariant), FieldReceived.AsString, CsvText(FieldGuildName.AsString),
          YES_NO[FieldOwn.AsInteger <> 0]]));
        Inc(Result);
        UniQuerySales.Next;
      end; // while not UniQuerySales.Eof do
      if UniQuerySales.BookmarkValid(Place) then
        UniQuerySales.Bookmark := Place;
    finally
      UniQuerySales.EnableControls;
    end;
  finally
    Writer.Free;
  end;
end;

procedure TDataModuleSales.UniQuerySalesCalcFields(DataSet: TDataSet);
begin
  FieldSoldAt.AsDateTime := UnixToDateTime(FieldSaleTime.AsLargeInt, False);
  FieldQualityName.AsString := QualityName(FieldQuality.AsInteger);
  FieldPerUnit.AsFloat := FieldPrice.AsLargeInt / Max(FieldQuantity.AsLargeInt, 1);
  if FieldOwn.AsInteger <> 0 then
    FieldReceived.AsLargeInt := ReceivedGold(FieldPrice.AsLargeInt); // empty for other people's sales
end;

procedure TDataModuleSales.FieldPerUnitGetText(Sender: TField; var Text: string; DisplayText: Boolean);
begin
  if (Sender.AsFloat > 0) and (Sender.AsFloat < 1) then
    Text := '< 1'
  else if not Sender.IsNull then
    Text := FormatFloat('#,##0', Sender.AsFloat);
end;

end.
