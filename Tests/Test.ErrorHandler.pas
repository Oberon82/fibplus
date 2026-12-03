unit Test.ErrorHandler;

// TFIBErrorHandler does not call the client library, but everything it reports is read
// from the status vector of the failed call

interface

uses
  System.SysUtils, System.Classes, DUnitX.TestFramework, Test.Support, FIB, FIBDatabase, FIBQuery,
  FIBErrorHandler;

type
  [TestFixture]
  TErrorHandlerTests = class(TDatabaseTestCase)
  private
    FHandler: TFIBErrorHandler;
    FCalls: Integer;
    FSender: TObject;
    FKind: TFIBErrorKind;
    FSQLCode: Integer;
    FErrorCode: Integer;
    FHasCodes: Boolean;
    FSuppress: Boolean;
    FNewMessage: string;
    procedure OnError(Sender: TObject; ErrorValue: EFIBError; KindIBError: TFIBErrorKind; var DoRaise: Boolean);
    // Runs the statement in Transaction
    procedure Run(const SQL: string; Timeout: Cardinal = 0);
    // Runs a statement which must fail, returns the message of the error
    function Failure(const SQL: string; Timeout: Cardinal = 0): string;
    procedure CreateRaisingProcedure;
  public
    [Setup]
    procedure Setup; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    procedure NothingHandledYet;
    [Test]
    procedure OnlyOneHandler;
    [Test]
    procedure EventGetsStatusVectorValues;
    [Test]
    procedure PrimaryKeyViolation;
    [Test]
    procedure UniqueIndexViolation;
    [Test]
    procedure ConstraintNameOnlyWithOption;
    [Test]
    procedure ForeignKeyViolation;
    [Test]
    procedure CheckViolation;
    [Test]
    procedure UserException;
    [Test]
    procedure UserExceptionWithoutOption;
    [Test]
    procedure OtherError;
    [Test]
    procedure StatementTimeoutKind;
    [Test]
    procedure CancelledKind;
    [Test]
    procedure EventCanSuppressError;
    [Test]
    procedure EventCanChangeMessage;
    [Test]
    procedure RepositoryMessageReplacesText;
    [Test]
    procedure LastErrorIsPerThread;
    [Test]
    procedure LostConnectionCloses;
    [Test]
    procedure LostConnectionWithoutOptionStaysOpen;
    [Test]
    procedure LostConnectionCodes;
    [Test]
    procedure DatabaseOfSender;
  end;

implementation

uses
  IB_ErrorCodes;

procedure TErrorHandlerTests.Setup;
begin
  inherited;
  ExecSQL('CREATE TABLE ITEMS (ID INTEGER NOT NULL, NAME VARCHAR(20), AMOUNT INTEGER,' +
    ' CONSTRAINT PK_ITEMS PRIMARY KEY (ID), CONSTRAINT CK_ITEMS_AMOUNT CHECK (AMOUNT > 0))');
  ExecSQL('CREATE UNIQUE INDEX UQ_ITEMS_NAME ON ITEMS (NAME)');
  ExecSQL('CREATE TABLE LINES (ID INTEGER NOT NULL PRIMARY KEY, ITEM_ID INTEGER,' +
    ' CONSTRAINT FK_LINES_ITEM FOREIGN KEY (ITEM_ID) REFERENCES ITEMS (ID))');
  ExecSQL('INSERT INTO ITEMS (ID, NAME, AMOUNT) VALUES (1, ''one'', 1)');
  FCalls := 0;
  FSender := nil;
  FKind := keNoError;
  FSQLCode := 0;
  FErrorCode := 0;
  FHasCodes := False;
  FSuppress := False;
  FNewMessage := '';
  FHandler := TFIBErrorHandler.Create(nil);
  FHandler.OnFIBErrorEvent := OnError;
  Transaction.StartTransaction;
end;

procedure TErrorHandlerTests.TearDown;
begin
  FreeAndNil(FHandler);
  inherited;
end;

procedure TErrorHandlerTests.OnError(Sender: TObject; ErrorValue: EFIBError; KindIBError: TFIBErrorKind;
  var DoRaise: Boolean);
