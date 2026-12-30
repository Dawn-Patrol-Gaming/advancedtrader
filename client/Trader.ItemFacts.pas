unit Trader.ItemFacts;

{
  Trader.ItemFacts - what the game knows about an item and its link does not say: name, type, trait, armor weight, quality and level.

  Tamriel Trade Centre's price file is sorted by these. The client lists the items it cannot name in the price file; the addon looks them up in game a
  few at a time (Items.lua) and saves the answers; the client keeps them in its database, so each item is asked for once.

  A question ("word") is the item key itself, or "w" and the key of a sealed master writ, which asks what the writ wants made.
  An answer is one line:   word;special type;type;trait;armor weight;quality;level;name     or     wkey;name of the wanted item
}

interface

uses
  System.SysUtils, System.Generics.Collections;

const
  MAX_WANTED = 20000; // questions per session; keeps the addon's saved file around a megabyte
  WRIT_PREFIX = 'w';

  ITEM_TYPE_POTION = 7;
  ITEM_TYPE_POISON = 30;

  WRIT_CODE_POTION = 199; // first writ number of alchemy writs
  WRIT_CODE_POISON = 239;

type
  TKeyNumbers = array [0 .. 9] of Cardinal; // item id, subtype, level, six writ numbers, last number

  TItemFact = record
    Name: string;
    SpecialType: Integer;
    ItemType: Integer;
    Trait: Integer;
    ArmorWeight: Integer; // 0 none, 1 light, 2 medium, 3 heavy
    Quality: Integer; // as in the game: 1 normal to 5 legendary
    Level: Integer; // champion points count on from 50
  end;

  // Whether the game has said what an item is. The numbers are stored in the database.
  TNameState = (nsWaiting, nsNamed, nsUnknownToGame);

  TItemFacts = class
  private
    FItems: TDictionary<string, TItemFact>;
    FWrits: TDictionary<string, string>;
  public
    constructor Create;
    destructor Destroy; override;
    // Returns False when the line is no answer. AIsNew tells whether anything was not known before.
    function AddAnswer(const ALine: string; out AIsNew: Boolean): Boolean;
    function TryGetItem(const AItemKey: string; out AFact: TItemFact): Boolean;
    // A writ waits until the game has also said what it wants made.
    function NameState(const AItemKey: string): TNameState;
    // The name, or the key while the item has no name yet.
    function Describe(const AItemKey: string): string;
    // Questions still open for these items, in this order.
    function OpenQuestions(const AItemKeys: TArray<string>; AMax: Integer; out AOpen: Integer): TArray<string>;
    property Items: TDictionary<string, TItemFact> read FItems;
    // Question about a writ (WritQuestion) -> name of the wanted item; empty when the game did not say.
    property Writs: TDictionary<string, string> read FWrits;
  end;

function ParseItemKey(const AItemKey: string; out ANumbers: TKeyNumbers): Boolean;
function IsWrit(const ANumbers: TKeyNumbers): Boolean;
function IsAlchemyWrit(const ANumbers: TKeyNumbers): Boolean;
// Writs that want the same thing made, apart from set, trait and style, have the same question.
function WritQuestion(const ANumbers: TKeyNumbers): string;
// What a writ pays; rounded as the game does it, a half down.
function WritVouchers(const ANumbers: TKeyNumbers): Integer;

implementation

function ParseItemKey(const AItemKey: string; out ANumbers: TKeyNumbers): Boolean;
var
  Index: Integer;
  Value: UInt64;
  C: Char;
  HasDigit: Boolean;
begin
  ANumbers := Default(TKeyNumbers);
  Index := 0;
  Value := 0;
  HasDigit := False;
  for C in AItemKey do
    if CharInSet(C, ['0' .. '9']) then
    begin
      Value := Value * 10 + Cardinal(Ord(C) - Ord('0'));
      if Value > High(Cardinal) then
        Exit(False);
      HasDigit := True;
    end // if CharInSet(C, ['0' .. '9']) then
    else
    begin
      if (C <> ':') or (not HasDigit) or (Index >= High(ANumbers)) then
        Exit(False);
      ANumbers[Index] := Value;
      Inc(Index);
      Value := 0;
      HasDigit := False;
    end; // else if CharInSet(C, ['0' .. '9']) then
  Result := HasDigit and ((Index = 2) or (Index = High(ANumbers)));
  if Result then
    ANumbers[Index] := Value;
end;

function IsWrit(const ANumbers: TKeyNumbers): Boolean;
begin
  Result := ANumbers[3] <> 0;
end;

function IsAlchemyWrit(const ANumbers: TKeyNumbers): Boolean;
begin
  Result := (ANumbers[3] = WRIT_CODE_POTION) or (ANumbers[3] = WRIT_CODE_POISON);
end;

function BaseKey(const ANumbers: TKeyNumbers): string;
begin
  Result := Format('%u:%u:%u', [ANumbers[0], ANumbers[1], ANumbers[2]]);
end;

function WritQuestion(const ANumbers: TKeyNumbers): string;
begin
  Result := Format('%s:%u:%u:%u', [BaseKey(ANumbers), ANumbers[3], ANumbers[4], ANumbers[5]]);
  if IsAlchemyWrit(ANumbers) then
    Result := Result + ':' + UIntToStr(ANumbers[6]);
