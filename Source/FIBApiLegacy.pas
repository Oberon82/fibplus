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
  SysUtils, ibase, IB_Intf, ib_externals, FIBPlatforms, FIBApi;

type
  // An attachment of this API
  IFIBLegacyAttachment = interface(IFIBApiAttachment)
    ['{1C7D94A2-5B3E-4F08-8D61-E2A9704B5C13}']
    function HandlePtr: PISC_DB_HANDLE;
  end;

  // A transaction of this API
  IFIBLegacyTransaction = interface(IFIBApiTransaction)
    ['{8F2A6D0B-93C4-4E71-A5B9-0C7E14D3F862}']
    function HandlePtr: PISC_TR_HANDLE;
  end;

// The API of a client library. The status is the status vector of the calling thread
// (FIB.StatusVector), so it is the same whichever instance it is read through
function FIBLegacyApi(const ClientLibrary: IFIBClientLibrary): IFIBApi;

// For now the components own the handles: these work on theirs, and are made where needed
function FIBLegacyAttachment(const ClientLibrary: IFIBClientLibrary;
  DBHandle: PISC_DB_HANDLE): IFIBApiAttachment;
function FIBLegacyTransaction(const ClientLibrary: IFIBClientLibrary;
  TRHandle: PISC_TR_HANDLE): IFIBApiTransaction;
// StmtHandle: where the handle of the statement is kept, nil before Allocate
function FIBLegacyStatement(const ClientLibrary: IFIBClientLibrary;
  StmtHandle: PISC_STMT_HANDLE): IFIBApiStatement;
// A BLOB which was opened or created with a handle of the caller
function FIBLegacyBlob(const ClientLibrary: IFIBClientLibrary;
  BlobHandle: PISC_BLOB_HANDLE): IFIBApiBlob;

implementation

uses
  IB_ErrorCodes, FIB;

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
    function PortableInteger(Buffer: Pointer; Length: Word): Int64;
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

