unit Test.ErrorPaths;

// What the error events of datasets and queries get, and what their answers do.

interface

uses
  System.SysUtils, Data.DB, DUnitX.TestFramework, Test.Support, FIB, FIBDatabase, FIBQuery, FIBDataSet;

type
  [TestFixture]
  TErrorPathTests = class(TDatabaseTestCase)
  private
    FDataSet: TFIBDataSet;
    FQuery: TFIBQuery;
    // holds a row lock in the lock tests
    FOther: TFIBTransaction;
    FCalls: Integer;
    FSQLCode: Integer;
    FAction: TDataAction;
    FUpdateAction: TFIBUpdateAction;
    FLockStatus: TFIBLockStatus;
    FEvents: string;
    procedure DataError(DataSet: TDataSet; E: EDatabaseError; var Action: TDataAction);
    procedure FixKeyAndRetry(DataSet: TDataSet; E: EDatabaseError; var Action: TDataAction);
    procedure HandleLockError(DataSet: TDataSet; LockError: TFIBLockStatus; var ErrorMessage: string;
      var Action: TDataAction);
    procedure ReleaseLockAndRetry(DataSet: TDataSet; LockError: TFIBLockStatus; var ErrorMessage: string;
      var Action: TDataAction);
    procedure UpdateError(DataSet: TDataSet; E: EFIBError; UpdateKind: TUpdateKind;
      var UpdateAction: TFIBUpdateAction);
    procedure UpdateRecord(DataSet: TDataSet; UpdateKind: TUpdateKind; var UpdateAction: TFIBUpdateAction);
    procedure ExecuteError(Sender: TFIBQuery; E: EFIBError; var Action: TDataAction);
    procedure Ending(Sender: TObject);
    procedure Ended(Sender: TObject);
    procedure LockFirstRow(const SQL: string);
    procedure InsertDuplicate;
    procedure ApplyTwoInserts;
    function Count(const Condition: string): Integer;
  public
    [Setup]
    procedure Setup; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    procedure PostErrorGetsServerError;
    [Test]
    procedure PostErrorFailRaisesServerError;
    [Test]
    procedure PostErrorRetryPostsAgain;
    [Test]
    procedure DeleteErrorKeepsRecord;
    [Test]
    procedure LockErrorOfLockedRow;
    [Test]
    procedure LockErrorRetryLocksRow;
    [Test]
    procedure LockOfDeletedRow;
    [Test]
    procedure UpdateErrorSkipAppliesTheRest;
    [Test]
    procedure UpdateErrorFailRaises;
    [Test]
    procedure UpdateErrorAbort;
    [Test]
    procedure UpdateRecordAppliedRunsNoSQL;
    [Test]
    procedure UpdateRecordSkipKeepsPending;
    [Test]
    procedure ExecuteErrorRetryRunsAgain;
    [Test]
    procedure QueryTransactionEvents;
    [Test]
    procedure DataSetTransactionEvents;
  end;

implementation

uses
  System.Variants, FIBProps;

const
  DuplicateKey = -803;
  ForeignKey = -530;

procedure TErrorPathTests.Setup;
begin
  inherited;
  ExecSQL('CREATE TABLE ITEMS (ID INTEGER NOT NULL PRIMARY KEY, NAME VARCHAR(40))');
  ExecSQL('CREATE TABLE PARTS (ITEM_ID INTEGER REFERENCES ITEMS (ID))');
  ExecSQL('INSERT INTO ITEMS (ID, NAME) VALUES (1, ''one'')');
  ExecSQL('INSERT INTO PARTS (ITEM_ID) VALUES (1)');

  FCalls := 0;
  FSQLCode := 0;
  FEvents := '';
  FAction := daAbort;
  FLockStatus := lsSuccess;

  FQuery := TFIBQuery.Create(nil);
  FQuery.Database := Database;
  FQuery.Transaction := Transaction;

  FOther := TFIBTransaction.Create(nil);
  FOther.DefaultDatabase := Database;

  FDataSet := TFIBDataSet.Create(nil);
  FDataSet.Database := Database;
  FDataSet.Transaction := Transaction;
  FDataSet.UpdateTransaction := Transaction;
  FDataSet.SelectSQL.Text := 'SELECT ID, NAME FROM ITEMS ORDER BY ID';
  FDataSet.InsertSQL.Text := 'INSERT INTO ITEMS (ID, NAME) VALUES (:ID, :NAME)';
  FDataSet.UpdateSQL.Text := 'UPDATE ITEMS SET NAME = :NAME WHERE ID = :OLD_ID';
  FDataSet.DeleteSQL.Text := 'DELETE FROM ITEMS WHERE ID = :OLD_ID';
  FDataSet.RefreshSQL.Text := 'SELECT ID, NAME FROM ITEMS WHERE ID = :OLD_ID';
  Transaction.StartTransaction;
