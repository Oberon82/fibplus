unit Test.ApiOO;

// The implementation over the OO API: the master interface, how its status reaches the
// status vector, and components with ClientAPI = apiOO

interface

uses
  System.SysUtils, DUnitX.TestFramework, Test.Support, ib_externals, ibase, FIBDatabase,
  FIBQuery;

type
  [TestFixture]
  TApiOOTests = class(TDatabaseTestCase)
  public
    [Setup]
    procedure Setup; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    procedure ClientHasMasterInterface;
    [Test]
    procedure ErrorOfACallReachesTheStatus;
    [Test]
    procedure SuccessfulCallClearsTheStatus;
    [Test]
    procedure WarningsAloneAreNoError;
    [Test]
    procedure WarningsFollowTheErrors;
    [Test]
    procedure TextsOutliveTheSource;
    [Test]
    procedure LongStatusIsCutBetweenArguments;
  end;

  // Database stays with the legacy API and checks what OO did
  [TestFixture]
  TApiOOComponentTests = class(TDatabaseTestCase)
  private
    FOO: TFIBDatabase;
    FOOTransaction: TFIBTransaction;
    function NewOODatabase(const Source: TFIBDatabase): TFIBDatabase;
    procedure OpenWithTable;
    procedure Insert;
    function RowCount: string;
    // the ID of the BLOB or array which the SQL selects, as the legacy API reads it
    function SelectID(const SQL: string): TISC_QUAD;
  protected
    // whichever API the run selects
    function TestAPI: TFIBClientAPI; override;
  private
    // in a transaction which is started for it; the caller frees it
    function NewQuery(const Source: TFIBDatabase; const Work: TFIBTransaction;
      const SQL: string): TFIBQuery;
    // table V with a column of each type, row 1 with values and row 2 with nulls
    procedure CreateTypes;
    function TypesSelect: string;
    // what a cursor does after the commit of its transaction
    function AfterCommit(const Source: TFIBDatabase; const Work: TFIBTransaction): string;
  public
    [Setup]
    procedure Setup; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    procedure OpenAndClose;
    [Test]
    procedure DatabaseInfoIsTheSame;
    [Test]
    procedure AttachErrorIsReported;
    [Test]
    procedure CommitKeepsAndRollbackDrops;
    [Test]
    procedure CommitRetainingKeepsTheTransaction;
    [Test]
    procedure FailedStatementKeepsTheTransaction;
    [Test]
    procedure TransactionOverTwoDatabases;
    [Test]
    procedure DifferentAPIsInOneTransactionRaise;
    [Test]
    procedure CreateAndDropDatabase;
    [Test]
    procedure SessionStatementRunsWithoutTransaction;
    [Test]
    procedure KilledAttachmentIsNoticed;
    [Test]
    procedure BlobInSegments;
    [Test]
    procedure CancelledAndClosedBlob;
    [Test]
    procedure BlobOfTheLegacyApiIsRead;
    [Test]
    procedure BlobStreamsOfFiles;
    [Test]
    procedure ArrayOfTheLegacyApiIsRead;
    [Test]
    procedure ArrayIsWritten;
    [Test]
    procedure ColumnsAreDescribedAsWithTheLegacyApi;
    [Test]
    procedure LongNamesAreDescribed;
    [Test]
    procedure ParametersAreDescribedAsWithTheLegacyApi;
    [Test]
    procedure RowsAreTheSame;
    [Test]
    procedure ParametersAreStored;
    [Test]
    procedure ManyRowsAreFetched;
    [Test]
    procedure SingletonResults;
    [Test]
    procedure ExecuteImmediateWithParameters;
    [Test]
    procedure PreparedQueryIsExecutedAgain;
    [Test]
    procedure CursorOverCommitRetaining;
    [Test]
    procedure CursorAfterCommitIsAsWithTheLegacyApi;
    [Test]
    procedure PositionedUpdate;
    [Test]
    procedure PlanAndAffectedRows;
    [Test]
    procedure ErrorsLeaveTheQueryUsable;
    [Test]
    procedure StatementTimeoutIsSet;
    [Test]
    procedure DataSetEdits;
    [Test]
    procedure ArrayIsStoredByAStatement;
    [Test]
    procedure ClosingTheDatabaseWithAnOpenQuery;
    [Test]
    procedure KilledAttachmentWithAnOpenQuery;
  end;

implementation

uses
  System.Classes, System.IOUtils, System.Variants, Data.DB, Firebird, FIB, FIBApi, FIBApiLegacy,
  FIBApiOO, FIBMiscellaneous, FIBArray, FIBDataSet;

const
  // any two error codes
  FirstCode = 335544321;
  SecondCode = 335544322;

procedure TApiOOTests.Setup;
begin
  inherited;
end;

procedure TApiOOTests.TearDown;
begin
  inherited;
end;

procedure TApiOOTests.ClientHasMasterInterface;
begin
  Assert.IsTrue(FIBOOMaster(Database.ClientLibrary) <> nil);
end;

// an attach which the server refuses
function FailedAttach(const Master: IMaster): Boolean;
var
  Provider: IProvider;
  Call: TFIBOOStatus;
begin
  Provider := Master.getDispatcher();
  try
    Call.Start(Master);
    try
      Provider.attachDatabase(Call.Status, 'localhost:no_such_dir/no_such_database.fdb', 0, nil);
    except
      on FbException do ;
    end;
    Result := not Call.Finish;
  finally
    Provider.release();
  end;
end;

procedure TApiOOTests.ErrorOfACallReachesTheStatus;
var
  Status: IFIBApiStatus;
begin
  Assert.IsTrue(FailedAttach(FIBOOMaster(Database.ClientLibrary)), 'failed');
  Status := FIBLegacyApi(Database.ClientLibrary).Status;
  Assert.IsTrue(Status.HasError, 'HasError');
  Assert.IsTrue(Status.ErrorCode <> 0, 'ErrorCode');
  Assert.IsTrue(Length(Status.Messages) > 0, 'Messages');
  Assert.IsTrue(Length(Status.Messages[0].Text) > 0, 'message text');
  Assert.AreEqual(5, Integer(Length(Status.SQLState)), 'SQLState');
end;

procedure TApiOOTests.SuccessfulCallClearsTheStatus;
var
  Master: IMaster;
  Provider: IProvider;
  Call: TFIBOOStatus;
begin
  Master := FIBOOMaster(Database.ClientLibrary);
  Assert.IsTrue(FailedAttach(Master), 'failed');
  Provider := Master.getDispatcher();
  try
    Call.Start(Master);
    try
      Provider.setDbCryptCallback(Call.Status, nil);
    except
      on FbException do ;
    end;
    Assert.IsTrue(Call.Finish, 'succeeded');
  finally
    Provider.release();
  end;
  Assert.IsFalse(FIBLegacyApi(Database.ClientLibrary).Status.HasError);
end;

procedure TApiOOTests.WarningsAloneAreNoError;
var
  Warnings: array [0 .. 2] of ISC_STATUS;
  V: PFIBStatusVector;
