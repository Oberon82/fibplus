unit Test.Transaction;

interface

uses
  System.Classes, DUnitX.TestFramework, Test.Support, FIBDatabase, FIBQuery;

type
  [TestFixture]
  TTransactionTests = class(TDatabaseTestCase)
  private
    FQuery: TFIBQuery;
    FOther: TFIBTransaction;
    FEvents: string;
    // Runs SQL in Tr, which must be active
    procedure Run(Tr: TFIBTransaction; const SQL: string);
    procedure Insert(ID: Integer);
    // Rows seen by a new transaction, so committed rows only
    function Committed: Integer;
    function CountIn(Tr: TFIBTransaction): Integer;
    procedure LogBeforeStart(Sender: TObject);
    procedure LogAfterStart(Sender: TObject);
    procedure LogBeforeEnd(EndingTR: TFIBTransaction; Action: TFIBTransactionAction; Force: Boolean);
    procedure LogAfterEnd(EndingTR: TFIBTransaction; Action: TFIBTransactionAction; Force: Boolean);
  public
    [Setup]
    procedure Setup; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    procedure StartAndCommitChangeState;
    [Test]
    procedure ActiveStartsAndEnds;
    [Test]
    procedure SecondStartRaises;
    [Test]
    procedure EndingInactiveRaises;
    [Test]
    procedure StatementWithoutTransactionRaises;
    [Test]
    procedure CommitRetainingSavesAndStaysActive;
    [Test]
    procedure RollbackRetainingDiscardsAndStaysActive;
    [Test]
    procedure CommitClosesCursor;
    [Test]
    procedure CommitRetainingKeepsCursor;
    [Test]
    procedure SqlCommitStatementCommits;
    [Test]
    procedure RollbackToSavePoint;
    [Test]
    procedure ReleasedSavePointIsGone;
    [Test]
    procedure ExecSQLImmediateRunsInTransaction;
    [Test]
    procedure ChangedParamsLeavePreset;
    [Test]
    procedure ParamsLockedWhileActive;
    [Test]
    procedure ReadOnlyRefusesInsert;
    [Test]
    procedure ReadCommittedSeesNewCommits;
    [Test]
    procedure SnapshotKeepsItsView;
    [Test]
    procedure NoWaitUpdateConflictRaises;
    [Test]
    procedure EventsRunInOrder;
    [Test]
    procedure DisconnectRollsBackByDefault;
    [Test]
    procedure DisconnectCommitsWithTACommit;
    [Test]
    procedure TwoDatabasesCommitTogether;
  end;

implementation

uses
  System.SysUtils, System.Variants, FIB, FIBProps;

procedure TTransactionTests.Setup;
begin
  inherited;
  ExecSQL('CREATE TABLE ITEMS (ID INTEGER NOT NULL PRIMARY KEY, NAME VARCHAR(40))');
  FQuery := TFIBQuery.Create(nil);
  FQuery.Database := Database;
  FQuery.Transaction := Transaction;
  FOther := TFIBTransaction.Create(nil);
  FOther.DefaultDatabase := Database;
  FEvents := '';
end;

procedure TTransactionTests.TearDown;
begin
  FreeAndNil(FQuery);
  FreeAndNil(FOther);
  inherited;
end;

procedure TTransactionTests.Run(Tr: TFIBTransaction; const SQL: string);
var
  Query: TFIBQuery;
begin
  Query := TFIBQuery.Create(nil);
  try
    Query.Database := Database;
    Query.Transaction := Tr;
    Query.SQL.Text := SQL;
    Query.ExecQuery;
  finally
    Query.Free;
  end;
end;

procedure TTransactionTests.Insert(ID: Integer);
begin
  Run(Transaction, 'INSERT INTO ITEMS (ID) VALUES (' + IntToStr(ID) + ')');
end;

function TTransactionTests.Committed: Integer;
begin
  Result := Database.QueryValue('SELECT COUNT(*) FROM ITEMS', 0);
end;

function TTransactionTests.CountIn(Tr: TFIBTransaction): Integer;
begin
  Result := Database.QueryValue('SELECT COUNT(*) FROM ITEMS', 0, Tr);
end;

procedure TTransactionTests.StartAndCommitChangeState;
begin
  Assert.IsFalse(Transaction.InTransaction);
  Transaction.StartTransaction;
  Assert.IsTrue(Transaction.InTransaction);
  Assert.IsTrue(Transaction.TransactionID > 0);
  Transaction.Commit;
  Assert.IsFalse(Transaction.InTransaction);
end;

