unit Test.Connection;

// The connection itself: cancelling a running call, statement timeouts, session settings,
// a lost or dropped attachment, and the information not covered by Test.DatabaseInfo

interface

uses
  System.SysUtils, System.Classes, DUnitX.TestFramework, Test.Support, FIB, FIBDatabase, FIBQuery;

type
  [TestFixture]
  TConnectionTests = class(TDatabaseTestCase)
  private
    FLostCount: Integer;
    FLostAction: TFIBLostConnectAction;
    FLostRaise: Boolean;
    procedure OnLost(ADatabase: TFIBDatabase; E: EFIBError; var Actions: TFIBLostConnectAction;
      var DoRaise: Boolean);
    // The error raised by Work; fails the test when there is none
    procedure CatchError(const Work: TProc; out Code: Integer; out IsTimeout: Boolean);
    // Runs a procedure which loops Count times, in Transaction
    procedure Spin(Count: Int64; Timeout: Cardinal = 0);
    // The connection is usable again for TearDown
    procedure Reconnect;
    function Number(const SQL: string): Int64;
    procedure CheckCounts(Counts: TStrings; const Name: string);
  public
    [Setup]
    procedure Setup; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    procedure RaiseCancelOperationsStopsStatement;
    [Test]
    procedure RaiseCancelOperationsWhenIdleDoesNothing;
    [Test]
    procedure DisableCancelOperationsKeepsStatementRunning;
    [Test]
    procedure CancelOperationFB21StopsStatement;

    [Test]
    procedure QueryStatementTimeout;
    [Test]
    procedure TimeoutSetAfterPrepare;
    [Test]
    procedure DataSetStatementTimeout;
    [Test]
    procedure SessionStatementTimeout;
    [Test]
    procedure NoStatementTimeoutOverridesSession;

    [Test]
    procedure SessionValuesAppliedOnConnect;
    [Test]
    procedure SessionValuesChangedWhileConnected;
    [Test]
    procedure SessionApplySendsValuesAgain;
    [Test]
    procedure SessionAssign;
    [Test]
    procedure RejectedSessionValueDropsAttachment;

    [Test]
    procedure ExTestConnectedClosesLostConnection;
    [Test]
    procedure LostConnectionEndsTransaction;
    [Test]
    procedure LostConnectionClosesOpenQuery;
    [Test]
    procedure TestConnectedClosesLostConnection;
    [Test]
    procedure LostConnectionIgnored;
    [Test]
    procedure LostConnectionRaisesWhenAsked;

    [Test]
    procedure ClientVersionParts;
    [Test]
    procedure GarbageCollectionCounts;
    [Test]
    procedure WALValuesCanBeRead;
  end;

implementation

uses
  FIBDataSet, IB_ErrorCodes, IB_Externals;

const
  // Long enough to be cancelled, short enough to end if cancelling does not work
  LongSpin = 200000000;

procedure TConnectionTests.Setup;
begin
  inherited;
  ExecSQL('CREATE TABLE ITEMS (ID INTEGER NOT NULL PRIMARY KEY)');
  ExecSQL('CREATE PROCEDURE SPIN (N BIGINT) AS DECLARE I BIGINT = 0; ' +
    'BEGIN WHILE (I < N) DO I = I + 1; END');
  ExecSQL('CREATE PROCEDURE SPIN_ROW (N BIGINT) RETURNS (R BIGINT) AS DECLARE I BIGINT = 0; ' +
    'BEGIN WHILE (I < N) DO I = I + 1; R = I; SUSPEND; END');
  FLostCount := 0;
  FLostAction := laCloseConnect;
  FLostRaise := False;
end;

procedure TConnectionTests.TearDown;
begin
  inherited;
end;

procedure TConnectionTests.OnLost(ADatabase: TFIBDatabase; E: EFIBError; var Actions: TFIBLostConnectAction;
  var DoRaise: Boolean);
begin
  Inc(FLostCount);
  Actions := FLostAction;
  DoRaise := FLostRaise;
end;

procedure TConnectionTests.CatchError(const Work: TProc; out Code: Integer; out IsTimeout: Boolean);
var
  Raised: Boolean;
begin
  Raised := False;
  Code := 0;
  IsTimeout := False;
  try
    Work();
  except
    on E: EFIBError do
    begin
      Raised := True;
      Code := E.IBErrorCode;
      IsTimeout := E.IsStatementTimeout;
    end;
  end;
  Assert.IsTrue(Raised, 'no error was raised');
end;

procedure TConnectionTests.Spin(Count: Int64; Timeout: Cardinal);
var
  Query: TFIBQuery;
