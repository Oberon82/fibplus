unit Test.ScenarioLifecycle;

// The life of the components in a program: a data module read from a stream, freed in any order,
// connections closed, lost and opened again, and nothing left behind on the server

interface

uses
  System.SysUtils, System.Classes, DUnitX.TestFramework, Test.Support, FIB, FIBDatabase, FIBQuery,
  FIBDataSet, FIBStoredProc, Data.DB;

type
  [TestFixture]
  TLifecycleScenarioTests = class(TDatabaseTestCase)
  private
    // sees what is committed and what the server keeps
    FWatch: TFIBDatabase;
    // a connection which the test may close and free
    FOwnDb: TFIBDatabase;
    FOwnTr: TFIBTransaction;
    FData, FDetail: TFIBDataSet;
    FSource: TDataSource;
    FQuery: TFIBQuery;
    FModule: TDataModule;
    function Committed(const SQL: string): string;
    function Items: string;
    function Attachments: string;
    function Statements: string;
    procedure OpenOwnConnection;
    procedure SetupData(Data: TFIBDataSet; Db: TFIBDatabase; Tr: TFIBTransaction);
    procedure SetupQuery(Db: TFIBDatabase; Tr: TFIBTransaction; const SQL: string);
    procedure InsertItem(ID: Integer);
    // the connection is dropped by the server, which the component does not know yet
    procedure Kill(Db: TFIBDatabase);
    // a module of open components, saved to a stream and read back into FModule
    procedure LoadModule(DatabaseFirst: Boolean);
    function Part(const Name: string): TComponent;
    procedure CheckLoadedModule;
    procedure CheckFreedAfterLostConnection(DatabaseFirst: Boolean);
  public
    [Setup]
    procedure Setup; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    procedure LoadsModuleSavedWithDatabaseFirst;
    [Test]
    procedure LoadsModuleSavedWithDatabaseLast;
    [Test]
    procedure FreeingModuleClosesTheConnection;
    [Test]
    procedure FreeingModuleRollsBackPendingChanges;

    [Test]
    procedure FreeingTransactionClosesDataSet;
    [Test]
    procedure FreeingTransactionLeavesTheQueryUsable;
    [Test]
    procedure FreeingTransactionFollowsTimeoutAction;
    [Test]
    procedure FreeingDatabaseFirst;
    [Test]
    procedure ComponentsCanBeGivenAnotherDatabase;
    [Test]
    procedure TransactionOutlivesDataSets;
    [Test]
    procedure TransactionOutlivesOneOfItsDatabases;

    [Test]
    procedure ClosingDatabaseRollsBackAndClosesDataSets;
    [Test]
    procedure ClosingDatabaseFollowsTimeoutAction;
    [Test]
    procedure ReconnectReusesTheComponents;
    [Test]
    procedure OpenDataSetKeepsItsDatabase;
    [Test]
    procedure PreparedQueryMovesToAnotherDatabase;
    [Test]
    procedure PreparedQueryFollowsTheDatabaseOfItsTransaction;
    [Test]
    procedure PreparedDataSetFollowsTheDatabaseOfItsTransaction;
    [Test]
    procedure PreparedDataSetWritesThroughItsNewTransaction;

    [Test]
    procedure FreeingDataSetInInsertStateWritesNothing;
    [Test]
    procedure FreeingDataSetWithCachedUpdatesWritesNothing;
    [Test]
    procedure FreeingMasterBeforeDetail;
    [Test]
    procedure FreeingDataSourceBeforeDetail;

    [Test]
    procedure RepeatedUseLeavesNoStatements;
    [Test]
    procedure RepeatedConnectionsLeaveNoAttachments;
    [Test]
    procedure FreeingAfterLostConnection;
    [Test]
    [Ignore('Open issue: raises, and the test program then hangs on exit')]
    procedure FreeingDatabaseFirstAfterLostConnection;
  end;

implementation

uses
  System.Variants, FIBProps;

const
  SelectItems = 'SELECT ID, NAME FROM ITEMS ORDER BY ID';

