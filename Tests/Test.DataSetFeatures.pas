unit Test.DataSetFeatures;

// TFIBDataSet: fetching, refresh, generated SQL, transactions, cached updates, locking,
// master-detail and the local record cache

interface

uses
  DUnitX.TestFramework, Test.Support, FIBDataSet, FIBDatabase;

type
  [TestFixture]
  TDataSetFeatureTests = class(TDatabaseTestCase)
  private
    FDataSet: TFIBDataSet;
    function NewDataSet: TFIBDataSet;
    function NewTransaction: TFIBTransaction;
    function ServerValue(const SQL: string): string;
    function Ids(DataSet: TFIBDataSet): string;
    procedure UseGeneratedSQL;
  public
    [Setup]
    procedure Setup; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    procedure FetchesOnDemand;
    [Test]
    procedure FetchAllOption;
    [Test]
    procedure CloseOpenWithNewParams;
    [Test]
    procedure Bookmarks;
    [Test]
    procedure UniDirectionalReadsForward;

    [Test]
    procedure RefreshReadsTheRowAgain;
    [Test]
    procedure RefreshRemovesDeletedRecord;
    [Test]
    procedure FullRefreshKeepsPosition;
    [Test]
    procedure ReopenLocateKeepsRow;

    [Test]
    procedure GeneratedSQLChangesData;
    [Test]
    procedure UpdateOnlyModifiedFields;
    [Test]
    procedure GeneratorBeforePost;
    [Test]
    procedure GeneratorOnNewRecord;

    [Test]
    procedure ChangesWaitForCommit;
    [Test]
    procedure RollbackUndoesPostedRow;
    [Test]
    procedure AutoCommitSameTransaction;
    [Test]
    procedure AutoCommitSeparateUpdateTransaction;
    [Test]
    procedure CommitClosesDataSet;
    [Test]
    procedure CommitRetainingKeepsDataSetOpen;
    [Test]
    procedure PostErrorKeepsInsertState;

    [Test]
    procedure CachedUpdatesApply;
    [Test]
    procedure CachedUpdatesCancel;
    [Test]
    procedure CachedUpdatesRevertRecord;
    [Test]
    procedure ApplyUpdatesResetsThePendingCount;
    [Test]
    procedure RevertAfterApplyLeavesNothingPending;

    [Test]
    procedure ProtectedEditReportsLock;
    [Test]
    procedure MasterDetailFollowsMaster;

    [Test]
    procedure LocalSort;
    [Test]
    procedure LocalFilter;
    [Test]
    procedure ExtLocateOptions;
    [Test]
    procedure SaveAndLoadCache;
    [Test]
    procedure TableInMemory;
    [Test]
    procedure CacheDeleteLeavesServer;
  end;

implementation

uses
  System.SysUtils, System.Classes, System.Variants, Data.DB, FIB, FIBQuery, FIBProps;

procedure TDataSetFeatureTests.Setup;
var
  i: Integer;
const
  Names: array [1 .. 5] of string = ('delta', 'alpha', 'echo', 'bravo', 'charlie');
begin
  inherited;
  ExecSQL('CREATE TABLE ITEMS (ID INTEGER NOT NULL PRIMARY KEY, NAME VARCHAR(40), AMOUNT INTEGER)');
  ExecSQL('CREATE SEQUENCE GEN_ITEMS_ID START WITH 100');
  for i := 1 to 5 do
    ExecSQL(Format('INSERT INTO ITEMS (ID, NAME, AMOUNT) VALUES (%d, ''%s'', %d)', [i, Names[i], i * 10]));

  FDataSet := NewDataSet;
  FDataSet.SelectSQL.Text := 'SELECT ID, NAME, AMOUNT FROM ITEMS ORDER BY ID';
  FDataSet.InsertSQL.Text := 'INSERT INTO ITEMS (ID, NAME, AMOUNT) VALUES (:ID, :NAME, :AMOUNT)';
  FDataSet.UpdateSQL.Text := 'UPDATE ITEMS SET NAME = :NAME, AMOUNT = :AMOUNT WHERE ID = :OLD_ID';
  FDataSet.DeleteSQL.Text := 'DELETE FROM ITEMS WHERE ID = :OLD_ID';
  FDataSet.RefreshSQL.Text := 'SELECT ID, NAME, AMOUNT FROM ITEMS WHERE ID = :OLD_ID';
  Transaction.StartTransaction;
