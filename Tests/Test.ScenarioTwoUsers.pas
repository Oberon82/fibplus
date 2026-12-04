unit Test.ScenarioTwoUsers;

// Two users with their own connections work with the same accounts: what the second one gets
// while the first one has not committed, with and without poProtectedEdit. Each user has a read
// transaction which stays open and a write transaction

interface

uses
  DUnitX.TestFramework, Test.Support, FIBDatabase, FIBDataSet, Data.DB;

type
  // A connection with one screen of accounts
  TUser = class
  private
    FDatabase: TFIBDatabase;
    FRead: TFIBTransaction;
    FWrite: TFIBTransaction;
    FData: TFIBDataSet;
  public
    // The user owns ADatabase
    constructor Create(ADatabase: TFIBDatabase);
    destructor Destroy; override;
    procedure Open;
    procedure GoToAccount(ID: Integer);
    procedure Edit(ID: Integer);
    // Edit, set the balance and Post
    procedure ChangeBalance(ID, Balance: Integer);
    function Balance(ID: Integer): Integer;
    // The write transaction waits for a locked row
    procedure Wait(Seconds: Integer);
    procedure Protect;
    // Cached updates: send them and commit
    procedure Save;
    property Database: TFIBDatabase read FDatabase;
    property Writer: TFIBTransaction read FWrite;
    property Data: TFIBDataSet read FData;
  end;

  [TestFixture]
  TTwoUserScenarioTests = class(TDatabaseTestCase)
  private
    FAnna: TUser;
    FBerta: TUser;
    procedure OpenBoth;
    function Committed(ID: Integer; const Field: string = 'BALANCE'): string;
    procedure AssertCannotEdit(User: TUser; ID: Integer; const Msg: string);
    procedure AssertCannotChange(User: TUser; ID, Balance: Integer);
  public
    [Setup]
    procedure Setup; override;
    [TearDown]
    procedure TearDown; override;

    // without protection
    [Test]
    procedure SaveOfRowHeldByOtherRaises;
    [Test]
    procedure SaveCanBeRepeatedAfterOtherCommits;
    [Test]
    procedure StaleSaveOverwritesOtherChange;
    [Test]
    procedure GeneratedSQLKeepsOtherChange;
    [Test]
    procedure RefreshShowsOnlyCommittedChange;
    [Test]
    procedure SaveOfDeletedRowIsSilent;
    [Test]
    procedure RefreshRemovesDeletedRowWithOption;
    [Test]
    procedure WaitingSaveFailsAfterTimeout;
    [Test]
    procedure WaitingSaveRunsAfterOtherCommits;
    [Test]
    procedure SnapshotSaveFailsAfterOtherCommitted;
    [Test]
    procedure CachedSaveCanBeRepeatedAfterConflict;

    // poProtectedEdit
    [Test]
    procedure SecondUserCannotStartEdit;
    [Test]
    procedure EditAfterOtherCommitShowsNewValues;
    [Test]
    procedure CancelKeepsLockUntilTransactionEnds;
    [Test]
    procedure SameRowCanBeEditedAgainBeforeCommit;
    [Test]
    procedure EditAfterCommitLocksAgain;
    [Test]
    procedure EditAfterRollbackLocksAgain;
    [Test]
    procedure EditAfterCommitRetainingLocksAgain;
    [Test]
    procedure EditAfterRollbackRetainingLocksAgain;
    [Test]
    procedure EarlierRowIsLockedAgainAfterCommit;
    [Test]
    procedure RollbackWhileEditingThenCancel;
    [Test]
    procedure ProtectedEditWithAutoCommit;
    [Test]
    procedure SelectForLockBlocksOtherUser;
    [Test]
    procedure LockTimeoutReportsDeadLock;
    [Test]
    procedure EditOfRowDeletedByOtherRaises;
    [Test]
    procedure CachedProtectedEditBlocksOtherUntilSaved;
  end;

implementation

uses
  System.SysUtils, System.Variants, System.Classes, System.Diagnostics, FIB, FIBProps;

{ TUser }