procedure TLifecycleScenarioTests.Setup;
begin
  inherited;
  ExecSQL('CREATE TABLE ITEMS (ID INTEGER NOT NULL PRIMARY KEY, NAME VARCHAR(20))');
  ExecSQL('CREATE TABLE PARTS (ID INTEGER NOT NULL PRIMARY KEY, ITEM_ID INTEGER NOT NULL)');
  ExecSQL('CREATE PROCEDURE ADD_ITEM (ID INTEGER, NAME VARCHAR(20)) AS BEGIN ' +
    'INSERT INTO ITEMS (ID, NAME) VALUES (:ID, :NAME); END');
  ExecSQL('INSERT INTO ITEMS VALUES (1, ''one'')');
  ExecSQL('INSERT INTO ITEMS VALUES (2, ''two'')');
  ExecSQL('INSERT INTO ITEMS VALUES (3, ''three'')');
  ExecSQL('INSERT INTO PARTS VALUES (10, 1)');
  ExecSQL('INSERT INTO PARTS VALUES (20, 2)');
  FWatch := NewConnection;
end;

procedure TLifecycleScenarioTests.TearDown;
begin
  FreeAndNil(FModule);
  FreeAndNil(FQuery);
  FreeAndNil(FDetail);
  FreeAndNil(FData);
  FreeAndNil(FSource);
  FreeAndNil(FOwnTr);
  FreeAndNil(FOwnDb);
  FreeAndNil(FWatch);
  inherited;
end;

function TLifecycleScenarioTests.Committed(const SQL: string): string;
begin
  Result := VarToStr(FWatch.QueryValue(SQL, 0));
end;

function TLifecycleScenarioTests.Items: string;
begin
  Result := Committed('SELECT COUNT(*) FROM ITEMS');
end;

function TLifecycleScenarioTests.Attachments: string;
begin
  Result := Committed('SELECT COUNT(*) FROM MON$ATTACHMENTS WHERE MON$SYSTEM_FLAG = 0');
end;

function TLifecycleScenarioTests.Statements: string;
begin
  Result := Committed('SELECT COUNT(*) FROM MON$STATEMENTS WHERE MON$ATTACHMENT_ID = ' +
    IntToStr(Database.AttachmentID));
end;

procedure TLifecycleScenarioTests.OpenOwnConnection;
begin
  FOwnDb := NewConnection;
  FOwnTr := TFIBTransaction.Create(nil);
  FOwnTr.DefaultDatabase := FOwnDb;
end;

procedure TLifecycleScenarioTests.SetupData(Data: TFIBDataSet; Db: TFIBDatabase; Tr: TFIBTransaction);
begin
  Data.Database := Db;
  Data.Transaction := Tr;
  Data.UpdateTransaction := Tr;
  Data.SelectSQL.Text := SelectItems;
  Data.AutoUpdateOptions.UpdateTableName := 'ITEMS';
  Data.AutoUpdateOptions.KeyFields := 'ID';
  Data.AutoUpdateOptions.AutoReWriteSqls := True;
end;

procedure TLifecycleScenarioTests.SetupQuery(Db: TFIBDatabase; Tr: TFIBTransaction; const SQL: string);
begin
  FQuery := TFIBQuery.Create(nil);
  FQuery.Database := Db;
  FQuery.Transaction := Tr;
  FQuery.SQL.Text := SQL;
end;

procedure TLifecycleScenarioTests.InsertItem(ID: Integer);
begin
  FData.Append;
  FData.FieldByName('ID').AsInteger := ID;
  FData.FieldByName('NAME').AsString := 'new';
  FData.Post;
end;

procedure TLifecycleScenarioTests.Kill(Db: TFIBDatabase);
begin
  FWatch.Execute('DELETE FROM MON$ATTACHMENTS WHERE MON$ATTACHMENT_ID = ' + IntToStr(Db.AttachmentID));
  // the server closes it asynchronously
  Sleep(500);
end;

procedure TLifecycleScenarioTests.LoadModule(DatabaseFirst: Boolean);
var
  Module: TDataModule;
  Db: TFIBDatabase;
  Tr: TFIBTransaction;
  Master, Detail: TFIBDataSet;
  Source: TDataSource;
  Proc: TFIBStoredProc;
  Stream: TMemoryStream;
