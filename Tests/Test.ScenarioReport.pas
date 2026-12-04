unit Test.ScenarioReport;

// A report over many accounts which reads while others move money between them. The accounts
// have 100 each, so the total of all of them is 50000 whatever has been moved. The report has
// its own connection, the writer is the connection of the test or a thread

interface

uses
  DUnitX.TestFramework, Test.Support, FIBDatabase, FIBDataSet, Data.DB,
  FIBProps, System.SysUtils, System.Generics.Collections;

type
  [TestFixture]
  TReportScenarioTests = class(TDatabaseTestCase)
  private
    FReport: TFIBDatabase;
    FReportTr: TFIBTransaction;
    FDataSets: TObjectList<TFIBDataSet>;
    FSource: TDataSource;
    function NewDataSet(const SQL: string): TFIBDataSet;
    procedure BeginReport(Mode: TFIBTPBMode);
    // One statement, so that both accounts change together
    procedure Transfer(FromID, ToID, Amount: Integer);
    // The sum of BALANCE of all rows; Meanwhile runs when AfterRows rows have been read
    function Total(DataSet: TFIBDataSet; AfterRows: Integer = 0; const Meanwhile: TProc = nil): Int64;
    function AllAccounts: TFIBDataSet;
    // The total of a branch in the master, and what its detail rows add up to after money has
    // moved from branch 2 to branch 3
    procedure BranchReport(out MasterTotal, DetailTotal: Int64);
    // Opens with psAskRecordCount and compares the count of the server with the rows
    procedure CheckRecordCount(const SQL: string; Expected: Integer);
  public
    [Setup]
    procedure Setup; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    procedure SnapshotTotalIsRightWhileMoneyMoves;
    [Test]
    procedure ReadConsistencyCursorIsRightWhileMoneyMoves;
    [Test]
    procedure SnapshotMasterAndDetailAgree;
    [Test]
    procedure ReadConsistencyMasterAndDetailMayDisagree;
    [Test]
    procedure CommitRetainingKeepsTheSnapshot;
    [Test]
    procedure NewTransactionSeesNewData;
    [Test]
    procedure QueryValueOfDatabaseIsOutsideTheReport;
    [Test]
    procedure LongReportDoesNotBlockWriters;
    [Test]
    procedure UniDirectionalReportIsRight;
    [Test]
    procedure BlobReadLaterBelongsToTheSnapshot;

    [Test]
    procedure ServerRecordCountUsesTheReportTransaction;
    [Test]
    procedure RecordCountOfGroupedReport;
    [Test]
    procedure RecordCountOfJoinWithSameNames;
    [Test]
    procedure RecordCountOfReportEndingWithComment;
    [Test]
    procedure RecordCountOfReportWithCTE;
    [Test]
    procedure RecordCountWithParameter;
    [Test]
    procedure RecordCountOfClosedDataSet;

    [Test]
    procedure ReportsStayRightWhileThreadWrites;
  end;

implementation

uses
  System.Variants, System.Classes, System.SyncObjs, FIBQuery;

const
  Accounts = 500;
  FullTotal = Accounts * 100;

procedure TReportScenarioTests.Setup;
begin
  inherited;
  ExecSQL('CREATE TABLE BRANCHES (ID INTEGER NOT NULL PRIMARY KEY, NAME VARCHAR(20) NOT NULL)');
  ExecSQL('CREATE TABLE ACCOUNTS (ID INTEGER NOT NULL PRIMARY KEY, ' +
    'BRANCH_ID INTEGER NOT NULL REFERENCES BRANCHES (ID), BALANCE INTEGER NOT NULL, ' +
    'NOTE BLOB SUB_TYPE TEXT)');
  ExecSQL('INSERT INTO BRANCHES (ID, NAME) WITH RECURSIVE N AS (SELECT 0 AS I FROM RDB$DATABASE ' +
    'UNION ALL SELECT I + 1 FROM N WHERE I < 4) SELECT I, ''branch '' || I FROM N');
  ExecSQL('INSERT INTO ACCOUNTS (ID, BRANCH_ID, BALANCE, NOTE) WITH RECURSIVE N AS (SELECT 1 AS I FROM RDB$DATABASE ' +
    'UNION ALL SELECT I + 1 FROM N WHERE I < ' + IntToStr(Accounts) + ') ' +
    'SELECT I, MOD(I, 5), 100, ''note '' || I FROM N');

  FDataSets := TObjectList<TFIBDataSet>.Create(True);
  FReport := NewConnection;
  FReportTr := TFIBTransaction.Create(nil);
  FReportTr.DefaultDatabase := FReport;