end;

procedure TDataSetFeatureTests.TearDown;
begin
  FreeAndNil(FDataSet);
  inherited;
end;

function TDataSetFeatureTests.NewDataSet: TFIBDataSet;
begin
  Result := TFIBDataSet.Create(nil);
  Result.Database := Database;
  Result.Transaction := Transaction;
  Result.UpdateTransaction := Transaction;
end;

function TDataSetFeatureTests.NewTransaction: TFIBTransaction;
begin
  Result := TFIBTransaction.Create(nil);
  Result.DefaultDatabase := Database;
end;

// Read in the transaction of the dataset, so uncommitted changes are seen
function TDataSetFeatureTests.ServerValue(const SQL: string): string;
begin
  if not Transaction.InTransaction then
    Transaction.StartTransaction;
  Result := VarToStr(Database.QueryValue(SQL, 0, Transaction));
end;

// The ID of every row from the first to the last
function TDataSetFeatureTests.Ids(DataSet: TFIBDataSet): string;
begin
  Result := '';
  DataSet.First;
  while not DataSet.Eof do
  begin
    Result := Result + DataSet.FieldByName('ID').AsString;
    DataSet.Next;
  end;
end;

procedure TDataSetFeatureTests.UseGeneratedSQL;
begin
  FDataSet.InsertSQL.Clear;
  FDataSet.UpdateSQL.Clear;
  FDataSet.DeleteSQL.Clear;
  FDataSet.RefreshSQL.Clear;
  FDataSet.AutoUpdateOptions.UpdateTableName := 'ITEMS';
  FDataSet.AutoUpdateOptions.AutoReWriteSqls := True;
end;

procedure TDataSetFeatureTests.FetchesOnDemand;
var
  Before: Integer;
begin
  FDataSet.Open;
  Assert.IsFalse(FDataSet.AllFetched);
  Before := FDataSet.RecordCount;
  Assert.IsTrue(Before < 5, 'all rows were read by Open');
  Assert.AreEqual(2, Integer(FDataSet.FetchNext(2)));
  Assert.AreEqual(Before + 2, Integer(FDataSet.RecordCount));
  FDataSet.FetchAll;
  Assert.IsTrue(FDataSet.AllFetched);
  Assert.AreEqual(5, Integer(FDataSet.RecordCount));
end;

procedure TDataSetFeatureTests.FetchAllOption;
begin
  FDataSet.Options := FDataSet.Options + [poFetchAll];
  FDataSet.Open;
  Assert.IsTrue(FDataSet.AllFetched);
  Assert.AreEqual(5, Integer(FDataSet.RecordCount));
  Assert.AreEqual(1, Integer(FDataSet.FieldByName('ID').AsInteger), 'the first row is current');
end;

procedure TDataSetFeatureTests.CloseOpenWithNewParams;
begin
  FDataSet.SelectSQL.Text := 'SELECT ID, NAME, AMOUNT FROM ITEMS WHERE ID > :MIN_ID ORDER BY ID';
  FDataSet.Params.ByName['MIN_ID'].AsInteger := 3;
  FDataSet.Open;
  Assert.AreEqual('45', Ids(FDataSet));
  FDataSet.Params.ByName['MIN_ID'].AsInteger := 4;
  FDataSet.CloseOpen(False);
  Assert.AreEqual('5', Ids(FDataSet));
end;

procedure TDataSetFeatureTests.Bookmarks;
var
  Mark: TBookmark;
begin
  FDataSet.Open;
  FDataSet.Next;
  Mark := FDataSet.GetBookmark;
  try
    FDataSet.Last;
    FDataSet.GotoBookmark(Mark);
    Assert.AreEqual(2, Integer(FDataSet.FieldByName('ID').AsInteger));
  finally
    FDataSet.FreeBookmark(Mark);
  end;
end;

