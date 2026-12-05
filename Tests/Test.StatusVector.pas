unit Test.StatusVector;

// What FIBPlus reads from the status vector: it must stay the same when the vector is wrapped

interface

uses
  System.SysUtils, DUnitX.TestFramework, Test.Support, FIB, FIBDatabase;

type
  [TestFixture]
  TStatusVectorTests = class(TDatabaseTestCase)
  private
    FWarningCount: Integer;
    FWarningCodes: Integer;
    FWarningText: string;
    procedure Warning(Sender: TObject; Warning: EFIBServerWarning);
    // The error raised by SQL, run in the started Transaction; the caller frees it
    function ErrorOf(const SQL: string): EFIBError;
    procedure Run(const SQL: string);
  public
    [Setup]
    procedure Setup; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    procedure UniqueKeyCodesAndArguments;
    [Test]
    procedure NotNullViolation;
    [Test]
    procedure UnknownTable;
    [Test]
    procedure CustomException;
    [Test]
    procedure UpdateConflict;
    [Test]
    procedure LoginFailure;
    [Test]
    procedure UnicodeTextInMessage;
    [Test]
    procedure ClientErrorHasNoServerCodes;
    [Test]
    procedure VectorHoldsTheRaisedError;
    [Test]
    procedure SuccessfulCallClearsVector;
    [Test]
    procedure VectorBelongsToThread;
    [Test]
    procedure WarningReachesOnWarning;
  end;

implementation

uses
  System.Classes, FIBQuery, IB_ErrorCodes;

procedure TStatusVectorTests.Setup;
begin
  inherited;
  ExecSQL('CREATE TABLE ITEMS (ID INTEGER NOT NULL CONSTRAINT PK_ITEMS PRIMARY KEY, NAME VARCHAR(40))');
  ExecSQL('CREATE EXCEPTION E_TEST ''Custom text''');
  ExecSQL('INSERT INTO ITEMS (ID) VALUES (1)');
  Transaction.StartTransaction;
  FWarningCount := 0;
  FWarningCodes := 0;
  FWarningText := '';
end;

procedure TStatusVectorTests.TearDown;
begin
  inherited;
end;

procedure TStatusVectorTests.Run(const SQL: string);
var
  Query: TFIBQuery;
begin
  Query := TFIBQuery.Create(nil);
  try
    Query.Database := Database;
    Query.Transaction := Transaction;
    Query.SQL.Text := SQL;
    Query.ExecQuery;
  finally
    Query.Free;
  end;
end;

function TStatusVectorTests.ErrorOf(const SQL: string): EFIBError;
begin
  Result := nil;
  try
    Run(SQL);
  except
    on EFIBError do
      Result := EFIBError(AcquireExceptionObject);
  end;
  Assert.IsNotNull(Result, 'No error from: ' + SQL);
end;

procedure TStatusVectorTests.UniqueKeyCodesAndArguments;
var
  E: EFIBError;
begin
  E := ErrorOf('INSERT INTO ITEMS (ID) VALUES (1)');
  try
    Assert.AreEqual(-803, Integer(E.SQLCode));
    Assert.AreEqual('23000', string(E.SQLState));
    Assert.AreEqual(Integer(isc_unique_key_violation), Integer(E.IBErrorCode));
    Assert.IsTrue(E.HasErrorCode(isc_unique_key_violation));
    Assert.IsFalse(E.HasErrorCode(isc_login));
    Assert.AreEqual('PK_ITEMS', E.ErrorArgument(isc_unique_key_violation, 0));
    Assert.AreEqual('ITEMS', E.ErrorArgument(isc_unique_key_violation, 1));
    Assert.AreEqual('', E.ErrorArgument(isc_unique_key_violation, 9));
    Assert.Contains(E.IBMessage, 'PK_ITEMS');
    Assert.AreNotEqual('', E.SQLMessage);
    Assert.Contains(E.Message, 'PK_ITEMS');
  finally
    E.Free;
  end;
end;

procedure TStatusVectorTests.NotNullViolation;
var
  E: EFIBError;
begin
  E := ErrorOf('INSERT INTO ITEMS (ID) VALUES (NULL)');
  try
    Assert.AreEqual('23000', string(E.SQLState));
    Assert.IsTrue(E.HasErrorCode(isc_not_valid));
    Assert.Contains(E.ErrorArgument(isc_not_valid, 0), 'ID');
  finally
    E.Free;
  end;
end;

procedure TStatusVectorTests.UnknownTable;
var
  E: EFIBError;
begin
  E := ErrorOf('SELECT * FROM NO_SUCH');
  try
    Assert.AreEqual(-204, Integer(E.SQLCode));
    Assert.AreEqual('42S02', string(E.SQLState));
    // several codes in one vector, IBErrorCode is the first one
    Assert.AreEqual(Integer(isc_dsql_error), Integer(E.IBErrorCode));
    Assert.IsTrue(E.HasErrorCode(isc_dsql_relation_err));
    Assert.IsTrue(Length(E.ErrorCodes) > 1);
    Assert.Contains(E.Message, 'NO_SUCH');
  finally
    E.Free;
  end;
end;

procedure TStatusVectorTests.CustomException;
var
  E: EFIBError;
begin
  E := ErrorOf('EXECUTE BLOCK AS BEGIN EXCEPTION E_TEST; END');
  try
    Assert.AreEqual('HY000', string(E.SQLState));
    Assert.IsTrue(E.HasErrorCode(isc_except));
    // the first exception of the database has number 1
    Assert.AreEqual(1, Integer(E.ErrorNumber(isc_except)));
    Assert.Contains(E.Message, 'E_TEST');
    Assert.Contains(E.Message, 'Custom text');
  finally
    E.Free;
  end;