end;

procedure TReportScenarioTests.TearDown;
begin
  // the detail before its master
  if FDataSets <> nil then
    while FDataSets.Count > 0 do
      FDataSets.Delete(FDataSets.Count - 1);
  FreeAndNil(FDataSets);
  FreeAndNil(FSource);
  if (FReportTr <> nil) and FReportTr.InTransaction then
    FReportTr.Rollback;
  FreeAndNil(FReportTr);
  FreeAndNil(FReport);
  inherited;
end;

function TReportScenarioTests.NewDataSet(const SQL: string): TFIBDataSet;
begin
  Result := TFIBDataSet.Create(nil);
  FDataSets.Add(Result);
  Result.Database := FReport;
  Result.Transaction := FReportTr;
  Result.SelectSQL.Text := SQL;
end;

procedure TReportScenarioTests.BeginReport(Mode: TFIBTPBMode);
begin
  FReportTr.TPBMode := Mode;
  FReportTr.StartTransaction;
end;

procedure TReportScenarioTests.Transfer(FromID, ToID, Amount: Integer);
begin
  ExecSQL(Format('UPDATE ACCOUNTS SET BALANCE = BALANCE + CASE ID WHEN %0:d THEN -%2:d ELSE %2:d END ' +
    'WHERE ID IN (%0:d, %1:d)', [FromID, ToID, Amount]));
end;

function TReportScenarioTests.Total(DataSet: TFIBDataSet; AfterRows: Integer; const Meanwhile: TProc): Int64;
var
  Rows: Integer;
begin
  Result := 0;
  Rows := 0;
  // a unidirectional dataset is read once, from where it opens
  if not DataSet.UniDirectional then
    DataSet.First;
  while not DataSet.Eof do
  begin
    Inc(Result, DataSet.FieldByName('BALANCE').AsInteger);
    Inc(Rows);
    if (Rows = AfterRows) and Assigned(Meanwhile) then
      Meanwhile();
    DataSet.Next;
  end;
end;

function TReportScenarioTests.AllAccounts: TFIBDataSet;
begin
  Result := NewDataSet('SELECT ID, BRANCH_ID, BALANCE, NOTE FROM ACCOUNTS ORDER BY ID');
end;

procedure TReportScenarioTests.SnapshotTotalIsRightWhileMoneyMoves;
var
  Data: TFIBDataSet;
begin
  BeginReport(tpbRepeatableRead);
  Data := AllAccounts;
  Data.Open;
  // from a row which has been read to one which has not
  Assert.AreEqual<Int64>(FullTotal, Total(Data, 10,
    procedure
    begin
      Transfer(1, Accounts, 40);
    end));
  Assert.IsTrue(Data.Locate('ID', Accounts, []));
  Assert.AreEqual(100, Data.FieldByName('BALANCE').AsInteger);
  // opened again in the same transaction
  Data.Close;
  Data.Open;
  Assert.AreEqual(100, Data.FieldByName('BALANCE').AsInteger);
end;

procedure TReportScenarioTests.ReadConsistencyCursorIsRightWhileMoneyMoves;
var
  Data: TFIBDataSet;
begin
  BeginReport(tpbReadConsistency);
  Data := AllAccounts;
  Data.Open;
  Assert.AreEqual<Int64>(FullTotal, Total(Data, 10,
    procedure
    begin
      Transfer(1, Accounts, 40);
    end));
  // a new statement sees the transfer
  Data.Close;
  Data.Open;
  Assert.AreEqual(60, Data.FieldByName('BALANCE').AsInteger);