type
  TFIBLegacyTransaction = class(TInterfacedObject, IFIBApiTransaction, IFIBLegacyTransaction)
  private
    FClientLibrary: IFIBClientLibrary;
    FHandlePtr: PISC_TR_HANDLE;
  public
    constructor Create(const ClientLibrary: IFIBClientLibrary; TRHandle: PISC_TR_HANDLE);
    function Active: Boolean;
    function Start(const Parts: TFIBApiTransactionParts): Boolean;
    function Commit: Boolean;
    function Rollback: Boolean;
    function CommitRetaining: Boolean;
    function RollbackRetaining: Boolean;
    function GetInfo(const Items: TBytes; Buffer: Pointer; BufferSize: Integer): Boolean;
    function HandlePtr: PISC_TR_HANDLE;
  end;

  TFIBLegacyBlob = class(TInterfacedObject, IFIBApiBlob)
  private
    FClientLibrary: IFIBClientLibrary;
    // of the caller, or FOwnHandle
    FHandlePtr: PISC_BLOB_HANDLE;
    FOwnHandle: TISC_BLOB_HANDLE;
  public
    constructor Create(const ClientLibrary: IFIBClientLibrary; BlobHandle: PISC_BLOB_HANDLE);
    function IsOpen: Boolean;
    function Handle: TISC_BLOB_HANDLE;
    function Read(Buffer: Pointer; Size: Word; out Count: Word): TFIBApiBlobRead;
    function Write(Buffer: Pointer; Count: Word): Boolean;
    function GetInfo(const Items: TBytes; Buffer: Pointer; BufferSize: Integer): Boolean;
    function Close: Boolean;
    function Cancel: Boolean;
  end;

  // The XSQLDA which the ISC API wants for a list of variables, filled again for each call.
  // The values stay where the list has them
  TFIBLegacyVars = record
    FBlock: TBytes;
    // nil without a list. WithNames for a call which describes
    function Make(List: TFIBVarList; WithNames: Boolean): PXSQLDA;
    // what the client has described into the XSQLDA of the last Make
    procedure Take(List: TFIBVarList);
  end;

  TFIBLegacyStatement = class(TInterfacedObject, IFIBApiStatement)
  private
    FClientLibrary: IFIBClientLibrary;
    FStmtHandle: PISC_STMT_HANDLE;
    // kept, so that a fetch does not allocate
    FInput: TFIBLegacyVars;
    FOutput: TFIBLegacyVars;
    function Describe(Input: Boolean; Dialect: Word; List: TFIBVarList): Boolean;
  public
    constructor Create(const ClientLibrary: IFIBClientLibrary; StmtHandle: PISC_STMT_HANDLE);
    function Allocate(const Attachment: IFIBApiAttachment): Boolean;
    function Prepare(const Transaction: IFIBApiTransaction; const SQL: FIBByteString;
      Dialect: Word; Output: TFIBVarList): Boolean;
    function DescribeInput(Dialect: Word; Params: TFIBVarList): Boolean;
    function DescribeOutput(Dialect: Word; Output: TFIBVarList): Boolean;
    function Execute(const Transaction: IFIBApiTransaction; Dialect: Word; Params, Output: TFIBVarList): Boolean;
    function ExecuteSingleton(const Transaction: IFIBApiTransaction; Dialect: Word;
      Params, Output: TFIBVarList): Boolean;
    function Fetch(Dialect: Word; Output: TFIBVarList): TFIBApiFetch;
    function CloseCursor: Boolean;
    function Drop: Boolean;
    function SetCursorName(const Name: FIBByteString): Boolean;
    function SetTimeout(Milliseconds: Cardinal): Boolean;
    function GetInfo(const Items: TBytes; Buffer: Pointer; BufferSize: Integer): Boolean;
  end;

  TFIBLegacyAttachment = class(TInterfacedObject, IFIBApiAttachment, IFIBLegacyAttachment)
  private
    FClientLibrary: IFIBClientLibrary;
    FDBHandle: PISC_DB_HANDLE;
    function TRHandle(const Transaction: IFIBApiTransaction): PISC_TR_HANDLE;
  public
    constructor Create(const ClientLibrary: IFIBClientLibrary; DBHandle: PISC_DB_HANDLE);
    function Attach(const DatabaseName: FIBByteString; DPB: Pointer; DPBLength: Integer): Boolean;
    function Detach: Boolean;
    function DropDatabase: Boolean;
    procedure Abandon;
    function Ping: ISC_STATUS;
    function GetInfo(const Items: TBytes; Buffer: Pointer; BufferSize: Integer): Boolean;
    function CancelOperation(Option: Word): Boolean;
    function OpenBlob(const Transaction: IFIBApiTransaction; const BlobID: TISC_QUAD;
      const BPB: TBytes; out Blob: IFIBApiBlob): Boolean;
    function CreateBlob(const Transaction: IFIBApiTransaction; out BlobID: TISC_QUAD;
      const BPB: TBytes; out Blob: IFIBApiBlob): Boolean;
    function GetSlice(const Transaction: IFIBApiTransaction; const ArrayID: TISC_QUAD;
      const SDL: FIBByteString; Buffer: Pointer; BufferSize: Integer;
      out ReturnLength: Integer): Boolean;
    function PutSlice(const Transaction: IFIBApiTransaction; var ArrayID: TISC_QUAD;
      const SDL: FIBByteString; Buffer: Pointer; BufferSize: Integer): Boolean;
    function ExecuteImmediate(const Transaction: IFIBApiTransaction; const SQL: FIBByteString;
      Dialect: Word; Params: TFIBVarList = nil): Boolean;
    function HandlePtr: PISC_DB_HANDLE;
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

function TFIBLegacyApi.PortableInteger(Buffer: Pointer; Length: Word): Int64;
begin
  Result := FClientLibrary.isc_portable_integer(PAnsiChar(Buffer), Short(Length));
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
  for I := 0 to Integer(High(Items)) do
    for J := 0 to Integer(High(Codes)) do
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

// Transaction

function FIBLegacyTransaction(const ClientLibrary: IFIBClientLibrary;
  TRHandle: PISC_TR_HANDLE): IFIBApiTransaction;