begin
  Stream := TMemoryStream.Create;
  try
    Module := TDataModule.CreateNew(nil);
    try
      Module.Name := 'LifecycleModule';
      // the components are saved and loaded in the order of their creation
      if DatabaseFirst then
      begin
        Db := TFIBDatabase.Create(Module);
        Tr := TFIBTransaction.Create(Module);
        Master := TFIBDataSet.Create(Module);
        Source := TDataSource.Create(Module);
        Detail := TFIBDataSet.Create(Module);
        Proc := TFIBStoredProc.Create(Module);
      end
      else
      begin
        Proc := TFIBStoredProc.Create(Module);
        Detail := TFIBDataSet.Create(Module);
        Source := TDataSource.Create(Module);
        Master := TFIBDataSet.Create(Module);
        Tr := TFIBTransaction.Create(Module);
        Db := TFIBDatabase.Create(Module);
      end;
      Db.Name := 'Db';
      Tr.Name := 'Tr';
      Master.Name := 'Master';
      Source.Name := 'Source';
      Detail.Name := 'Detail';
      Proc.Name := 'Proc';

      Db.DBName := Database.DBName;
      Db.LibraryName := Database.LibraryName;
      UseTestAPI(Db);
      Db.SQLDialect := 3;
      Db.DBParams.Assign(Database.DBParams);
      Tr.DefaultDatabase := Db;
      Db.DefaultTransaction := Tr;
      Db.Open;

      SetupData(Master, Db, Tr);
      Source.DataSet := Master;
      Detail.Database := Db;
      Detail.Transaction := Tr;
      Detail.SelectSQL.Text := 'SELECT ID, ITEM_ID FROM PARTS WHERE ITEM_ID = :MAS_ID ORDER BY ID';
      Detail.DataSource := Source;
      Detail.DetailConditions := [dcForceOpen];
      Proc.Database := Db;
      Proc.Transaction := Tr;
      Proc.StoredProcName := 'ADD_ITEM';

      Tr.StartTransaction;
      Master.Open;
      if not Detail.Active then
        Detail.Open;
      Stream.WriteComponent(Module);
    finally
      Module.Free;
    end;

    Stream.Position := 0;
    FModule := TDataModule.CreateNew(nil);
    Stream.ReadComponent(FModule);
  finally
    Stream.Free;
  end;
end;

function TLifecycleScenarioTests.Part(const Name: string): TComponent;
begin
  Result := FModule.FindComponent(Name);
  Assert.IsNotNull(Result, Name);
end;

procedure TLifecycleScenarioTests.CheckLoadedModule;
var
  Db: TFIBDatabase;
  Tr: TFIBTransaction;
  Master, Detail: TFIBDataSet;
  Proc: TFIBStoredProc;
begin
  Db := Part('Db') as TFIBDatabase;
  Tr := Part('Tr') as TFIBTransaction;
  Master := Part('Master') as TFIBDataSet;
  Detail := Part('Detail') as TFIBDataSet;
  Proc := Part('Proc') as TFIBStoredProc;

  Assert.IsTrue(Db.Connected, 'database');
  Assert.IsTrue(Tr.InTransaction, 'transaction');
  Assert.IsTrue(Db.DefaultTransaction = Tr, 'default transaction');
  Assert.IsTrue((Master.Database = Db) and (Master.Transaction = Tr), 'links of the dataset');
  Assert.IsTrue(Master.Active, 'master');
  Assert.AreEqual('one', Master.FieldByName('NAME').AsString);
  Assert.IsTrue(Detail.Active, 'detail');
  Assert.AreEqual(10, Detail.FieldByName('ID').AsInteger);
  Master.Next;
  Assert.AreEqual(20, Detail.FieldByName('ID').AsInteger);

  // the generated statements and the parameters of the procedure work
  Master.Edit;
  Master.FieldByName('NAME').AsString := 'changed';
  Master.Post;
  Proc.ParamByName('ID').AsInteger := 4;
  Proc.ParamByName('NAME').AsString := 'four';
  Proc.ExecProc;
  Tr.Commit;
  Assert.AreEqual('changed', Committed('SELECT NAME FROM ITEMS WHERE ID = 2'));
  Assert.AreEqual('4', Items);