end;

procedure TReportScenarioTests.BranchReport(out MasterTotal, DetailTotal: Int64);
var
  Master, Detail: TFIBDataSet;
begin
  Master := NewDataSet('SELECT BRANCH_ID, SUM(BALANCE) AS TOTAL FROM ACCOUNTS ' +
    'GROUP BY BRANCH_ID ORDER BY BRANCH_ID');
  FSource := TDataSource.Create(nil);
  FSource.DataSet := Master;
  Detail := NewDataSet('SELECT ID, BALANCE FROM ACCOUNTS WHERE BRANCH_ID = :BRANCH_ID ORDER BY ID');
  Detail.DataSource := FSource;
  Detail.DetailConditions := [dcForceOpen];
  Master.Open;
  Assert.IsTrue(Detail.Active);
  Assert.AreEqual<Int64>(10000, Total(Detail));

  // account 2 is in branch 2, account 3 in branch 3
  Transfer(2, 3, 40);
  Assert.IsTrue(Master.Locate('BRANCH_ID', 3, []));
  MasterTotal := Master.FieldByName('TOTAL').AsLargeInt;
  DetailTotal := Total(Detail);
end;

procedure TReportScenarioTests.SnapshotMasterAndDetailAgree;
var
  MasterTotal, DetailTotal: Int64;
begin
  BeginReport(tpbRepeatableRead);
  BranchReport(MasterTotal, DetailTotal);
  Assert.AreEqual<Int64>(10000, MasterTotal);
  Assert.AreEqual<Int64>(10000, DetailTotal);
end;

procedure TReportScenarioTests.ReadConsistencyMasterAndDetailMayDisagree;
var
  MasterTotal, DetailTotal: Int64;
begin
  BeginReport(tpbReadConsistency);
  BranchReport(MasterTotal, DetailTotal);
  Assert.AreEqual<Int64>(10000, MasterTotal, 'read before the transfer');
  Assert.AreEqual<Int64>(10040, DetailTotal, 'read after it');
end;

procedure TReportScenarioTests.CommitRetainingKeepsTheSnapshot;
var
  Data: TFIBDataSet;
begin
  BeginReport(tpbRepeatableRead);
  Data := AllAccounts;
  Data.RefreshSQL.Text := 'SELECT ID, BRANCH_ID, BALANCE, NOTE FROM ACCOUNTS WHERE ID = :OLD_ID';
  Data.Open;
  Transfer(1, Accounts, 40);
  FReportTr.CommitRetaining;
  Data.Close;
  Data.Open;
  Assert.AreEqual(100, Data.FieldByName('BALANCE').AsInteger);
  Data.Refresh;
  Assert.AreEqual(100, Data.FieldByName('BALANCE').AsInteger);
end;

procedure TReportScenarioTests.NewTransactionSeesNewData;
var
  Data: TFIBDataSet;
begin
  BeginReport(tpbRepeatableRead);
  Data := AllAccounts;
  Data.Open;
  Transfer(1, Accounts, 40);
  FReportTr.Commit;
  Assert.IsFalse(Data.Active, 'closed with its transaction');
  FReportTr.StartTransaction;
  Data.Open;
  Assert.AreEqual(60, Data.FieldByName('BALANCE').AsInteger);
  Assert.AreEqual<Int64>(FullTotal, Total(Data));
end;

procedure TReportScenarioTests.QueryValueOfDatabaseIsOutsideTheReport;
const
  SQL = 'SELECT BALANCE FROM ACCOUNTS WHERE ID = 1';
begin
  BeginReport(tpbRepeatableRead);
  Assert.AreEqual('100', VarToStr(FReport.QueryValue(SQL, 0, FReportTr)));
  Transfer(1, Accounts, 40);
  Assert.AreEqual('60', VarToStr(FReport.QueryValue(SQL, 0)), 'without a transaction');
  Assert.AreEqual('100', VarToStr(FReport.QueryValue(SQL, 0, FReportTr)), 'in the report transaction');
  Assert.IsTrue(FReportTr.InTransaction, 'which stays as it was');