begin
  Inc(FCalls);
  FSender := Sender;
  FKind := KindIBError;
  FSQLCode := ErrorValue.SQLCode;
  FErrorCode := ErrorValue.IBErrorCode;
  FHasCodes := (Length(ErrorValue.ErrorCodes) > 0) and ErrorValue.HasErrorCode(ErrorValue.IBErrorCode);
  if FNewMessage <> '' then
    ErrorValue.Message := FNewMessage;
  if FSuppress then
    DoRaise := False;
end;

procedure TErrorHandlerTests.Run(const SQL: string; Timeout: Cardinal);
var
  Query: TFIBQuery;
begin
  Query := TFIBQuery.Create(nil);
  try
    Query.Database := Database;
    Query.Transaction := Transaction;
    Query.SQL.Text := SQL;
    Query.StatementTimeout := Timeout;
    if not Transaction.InTransaction then
      Transaction.StartTransaction;
    Query.ExecQuery;
  finally
    Query.Free;
  end;
end;

function TErrorHandlerTests.Failure(const SQL: string; Timeout: Cardinal): string;
var
  Raised: Boolean;
begin
  Result := '';
  Raised := False;
  try
    Run(SQL, Timeout);
  except
    on E: EFIBError do
    begin
      Raised := True;
      Result := E.Message;
    end;
  end;
  Assert.IsTrue(Raised, 'no error: ' + SQL);
end;

procedure TErrorHandlerTests.CreateRaisingProcedure;
begin
  ExecSQL('CREATE EXCEPTION E_LIMIT ''limit reached''');
  ExecSQL('CREATE PROCEDURE FAIL_LIMIT AS BEGIN EXCEPTION E_LIMIT; END');
  Transaction.StartTransaction;
end;

procedure TErrorHandlerTests.NothingHandledYet;
begin
  Assert.IsTrue(FHandler.LastError = keNoError);
  Assert.AreEqual(-1, FHandler.ExceptionNumber);
  Assert.AreEqual('', FHandler.ConstraintName);
  Assert.AreEqual('', FHandler.ExceptionName);
end;

procedure TErrorHandlerTests.OnlyOneHandler;
begin
  Assert.WillRaiseAny(
    procedure
    begin
      TFIBErrorHandler.Create(nil).Free;
    end);
end;

procedure TErrorHandlerTests.EventGetsStatusVectorValues;
begin
  Failure('INSERT INTO ITEMS (ID) VALUES (1)');
  Assert.AreEqual(1, FCalls);
  Assert.IsTrue(FSender is TFIBQuery, 'sender');
  Assert.AreEqual(-803, FSQLCode);
  Assert.AreEqual(Integer(isc_unique_key_violation), FErrorCode);
  Assert.IsTrue(FHasCodes, 'ErrorCodes');
end;

procedure TErrorHandlerTests.PrimaryKeyViolation;
begin
  FHandler.Options := [oeUniqueViolation];
  Failure('INSERT INTO ITEMS (ID) VALUES (1)');
  Assert.IsTrue(FKind = keUniqueViolation, 'event kind');
  Assert.IsTrue(FHandler.LastError = keUniqueViolation, 'last error');
  Assert.AreEqual('PK_ITEMS', FHandler.ConstraintName);
end;

procedure TErrorHandlerTests.UniqueIndexViolation;
begin
  FHandler.Options := [oeUniqueViolation];
  Failure('INSERT INTO ITEMS (ID, NAME) VALUES (2, ''one'')');
  Assert.IsTrue(FHandler.LastError = keUniqueViolation);
  Assert.AreEqual(Integer(isc_no_dup), FErrorCode);
  Assert.AreEqual('UQ_ITEMS_NAME', FHandler.ConstraintName);
end;

procedure TErrorHandlerTests.ConstraintNameOnlyWithOption;
begin
  FHandler.Options := [];
  Failure('INSERT INTO ITEMS (ID) VALUES (1)');
  Assert.IsTrue(FHandler.LastError = keUniqueViolation);
  Assert.AreEqual('', FHandler.ConstraintName);