procedure TDataSetFeatureTests.UniDirectionalReadsForward;
var
  Sum: Integer;
begin
  FDataSet.UniDirectional := True;
  FDataSet.Open;
  Sum := 0;
  while not FDataSet.Eof do
  begin
    Inc(Sum, FDataSet.FieldByName('ID').AsInteger);
    FDataSet.Next;
  end;
  Assert.AreEqual(15, Sum);
end;

procedure TDataSetFeatureTests.RefreshReadsTheRowAgain;
begin
  FDataSet.Open;
  // changed and committed by another transaction
  Database.Execute('UPDATE ITEMS SET NAME = ''other'' WHERE ID = 1');
  Assert.AreEqual('delta', FDataSet.FieldByName('NAME').AsString);
  FDataSet.Refresh;
  Assert.AreEqual('other', FDataSet.FieldByName('NAME').AsString);
end;

procedure TDataSetFeatureTests.RefreshRemovesDeletedRecord;
begin
  FDataSet.Options := FDataSet.Options + [poRefreshDeletedRecord];
  FDataSet.Open;
  FDataSet.FetchAll;
  Database.Execute('DELETE FROM ITEMS WHERE ID = 1');
  FDataSet.Refresh;
  Assert.AreEqual('2345', Ids(FDataSet));
end;

procedure TDataSetFeatureTests.FullRefreshKeepsPosition;
begin
  FDataSet.Open;
  FDataSet.Next;
  Database.Execute('INSERT INTO ITEMS (ID, NAME) VALUES (6, ''new'')');
  FDataSet.FullRefresh;
  Assert.AreEqual(2, Integer(FDataSet.FieldByName('ID').AsInteger));
  Assert.AreEqual('123456', Ids(FDataSet));
end;

procedure TDataSetFeatureTests.ReopenLocateKeepsRow;
begin
  FDataSet.Open;
  Assert.IsTrue(FDataSet.Locate('ID', 3, []));
  Database.Execute('UPDATE ITEMS SET NAME = ''other'' WHERE ID = 3');
  FDataSet.ReopenLocate('ID');
  Assert.AreEqual(3, Integer(FDataSet.FieldByName('ID').AsInteger));
  Assert.AreEqual('other', FDataSet.FieldByName('NAME').AsString);
end;

procedure TDataSetFeatureTests.GeneratedSQLChangesData;
begin
  UseGeneratedSQL;
  FDataSet.Open;
  Assert.Contains(UpperCase(FDataSet.InsertSQL.Text), 'INSERT INTO');
  Assert.Contains(UpperCase(FDataSet.UpdateSQL.Text), 'UPDATE');
  Assert.Contains(UpperCase(FDataSet.DeleteSQL.Text), 'DELETE');
  Assert.Contains(UpperCase(FDataSet.RefreshSQL.Text), 'SELECT');

  FDataSet.Edit;
  FDataSet.FieldByName('NAME').AsString := 'changed';
  FDataSet.Post;
  Assert.AreEqual('changed', ServerValue('SELECT NAME FROM ITEMS WHERE ID = 1'));

  FDataSet.Append;
  FDataSet.FieldByName('ID').AsInteger := 6;
  FDataSet.FieldByName('NAME').AsString := 'six';
  FDataSet.Post;
  Assert.AreEqual('six', ServerValue('SELECT NAME FROM ITEMS WHERE ID = 6'));

  FDataSet.Delete;
  Assert.AreEqual('5', ServerValue('SELECT COUNT(*) FROM ITEMS'));
end;

procedure TDataSetFeatureTests.UpdateOnlyModifiedFields;
begin
  UseGeneratedSQL;
  FDataSet.AutoUpdateOptions.KeyFields := 'ID';
  FDataSet.AutoUpdateOptions.CanChangeSQLs := True;
  FDataSet.AutoUpdateOptions.UpdateOnlyModifiedFields := True;
  FDataSet.Open;
  // a change made elsewhere to a column the dataset does not touch must survive
  Database.Execute('UPDATE ITEMS SET AMOUNT = 999 WHERE ID = 1');
  FDataSet.Edit;
  FDataSet.FieldByName('NAME').AsString := 'changed';
  FDataSet.Post;
  Assert.AreEqual('changed', ServerValue('SELECT NAME FROM ITEMS WHERE ID = 1'));
  Assert.AreEqual('999', ServerValue('SELECT AMOUNT FROM ITEMS WHERE ID = 1'));
