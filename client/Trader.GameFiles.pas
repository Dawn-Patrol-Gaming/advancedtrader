unit Trader.GameFiles;

{
  Trader.GameFiles - the game's folders, what AdvancedTrader has saved there, and the price file the addon loads.

  NOTE: the price file is an addon of its own, AddOns\AdvancedTraderData. It cannot be part of AddOns\AdvancedTrader, because Deploy.ps1 mirrors
  that folder and would delete it.
}

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, Trader.Prices;

const
  DATA_ADDON = 'AdvancedTraderData';

type
  // What the addon knows and the history files do not: the user's own accounts and the guild names.
  TAddonFacts = class
  private
    FAccounts: TStringList;
    FGuildNames: TDictionary<Int64, string>;
  public
    constructor Create;
    destructor Destroy; override;
    procedure LoadFromText(const AText: string);
    procedure LoadFromFile(const AFileName: string);
    function IsOwnAccount(const AName: string): Boolean;
    property Accounts: TStringList read FAccounts; // without the @
    property GuildNames: TDictionary<Int64, string> read FGuildNames;
  end;

// Documents\Elder Scrolls Online\live, wherever Windows keeps the Documents folder.
function DefaultLiveFolder: string;
function HistoryFolder(const ALiveFolder: string): string;
function AddOnsFolder(const ALiveFolder: string): string;
function SavedVariablesFile(const ALiveFolder: string): string;

function BuildPriceFile(const APrices: TArray<TGuildPrice>): string;
// Writes the price file when its prices differ from what is there. Returns False when nothing had to change.
function WritePriceFile(const ALiveFolder: string; const APrices: TArray<TGuildPrice>; ACreated: TDateTime): Boolean;

implementation

uses
  Winapi.Windows, System.IOUtils, System.DateUtils, System.RegularExpressions;

const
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

function BuildPriceFile(const APrices: TArray<TGuildPrice>): string;
var
  Builder: TStringBuilder;
  Price: TGuildPrice;
  Invariant: TFormatSettings;
begin
  Invariant := TFormatSettings.Invariant;
  Builder := TStringBuilder.Create;
  try
    Builder.Append('    guild = {'#10);
    for Price in APrices do
      if Price.Price > 0 then
        // "price per unit;number of sales"
        Builder.Append('["').Append(Price.ItemKey).Append('"]="').Append(FormatFloat('0.##', Price.Price, Invariant)).Append(';').Append(Price.Sales)
          .Append('",'#10);
    Builder.Append('    },'#10'}'#10);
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
  Manifest := TPath.Combine(AAddOnsFolder, 'AdvancedTrader\AdvancedTrader.addon');
  if not TFile.Exists(Manifest) then
    Exit;
  Match := TRegEx.Match(TFile.ReadAllText(Manifest, TEncoding.UTF8), '(?m)^## APIVersion: ([\d ]+)');
  if Match.Success then
    Result := Trim(Match.Groups[1].Value);
end;

function WritePriceFile(const ALiveFolder: string; const APrices: TArray<TGuildPrice>; ACreated: TDateTime): Boolean;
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
    '## Description: Prices from your own guilds, written by the AdvancedTrader client. Do not edit.'#13#10 +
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
  Prices := BuildPriceFile(APrices);
  if TFile.Exists(PriceName) then
    Existing := TFile.ReadAllText(PriceName, TEncoding.UTF8)
  else
    Existing := '';
  Result := not Existing.EndsWith(Prices);
  if Result then
    WriteWholeFile(PriceName, '-- Written by the AdvancedTrader client. Do not edit; it is replaced whenever new guild sales arrive.'#10 +
      'AdvancedTraderData = {'#10'    format = 1,'#10 + CREATED_PREFIX + IntToStr(DateTimeToUnix(ACreated, False)) + ','#10 + Prices);
end;

{ TAddonFacts }

constructor TAddonFacts.Create;
begin
  inherited Create;
  FAccounts := TStringList.Create(dupIgnore, True, False);
  FGuildNames := TDictionary<Int64, string>.Create;
end;

destructor TAddonFacts.Destroy;
begin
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
end;

procedure TAddonFacts.LoadFromFile(const AFileName: string);
var
  Stream: TFileStream;
  Data: TBytes;
begin
  Stream := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Data, Stream.Size);
    if Length(Data) > 0 then
      Stream.ReadBuffer(Data[0], Length(Data));
  finally
    Stream.Free;
  end;
  LoadFromText(TEncoding.UTF8.GetString(Data));
end;

function TAddonFacts.IsOwnAccount(const AName: string): Boolean;
begin
  Result := FAccounts.IndexOf(AName) >= 0;
end;

end.