end;

procedure TStatusVectorTests.UpdateConflict;
var
  Other: TFIBTransaction;
  Query: TFIBQuery;
  E: EFIBError;
begin
  Other := TFIBTransaction.Create(nil);
  Query := TFIBQuery.Create(nil);
  try
    Other.DefaultDatabase := Database;
    Query.Database := Database;
    Query.Transaction := Other;
    Query.SQL.Text := 'UPDATE ITEMS SET NAME = ''a''';
    Other.StartTransaction;
    Query.ExecQuery;
    E := ErrorOf('UPDATE ITEMS SET NAME = ''b''');
    try
      Assert.IsTrue(E.HasErrorCode(isc_update_conflict));
    finally
      E.Free;
    end;
  finally
    Query.Free;
    Other.Free;
  end;
end;

procedure TStatusVectorTests.LoginFailure;
var
  Other: TFIBDatabase;
  E: EFIBError;
begin
  Other := TFIBDatabase.Create(nil);
  UseTestAPI(Other);
  try
    Other.DBName := Database.DBName;
    Other.LibraryName := Database.LibraryName;
    Other.ConnectParams.UserName := Database.ConnectParams.UserName;
    Other.ConnectParams.Password := 'not-' + Database.ConnectParams.Password;
    E := nil;
    try
      Other.Open;
    except
      on EFIBError do
        E := EFIBError(AcquireExceptionObject);
    end;
    Assert.IsNotNull(E);
    try
      Assert.AreEqual('28000', string(E.SQLState));
      Assert.IsTrue(E.HasErrorCode(isc_login));
    finally
      E.Free;
    end;
  finally
    Other.Free;
  end;
end;

procedure TStatusVectorTests.UnicodeTextInMessage;
const
  // a quoted table name with Latvian letters
  Name = 'NAV_'#$0160#$0100'DAS';
var
  E: EFIBError;
begin
  E := ErrorOf('SELECT * FROM "' + Name + '"');
  try
    Assert.Contains(E.Message, Name);
  finally
    E.Free;
  end;
end;

procedure TStatusVectorTests.ClientErrorHasNoServerCodes;
var
  E: EFIBError;
begin
  // leave a server error in the vector first
  ErrorOf('SELECT * FROM NO_SUCH').Free;
  Transaction.Rollback;
  E := nil;
  try
    Transaction.Commit;
  except
    on EFIBClientError do
      E := EFIBError(AcquireExceptionObject);
  end;
  Assert.IsNotNull(E);
  try
    Assert.AreEqual(0, Integer(E.IBErrorCode));
    Assert.AreEqual(0, Integer(Length(E.ErrorCodes)));
  finally
    E.Free;
  end;
end;

procedure TStatusVectorTests.VectorHoldsTheRaisedError;
var
  Code: Integer;
begin
  Code := 0;
  try
    // one client call, so nothing overwrites the vector before the handler
    Transaction.ExecSQLImmediate('DELETE FROM NO_SUCH');
  except
    on E: EFIBError do
    begin
      Code := E.IBErrorCode;
      Assert.AreEqual(Code, Integer(StatusVectorArray^[1]));
      Assert.IsTrue(CheckStatusVector([isc_dsql_relation_err]));
      Assert.IsFalse(CheckStatusVector([isc_login]));
    end;
  end;
  Assert.AreNotEqual(0, Code);
end;

procedure TStatusVectorTests.SuccessfulCallClearsVector;
begin
  Assert.WillRaise(
    procedure
    begin
      Transaction.ExecSQLImmediate('DELETE FROM NO_SUCH');
    end, EFIBInterBaseError);
  Transaction.ExecSQLImmediate('DELETE FROM ITEMS');
  Assert.AreEqual(0, Integer(StatusVectorArray^[1]));
end;

procedure TStatusVectorTests.VectorBelongsToThread;
var
  Thread: TThread;
  InThread: Integer;
begin
  Assert.WillRaise(
    procedure
    begin
      Transaction.ExecSQLImmediate('DELETE FROM NO_SUCH');
    end, EFIBInterBaseError);
  InThread := -1;
  Thread := TThread.CreateAnonymousThread(
    procedure
    begin
      InThread := StatusVectorArray^[1];
    end);
  try
    Thread.FreeOnTerminate := False;
    Thread.Start;
    Thread.WaitFor;
  finally
    Thread.Free;
  end;
  Assert.AreEqual(0, InThread);
  Assert.AreNotEqual(0, Integer(StatusVectorArray^[1]));
end;

procedure TStatusVectorTests.Warning(Sender: TObject; Warning: EFIBServerWarning);
begin
  Inc(FWarningCount);
  FWarningCodes := Length(Warning.ErrorCodes);
  FWarningText := Warning.Message;
end;

procedure TStatusVectorTests.WarningReachesOnWarning;
begin
  Database.OnWarning := Warning;
  // succeeds with a warning: the privilege was never granted
  Run('REVOKE SELECT ON ITEMS FROM USER NOBODY_X');
  Assert.AreEqual(1, FWarningCount);
  Assert.IsTrue(FWarningCodes > 0);
  Assert.Contains(FWarningText, 'NOBODY_X');
end;

initialization
  TDUnitX.RegisterTestFixture(TStatusVectorTests);

end.
