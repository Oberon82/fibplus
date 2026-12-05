{***************************************************************}
{ FIBPlus - component library for direct access to Firebird and }
{ InterBase databases                                           }
{                                                               }
{  Please see the file License.txt for full license information }
{***************************************************************}

// FIBApi over the ISC API of the client library (IFIBClientLibrary)

unit FIBApiLegacy;

interface

{$I FIB.inc}

uses
  IB_Intf, FIBApi;

// The API of a client library. The status is the status vector of the calling thread
// (FIB.StatusVector), so it is the same whichever instance it is read through
function FIBLegacyApi(const ClientLibrary: IFIBClientLibrary): IFIBApi;

implementation

uses
  ibase, ib_externals, FIBPlatforms, FIB;

type
  TFIBLegacyApi = class(TInterfacedObject, IFIBApi, IFIBApiStatus)
  private
    FClientLibrary: IFIBClientLibrary;
    function ReadItems(AWarnings: Boolean): TFIBApiStatusItems;
  public
    constructor Create(const ClientLibrary: IFIBClientLibrary);
    // IFIBApi
    function Status: IFIBApiStatus;
    function VaxInteger(Buffer: Pointer; Length: Word): Long;
    // IFIBApiStatus
    function HasError: Boolean;
    function HasWarning: Boolean;
    function ErrorCode: Long;
    function HasCode(const Codes: array of Long): Boolean;
    function SQLCode: Long;
    function SQLState: FIBByteString;
    function SQLMessage(ASQLCode: Long): FIBByteString;
    function Errors: TFIBApiStatusItems;
    function Warnings: TFIBApiStatusItems;
    function Messages: TFIBApiMessages;
    procedure ClearWarnings;
  end;

function FIBLegacyApi(const ClientLibrary: IFIBClientLibrary): IFIBApi;
begin
  Result := TFIBLegacyApi.Create(ClientLibrary);
end;

constructor TFIBLegacyApi.Create(const ClientLibrary: IFIBClientLibrary);
begin
  inherited Create;
  FClientLibrary := ClientLibrary;
end;

function TFIBLegacyApi.Status: IFIBApiStatus;
begin
  Result := Self;
end;

function TFIBLegacyApi.VaxInteger(Buffer: Pointer; Length: Word): Long;
begin
  Result := FClientLibrary.isc_vax_integer(PAnsiChar(Buffer), Short(Length));
end;

function TFIBLegacyApi.HasError: Boolean;
var
  V: PFIBStatusVector;
begin
  V := StatusVectorArray;
  Result := (V^[0] = isc_arg_gds) and (V^[1] <> 0);
end;

// A call that succeeded leaves isc_arg_gds, 0 and then the warnings
function TFIBLegacyApi.HasWarning: Boolean;
var
  V: PFIBStatusVector;
begin
  V := StatusVectorArray;
  Result := (V^[0] = isc_arg_gds) and (V^[1] = 0) and (V^[2] = isc_arg_warning);
end;

function TFIBLegacyApi.ErrorCode: Long;
begin
  if HasError then
    Result := Long(StatusVectorArray^[1])
  else
    Result := 0;
end;

function TFIBLegacyApi.HasCode(const Codes: array of Long): Boolean;
var
  Items: TFIBApiStatusItems;
  I, J: Integer;
begin
  Items := Errors;
  for I := 0 to High(Items) do
    for J := 0 to High(Codes) do
      if Items[I].Code = Codes[J] then
        Exit(True);
  Result := False;
end;

function TFIBLegacyApi.SQLCode: Long;
begin
  Result := FClientLibrary.isc_sqlcode(StatusVector);
end;

function TFIBLegacyApi.SQLState: FIBByteString;
begin
  Result := FClientLibrary.fb_sqlstate(StatusVector);
end;

function TFIBLegacyApi.SQLMessage(ASQLCode: Long): FIBByteString;
var
  Buffer: array [0 .. FIBBigLocalBufferLength - 1] of AnsiChar;