begin
  Result := TFIBLegacyTransaction.Create(ClientLibrary, TRHandle);
end;

constructor TFIBLegacyTransaction.Create(const ClientLibrary: IFIBClientLibrary;
  TRHandle: PISC_TR_HANDLE);
begin
  inherited Create;
  FClientLibrary := ClientLibrary;
  FHandlePtr := TRHandle;
end;

function TFIBLegacyTransaction.Start(const Parts: TFIBApiTransactionParts): Boolean;
var
  Blocks: array of TISC_TEB;
  I: Integer;
begin
  SetLength(Blocks, Length(Parts));
  for I := 0 to Integer(High(Parts)) do
  begin
    Blocks[I].db_handle := (Parts[I].Attachment as IFIBLegacyAttachment).HandlePtr;
    Blocks[I].tpb_length := Parts[I].TPBLength;
    Blocks[I].tpb_address := PAnsiChar(Parts[I].TPB);
  end;
  Result := FClientLibrary.isc_start_multiple(StatusVector, FHandlePtr, Short(Length(Parts)),
    PISC_TEB(Blocks)) = 0;
end;

function TFIBLegacyTransaction.Commit: Boolean;
begin
  Result := FClientLibrary.isc_commit_transaction(StatusVector, FHandlePtr) = 0;
end;

function TFIBLegacyTransaction.Rollback: Boolean;
begin
  Result := FClientLibrary.isc_rollback_transaction(StatusVector, FHandlePtr) = 0;
end;

function TFIBLegacyTransaction.CommitRetaining: Boolean;
begin
  Result := FClientLibrary.isc_commit_retaining(StatusVector, FHandlePtr) = 0;
end;

function TFIBLegacyTransaction.RollbackRetaining: Boolean;
begin
  Result := FClientLibrary.isc_rollback_retaining(StatusVector, FHandlePtr) = 0;
end;

function TFIBLegacyTransaction.GetInfo(const Items: TBytes; Buffer: Pointer;
  BufferSize: Integer): Boolean;
begin
  Result := FClientLibrary.isc_transaction_info(StatusVector, FHandlePtr, Short(Length(Items)),
    PAnsiChar(Items), Short(BufferSize), PAnsiChar(Buffer)) = 0;
end;

function TFIBLegacyTransaction.Active: Boolean;
begin
  Result := (FHandlePtr <> nil) and (FHandlePtr^ <> nil);
end;

function TFIBLegacyTransaction.HandlePtr: PISC_TR_HANDLE;
begin
  Result := FHandlePtr;
end;

// Statement

function FIBLegacyStatement(const ClientLibrary: IFIBClientLibrary;
  StmtHandle: PISC_STMT_HANDLE): IFIBApiStatement;
begin
  Result := TFIBLegacyStatement.Create(ClientLibrary, StmtHandle);
end;

constructor TFIBLegacyStatement.Create(const ClientLibrary: IFIBClientLibrary;
  StmtHandle: PISC_STMT_HANDLE);
begin
  inherited Create;
  FClientLibrary := ClientLibrary;
  FStmtHandle := StmtHandle;
end;

// The variables of an XSQLDA

procedure NameToArray(const Name: AnsiString; var Target: array of AnsiChar; var Count: Short);
var
  L: Integer;
begin
  L := Integer(Length(Name));
  if L > High(Target) + 1 then
    L := High(Target) + 1;
  if L > 0 then
    Move(Pointer(Name)^, Target[0], L);
  Count := Short(L);
end;

function NameOfArray(const Source: array of AnsiChar; Count: Short): AnsiString;
var
  L: Integer;
begin
  L := Count;
  if L > Length(Source) then
    L := Integer(Length(Source))
  else if L < 0 then
    L := 0;
  SetString(Result, PAnsiChar(@Source[0]), L);
end;

function TFIBLegacyVars.Make(List: TFIBVarList; WithNames: Boolean): PXSQLDA;
var
  I, Size: Integer;
  Source: PFIBVarData;
  Target: PXSQLVAR;