end;

procedure TErrorPathTests.TearDown;
begin
  FreeAndNil(FDataSet);
  FreeAndNil(FQuery);
  if (FOther <> nil) and FOther.InTransaction then
    FOther.Rollback;
  FreeAndNil(FOther);
  inherited;
end;

procedure TErrorPathTests.DataError(DataSet: TDataSet; E: EDatabaseError; var Action: TDataAction);
begin
  Inc(FCalls);
  if E is EFIBInterBaseError then
    FSQLCode := EFIBInterBaseError(E).SQLCode;
  Action := FAction;
end;

procedure TErrorPathTests.FixKeyAndRetry(DataSet: TDataSet; E: EDatabaseError; var Action: TDataAction);
begin
  Inc(FCalls);
  // a second failure must not retry for ever
  if FCalls > 1 then
    Action := daAbort
  else
  begin
    DataSet.FieldByName('ID').AsInteger := 2;
    Action := daRetry;
  end;
end;

procedure TErrorPathTests.HandleLockError(DataSet: TDataSet; LockError: TFIBLockStatus; var ErrorMessage: string;
  var Action: TDataAction);
begin
  Inc(FCalls);
  FLockStatus := LockError;
  Action := daAbort;
end;

procedure TErrorPathTests.ReleaseLockAndRetry(DataSet: TDataSet; LockError: TFIBLockStatus;
  var ErrorMessage: string; var Action: TDataAction);
begin
  Inc(FCalls);
  if FCalls > 1 then
    Action := daAbort
  else
  begin
    FOther.Rollback;
    Action := daRetry;
  end;
end;

procedure TErrorPathTests.UpdateError(DataSet: TDataSet; E: EFIBError; UpdateKind: TUpdateKind;
  var UpdateAction: TFIBUpdateAction);
begin
  Inc(FCalls);
  if E is EFIBInterBaseError then
    FSQLCode := EFIBInterBaseError(E).SQLCode;
  if UpdateKind <> ukInsert then
    FEvents := FEvents + 'wrong kind';
  UpdateAction := FUpdateAction;
end;

procedure TErrorPathTests.UpdateRecord(DataSet: TDataSet; UpdateKind: TUpdateKind;
  var UpdateAction: TFIBUpdateAction);
begin
  Inc(FCalls);
  UpdateAction := FUpdateAction;
end;

procedure TErrorPathTests.ExecuteError(Sender: TFIBQuery; E: EFIBError; var Action: TDataAction);
begin
  Inc(FCalls);
  if E is EFIBInterBaseError then
    FSQLCode := EFIBInterBaseError(E).SQLCode;
  if FCalls > 1 then
    Action := daFail
  else
  begin
    Sender.ParamByName('ID').AsInteger := 2;
    Action := daRetry;
  end;
end;

procedure TErrorPathTests.Ending(Sender: TObject);
begin
  FEvents := FEvents + 'ending:' + BoolToStr(Transaction.InTransaction, True) + ';';
end;

procedure TErrorPathTests.Ended(Sender: TObject);
begin
  FEvents := FEvents + 'ended:' + BoolToStr(Transaction.InTransaction, True) + ';';
end;

function TErrorPathTests.Count(const Condition: string): Integer;
begin
  Result := Database.QueryValue('SELECT COUNT(*) FROM ITEMS WHERE ' + Condition, 0, Transaction);
end;

procedure TErrorPathTests.InsertDuplicate;
begin
  FDataSet.Open;
  FDataSet.Append;
  FDataSet.FieldByName('ID').AsInteger := 1;
  FDataSet.FieldByName('NAME').AsString := 'again';
