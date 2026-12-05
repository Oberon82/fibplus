{***************************************************************}
{ FIBPlus - component library for direct access to Firebird and }
{ InterBase databases                                           }
{                                                               }
{  Please see the file License.txt for full license information }
{***************************************************************}

// FIBApi over the OO API of Firebird 3 and later (Firebird.pas). So far the attachment with
// its BLOBs and arrays, and the transaction; statements answer isc_wish_list.
//
// As the ISC implementation works on a handle which its owner keeps, the attachment and the
// transaction work on a slot of the owner: it holds the interface, nil without one.
//
// The outcome of a call goes into the status vector of the calling thread, laid out as the
// ISC API leaves it, so IFIBApi.Status of the legacy implementation and everything which
// reads the vector work for both APIs.

unit FIBApiOO;

interface

{$I FIB.inc}

uses
  // Firebird first: it declares many of the types and constants of the later units again
  Firebird, SysUtils, ibase, ib_externals, IB_Intf, FIBPlatforms, FIB, FIBApi;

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

// Their status is read through FIBLegacyApi, as both leave it in the status vector
function FIBOOAttachment(const ClientLibrary: IFIBClientLibrary;
  Slot: PPointer): IFIBApiAttachment;
function FIBOOTransaction(const ClientLibrary: IFIBClientLibrary;
  Slot: PPointer): IFIBApiTransaction;
// Not implemented yet: every method fails
function FIBOOStatement: IFIBApiStatement;

implementation

uses
  IB_ErrorCodes;

type
  IFIBOOAttachment = interface(IFIBApiAttachment)
    ['{9A41C7E2-3B58-4D96-8F0A-61D2E5B7C384}']
    // nil without an attachment
    function Attachment: IAttachment;
  end;

  IFIBOOTransaction = interface(IFIBApiTransaction)
    ['{2E8B5D13-7C04-4A69-B1F5-948A0D3C62E7}']
    // nil without a transaction
    function Transaction: ITransaction;
    // for a statement which ends or replaces the transaction
    procedure SetTransaction(const Value: ITransaction);
  end;

  TFIBOOAttachment = class(TInterfacedObject, IFIBApiAttachment, IFIBOOAttachment)
  private
    FClientLibrary: IFIBClientLibrary;
    // nil for a client without the OO API
    FMaster: IMaster;
    FSlot: PPointer;
    // False with the status set when there is no attachment to call
    function Ready: Boolean;
    function CreateByStatement(const SQL: FIBByteString; Dialect: Word): Boolean;
    // False with the status set without an attachment or an active transaction
    function ReadyIn(const Transaction: IFIBApiTransaction; out Current: ITransaction): Boolean;
    function Close(Drop: Boolean): Boolean;
  public
    constructor Create(const ClientLibrary: IFIBClientLibrary; Slot: PPointer);
    function Attachment: IAttachment;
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
      Dialect: Word; Params: PXSQLDA = nil): Boolean;
  end;

  TFIBOOTransaction = class(TInterfacedObject, IFIBApiTransaction, IFIBOOTransaction)
  private
    FClientLibrary: IFIBClientLibrary;
    FMaster: IMaster;
    FSlot: PPointer;
    function Ready: Boolean;
    function EndWork(Commit: Boolean): Boolean;
    function Retain(Commit: Boolean): Boolean;
  public
    constructor Create(const ClientLibrary: IFIBClientLibrary; Slot: PPointer);
    function Transaction: ITransaction;
    procedure SetTransaction(const Value: ITransaction);
    function Active: Boolean;
    function Start(const Parts: TFIBApiTransactionParts): Boolean;
    function Commit: Boolean;
    function Rollback: Boolean;
    function CommitRetaining: Boolean;
    function RollbackRetaining: Boolean;
    function GetInfo(const Items: TBytes; Buffer: Pointer; BufferSize: Integer): Boolean;
  end;

  // Owns its interface: nil once closed or cancelled
  TFIBOOBlob = class(TInterfacedObject, IFIBApiBlob)
  private
    FClientLibrary: IFIBClientLibrary;
    FMaster: IMaster;
    FBlob: IBlob;
    function Ready: Boolean;
    function EndWork(Keep: Boolean): Boolean;
  public
    constructor Create(const ClientLibrary: IFIBClientLibrary; const Master: IMaster;
      const Blob: IBlob);
    destructor Destroy; override;
    function IsOpen: Boolean;
    function Handle: TISC_BLOB_HANDLE;
    function Read(Buffer: Pointer; Size: Word; out Count: Word): TFIBApiBlobRead;
    function Write(Buffer: Pointer; Count: Word): Boolean;
    function GetInfo(const Items: TBytes; Buffer: Pointer; BufferSize: Integer): Boolean;
    function Close: Boolean;
    function Cancel: Boolean;
  end;

  TFIBOOStatement = class(TInterfacedObject, IFIBApiStatement)
  public
    function Allocate(const Attachment: IFIBApiAttachment): Boolean;
    function Prepare(const Transaction: IFIBApiTransaction; const SQL: FIBByteString;
      Dialect: Word; Output: PXSQLDA): Boolean;
    function DescribeInput(Dialect: Word; Params: PXSQLDA): Boolean;
    function DescribeOutput(Dialect: Word; Output: PXSQLDA): Boolean;
    function Execute(const Transaction: IFIBApiTransaction; Dialect: Word; Params: PXSQLDA): Boolean;
    function ExecuteSingleton(const Transaction: IFIBApiTransaction; Dialect: Word;
      Params, Output: PXSQLDA): Boolean;
    function Fetch(Dialect: Word; Output: PXSQLDA): TFIBApiFetch;
    function CloseCursor: Boolean;
    function Drop: Boolean;
    function SetCursorName(const Name: FIBByteString): Boolean;
    function SetTimeout(Milliseconds: Cardinal): Boolean;
    function GetInfo(const Items: TBytes; Buffer: Pointer; BufferSize: Integer): Boolean;
  end;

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