begin
  if List = nil then
    Exit(nil);
  I := List.Room;
  if I < 1 then
    I := 1;
  Size := XSQLDA_LENGTH(I);
  if Length(FBlock) < Size then
    SetLength(FBlock, Size);
  Result := PXSQLDA(Pointer(FBlock));
  FillChar(Result^, Size, 0);
  Result^.version := SQLDA_VERSION_CURRENT;
  Result^.sqln := Short(List.Room);
  Result^.sqld := Short(List.Count);
  Target := @Result^.sqlvar[0];
  for I := 0 to List.Room - 1 do
  begin
    Source := List[I];
    Target^.sqltype := Source^.sqltype;
    Target^.sqlscale := Source^.sqlscale;
    Target^.sqlsubtype := Source^.sqlsubtype;
    Target^.sqllen := Source^.sqllen;
    Target^.sqldata := Source^.sqldata;
    Target^.sqlind := Source^.sqlind;
    if WithNames then
    begin
      NameToArray(Source^.sqlname, Target^.sqlname, Target^.sqlname_length);
      NameToArray(Source^.relname, Target^.relname, Target^.relname_length);
      NameToArray(Source^.ownname, Target^.ownname, Target^.ownname_length);
      NameToArray(Source^.aliasname, Target^.aliasname, Target^.aliasname_length);
    end;
    Inc(PByte(Target), SizeOf(TXSQLVAR));
  end;
end;

procedure TFIBLegacyVars.Take(List: TFIBVarList);
var
  SQLDA: PXSQLDA;
  Source: PXSQLVAR;
  Target: PFIBVarData;
  I, Count: Integer;
begin
  SQLDA := PXSQLDA(Pointer(FBlock));
  List.Count := SQLDA^.sqld;
  Count := List.Count;
  if Count > List.Room then
    Count := List.Room;
  Source := @SQLDA^.sqlvar[0];
  for I := 0 to Count - 1 do
  begin
    Target := List[I];
    Target^.sqltype := Source^.sqltype;
    Target^.sqlscale := Source^.sqlscale;
    Target^.sqlsubtype := Source^.sqlsubtype;
    Target^.sqllen := Source^.sqllen;
    Target^.sqlname := NameOfArray(Source^.sqlname, Source^.sqlname_length);
    Target^.relname := NameOfArray(Source^.relname, Source^.relname_length);
    Target^.ownname := NameOfArray(Source^.ownname, Source^.ownname_length);
    Target^.aliasname := NameOfArray(Source^.aliasname, Source^.aliasname_length);
    Inc(PByte(Source), SizeOf(TXSQLVAR));
  end;
end;

// The handle of a transaction of this API
function TransactionHandle(const Transaction: IFIBApiTransaction): PISC_TR_HANDLE;
begin
  Result := (Transaction as IFIBLegacyTransaction).HandlePtr;
end;

function TFIBLegacyStatement.Allocate(const Attachment: IFIBApiAttachment): Boolean;
begin
  Result := FClientLibrary.isc_dsql_alloc_statement2(StatusVector,
    (Attachment as IFIBLegacyAttachment).HandlePtr, FStmtHandle) = 0;
end;

function TFIBLegacyStatement.Prepare(const Transaction: IFIBApiTransaction;
  const SQL: FIBByteString; Dialect: Word; Output: TFIBVarList): Boolean;
begin
  // length 0: the text is null terminated
  Result := FClientLibrary.isc_dsql_prepare(StatusVector, TransactionHandle(Transaction),
    FStmtHandle, 0, PAnsiChar(SQL), Dialect, FOutput.Make(Output, True)) = 0;
  if Result and (Output <> nil) then
    FOutput.Take(Output);
end;

function TFIBLegacyStatement.Describe(Input: Boolean; Dialect: Word; List: TFIBVarList): Boolean;
var
  Vars: TFIBLegacyVars;
  SQLDA: PXSQLDA;