begin
  Query := TFIBQuery.Create(nil);
  try
    Query.Database := Database;
    Query.Transaction := Transaction;
    Query.SQL.Text := 'EXECUTE PROCEDURE SPIN(' + IntToStr(Count) + ')';
    Query.StatementTimeout := Timeout;
    if not Transaction.InTransaction then
      Transaction.StartTransaction;
    Query.ExecQuery;
  finally
    Query.Free;
  end;
end;

procedure TConnectionTests.Reconnect;
begin
  Database.OnLostConnect := nil;
  Database.ForceClose;
  Database.Open;
end;

function TConnectionTests.Number(const SQL: string): Int64;
begin
  Result := Database.QueryValue(SQL, 0);
end;

procedure TConnectionTests.RaiseCancelOperationsStopsStatement;
var
  Code: Integer;
  IsTimeout: Boolean;
begin
  Database.EnableCancelOperations;
  RunWhileCancelling(
    procedure
    begin
      CatchError(
        procedure
        begin
          Spin(LongSpin);
        end, Code, IsTimeout);
    end,
    procedure
    begin
      Database.RaiseCancelOperations;
    end);
  Assert.AreEqual(Integer(isc_cancelled), Code);
  Assert.IsFalse(IsTimeout);
  // the connection stays usable
  Assert.AreEqual(Int64(1), Number('SELECT 1 FROM RDB$DATABASE'));
end;

procedure TConnectionTests.RaiseCancelOperationsWhenIdleDoesNothing;
begin
  Database.RaiseCancelOperations;
  Assert.AreEqual(Int64(1), Number('SELECT 1 FROM RDB$DATABASE'));
end;

procedure TConnectionTests.DisableCancelOperationsKeepsStatementRunning;
begin
  Database.DisableCancelOperations;
  try
    // an exception here means that the statement was cancelled
    RunWhileCancelling(
      procedure
      begin
        Spin(20000000);
      end,
      procedure
      begin
        Database.RaiseCancelOperations;
      end);
  finally
    Database.EnableCancelOperations;
  end;
  Assert.IsTrue(Transaction.InTransaction);
end;

procedure TConnectionTests.CancelOperationFB21StopsStatement;
var
  Code: Integer;
  IsTimeout: Boolean;
begin
  Assert.IsTrue(Database.CanCancelOperationFB21);
  RunWhileCancelling(
    procedure
    begin
      CatchError(
        procedure
        begin
          Spin(LongSpin);
        end, Code, IsTimeout);
    end,
    procedure
    begin
      Database.CancelOperationFB21;
    end);
  Assert.AreEqual(Integer(isc_cancelled), Code);
end;

procedure TConnectionTests.QueryStatementTimeout;
var
  Code: Integer;
  IsTimeout: Boolean;
begin
  Assert.IsTrue(Database.Capabilities.StatementTimeout, 'the client or server has no statement timeout');
  CatchError(
    procedure
    begin
      Spin(LongSpin, 200);
    end, Code, IsTimeout);
  Assert.AreEqual(Integer(isc_cancelled), Code);
  Assert.IsTrue(IsTimeout);
end;

procedure TConnectionTests.TimeoutSetAfterPrepare;
var
  Query: TFIBQuery;
  Code: Integer;
  IsTimeout: Boolean;
begin
  Query := TFIBQuery.Create(nil);
  try
    Query.Database := Database;
    Query.Transaction := Transaction;
    Query.SQL.Text := 'EXECUTE PROCEDURE SPIN(' + IntToStr(LongSpin) + ')';
    Transaction.StartTransaction;
    Query.Prepare;
    Query.StatementTimeout := 200;
    CatchError(
      procedure
      begin
        Query.ExecQuery;
      end, Code, IsTimeout);
    Assert.IsTrue(IsTimeout);
  finally
    Query.Free;
  end;
end;

procedure TConnectionTests.DataSetStatementTimeout;
var
  DataSet: TFIBDataSet;
  Code: Integer;
  IsTimeout: Boolean;
begin
  DataSet := TFIBDataSet.Create(nil);
  try
    DataSet.Database := Database;
    DataSet.Transaction := Transaction;
    DataSet.SelectSQL.Text := 'SELECT R FROM SPIN_ROW(' + IntToStr(LongSpin) + ')';
    DataSet.StatementTimeout := 200;
    Transaction.StartTransaction;
    CatchError(
      procedure
      begin
        DataSet.Open;
      end, Code, IsTimeout);
    Assert.IsTrue(IsTimeout);
  finally
    DataSet.Free;
  end;
end;

procedure TConnectionTests.SessionStatementTimeout;
var
  Code: Integer;
  IsTimeout: Boolean;
begin
  Database.Session.StatementTimeout := 200;
  CatchError(
    procedure
    begin
      Spin(LongSpin);
    end, Code, IsTimeout);
  Assert.IsTrue(IsTimeout);
  Database.Session.StatementTimeout := 0;