end;

procedure TErrorPathTests.PostErrorGetsServerError;
begin
  FDataSet.OnPostError := DataError;
  InsertDuplicate;
  Assert.WillRaise(
    procedure
    begin
      FDataSet.Post;
    end, EAbort);
  Assert.AreEqual(1, FCalls);
  Assert.AreEqual(DuplicateKey, FSQLCode);
  Assert.IsTrue(FDataSet.State = dsInsert);
  Assert.AreEqual(1, Count('1 = 1'));
end;

procedure TErrorPathTests.PostErrorFailRaisesServerError;
begin
  FAction := daFail;
  FDataSet.OnPostError := DataError;
  InsertDuplicate;
  Assert.WillRaiseDescendant(
    procedure
    begin
      FDataSet.Post;
    end, EFIBError);
  Assert.AreEqual(1, FCalls);
  Assert.IsTrue(FDataSet.State = dsInsert);
end;

procedure TErrorPathTests.PostErrorRetryPostsAgain;
begin
  FDataSet.OnPostError := FixKeyAndRetry;
  InsertDuplicate;
  FDataSet.Post;
  Assert.AreEqual(1, FCalls);
  Assert.IsTrue(FDataSet.State = dsBrowse);
  Assert.AreEqual(1, Count('ID = 2 AND NAME = ''again'''));
end;

procedure TErrorPathTests.DeleteErrorKeepsRecord;
begin
  FDataSet.OnDeleteError := DataError;
  FDataSet.Open;
  Assert.WillRaise(
    procedure
    begin
      FDataSet.Delete;
    end, EAbort);
  Assert.AreEqual(1, FCalls);
  Assert.AreEqual(ForeignKey, FSQLCode);
  Assert.AreEqual(1, Integer(FDataSet.RecordCount));
  Assert.AreEqual(1, FDataSet.FieldByName('ID').AsInteger);
  Assert.AreEqual(1, Count('ID = 1'));
end;

// Another transaction changes the row and does not end
procedure TErrorPathTests.LockFirstRow(const SQL: string);
var
  Query: TFIBQuery;
begin
  Query := TFIBQuery.Create(nil);
  try
    Query.Database := Database;
    Query.Transaction := FOther;
    Query.SQL.Text := SQL;
    FOther.StartTransaction;
    Query.ExecQuery;
  finally
    Query.Free;
  end;
end;

procedure TErrorPathTests.LockErrorOfLockedRow;
begin
  FDataSet.Options := FDataSet.Options + [poProtectedEdit];
  FDataSet.OnLockError := HandleLockError;
  FDataSet.Open;
  LockFirstRow('UPDATE ITEMS SET NAME = ''held'' WHERE ID = 1');
  Assert.WillRaise(
    procedure
    begin
      FDataSet.Edit;
    end, EAbort);
  Assert.AreEqual(1, FCalls);
  Assert.IsTrue(FLockStatus = lsDeadLock);
  Assert.IsTrue(FDataSet.State = dsBrowse);
end;

procedure TErrorPathTests.LockErrorRetryLocksRow;
begin
  FDataSet.Options := FDataSet.Options + [poProtectedEdit];
  FDataSet.OnLockError := ReleaseLockAndRetry;
  FDataSet.Open;
  LockFirstRow('UPDATE ITEMS SET NAME = ''held'' WHERE ID = 1');
  FDataSet.Edit;
  Assert.AreEqual(1, FCalls);
  Assert.IsTrue(FDataSet.State = dsEdit);
  FDataSet.Cancel;
end;

procedure TErrorPathTests.LockOfDeletedRow;
begin
  ExecSQL('INSERT INTO ITEMS (ID, NAME) VALUES (5, ''five'')');
  Transaction.StartTransaction;
  FDataSet.Open;
  FDataSet.Last;
  LockFirstRow('DELETE FROM ITEMS WHERE ID = 5');
  FOther.Commit;
  Assert.IsTrue(FDataSet.LockRecord(False) = lsNotExist);
end;