begin
  SQLDA := Vars.Make(List, True);
  if Input then
    Result := FClientLibrary.isc_dsql_describe_bind(StatusVector, FStmtHandle, Dialect, SQLDA) = 0
  else
    Result := FClientLibrary.isc_dsql_describe(StatusVector, FStmtHandle, Dialect, SQLDA) = 0;
  if Result and (List <> nil) then
    Vars.Take(List);
end;

function TFIBLegacyStatement.DescribeInput(Dialect: Word; Params: TFIBVarList): Boolean;
begin
  Result := Describe(True, Dialect, Params);
end;

function TFIBLegacyStatement.DescribeOutput(Dialect: Word; Output: TFIBVarList): Boolean;
begin
  Result := Describe(False, Dialect, Output);
end;

function TFIBLegacyStatement.Execute(const Transaction: IFIBApiTransaction; Dialect: Word;
  Params, Output: TFIBVarList): Boolean;
begin
  Result := FClientLibrary.isc_dsql_execute(StatusVector, TransactionHandle(Transaction),
    FStmtHandle, Dialect, FInput.Make(Params, False)) = 0;
end;

function TFIBLegacyStatement.ExecuteSingleton(const Transaction: IFIBApiTransaction;
  Dialect: Word; Params, Output: TFIBVarList): Boolean;
begin
  Result := FClientLibrary.isc_dsql_execute2(StatusVector, TransactionHandle(Transaction),
    FStmtHandle, Dialect, FInput.Make(Params, False), FOutput.Make(Output, False)) = 0;
end;

function TFIBLegacyStatement.Fetch(Dialect: Word; Output: TFIBVarList): TFIBApiFetch;
var
  Code: ISC_STATUS;
begin
  Code := FClientLibrary.isc_dsql_fetch(StatusVector, FStmtHandle, Dialect,
    FOutput.Make(Output, False));
  if Code = 0 then
    Result := frRow
  else if Code = 100 then
    Result := frEnd
  else
    Result := frError;
end;

function TFIBLegacyStatement.CloseCursor: Boolean;
begin
  Result := FClientLibrary.isc_dsql_free_statement(StatusVector, FStmtHandle, DSQL_close) = 0;
end;

function TFIBLegacyStatement.Drop: Boolean;
begin
  Result := FClientLibrary.isc_dsql_free_statement(StatusVector, FStmtHandle, DSQL_drop) = 0;
end;

function TFIBLegacyStatement.SetCursorName(const Name: FIBByteString): Boolean;
begin
  Result := FClientLibrary.isc_dsql_set_cursor_name(StatusVector, FStmtHandle,
    PAnsiChar(Name), 0) = 0;
end;

function TFIBLegacyStatement.SetTimeout(Milliseconds: Cardinal): Boolean;
begin
  Result := FClientLibrary.fb_dsql_set_timeout(StatusVector, FStmtHandle, Milliseconds) = 0;
end;

function TFIBLegacyStatement.GetInfo(const Items: TBytes; Buffer: Pointer;
  BufferSize: Integer): Boolean;
begin
  Result := FClientLibrary.isc_dsql_sql_info(StatusVector, FStmtHandle, Short(Length(Items)),
    PAnsiChar(Items), Short(BufferSize), PAnsiChar(Buffer)) = 0;
end;

// BLOB

function FIBLegacyBlob(const ClientLibrary: IFIBClientLibrary;
  BlobHandle: PISC_BLOB_HANDLE): IFIBApiBlob;
begin
  Result := TFIBLegacyBlob.Create(ClientLibrary, BlobHandle);
end;

constructor TFIBLegacyBlob.Create(const ClientLibrary: IFIBClientLibrary;
  BlobHandle: PISC_BLOB_HANDLE);
begin
  inherited Create;
  FClientLibrary := ClientLibrary;
  if BlobHandle <> nil then
    FHandlePtr := BlobHandle
  else
    FHandlePtr := @FOwnHandle;
end;

function TFIBLegacyBlob.IsOpen: Boolean;
begin
  Result := FHandlePtr^ <> nil;
end;

function TFIBLegacyBlob.Handle: TISC_BLOB_HANDLE;
begin
  Result := FHandlePtr^;