end;

procedure TConnectionTests.NoStatementTimeoutOverridesSession;
begin
  Database.Session.StatementTimeout := 200;
  // runs longer than the session value
  Spin(20000000, FIBNoStatementTimeout);
  Database.Session.StatementTimeout := 0;
  Assert.IsTrue(Transaction.InTransaction);
end;

procedure TConnectionTests.SessionValuesAppliedOnConnect;
begin
  Database.Close;
  Database.Session.StatementTimeout := 60000;
  Database.Session.IdleTimeout := 600;
  Database.Open;
  Assert.AreEqual(60000, Integer(Database.Session.ActualStatementTimeout));
  Assert.AreEqual(600, Integer(Database.Session.ActualIdleTimeout));
end;

procedure TConnectionTests.SessionValuesChangedWhileConnected;
begin
  Assert.IsTrue(Database.Capabilities.SessionTimeouts);
  Assert.AreEqual(0, Integer(Database.Session.ActualStatementTimeout));
  Database.Session.StatementTimeout := 50000;
  Database.Session.IdleTimeout := 500;
  Assert.AreEqual(50000, Integer(Database.Session.ActualStatementTimeout));
  Assert.AreEqual(500, Integer(Database.Session.ActualIdleTimeout));
  Database.Session.StatementTimeout := 0;
  Database.Session.IdleTimeout := 0;
  Assert.AreEqual(0, Integer(Database.Session.ActualStatementTimeout));
  Assert.AreEqual(0, Integer(Database.Session.ActualIdleTimeout));
end;

procedure TConnectionTests.SessionApplySendsValuesAgain;
begin
  Database.Session.StatementTimeout := 40000;
  Database.Execute('SET STATEMENT TIMEOUT 0');
  Assert.AreEqual(0, Integer(Database.Session.ActualStatementTimeout));
  Database.Session.Apply;
  Assert.AreEqual(40000, Integer(Database.Session.ActualStatementTimeout));
end;

procedure TConnectionTests.SessionAssign;
var
  Other: TFIBDatabase;
begin
  Other := TFIBDatabase.Create(nil);
  try
    Other.Session.StatementTimeout := 1000;
    Other.Session.IdleTimeout := 100;
    Database.Session.Assign(Other.Session);
    Assert.AreEqual(1000, Integer(Database.Session.ActualStatementTimeout));
    Assert.AreEqual(100, Integer(Database.Session.ActualIdleTimeout));
  finally
    Other.Free;
  end;
end;

procedure TConnectionTests.RejectedSessionValueDropsAttachment;
begin
  Database.Close;
  // more than the 32 bits the server accepts, so SET STATEMENT TIMEOUT fails right after attaching
  Database.Session.StatementTimeout := 4000000000;
  try
    Assert.WillRaise(
      procedure
      begin
        Database.Open;
      end, EFIBInterBaseError);
    Assert.IsFalse(Database.Connected);
    Assert.IsTrue(Database.Handle = nil, 'the handle was kept');
    Database.Open(False);
    Assert.IsFalse(Database.Connected);
  finally
    Database.Session.StatementTimeout := 0;
    Database.Open;
  end;
  Assert.AreEqual(Int64(1), Number('SELECT COUNT(*) FROM MON$ATTACHMENTS WHERE MON$SYSTEM_FLAG = 0'),
    'a dropped attachment is still on the server');
end;

procedure TConnectionTests.ExTestConnectedClosesLostConnection;
begin
  Database.OnLostConnect := OnLost;
  Assert.IsTrue(Database.ExTestConnected(laCloseConnect));
  Assert.AreEqual(0, FLostCount);
  KillAttachment;
  try
    Assert.IsFalse(Database.ExTestConnected(laCloseConnect));
    Assert.AreEqual(1, FLostCount);
    Assert.IsFalse(Database.Connected);
    Database.Open;
    Assert.AreEqual(Int64(1), Number('SELECT 1 FROM RDB$DATABASE'));
  finally
    Reconnect;
  end;
end;

procedure TConnectionTests.LostConnectionEndsTransaction;
var
  Query: TFIBQuery;
begin
  Query := TFIBQuery.Create(nil);
  try
    Query.Database := Database;
    Query.Transaction := Transaction;
    Query.SQL.Text := 'INSERT INTO ITEMS (ID) VALUES (1)';
    Transaction.StartTransaction;
    Query.ExecQuery;
    KillAttachment;
    try
      Database.ExTestConnected(laCloseConnect);
      Assert.IsFalse(Transaction.InTransaction);
    finally
      Reconnect;
    end;
  finally
    Query.Free;
  end;
  Assert.AreEqual(Int64(0), Number('SELECT COUNT(*) FROM ITEMS'));
end;