constructor TUser.Create(ADatabase: TFIBDatabase);
begin
  inherited Create;
  FDatabase := ADatabase;

  FRead := TFIBTransaction.Create(nil);
  FRead.DefaultDatabase := FDatabase;
  FRead.TPBMode := tpbReadCommitted;

  FWrite := TFIBTransaction.Create(nil);
  FWrite.DefaultDatabase := FDatabase;
  // nowait
  FWrite.TPBMode := tpbReadCommitted;

  FData := TFIBDataSet.Create(nil);
  FData.Database := FDatabase;
  FData.Transaction := FRead;
  FData.UpdateTransaction := FWrite;
  FData.SelectSQL.Text := 'SELECT ID, OWNER, BALANCE FROM ACCOUNTS ORDER BY ID';
  FData.UpdateSQL.Text := 'UPDATE ACCOUNTS SET OWNER = :OWNER, BALANCE = :BALANCE WHERE ID = :OLD_ID';
  FData.DeleteSQL.Text := 'DELETE FROM ACCOUNTS WHERE ID = :OLD_ID';
  FData.RefreshSQL.Text := 'SELECT ID, OWNER, BALANCE FROM ACCOUNTS WHERE ID = :OLD_ID';
end;

destructor TUser.Destroy;
begin
  FreeAndNil(FData);
  if (FWrite <> nil) and FWrite.InTransaction then
    FWrite.Rollback;
  FreeAndNil(FWrite);
  if (FRead <> nil) and FRead.InTransaction then
    FRead.Rollback;
  FreeAndNil(FRead);
  FreeAndNil(FDatabase);
  inherited;
end;

procedure TUser.Open;
begin
  FRead.StartTransaction;
  FData.Open;
  // the screen has all accounts, as they were now
  FData.FetchAll;
end;

procedure TUser.GoToAccount(ID: Integer);
begin
  Assert.IsTrue(FData.Locate('ID', ID, []), Format('account %d is not on the screen', [ID]));
end;

procedure TUser.Edit(ID: Integer);
begin
  GoToAccount(ID);
  FData.Edit;
end;

procedure TUser.ChangeBalance(ID, Balance: Integer);
begin
  Edit(ID);
  FData.FieldByName('BALANCE').AsInteger := Balance;
  FData.Post;
end;

function TUser.Balance(ID: Integer): Integer;
begin
  GoToAccount(ID);
  Result := FData.FieldByName('BALANCE').AsInteger;
end;

procedure TUser.Wait(Seconds: Integer);
begin
  // read consistency, so that the outcome does not depend on firebird.conf
  FWrite.TRParams.Text := 'write' + sLineBreak + 'read_committed' + sLineBreak + 'read_consistency' + sLineBreak +
    'wait' + sLineBreak + 'lock_timeout=' + IntToStr(Seconds);
end;

procedure TUser.Protect;
begin
  FData.Options := FData.Options + [poProtectedEdit];
end;

procedure TUser.Save;
begin
  if not FWrite.InTransaction then
    FWrite.StartTransaction;
  FDatabase.ApplyUpdates([FData]);
end;

{ TTwoUserScenarioTests }

procedure TTwoUserScenarioTests.Setup;
begin
  inherited;
  ExecSQL('CREATE TABLE ACCOUNTS (ID INTEGER NOT NULL PRIMARY KEY, OWNER VARCHAR(40) NOT NULL, ' +
    'BALANCE INTEGER NOT NULL)');
  ExecSQL('INSERT INTO ACCOUNTS (ID, OWNER, BALANCE) VALUES (1, ''first'', 100)');
  ExecSQL('INSERT INTO ACCOUNTS (ID, OWNER, BALANCE) VALUES (2, ''second'', 200)');
  FAnna := TUser.Create(NewConnection);
  FBerta := TUser.Create(NewConnection);
end;

procedure TTwoUserScenarioTests.TearDown;
begin
  FreeAndNil(FBerta);
  FreeAndNil(FAnna);
  inherited;
end;

procedure TTwoUserScenarioTests.OpenBoth;
begin
  FAnna.Open;
  FBerta.Open;
end;

function TTwoUserScenarioTests.Committed(ID: Integer; const Field: string): string;
begin
  Result := VarToStr(Database.QueryValue(Format('SELECT %s FROM ACCOUNTS WHERE ID = %d', [Field, ID]), 0));