end;

function TFIBLegacyBlob.Read(Buffer: Pointer; Size: Word; out Count: Word): TFIBApiBlobRead;
var
  BytesRead: UShort;
begin
  BytesRead := 0;
  // a status code: 32 bits on Win64 too
  case Long(FClientLibrary.isc_get_segment(StatusVector, FHandlePtr, @BytesRead, Size,
    PAnsiChar(Buffer))) of
    0:
      Result := brComplete;
    isc_segment:
      Result := brPartial;
    isc_segstr_eof:
      Result := brEnd;
  else
    Result := brError;
  end;
  Count := BytesRead;
end;

function TFIBLegacyBlob.Write(Buffer: Pointer; Count: Word): Boolean;
begin
  Result := FClientLibrary.isc_put_segment(StatusVector, FHandlePtr, Count, PAnsiChar(Buffer)) = 0;
end;

function TFIBLegacyBlob.GetInfo(const Items: TBytes; Buffer: Pointer; BufferSize: Integer): Boolean;
begin
  Result := FClientLibrary.isc_blob_info(StatusVector, FHandlePtr, Short(Length(Items)),
    PAnsiChar(Items), Short(BufferSize), PAnsiChar(Buffer)) = 0;
end;

// The client reports a BLOB which is not open, and clears the handle on success
function TFIBLegacyBlob.Close: Boolean;
begin
  Result := FClientLibrary.isc_close_blob(StatusVector, FHandlePtr) = 0;
end;

function TFIBLegacyBlob.Cancel: Boolean;
begin
  Result := FClientLibrary.isc_cancel_blob(StatusVector, FHandlePtr) = 0;
end;

// Attachment

function FIBLegacyAttachment(const ClientLibrary: IFIBClientLibrary;
  DBHandle: PISC_DB_HANDLE): IFIBApiAttachment;
begin
  Result := TFIBLegacyAttachment.Create(ClientLibrary, DBHandle);
end;

constructor TFIBLegacyAttachment.Create(const ClientLibrary: IFIBClientLibrary;
  DBHandle: PISC_DB_HANDLE);
begin
  inherited Create;
  FClientLibrary := ClientLibrary;
  FDBHandle := DBHandle;
end;

function TFIBLegacyAttachment.Attach(const DatabaseName: FIBByteString; DPB: Pointer;
  DPBLength: Integer): Boolean;
begin
  // length 0: the name is null terminated
  Result := FClientLibrary.isc_attach_database(StatusVector, 0, PAnsiChar(DatabaseName), FDBHandle,
    Short(DPBLength), PAnsiChar(DPB)) = 0;
end;

function TFIBLegacyAttachment.Detach: Boolean;
begin
  Result := FClientLibrary.isc_detach_database(StatusVector, FDBHandle) = 0;
end;

function TFIBLegacyAttachment.DropDatabase: Boolean;
begin
  Result := FClientLibrary.isc_drop_database(StatusVector, FDBHandle) = 0;
end;

procedure TFIBLegacyAttachment.Abandon;
var
  OwnStatus: TFIBStatusVector;
begin
  FClientLibrary.isc_detach_database(PISC_STATUS(@OwnStatus), FDBHandle);
end;

function TFIBLegacyAttachment.Ping: ISC_STATUS;
var
  OwnStatus: TFIBStatusVector;
  Item: AnsiChar;
  Buffer: array [0 .. 31] of AnsiChar;
begin
  Result := 0;
  Item := AnsiChar(isc_info_base_level);
  if FClientLibrary.isc_database_info(PISC_STATUS(@OwnStatus), FDBHandle, 1, @Item,
    SizeOf(Buffer), Buffer) > 0 then
    Result := OwnStatus[1];
end;

function TFIBLegacyAttachment.GetInfo(const Items: TBytes; Buffer: Pointer;
  BufferSize: Integer): Boolean;
begin
  Result := FClientLibrary.isc_database_info(StatusVector, FDBHandle, Short(Length(Items)),
    PAnsiChar(Items), Short(BufferSize), PAnsiChar(Buffer)) = 0;