procedure TConnectionTests.LostConnectionClosesOpenQuery;
var
  Query: TFIBQuery;
begin
  Query := TFIBQuery.Create(nil);
  try
    Query.Database := Database;
    Query.Transaction := Transaction;
    Query.SQL.Text := 'SELECT RDB$RELATION_ID FROM RDB$RELATIONS';
    Transaction.StartTransaction;
    Query.ExecQuery;
    Assert.IsTrue(Query.Open);
    KillAttachment;
    try
      Database.ExTestConnected(laCloseConnect);
      Assert.IsFalse(Query.Open);
      Assert.IsFalse(Query.Prepared);
      // the same query works after reconnecting
      Database.Open;
      Transaction.StartTransaction;
      Query.ExecQuery;
      Assert.IsFalse(Query.Eof);
      Query.Close;
      Transaction.Commit;
    finally
      Reconnect;
    end;
  finally
    Query.Free;
  end;
end;

procedure TConnectionTests.TestConnectedClosesLostConnection;
begin
  Assert.IsTrue(Database.TestConnected);
  KillAttachment;
  try
    Assert.IsFalse(Database.TestConnected);
    Assert.IsFalse(Database.Connected);
  finally
    Reconnect;
  end;
end;

procedure TConnectionTests.LostConnectionIgnored;
begin
  Database.OnLostConnect := OnLost;
  FLostAction := laIgnore;
  KillAttachment;
  try
    Assert.IsFalse(Database.ExTestConnected(laCloseConnect));
    Assert.AreEqual(1, FLostCount);
    Assert.IsTrue(Database.Connected);
    Assert.AreNotEqual(0, Integer(Database.PingAttachment));
  finally
    Reconnect;
  end;
end;

procedure TConnectionTests.LostConnectionRaisesWhenAsked;
begin
  Database.OnLostConnect := OnLost;
  FLostRaise := True;
  KillAttachment;
  try
    Assert.WillRaiseAny(
      procedure
      begin
        Database.ExTestConnected(laCloseConnect);
      end);
    Assert.IsFalse(Database.Connected);
  finally
    Reconnect;
  end;
end;

// The API version of the client, 6.3 since Firebird 3
procedure TConnectionTests.ClientVersionParts;
begin
  Assert.AreEqual(6, Integer(Database.ClientMajorVersion));
  Assert.AreEqual(3, Integer(Database.ClientMinorVersion));
end;

// Each line is "relation id=count"
procedure TConnectionTests.CheckCounts(Counts: TStrings; const Name: string);
var
  i: Integer;
begin
  Assert.IsTrue(Counts <> nil, Name);
  for i := 0 to Counts.Count - 1 do
  begin
    Assert.IsTrue(StrToIntDef(Counts.Names[i], -1) >= 0, Name + ': ' + Counts[i]);
    Assert.IsTrue(StrToIntDef(Counts.ValueFromIndex[i], -1) >= 0, Name + ': ' + Counts[i]);
  end;
end;

// When the server collects garbage is not predictable, so only the form of the answer is checked
procedure TConnectionTests.GarbageCollectionCounts;
begin
  ExecSQL('INSERT INTO ITEMS (ID) VALUES (1)');
  ExecSQL('UPDATE ITEMS SET ID = 2');
  Number('SELECT COUNT(*) FROM ITEMS');
  ExecSQL('DELETE FROM ITEMS');
  Number('SELECT COUNT(*) FROM ITEMS');
  CheckCounts(Database.BackoutCount, 'BackoutCount');
  CheckCounts(Database.PurgeCount, 'PurgeCount');
  CheckCounts(Database.ExpungeCount, 'ExpungeCount');
end;

// Firebird has no write ahead log, so there are no values to compare with: reading must not fail
procedure TConnectionTests.WALValuesCanBeRead;
var
  Value: Long;
  Text: string;
begin
  Value := Database.LogFile;
  Text := Database.CurLogFileName;
  Value := Database.CurLogPartitionOffset;
  Value := Database.NumWALBuffers;
  Value := Database.WALBufferSize;
  Value := Database.WALCheckpointLength;
  Value := Database.WALCurCheckpointInterval;
  Text := Database.WALPrvCheckpointFilename;
  Value := Database.WALPrvCheckpointPartOffset;
  Value := Database.WALGroupCommitWaitUSecs;
  Value := Database.WALNumIO;
  Value := Database.WALAverageIOSize;
  Value := Database.WALNumCommits;
  Value := Database.WALAverageGroupCommitSize;
  Assert.IsTrue(Database.Connected);
  Assert.AreEqual(1, Integer(Database.QueryValue('SELECT 1 FROM RDB$DATABASE', 0)));
end;

initialization
  TDUnitX.RegisterTestFixture(TConnectionTests);

end.