end;

procedure TReportScenarioTests.LongReportDoesNotBlockWriters;
var
  Data: TFIBDataSet;
begin
  FReportTr.TRParams.Text := 'read' + sLineBreak + 'concurrency';
  FReportTr.StartTransaction;
  Data := AllAccounts;
  Data.Open;
  ExecSQL('UPDATE ACCOUNTS SET BALANCE = BALANCE + 1');
  Assert.AreEqual<Int64>(FullTotal, Total(Data));
  Assert.AreEqual(IntToStr(FullTotal + Accounts), VarToStr(Database.QueryValue('SELECT SUM(BALANCE) FROM ACCOUNTS', 0)));
end;

procedure TReportScenarioTests.UniDirectionalReportIsRight;
var
  Data: TFIBDataSet;
begin
  BeginReport(tpbRepeatableRead);
  Data := AllAccounts;
  Data.UniDirectional := True;
  Data.Open;
  Assert.AreEqual<Int64>(FullTotal, Total(Data, 10,
    procedure
    begin
      Transfer(1, Accounts, 40);
    end));
end;

// A BLOB is read when its field is first used, long after the row
procedure TReportScenarioTests.BlobReadLaterBelongsToTheSnapshot;
var
  Data: TFIBDataSet;
begin
  BeginReport(tpbRepeatableRead);
  Data := AllAccounts;
  Data.Open;
  Data.FetchAll;
  ExecSQL('UPDATE ACCOUNTS SET NOTE = ''changed''');
  Assert.IsTrue(Data.Locate('ID', 300, []));
  Assert.AreEqual('note 300', Data.FieldByName('NOTE').AsString);
end;

procedure TReportScenarioTests.ServerRecordCountUsesTheReportTransaction;
var
  Data: TFIBDataSet;
begin
  BeginReport(tpbRepeatableRead);
  Data := AllAccounts;
  Data.PrepareOptions := Data.PrepareOptions + [psAskRecordCount];
  Data.Open;
  Assert.AreEqual(Accounts, Data.AllRecordCount);
  ExecSQL('INSERT INTO ACCOUNTS (ID, BRANCH_ID, BALANCE) VALUES (1000, 0, 0)');
  Assert.AreEqual(Accounts, Data.RecordCountFromSrv);
  Data.FetchAll;
  Assert.AreEqual(Accounts, Integer(Data.RecordCount));
end;

procedure TReportScenarioTests.CheckRecordCount(const SQL: string; Expected: Integer);
var
  Data: TFIBDataSet;
begin
  BeginReport(tpbRepeatableRead);
  Data := NewDataSet(SQL);
  Data.PrepareOptions := Data.PrepareOptions + [psAskRecordCount];
  Data.Open;
  Assert.AreEqual(Expected, Data.AllRecordCount, 'count of the server');
  Data.FetchAll;
  Assert.AreEqual(Expected, Integer(Data.RecordCount), 'rows');
end;

// the sum has no name of its own
procedure TReportScenarioTests.RecordCountOfGroupedReport;
begin
  CheckRecordCount('SELECT BRANCH_ID, SUM(BALANCE) FROM ACCOUNTS GROUP BY BRANCH_ID', 5);
end;

procedure TReportScenarioTests.RecordCountOfJoinWithSameNames;
begin
  CheckRecordCount('SELECT A.ID, B.ID, B.NAME FROM ACCOUNTS A JOIN BRANCHES B ON B.ID = A.BRANCH_ID', Accounts);
end;

procedure TReportScenarioTests.RecordCountOfReportEndingWithComment;
begin
  CheckRecordCount('SELECT ID, BALANCE FROM ACCOUNTS ORDER BY ID -- all of them', Accounts);
end;