end;

procedure TLifecycleScenarioTests.LoadsModuleSavedWithDatabaseFirst;
begin
  LoadModule(True);
  CheckLoadedModule;
end;

procedure TLifecycleScenarioTests.LoadsModuleSavedWithDatabaseLast;
begin
  LoadModule(False);
  CheckLoadedModule;
end;

procedure TLifecycleScenarioTests.FreeingModuleClosesTheConnection;
var
  Before: string;
  DatabaseFirst: Boolean;
begin
  Before := Attachments;
  for DatabaseFirst := False to True do
  begin
    LoadModule(DatabaseFirst);
    Assert.AreNotEqual(Before, Attachments);
    FreeAndNil(FModule);
    Assert.AreEqual(Before, Attachments);
  end;
end;

procedure TLifecycleScenarioTests.FreeingModuleRollsBackPendingChanges;
var
  Proc: TFIBStoredProc;
  DatabaseFirst: Boolean;
begin
  for DatabaseFirst := False to True do
  begin
    LoadModule(DatabaseFirst);
    Proc := Part('Proc') as TFIBStoredProc;
    Proc.ParamByName('ID').AsInteger := 4;
    Proc.ExecProc;
    FreeAndNil(FModule);
    Assert.AreEqual('3', Items);
  end;
end;

procedure TLifecycleScenarioTests.FreeingTransactionClosesDataSet;
begin
  OpenOwnConnection;
  FData := TFIBDataSet.Create(nil);
  SetupData(FData, FOwnDb, FOwnTr);
  FOwnTr.StartTransaction;
  FData.Open;
  InsertItem(4);
  FreeAndNil(FOwnTr);
  Assert.IsFalse(FData.Active);
  Assert.IsNull(FData.Transaction);
  Assert.IsNull(FData.UpdateTransaction);
  Assert.AreEqual('3', Items);
  // the dataset goes on with another transaction; the database first, see
  // PreparedQueryFollowsTheDatabaseOfItsTransaction
  FData.Database := Database;
  FData.Transaction := Transaction;
  FData.UpdateTransaction := Transaction;
  Transaction.StartTransaction;
  FData.Open;
  InsertItem(5);
  Transaction.Commit;
  Assert.AreEqual('4', Items);
end;

procedure TLifecycleScenarioTests.FreeingTransactionLeavesTheQueryUsable;
begin
  OpenOwnConnection;
  SetupQuery(FOwnDb, FOwnTr, SelectItems);
  FOwnTr.StartTransaction;
  FQuery.ExecQuery;
  Assert.IsTrue(FQuery.Open);
  FreeAndNil(FOwnTr);
  Assert.IsFalse(FQuery.Open);
  Assert.IsNull(FQuery.Transaction);
  FOwnTr := TFIBTransaction.Create(nil);
  FOwnTr.DefaultDatabase := FOwnDb;
  FQuery.Transaction := FOwnTr;
  FOwnTr.StartTransaction;
  FQuery.ExecQuery;
  Assert.AreEqual(1, FQuery.Fields[0].AsInteger);
end;

procedure TLifecycleScenarioTests.FreeingTransactionFollowsTimeoutAction;
begin
  OpenOwnConnection;
  FOwnTr.TimeoutAction := TACommit;
  SetupQuery(FOwnDb, FOwnTr, 'INSERT INTO ITEMS (ID) VALUES (4)');
  FOwnTr.StartTransaction;
  FQuery.ExecQuery;
  FreeAndNil(FOwnTr);
  Assert.AreEqual('4', Items);
end;

procedure TLifecycleScenarioTests.FreeingDatabaseFirst;
begin
  OpenOwnConnection;
  FData := TFIBDataSet.Create(nil);
  SetupData(FData, FOwnDb, FOwnTr);
  SetupQuery(FOwnDb, FOwnTr, SelectItems);
  FOwnTr.StartTransaction;
  FData.Open;
  InsertItem(4);
  FQuery.ExecQuery;
  FreeAndNil(FOwnDb);
  Assert.IsFalse(FData.Active, 'dataset');
  Assert.IsNull(FData.Database);
  Assert.IsFalse(FQuery.Open, 'query');
  Assert.IsNull(FQuery.Database);
  Assert.IsFalse(FOwnTr.InTransaction, 'transaction');
  Assert.IsNull(FOwnTr.DefaultDatabase);
  Assert.AreEqual('3', Items);