begin
  Warnings[0] := isc_arg_gds;
  Warnings[1] := FirstCode;
  Warnings[2] := isc_arg_end;
  FIBSetStatusVector(nil, @Warnings[0]);
  V := StatusVectorArray;
  Assert.AreEqual(Int64(isc_arg_gds), Int64(V^[0]));
  Assert.AreEqual(Int64(0), Int64(V^[1]));
  Assert.AreEqual(Int64(isc_arg_warning), Int64(V^[2]));
  Assert.AreEqual(Int64(FirstCode), Int64(V^[3]));
  Assert.AreEqual(Int64(isc_arg_end), Int64(V^[4]));
end;

procedure TApiOOTests.WarningsFollowTheErrors;
var
  Errors: array [0 .. 4] of ISC_STATUS;
  Warnings: array [0 .. 2] of ISC_STATUS;
  Status: IFIBApiStatus;
begin
  Errors[0] := isc_arg_gds;
  Errors[1] := FirstCode;
  Errors[2] := isc_arg_number;
  Errors[3] := 42;
  Errors[4] := isc_arg_end;
  Warnings[0] := isc_arg_warning;
  Warnings[1] := SecondCode;
  Warnings[2] := isc_arg_end;
  FIBSetStatusVector(@Errors[0], @Warnings[0]);

  Status := FIBLegacyApi(Database.ClientLibrary).Status;
  Assert.AreEqual(1, Integer(Length(Status.Errors)), 'errors');
  Assert.AreEqual(Integer(FirstCode), Integer(Status.Errors[0].Code));
  Assert.AreEqual(42, Integer(Status.Errors[0].Numbers[0]));
  Assert.AreEqual(1, Integer(Length(Status.Warnings)), 'warnings');
  Assert.AreEqual(Integer(SecondCode), Integer(Status.Warnings[0].Code));
end;

procedure TApiOOTests.TextsOutliveTheSource;
var
  First, Second: AnsiString;
  Errors: array [0 .. 7] of ISC_STATUS;
  Status: IFIBApiStatus;
begin
  First := AnsiString('first text');
  UniqueString(First);
  Second := AnsiString('second text, longer');
  UniqueString(Second);
  Errors[0] := isc_arg_gds;
  Errors[1] := FirstCode;
  Errors[2] := isc_arg_string;
  Errors[3] := ISC_STATUS(NativeInt(PAnsiChar(First)));
  // with a length, without a terminating zero where the text ends
  Errors[4] := isc_arg_cstring;
  Errors[5] := 6;
  Errors[6] := ISC_STATUS(NativeInt(PAnsiChar(Second)));
  Errors[7] := isc_arg_end;
  FIBSetStatusVector(@Errors[0], nil);
  FillChar(Pointer(First)^, Length(First), 'x');
  FillChar(Pointer(Second)^, Length(Second), 'x');

  Status := FIBLegacyApi(Database.ClientLibrary).Status;
  Assert.AreEqual(2, Integer(Length(Status.Errors[0].Texts)));
  Assert.AreEqual('first text', string(AnsiString(Status.Errors[0].Texts[0])));
  Assert.AreEqual('second', string(AnsiString(Status.Errors[0].Texts[1])));
end;

procedure TApiOOTests.LongStatusIsCutBetweenArguments;
var
  Errors: array [0 .. 40] of ISC_STATUS;
  I: Integer;
  V: PFIBStatusVector;
begin
  for I := 0 to 19 do
  begin
    Errors[I * 2] := isc_arg_gds;
    Errors[I * 2 + 1] := FirstCode;
  end;
  Errors[40] := isc_arg_end;
  FIBSetStatusVector(@Errors[0], nil);
  V := StatusVectorArray;
  // nine codes and the end fit into the 20 values
  Assert.AreEqual(Int64(FirstCode), Int64(V^[17]));
  Assert.AreEqual(Int64(isc_arg_end), Int64(V^[18]));
end;

// Components

function TApiOOComponentTests.TestAPI: TFIBClientAPI;
begin
  Result := apiLegacy;
end;

function TApiOOComponentTests.NewOODatabase(const Source: TFIBDatabase): TFIBDatabase;
begin
  Result := TFIBDatabase.Create(nil);
  Result.DBName := Source.DBName;
  Result.LibraryName := Source.LibraryName;
  Result.SQLDialect := 3;
  Result.DBParams.Assign(Source.DBParams);
  Result.ClientAPI := apiOO;
end;

procedure TApiOOComponentTests.Setup;
begin
  inherited;
  FOO := NewOODatabase(Database);
  FOOTransaction := TFIBTransaction.Create(nil);
  FOOTransaction.DefaultDatabase := FOO;
  FOO.DefaultTransaction := FOOTransaction;
end;

procedure TApiOOComponentTests.TearDown;
begin
  try
    FreeAndNil(FOOTransaction);
    FreeAndNil(FOO);
  finally
    inherited;
  end;
end;

procedure TApiOOComponentTests.OpenWithTable;
begin
  ExecSQL('create table T (N integer)');
  FOO.Open;
end;

procedure TApiOOComponentTests.Insert;
begin
  FOOTransaction.ExecSQLImmediate('insert into T values (1)');
end;

// as another attachment sees it
function TApiOOComponentTests.RowCount: string;
begin
  Result := Database.QueryValueAsStr('select count(*) from T', 0);
end;

procedure TApiOOComponentTests.OpenAndClose;
begin
  FOO.Open;
  Assert.IsTrue(FOO.Connected, 'connected');
  Assert.IsTrue(FOO.Handle = nil, 'no ISC handle');
  Assert.IsTrue(FOO.TestConnected, 'TestConnected');
  FOO.Close;
  Assert.IsFalse(FOO.Connected, 'closed');
  FOO.Open;
  Assert.IsTrue(FOO.Connected, 'open again');
end;

procedure TApiOOComponentTests.DatabaseInfoIsTheSame;
begin
  FOO.Open;
  Assert.AreEqual(Database.ServerMajorVersion, FOO.ServerMajorVersion, 'ServerMajorVersion');
  Assert.AreEqual(Integer(Database.PageSize), Integer(FOO.PageSize), 'PageSize');
  Assert.IsTrue(FOO.AttachmentID > 0, 'AttachmentID');
  Assert.IsTrue(FOO.AttachmentID <> Database.AttachmentID, 'its own attachment');
end;

procedure TApiOOComponentTests.AttachErrorIsReported;
begin
  FOO.DBName := Database.DBName + '.missing';
  Assert.WillRaise(
    procedure
    begin
      FOO.Open;
    end, EFIBInterBaseError);
  Assert.IsFalse(FOO.Connected);
end;

procedure TApiOOComponentTests.CommitKeepsAndRollbackDrops;
begin
  OpenWithTable;
  FOOTransaction.StartTransaction;
  Assert.IsTrue(FOOTransaction.InTransaction, 'InTransaction');
  Assert.IsTrue(FOOTransaction.Handle = nil, 'no ISC handle');
  Assert.IsTrue(FOOTransaction.TransactionID > 0, 'TransactionID');
  Insert;
  FOOTransaction.Commit;
  Assert.IsFalse(FOOTransaction.InTransaction, 'committed');
  FOOTransaction.StartTransaction;
  Insert;
  FOOTransaction.Rollback;
  Assert.IsFalse(FOOTransaction.InTransaction, 'rolled back');
  Assert.AreEqual('1', RowCount);