procedure TReportScenarioTests.RecordCountOfReportWithCTE;
begin
  CheckRecordCount('WITH T AS (SELECT BRANCH_ID, SUM(BALANCE) AS TOTAL FROM ACCOUNTS GROUP BY BRANCH_ID) ' +
    'SELECT BRANCH_ID, TOTAL FROM T ORDER BY BRANCH_ID', 5);
end;

procedure TReportScenarioTests.RecordCountWithParameter;
var
  Data: TFIBDataSet;
begin
  BeginReport(tpbRepeatableRead);
  Data := NewDataSet('SELECT ID, ID, BALANCE * 2 FROM ACCOUNTS WHERE BRANCH_ID = :BRANCH');
  Data.PrepareOptions := Data.PrepareOptions + [psAskRecordCount];
  Data.ParamByName('BRANCH').AsInteger := 1;
  Data.Open;
  Assert.AreEqual(100, Data.AllRecordCount);
  Data.Close;
  Data.ParamByName('BRANCH').AsInteger := 9;
  Data.Open;
  Assert.AreEqual(0, Data.AllRecordCount);
end;

// asked for by the application, before the dataset has ever been opened
procedure TReportScenarioTests.RecordCountOfClosedDataSet;
var
  Data: TFIBDataSet;
begin
  BeginReport(tpbRepeatableRead);
  Data := NewDataSet('SELECT BRANCH_ID, SUM(BALANCE) FROM ACCOUNTS GROUP BY BRANCH_ID');
  Assert.AreEqual(5, Data.RecordCountFromSrv);
  Assert.IsFalse(Data.Active);
  Data.Open;
  Data.FetchAll;
  Assert.AreEqual(5, Integer(Data.RecordCount));
end;

procedure TReportScenarioTests.ReportsStayRightWhileThreadWrites;
var
  Writer: TFIBDatabase;
  Thread: TThread;
  Stop: TEvent;
  Written: Integer;
  Failure: string;
  Data: TFIBDataSet;
  i, Before: Integer;
  Waited: Integer;
begin
  Written := 0;
  Failure := '';
  Data := AllAccounts;
  Stop := TEvent.Create(nil, True, False, '');
  Writer := NewConnection;
  try
    Thread := TThread.CreateAnonymousThread(
      procedure
      var
        Tr: TFIBTransaction;
        Query: TFIBQuery;
        FromID: Integer;
      begin
        try
          Tr := TFIBTransaction.Create(nil);
          Query := TFIBQuery.Create(nil);
          try
            Tr.DefaultDatabase := Writer;
            Query.Database := Writer;
            Query.Transaction := Tr;
            FromID := 0;
            while Stop.WaitFor(0) <> wrSignaled do
            begin
              FromID := FromID mod Accounts + 1;
              Tr.StartTransaction;
              Query.SQL.Text := Format('UPDATE ACCOUNTS SET BALANCE = BALANCE + CASE ID WHEN %0:d THEN -1 ELSE 1 END ' +
                'WHERE ID IN (%0:d, %1:d)', [FromID, Accounts + 1 - FromID]);
              Query.ExecQuery;
              Tr.Commit;
              TInterlocked.Increment(Written);
            end;
          finally
            Query.Free;
            Tr.Free;
          end;
        except
          on E: Exception do
            Failure := E.ClassName + ': ' + E.Message;
        end;
      end);
    Thread.FreeOnTerminate := False;
    Thread.Start;
    try
      Waited := 0;
      while (Written = 0) and (Waited < 5000) do
      begin
        Sleep(10);
        Inc(Waited, 10);
      end;
      Before := Written;
      for i := 1 to 20 do
      begin
        BeginReport(tpbRepeatableRead);
        Data.Open;
        Assert.AreEqual<Int64>(FullTotal, Total(Data), 'report ' + IntToStr(i));
        Data.Close;
        FReportTr.Commit;
      end;
      Assert.IsTrue(Written > Before, 'the writer did not write during the reports');
    finally
      Stop.SetEvent;
      Thread.WaitFor;
      Thread.Free;
    end;
    Assert.AreEqual('', Failure);
  finally
    Writer.Free;
    Stop.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TReportScenarioTests);

end.