// An error which no call of the client has reported
function Failed(Code: ISC_STATUS): Boolean;
var
  Errors: array [0 .. 2] of ISC_STATUS;
begin
  Errors[0] := isc_arg_gds;
  Errors[1] := Code;
  Errors[2] := isc_arg_end;
  FIBSetStatusVector(@Errors[0], nil);
  Result := False;
end;

function Unsupported: Boolean;
begin
  Result := Failed(isc_wish_list);
end;

function FIBOOAttachment(const ClientLibrary: IFIBClientLibrary;
  Slot: PPointer): IFIBApiAttachment;
begin
  Result := TFIBOOAttachment.Create(ClientLibrary, Slot);
end;

function FIBOOTransaction(const ClientLibrary: IFIBClientLibrary;
  Slot: PPointer): IFIBApiTransaction;
begin
  Result := TFIBOOTransaction.Create(ClientLibrary, Slot);
end;

function FIBOOStatement: IFIBApiStatement;
begin
  Result := TFIBOOStatement.Create;
end;

// Attachment. Its calls are counted as the legacy ones are, for IFIBClientLibrary.Busy

constructor TFIBOOAttachment.Create(const ClientLibrary: IFIBClientLibrary; Slot: PPointer);
begin
  inherited Create;
  FClientLibrary := ClientLibrary;
  FMaster := FIBOOMaster(ClientLibrary);
  FSlot := Slot;
end;

function TFIBOOAttachment.Attachment: IAttachment;
begin
  if FSlot = nil then
    Result := nil
  else
    Result := IAttachment(FSlot^);
end;

function TFIBOOAttachment.Ready: Boolean;
begin
  if FMaster = nil then
    Result := Unsupported
  else if Attachment = nil then
    Result := Failed(isc_bad_db_handle)
  else
    Result := True;
end;

function TFIBOOAttachment.Attach(const DatabaseName: FIBByteString; DPB: Pointer;
  DPBLength: Integer): Boolean;
var
  Provider: IProvider;
  Call: TFIBOOStatus;