end;

procedure TApiOOComponentTests.CommitRetainingKeepsTheTransaction;
begin
  OpenWithTable;
  FOOTransaction.StartTransaction;
  Insert;
  FOOTransaction.CommitRetaining;
  Assert.IsTrue(FOOTransaction.InTransaction, 'after CommitRetaining');
  Assert.AreEqual('1', RowCount, 'committed');
  Insert;
  FOOTransaction.RollbackRetaining;
  Assert.IsTrue(FOOTransaction.InTransaction, 'after RollbackRetaining');
  FOOTransaction.Commit;
  Assert.AreEqual('1', RowCount, 'rolled back');
end;

procedure TApiOOComponentTests.FailedStatementKeepsTheTransaction;
begin
  OpenWithTable;
  FOOTransaction.StartTransaction;
  Assert.WillRaise(
    procedure
    begin
      FOOTransaction.ExecSQLImmediate('insert into NO_SUCH_TABLE values (1)');
    end, EFIBInterBaseError);
  Assert.IsTrue(FOOTransaction.InTransaction);
  Insert;
  FOOTransaction.Commit;
  Assert.AreEqual('1', RowCount);
end;

procedure TApiOOComponentTests.TransactionOverTwoDatabases;
var
  Other, OOOther: TFIBDatabase;
begin
  OpenWithTable;
  Other := NewDatabase;
  try
    OOOther := NewOODatabase(Other);
    try
      OOOther.Open;
      FOOTransaction.AddDatabase(OOOther);
      FOOTransaction.StartTransaction;
      Assert.IsTrue(FOOTransaction.TransactionID > 0, 'TransactionID');
      Insert;
      FOOTransaction.Commit;
      Assert.IsFalse(FOOTransaction.InTransaction, 'committed');
      Assert.AreEqual('1', RowCount);
      FOOTransaction.StartTransaction;
      Insert;
      FOOTransaction.Rollback;
      Assert.AreEqual('1', RowCount, 'rolled back');
    finally
      OOOther.Free;
    end;
  finally
    Other.Close;
    Other.Open;
    Other.DropDatabase;
    Other.Free;
  end;
end;

procedure TApiOOComponentTests.DifferentAPIsInOneTransactionRaise;
begin
  FOO.Open;
  FOOTransaction.AddDatabase(Database);
  try
    Assert.WillRaise(
      procedure
      begin
        FOOTransaction.StartTransaction;
      end, EFIBClientError);
    Assert.IsFalse(FOOTransaction.InTransaction);
  finally
    // Database outlives the transaction
    FreeAndNil(FOOTransaction);
  end;
end;

procedure TApiOOComponentTests.CreateAndDropDatabase;
begin
  FOO.DBName := Database.DBName + '.oo.fdb';
  FOO.DBParams.Text :=
    'USER ' + QuotedStr(Database.ConnectParams.UserName) + sLineBreak +
    'PASSWORD ' + QuotedStr(Database.ConnectParams.Password) + sLineBreak +
    'DEFAULT CHARACTER SET UTF8';
  FOO.CreateDatabase;
  Assert.IsTrue(FOO.Connected, 'created');
  Assert.IsTrue(FOO.AttachmentID > 0, 'AttachmentID');
  FOO.DropDatabase;
  Assert.IsFalse(FOO.Connected, 'dropped');
end;

procedure TApiOOComponentTests.SessionStatementRunsWithoutTransaction;
begin
  FOO.Open;
  if not FOO.Capabilities.SessionTimeouts then
  begin
    Assert.Pass('needs Firebird 4');
    Exit;
  end;
  FOO.Session.StatementTimeout := 5000;
  Assert.AreEqual(5000, Integer(FOO.Session.StatementTimeout));
end;

procedure TApiOOComponentTests.KilledAttachmentIsNoticed;
begin
  FOO.Open;
  Database.Execute(Format('DELETE FROM MON$ATTACHMENTS WHERE MON$ATTACHMENT_ID = %d',
    [FOO.AttachmentID]));
  // the server closes it asynchronously
  Sleep(500);
  Assert.IsFalse(FOO.TestConnected);
  Assert.IsFalse(FOO.Connected);
end;

function TApiOOComponentTests.SelectID(const SQL: string): TISC_QUAD;
var
  Query: TFIBQuery;
begin
  Query := TFIBQuery.Create(nil);
  try
    Query.Database := Database;
    Query.Transaction := Transaction;
    Query.SQL.Text := SQL;
    if not Transaction.Active then
      Transaction.StartTransaction;
    Query.ExecQuery;
    Result := Query.Fields[0].AsQuad;
    Query.Close;
    Transaction.Commit;
  finally
    Query.Free;
  end;
end;

function Pattern(Size: Integer): TBytes;
var
  I: Integer;
begin
  SetLength(Result, Size);
  for I := 0 to Size - 1 do
    Result[I] := Byte(I * 7 + I div 251);
end;

procedure TApiOOComponentTests.BlobInSegments;
var
  Blob: IFIBApiBlob;
  ID: TISC_QUAD;
  Data: TBytes;
  Buffer: array [0 .. 299] of Byte;
  Count: Word;
  Info: array [0 .. 63] of Byte;
  NumSegments, MaxSegmentSize, TotalSize: Long;
  BlobType: Short;
begin
  FOO.Open;
  FOOTransaction.StartTransaction;
  Data := Pattern(300);
  Assert.IsTrue(FOO.ApiAttachment.CreateBlob(FOOTransaction.ApiTransaction, ID, nil, Blob),
    'create');
  Assert.IsTrue(Blob.IsOpen, 'open');
  Assert.IsTrue(Blob.Handle = nil, 'no ISC handle');
  Assert.IsTrue(Blob.Write(@Data[0], 100), 'first segment');
  Assert.IsTrue(Blob.Write(@Data[100], 200), 'second segment');
  Assert.IsTrue(Blob.Close, 'close');
  Assert.IsFalse(Blob.IsOpen, 'closed');

  Assert.IsTrue(FOO.ApiAttachment.OpenBlob(FOOTransaction.ApiTransaction, ID, nil, Blob),
    'open for reading');
  ReadBlobInfo(FOO.ClientLibrary, Blob, NumSegments, MaxSegmentSize, TotalSize, BlobType);
  Assert.AreEqual(2, Integer(NumSegments), 'segments');
  Assert.AreEqual(200, Integer(MaxSegmentSize), 'largest segment');
  Assert.AreEqual(300, Integer(TotalSize), 'size');

  Assert.IsTrue(Blob.Read(@Buffer[0], 60, Count) = brPartial, 'part of the first');
  Assert.AreEqual(60, Integer(Count));
  Assert.IsTrue(Blob.Read(@Buffer[60], 100, Count) = brComplete, 'rest of the first');
  Assert.AreEqual(40, Integer(Count));
  Assert.IsTrue(Blob.Read(@Buffer[100], 200, Count) = brComplete, 'second');
  Assert.AreEqual(200, Integer(Count));
  Assert.IsTrue(Blob.Read(@Info[0], SizeOf(Info), Count) = brEnd, 'end');
  Assert.AreEqual(0, Integer(Count));
  Assert.IsTrue(CompareMem(@Buffer[0], @Data[0], Length(Data)), 'content');
  Assert.IsTrue(Blob.Close, 'close after reading');