end;

procedure TTwoUserScenarioTests.AssertCannotEdit(User: TUser; ID: Integer; const Msg: string);
begin
  User.GoToAccount(ID);
  // the lock error is a plain Exception, not an EFIBError
  Assert.WillRaiseAny(
    procedure
    begin
      User.Data.Edit;
    end, Msg);
  Assert.IsTrue(User.Data.State = dsBrowse, Msg);
end;

procedure TTwoUserScenarioTests.AssertCannotChange(User: TUser; ID, Balance: Integer);
begin
  Assert.WillRaiseDescendant(
    procedure
    begin
      User.ChangeBalance(ID, Balance);
    end, EFIBError);
end;

procedure TTwoUserScenarioTests.SaveOfRowHeldByOtherRaises;
begin
  OpenBoth;
  FAnna.ChangeBalance(1, 150);
  // Berta can start the edit and learns of Anna at Post
  AssertCannotChange(FBerta, 1, 170);
  Assert.IsTrue(FBerta.Data.State = dsEdit, 'what was typed is not lost');
  Assert.AreEqual(170, FBerta.Data.FieldByName('BALANCE').AsInteger);
  FBerta.Data.Cancel;
  Assert.AreEqual(100, FBerta.Balance(1));
  Assert.AreEqual('100', Committed(1));
end;

procedure TTwoUserScenarioTests.SaveCanBeRepeatedAfterOtherCommits;
begin
  OpenBoth;
  FAnna.ChangeBalance(1, 150);
  AssertCannotChange(FBerta, 1, 170);
  FAnna.Writer.Commit;
  FBerta.Data.Post;
  FBerta.Writer.Commit;
  Assert.AreEqual('170', Committed(1));
end;

// Nothing compares the row with what the user has read: UpdateSQL writes every column
procedure TTwoUserScenarioTests.StaleSaveOverwritesOtherChange;
begin
  OpenBoth;
  FAnna.ChangeBalance(1, 150);
  FAnna.Writer.Commit;

  FBerta.Edit(1);
  FBerta.Data.FieldByName('OWNER').AsString := 'renamed';
  FBerta.Data.Post;
  FBerta.Writer.Commit;

  Assert.AreEqual('renamed', Committed(1, 'OWNER'));
  Assert.AreEqual('100', Committed(1), 'Anna''s balance is gone');
end;

procedure TTwoUserScenarioTests.GeneratedSQLKeepsOtherChange;
begin
  FBerta.Data.UpdateSQL.Clear;
  FBerta.Data.AutoUpdateOptions.UpdateTableName := 'ACCOUNTS';
  FBerta.Data.AutoUpdateOptions.KeyFields := 'ID';
  FBerta.Data.AutoUpdateOptions.AutoReWriteSqls := True;
  FBerta.Data.AutoUpdateOptions.CanChangeSQLs := True;
  FBerta.Data.AutoUpdateOptions.UpdateOnlyModifiedFields := True;
  OpenBoth;
  FAnna.ChangeBalance(1, 150);
  FAnna.Writer.Commit;

  FBerta.Edit(1);
  FBerta.Data.FieldByName('OWNER').AsString := 'renamed';
  FBerta.Data.Post;
  FBerta.Writer.Commit;

  Assert.AreEqual('renamed', Committed(1, 'OWNER'));
  Assert.AreEqual('150', Committed(1));
end;

procedure TTwoUserScenarioTests.RefreshShowsOnlyCommittedChange;
begin
  OpenBoth;
  FAnna.ChangeBalance(1, 150);
  FBerta.GoToAccount(1);
  FBerta.Data.Refresh;
  Assert.AreEqual(100, FBerta.Data.FieldByName('BALANCE').AsInteger, 'not committed');
  FAnna.Writer.Commit;
  Assert.AreEqual(100, FBerta.Data.FieldByName('BALANCE').AsInteger, 'not read again yet');
  FBerta.Data.Refresh;
  Assert.AreEqual(150, FBerta.Data.FieldByName('BALANCE').AsInteger);
end;

