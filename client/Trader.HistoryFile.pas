unit Trader.HistoryFile;

{
  Trader.HistoryFile - reads one of the game's guild history files (live\GuildHistory\*.dat).

  The format is not documented by ZOS; it was worked out from the files themselves. All numbers are big-endian. A file holds one guild:

    u8 version (5), then seven categories in a fixed order: roster, bank items, bank gold, trader, milestones, activity, alliance war.
    Category: u32 range count, ranges, u32 visible events, u32 hidden events, events.
    Range:    u64 newest time, u64 oldest time, u64 newest event id, u64 oldest event id, u8 flag. One unbroken stretch of history.
    Event:    u64 id, u64 unix time, u8 type, the category's own fields, u8 hidden.
    Account:  u32 number, string. String: u16 length, UTF-8 bytes, one zero byte.
    Item:     u32 item id, u32 subtype, u8 level, u32 last link number, u8 count, count * u32 (the numbers of a sealed master writ).
    Sale:     seller account, buyer account, item, u32 enchantment id, u32 enchantment subtype, u8 enchantment level, u16 quantity,
              u32 price of the whole stack, u32 tax.

  NOTE: every read is checked against the end of the file. The game replaces these files while it runs, so a half-written file is normal and has
  to end in an EHistoryFormat, never in wrong sales.
}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections;

const
  HISTORY_FILE_VERSION = 5;

type
  EHistoryFormat = class(Exception);

  THistoryCategory = (hcRoster, hcBankItems, hcBankGold, hcTrader, hcMilestones, hcActivity, hcAllianceWar);

  THistoryRange = record
    NewestTime: Int64;
    OldestTime: Int64;
    NewestId: Int64;
    OldestId: Int64;
    Flag: Byte;
  end;

  TSaleRecord = record
    EventId: Int64;
    SaleTime: Int64; // unix time, UTC
    Seller: string; // without the @
    ItemId: Cardinal;
    ItemKey: string; // see MakeItemKey
    Quantity: Integer;
    Price: Int64; // for the whole stack
    Tax: Int64;
  end;

  TCategorySummary = record
    Ranges: Integer;
    Visible: Integer;
    Hidden: Integer;
  end;

  THistoryFile = class
  private
    FData: TBytes;
    FPos: Integer;
    FVersion: Byte;
    FServer: string;
    FGuildId: Int64;
    FRanges: TArray<THistoryRange>;
    FSales: TArray<TSaleRecord>;
    FSummary: array [THistoryCategory] of TCategorySummary;
    FTrailingProblem: string;
    function ReadNumber(ASize: Integer): Int64;
    function ReadText: string;
    function ReadItem(out AItemId: Cardinal): string;
    procedure SkipAccount;
    procedure ReadCategory(ACategory: THistoryCategory);
    procedure ReadEventBody(ACategory: THistoryCategory; var ASale: TSaleRecord);
    function GetSummary(ACategory: THistoryCategory): TCategorySummary;
  public
    procedure LoadFromBytes(const AData: TBytes);
    procedure LoadFromFile(const AFileName: string);

    // Sales that lie in none of the file's ranges. Always 0 so far; anything else means the file was misread.
    function CountSalesOutsideRanges: Integer;
    // Gaps between ranges, looking back no further than ASince (unix time).
    function CountHoles(ASince: Int64): Integer;

    property Version: Byte read FVersion;
    property Server: string read FServer; // first part of the file name
    property GuildId: Int64 read FGuildId; // last part of the file name
    property Ranges: TArray<THistoryRange> read FRanges; // of the trader category, newest first
    property Sales: TArray<TSaleRecord> read FSales;
    property Summary[ACategory: THistoryCategory]: TCategorySummary read GetSummary;
    // Set when something after the sales could not be read. The sales themselves are complete then.
    property TrailingProblem: string read FTrailingProblem;
  end;

const
  CATEGORY_NAMES: array [THistoryCategory] of string = ('roster', 'bank items', 'bank gold', 'trader', 'milestones', 'activity', 'alliance war');

// The numbers of an item link that tell two items apart, as ESO-Hub writes them but without the writ numbers when there are none:
//   itemId:subtype:level                      almost everything
//   itemId:subtype:level:w1:w2:w3:w4:w5:w6:last  potions, poisons and sealed master writs
// AdvancedTrader builds the same key in game (Price.lua), so both have to change together.
function MakeItemKey(AItemId, ASubtype, ALevel, ALast: Cardinal; const AExtra: TArray<Cardinal>): string;

// Splits 4000_44082509_1_610555.dat. Returns False for any other name.
function ParseHistoryFileName(const AFileName: string; out AServer: string; out AGuildId: Int64): Boolean;

implementation

uses
  System.IOUtils;

const
  WRIT_NUMBERS = 6;
  MAX_TEXT_LENGTH = 200;

function MakeItemKey(AItemId, ASubtype, ALevel, ALast: Cardinal; const AExtra: TArray<Cardinal>): string;
var
  I: Integer;