end;

procedure TApiOOComponentTests.CancelledAndClosedBlob;
var
  Blob: IFIBApiBlob;
  ID: TISC_QUAD;
  Data: Byte;
  Count: Word;
  Status: IFIBApiStatus;
begin
  FOO.Open;
  FOOTransaction.StartTransaction;
  Data := 1;
  Assert.IsTrue(FOO.ApiAttachment.CreateBlob(FOOTransaction.ApiTransaction, ID, nil, Blob));
  Assert.IsTrue(Blob.Write(@Data, 1), 'write');
  Assert.IsTrue(Blob.Cancel, 'cancel');
  Assert.IsFalse(Blob.IsOpen);

  Assert.IsTrue(Blob.Read(@Data, 1, Count) = brError, 'read after cancel');
  Status := FOO.Api.Status;
  Assert.IsTrue(Status.HasError, 'HasError');
  // an unwritten ID
  FillChar(ID, SizeOf(ID), $55);
  Assert.IsFalse(FOO.ApiAttachment.OpenBlob(FOOTransaction.ApiTransaction, ID, nil, Blob));
  Assert.IsTrue(Blob = nil);
  Assert.IsTrue(Status.HasError, 'HasError of a wrong ID');

  // a BLOB which is dropped without closing it
  Assert.IsTrue(FOO.ApiAttachment.CreateBlob(FOOTransaction.ApiTransaction, ID, nil, Blob));
  Blob := nil;
  FOOTransaction.Commit;
end;

procedure TApiOOComponentTests.BlobOfTheLegacyApiIsRead;
var
  Query: TFIBQuery;
  Data: TBytes;
  Source, Loaded: TBytesStream;
  Stream: TFIBBlobStream;
begin
  ExecSQL('create table B (D blob sub_type 0)');
  Data := Pattern(200000);
  Source := TBytesStream.Create(Data);
  try
    Query := TFIBQuery.Create(nil);
    try
      Query.Database := Database;
      Query.Transaction := Transaction;
      Query.SQL.Text := 'insert into B values (:D)';
      Transaction.StartTransaction;
      Query.ParamByName('D').LoadFromStream(Source);
      Query.ExecQuery;
      Transaction.Commit;
    finally
      Query.Free;
    end;
  finally
    Source.Free;
  end;

  FOO.Open;
  FOOTransaction.StartTransaction;
  Loaded := TBytesStream.Create;
  try
    Stream := TFIBBlobStream.CreateNew(0, nil);
    try
      Stream.Database := FOO;
      Stream.Transaction := FOOTransaction;
      Stream.Mode := bmRead;
      Stream.BlobID := SelectID('select D from B');
      Stream.SaveToStream(Loaded);
    finally
      Stream.Free;
    end;
    Assert.AreEqual(Integer(Length(Data)), Integer(Loaded.Size));
    Assert.IsTrue(CompareMem(Loaded.Memory, @Data[0], Length(Data)), 'content');
  finally
    Loaded.Free;
  end;
end;

procedure TApiOOComponentTests.BlobStreamsOfFiles;
var
  Data: TBytes;
  Source, Target: string;
  Stream: TFIBBlobStream;
begin
  FOO.Open;
  FOOTransaction.StartTransaction;
  Data := Pattern(200000);
  Source := TPath.GetTempFileName;
  Target := TPath.GetTempFileName;
  try
    TFile.WriteAllBytes(Source, Data);
    Stream := TFIBBlobStream.CreateNew(0, nil);
    try
      Stream.Database := FOO;
      Stream.Transaction := FOOTransaction;
      Stream.Mode := bmReadWrite;
      Stream.FileToBlob(Source);
      Stream.BlobToFile(Target);
    finally
      Stream.Free;
    end;
    Data := TFile.ReadAllBytes(Target);
    Assert.AreEqual(200000, Integer(Length(Data)));
    Assert.IsTrue(CompareMem(@Data[0], @Pattern(200000)[0], Length(Data)), 'content');
  finally
    TFile.Delete(Source);
    TFile.Delete(Target);
  end;
end;

// TFIBArray reads the metadata of the column through Database, as queries are not there yet
procedure TApiOOComponentTests.ArrayOfTheLegacyApiIsRead;
var
  ID: TISC_QUAD;
  Info: TFIBArray;
  Buffer: TBytes;
  Value: Variant;
  Query: TFIBQuery;
begin
  ExecSQL('create table A (N integer[1:3])');
  ExecSQL('insert into A values (null)');
  // it reads the metadata in this transaction
  Transaction.StartTransaction;
  Info := TFIBArray.Create(Database, Transaction, 'A', 'N');
  try
    SetLength(Buffer, Info.ArraySize);
    PInteger(@Buffer[0])^ := 11;
    PInteger(@Buffer[4])^ := 22;
    PInteger(@Buffer[8])^ := 33;
    FillChar(ID, SizeOf(ID), 0);
    Info.PutSlice(PAnsiChar(@Buffer[0]), ID, Database.ApiAttachment, Transaction.ApiTransaction);
    Query := TFIBQuery.Create(nil);
    try
      Query.Database := Database;
      Query.Transaction := Transaction;
      Query.SQL.Text := 'update A set N = :N';
      Query.ParamByName('N').AsQuad := ID;
      Query.ExecQuery;
      Transaction.Commit;
    finally
      Query.Free;
    end;

    FOO.Open;
    FOOTransaction.StartTransaction;
    ID := SelectID('select N from A');
    FillChar(Buffer[0], Length(Buffer), 0);
    Assert.AreEqual(Info.ArraySize, Info.GetSlice(@ID, PAnsiChar(@Buffer[0]),
      FOO.ApiAttachment, FOOTransaction.ApiTransaction));
    Value := Info.BufferToVariant(PAnsiChar(@Buffer[0]));
    Assert.AreEqual(11, Integer(Value[1]));
    Assert.AreEqual(33, Integer(Value[3]));
  finally
    Info.Free;
  end;
end;

// What was written can be checked only after a statement has stored it: the server does not
// read an array which is not in a row yet, whichever API wrote it
procedure TApiOOComponentTests.ArrayIsWritten;
var
  ID: TISC_QUAD;
  Info: TFIBArray;
  Written, Loaded: TBytes;
  // dcc64 does not resolve WillRaise with these anonymous methods written in the call
  Read: TProc;
