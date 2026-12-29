unit Trader.GameFiles;

{
  Trader.GameFiles - the game's folders, what AdvancedTrader has saved there, and the price file the addon loads.

  NOTE: the price file is an addon of its own, AddOns\AdvancedTraderData. It cannot be part of AddOns\AdvancedTrader, because Deploy.ps1 mirrors
  that folder and would delete it.
}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, Trader.Market;

const
  DATA_ADDON = 'AdvancedTraderData';

type
  // What the addon knows and the history files do not: the user's own accounts and the guild names.
  TAddonFacts = class
  private
    FAccounts: TStringList;
    FGuildNames: TDictionary<Int64, string>;
    FGuildOrder: TList<Int64>;
    FGuildOrderText: string;
    FItemAnswers: TStringList;
    FRegion: string;
    procedure ReadGuildOrder(const AText: string);
    procedure ReadItemAnswers(const AData: TBytes);
  public
    constructor Create;
    destructor Destroy; override;
    procedure LoadFromText(const AText: string);
    procedure LoadFromFile(const AFileName: string);
    function IsOwnAccount(const AName: string): Boolean;
    // Place in the game's guild menu, from 0; guilds that are not in it come after all others.
    function GuildPlace(AGuildId: Int64): Integer;
    property Accounts: TStringList read FAccounts; // without the @
    property GuildNames: TDictionary<Int64, string> read FGuildNames;
    property GuildOrder: string read FGuildOrderText; // changes when the order does
    // The addon's answers about items; see Trader.ItemFacts.
    property ItemAnswers: TStringList read FItemAnswers;
    property Region: string read FRegion; // NA or EU; NA until the addon has saved something
  end;

  TPriceFileContent = record
    Region: string;
    Market: TMarket;
  end;

// Documents\Elder Scrolls Online\live, wherever Windows keeps the Documents folder.
function DefaultLiveFolder: string;
function HistoryFolder(const ALiveFolder: string): string;
function AddOnsFolder(const ALiveFolder: string): string;
function SavedVariablesFile(const ALiveFolder: string): string;

function EsoHubPriceFiles(const ALiveFolder, ARegion: string): TArray<string>;
function TtcPriceFile(const ALiveFolder, ARegion: string): string;
function TtcNameFile(const ALiveFolder: string): string;

function BuildPriceFile(const AContent: TPriceFileContent): string;
// Writes the price file when it differs from what is there. Returns False when nothing had to change.
function WritePriceFile(const ALiveFolder: string; const AContent: TPriceFileContent; ACreated: TDateTime): Boolean;

implementation

uses
  Winapi.Windows, System.IOUtils, System.DateUtils, System.RegularExpressions, System.Hash, Trader.LuaText, Trader.ItemFacts;

const
  DEFAULT_REGION = 'NA';
  ANSWER_SEPARATOR = '^';
  CREATED_PREFIX = '    created = ';
  FALLBACK_API_VERSION = '101051 101052';

function DefaultLiveFolder: string;
begin
  Result := TPath.Combine(TPath.GetDocumentsPath, 'Elder Scrolls Online\live');
end;

function HistoryFolder(const ALiveFolder: string): string;
begin
  Result := TPath.Combine(ALiveFolder, 'GuildHistory');
end;

function AddOnsFolder(const ALiveFolder: string): string;
begin
  Result := TPath.Combine(ALiveFolder, 'AddOns');
end;

function SavedVariablesFile(const ALiveFolder: string): string;
begin
  Result := TPath.Combine(ALiveFolder, 'SavedVariables\AdvancedTrader.lua');
end;

function EsoHubPriceFiles(const ALiveFolder, ARegion: string): TArray<string>;
var
  Folder: string;
begin
  Folder := TPath.Combine(AddOnsFolder(ALiveFolder), 'LibEsoHubPrices');
  if TDirectory.Exists(Folder) then
    Result := TDirectory.GetFiles(Folder, 'PriceData' + ARegion + '*.lua')
  else
    Result := nil;