end;

function WritVouchers(const ANumbers: TKeyNumbers): Integer;
begin
  Result := (ANumbers[High(ANumbers)] + 4999) div 10000;
end;

{ TItemFacts }

constructor TItemFacts.Create;
begin
  inherited Create;
  FItems := TDictionary<string, TItemFact>.Create;
  FWrits := TDictionary<string, string>.Create;
end;

destructor TItemFacts.Destroy;
begin
  FWrits.Free;
  FItems.Free;
  inherited Destroy;
end;

function TItemFacts.AddAnswer(const ALine: string; out AIsNew: Boolean): Boolean;
const
  FIELDS = 8;
var
  Parts: TArray<string>;
  Numbers: TKeyNumbers;
  Fact: TItemFact;
  Question: string;
begin
  AIsNew := False;
  Result := False;
  if ALine.StartsWith(WRIT_PREFIX) then
  begin
    Parts := ALine.Substring(1).Split([';']);
    if (Length(Parts) <> 2) or (not ParseItemKey(Parts[0], Numbers)) or (not IsWrit(Numbers)) then
      Exit;
    Question := WritQuestion(Numbers);
    AIsNew := not FWrits.ContainsKey(Question);
    if AIsNew then
      FWrits.Add(Question, Parts[1]);
    Exit(True);
  end; // if ALine.StartsWith(WRIT_PREFIX) then

  Parts := ALine.Split([';']);
  if (Length(Parts) <> FIELDS) or (not ParseItemKey(Parts[0], Numbers)) then
    Exit;
  Fact := Default(TItemFact);
  if not (TryStrToInt(Parts[1], Fact.SpecialType) and TryStrToInt(Parts[2], Fact.ItemType) and TryStrToInt(Parts[3], Fact.Trait) and
    TryStrToInt(Parts[4], Fact.ArmorWeight) and TryStrToInt(Parts[5], Fact.Quality) and TryStrToInt(Parts[6], Fact.Level)) then
    Exit;
  Fact.Name := Parts[7];
  AIsNew := not FItems.ContainsKey(Parts[0]);
  if AIsNew then
    FItems.Add(Parts[0], Fact);
  Result := True;
end;

// A writ is described by its first three numbers; the rest says what it wants.
function FactKey(const AItemKey: string; const ANumbers: TKeyNumbers): string;
begin
  if IsWrit(ANumbers) then
    Result := BaseKey(ANumbers)
  else
    Result := AItemKey;
end;

function TItemFacts.TryGetItem(const AItemKey: string; out AFact: TItemFact): Boolean;
var
  Numbers: TKeyNumbers;
begin
  AFact := Default(TItemFact);
  Result := ParseItemKey(AItemKey, Numbers) and FItems.TryGetValue(FactKey(AItemKey, Numbers), AFact) and (AFact.Name <> '');
end;

function TItemFacts.NameState(const AItemKey: string): TNameState;
var
  Numbers: TKeyNumbers;
  Fact: TItemFact;
begin
  if not ParseItemKey(AItemKey, Numbers) then
    Exit(nsUnknownToGame);
  if (not FItems.TryGetValue(FactKey(AItemKey, Numbers), Fact)) or (IsWrit(Numbers) and (not FWrits.ContainsKey(WritQuestion(Numbers)))) then
    Exit(nsWaiting);
  if Fact.Name = '' then
    Exit(nsUnknownToGame);
  Result := nsNamed;
end;

function TItemFacts.Describe(const AItemKey: string): string;
var
  Fact: TItemFact;
begin
  if TryGetItem(AItemKey, Fact) then
    Result := Format('%s (%s)', [Fact.Name, AItemKey])
  else
    Result := AItemKey;
end;

function TItemFacts.OpenQuestions(const AItemKeys: TArray<string>; AMax: Integer; out AOpen: Integer): TArray<string>;
var
  ItemKey: string;
  Numbers: TKeyNumbers;
  Asked: TDictionary<string, Boolean>;
  Words: TList<string>;

  procedure Ask(const AQuestion, AWord: string);
  begin
    if not Asked.TryAdd(AQuestion, True) then
      Exit;
    Inc(AOpen);
    if Words.Count < AMax then
      Words.Add(AWord);
  end;

begin
  AOpen := 0;
  Asked := TDictionary<string, Boolean>.Create;
  Words := TList<string>.Create;
  try
    for ItemKey in AItemKeys do
    begin
      if not ParseItemKey(ItemKey, Numbers) then
        Continue;
      if not FItems.ContainsKey(FactKey(ItemKey, Numbers)) then
        Ask(FactKey(ItemKey, Numbers), FactKey(ItemKey, Numbers));
      if IsWrit(Numbers) and (not FWrits.ContainsKey(WritQuestion(Numbers))) then
        Ask(WRIT_PREFIX + WritQuestion(Numbers), WRIT_PREFIX + ItemKey);
    end; // for ItemKey in AItemKeys do
    Result := Words.ToArray;
  finally
    Words.Free;
    Asked.Free;
  end;
end;

end.