begin
  Result := Format('%u:%u:%u', [AItemId, ASubtype, ALevel]);
  if (ALast = 0) and (Length(AExtra) = 0) then
    Exit;

  for I := 0 to WRIT_NUMBERS - 1 do
    if I < Length(AExtra) then
      Result := Result + ':' + UIntToStr(AExtra[I])
    else
      Result := Result + ':0';
  Result := Result + ':' + UIntToStr(ALast);
end;

function ParseHistoryFileName(const AFileName: string; out AServer: string; out AGuildId: Int64): Boolean;
var
  Parts: TArray<string>;
begin
  AServer := '';
  AGuildId := 0;
  Parts := TPath.GetFileNameWithoutExtension(AFileName).Split(['_']);
  Result := (Length(Parts) = 4) and SameText(TPath.GetExtension(AFileName), '.dat') and TryStrToInt64(Parts[3], AGuildId) and (AGuildId > 0);
  if Result then
    AServer := Parts[0];
end;

{ THistoryFile }

function THistoryFile.GetSummary(ACategory: THistoryCategory): TCategorySummary;
begin
  Result := FSummary[ACategory];
end;

function THistoryFile.ReadNumber(ASize: Integer): Int64;
var
  I: Integer;
begin
  if FPos + ASize > Length(FData) then
    raise EHistoryFormat.CreateFmt('The file ends at byte %d, in the middle of a value', [Length(FData)]);
  Result := 0;
  for I := 0 to ASize - 1 do
    Result := (Result shl 8) or FData[FPos + I];
  Inc(FPos, ASize);
end;

function THistoryFile.ReadText: string;
var
  TextLength: Integer;
begin
  TextLength := ReadNumber(2);
  if TextLength > MAX_TEXT_LENGTH then
    raise EHistoryFormat.CreateFmt('Text of %d bytes at byte %d; expected a name', [TextLength, FPos]);
  if FPos + TextLength > Length(FData) then
    raise EHistoryFormat.CreateFmt('The file ends at byte %d, in the middle of a name', [Length(FData)]);
  Result := TEncoding.UTF8.GetString(FData, FPos, TextLength);
  Inc(FPos, TextLength);
  if ReadNumber(1) <> 0 then
    raise EHistoryFormat.CreateFmt('Name without an end mark at byte %d', [FPos - 1]);
end;

procedure THistoryFile.SkipAccount;
begin
  ReadNumber(4);
  ReadText;
end;

function THistoryFile.ReadItem(out AItemId: Cardinal): string;
var
  Subtype, Level, Last: Cardinal;
  Extra: TArray<Cardinal>;
  I: Integer;
begin
  AItemId := ReadNumber(4);
  Subtype := ReadNumber(4);
  Level := ReadNumber(1);
  Last := ReadNumber(4);
  SetLength(Extra, ReadNumber(1));
  if Length(Extra) > WRIT_NUMBERS then
    raise EHistoryFormat.CreateFmt('Item with %d extra numbers at byte %d; at most %d are known', [Length(Extra), FPos - 1, WRIT_NUMBERS]);
  for I := 0 to High(Extra) do
    Extra[I] := ReadNumber(4);
  Result := MakeItemKey(AItemId, Subtype, Level, Last, Extra);
end;

procedure THistoryFile.ReadEventBody(ACategory: THistoryCategory; var ASale: TSaleRecord);
var
  IgnoredId: Cardinal;
begin
  ReadNumber(1); // event type
  case ACategory of
    hcRoster:
      begin
        SkipAccount;
        SkipAccount;
        ReadNumber(1); // rank
      end; // hcRoster
    hcBankItems:
      begin
        SkipAccount;
        ReadItem(IgnoredId);
        ReadNumber(2); // quantity
      end; // hcBankItems
    hcBankGold:
      begin
        SkipAccount;
        ReadNumber(1); // currency
        ReadNumber(4); // amount
        ReadText; // kiosk
      end; // hcBankGold
    hcTrader:
      begin
        ReadNumber(4);
        ASale.Seller := ReadText;
        SkipAccount; // buyer
        ASale.ItemKey := ReadItem(ASale.ItemId);
        ReadNumber(9); // enchantment: id, subtype, level
        ASale.Quantity := ReadNumber(2);
        ASale.Price := ReadNumber(4);
        ASale.Tax := ReadNumber(4);
      end; // hcTrader
    hcMilestones:
      ; // only the type
    hcActivity:
      SkipAccount;
    hcAllianceWar:
      begin
        SkipAccount;
        ReadNumber(4); // keep
        ReadNumber(4); // campaign
      end; // hcAllianceWar
  end; // case ACategory of
end;

procedure THistoryFile.ReadCategory(ACategory: THistoryCategory);
const
  RANGE_SIZE = 33;
  SMALLEST_EVENT = 18;
  EARLIEST_TIME = 1388534400; // 2014-01-01; the game was released that year
  LATEST_TIME = 4102444800; // 2100-01-01
var
  Range: THistoryRange;
  Sale: TSaleRecord;
  RangeCount, EventCount: Int64;
  I, Found: Integer;
  Hidden: Boolean;