// One row which the server refuses and one it takes
procedure TErrorPathTests.ApplyTwoInserts;
begin
  FDataSet.CachedUpdates := True;
  FDataSet.OnUpdateError := UpdateError;
  InsertDuplicate;
  FDataSet.Post;
  FDataSet.Append;
  FDataSet.FieldByName('ID').AsInteger := 3;
  FDataSet.FieldByName('NAME').AsString := 'three';
  FDataSet.Post;
  FDataSet.ApplyUpdates;
end;

procedure TErrorPathTests.UpdateErrorSkipAppliesTheRest;
begin
  FUpdateAction := uaSkip;
  ApplyTwoInserts;
  Assert.AreEqual(1, FCalls);
  Assert.AreEqual(DuplicateKey, FSQLCode);
  Assert.AreEqual('', FEvents);
  Assert.AreEqual(1, Count('ID = 3'));
  Assert.AreEqual(2, Count('1 = 1'));
  Assert.IsTrue(FDataSet.UpdatesPending);
end;

procedure TErrorPathTests.UpdateErrorFailRaises;
begin
  FUpdateAction := uaFail;
  Assert.WillRaiseDescendant(
    procedure
    begin
      ApplyTwoInserts;
    end, EFIBError);
  Assert.AreEqual(1, FCalls);
  Assert.AreEqual(0, Count('ID = 3'));
  Assert.IsTrue(FDataSet.UpdatesPending);
end;

procedure TErrorPathTests.UpdateErrorAbort;
begin
  FUpdateAction := uaAbort;
  Assert.WillRaise(
    procedure
    begin
      ApplyTwoInserts;
    end, EAbort);
  Assert.AreEqual(1, FCalls);
  Assert.AreEqual(0, Count('ID = 3'));
end;

// The handler says it has written the row itself
procedure TErrorPathTests.UpdateRecordAppliedRunsNoSQL;
begin
  FUpdateAction := uaApplied;
  FDataSet.CachedUpdates := True;
  FDataSet.OnUpdateRecord := UpdateRecord;
  FDataSet.Open;
  FDataSet.Edit;
  FDataSet.FieldByName('NAME').AsString := 'changed';
  FDataSet.Post;
  FDataSet.ApplyUpdates;
  Assert.AreEqual(1, FCalls);
  Assert.AreEqual(1, Count('NAME = ''one'''));
end;

procedure TErrorPathTests.UpdateRecordSkipKeepsPending;
begin
  FUpdateAction := uaSkip;
  FDataSet.CachedUpdates := True;
  FDataSet.OnUpdateRecord := UpdateRecord;
  FDataSet.Open;
  FDataSet.Edit;
  FDataSet.FieldByName('NAME').AsString := 'changed';
  FDataSet.Post;
  FDataSet.ApplyUpdates;
  Assert.AreEqual(1, Count('NAME = ''one'''));
  // the skipped record is offered again
  FDataSet.ApplyUpdates;
  Assert.AreEqual(2, FCalls, 'record still pending');
  Assert.IsTrue(FDataSet.UpdatesPending, 'UpdatesPending after uaSkip');
end;

procedure TErrorPathTests.ExecuteErrorRetryRunsAgain;
begin
  FQuery.SQL.Text := 'INSERT INTO ITEMS (ID) VALUES (:ID)';
  FQuery.OnExecuteError := ExecuteError;
  FQuery.ParamByName('ID').AsInteger := 1;
  FQuery.ExecQuery;
  Assert.AreEqual(1, FCalls);
  Assert.AreEqual(DuplicateKey, FSQLCode);
  Assert.AreEqual(1, Count('ID = 2'));
end;

procedure TErrorPathTests.QueryTransactionEvents;
begin
  FQuery.TransactionEnding := Ending;
  FQuery.TransactionEnded := Ended;
  FQuery.SQL.Text := 'SELECT ID FROM ITEMS';
  FQuery.ExecQuery;
  Transaction.Commit;
  Assert.AreEqual('ending:True;ended:False;', FEvents);
  Assert.IsFalse(FQuery.Open);
end;

procedure TErrorPathTests.DataSetTransactionEvents;
begin
  FDataSet.TransactionEnding := Ending;
  FDataSet.TransactionEnded := Ended;
  FDataSet.Open;
  Transaction.Rollback;
  Assert.AreEqual('ending:True;ended:False;', FEvents);
end;

initialization
  TDUnitX.RegisterTestFixture(TErrorPathTests);

end.