end;

procedure TDataSetFeatureTests.GeneratorBeforePost;
begin
  FDataSet.AutoUpdateOptions.UpdateTableName := 'ITEMS';
  FDataSet.AutoUpdateOptions.KeyFields := 'ID';
  FDataSet.AutoUpdateOptions.GeneratorName := 'GEN_ITEMS_ID';
  FDataSet.AutoUpdateOptions.WhenGetGenID := wgBeforePost;
  FDataSet.Open;
  FDataSet.Append;
  Assert.IsTrue(FDataSet.FieldByName('ID').IsNull, 'the key is set before Post');
  FDataSet.FieldByName('NAME').AsString := 'generated';
  FDataSet.Post;
  Assert.IsTrue(FDataSet.FieldByName('ID').AsInteger >= 100);
  Assert.AreEqual('generated',
    ServerValue('SELECT NAME FROM ITEMS WHERE ID = ' + FDataSet.FieldByName('ID').AsString));
end;

procedure TDataSetFeatureTests.GeneratorOnNewRecord;
begin
  FDataSet.AutoUpdateOptions.UpdateTableName := 'ITEMS';
  FDataSet.AutoUpdateOptions.KeyFields := 'ID';
  FDataSet.AutoUpdateOptions.GeneratorName := 'GEN_ITEMS_ID';
  FDataSet.AutoUpdateOptions.WhenGetGenID := wgOnNewRecord;
  FDataSet.Open;
  FDataSet.Append;
  Assert.IsTrue(FDataSet.FieldByName('ID').AsInteger >= 100);
  FDataSet.Cancel;
end;

procedure TDataSetFeatureTests.ChangesWaitForCommit;
begin
  FDataSet.Open;
  FDataSet.Edit;
  FDataSet.FieldByName('NAME').AsString := 'changed';
  FDataSet.Post;
  Assert.IsTrue(FDataSet.HasUncommitedChanges);
  // another transaction still sees the old value
  Assert.AreEqual('delta', VarToStr(Database.QueryValue('SELECT NAME FROM ITEMS WHERE ID = 1', 0)));
  Transaction.Commit;
  Assert.IsFalse(FDataSet.HasUncommitedChanges);
  Assert.AreEqual('changed', VarToStr(Database.QueryValue('SELECT NAME FROM ITEMS WHERE ID = 1', 0)));
end;

procedure TDataSetFeatureTests.RollbackUndoesPostedRow;
begin
  FDataSet.Open;
  FDataSet.Delete;
  Transaction.Rollback;
  Assert.AreEqual('5', ServerValue('SELECT COUNT(*) FROM ITEMS'));
end;

procedure TDataSetFeatureTests.AutoCommitSameTransaction;
begin
  FDataSet.AutoCommit := True;
  FDataSet.Open;
  FDataSet.Edit;
  FDataSet.FieldByName('NAME').AsString := 'changed';
  FDataSet.Post;
  Assert.IsFalse(FDataSet.HasUncommitedChanges);
  Assert.IsTrue(FDataSet.Active, 'commit retaining keeps the dataset open');
  Assert.AreEqual('changed', VarToStr(Database.QueryValue('SELECT NAME FROM ITEMS WHERE ID = 1', 0)));
end;

procedure TDataSetFeatureTests.AutoCommitSeparateUpdateTransaction;
var
  Update: TFIBTransaction;
begin
  Update := NewTransaction;
  try
    FDataSet.UpdateTransaction := Update;
    FDataSet.AutoCommit := True;
    FDataSet.Open;
    FDataSet.Edit;
    FDataSet.FieldByName('NAME').AsString := 'changed';
    FDataSet.Post;
    Assert.IsFalse(Update.InTransaction, 'the update transaction is committed');
    Assert.IsTrue(Transaction.InTransaction);
    Assert.AreEqual('changed', VarToStr(Database.QueryValue('SELECT NAME FROM ITEMS WHERE ID = 1', 0)));
  finally
    FDataSet.Close;
    FDataSet.UpdateTransaction := Transaction;
    Update.Free;
  end;