end;

function TtcPriceFile(const ALiveFolder, ARegion: string): string;
begin
  Result := TPath.Combine(AddOnsFolder(ALiveFolder), 'TamrielTradeCentre\PriceTable' + ARegion + '.lua');
end;

// NOTE: English only. The addon does not collect names in another language either; TTC's own addon still works there.
function TtcNameFile(const ALiveFolder: string): string;
begin
  Result := TPath.Combine(AddOnsFolder(ALiveFolder), 'TamrielTradeCentre\ItemLookUpTable_EN.lua');
end;

// The game reads UTF-8 without a byte order mark.
procedure WriteWholeFile(const AFileName, AText: string);
var
  TempName: string;
  Encoding: TEncoding;
begin
  TempName := AFileName + '.new';
  Encoding := TUTF8Encoding.Create(False);
  try
    TFile.WriteAllText(TempName, AText, Encoding);
  finally
    Encoding.Free;
  end;
  // Swapped in as a whole, so the game never loads half a file.
  if not MoveFileEx(PChar(TempName), PChar(AFileName), MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH) then
    RaiseLastOSError;
end;

// One statement per price, in functions of limited size: a single table would run into Lua's limit on constants per function.
procedure AppendLines(ABuilder: TStringBuilder; const ATable: string; const ALines: TArray<TPriceLine>);
const
  LINES_PER_FUNCTION = 10000;
var
  I: Integer;
