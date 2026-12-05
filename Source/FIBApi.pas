{***************************************************************}
{ FIBPlus - component library for direct access to Firebird and }
{ InterBase databases                                           }
{                                                               }
{  Please see the file License.txt for full license information }
{***************************************************************}

// What the components need from a client library, whichever API it is reached through.
// One implementation will use the ISC API (IFIBClientLibrary), a later one the object
// oriented API of Firebird 3.
//
// The components go through it (FIBApiLegacy). Services and events stay with
// IFIBClientLibrary.
//
// Rules for all of it:
//   - No method raises for an error of the server or the client library. It returns False
//     and IFIBApi.Status describes the error; the component decides whether to raise,
//     to call the error handler or to go on.
//   - The status belongs to the calling thread and lasts until its next call.
//   - Releasing an interface does not call the server. Its owner closes what it opened:
//     after a lost connection there may be nothing to call.
//   - Server text is passed as bytes; the component knows its character set.

unit FIBApi;

interface

{$I FIB.inc}

uses
  SysUtils, ibase, ib_externals, FIBPlatforms;

type
  // One column or parameter. The fields are named as those of the XSQLVAR of the ISC API;
  // the names of the column are the bytes the server sent
  TFIBVarData = record
    sqltype: Short; // the lowest bit says nullable
    sqlscale: Short;
    sqlsubtype: Short;
    sqllen: Short;
    sqldata: TFIBDataBuffer;
    sqlind: PShort;
    sqlname: AnsiString;
    relname: AnsiString;
    ownname: AnsiString;
    aliasname: AnsiString;
  end;

  PFIBVarData = ^TFIBVarData;

  // The columns of a row or the parameters of a statement. A record stays where it is while
  // the list grows or lists exchange records, so pointers to it stay valid. What sqldata and
  // sqlind point to belongs to the owner of the list
  TFIBVarList = class
  private
    FItems: array of PFIBVarData;
    FRoom: Integer;
    FCount: Integer;
    function GetItem(Index: Integer): PFIBVarData;
  public
    destructor Destroy; override;
    // Records for the indexes below Value, those there already are kept
    procedure Grow(Value: Integer);
    procedure Exchange(Index: Integer; Other: TFIBVarList; OtherIndex: Integer);
    // How many a description may fill
    property Room: Integer read FRoom write FRoom;
    // How many there are. More than Room after the description of a statement with more
    property Count: Integer read FCount write FCount;
    property Items[Index: Integer]: PFIBVarData read GetItem; default;
  end;

  // One error or warning code of the status, with the arguments of its message
  TFIBApiStatusItem = record
    Code: Long;
    Texts: array of FIBByteString;
    Numbers: array of Long;
  end;

  TFIBApiStatusItems = array of TFIBApiStatusItem;

  // One line of the message as the client library words it
  TFIBApiMessage = record
    Text: FIBByteString;
    // True for the text of an operating system error: it is in the system code page,
    // not in the character set of the server messages
    SystemText: Boolean;
  end;

  TFIBApiMessages = array of TFIBApiMessage;

  // The outcome of the last call of the calling thread
  IFIBApiStatus = interface
    ['{7D0A3E52-8C1F-4B7A-9E64-2F5B1C8A4D10}']
    function HasError: Boolean;
    // A call which succeeded with warnings
    function HasWarning: Boolean;
    // The first error code, 0 without an error
    function ErrorCode: Long;
    // True when one of the error codes is among Codes; warnings do not count
    function HasCode(const Codes: array of Long): Boolean;
    function SQLCode: Long;
    function SQLState: FIBByteString;
    // The general text which belongs to an SQLCODE
    function SQLMessage(ASQLCode: Long): FIBByteString;
    function Errors: TFIBApiStatusItems;
    function Warnings: TFIBApiStatusItems;
    // The lines of the errors, or of the warnings when there is no error
    function Messages: TFIBApiMessages;
    // Whoever reported the warnings takes them, so an outer call does not report them again
    procedure ClearWarnings;
  end;

  IFIBApiAttachment = interface;

  // One database of a transaction, with its transaction parameter buffer
  TFIBApiTransactionPart = record
    Attachment: IFIBApiAttachment;
    TPB: Pointer;
    TPBLength: Integer;
  end;

  TFIBApiTransactionParts = array of TFIBApiTransactionPart;

  IFIBApiTransaction = interface
    ['{3B9F6C04-1D7E-4A25-B8C3-90E4F2A6D711}']
    function Active: Boolean;
    // Several parts make a distributed transaction
    function Start(const Parts: TFIBApiTransactionParts): Boolean;
    // A transaction which failed to end stays active
    function Commit: Boolean;
    function Rollback: Boolean;
    function CommitRetaining: Boolean;
    function RollbackRetaining: Boolean;
    // Items and Buffer are those of isc_transaction_info, the same for both APIs
    function GetInfo(const Items: TBytes; Buffer: Pointer; BufferSize: Integer): Boolean;
  end;

  // What a read returned
  TFIBApiBlobRead = (
    brComplete, // a segment, or the rest of one
    brPartial,  // the buffer is full, the segment goes on
    brEnd,      // there is nothing more
    brError     // see IFIBApi.Status
  );

  // An open BLOB, for reading or for writing
  IFIBApiBlob = interface
    ['{A2C84E19-5F30-4D8B-86A1-7B3D0E9C5214}']
    // False after Close or Cancel has succeeded
    function IsOpen: Boolean;
    // The handle of the ISC API while open, nil for another API
    function Handle: TISC_BLOB_HANDLE;
    // Count is the number of bytes put in Buffer, valid except for brError
    function Read(Buffer: Pointer; Size: Word; out Count: Word): TFIBApiBlobRead;
    // Adds one segment
    function Write(Buffer: Pointer; Count: Word): Boolean;
    // Items and Buffer are those of isc_blob_info, the same for both APIs
    function GetInfo(const Items: TBytes; Buffer: Pointer; BufferSize: Integer): Boolean;
    // Keeps what was written. A BLOB which failed to close stays open
    function Close: Boolean;
    // Drops what was written
    function Cancel: Boolean;
  end;

  // What a fetch returned
  TFIBApiFetch = (
    frRow,  // the output holds the next row
    frEnd,  // there is no further row
    frError // see IFIBApi.Status
  );

  // A prepared statement with its cursor
  IFIBApiStatement = interface
    ['{1F8C4A2E-6B93-4D07-A5C1-3E9D7B20F648}']
    function Allocate(const Attachment: IFIBApiAttachment): Boolean;
    // Output receives the columns, as far as it has room
    function Prepare(const Transaction: IFIBApiTransaction; const SQL: FIBByteString;
      Dialect: Word; Output: TFIBVarList): Boolean;
    function DescribeInput(Dialect: Word; Params: TFIBVarList): Boolean;
    function DescribeOutput(Dialect: Word; Output: TFIBVarList): Boolean;
    // For a SELECT this opens the cursor. Output is then what the rows will be fetched into,
    // as described and with the types the caller wants them in; nil for other statements
    function Execute(const Transaction: IFIBApiTransaction; Dialect: Word;
      Params, Output: TFIBVarList): Boolean;
    // A statement which returns one row at once (EXECUTE PROCEDURE, RETURNING)
    function ExecuteSingleton(const Transaction: IFIBApiTransaction; Dialect: Word;
      Params, Output: TFIBVarList): Boolean;
    function Fetch(Dialect: Word; Output: TFIBVarList): TFIBApiFetch;
    function CloseCursor: Boolean;
    function Drop: Boolean;
    // For WHERE CURRENT OF
    function SetCursorName(const Name: FIBByteString): Boolean;
    function SetTimeout(Milliseconds: Cardinal): Boolean;
    // Items and Buffer are those of isc_dsql_sql_info, the same for both APIs
    function GetInfo(const Items: TBytes; Buffer: Pointer; BufferSize: Integer): Boolean;
  end;

  // A connection to a database; its statements are IFIBApiStatement
  IFIBApiAttachment = interface
    ['{C6E1B7A8-0429-4F6D-9A5E-13D8C4F27B90}']
    // DatabaseName and DPB in the encoding the DPB declares
    function Attach(const DatabaseName: FIBByteString; DPB: Pointer; DPBLength: Integer): Boolean;
    // A failed detach or drop leaves the attachment as it is
    function Detach: Boolean;
    function DropDatabase: Boolean;
    // Releases an attachment which is given up (lost connection, failed connect), without
    // touching the status: the error being handled stays
    procedure Abandon;
    // 0 when the server answers, else the error code; the status is not touched
    function Ping: ISC_STATUS;
    // Items and Buffer are those of isc_database_info, the same for both APIs
    function GetInfo(const Items: TBytes; Buffer: Pointer; BufferSize: Integer): Boolean;
    // Option is one of the fb_cancel_ constants
    function CancelOperation(Option: Word): Boolean;
    // An empty BPB opens the value as stored
    function OpenBlob(const Transaction: IFIBApiTransaction; const BlobID: TISC_QUAD;
      const BPB: TBytes; out Blob: IFIBApiBlob): Boolean;
    // BlobID receives the identifier to store in a row
    function CreateBlob(const Transaction: IFIBApiTransaction; out BlobID: TISC_QUAD;
      const BPB: TBytes; out Blob: IFIBApiBlob): Boolean;
    // ReturnLength is the number of bytes read, 0 for a NULL array.
    // SDL is the slice description, the same for both APIs
    function GetSlice(const Transaction: IFIBApiTransaction; const ArrayID: TISC_QUAD;
      const SDL: FIBByteString; Buffer: Pointer; BufferSize: Integer;
      out ReturnLength: Integer): Boolean;
    // A zero ArrayID makes a new array and receives its identifier
    function PutSlice(const Transaction: IFIBApiTransaction; var ArrayID: TISC_QUAD;
      const SDL: FIBByteString; Buffer: Pointer; BufferSize: Integer): Boolean;
    // Runs a statement which returns nothing. Transaction is nil for what runs without one
    // (SET ...) and for CREATE DATABASE, which attaches
    function ExecuteImmediate(const Transaction: IFIBApiTransaction; const SQL: FIBByteString;
      Dialect: Word; Params: TFIBVarList = nil): Boolean;
  end;

  // For each client library and API
  IFIBApi = interface
    ['{5E4D91B3-7A06-4C2E-B1F8-6A29D3C0E845}']
    function Status: IFIBApiStatus;
    // A number of an information buffer, least significant byte first (isc_vax_integer)
    function VaxInteger(Buffer: Pointer; Length: Word): Long;
    // The same for a number of up to 8 bytes (isc_portable_integer)
    function PortableInteger(Buffer: Pointer; Length: Word): Int64;
  end;