end;

procedure TDataSetFeatureTests.CommitClosesDataSet;
begin
  FDataSet.Open;
  Transaction.Commit;
  Assert.IsFalse(FDataSet.Active);
end;

procedure TDataSetFeatureTests.CommitRetainingKeepsDataSetOpen;
begin
  FDataSet.Open;
  Transaction.CommitRetaining;
  Assert.IsTrue(FDataSet.Active);
  Assert.AreEqual('12345', Ids(FDataSet));
end;

procedure TDataSetFeatureTests.PostErrorKeepsInsertState;
begin
  FDataSet.Open;
  FDataSet.Append;
  FDataSet.FieldByName('ID').AsInteger := 1;
  Assert.WillRaise(
    procedure
    begin
      FDataSet.Post;
    end, EFIBInterBaseError);
  Assert.IsTrue(FDataSet.State = dsInsert);
  FDataSet.Cancel;
  Assert.AreEqual('5', ServerValue('SELECT COUNT(*) FROM ITEMS'));
end;

procedure TDataSetFeatureTests.CachedUpdatesApply;
begin
  FDataSet.CachedUpdates := True;
  FDataSet.Open;

  FDataSet.Edit;
  FDataSet.FieldByName('NAME').AsString := 'changed';
  FDataSet.Post;
  Assert.IsTrue(FDataSet.CachedUpdateStatus = cusModified);
  Assert.IsTrue(FDataSet.Locate('ID', 2, []));
  FDataSet.Delete;
  FDataSet.Append;
  FDataSet.FieldByName('ID').AsInteger := 6;
  FDataSet.FieldByName('NAME').AsString := 'six';
  FDataSet.Post;
  Assert.IsTrue(FDataSet.CachedUpdateStatus = cusInserted);

  Assert.IsTrue(FDataSet.UpdatesPending);
  Assert.AreEqual(3, Integer(FDataSet.CountUpdatesPending));
  Assert.AreEqual('delta', ServerValue('SELECT NAME FROM ITEMS WHERE ID = 1'), 'sent before ApplyUpdates');

  FDataSet.ApplyUpdates;
  Assert.IsFalse(FDataSet.UpdatesPending);
  Assert.AreEqual('changed', ServerValue('SELECT NAME FROM ITEMS WHERE ID = 1'));
  Assert.AreEqual('0', ServerValue('SELECT COUNT(*) FROM ITEMS WHERE ID = 2'));
  Assert.AreEqual('six', ServerValue('SELECT NAME FROM ITEMS WHERE ID = 6'));
end;

procedure TDataSetFeatureTests.ApplyUpdatesResetsThePendingCount;
begin
  FDataSet.CachedUpdates := True;
  FDataSet.Open;
  FDataSet.Edit;
  FDataSet.FieldByName('NAME').AsString := 'changed';
  FDataSet.Post;
  FDataSet.ApplyUpdates;
  Assert.IsFalse(FDataSet.UpdatesPending);
  Assert.AreEqual(0, Integer(FDataSet.CountUpdatesPending));
end;

// nothing is left to send when the only change after an apply is reverted
procedure TDataSetFeatureTests.RevertAfterApplyLeavesNothingPending;
begin
  FDataSet.CachedUpdates := True;
  FDataSet.Open;
  FDataSet.Edit;
  FDataSet.FieldByName('NAME').AsString := 'changed';
  FDataSet.Post;
  FDataSet.ApplyUpdates;
  FDataSet.Edit;
  FDataSet.FieldByName('NAME').AsString := 'again';
  FDataSet.Post;
  FDataSet.RevertRecord;
  Assert.IsFalse(FDataSet.UpdatesPending);
end;