begin
  if FMaster = nil then
    Exit(Unsupported);
  Provider := FMaster.getDispatcher();
  try
    Call.Start(FMaster);
    FClientLibrary.BeginCall;
    try
      try
        FSlot^ := Pointer(Provider.attachDatabase(Call.Status, PAnsiChar(DatabaseName),
          DPBLength, BytePtr(DPB)));
      except
        on FbException do ;
      end;
    finally
      FClientLibrary.EndCall;
      Result := Call.Finish;
    end;
  finally
    Provider.release();
  end;
end;

// A successful detach or drop releases the interface
function TFIBOOAttachment.Close(Drop: Boolean): Boolean;
var
  Call: TFIBOOStatus;
begin
  if not Ready then
    Exit(False);
  Call.Start(FMaster);
  FClientLibrary.BeginCall;
  try
    try
      if Drop then
        Attachment.dropDatabase(Call.Status)
      else
        Attachment.detach(Call.Status);
      FSlot^ := nil;
    except
      on FbException do ;
    end;
  finally
    FClientLibrary.EndCall;
    Result := Call.Finish;
  end;
end;

function TFIBOOAttachment.Detach: Boolean;
begin
  Result := Close(False);
end;

function TFIBOOAttachment.DropDatabase: Boolean;
begin
  Result := Close(True);
end;

procedure TFIBOOAttachment.Abandon;
var
  Old: IAttachment;
  Status: IStatus;
begin
  Old := Attachment;
  if (FMaster = nil) or (Old = nil) then
    Exit;
  FSlot^ := nil;
  Status := FMaster.getStatus();
  try
    try
      Old.detach(Status);
    except
      on FbException do
        Old.release();
    end;
  finally
    Status.dispose();
  end;
end;

function TFIBOOAttachment.Ping: ISC_STATUS;
var
  Status: IStatus;
  Item: Byte;
  Buffer: array [0 .. 31] of Byte;
begin
  if (FMaster = nil) or (Attachment = nil) then
    Exit(isc_bad_db_handle);
  Result := 0;
  Item := isc_info_base_level;
  Status := FMaster.getStatus();
  try
    try
      Attachment.getInfo(Status, 1, @Item, SizeOf(Buffer), @Buffer[0]);
    except
      on FbException do
        Result := PFIBStatusVector(Status.getErrors())^[1];
    end;
  finally
    Status.dispose();
  end;
end;

function TFIBOOAttachment.GetInfo(const Items: TBytes; Buffer: Pointer;
  BufferSize: Integer): Boolean;
var
  Call: TFIBOOStatus;
begin
  if not Ready then
    Exit(False);
  Call.Start(FMaster);
  FClientLibrary.BeginCall;
  try
    try
      Attachment.getInfo(Call.Status, Length(Items), BytePtr(Pointer(Items)), BufferSize,
        BytePtr(Buffer));
    except
      on FbException do ;
    end;
  finally
    FClientLibrary.EndCall;
    Result := Call.Finish;
  end;
end;

// Called while another thread is in a call, so not counted as one
function TFIBOOAttachment.CancelOperation(Option: Word): Boolean;
var
  Call: TFIBOOStatus;
begin
  if not Ready then
    Exit(False);
  Call.Start(FMaster);
  try
    try
      Attachment.cancelOperation(Call.Status, Option);
    except
      on FbException do ;
    end;
  finally
    Result := Call.Finish;
  end;
end;

function TFIBOOAttachment.ReadyIn(const Transaction: IFIBApiTransaction;
  out Current: ITransaction): Boolean;
begin
  Current := nil;
  if not Ready then
    Exit(False);
  if Transaction <> nil then
    Current := (Transaction as IFIBOOTransaction).Transaction;
  if Current = nil then
    Result := Failed(isc_bad_trans_handle)
  else
    Result := True;
end;

function TFIBOOAttachment.OpenBlob(const Transaction: IFIBApiTransaction;
  const BlobID: TISC_QUAD; const BPB: TBytes; out Blob: IFIBApiBlob): Boolean;