end;

procedure TLifecycleScenarioTests.ComponentsCanBeGivenAnotherDatabase;
begin
  OpenOwnConnection;
  FData := TFIBDataSet.Create(nil);
  SetupData(FData, FOwnDb, FOwnTr);
  SetupQuery(FOwnDb, FOwnTr, SelectItems);
  FOwnTr.StartTransaction;
  FData.Open;
  FQuery.ExecQuery;
  FreeAndNil(FOwnDb);
  FreeAndNil(FOwnTr);

  FData.Database := Database;
  FData.Transaction := Transaction;
  FData.UpdateTransaction := Transaction;
  FQuery.Database := Database;
  FQuery.Transaction := Transaction;
  Transaction.StartTransaction;
  FData.Open;
  InsertItem(4);
  FQuery.ExecQuery;
  Assert.AreEqual(1, FQuery.Fields[0].AsInteger);
  FQuery.Close;
  Transaction.Commit;
  Assert.AreEqual('4', Items);
end;

procedure TLifecycleScenarioTests.TransactionOutlivesDataSets;
var
  Sets: array[0..9] of TFIBDataSet;
  Update: TFIBTransaction;
  i: Integer;
begin
  Update := TFIBTransaction.Create(nil);
  try
    Update.DefaultDatabase := Database;
    Transaction.StartTransaction;
    for i := 0 to High(Sets) do
    begin
      Sets[i] := TFIBDataSet.Create(nil);
      SetupData(Sets[i], Database, Transaction);
      if Odd(i) then
        Sets[i].UpdateTransaction := Update;
      Sets[i].Open;
    end;
    // every second one first, then the rest
    for i := 0 to High(Sets) do
      if Odd(i) then
        FreeAndNil(Sets[i]);
    Transaction.Commit;
    Transaction.StartTransaction;
    for i := 0 to High(Sets) do
      FreeAndNil(Sets[i]);
    Transaction.Rollback;
    Transaction.StartTransaction;
    Update.StartTransaction;
    Update.Commit;
    Transaction.Commit;
    Assert.IsFalse(Transaction.InTransaction);
    Assert.IsFalse(Update.InTransaction);
  finally
    Update.Free;
  end;
end;

procedure TLifecycleScenarioTests.TransactionOutlivesOneOfItsDatabases;
begin
  OpenOwnConnection;
  FreeAndNil(FOwnTr);
  FOwnDb.DefaultTransaction := Transaction;
  Assert.AreEqual(2, Integer(Transaction.DatabaseCount));
  FreeAndNil(FOwnDb);
  Assert.AreEqual(1, Integer(Transaction.DatabaseCount));
  Assert.IsTrue(Transaction.DefaultDatabase = Database);
  SetupQuery(Database, Transaction, 'INSERT INTO ITEMS (ID) VALUES (4)');
  Transaction.StartTransaction;
  FQuery.ExecQuery;
  Transaction.Commit;
  Assert.AreEqual('4', Items);
end;

procedure TLifecycleScenarioTests.ClosingDatabaseRollsBackAndClosesDataSets;
begin
  OpenOwnConnection;
  FData := TFIBDataSet.Create(nil);
  SetupData(FData, FOwnDb, FOwnTr);
  FOwnTr.StartTransaction;
  FData.Open;
  InsertItem(4);
  FOwnDb.Close;
  Assert.IsFalse(FData.Active);
  Assert.IsFalse(FOwnTr.InTransaction);
  Assert.AreEqual('3', Items);
end;