procedure TTransactionTests.ActiveStartsAndEnds;
begin
  Transaction.Active := True;
  Assert.IsTrue(Transaction.InTransaction);
  Transaction.Active := True;
  Assert.IsTrue(Transaction.InTransaction);
  Transaction.Active := False;
  Assert.IsFalse(Transaction.InTransaction);
end;

procedure TTransactionTests.SecondStartRaises;
begin
  Transaction.StartTransaction;
  Assert.WillRaise(
    procedure
    begin
      Transaction.StartTransaction;
    end, EFIBClientError);
end;

procedure TTransactionTests.EndingInactiveRaises;
begin
  Assert.WillRaise(
    procedure
    begin
      Transaction.Commit;
    end, EFIBClientError);
  Assert.WillRaise(
    procedure
    begin
      Transaction.Rollback;
    end, EFIBClientError);
end;

procedure TTransactionTests.StatementWithoutTransactionRaises;
begin
  Assert.WillRaise(
    procedure
    begin
      Insert(1);
    end, EFIBClientError);
end;

procedure TTransactionTests.CommitRetainingSavesAndStaysActive;
begin
  Transaction.StartTransaction;
  Insert(1);
  Assert.AreEqual(0, Committed);
  Transaction.CommitRetaining;
  Assert.IsTrue(Transaction.InTransaction);
  Assert.AreEqual(1, Committed);
end;

procedure TTransactionTests.RollbackRetainingDiscardsAndStaysActive;
begin
  Transaction.StartTransaction;
  Insert(1);
  Transaction.RollbackRetaining;
  Assert.IsTrue(Transaction.InTransaction);
  Assert.AreEqual(0, CountIn(Transaction));
end;

procedure TTransactionTests.CommitClosesCursor;
begin
  Transaction.StartTransaction;
  Insert(1);
  Insert(2);
  FQuery.SQL.Text := 'SELECT ID FROM ITEMS';
  FQuery.ExecQuery;
  Assert.IsTrue(FQuery.Open);
  Transaction.Commit;
  Assert.IsFalse(FQuery.Open);
end;

procedure TTransactionTests.CommitRetainingKeepsCursor;
begin
  Transaction.StartTransaction;
  Insert(1);
  Insert(2);
  FQuery.SQL.Text := 'SELECT ID FROM ITEMS ORDER BY ID';
  FQuery.ExecQuery;
  Transaction.CommitRetaining;
  Assert.IsTrue(FQuery.Open);
  FQuery.Next;
  Assert.AreEqual(2, FQuery.FieldByName('ID').AsInteger);
end;

procedure TTransactionTests.SqlCommitStatementCommits;
begin
  Transaction.StartTransaction;
  Insert(1);
  FQuery.SQL.Text := 'COMMIT';
  FQuery.ExecQuery;
  Assert.IsFalse(Transaction.InTransaction);
  Assert.AreEqual(1, Committed);
end;

procedure TTransactionTests.RollbackToSavePoint;
begin
  Transaction.StartTransaction;
  Insert(1);
  Transaction.SetSavePoint('SP1');
  Insert(2);
  Transaction.RollBackToSavePoint('SP1');
  Transaction.Commit;
  Assert.AreEqual(1, Committed);
end;

procedure TTransactionTests.ReleasedSavePointIsGone;
begin
  Transaction.StartTransaction;
  Transaction.SetSavePoint('SP1');
  Transaction.ReleaseSavePoint('SP1');
  Assert.WillRaise(
    procedure
    begin
      Transaction.RollBackToSavePoint('SP1');
    end, EFIBInterBaseError);
end;

procedure TTransactionTests.ExecSQLImmediateRunsInTransaction;
begin
  Transaction.StartTransaction;
  Transaction.ExecSQLImmediate('INSERT INTO ITEMS (ID) VALUES (1)');
  Assert.AreEqual(1, CountIn(Transaction));
  Transaction.Rollback;
  Assert.AreEqual(0, Committed);
end;

procedure TTransactionTests.ChangedParamsLeavePreset;
begin
  Assert.IsTrue(Transaction.TPBMode = tpbReadCommitted);
  Assert.AreEqual(4, Integer(Transaction.TRParams.Count));
  Transaction.TRParams.Add('no_auto_undo');
  Assert.IsTrue(Transaction.TPBMode = tpbDefault);
  Assert.AreEqual(5, Integer(Transaction.TRParams.Count));
  Transaction.TPBMode := tpbRepeatableRead;
  Assert.AreEqual(-1, Integer(Transaction.TRParams.IndexOf('no_auto_undo')));
end;