var
  Call: TFIBOOStatus;
  Current: ITransaction;
  ID: TISC_QUAD;
  Opened: IBlob;
begin
  Blob := nil;
  if not ReadyIn(Transaction, Current) then
    Exit(False);
  ID := BlobID;
  Opened := nil;
  Call.Start(FMaster);
  FClientLibrary.BeginCall;
  try
    try
      Opened := Attachment.openBlob(Call.Status, Current, ISC_QUADPtr(@ID), Length(BPB),
        BytePtr(Pointer(BPB)));
    except
      on FbException do ;
    end;
  finally
    FClientLibrary.EndCall;
    Result := Call.Finish;
  end;
  if Result then
    Blob := TFIBOOBlob.Create(FClientLibrary, FMaster, Opened);
end;

function TFIBOOAttachment.CreateBlob(const Transaction: IFIBApiTransaction;
  out BlobID: TISC_QUAD; const BPB: TBytes; out Blob: IFIBApiBlob): Boolean;
var
  Call: TFIBOOStatus;
  Current: ITransaction;
  Created: IBlob;
begin
  Blob := nil;
  FillChar(BlobID, SizeOf(BlobID), 0);
  if not ReadyIn(Transaction, Current) then
    Exit(False);
  Created := nil;
  Call.Start(FMaster);
  FClientLibrary.BeginCall;
  try
    try
      Created := Attachment.createBlob(Call.Status, Current, ISC_QUADPtr(@BlobID),
        Length(BPB), BytePtr(Pointer(BPB)));
    except
      on FbException do ;
    end;
  finally
    FClientLibrary.EndCall;
    Result := Call.Finish;
  end;
  if Result then
    Blob := TFIBOOBlob.Create(FClientLibrary, FMaster, Created);
end;

function TFIBOOAttachment.GetSlice(const Transaction: IFIBApiTransaction;
  const ArrayID: TISC_QUAD; const SDL: FIBByteString; Buffer: Pointer; BufferSize: Integer;
  out ReturnLength: Integer): Boolean;
var
  Call: TFIBOOStatus;
  Current: ITransaction;
  ID: TISC_QUAD;
begin
  ReturnLength := 0;
  if not ReadyIn(Transaction, Current) then
    Exit(False);
  ID := ArrayID;
  Call.Start(FMaster);
  FClientLibrary.BeginCall;
  try
    try
      ReturnLength := Attachment.getSlice(Call.Status, Current, ISC_QUADPtr(@ID), Length(SDL),
        BytePtr(PAnsiChar(SDL)), 0, nil, BufferSize, BytePtr(Buffer));
    except
      on FbException do ;
    end;
  finally
    FClientLibrary.EndCall;
    Result := Call.Finish;
  end;
end;

function TFIBOOAttachment.PutSlice(const Transaction: IFIBApiTransaction;
  var ArrayID: TISC_QUAD; const SDL: FIBByteString; Buffer: Pointer;
  BufferSize: Integer): Boolean;
var
  Call: TFIBOOStatus;
  Current: ITransaction;
begin
  if not ReadyIn(Transaction, Current) then
    Exit(False);
  Call.Start(FMaster);
  FClientLibrary.BeginCall;
  try
    try
      Attachment.putSlice(Call.Status, Current, ISC_QUADPtr(@ArrayID), Length(SDL),
        BytePtr(PAnsiChar(SDL)), 0, nil, BufferSize, BytePtr(Buffer));
    except
      on FbException do ;
    end;
  finally
    FClientLibrary.EndCall;
    Result := Call.Finish;
  end;
end;
// CREATE DATABASE, which attaches. Anything else needs an attachment
function TFIBOOAttachment.CreateByStatement(const SQL: FIBByteString; Dialect: Word): Boolean;
var
  Call: TFIBOOStatus;
  Created: IAttachment;
  IsCreate: Boolean;