// The number of changed rows is not checked: nobody tells Berta that nothing was saved
procedure TTwoUserScenarioTests.SaveOfDeletedRowIsSilent;
begin
  OpenBoth;
  FAnna.GoToAccount(1);
  FAnna.Data.Delete;
  FAnna.Writer.Commit;

  FBerta.ChangeBalance(1, 170);
  FBerta.Writer.Commit;
  Assert.AreEqual('0', VarToStr(Database.QueryValue('SELECT COUNT(*) FROM ACCOUNTS WHERE ID = 1', 0)));
  Assert.AreEqual(170, FBerta.Balance(1), 'still on the screen');
end;

procedure TTwoUserScenarioTests.RefreshRemovesDeletedRowWithOption;
begin
  FBerta.Data.Options := FBerta.Data.Options + [poRefreshDeletedRecord];
  OpenBoth;
  FAnna.GoToAccount(1);
  FAnna.Data.Delete;
  FAnna.Writer.Commit;

  FBerta.GoToAccount(1);
  FBerta.Data.Refresh;
  Assert.IsFalse(FBerta.Data.Locate('ID', 1, []));
  Assert.AreEqual(200, FBerta.Balance(2));
end;

procedure TTwoUserScenarioTests.WaitingSaveFailsAfterTimeout;
var
  Watch: TStopwatch;
begin
  FBerta.Wait(2);
  OpenBoth;
  FAnna.ChangeBalance(1, 150);
  Watch := TStopwatch.StartNew;
  AssertCannotChange(FBerta, 1, 170);
  Assert.IsTrue(Watch.ElapsedMilliseconds >= 900, Format('waited %d ms', [Watch.ElapsedMilliseconds]));
end;

procedure TTwoUserScenarioTests.WaitingSaveRunsAfterOtherCommits;
var
  Thread: TThread;
  Anna: TFIBTransaction;
  Watch: TStopwatch;
begin
  FBerta.Wait(10);
  OpenBoth;
  FAnna.ChangeBalance(1, 150);
  Anna := FAnna.Writer;
  Thread := TThread.CreateAnonymousThread(
    procedure
    begin
      Sleep(700);
      Anna.Commit;
    end);
  Thread.FreeOnTerminate := False;
  Watch := TStopwatch.StartNew;
  Thread.Start;
  try
    FBerta.ChangeBalance(1, 170);
  finally
    Thread.WaitFor;
    Thread.Free;
  end;
  Assert.IsTrue(Watch.ElapsedMilliseconds >= 500, Format('waited %d ms', [Watch.ElapsedMilliseconds]));
  FBerta.Writer.Commit;
  Assert.AreEqual('170', Committed(1));
end;

procedure TTwoUserScenarioTests.SnapshotSaveFailsAfterOtherCommitted;
begin
  FBerta.Writer.TRParams.Text := 'write' + sLineBreak + 'concurrency' + sLineBreak + 'nowait';
  OpenBoth;
  FBerta.Writer.StartTransaction;
  FAnna.ChangeBalance(1, 150);
  FAnna.Writer.Commit;
  AssertCannotChange(FBerta, 1, 170);
  Assert.AreEqual('150', Committed(1));
end;

procedure TTwoUserScenarioTests.CachedSaveCanBeRepeatedAfterConflict;
begin
  FBerta.Data.CachedUpdates := True;
  OpenBoth;
  FBerta.ChangeBalance(1, 110);
  FBerta.ChangeBalance(2, 220);
  FAnna.ChangeBalance(2, 250);

  Assert.WillRaiseDescendant(
    procedure
    begin
      FBerta.Save;
    end, EFIBError);
  FBerta.Writer.Rollback;
  Assert.IsTrue(FBerta.Data.UpdatesPending);
  Assert.AreEqual('100', Committed(1), 'nothing of the failed save');

  FAnna.Writer.Commit;
  FBerta.Save;
  Assert.IsFalse(FBerta.Data.UpdatesPending);
  Assert.AreEqual('110', Committed(1));
  Assert.AreEqual('220', Committed(2));
end;