end;

procedure TErrorHandlerTests.ForeignKeyViolation;
begin
  FHandler.Options := [oeForeignKey];
  Failure('INSERT INTO LINES (ID, ITEM_ID) VALUES (1, 99)');
  Assert.IsTrue(FHandler.LastError = keForeignKey);
  Assert.AreEqual('FK_LINES_ITEM', FHandler.ConstraintName);
end;

procedure TErrorHandlerTests.CheckViolation;
begin
  FHandler.Options := [oeCheck];
  Failure('INSERT INTO ITEMS (ID, AMOUNT) VALUES (2, -1)');
  Assert.IsTrue(FHandler.LastError = keCheck);
  Assert.AreEqual('CK_ITEMS_AMOUNT', FHandler.ConstraintName);
end;

procedure TErrorHandlerTests.UserException;
var
  Msg: string;
  Number: Integer;
begin
  CreateRaisingProcedure;
  Number := Database.QueryValue('SELECT RDB$EXCEPTION_NUMBER FROM RDB$EXCEPTIONS' +
    ' WHERE RDB$EXCEPTION_NAME = ''E_LIMIT''', 0, Transaction);
  Msg := Failure('EXECUTE PROCEDURE FAIL_LIMIT');
  Assert.IsTrue(FHandler.LastError = keException);
  Assert.AreEqual('E_LIMIT', FHandler.ExceptionName);
  Assert.AreEqual(Number, FHandler.ExceptionNumber);
  // only the text of the exception is left: no name and no stack trace
  Assert.IsTrue(Pos('imit reached', Msg) > 0, Msg);
  Assert.AreEqual(0, Pos('E_LIMIT', Msg), Msg);
  Assert.AreEqual(0, Pos('FAIL_LIMIT', Msg), Msg);
end;

procedure TErrorHandlerTests.UserExceptionWithoutOption;
var
  Msg: string;
begin
  CreateRaisingProcedure;
  FHandler.Options := [];
  Msg := Failure('EXECUTE PROCEDURE FAIL_LIMIT');
  Assert.IsTrue(FHandler.LastError = keException);
  Assert.AreEqual('', FHandler.ExceptionName);
  Assert.AreEqual(-1, FHandler.ExceptionNumber);
  Assert.IsTrue(Pos('E_LIMIT', Msg) > 0, Msg);
end;

procedure TErrorHandlerTests.OtherError;
begin
  Failure('SELECT * FROM NO_SUCH_TABLE');
  Assert.IsTrue(FHandler.LastError = keOther);
  Assert.AreEqual(-204, FSQLCode);
end;

procedure TErrorHandlerTests.StatementTimeoutKind;
begin
  ExecSQL('CREATE PROCEDURE SPIN (N BIGINT) AS DECLARE I BIGINT = 0; BEGIN WHILE (I < N) DO I = I + 1; END');
  Failure('EXECUTE PROCEDURE SPIN(200000000)', 200);
  Assert.IsTrue(FHandler.LastError = keStatementTimeout);
end;

procedure TErrorHandlerTests.CancelledKind;
begin
  ExecSQL('CREATE PROCEDURE SPIN (N BIGINT) AS DECLARE I BIGINT = 0; BEGIN WHILE (I < N) DO I = I + 1; END');
  RunWhileCancelling(
    procedure
    begin
      Failure('EXECUTE PROCEDURE SPIN(200000000)');
    end,
    procedure
    begin
      Database.RaiseCancelOperations;
    end);
  Assert.IsTrue(FHandler.LastError = keCancelled);
end;

procedure TErrorHandlerTests.EventCanSuppressError;
begin
  FSuppress := True;
  Run('INSERT INTO ITEMS (ID) VALUES (1)');
  Assert.AreEqual(1, FCalls);
  Assert.IsTrue(FHandler.LastError = keUniqueViolation);
end;