begin
  Buffer[0] := #0;
  // SQLCODE is -999..100
  FClientLibrary.isc_sql_interprete(Short(ASQLCode), Buffer, FIBBigLocalBufferLength);
  Result := PAnsiChar(@Buffer[0]);
end;

// Every error code (or warning code) of the status vector and the string and number
// arguments that follow it
function TFIBLegacyApi.ReadItems(AWarnings: Boolean): TFIBApiStatusItems;
var
  Items: TFIBApiStatusItems;
  P: PISC_STATUS;
  Matches: Boolean;
  Count, Target, Len: Integer;
  Argument: FIBByteString;

  procedure AddArgument;
  var
    Last: NativeInt;
  begin
    if Target < 0 then
      Exit;
    Last := Length(Items[Target].Texts);
    SetLength(Items[Target].Texts, Last + 1);
    Items[Target].Texts[Last] := Argument;
  end;

  procedure AddNumber(Number: Long);
  var
    Last: NativeInt;
  begin
    if Target < 0 then
      Exit;
    Last := Length(Items[Target].Numbers);
    SetLength(Items[Target].Numbers, Last + 1);
    Items[Target].Numbers[Last] := Number;
  end;

begin
  Items := nil;
  Count := 0;
  Target := -1;
  P := StatusVector;
  while P^ <> isc_arg_end do
    // an argument type code: small on Win64 too
    case Long(P^) of
      isc_arg_gds, isc_arg_warning:
        begin
          Matches := (Long(P^) = isc_arg_warning) = AWarnings;
          Inc(P);
          // the code 0 only says that there is no error
          if Matches and (P^ <> 0) then
          begin
            SetLength(Items, Count + 1);
            Items[Count].Code := Long(P^);
            Target := Count;
            Inc(Count);
          end
          else
            Target := -1;
          Inc(P);
        end;
      isc_arg_string:
        begin
          Inc(P);
          Argument := PAnsiChar(P^);
          AddArgument;
          Inc(P);
        end;
      isc_arg_cstring:
        begin
          Inc(P);
          Len := Integer(P^);
          Inc(P);
          SetString(Argument, PAnsiChar(P^), Len);
          AddArgument;
          Inc(P);
        end;
      isc_arg_number:
        begin
          Inc(P);
          AddNumber(Long(P^));
          Inc(P);
        end;
    else
      Inc(P, 2); // interpreted, sql_state, system codes: one value
    end;
  Result := Items;
end;

function TFIBLegacyApi.Errors: TFIBApiStatusItems;
begin
  Result := ReadItems(False);
end;

function TFIBLegacyApi.Warnings: TFIBApiStatusItems;
begin
  Result := ReadItems(True);
end;

// The client writes the text of an operating system error code in the system code page
function IsSystemItem(P: PISC_STATUS): Boolean;
begin
  case Long(P^) of
    isc_arg_unix, isc_arg_dos, isc_arg_win32:
      Result := True;
  else
    Result := False;
  end;
end;

function TFIBLegacyApi.Messages: TFIBApiMessages;
var
  Buffer: array [0 .. FIBHugeLocalBufferLength - 1] of AnsiChar;
  P: PISC_STATUS;
  SystemText: Boolean;
  L, Count: Integer;
begin
  Result := nil;
  Count := 0;
  P := StatusVector;
  repeat
    // the item the next line comes from, before fb_Interpret moves past it
    SystemText := IsSystemItem(P);
    L := FClientLibrary.fb_Interpret(Buffer, FIBHugeLocalBufferLength, @P);
    if L > 0 then
    begin
      SetLength(Result, Count + 1);
      SetString(Result[Count].Text, PAnsiChar(@Buffer[0]), L);
      Result[Count].SystemText := SystemText;
      Inc(Count);
    end;
  until L <= 0;
end;

procedure TFIBLegacyApi.ClearWarnings;
begin
  if HasWarning then
    StatusVectorArray^[2] := isc_arg_end;
end;

end.