procedure TTwoUserScenarioTests.SecondUserCannotStartEdit;
begin
  FAnna.Protect;
  FBerta.Protect;
  OpenBoth;
  FAnna.Edit(1);
  AssertCannotEdit(FBerta, 1, 'Anna edits the row');
  Assert.IsTrue(FBerta.Data.LockRecord(False) = lsDeadLock);
  // another row is free
  FBerta.Edit(2);
  Assert.IsTrue(FBerta.Data.State = dsEdit);
end;

procedure TTwoUserScenarioTests.EditAfterOtherCommitShowsNewValues;
begin
  FAnna.Protect;
  FBerta.Protect;
  OpenBoth;
  FAnna.ChangeBalance(1, 150);
  AssertCannotEdit(FBerta, 1, 'posted, not committed');
  FAnna.Writer.Commit;
  FBerta.Edit(1);
  Assert.AreEqual(150, FBerta.Data.FieldByName('BALANCE').AsInteger);
end;

procedure TTwoUserScenarioTests.CancelKeepsLockUntilTransactionEnds;
begin
  FAnna.Protect;
  FBerta.Protect;
  OpenBoth;
  FAnna.Edit(1);
  FAnna.Data.Cancel;
  AssertCannotEdit(FBerta, 1, 'cancelled');
  FAnna.Writer.Rollback;
  FBerta.Edit(1);
  Assert.IsTrue(FBerta.Data.State = dsEdit);
end;

procedure TTwoUserScenarioTests.SameRowCanBeEditedAgainBeforeCommit;
begin
  FAnna.Protect;
  OpenBoth;
  FAnna.ChangeBalance(1, 150);
  FAnna.Edit(1);
  Assert.AreEqual(150, FAnna.Data.FieldByName('BALANCE').AsInteger);
  FAnna.Data.FieldByName('BALANCE').AsInteger := 160;
  FAnna.Data.Post;
  FAnna.Writer.Commit;
  Assert.AreEqual('160', Committed(1));
end;

procedure TTwoUserScenarioTests.EditAfterCommitLocksAgain;
begin
  FAnna.Protect;
  FBerta.Protect;
  OpenBoth;
  FAnna.ChangeBalance(1, 150);
  FAnna.Writer.Commit;
  FAnna.Edit(1);
  AssertCannotEdit(FBerta, 1, 'Anna edits again');
end;

// Rollback releases the lock, so the next edit has to take it again
procedure TTwoUserScenarioTests.EditAfterRollbackLocksAgain;
begin
  FAnna.Protect;
  FBerta.Protect;
  OpenBoth;
  FAnna.ChangeBalance(1, 150);
  FAnna.Writer.Rollback;
  FAnna.Edit(1);
  AssertCannotEdit(FBerta, 1, 'Anna edits after a rollback');
  Assert.AreEqual(100, FAnna.Data.FieldByName('BALANCE').AsInteger, 'the value which was rolled back');
end;

procedure TTwoUserScenarioTests.EditAfterCommitRetainingLocksAgain;
begin
  FAnna.Protect;
  FBerta.Protect;
  OpenBoth;
  FAnna.ChangeBalance(1, 150);
  FAnna.Writer.CommitRetaining;
  FAnna.Edit(1);
  AssertCannotEdit(FBerta, 1, 'Anna edits again');
end;

procedure TTwoUserScenarioTests.EditAfterRollbackRetainingLocksAgain;
begin
  FAnna.Protect;
  FBerta.Protect;
  OpenBoth;
  FAnna.ChangeBalance(1, 150);
  FAnna.Writer.RollbackRetaining;
  FAnna.Edit(1);
  AssertCannotEdit(FBerta, 1, 'Anna edits after a rollback');
  Assert.AreEqual(100, FAnna.Data.FieldByName('BALANCE').AsInteger);
end;

// Both a row which Anna has left and the one where Anna stays
procedure TTwoUserScenarioTests.EarlierRowIsLockedAgainAfterCommit;
begin
  FAnna.Protect;
  FBerta.Protect;
  OpenBoth;
  FAnna.ChangeBalance(1, 150);
  FAnna.ChangeBalance(2, 250);
  FAnna.Writer.Commit;
  FAnna.Edit(1);
  AssertCannotEdit(FBerta, 1, 'the earlier row');
  FAnna.Data.Cancel;
  FAnna.Writer.Commit;
  FAnna.Edit(2);
  AssertCannotEdit(FBerta, 2, 'the later row');