procedure TDataSetFeatureTests.CachedUpdatesCancel;
begin
  FDataSet.CachedUpdates := True;
  FDataSet.Open;
  FDataSet.Edit;
  FDataSet.FieldByName('NAME').AsString := 'changed';
  FDataSet.Post;
  FDataSet.Delete;
  FDataSet.CancelUpdates;
  Assert.IsFalse(FDataSet.UpdatesPending);
  Assert.AreEqual('12345', Ids(FDataSet));
  FDataSet.First;
  Assert.AreEqual('delta', FDataSet.FieldByName('NAME').AsString);
end;

procedure TDataSetFeatureTests.CachedUpdatesRevertRecord;
begin
  FDataSet.CachedUpdates := True;
  FDataSet.Open;
  FDataSet.Edit;
  FDataSet.FieldByName('NAME').AsString := 'first change';
  FDataSet.Post;
  FDataSet.Next;
  FDataSet.Edit;
  FDataSet.FieldByName('NAME').AsString := 'second change';
  FDataSet.Post;
  FDataSet.RevertRecord;
  Assert.AreEqual('alpha', FDataSet.FieldByName('NAME').AsString);
  FDataSet.First;
  Assert.AreEqual('first change', FDataSet.FieldByName('NAME').AsString);
end;

procedure TDataSetFeatureTests.ProtectedEditReportsLock;
var
  Other: TFIBTransaction;
  Query: TFIBQuery;
begin
  FDataSet.Options := FDataSet.Options + [poProtectedEdit];
  FDataSet.Open;
  Other := NewTransaction;
  Query := TFIBQuery.Create(nil);
  try
    Query.Database := Database;
    Query.Transaction := Other;
    Query.SQL.Text := 'UPDATE ITEMS SET AMOUNT = 0 WHERE ID = 1';
    Other.StartTransaction;
    Query.ExecQuery;

    // the lock error is a plain Exception, not an EFIBError
    Assert.WillRaiseAny(
      procedure
      begin
        FDataSet.Edit;
      end);
    Assert.IsTrue(FDataSet.State = dsBrowse);
    Assert.IsTrue(FDataSet.LockRecord(False) = lsDeadLock);
  finally
    Query.Free;
    if Other.InTransaction then
      Other.Rollback;
    Other.Free;
  end;
end;

procedure TDataSetFeatureTests.MasterDetailFollowsMaster;
var
  Detail: TFIBDataSet;
  Source: TDataSource;
begin
  ExecSQL('CREATE TABLE LINES (ID INTEGER NOT NULL PRIMARY KEY, ITEM_ID INTEGER)');
  ExecSQL('INSERT INTO LINES VALUES (7, 1)');
  ExecSQL('INSERT INTO LINES VALUES (8, 2)');
  ExecSQL('INSERT INTO LINES VALUES (9, 2)');
  Transaction.StartTransaction;
  Source := TDataSource.Create(nil);
  Detail := NewDataSet;
  try
    Source.DataSet := FDataSet;
    // the parameter takes the field ID of the master
    Detail.SelectSQL.Text := 'SELECT ID, ITEM_ID FROM LINES WHERE ITEM_ID = :ID ORDER BY ID';
    Detail.DataSource := Source;
    Detail.DetailConditions := [dcForceOpen];
    FDataSet.Open;
    Assert.IsTrue(Detail.Active);
    Assert.AreEqual('7', Ids(Detail));
    FDataSet.Next;
    Assert.AreEqual('89', Ids(Detail));
    FDataSet.Next;
    Assert.AreEqual('', Ids(Detail));
  finally
    Detail.Free;
    Source.Free;
  end;
end;

procedure TDataSetFeatureTests.LocalSort;
begin
  FDataSet.Open;
  Assert.IsTrue(FDataSet.Locate('ID', 3, []));
  FDataSet.DoSort(['NAME'], [True]);
  Assert.IsTrue(FDataSet.Sorted);
  Assert.AreEqual('NAME', UpperCase(FDataSet.SortedFields));
  Assert.AreEqual(3, Integer(FDataSet.FieldByName('ID').AsInteger), 'the current row stays current');
  Assert.AreEqual('24513', Ids(FDataSet));
  FDataSet.DoSort(['AMOUNT'], [False]);
  Assert.AreEqual('54321', Ids(FDataSet));
end;