procedure TErrorHandlerTests.EventCanChangeMessage;
begin
  FNewMessage := 'changed by the handler';
  Assert.AreEqual(FNewMessage, Failure('INSERT INTO ITEMS (ID) VALUES (1)'));
end;

// The lookup runs statements of its own while the first error is being handled
procedure TErrorHandlerTests.RepositoryMessageReplacesText;
begin
  ExecSQL('CREATE TABLE FIB$ERROR_MESSAGES (CONSTRAINT_NAME VARCHAR(67) NOT NULL,' +
    ' MESSAGE_STRING VARCHAR(100), FIB$VERSION INTEGER,' +
    ' CONSTR_TYPE VARCHAR(11) DEFAULT ''UNIQUE'' NOT NULL,' +
    ' CONSTRAINT PK_FIB$ERROR_MESSAGES PRIMARY KEY (CONSTRAINT_NAME))');
  ExecSQL('INSERT INTO FIB$ERROR_MESSAGES (CONSTRAINT_NAME, MESSAGE_STRING, FIB$VERSION)' +
    ' VALUES (''PK_ITEMS'', ''This item exists already'', 1)');
  FHandler.Options := [oeUniqueViolation];
  Transaction.StartTransaction;
  Assert.AreEqual('This item exists already', Failure('INSERT INTO ITEMS (ID) VALUES (1)'));
  // the error keeps its own status vector values
  Assert.AreEqual(Integer(isc_unique_key_violation), FErrorCode);
  Assert.IsTrue(FHasCodes);
  Assert.AreEqual('PK_ITEMS', FHandler.ConstraintName);
end;

procedure TErrorHandlerTests.LastErrorIsPerThread;
var
  Thread: TThread;
  Kind: TFIBErrorKind;
begin
  Failure('INSERT INTO ITEMS (ID) VALUES (1)');
  Kind := keOther;
  Thread := TThread.CreateAnonymousThread(
    procedure
    begin
      Kind := FHandler.LastError;
    end);
  Thread.FreeOnTerminate := False;
  try
    Thread.Start;
    Thread.WaitFor;
  finally
    Thread.Free;
  end;
  Assert.IsTrue(Kind = keNoError, 'other thread');
  Assert.IsTrue(FHandler.LastError = keUniqueViolation, 'this thread');
end;

procedure TErrorHandlerTests.LostConnectionCloses;
begin
  Transaction.Commit;
  KillAttachment;
  try
    Failure('SELECT 1 FROM RDB$DATABASE');
    Assert.IsTrue(FHandler.LastError = keLostConnect);
    Assert.IsFalse(Database.Connected);
  finally
    Database.ForceClose;
    Database.Open;
  end;
end;

procedure TErrorHandlerTests.LostConnectionWithoutOptionStaysOpen;
begin
  FHandler.Options := [];
  Transaction.Commit;
  KillAttachment;
  try
    Failure('SELECT 1 FROM RDB$DATABASE');
    Assert.IsTrue(FHandler.LastError = keLostConnect);
    Assert.IsTrue(Database.Connected);
  finally
    Database.ForceClose;
    Database.Open;
  end;
end;

procedure TErrorHandlerTests.LostConnectionCodes;
begin
  Assert.IsTrue(IsConnectionLost(isc_att_shutdown));
  Assert.IsTrue(IsConnectionLost(isc_network_error));
  Assert.IsTrue(IsConnectionLost(isc_lost_db_connection));
  Assert.IsFalse(IsConnectionLost(isc_unique_key_violation));
  Assert.IsFalse(IsConnectionLost(0));
end;

procedure TErrorHandlerTests.DatabaseOfSender;
var
  Query: TFIBQuery;
begin
  Query := TFIBQuery.Create(nil);
  try
    Query.Database := Database;
    Assert.IsTrue(FindDatabaseForObject(Database) = Database);
    Assert.IsTrue(FindDatabaseForObject(Query) = Database);
    Assert.IsTrue(FindDatabaseForObject(Transaction) = Database);
    Assert.IsTrue(FindDatabaseForObject(nil) = nil);
  finally
    Query.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TErrorHandlerTests);

end.