begin
  ExecSQL('create table A (N integer[1:3])');
  // it reads the metadata in this transaction
  Transaction.StartTransaction;
  Info := TFIBArray.Create(Database, Transaction, 'A', 'N');
  try
    FOO.Open;
    FOOTransaction.StartTransaction;
    SetLength(Written, Info.ArraySize);
    PInteger(@Written[0])^ := 1;
    PInteger(@Written[4])^ := 2;
    PInteger(@Written[8])^ := 3;
    FillChar(ID, SizeOf(ID), 0);
    Info.PutSlice(PAnsiChar(@Written[0]), ID, FOO.ApiAttachment, FOOTransaction.ApiTransaction);
    Assert.IsTrue((ID.gds_quad_high <> 0) or (ID.gds_quad_low <> 0), 'ID');
    SetLength(Loaded, Info.ArraySize);
    Read :=
      procedure
      begin
        Info.GetSlice(@ID, PAnsiChar(@Loaded[0]), FOO.ApiAttachment,
          FOOTransaction.ApiTransaction);
      end;
    Assert.WillRaise(Read, EFIBInterBaseError, 'OO');

    FillChar(ID, SizeOf(ID), 0);
    Info.PutSlice(PAnsiChar(@Written[0]), ID, Database.ApiAttachment, Transaction.ApiTransaction);
    Read :=
      procedure
      begin
        Info.GetSlice(@ID, PAnsiChar(@Loaded[0]), Database.ApiAttachment,
          Transaction.ApiTransaction);
      end;
    Assert.WillRaise(Read, EFIBInterBaseError, 'legacy');
  finally
    Info.Free;
  end;
end;

// Statements

type
  THackQuery = class(TFIBQuery);

function TApiOOComponentTests.NewQuery(const Source: TFIBDatabase;
  const Work: TFIBTransaction; const SQL: string): TFIBQuery;
begin
  Result := TFIBQuery.Create(nil);
  Result.Database := Source;
  Result.Transaction := Work;
  Result.SQL.Text := SQL;
  if not Work.InTransaction then
    Work.StartTransaction;
end;

procedure TApiOOComponentTests.CreateTypes;
var
  Fb4Columns, Fb4Values: string;
