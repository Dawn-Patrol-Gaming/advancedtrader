unit Trader.LuaText;

{
  Trader.LuaText - reads the data tables in Lua files: ["text"]=, [number]=, "text", numbers and nested tables. It does not run anything.

  The price files of Tamriel Trade Centre and ESO-Hub are several megabytes, so this works on the bytes and makes strings only where asked to.
}

interface

uses
  System.SysUtils;

type
  // The file is not what was expected; most likely another program is still writing it.
  ELuaText = class(Exception);

  TLuaReader = class
  private
    FData: TBytes;
    FPos: Integer;
    procedure SkipSpace;
    procedure Fail(const AExpected: string);
  public
    constructor Create(const AData: TBytes);
    // Moves behind the next occurrence of AText. Returns False, without moving, when there is none.
    function SkipPast(const AText: string): Boolean;
    procedure NeedPast(const AText: string);
    function NextIs(AChar: Char): Boolean;
    function Take(AChar: Char): Boolean;
    procedure Need(AChar: Char);
    // ["text"]= or [number]=
    function ReadKey: string;
    function ReadText: string;
    function ReadNumber: Double;
  end;

// Denies nothing: the program a file belongs to must always be able to replace it.
function LoadSharedFile(const AFileName: string): TBytes;

implementation

uses
  System.Classes;

function LoadSharedFile(const AFileName: string): TBytes;
var
  Stream: TFileStream;
begin
  Stream := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Result, Stream.Size);
    if Length(Result) > 0 then
      Stream.ReadBuffer(Result[0], Length(Result));
  finally
    Stream.Free;
  end;
end;

constructor TLuaReader.Create(const AData: TBytes);
begin
  inherited Create;
  FData := AData;
end;

procedure TLuaReader.Fail(const AExpected: string);
begin
  if FPos >= Length(FData) then
    raise ELuaText.CreateFmt('The file ends at byte %d where %s should be', [Length(FData), AExpected]);
  raise ELuaText.CreateFmt('Byte %d is "%s" where %s should be', [FPos, Char(FData[FPos]), AExpected]);
end;

procedure TLuaReader.SkipSpace;
begin
  while (FPos < Length(FData)) and (FData[FPos] in [9, 10, 13, 32]) do
    Inc(FPos);
end;

function TLuaReader.SkipPast(const AText: string): Boolean;
var
  Wanted: TBytes;
  I: Integer;
begin
  Result := False;
  Wanted := TEncoding.UTF8.GetBytes(AText);
  for I := FPos to Length(FData) - Length(Wanted) do
    if (FData[I] = Wanted[0]) and CompareMem(@FData[I], @Wanted[0], Length(Wanted)) then
    begin
      FPos := I + Length(Wanted);
      Exit(True);
    end; // if (FData[I] = Wanted[0]) and ...
end;

procedure TLuaReader.NeedPast(const AText: string);
begin
  if not SkipPast(AText) then
    raise ELuaText.CreateFmt('"%s" was not found', [AText]);
end;

function TLuaReader.NextIs(AChar: Char): Boolean;
begin
  SkipSpace;
  Result := (FPos < Length(FData)) and (FData[FPos] = Ord(AChar));
end;

function TLuaReader.Take(AChar: Char): Boolean;
begin
  Result := NextIs(AChar);
  if Result then
    Inc(FPos);
end;

procedure TLuaReader.Need(AChar: Char);
begin
  if not Take(AChar) then
    Fail('"' + AChar + '"');
end;

function TLuaReader.ReadKey: string;
var
  Start: Integer;
begin
  Need('[');
  if NextIs('"') then
    Result := ReadText
  else
  begin
    Start := FPos;
    while (FPos < Length(FData)) and (FData[FPos] in [Ord('-'), Ord('0') .. Ord('9')]) do
      Inc(FPos);
    if FPos = Start then
      Fail('a number');
    Result := TEncoding.ASCII.GetString(FData, Start, FPos - Start);
  end; // else if NextIs('"') then
  Need(']');
  Need('=');
end;

function TLuaReader.ReadText: string;
var
  Start: Integer;
  Escaped: Boolean;
begin
  Need('"');
  Start := FPos;
  Escaped := False;
  while (FPos < Length(FData)) and (FData[FPos] <> Ord('"')) do
  begin
    if FData[FPos] = Ord('\') then
    begin
      Escaped := True;
      Inc(FPos);
    end; // if FData[FPos] = Ord('\') then
    Inc(FPos);
  end; // while (FPos < Length(FData)) and (FData[FPos] <> Ord('"')) do
  if FPos >= Length(FData) then
    Fail('the end of a text');
  Result := TEncoding.UTF8.GetString(FData, Start, FPos - Start);
  Inc(FPos);
  if Escaped then
    Result := Result.Replace('\"', '"').Replace('\n', #10).Replace('\\', '\');
end;

function TLuaReader.ReadNumber: Double;
var
  Start: Integer;
begin
  SkipSpace;
  Start := FPos;
  while (FPos < Length(FData)) and (FData[FPos] in [Ord('-'), Ord('+'), Ord('.'), Ord('0') .. Ord('9'), Ord('e'), Ord('E')]) do
    Inc(FPos);
  if not TryStrToFloat(TEncoding.ASCII.GetString(FData, Start, FPos - Start), Result, TFormatSettings.Invariant) then
  begin
    FPos := Start;
    Fail('a number');
  end; // if not TryStrToFloat(...) then
end;

end.