end;

procedure TTwoUserScenarioTests.RollbackWhileEditingThenCancel;
begin
  FAnna.Protect;
  FBerta.Protect;
  OpenBoth;
  FAnna.ChangeBalance(1, 150);
  FAnna.Edit(1);
  FAnna.Data.FieldByName('BALANCE').AsInteger := 160;
  FAnna.Writer.Rollback;
  Assert.IsTrue(FAnna.Data.State = dsEdit);
  Assert.AreEqual(160, FAnna.Data.FieldByName('BALANCE').AsInteger, 'what was typed is not lost');
  FAnna.Data.Cancel;
  FAnna.Edit(1);
  AssertCannotEdit(FBerta, 1, 'Anna edits again');
  Assert.AreEqual(100, FAnna.Data.FieldByName('BALANCE').AsInteger);
end;

// The commit comes in the middle of Post and Delete
procedure TTwoUserScenarioTests.ProtectedEditWithAutoCommit;
begin
  FAnna.Protect;
  FBerta.Protect;
  FAnna.Data.AutoCommit := True;
  OpenBoth;
  FAnna.ChangeBalance(1, 150);
  FBerta.Edit(1);
  Assert.AreEqual(150, FBerta.Data.FieldByName('BALANCE').AsInteger, 'the lock has ended');
  FBerta.Data.Cancel;
  FBerta.Writer.Rollback;

  FAnna.Edit(1);
  AssertCannotEdit(FBerta, 1, 'Anna edits again');
  FAnna.Data.Cancel;
  FAnna.Writer.Rollback;

  FAnna.GoToAccount(1);
  FAnna.Data.Delete;
  Assert.AreEqual('0', VarToStr(Database.QueryValue('SELECT COUNT(*) FROM ACCOUNTS WHERE ID = 1', 0)));
  Assert.IsFalse(FAnna.Data.Locate('ID', 1, []));
  Assert.AreEqual(200, FAnna.Balance(2));
end;

procedure TTwoUserScenarioTests.SelectForLockBlocksOtherUser;
begin
  FAnna.Protect;
  FBerta.Protect;
  FAnna.Data.Options := FAnna.Data.Options + [poUseSelectForLock];
  FBerta.Data.Options := FBerta.Data.Options + [poUseSelectForLock];
  OpenBoth;
  FAnna.Edit(1);
  Assert.IsTrue(FAnna.Data.State = dsEdit);
  AssertCannotEdit(FBerta, 1, 'Anna edits the row');
  Assert.IsTrue(FBerta.Data.LockRecord(False) = lsDeadLock);
end;

procedure TTwoUserScenarioTests.LockTimeoutReportsDeadLock;
begin
  FAnna.Protect;
  FBerta.Protect;
  FBerta.Wait(1);
  OpenBoth;
  FAnna.Edit(1);
  FBerta.GoToAccount(1);
  Assert.AreEqual(Ord(lsDeadLock), Ord(FBerta.Data.LockRecord(False)));
end;

procedure TTwoUserScenarioTests.EditOfRowDeletedByOtherRaises;
begin
  FBerta.Protect;
  OpenBoth;
  FAnna.GoToAccount(1);
  FAnna.Data.Delete;
  FAnna.Writer.Commit;
  AssertCannotEdit(FBerta, 1, 'deleted');
  Assert.IsTrue(FBerta.Data.LockRecord(False) = lsNotExist);
end;

procedure TTwoUserScenarioTests.CachedProtectedEditBlocksOtherUntilSaved;
begin
  FAnna.Protect;
  FBerta.Protect;
  FAnna.Data.CachedUpdates := True;
  OpenBoth;
  FAnna.ChangeBalance(1, 150);
  AssertCannotEdit(FBerta, 1, 'not saved yet');
  FAnna.Save;
  Assert.AreEqual('150', Committed(1));
  FBerta.Edit(1);
  Assert.AreEqual(150, FBerta.Data.FieldByName('BALANCE').AsInteger);
end;

initialization
  TDUnitX.RegisterTestFixture(TTwoUserScenarioTests);

end.