begin
  Fb4Columns := '';
  Fb4Values := '';
  if Database.ServerMajorVersion >= 4 then
  begin
    Fb4Columns := ', C_INT128 int128, C_DEC16 decfloat(16), C_DEC34 decfloat(34),' +
      ' C_TIMETZ time with time zone, C_STAMPTZ timestamp with time zone';
    Fb4Values := ', 170141183460469231731687303715884105, 1.234567890123456,' +
      ' 1.234567890123456789012345678901234, time ''10:00:00 +02:00'',' +
      ' timestamp ''2026-12-05 10:00:00 +02:00''';
  end;
  ExecSQL('create table V (ID integer not null, C_SMALL smallint, C_INT integer,' +
    ' C_BIG bigint, C_NUM numeric(18,4), C_DEC decimal(9,2), C_FLOAT float,' +
    ' C_DOUBLE double precision, C_DATE date, C_TIME time, C_STAMP timestamp,' +
    ' C_BOOL boolean, C_CHAR char(10), C_VAR varchar(40),' +
    ' C_LV varchar(20) character set win1257 collate win1257_lv,' +
    ' C_OCT varchar(16) character set octets, C_TEXT blob sub_type text,' +
    ' C_BIN blob sub_type binary, C_LVTEXT blob sub_type text character set win1257,' +
    ' C_ARRAY integer[1:3]' + Fb4Columns + ')');
  ExecSQL('insert into V values (1, -2, 3, 4000000000, 12345.6789, -12.34, 1.5, 2.25,' +
    ' date ''2026-12-05'', time ''13:14:15.1234'', timestamp ''2026-12-05 13:14:15.1234'',' +
    ' true, ''abc'', ''R'#$012B'ga '#$0101'bele'', ''J'#$016B'rmala'', x''00FF10'',' +
    ' ''long text'', x''010203'', '''#$0136'ekava'', null' + Fb4Values + ')');
  ExecSQL('insert into V (ID) values (2)');
end;

function TApiOOComponentTests.TypesSelect: string;
begin
  Result := 'select V.*, V.ID + 1 as NEXT_ID, ''text'' as LITERAL, null as NOTHING,' +
    ' current_user, C_NUM * 2, upper(C_VAR) from V order by ID';
end;

function DescriptionOf(const V: TFIBXSQLVAR): string;
begin
  Result := Format('%s: type %d scale %d subtype %d length %d, [%s] [%s] [%s] [%s]',
    [V.Name, V.Data^.sqltype, V.Data^.sqlscale, V.Data^.sqlsubtype, V.Data^.sqllen,
     V.SqlName, V.RelationName, V.OwnerName, V.AliasName]);
end;

procedure TApiOOComponentTests.ColumnsAreDescribedAsWithTheLegacyApi;
var
  Legacy, OO: TFIBQuery;
  I: Integer;
begin
  CreateTypes;
  FOO.Open;
  OO := nil;
  Legacy := NewQuery(Database, Transaction, TypesSelect);
  try
    OO := NewQuery(FOO, FOOTransaction, TypesSelect);
    Legacy.Prepare;
    OO.Prepare;
    Assert.IsTrue(OO.Handle = nil, 'no ISC handle');
    Assert.AreEqual(Legacy.FieldCount, OO.FieldCount, 'columns');
    for I := 0 to Legacy.FieldCount - 1 do
      Assert.AreEqual(DescriptionOf(Legacy.Current[I]), DescriptionOf(OO.Current[I]));
  finally
    OO.Free;
    Legacy.Free;
  end;
end;

procedure TApiOOComponentTests.LongNamesAreDescribed;
const
  TableName = 'A_TABLE_WITH_A_NAME_WHICH_IS_LONGER_THAN_31_CHARACTERS';
  ColumnName = 'A_COLUMN_WITH_A_NAME_WHICH_IS_LONGER_THAN_31_CHARACTERS';
var
  OO: TFIBQuery;
begin
  if Database.ServerMajorVersion < 4 then
  begin
    Assert.Pass('needs Firebird 4');
    Exit;
  end;
  ExecSQL('create table ' + TableName + ' (' + ColumnName + ' integer)');
  FOO.Open;
  OO := NewQuery(FOO, FOOTransaction, 'select ' + ColumnName + ' from ' + TableName);
  try
    OO.Prepare;
    Assert.AreEqual(ColumnName, OO.Current[0].SqlName);
    Assert.AreEqual(TableName, OO.Current[0].RelationName);
    OO.ExecQuery;
    Assert.IsTrue(OO.FieldByName(ColumnName) <> nil);
  finally
    OO.Free;
  end;
end;

procedure TApiOOComponentTests.ParametersAreDescribedAsWithTheLegacyApi;
var
  Legacy, OO: TFIBQuery;
  I: Integer;
  SQL: string;
begin
  CreateTypes;
  FOO.Open;
  SQL := 'update V set C_SMALL = :C_SMALL, C_INT = :C_INT, C_BIG = :C_BIG,' +
    ' C_NUM = :C_NUM, C_DEC = :C_DEC, C_FLOAT = :C_FLOAT, C_DOUBLE = :C_DOUBLE,' +
    ' C_DATE = :C_DATE, C_TIME = :C_TIME, C_STAMP = :C_STAMP, C_BOOL = :C_BOOL,' +
    ' C_CHAR = :C_CHAR, C_VAR = :C_VAR, C_LV = :C_LV, C_OCT = :C_OCT,' +
    ' C_TEXT = :C_TEXT, C_BIN = :C_BIN, C_LVTEXT = :C_LVTEXT, C_ARRAY = :C_ARRAY' +
    ' where ID = :ID';
  OO := nil;
  Legacy := NewQuery(Database, Transaction, SQL);
  try
    OO := NewQuery(FOO, FOOTransaction, SQL);
    Legacy.Prepare;
    OO.Prepare;
    Assert.AreEqual(Legacy.Params.Count, OO.Params.Count, 'parameters');
    for I := 0 to Legacy.Params.Count - 1 do
      Assert.AreEqual(DescriptionOf(Legacy.Params[I]), DescriptionOf(OO.Params[I]));
  finally
    OO.Free;
    Legacy.Free;
  end;
end;

procedure TApiOOComponentTests.RowsAreTheSame;
var
  Legacy, OO: TFIBQuery;
  I, Rows: Integer;
  Column: string;
begin
  CreateTypes;
  FOO.Open;
  OO := nil;
  Legacy := NewQuery(Database, Transaction, TypesSelect);
  try
    OO := NewQuery(FOO, FOOTransaction, TypesSelect);
    Legacy.ExecQuery;
    OO.ExecQuery;
    Rows := 0;
    while not Legacy.Eof do
    begin
      Assert.IsFalse(OO.Eof, 'fewer rows');
      for I := 0 to Legacy.FieldCount - 1 do
      begin
        Column := Format('row %d, %s', [Rows + 1, Legacy.Current[I].Name]);
        Assert.IsTrue(Legacy.Current[I].IsNull = OO.Current[I].IsNull, Column);
        Assert.AreEqual(Legacy.Current[I].AsString, OO.Current[I].AsString, Column);
      end;
      Inc(Rows);
      Legacy.Next;
      OO.Next;
    end;
    Assert.IsTrue(OO.Eof, 'more rows');
    Assert.AreEqual(2, Rows);
  finally
    OO.Free;
    Legacy.Free;
  end;
end;

// the same assignments for either API
procedure AssignValues(const Query: TFIBQuery; ID: Integer);
begin
  Query.ParamByName('ID').AsInteger := ID;
  Query.ParamByName('C_SMALL').AsShort := -7;
  Query.ParamByName('C_INT').AsInteger := 123456;
  Query.ParamByName('C_BIG').AsInt64 := -5000000000;
  Query.ParamByName('C_NUM').AsCurrency := 123.4567;
  Query.ParamByName('C_DEC').AsDouble := -1.25;
  Query.ParamByName('C_FLOAT').AsDouble := 1.5;
  Query.ParamByName('C_DOUBLE').AsDouble := 3.14159265;
  Query.ParamByName('C_DATE').AsDate := EncodeDate(2026, 12, 5);
  Query.ParamByName('C_TIME').AsTime := EncodeTime(13, 14, 15, 123);
  Query.ParamByName('C_STAMP').AsDateTime := EncodeDate(2026, 12, 5) + EncodeTime(1, 2, 3, 4);
  Query.ParamByName('C_BOOL').AsBoolean := True;
  Query.ParamByName('C_CHAR').AsString := 'abc';
  Query.ParamByName('C_VAR').AsString := 'R'#$012B'ga';
  Query.ParamByName('C_LV').AsString := 'J'#$016B'rmala';
  Query.ParamByName('C_OCT').AsString := 'xy';
  Query.ParamByName('C_TEXT').AsString := StringOfChar(#$0101, 100000);
  Query.ParamByName('C_BIN').AsString := 'binary';
  Query.ParamByName('C_LVTEXT').AsString := #$0136'ekava';
end;

procedure TApiOOComponentTests.ParametersAreStored;
const
  Columns = 'ID, C_SMALL, C_INT, C_BIG, C_NUM, C_DEC, C_FLOAT, C_DOUBLE, C_DATE, C_TIME,' +
    ' C_STAMP, C_BOOL, C_CHAR, C_VAR, C_LV, C_OCT, C_TEXT, C_BIN, C_LVTEXT';
var
  SQL: string;
  Query, Other: TFIBQuery;
  I: Integer;
begin
  CreateTypes;
  FOO.Open;
  SQL := 'insert into V (' + Columns + ') values (:' +
    StringReplace(Columns, ', ', ', :', [rfReplaceAll]) + ')';

  Query := NewQuery(Database, Transaction, SQL);
  try
    AssignValues(Query, 10);
    Query.ExecQuery;
    Transaction.Commit;
  finally
    Query.Free;
  end;

  Query := NewQuery(FOO, FOOTransaction, SQL);
  try
    AssignValues(Query, 11);
    Query.ExecQuery;
    // the statement again, with nulls
    for I := 0 to Query.Params.Count - 1 do
      Query.Params[I].IsNull := True;
    Query.ParamByName('ID').AsInteger := 12;
    Query.ExecQuery;
    FOOTransaction.Commit;
  finally
    Query.Free;
  end;

  Other := nil;
  Query := NewQuery(Database, Transaction, 'select ' + Columns + ' from V where ID = 10');
  try
    Other := NewQuery(Database, Transaction, 'select ' + Columns + ' from V where ID = 11');
    Query.ExecQuery;
    Other.ExecQuery;
    Assert.IsFalse(Other.Eof, 'the row of OO');
    for I := 1 to Query.FieldCount - 1 do
    begin
      Assert.IsFalse(Other.Current[I].IsNull, Query.Current[I].Name);
      Assert.AreEqual(Query.Current[I].AsString, Other.Current[I].AsString, Query.Current[I].Name);
    end;
    Other.Close;
    Other.SQL.Text := 'select ' + Columns + ' from V where ID = 12';
    Other.ExecQuery;
    for I := 1 to Other.FieldCount - 1 do
      Assert.IsTrue(Other.Current[I].IsNull, Other.Current[I].Name);
  finally
    Other.Free;
    Query.Free;
  end;
end;

procedure TApiOOComponentTests.ManyRowsAreFetched;
var
  Query: TFIBQuery;
  Sum: Int64;
begin
  FOO.Open;
  Query := NewQuery(FOO, FOOTransaction,
    'with recursive R (N) as (select 1 from rdb$database union all' +
    ' select N + 1 from R where N < 1000) select R.N from R');
  try
    Sum := 0;
    Query.ExecQuery;
    while not Query.Eof do
    begin
      Inc(Sum, Query.Current[0].AsInteger);
      Query.Next;
    end;
    Assert.AreEqual(1000, Query.RecordCount);
    Assert.AreEqual(Int64(500500), Sum);
  finally
    Query.Free;
  end;
end;

procedure TApiOOComponentTests.SingletonResults;
var
  Query: TFIBQuery;
begin
  ExecSQL('create table R (ID integer, NAME varchar(20))');
  ExecSQL('create procedure P (A integer, B varchar(10)) returns (S integer, W varchar(30))' +
    ' as begin S = A * 2; W = B || ''!''; end');
  FOO.Open;
  Query := NewQuery(FOO, FOOTransaction, 'execute procedure P (:A, :B)');
  try
    Query.ParamByName('A').AsInteger := 21;
    Query.ParamByName('B').AsString := 'yes';
    Query.ExecQuery;
    Assert.AreEqual(42, Query.FieldByName('S').AsInteger);
    Assert.AreEqual('yes!', Query.FieldByName('W').AsString);

    Query.SQL.Text := 'insert into R values (7, :NAME) returning ID, NAME';
    Query.ParamByName('NAME').AsString := 'seven';
    Query.ExecQuery;
    Assert.AreEqual(7, Query.FieldByName('ID').AsInteger);
    Assert.AreEqual('seven', Query.FieldByName('NAME').AsString);

    // no variables at all
    Query.SQL.Text := 'execute block as begin insert into R values (8, null); end';
    Query.ExecQuery;
    FOOTransaction.Commit;
    Assert.AreEqual('2', Database.QueryValueAsStr('select count(*) from R', 0));
  finally
    Query.Free;
  end;
end;

procedure TApiOOComponentTests.ExecuteImmediateWithParameters;
var
  Query: TFIBQuery;
begin
  OpenWithTable;
  Query := NewQuery(FOO, FOOTransaction, 'insert into T values (:N)');
  try
    Query.ParamByName('N').AsInteger := 5;
    Query.ExecuteImmediate;
    FOOTransaction.Commit;
  finally
    Query.Free;
  end;
  Assert.AreEqual('5', Database.QueryValueAsStr('select N from T', 0));
end;

procedure TApiOOComponentTests.PreparedQueryIsExecutedAgain;
var
  Query: TFIBQuery;
  I: Integer;
begin
  OpenWithTable;
  ExecSQL('insert into T values (1)');
  ExecSQL('insert into T values (2)');
  Query := NewQuery(FOO, FOOTransaction, 'select N from T where N >= :N order by N');
  try
    Query.Prepare;
    for I := 1 to 3 do
    begin
      Query.ParamByName('N').AsInteger := I;
      Query.ExecQuery;
      if I < 3 then
        Assert.AreEqual(I, Query.Current[0].AsInteger)
      else
        Assert.IsTrue(Query.Eof, 'no row');
      // the first time with rows left in the cursor
      Query.Close;
    end;
    // and in a new transaction
    FOOTransaction.Commit;
    FOOTransaction.StartTransaction;
    Query.ParamByName('N').AsInteger := 2;
    Query.ExecQuery;
    Assert.AreEqual(2, Query.Current[0].AsInteger);
  finally
    Query.Free;
  end;
end;

procedure TApiOOComponentTests.CursorOverCommitRetaining;
var
  Query: TFIBQuery;
begin
  OpenWithTable;
  ExecSQL('insert into T values (1)');
  ExecSQL('insert into T values (2)');
  Query := NewQuery(FOO, FOOTransaction, 'select N from T order by N');
  try
    Query.ExecQuery;
    FOOTransaction.CommitRetaining;
    Query.Next;
    Assert.IsFalse(Query.Eof);
    Assert.AreEqual(2, Query.Current[0].AsInteger);
  finally
    Query.Free;
  end;
end;

function TApiOOComponentTests.AfterCommit(const Source: TFIBDatabase;
  const Work: TFIBTransaction): string;
var
  Query: TFIBQuery;
begin
  Query := NewQuery(Source, Work, 'select N from T order by N');
  try
    // as the query of a dataset with cached updates
    THackQuery(Query).FAutoCloseOnTransactionEnd := False;
    Query.ExecQuery;
    Work.Commit;
    Work.StartTransaction;
    try
      Query.Next;
      Result := 'fetch: eof ' + BoolToStr(Query.Eof, True);
    except
      on E: Exception do
        Result := 'fetch raised ' + E.ClassName;
    end;
    try
      Query.Close;
      Result := Result + ', closed';
    except
      on E: Exception do
        Result := Result + ', close raised ' + E.Message;
    end;
    // the statement is still good
    Query.ExecQuery;
    Result := Result + ', again ' + Query.Current[0].AsString;

    // a close without a fetch before it
    Work.Commit;
    Work.StartTransaction;
    try
      Query.Close;
      Result := Result + ', closed';
    except
      on E: Exception do
        Result := Result + ', close raised ' + E.Message;
    end;
    Query.ExecQuery;
    // and an execute without a close before it
    Work.Commit;
    Work.StartTransaction;
    Query.ExecQuery;
    Result := Result + ', again ' + Query.Current[0].AsString;
  finally
    Query.Free;
    if Work.InTransaction then
      Work.Commit;
  end;
end;

procedure TApiOOComponentTests.CursorAfterCommitIsAsWithTheLegacyApi;
var
  Expected: string;
begin
  OpenWithTable;
  ExecSQL('insert into T values (1)');
  ExecSQL('insert into T values (2)');
  Expected := AfterCommit(Database, Transaction);
  Assert.AreEqual(Expected, AfterCommit(FOO, FOOTransaction));
end;

procedure TApiOOComponentTests.PositionedUpdate;
var
  Query, Update: TFIBQuery;
begin
  OpenWithTable;
  ExecSQL('insert into T values (1)');
  ExecSQL('insert into T values (2)');
  Update := nil;
  Query := NewQuery(FOO, FOOTransaction, 'select N from T for update');
  try
    // the name which FIBPlus makes up is of digits only, SQL would need it quoted
    Query.CursorName := 'ROWS_OF_T';
    Query.ExecQuery;
    Update := NewQuery(FOO, FOOTransaction,
      'update T set N = N * 10 where current of ' + Query.CursorName);
    while not Query.Eof do
    begin
      Update.ExecQuery;
      Query.Next;
    end;
    Query.Close;
    FOOTransaction.Commit;
  finally
    Update.Free;
    Query.Free;
  end;
  Assert.AreEqual('30', Database.QueryValueAsStr('select sum(N) from T', 0));
end;

procedure TApiOOComponentTests.PlanAndAffectedRows;
const
  SQL = 'update T set N = N where N > 1';
var
  Legacy, OO: TFIBQuery;
begin
  OpenWithTable;
  ExecSQL('insert into T values (1)');
  ExecSQL('insert into T values (2)');
  ExecSQL('insert into T values (3)');
  OO := nil;
  Legacy := NewQuery(Database, Transaction, SQL);
  try
    OO := NewQuery(FOO, FOOTransaction, SQL);
    Legacy.Prepare;
    OO.Prepare;
    Assert.IsTrue(OO.Plan <> '', 'plan');
    Assert.AreEqual(Legacy.Plan, OO.Plan);
    OO.ExecQuery;
    Assert.AreEqual(2, OO.RowsAffected);
    FOOTransaction.Rollback;
  finally
    OO.Free;
    Legacy.Free;
  end;
end;

procedure TApiOOComponentTests.ErrorsLeaveTheQueryUsable;
var
  Query: TFIBQuery;
begin
  ExecSQL('create table K (ID integer not null primary key)');
  ExecSQL('insert into K values (1)');
  FOO.Open;
  Query := NewQuery(FOO, FOOTransaction, 'select NO_SUCH_COLUMN from K');
  try
    Assert.WillRaise(
      procedure
      begin
        Query.Prepare;
      end, EFIBInterBaseError, 'prepare');
    Assert.IsFalse(Query.Prepared);
    Assert.AreEqual(0, Query.FieldCount);

    Query.SQL.Text := 'insert into K values (:ID)';
    Query.ParamByName('ID').AsInteger := 1;
    Assert.WillRaise(
      procedure
      begin
        Query.ExecQuery;
      end, EFIBInterBaseError, 'execute');
    Query.ParamByName('ID').AsInteger := 2;
    Query.ExecQuery;

    // fails while the rows are fetched
    Query.SQL.Text := 'select 1 / (ID - 2) from K order by ID';
    Assert.WillRaise(
      procedure
      begin
        Query.ExecQuery;
        while not Query.Eof do
          Query.Next;
      end, EFIBInterBaseError, 'fetch');
    Query.Close;

    Query.SQL.Text := 'select count(*) from K';
    Query.ExecQuery;
    Assert.AreEqual(2, Query.Current[0].AsInteger);
  finally
    Query.Free;
  end;
end;

procedure TApiOOComponentTests.StatementTimeoutIsSet;
var
  Query: TFIBQuery;
begin
  FOO.Open;
  if not FOO.Capabilities.StatementTimeout then
  begin
    Assert.Pass('needs Firebird 4');
    Exit;
  end;
  // runs for far longer
  Query := NewQuery(FOO, FOOTransaction,
    'execute block as declare N bigint = 0; begin while (N < 1000000000) do N = N + 1; end');
  try
    Query.StatementTimeout := 500;
    Assert.WillRaise(
      procedure
      begin
        Query.ExecQuery;
      end, EFIBInterBaseError);
  finally
    Query.Free;
  end;
end;

procedure TApiOOComponentTests.DataSetEdits;
var
  DataSet: TFIBDataSet;
begin
  ExecSQL('create table ITEMS (ID integer not null primary key, NAME varchar(40))');
  ExecSQL('insert into ITEMS values (1, ''one'')');
  ExecSQL('insert into ITEMS values (2, ''two'')');
  FOO.Open;
  DataSet := TFIBDataSet.Create(nil);
  try
    DataSet.Database := FOO;
    DataSet.Transaction := FOOTransaction;
    DataSet.UpdateTransaction := FOOTransaction;
    DataSet.SelectSQL.Text := 'select ID, NAME from ITEMS order by ID';
    DataSet.InsertSQL.Text := 'insert into ITEMS (ID, NAME) values (:ID, :NAME)';
    DataSet.UpdateSQL.Text := 'update ITEMS set NAME = :NAME where ID = :OLD_ID';
    DataSet.DeleteSQL.Text := 'delete from ITEMS where ID = :OLD_ID';
    DataSet.RefreshSQL.Text := 'select ID, NAME from ITEMS where ID = :OLD_ID';
    FOOTransaction.StartTransaction;
    DataSet.Open;
    DataSet.Edit;
    DataSet.FieldByName('NAME').AsString := 'changed';
    DataSet.Post;
    DataSet.Refresh;
    Assert.AreEqual('changed', DataSet.FieldByName('NAME').AsString);
    DataSet.Next;
    DataSet.Delete;
    DataSet.Append;
    DataSet.FieldByName('ID').AsInteger := 3;
    DataSet.FieldByName('NAME').AsString := 'three';
    DataSet.Post;
    DataSet.Close;
    FOOTransaction.Commit;
  finally
    DataSet.Free;
  end;
  Assert.AreEqual('changed,three',
    Database.QueryValueAsStr('select list(NAME) from (select NAME from ITEMS order by ID)', 0));
end;

procedure TApiOOComponentTests.ArrayIsStoredByAStatement;
var
  ID: TISC_QUAD;
  Info: TFIBArray;
  Buffer: TBytes;
  Value: Variant;
  Query: TFIBQuery;
begin
  ExecSQL('create table A (N integer[1:3])');
  ExecSQL('insert into A values (null)');
  Transaction.StartTransaction;
  Info := TFIBArray.Create(Database, Transaction, 'A', 'N');
  try
    FOO.Open;
    SetLength(Buffer, Info.ArraySize);
    PInteger(@Buffer[0])^ := 4;
    PInteger(@Buffer[4])^ := 5;
    PInteger(@Buffer[8])^ := 6;
    Query := NewQuery(FOO, FOOTransaction, 'update A set N = :N');
    try
      FillChar(ID, SizeOf(ID), 0);
      Info.PutSlice(PAnsiChar(@Buffer[0]), ID, FOO.ApiAttachment, FOOTransaction.ApiTransaction);
      Query.ParamByName('N').AsQuad := ID;
      Query.ExecQuery;
      FOOTransaction.Commit;
    finally
      Query.Free;
    end;

    ID := SelectID('select N from A');
    FillChar(Buffer[0], Length(Buffer), 0);
    Transaction.StartTransaction;
    Assert.AreEqual(Info.ArraySize, Info.GetSlice(@ID, PAnsiChar(@Buffer[0]),
      Database.ApiAttachment, Transaction.ApiTransaction));
    Value := Info.BufferToVariant(PAnsiChar(@Buffer[0]));
    Assert.AreEqual(4, Integer(Value[1]));
    Assert.AreEqual(6, Integer(Value[3]));
  finally
    Info.Free;
  end;
end;

procedure TApiOOComponentTests.ClosingTheDatabaseWithAnOpenQuery;
var
  Query: TFIBQuery;
begin
  FOO.Open;
  Query := NewQuery(FOO, FOOTransaction, 'select RDB$RELATION_ID from RDB$RELATIONS');
  try
    Query.ExecQuery;
    FOO.Close;
    Assert.IsFalse(Query.Open, 'closed with the database');
    Assert.IsFalse(Query.Prepared);
    FOO.Open;
    FOOTransaction.StartTransaction;
    Query.ExecQuery;
    Assert.IsFalse(Query.Eof, 'prepared again');
  finally
    Query.Free;
  end;
end;

// the cursor and the statement go with the attachment which is given up
procedure TApiOOComponentTests.KilledAttachmentWithAnOpenQuery;
var
  Query: TFIBQuery;
begin
  FOO.Open;
  Query := NewQuery(FOO, FOOTransaction, 'select RDB$RELATION_ID from RDB$RELATIONS');
  try
    Query.ExecQuery;
    Database.Execute(Format('DELETE FROM MON$ATTACHMENTS WHERE MON$ATTACHMENT_ID = %d',
      [FOO.AttachmentID]));
    // the server closes it asynchronously
    Sleep(500);
    Assert.IsFalse(FOO.TestConnected);
    Assert.IsFalse(FOO.Connected);
    Assert.IsFalse(Query.Open);
  finally
    Query.Free;
  end;
end;

initialization

TDUnitX.RegisterTestFixture(TApiOOTests);
TDUnitX.RegisterTestFixture(TApiOOComponentTests);

end.