procedure TLifecycleScenarioTests.ClosingDatabaseFollowsTimeoutAction;
begin
  OpenOwnConnection;
  FOwnTr.TimeoutAction := TACommit;
  FData := TFIBDataSet.Create(nil);
  SetupData(FData, FOwnDb, FOwnTr);
  FOwnTr.StartTransaction;
  FData.Open;
  InsertItem(4);
  FOwnDb.Close;
  Assert.IsFalse(FData.Active);
  Assert.IsFalse(FOwnTr.InTransaction);
  Assert.AreEqual('4', Items);
end;

procedure TLifecycleScenarioTests.ReconnectReusesTheComponents;
var
  Proc: TFIBStoredProc;
  i: Integer;
begin
  OpenOwnConnection;
  FData := TFIBDataSet.Create(nil);
  SetupData(FData, FOwnDb, FOwnTr);
  SetupQuery(FOwnDb, FOwnTr, 'SELECT COUNT(*) FROM ITEMS WHERE ID > :ID');
  Proc := TFIBStoredProc.Create(nil);
  try
    Proc.Database := FOwnDb;
    Proc.Transaction := FOwnTr;
    Proc.StoredProcName := 'ADD_ITEM';
    for i := 1 to 3 do
    begin
      if not FOwnDb.Connected then
        FOwnDb.Open;
      FOwnTr.StartTransaction;
      Proc.ParamByName('ID').AsInteger := 3 + i;
      Proc.ExecProc;
      FData.Open;
      FData.Last;
      Assert.AreEqual(3 + i, FData.FieldByName('ID').AsInteger);
      FData.Edit;
      FData.FieldByName('NAME').AsString := 'round ' + IntToStr(i);
      FData.Post;
      FQuery.ParamByName('ID').AsInteger := 0;
      FQuery.ExecQuery;
      Assert.AreEqual(3 + i, FQuery.Fields[0].AsInteger);
      FQuery.Close;
      FOwnTr.Commit;
      FOwnDb.Close;
    end;
  finally
    Proc.Free;
  end;
  Assert.AreEqual('6', Items);
  Assert.AreEqual('round 3', Committed('SELECT NAME FROM ITEMS WHERE ID = 6'));
end;

procedure TLifecycleScenarioTests.OpenDataSetKeepsItsDatabase;
var
  Raised: Boolean;
begin
  OpenOwnConnection;
  FData := TFIBDataSet.Create(nil);
  SetupData(FData, Database, Transaction);
  Transaction.StartTransaction;
  FData.Open;
  Raised := False;
  try
    FData.Database := FOwnDb;
  except
    on Exception do
      Raised := True;
  end;
  Assert.IsTrue(Raised, 'database changed');
  Raised := False;
  try
    FData.Transaction := FOwnTr;
  except
    on Exception do
      Raised := True;
  end;
  Assert.IsTrue(Raised, 'transaction changed');
  Assert.IsTrue(FData.Database = Database);
  Assert.IsTrue(FData.Transaction = Transaction);
  InsertItem(4);
  Transaction.Commit;
  Assert.AreEqual('4', Items);
end;

procedure TLifecycleScenarioTests.PreparedQueryMovesToAnotherDatabase;
begin
  OpenOwnConnection;
  SetupQuery(Database, Transaction, 'SELECT CURRENT_CONNECTION FROM RDB$DATABASE');
  Transaction.StartTransaction;
  FQuery.ExecQuery;
  Assert.AreEqual(Int64(Database.AttachmentID), FQuery.Fields[0].AsInt64);
  FQuery.Close;
  Transaction.Commit;

  FQuery.Database := FOwnDb;
  FQuery.Transaction := FOwnTr;
  FOwnTr.StartTransaction;
  FQuery.ExecQuery;
  Assert.AreEqual(Int64(FOwnDb.AttachmentID), FQuery.Fields[0].AsInt64);
end;

// a transaction of another database moves the query there by itself
procedure TLifecycleScenarioTests.PreparedQueryFollowsTheDatabaseOfItsTransaction;
begin
  OpenOwnConnection;
  SetupQuery(Database, Transaction, 'SELECT CURRENT_CONNECTION FROM RDB$DATABASE');
  Transaction.StartTransaction;
  FQuery.ExecQuery;
  FQuery.Close;
  Transaction.Commit;

  FQuery.Transaction := FOwnTr;
  Assert.IsTrue(FQuery.Database = FOwnDb);
  FOwnTr.StartTransaction;
  FQuery.ExecQuery;
  Assert.AreEqual(Int64(FOwnDb.AttachmentID), FQuery.Fields[0].AsInt64);