// The result of a method of these interfaces as the error code which the Call methods of
// the components take: 0 for success
function FIBApiCode(Success: Boolean): ISC_STATUS;

implementation

destructor TFIBVarList.Destroy;
var
  I: Integer;
begin
  for I := 0 to Integer(High(FItems)) do
    Dispose(FItems[I]);
  inherited Destroy;
end;

function TFIBVarList.GetItem(Index: Integer): PFIBVarData;
begin
  Result := FItems[Index];
end;

procedure TFIBVarList.Grow(Value: Integer);
var
  I, Old: Integer;
begin
  Old := Integer(Length(FItems));
  if Value <= Old then
    Exit;
  SetLength(FItems, Value);
  for I := Old to Value - 1 do
  begin
    New(FItems[I]);
    // New initializes only the strings
    FillChar(FItems[I]^, SizeOf(TFIBVarData), 0);
  end;
end;

procedure TFIBVarList.Exchange(Index: Integer; Other: TFIBVarList; OtherIndex: Integer);
var
  Item: PFIBVarData;
begin
  Item := FItems[Index];
  FItems[Index] := Other.FItems[OtherIndex];
  Other.FItems[OtherIndex] := Item;
end;

function FIBApiCode(Success: Boolean): ISC_STATUS;
begin
  if Success then
    Result := 0
  else
    Result := 1;
end;

end.