begin
  if FMaster = nil then
    Exit(Unsupported);
  IsCreate := False;
  Call.Start(FMaster);
  FClientLibrary.BeginCall;
  try
    try
      Created := FMaster.getUtilInterface().executeCreateDatabase(Call.Status, Length(SQL),
        PAnsiChar(SQL), Dialect, @IsCreate);
      if Created <> nil then
        FSlot^ := Pointer(Created);
    except
      on FbException do ;
    end;
  finally
    FClientLibrary.EndCall;
    Result := Call.Finish;
  end;
  if Result and not IsCreate then
    Result := Failed(isc_bad_db_handle);
end;

function TFIBOOAttachment.ExecuteImmediate(const Transaction: IFIBApiTransaction;
  const SQL: FIBByteString; Dialect: Word; Params: PXSQLDA): Boolean;
var
  Call: TFIBOOStatus;
  Holder: IFIBOOTransaction;
  Current, Next: ITransaction;
begin
  // parameters come with the statement
  if Params <> nil then
    Exit(Unsupported);
  Holder := nil;
  Current := nil;
  if Transaction <> nil then
  begin
    Holder := Transaction as IFIBOOTransaction;
    Current := Holder.Transaction;
    if Current = nil then
      Exit(Failed(isc_bad_trans_handle));
  end
  else if Attachment = nil then
    Exit(CreateByStatement(SQL, Dialect));
  if not Ready then
    Exit(False);
  Call.Start(FMaster);
  FClientLibrary.BeginCall;
  try
    try
      Next := Attachment.execute(Call.Status, Current, Length(SQL), PAnsiChar(SQL), Dialect,
        nil, nil, nil, nil);
      if Holder <> nil then
        Holder.SetTransaction(Next);
    except
      on FbException do ;
    end;
  finally
    FClientLibrary.EndCall;
    Result := Call.Finish;
  end;
end;

// Transaction

constructor TFIBOOTransaction.Create(const ClientLibrary: IFIBClientLibrary; Slot: PPointer);
begin
  inherited Create;
  FClientLibrary := ClientLibrary;
  FMaster := FIBOOMaster(ClientLibrary);
  FSlot := Slot;
end;

function TFIBOOTransaction.Transaction: ITransaction;
begin
  if FSlot = nil then
    Result := nil
  else
    Result := ITransaction(FSlot^);
end;

procedure TFIBOOTransaction.SetTransaction(const Value: ITransaction);
begin
  FSlot^ := Pointer(Value);
end;

function TFIBOOTransaction.Active: Boolean;
begin
  Result := Transaction <> nil;
end;

function TFIBOOTransaction.Ready: Boolean;
begin
  if FMaster = nil then
    Result := Unsupported
  else if Transaction = nil then
    Result := Failed(isc_bad_trans_handle)
  else
    Result := True;
end;

function TFIBOOTransaction.Start(const Parts: TFIBApiTransactionParts): Boolean;

  function AttachmentOf(I: Integer): IAttachment;
  begin
    Result := (Parts[I].Attachment as IFIBOOAttachment).Attachment;
  end;

var
  Call: TFIBOOStatus;
  Builder: IDtcStart;
  I: Integer;
begin
  if (FMaster = nil) or (FSlot = nil) then
    Exit(Unsupported);
  if Length(Parts) = 0 then
    Exit(Failed(isc_bad_db_handle));
  for I := 0 to High(Parts) do
    if AttachmentOf(I) = nil then
      Exit(Failed(isc_bad_db_handle));
  Builder := nil;
  Call.Start(FMaster);
  FClientLibrary.BeginCall;
  try
    try
      if Length(Parts) = 1 then
        FSlot^ := Pointer(AttachmentOf(0).startTransaction(Call.Status, Parts[0].TPBLength,
          BytePtr(Parts[0].TPB)))
      else
      begin
        // a distributed transaction
        Builder := FMaster.getDtc().startBuilder(Call.Status);
        for I := 0 to High(Parts) do
          Builder.addWithTpb(Call.Status, AttachmentOf(I), Parts[I].TPBLength,
            BytePtr(Parts[I].TPB));
        FSlot^ := Pointer(Builder.start(Call.Status));
        // a successful start has disposed of the builder
        Builder := nil;
      end;
    except
      on FbException do ;
    end;
  finally
    if Builder <> nil then
      Builder.dispose();
    FClientLibrary.EndCall;
    Result := Call.Finish;
  end;