procedure TTransactionTests.ParamsLockedWhileActive;
begin
  Transaction.StartTransaction;
  Assert.WillRaise(
    procedure
    begin
      Transaction.TRParams.Text := 'read';
    end, EFIBClientError);
end;

procedure TTransactionTests.ReadOnlyRefusesInsert;
begin
  Transaction.TRParams.Text := 'read'#13#10'read_committed'#13#10'rec_version';
  Transaction.StartTransaction;
  Assert.WillRaise(
    procedure
    begin
      Insert(1);
    end, EFIBInterBaseError);
end;

procedure TTransactionTests.ReadCommittedSeesNewCommits;
begin
  FOther.StartTransaction;
  Assert.AreEqual(0, CountIn(FOther));
  Transaction.StartTransaction;
  Insert(1);
  Transaction.Commit;
  Assert.AreEqual(1, CountIn(FOther));
end;

procedure TTransactionTests.SnapshotKeepsItsView;
begin
  FOther.TRParams.Text := 'read'#13#10'concurrency';
  FOther.StartTransaction;
  Assert.AreEqual(0, CountIn(FOther));
  Transaction.StartTransaction;
  Insert(1);
  Transaction.Commit;
  Assert.AreEqual(0, CountIn(FOther));
end;

procedure TTransactionTests.NoWaitUpdateConflictRaises;
begin
  ExecSQL('INSERT INTO ITEMS (ID) VALUES (1)');
  Transaction.StartTransaction;
  Run(Transaction, 'UPDATE ITEMS SET NAME = ''a''');
  FOther.StartTransaction;
  Assert.WillRaise(
    procedure
    begin
      Run(FOther, 'UPDATE ITEMS SET NAME = ''b''');
    end, EFIBInterBaseError);
end;

procedure TTransactionTests.LogBeforeStart(Sender: TObject);
begin
  FEvents := FEvents + 'bs;';
end;

procedure TTransactionTests.LogAfterStart(Sender: TObject);
begin
  FEvents := FEvents + 'as;';
end;

procedure TTransactionTests.LogBeforeEnd(EndingTR: TFIBTransaction; Action: TFIBTransactionAction; Force: Boolean);
begin
  FEvents := FEvents + 'be' + IntToStr(Ord(Action)) + ';';
end;

procedure TTransactionTests.LogAfterEnd(EndingTR: TFIBTransaction; Action: TFIBTransactionAction; Force: Boolean);
begin
  FEvents := FEvents + 'ae' + IntToStr(Ord(Action)) + ';';
end;

procedure TTransactionTests.EventsRunInOrder;
var
  Expected: string;
begin
  FOther.BeforeStart := LogBeforeStart;
  FOther.AfterStart := LogAfterStart;
  FOther.BeforeEnd := LogBeforeEnd;
  FOther.AfterEnd := LogAfterEnd;
  FOther.StartTransaction;
  FOther.Commit;
  Expected := Format('bs;as;be%0:d;ae%0:d;', [Ord(TACommit)]);
  Assert.AreEqual(Expected, FEvents);
end;

procedure TTransactionTests.DisconnectRollsBackByDefault;
begin
  Transaction.StartTransaction;
  Insert(1);
  Database.Close;
  Assert.IsFalse(Transaction.InTransaction);
  Database.Open;
  Assert.AreEqual(0, Committed);
end;

procedure TTransactionTests.DisconnectCommitsWithTACommit;
begin
  Transaction.TimeoutAction := TACommit;
  Transaction.StartTransaction;
  Insert(1);
  Database.Close;
  Database.Open;
  Assert.AreEqual(1, Committed);
end;

procedure TTransactionTests.TwoDatabasesCommitTogether;
var
  Second: TFIBDatabase;
  Query: TFIBQuery;
  Index: Integer;
begin
  Second := NewDatabase;
  try
    Index := FOther.AddDatabase(Second);
    Assert.AreEqual(2, Integer(FOther.DatabaseCount));
    Query := TFIBQuery.Create(nil);
    try
      Query.Database := Second;
      Query.Transaction := FOther;
      FOther.StartTransaction;
      Query.SQL.Text := 'CREATE TABLE REMOTE_ITEMS (ID INTEGER)';
      Query.ExecQuery;
      Run(FOther, 'INSERT INTO ITEMS (ID) VALUES (1)');
      FOther.Commit;
    finally
      Query.Free;
    end;
    Assert.AreEqual(1, Committed);
    Assert.AreEqual(0, Integer(Second.QueryValue('SELECT COUNT(*) FROM REMOTE_ITEMS', 0)));
    FOther.RemoveDatabase(Index);
  finally
    if Second.Connected then
      Second.DropDatabase;
    Second.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTransactionTests);

end.