end;

procedure TLifecycleScenarioTests.PreparedDataSetFollowsTheDatabaseOfItsTransaction;
begin
  OpenOwnConnection;
  FData := TFIBDataSet.Create(nil);
  SetupData(FData, Database, Transaction);
  FData.SelectSQL.Text := 'SELECT CURRENT_CONNECTION AS CON FROM RDB$DATABASE';
  Transaction.StartTransaction;
  FData.Open;
  FData.Close;
  Transaction.Commit;

  FData.Transaction := FOwnTr;
  Assert.IsTrue(FData.Database = FOwnDb);
  FOwnTr.StartTransaction;
  FData.Open;
  Assert.AreEqual(Int64(FOwnDb.AttachmentID), Int64(FData.FieldByName('CON').AsInteger));
end;

// the statements which write are prepared on the old connection too
procedure TLifecycleScenarioTests.PreparedDataSetWritesThroughItsNewTransaction;
begin
  OpenOwnConnection;
  FData := TFIBDataSet.Create(nil);
  SetupData(FData, Database, Transaction);
  Transaction.StartTransaction;
  FData.Open;
  InsertItem(4);
  FData.Close;
  Transaction.Commit;

  FData.Transaction := FOwnTr;
  FOwnTr.StartTransaction;
  FData.Open;
  InsertItem(5);
  FOwnTr.Commit;
  Assert.AreEqual('5', Items);
end;

procedure TLifecycleScenarioTests.FreeingDataSetInInsertStateWritesNothing;
begin
  FData := TFIBDataSet.Create(nil);
  SetupData(FData, Database, Transaction);
  Transaction.StartTransaction;
  FData.Open;
  FData.Append;
  FData.FieldByName('ID').AsInteger := 4;
  FreeAndNil(FData);
  Transaction.Commit;
  Assert.AreEqual('3', Items);
end;

procedure TLifecycleScenarioTests.FreeingDataSetWithCachedUpdatesWritesNothing;
begin
  FData := TFIBDataSet.Create(nil);
  SetupData(FData, Database, Transaction);
  FData.CachedUpdates := True;
  Transaction.StartTransaction;
  FData.Open;
  InsertItem(4);
  FData.First;
  FData.Delete;
  Assert.IsTrue(FData.UpdatesPending);
  FreeAndNil(FData);
  Transaction.Commit;
  Assert.AreEqual('3', Items);
  Assert.AreEqual('one', Committed('SELECT NAME FROM ITEMS WHERE ID = 1'));
end;

procedure TLifecycleScenarioTests.FreeingMasterBeforeDetail;
begin
  FData := TFIBDataSet.Create(nil);
  SetupData(FData, Database, Transaction);
  FSource := TDataSource.Create(nil);
  FSource.DataSet := FData;
  FDetail := TFIBDataSet.Create(nil);
  FDetail.Database := Database;
  FDetail.Transaction := Transaction;
  FDetail.SelectSQL.Text := 'SELECT ID, ITEM_ID FROM PARTS WHERE ITEM_ID = :MAS_ID ORDER BY ID';
  FDetail.DataSource := FSource;
  Transaction.StartTransaction;
  FData.Open;
  FDetail.Open;
  Assert.AreEqual(10, FDetail.FieldByName('ID').AsInteger);

  FreeAndNil(FData);
  Assert.IsNull(FSource.DataSet);
  FDetail.Close;
  FDetail.DataSource := nil;
  FDetail.ParamByName('MAS_ID').AsInteger := 2;
  FDetail.Open;
  Assert.AreEqual(20, FDetail.FieldByName('ID').AsInteger);
end;