begin
  RangeCount := ReadNumber(4);
  if RangeCount * RANGE_SIZE > Length(FData) - FPos then
    raise EHistoryFormat.CreateFmt('%s: %d ranges do not fit in the file', [CATEGORY_NAMES[ACategory], RangeCount]);
  FSummary[ACategory].Ranges := RangeCount;
  if ACategory = hcTrader then
    SetLength(FRanges, RangeCount);
  for I := 0 to RangeCount - 1 do
  begin
    Range.NewestTime := ReadNumber(8);
    Range.OldestTime := ReadNumber(8);
    Range.NewestId := ReadNumber(8);
    Range.OldestId := ReadNumber(8);
    Range.Flag := ReadNumber(1);
    if ACategory = hcTrader then
      FRanges[I] := Range;
  end; // for I := 0 to RangeCount - 1 do

  FSummary[ACategory].Visible := ReadNumber(4);
  FSummary[ACategory].Hidden := ReadNumber(4);
  EventCount := Int64(FSummary[ACategory].Visible) + FSummary[ACategory].Hidden;
  if (EventCount < 0) or (EventCount * SMALLEST_EVENT > Length(FData) - FPos) then
    raise EHistoryFormat.CreateFmt('%s: %d events do not fit in the file', [CATEGORY_NAMES[ACategory], EventCount]);

  Found := 0;
  if ACategory = hcTrader then
    SetLength(FSales, EventCount);
  for I := 0 to EventCount - 1 do
  begin
    Sale := Default(TSaleRecord);
    Sale.EventId := ReadNumber(8);
    Sale.SaleTime := ReadNumber(8);
    if (Sale.SaleTime < EARLIEST_TIME) or (Sale.SaleTime > LATEST_TIME) then
      raise EHistoryFormat.CreateFmt('%s: event %d of %d has no valid time (byte %d)', [CATEGORY_NAMES[ACategory], I + 1, EventCount, FPos - 8]);
    ReadEventBody(ACategory, Sale);
    Hidden := ReadNumber(1) <> 0;
    if (ACategory = hcTrader) and (not Hidden) then
    begin
      if (Sale.Quantity <= 0) or (Sale.Price < 0) then
        raise EHistoryFormat.CreateFmt('Sale %d has quantity %d and price %d', [Sale.EventId, Sale.Quantity, Sale.Price]);
      FSales[Found] := Sale;
      Inc(Found);
    end; // if (ACategory = hcTrader) and (not Hidden) then
  end; // for I := 0 to EventCount - 1 do
  if ACategory = hcTrader then
    SetLength(FSales, Found);
end;

procedure THistoryFile.LoadFromBytes(const AData: TBytes);
var
  Category: THistoryCategory;
begin
  FData := AData;
  FPos := 0;
  FRanges := nil;
  FSales := nil;
  FTrailingProblem := '';
  FillChar(FSummary, SizeOf(FSummary), 0);
  try
    FVersion := ReadNumber(1);
    if FVersion <> HISTORY_FILE_VERSION then
      raise EHistoryFormat.CreateFmt('File format version %d; this program knows version %d. The game has probably been updated.',
        [FVersion, HISTORY_FILE_VERSION]);

    for Category := hcRoster to hcTrader do
      ReadCategory(Category);

    // Nothing after the sales is needed. It is still read, because a file that adds up to the last byte was certainly understood.
    try
      for Category := hcMilestones to hcAllianceWar do
        ReadCategory(Category);
      if FPos <> Length(FData) then
        FTrailingProblem := Format('%d bytes left over at the end', [Length(FData) - FPos]);
    except
      on E: EHistoryFormat do
        FTrailingProblem := E.Message;
    end;
  finally
    FData := nil;
  end;
end;

procedure THistoryFile.LoadFromFile(const AFileName: string);
var
  Stream: TFileStream;
  Data: TBytes;
begin
  if not ParseHistoryFileName(AFileName, FServer, FGuildId) then
    raise EHistoryFormat.CreateFmt('%s is not named like a guild history file', [TPath.GetFileName(AFileName)]);

  // Deny nothing: the game must always be able to replace its file.
  Stream := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Data, Stream.Size);
    if Length(Data) > 0 then
      Stream.ReadBuffer(Data[0], Length(Data));
  finally
    Stream.Free;
  end;
  LoadFromBytes(Data);
end;

function THistoryFile.CountSalesOutsideRanges: Integer;
var
  Sale: TSaleRecord;
  Range: THistoryRange;
  Inside: Boolean;
begin
  Result := 0;
  for Sale in FSales do
  begin
    Inside := False;
    for Range in FRanges do
      if (Sale.EventId >= Range.OldestId) and (Sale.EventId <= Range.NewestId) then
      begin
        Inside := True;
        Break;
      end; // if (Sale.EventId >= Range.OldestId) and (Sale.EventId <= Range.NewestId) then
    if not Inside then
      Inc(Result);
  end; // for Sale in FSales do
end;

function THistoryFile.CountHoles(ASince: Int64): Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to High(FRanges) - 1 do
    // The game sometimes leaves the old range behind after joining two; overlapping ranges are no hole.
    if (FRanges[I].OldestTime > ASince) and (FRanges[I].OldestId > FRanges[I + 1].NewestId) then
      Inc(Result);
end;

end.
