{***************************************************************}
{ FIBPlus - component library for direct access to Firebird and }
{ InterBase databases                                           }
{                                                               }
{  Please see the file License.txt for full license information }
{***************************************************************}

// FIBApi over the OO API of Firebird 3 and later (Firebird.pas). So far only what its
// classes will share: the master interface and the status.
//
// The outcome of a call goes into the status vector of the calling thread, laid out as the
// ISC API leaves it, so IFIBApi.Status of the legacy implementation and everything which
// reads the vector work for both APIs.

unit FIBApiOO;

interface

{$I FIB.inc}

uses
  // Firebird first: it declares many of the types and constants of the later units again
  Firebird, SysUtils, ibase, ib_externals, IB_Intf, FIB;

type
  // The status of one call: Start, make the call (it raises FbException on an error),
  // then Finish, whether it raised or not
  TFIBOOStatus = record
  private
    FStatus: IStatus;
  public
    procedure Start(const Master: IMaster);
    // Leaves the outcome in the status vector, True without an error
    function Finish: Boolean;
    property Status: IStatus read FStatus;
  end;

// The master interface of the client, nil for a client without the OO API
function FIBOOMaster(const ClientLibrary: IFIBClientLibrary): IMaster;

// Puts errors and warnings, each a status array ending with isc_arg_end or nil, into the
// status vector of the calling thread. The texts are copied
procedure FIBSetStatusVector(Errors, Warnings: PISC_STATUS);

implementation

const
  StatusTextsSize = 8192;

threadvar
  // what the string arguments of the status vector point to
  StatusTexts: array [0 .. StatusTextsSize - 1] of AnsiChar;

function FIBOOMaster(const ClientLibrary: IFIBClientLibrary): IMaster;
type
  TGetMasterInterface = function: IMaster; cdecl;
var
  Proc: Pointer;
begin
  Result := nil;
  Proc := ClientLibrary.fb_get_master_interface;
  if Proc <> nil then
    Result := TGetMasterInterface(Proc)();
end;

procedure FIBSetStatusVector(Errors, Warnings: PISC_STATUS);
var
  Vector: PFIBStatusVector;
  Texts: PAnsiChar;
  Count, Used: Integer;
  Full: Boolean;

  procedure Add(Value: ISC_STATUS);
  begin
    Vector^[Count] := Value;
    Inc(Count);
  end;

  // there has to be room for isc_arg_end after it
  function Fits(Values: Integer): Boolean;
  begin
    if Count + Values > High(TFIBStatusVector) then
      Full := True;
    Result := not Full;
  end;

  procedure AddText(Tag: ISC_STATUS; Text: PAnsiChar; Length: Integer);
  var
    Room: Integer;
  begin
    if not Fits(2) then
      Exit;
    Room := StatusTextsSize - Used - 1;
    if Room < 0 then
      begin
        Full := True;
        Exit;
      end;
    if Length > Room then
      Length := Room;
    Move(Text^, Texts[Used], Length);
    Texts[Used + Length] := #0;
    Add(Tag);
    Add(ISC_STATUS(NativeInt(Texts + Used)));
    Inc(Used, Length + 1);
  end;

  function TextLength(Text: PAnsiChar): Integer;
  begin
    Result := 0;
    while Text[Result] <> #0 do
      Inc(Result);
  end;

  procedure Append(P: PISC_STATUS; AsWarnings: Boolean);
  var
    Tag, Value: ISC_STATUS;
    Len: Integer;
    Skip: Boolean;
  begin
    if P = nil then
      Exit;
    // the arguments of a skipped code are skipped with it
    Skip := False;
    while not Full and (P^ <> isc_arg_end) do
    begin
      Tag := P^;
      Inc(P);
      case Long(Tag) of
        isc_arg_cstring:
          begin
            Len := Integer(P^);
            Inc(P);
            if not Skip then
              AddText(isc_arg_string, PAnsiChar(NativeInt(P^)), Len);
          end;
        isc_arg_string, isc_arg_interpreted, isc_arg_sql_state:
          if not Skip then
            AddText(Tag, PAnsiChar(NativeInt(P^)), TextLength(PAnsiChar(NativeInt(P^))));
      else
        begin
          Value := P^;
          if (Long(Tag) = isc_arg_gds) or (Long(Tag) = isc_arg_warning) then
          begin
            // the code 0 only says that there is no error
            Skip := Value = 0;
            if AsWarnings then
              Tag := isc_arg_warning;
          end;
          if not Skip and Fits(2) then
          begin
            Add(Tag);
            Add(Value);
          end;
        end;
      end;
      Inc(P);
    end;
  end;

begin
  Vector := StatusVectorArray;
  Texts := @StatusTexts[0];
  Count := 0;
  Used := 0;
  Full := False;
  Append(Errors, False);
  // without an error the vector starts with the code 0
  if Count = 0 then
  begin
    Add(isc_arg_gds);
    Add(0);
  end;
  Append(Warnings, True);
  Vector^[Count] := isc_arg_end;
end;

procedure TFIBOOStatus.Start(const Master: IMaster);
begin
  FStatus := Master.getStatus();
end;

function TFIBOOStatus.Finish: Boolean;
var
  State: Cardinal;
  Errors, Warnings: PISC_STATUS;
begin
  try
    State := FStatus.getState();
    Errors := nil;
    Warnings := nil;
    if State and IStatus.STATE_ERRORS <> 0 then
      Errors := PISC_STATUS(FStatus.getErrors());
    if State and IStatus.STATE_WARNINGS <> 0 then
      Warnings := PISC_STATUS(FStatus.getWarnings());
    FIBSetStatusVector(Errors, Warnings);
    Result := Errors = nil;
  finally
    FStatus.dispose();
    FStatus := nil;
  end;
end;

end.