end;

// A successful commit or rollback releases the interface
function TFIBOOTransaction.EndWork(Commit: Boolean): Boolean;
var
  Call: TFIBOOStatus;
begin
  if not Ready then
    Exit(False);
  Call.Start(FMaster);
  FClientLibrary.BeginCall;
  try
    try
      if Commit then
        Transaction.commit(Call.Status)
      else
        Transaction.rollback(Call.Status);
      FSlot^ := nil;
    except
      on FbException do ;
    end;
  finally
    FClientLibrary.EndCall;
    Result := Call.Finish;
  end;
end;

function TFIBOOTransaction.Retain(Commit: Boolean): Boolean;
var
  Call: TFIBOOStatus;
begin
  if not Ready then
    Exit(False);
  Call.Start(FMaster);
  FClientLibrary.BeginCall;
  try
    try
      if Commit then
        Transaction.commitRetaining(Call.Status)
      else
        Transaction.rollbackRetaining(Call.Status);
    except
      on FbException do ;
    end;
  finally
    FClientLibrary.EndCall;
    Result := Call.Finish;
  end;
end;

function TFIBOOTransaction.Commit: Boolean;
begin
  Result := EndWork(True);
end;

function TFIBOOTransaction.Rollback: Boolean;
begin
  Result := EndWork(False);
end;

function TFIBOOTransaction.CommitRetaining: Boolean;
begin
  Result := Retain(True);
end;

function TFIBOOTransaction.RollbackRetaining: Boolean;
begin
  Result := Retain(False);
end;

function TFIBOOTransaction.GetInfo(const Items: TBytes; Buffer: Pointer;
  BufferSize: Integer): Boolean;
var
  Call: TFIBOOStatus;
begin
  if not Ready then
    Exit(False);
  Call.Start(FMaster);
  FClientLibrary.BeginCall;
  try
    try
      Transaction.getInfo(Call.Status, Length(Items), BytePtr(Pointer(Items)), BufferSize,
        BytePtr(Buffer));
    except
      on FbException do ;
    end;
  finally
    FClientLibrary.EndCall;
    Result := Call.Finish;
  end;
end;

// BLOB

constructor TFIBOOBlob.Create(const ClientLibrary: IFIBClientLibrary; const Master: IMaster;
  const Blob: IBlob);
begin
  inherited Create;
  FClientLibrary := ClientLibrary;
  FMaster := Master;
  FBlob := Blob;
end;

// A BLOB which was neither closed nor cancelled: the client frees what it holds, the
// outcome is of no interest and the status stays
destructor TFIBOOBlob.Destroy;
begin
  if FBlob <> nil then
    FBlob.release();
  inherited Destroy;
end;

function TFIBOOBlob.IsOpen: Boolean;
begin
  Result := FBlob <> nil;
end;

function TFIBOOBlob.Handle: TISC_BLOB_HANDLE;
begin
  Result := nil;
end;

function TFIBOOBlob.Ready: Boolean;
begin
  if FBlob = nil then
    Result := Failed(isc_bad_segstr_handle)
  else
    Result := True;
end;

function TFIBOOBlob.Read(Buffer: Pointer; Size: Word; out Count: Word): TFIBApiBlobRead;
var
  Call: TFIBOOStatus;
  Outcome: Integer;
  BytesRead: Cardinal;
begin
  Count := 0;
  if not Ready then
    Exit(brError);
  Outcome := IStatus.RESULT_ERROR;
  BytesRead := 0;
  Call.Start(FMaster);
  FClientLibrary.BeginCall;
  try
    try
      Outcome := FBlob.getSegment(Call.Status, Size, Buffer, @BytesRead);
    except
      on FbException do ;
    end;
  finally
    FClientLibrary.EndCall;
    if not Call.Finish then
      Outcome := IStatus.RESULT_ERROR;
  end;
  case Outcome of
    IStatus.RESULT_OK:
      Result := brComplete;
    IStatus.RESULT_SEGMENT:
      Result := brPartial;
    IStatus.RESULT_NO_DATA:
      Result := brEnd;
  else
    Exit(brError);
  end;
  Count := BytesRead;
