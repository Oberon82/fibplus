unit Test.ApiOO;

// The implementation over the OO API: the master interface, how its status reaches the
// status vector, and components with ClientAPI = apiOO

interface

uses
  System.SysUtils, DUnitX.TestFramework, Test.Support, ib_externals, ibase, FIBDatabase;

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
    procedure StatementsAreNotSupportedYet;
  end;

implementation

uses
  System.Classes, System.IOUtils, System.Variants, Data.DB, Firebird, FIB, FIBApi, FIBApiLegacy,
  FIBApiOO, FIBMiscellaneous, FIBArray, FIBQuery;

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

function TApiOOComponentTests.NewOODatabase(const Source: TFIBDatabase): TFIBDatabase;
begin
  Result := TFIBDatabase.Create(nil);
  Result.DBName := Source.DBName;
  Result.LibraryName := Source.LibraryName;
  Result.SQLDialect := 3;
  Result.DBParams.Assign(Source.DBParams);
  Result.ClientAPI := apiOO;
  // reading the server time takes a query
  Result.SynchronizeTime := False;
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
    Assert.AreEqual(Length(Data), Integer(Loaded.Size));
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
    Assert.WillRaise(
      procedure
      begin
        Info.GetSlice(@ID, PAnsiChar(@Loaded[0]), FOO.ApiAttachment,
          FOOTransaction.ApiTransaction);
      end, EFIBInterBaseError, 'OO');

    FillChar(ID, SizeOf(ID), 0);
    Info.PutSlice(PAnsiChar(@Written[0]), ID, Database.ApiAttachment, Transaction.ApiTransaction);
    Assert.WillRaise(
      procedure
      begin
        Info.GetSlice(@ID, PAnsiChar(@Loaded[0]), Database.ApiAttachment,
          Transaction.ApiTransaction);
      end, EFIBInterBaseError, 'legacy');
  finally
    Info.Free;
  end;
end;

// until the OO statement is written
procedure TApiOOComponentTests.StatementsAreNotSupportedYet;
begin
  FOO.Open;
  Assert.WillRaise(
    procedure
    begin
      FOO.QueryValueAsStr('select 1 from rdb$database', 0);
    end, EFIBInterBaseError);
  Assert.IsTrue(FOO.Connected);
end;

initialization

TDUnitX.RegisterTestFixture(TApiOOTests);
TDUnitX.RegisterTestFixture(TApiOOComponentTests);

end.