procedure TLifecycleScenarioTests.FreeingDataSourceBeforeDetail;
begin
  FData := TFIBDataSet.Create(nil);
  SetupData(FData, Database, Transaction);
  FSource := TDataSource.Create(nil);
  FSource.DataSet := FData;
  FDetail := TFIBDataSet.Create(nil);
  FDetail.Database := Database;
  FDetail.Transaction := Transaction;
  FDetail.SelectSQL.Text := 'SELECT ID, ITEM_ID FROM PARTS WHERE ITEM_ID = :MAS_ID ORDER BY ID';
  FDetail.DataSource := FSource;
  Transaction.StartTransaction;
  FData.Open;
  FDetail.Open;

  FreeAndNil(FSource);
  Assert.IsNull(FDetail.DataSource);
  FData.Next;
  Assert.AreEqual(2, FData.FieldByName('ID').AsInteger);
  FreeAndNil(FData);
  Transaction.Commit;
  Assert.IsFalse(FDetail.Active);
end;

procedure TLifecycleScenarioTests.RepeatedUseLeavesNoStatements;
var
  After: string;

  procedure Use(ID: Integer);
  var
    Proc: TFIBStoredProc;
  begin
    FData := TFIBDataSet.Create(nil);
    SetupData(FData, Database, Transaction);
    SetupQuery(Database, Transaction, SelectItems);
    Proc := TFIBStoredProc.Create(nil);
    try
      Proc.Database := Database;
      Proc.Transaction := Transaction;
      Proc.StoredProcName := 'ADD_ITEM';
      Transaction.StartTransaction;
      Proc.ParamByName('ID').AsInteger := ID;
      Proc.ExecProc;
      FData.Open;
      InsertItem(ID + 1000);
      FData.Refresh;
      FData.Delete;
      FQuery.ExecQuery;
    finally
      Proc.Free;
      FreeAndNil(FQuery);
      FreeAndNil(FData);
    end;
    Transaction.Commit;
  end;

var
  i: Integer;
begin
  // the first rounds fill the caches
  for i := 1 to 3 do
    Use(100 + i);
  After := Statements;
  for i := 4 to 30 do
    Use(100 + i);
  Assert.AreEqual(After, Statements);
  Assert.AreEqual('33', Items);
end;

procedure TLifecycleScenarioTests.RepeatedConnectionsLeaveNoAttachments;
var
  Before: string;
  i: Integer;
begin
  Before := Attachments;
  for i := 1 to 10 do
  begin
    OpenOwnConnection;
    FData := TFIBDataSet.Create(nil);
    SetupData(FData, FOwnDb, FOwnTr);
    FOwnTr.StartTransaction;
    FData.Open;
    // the database goes first in every second round
    if Odd(i) then
      FreeAndNil(FOwnDb);
    FreeAndNil(FData);
    FreeAndNil(FOwnTr);
    FreeAndNil(FOwnDb);
  end;
  Assert.AreEqual(Before, Attachments);
end;

procedure TLifecycleScenarioTests.CheckFreedAfterLostConnection(DatabaseFirst: Boolean);
var
  Before: string;
begin
  Before := Attachments;
  OpenOwnConnection;
  FData := TFIBDataSet.Create(nil);
  SetupData(FData, FOwnDb, FOwnTr);
  SetupQuery(FOwnDb, FOwnTr, SelectItems);
  FOwnTr.StartTransaction;
  FData.Open;
  InsertItem(4);
  FQuery.ExecQuery;
  Kill(FOwnDb);
  // a program which ends must be able to free everything
  if DatabaseFirst then
    FreeAndNil(FOwnDb);
  FreeAndNil(FQuery);
  FreeAndNil(FData);
  FreeAndNil(FOwnTr);
  FreeAndNil(FOwnDb);
  Assert.AreEqual(Before, Attachments);
  Assert.AreEqual('3', Items);
end;

procedure TLifecycleScenarioTests.FreeingAfterLostConnection;
begin
  CheckFreedAfterLostConnection(False);
end;

procedure TLifecycleScenarioTests.FreeingDatabaseFirstAfterLostConnection;
begin
  CheckFreedAfterLostConnection(True);
end;

initialization
  // for reading the data module
  System.Classes.RegisterClasses([TFIBDatabase, TFIBTransaction, TFIBDataSet, TFIBStoredProc, TDataSource]);
  TDUnitX.RegisterTestFixture(TLifecycleScenarioTests);

end.