end;

function TFIBOOBlob.Write(Buffer: Pointer; Count: Word): Boolean;
var
  Call: TFIBOOStatus;
begin
  if not Ready then
    Exit(False);
  Call.Start(FMaster);
  FClientLibrary.BeginCall;
  try
    try
      FBlob.putSegment(Call.Status, Count, Buffer);
    except
      on FbException do ;
    end;
  finally
    FClientLibrary.EndCall;
    Result := Call.Finish;
  end;
end;

function TFIBOOBlob.GetInfo(const Items: TBytes; Buffer: Pointer;
  BufferSize: Integer): Boolean;
var
  Call: TFIBOOStatus;
begin
  if not Ready then
    Exit(False);
  Call.Start(FMaster);
  FClientLibrary.BeginCall;
  try
    try
      FBlob.getInfo(Call.Status, Length(Items), BytePtr(Pointer(Items)), BufferSize,
        BytePtr(Buffer));
    except
      on FbException do ;
    end;
  finally
    FClientLibrary.EndCall;
    Result := Call.Finish;
  end;
end;

// A successful close or cancel releases the interface
function TFIBOOBlob.EndWork(Keep: Boolean): Boolean;
var
  Call: TFIBOOStatus;
begin
  if not Ready then
    Exit(False);
  Call.Start(FMaster);
  FClientLibrary.BeginCall;
  try
    try
      if Keep then
        FBlob.close(Call.Status)
      else
        FBlob.cancel(Call.Status);
      FBlob := nil;
    except
      on FbException do ;
    end;
  finally
    FClientLibrary.EndCall;
    Result := Call.Finish;
  end;
end;

function TFIBOOBlob.Close: Boolean;
begin
  Result := EndWork(True);
end;

function TFIBOOBlob.Cancel: Boolean;
begin
  Result := EndWork(False);
end;

// Statement

function TFIBOOStatement.Allocate(const Attachment: IFIBApiAttachment): Boolean;
begin
  Result := Unsupported;
end;

function TFIBOOStatement.Prepare(const Transaction: IFIBApiTransaction;
  const SQL: FIBByteString; Dialect: Word; Output: PXSQLDA): Boolean;
begin
  Result := Unsupported;
end;

function TFIBOOStatement.DescribeInput(Dialect: Word; Params: PXSQLDA): Boolean;
begin
  Result := Unsupported;
end;

function TFIBOOStatement.DescribeOutput(Dialect: Word; Output: PXSQLDA): Boolean;
begin
  Result := Unsupported;
end;

function TFIBOOStatement.Execute(const Transaction: IFIBApiTransaction; Dialect: Word;
  Params: PXSQLDA): Boolean;
begin
  Result := Unsupported;
end;

function TFIBOOStatement.ExecuteSingleton(const Transaction: IFIBApiTransaction;
  Dialect: Word; Params, Output: PXSQLDA): Boolean;
begin
  Result := Unsupported;
end;

function TFIBOOStatement.Fetch(Dialect: Word; Output: PXSQLDA): TFIBApiFetch;
begin
  Unsupported;
  Result := frError;
end;

function TFIBOOStatement.CloseCursor: Boolean;
begin
  Result := Unsupported;
end;

function TFIBOOStatement.Drop: Boolean;
begin
  Result := Unsupported;
end;

function TFIBOOStatement.SetCursorName(const Name: FIBByteString): Boolean;
begin
  Result := Unsupported;
end;

function TFIBOOStatement.SetTimeout(Milliseconds: Cardinal): Boolean;
begin
  Result := Unsupported;
end;

function TFIBOOStatement.GetInfo(const Items: TBytes; Buffer: Pointer;
  BufferSize: Integer): Boolean;
begin
  Result := Unsupported;
end;

end.
