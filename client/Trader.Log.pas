unit Trader.Log;

{
  Trader.Log - collects messages from any thread; the window takes them over with a timer.

  NOTE: a verbose run can produce thousands of lines in a second. Collecting them and showing them in blocks keeps the window usable, where one
  message per line across threads would not.
}

interface

uses
  System.SysUtils, System.Classes, System.SyncObjs, System.Generics.Collections;

type
  TLogLevel = (llError, llWarning, llInfo, llDetail);

  TTraderLog = class
  private
    FLock: TCriticalSection;
    FLines: TList<string>;
    FVerbose: Boolean;
    procedure Add(ALevel: TLogLevel; const AMessage: string);
  public
    constructor Create;
    destructor Destroy; override;
    procedure Error(const AMessage: string);
    procedure Warning(const AMessage: string);
    procedure Info(const AMessage: string);
    // Only kept when Verbose is on. Check Verbose first where building the message costs something.
    procedure Detail(const AMessage: string);
    // Hands over everything collected since the last call.
    function TakeLines: TArray<string>;
    property Verbose: Boolean read FVerbose write FVerbose;
  end;

implementation

const
  LEVEL_TEXT: array [TLogLevel] of string = ('ERROR    ', 'WARNING  ', '', '  ');

constructor TTraderLog.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FLines := TList<string>.Create;
end;

destructor TTraderLog.Destroy;
begin
  FLines.Free;
  FLock.Free;
  inherited Destroy;
end;

procedure TTraderLog.Add(ALevel: TLogLevel; const AMessage: string);
var
  Line: string;
begin
  Line := FormatDateTime('yyyy-mm-dd hh:nn:ss.zzz', Now) + '  ' + LEVEL_TEXT[ALevel] + AMessage;
  FLock.Enter;
  try
    FLines.Add(Line);
  finally
    FLock.Leave;
  end;
end;

procedure TTraderLog.Error(const AMessage: string);
begin
  Add(llError, AMessage);
end;

procedure TTraderLog.Warning(const AMessage: string);
begin
  Add(llWarning, AMessage);
end;

procedure TTraderLog.Info(const AMessage: string);
begin
  Add(llInfo, AMessage);
end;

procedure TTraderLog.Detail(const AMessage: string);
begin
  if FVerbose then
    Add(llDetail, AMessage);
end;

function TTraderLog.TakeLines: TArray<string>;
begin
  FLock.Enter;
  try
    Result := FLines.ToArray;
    FLines.Clear;
  finally
    FLock.Leave;
  end;
end;

end.