begin
  for I := 0 to High(ALines) do
  begin
    if I mod LINES_PER_FUNCTION = 0 then
      ABuilder.Append('do local p = AdvancedTraderData.').Append(ATable).Append(' local function Fill()'#10);
    ABuilder.Append('p["').Append(ALines[I].Key).Append('"]="').Append(ALines[I].Value).Append('"'#10);
    if (I mod LINES_PER_FUNCTION = LINES_PER_FUNCTION - 1) or (I = High(ALines)) then
      ABuilder.Append('end Fill() end'#10);
  end; // for I := 0 to High(ALines) do
end;

// Subtypes of the items that exist at level 1. Links from the craft bag have no subtype, so the addon tries these.
function SubtypesAtLevelOne(const ALines: TArray<TPriceLine>): string;
var
  Line: TPriceLine;
  Numbers: TKeyNumbers;
  Found: TDictionary<Cardinal, Boolean>;
  Subtypes: TArray<Cardinal>;
  Subtype: Cardinal;
begin
  Found := TDictionary<Cardinal, Boolean>.Create;
  try
    for Line in ALines do
      if ParseItemKey(Line.Key, Numbers) and (Numbers[2] = 1) and (not IsWrit(Numbers)) then
        Found.AddOrSetValue(Numbers[1], True);
    Subtypes := Found.Keys.ToArray;
  finally
    Found.Free;
  end;
  TArray.Sort<Cardinal>(Subtypes);
  Result := '';
  for Subtype in Subtypes do
    Result := Result + ' ' + UIntToStr(Subtype);
  Result := Trim(Result);
end;

function BuildPriceFile(const AContent: TPriceFileContent): string;
const
  WORDS_PER_LINE = 200;
var
  Builder: TStringBuilder;
  Words: string;
  First: Integer;
begin
  Builder := TStringBuilder.Create;
  try
    Builder.Append('    region = "').Append(AContent.Region).Append('",'#10);
    Builder.Append('    subtypes = "').Append(SubtypesAtLevelOne(AContent.Market.Items)).Append('",'#10);
    // A new number whenever the questions change, so that the addon knows when to start over.
    Words := string.Join(' ', AContent.Market.Wanted);
    Builder.Append('    wantedId = ').Append(THashBobJenkins.GetHashValue(Words) and MaxInt).Append(','#10);
    // All open questions, these included, for /atitems.
    Builder.Append('    wantedOpen = ').Append(AContent.Market.Open).Append(','#10);
    Builder.Append('    wanted = {'#10);
    First := 0;
    while First < Length(AContent.Market.Wanted) do
    begin
      Builder.Append('"').Append(string.Join(' ', Copy(AContent.Market.Wanted, First, WORDS_PER_LINE))).Append('",'#10);
      Inc(First, WORDS_PER_LINE);
    end; // while First < Length(AContent.Market.Wanted) do
    Builder.Append('    },'#10'    items = {},'#10'    writs = {},'#10'}'#10);
    AppendLines(Builder, 'items', AContent.Market.Items);
    AppendLines(Builder, 'writs', AContent.Market.Writs);
    Result := Builder.ToString;
  finally
    Builder.Free;
  end;
end;

function ReadApiVersion(const AAddOnsFolder: string): string;
var
  Manifest: string;
  Match: TMatch;
begin
  Result := FALLBACK_API_VERSION;
  Manifest := TPath.Combine(AAddOnsFolder, 'AdvancedTrader\AdvancedTrader.txt');
  if not TFile.Exists(Manifest) then
    Exit;
  Match := TRegEx.Match(TFile.ReadAllText(Manifest, TEncoding.UTF8), '(?m)^## APIVersion: ([\d ]+)');
  if Match.Success then
    Result := Trim(Match.Groups[1].Value);
end;

function WritePriceFile(const ALiveFolder: string; const AContent: TPriceFileContent; ACreated: TDateTime): Boolean;
const
  PRICE_LUA = 'Prices.lua';
var
  Folder, PriceName, ManifestName, Prices, Existing, Manifest: string;
begin
  if not TDirectory.Exists(AddOnsFolder(ALiveFolder)) then
    raise EDirectoryNotFoundException.CreateFmt('The AddOns folder does not exist: %s', [AddOnsFolder(ALiveFolder)]);
  Folder := TPath.Combine(AddOnsFolder(ALiveFolder), DATA_ADDON);
  TDirectory.CreateDirectory(Folder);

  // Same API version as AdvancedTrader itself, so both become out of date together.
  Manifest := '## Title: AdvancedTrader Data'#13#10 +
    '## Description: Prices from TTC, ESO-Hub and your own guilds, written by the AdvancedTrader client. Do not edit.'#13#10 +
    '## Author: @g0thiCiCecReaM'#13#10 +
    '## Version: 1'#13#10 +
    '## AddOnVersion: 1'#13#10 +
    '## APIVersion: ' + ReadApiVersion(AddOnsFolder(ALiveFolder)) + #13#10 +
    '## IsLibrary: true'#13#10#13#10 +
    PRICE_LUA + #13#10;
  ManifestName := TPath.Combine(Folder, DATA_ADDON + '.addon');
  if (not TFile.Exists(ManifestName)) or (TFile.ReadAllText(ManifestName, TEncoding.UTF8) <> Manifest) then
    WriteWholeFile(ManifestName, Manifest);

  PriceName := TPath.Combine(Folder, PRICE_LUA);
  Prices := BuildPriceFile(AContent);
  if TFile.Exists(PriceName) then
    Existing := TFile.ReadAllText(PriceName, TEncoding.UTF8)
  else
    Existing := '';
  Result := not Existing.EndsWith(Prices);
  if Result then
    WriteWholeFile(PriceName, '-- Written by the AdvancedTrader client. Do not edit; it is replaced whenever prices change.'#10 +
      'AdvancedTraderData = {'#10'    format = 3,'#10 + CREATED_PREFIX + IntToStr(DateTimeToUnix(ACreated, False)) + ','#10 + Prices);
end;

{ TAddonFacts }

constructor TAddonFacts.Create;
begin
  inherited Create;
  FAccounts := TStringList.Create(dupIgnore, True, False);
  FGuildNames := TDictionary<Int64, string>.Create;
  FGuildOrder := TList<Int64>.Create;
  FItemAnswers := TStringList.Create;
  FRegion := DEFAULT_REGION;
end;

destructor TAddonFacts.Destroy;
begin
  FItemAnswers.Free;
  FGuildOrder.Free;
  FGuildNames.Free;
  FAccounts.Free;
  inherited Destroy;
end;

procedure TAddonFacts.LoadFromText(const AText: string);
var
  Match: TMatch;
  Name: string;
begin
  FAccounts.Clear;
  FGuildNames.Clear;
  // ["@account"] = { ... } once per account that has used the addon
  for Match in TRegEx.Matches(AText, '\["@([^"]+)"\]\s*=') do
    FAccounts.Add(Match.Groups[1].Value);
  // ["guildNames"] holds ["NA Megaserver:610555"] = "name"; nothing else in the file has a text value under such a key
  for Match in TRegEx.Matches(AText, '\["[^":]+:(\d+)"\]\s*=\s*"((?:[^"\\]|\\.)*)"') do
  begin
    Name := Match.Groups[2].Value.Replace('\"', '"').Replace('\\', '\');
    FGuildNames.AddOrSetValue(StrToInt64(Match.Groups[1].Value), Name);
  end; // for Match in TRegEx.Matches(...) do
  ReadGuildOrder(AText);
  if AText.Contains('["EU Megaserver') and (not AText.Contains('["NA Megaserver')) then
    FRegion := 'EU'
  else
    FRegion := DEFAULT_REGION;
  ReadItemAnswers(TEncoding.UTF8.GetBytes(AText));
end;

// ["guildOrder"] = { ["NA Megaserver"] = "610555,528827" }, once per account
procedure TAddonFacts.ReadGuildOrder(const AText: string);
var
  Block, Server: TMatch;
  Id: string;
begin
  FGuildOrder.Clear;
  FGuildOrderText := EmptyStr;
  for Block in TRegEx.Matches(AText, '\["guildOrder"\]\s*=\s*\{([^}]*)\}') do
    for Server in TRegEx.Matches(Block.Groups[1].Value, '"([\d,]+)"') do
    begin
      FGuildOrderText := FGuildOrderText + Server.Groups[1].Value + ';';
      for Id in Server.Groups[1].Value.Split([','], TStringSplitOptions.ExcludeEmpty) do
        if not FGuildOrder.Contains(StrToInt64(Id)) then
          FGuildOrder.Add(StrToInt64(Id));
    end; // for Server in TRegEx.Matches(...) do
end;

function TAddonFacts.GuildPlace(AGuildId: Int64): Integer;
begin
  Result := FGuildOrder.IndexOf(AGuildId);
  if Result < 0 then
    Result := MaxInt;
end;

// ["itemFacts"] = { [1] = "answer^answer^...", [2] = ... }, once per account
procedure TAddonFacts.ReadItemAnswers(const AData: TBytes);
var
  Reader: TLuaReader;
  Answer: string;
begin
  FItemAnswers.Clear;
  Reader := TLuaReader.Create(AData);
  try
    while Reader.SkipPast('["itemFacts"]') do
    begin
      Reader.Need('=');
      Reader.Need('{');
      while not Reader.Take('}') do
      begin
        Reader.ReadKey;
        for Answer in Reader.ReadText.Split([ANSWER_SEPARATOR]) do
          if Answer <> '' then
            FItemAnswers.Add(Answer);
        Reader.Take(',');
      end; // while not Reader.Take('}') do
    end; // while Reader.SkipPast('["itemFacts"]') do
  finally
    Reader.Free;
  end;
end;

procedure TAddonFacts.LoadFromFile(const AFileName: string);
begin
  LoadFromText(TEncoding.UTF8.GetString(LoadSharedFile(AFileName)));
end;

function TAddonFacts.IsOwnAccount(const AName: string): Boolean;
begin
  Result := FAccounts.IndexOf(AName) >= 0;
end;

end.