procedure TDataSetFeatureTests.LocalFilter;
begin
  FDataSet.Open;
  FDataSet.FetchAll;
  FDataSet.Filter := 'AMOUNT > 20 and NAME <> ''echo''';
  FDataSet.Filtered := True;
  Assert.AreEqual('45', Ids(FDataSet));
  Assert.AreEqual(2, Integer(FDataSet.VisibleRecordCount));
  FDataSet.Filtered := False;
  Assert.AreEqual('12345', Ids(FDataSet));
end;

procedure TDataSetFeatureTests.ExtLocateOptions;
begin
  FDataSet.Open;
  Assert.IsFalse(FDataSet.ExtLocate('NAME', 'ECHO', []));
  Assert.IsTrue(FDataSet.ExtLocate('NAME', 'ECHO', [eloCaseInsensitive]));
  Assert.AreEqual(3, Integer(FDataSet.FieldByName('ID').AsInteger));
  Assert.IsTrue(FDataSet.ExtLocate('NAME', 'br', [eloPartialKey]));
  Assert.AreEqual(4, Integer(FDataSet.FieldByName('ID').AsInteger));
  // names with an "l": delta, alpha, charlie
  Assert.IsTrue(FDataSet.ExtLocate('NAME', '%l%', [eloWildCards]));
  Assert.AreEqual(1, Integer(FDataSet.FieldByName('ID').AsInteger));
  Assert.IsTrue(FDataSet.ExtLocateNext('NAME', '%l%', [eloWildCards]));
  Assert.AreEqual(2, Integer(FDataSet.FieldByName('ID').AsInteger));
  Assert.IsTrue(FDataSet.ExtLocateNext('NAME', '%l%', [eloWildCards]));
  Assert.AreEqual(5, Integer(FDataSet.FieldByName('ID').AsInteger));
  Assert.IsFalse(FDataSet.ExtLocateNext('NAME', '%l%', [eloWildCards]));
end;

procedure TDataSetFeatureTests.SaveAndLoadCache;
var
  Stream: TMemoryStream;
begin
  Stream := TMemoryStream.Create;
  try
    FDataSet.Open;
    FDataSet.SaveToStream(Stream, True);
    FDataSet.Close;
    Database.Execute('DELETE FROM ITEMS');
    Stream.Position := 0;
    FDataSet.LoadFromStream(Stream, True);
    Assert.IsTrue(FDataSet.Active);
    Assert.AreEqual('12345', Ids(FDataSet), 'the rows come from the stream');
    FDataSet.Last;
    Assert.AreEqual('charlie', FDataSet.FieldByName('NAME').AsString);
  finally
    Stream.Free;
  end;
end;

procedure TDataSetFeatureTests.TableInMemory;
var
  Memory: TFIBDataSet;
begin
  Memory := NewDataSet;
  try
    Memory.SelectSQL.Text :=
      'SELECT CAST(0 AS INTEGER) ID, CAST('''' AS VARCHAR(40)) NAME FROM RDB$DATABASE';
    Memory.CacheOpen;
    Assert.AreEqual(0, Integer(Memory.RecordCount));
    Memory.CacheAppend([0, 1], [1, 'one']);
    Memory.CacheAppend([0, 1], [2, 'two']);
    Memory.First;
    Memory.CacheInsert([0, 1], [3, 'three']);
    Assert.AreEqual('312', Ids(Memory));
    Memory.First;
    Memory.CacheEdit([1], ['THREE']);
    Assert.AreEqual('THREE', Memory.FieldByName('NAME').AsString);
    Memory.CacheDelete;
    Assert.AreEqual('12', Ids(Memory));
  finally
    Memory.Free;
  end;
end;

procedure TDataSetFeatureTests.CacheDeleteLeavesServer;
begin
  FDataSet.Open;
  FDataSet.FetchAll;
  FDataSet.CacheDelete;
  Assert.AreEqual('2345', Ids(FDataSet));
  Assert.IsFalse(FDataSet.UpdatesPending);
  Assert.AreEqual('5', ServerValue('SELECT COUNT(*) FROM ITEMS'));
end;

initialization
  TDUnitX.RegisterTestFixture(TDataSetFeatureTests);

end.