end;

function TFIBLegacyAttachment.CancelOperation(Option: Word): Boolean;
begin
  Result := FClientLibrary.fb_cancel_operation(StatusVector, FDBHandle, Option) = 0;
end;

function TFIBLegacyAttachment.HandlePtr: PISC_DB_HANDLE;
begin
  Result := FDBHandle;
end;

function TFIBLegacyAttachment.ExecuteImmediate(const Transaction: IFIBApiTransaction;
  const SQL: FIBByteString; Dialect: Word; Params: TFIBVarList): Boolean;
var
  NoTransaction: TISC_TR_HANDLE;
  Handle: PISC_TR_HANDLE;
  Vars: TFIBLegacyVars;
begin
  NoTransaction := nil;
  if Transaction = nil then
    Handle := @NoTransaction
  else
    Handle := TRHandle(Transaction);
  Result := FClientLibrary.isc_dsql_execute_immediate(StatusVector, FDBHandle, Handle, 0,
    PAnsiChar(SQL), Dialect, Vars.Make(Params, False)) = 0;
end;

function TFIBLegacyAttachment.TRHandle(const Transaction: IFIBApiTransaction): PISC_TR_HANDLE;
begin
  Result := (Transaction as IFIBLegacyTransaction).HandlePtr;
end;

function TFIBLegacyAttachment.OpenBlob(const Transaction: IFIBApiTransaction;
  const BlobID: TISC_QUAD; const BPB: TBytes; out Blob: IFIBApiBlob): Boolean;
var
  NewBlob: TFIBLegacyBlob;
  Holder: IFIBApiBlob;
  ID: TISC_QUAD;
begin
  NewBlob := TFIBLegacyBlob.Create(FClientLibrary, nil);
  Holder := NewBlob;
  ID := BlobID;
  Result := FClientLibrary.isc_open_blob2(StatusVector, FDBHandle, TRHandle(Transaction),
    NewBlob.FHandlePtr, @ID, Short(Length(BPB)), PAnsiChar(BPB)) = 0;
  if Result then
    Blob := Holder;
end;

function TFIBLegacyAttachment.CreateBlob(const Transaction: IFIBApiTransaction;
  out BlobID: TISC_QUAD; const BPB: TBytes; out Blob: IFIBApiBlob): Boolean;
var
  NewBlob: TFIBLegacyBlob;
  Holder: IFIBApiBlob;
begin
  NewBlob := TFIBLegacyBlob.Create(FClientLibrary, nil);
  Holder := NewBlob;
  Result := FClientLibrary.isc_create_blob2(StatusVector, FDBHandle, TRHandle(Transaction),
    NewBlob.FHandlePtr, @BlobID, Short(Length(BPB)), PAnsiChar(BPB)) = 0;
  if Result then
    Blob := Holder;
end;

function TFIBLegacyAttachment.GetSlice(const Transaction: IFIBApiTransaction;
  const ArrayID: TISC_QUAD; const SDL: FIBByteString; Buffer: Pointer; BufferSize: Integer;
  out ReturnLength: Integer): Boolean;
var
  ID: TISC_QUAD;
  SliceLength: ISC_LONG;
begin
  ID := ArrayID;
  SliceLength := 0;
  Result := FClientLibrary.isc_get_slice(StatusVector, FDBHandle, TRHandle(Transaction), @ID,
    Short(Length(SDL)), PAnsiChar(SDL), 0, nil, BufferSize, Buffer, @SliceLength) = 0;
  ReturnLength := SliceLength;
end;

function TFIBLegacyAttachment.PutSlice(const Transaction: IFIBApiTransaction;
  var ArrayID: TISC_QUAD; const SDL: FIBByteString; Buffer: Pointer; BufferSize: Integer): Boolean;
begin
  Result := FClientLibrary.isc_put_slice(StatusVector, FDBHandle, TRHandle(Transaction), @ArrayID,
    Short(Length(SDL)), PAnsiChar(SDL), 0, nil, BufferSize, Buffer) = 0;
end;

end.
