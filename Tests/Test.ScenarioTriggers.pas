unit Test.ScenarioTriggers;

// Logic on the server: triggers which fill in and refuse values, RETURNING, updatable views,
// selectable and executable procedures, errors in the middle of them and cascading deletes

interface

uses
  System.SysUtils, DUnitX.TestFramework, Test.Support, FIB, FIBDatabase, FIBQuery, FIBDataSet,
  FIBStoredProc, Data.DB;

type
  [TestFixture]
  TTriggerScenarioTests = class(TDatabaseTestCase)
  private
    FData, FDetail: TFIBDataSet;
    FSource: TDataSource;
    FQuery: TFIBQuery;
    FMessage: string;
    // a statement without parameters: the ':' of PSQL stays
    procedure DDL(const SQL: string);
    // as the transaction of the datasets sees it, while it is active
    function Server(const SQL: string): string;
    procedure StartTransaction;
    // ORDERS with ID from the generator before Post
    procedure OpenOrders;
    // ORDERS with the statements made for every Post, with RETURNING
    procedure OpenOrdersReturning;
    procedure SetupOpen;
    procedure AddOrder(const Name: string; Amount: Integer);
    procedure OpenMasterAndLines;
    procedure PostError(DataSet: TDataSet; E: EDatabaseError; var Action: TDataAction);
    procedure SkipError(DataSet: TDataSet; E: EFIBError; UpdateKind: TUpdateKind;
      var UpdateAction: TFIBUpdateAction);
    // cached rows with the amounts, the negative ones are refused by the trigger
    procedure CacheOrders(const Amounts: array of Integer; UseExecuteBlock: Boolean);
    procedure FailedApplyCanBeRepeated(UseExecuteBlock: Boolean);
  public
    [Setup]
    procedure Setup; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    procedure InsertWithReturningShowsServerValues;
    [Test]
    procedure UpdateShowsTriggerValues;
    [Test]
    procedure RefreshAfterPostShowsServerValues;
    [Test]
    procedure IdFromTriggerComesBackByReturning;
    [Test]
    procedure ExecuteProcedureAsInsertSQL;

    [Test]
    procedure RefusedInsertStaysInInsertState;
    [Test]
    procedure RefusedUpdateKeepsTheRow;
    [Test]
    procedure PostErrorEventSeesTheMessage;
    [Test]
    procedure RefusedDeleteKeepsTheRow;
    [Test]
    procedure RefusedStatementLeavesNoTraceOfAfterTrigger;
    [Test]
    procedure RefusedPostWithAutoCommit;

    [Test]
    procedure RefusedApplyUpdatesCanBeRepeated;
    [Test]
    procedure RefusedExecuteBlockCanBeRepeated;
    [Test]
    procedure ApplyUpdatesSkipsTheRefusedRow;
    [Test]
    procedure FailedApplyUpdatesCountsWhatWaits;
    [Test]
    procedure CachedRowsGetServerValues;

    [Test]
    procedure MasterIsRefreshedByTheDetail;
    [Test]
    procedure CascadingDeleteOfTheMaster;
    [Test]
    procedure ViewWithTriggers;

    [Test]
    procedure SelectableProcedureInDataSet;
    [Test]
    procedure RefreshOfSelectableProcedure;
    [Test]
    procedure ProcedureOutputsDoNotStay;
    [Test]
    procedure ErrorInTheMiddleOfProcedure;
    [Test]
    procedure ErrorWhileFetchingFromProcedure;
    [Test]
    procedure ReturningOfSeveralRows;
  end;

implementation

uses
  System.Variants, FIBProps;

const
  Select = 'SELECT ID, NAME, AMOUNT, CREATED, VERSION, TOTAL, STATUS FROM ORDERS';

procedure TTriggerScenarioTests.Setup;
begin
  inherited;
  DDL('CREATE TABLE ORDERS (ID INTEGER NOT NULL PRIMARY KEY, NAME VARCHAR(40), AMOUNT INTEGER, ' +
    'CREATED TIMESTAMP, VERSION INTEGER, TOTAL COMPUTED BY (AMOUNT * 2), STATUS VARCHAR(10) DEFAULT ''new'')');
  DDL('CREATE TABLE LINES (ID INTEGER NOT NULL PRIMARY KEY, QTY INTEGER, ' +
    'ORDER_ID INTEGER NOT NULL REFERENCES ORDERS (ID) ON DELETE CASCADE)');
  DDL('CREATE TABLE ORDER_LOG (ORDER_ID INTEGER, ACTION VARCHAR(10))');
  DDL('CREATE SEQUENCE GEN_ORDERS');
  DDL('CREATE EXCEPTION E_NEGATIVE ''amount below zero''');
  DDL('CREATE EXCEPTION E_LOCKED ''the order is locked''');
  DDL('CREATE TRIGGER ORDERS_BI FOR ORDERS BEFORE INSERT AS BEGIN ' +
    'IF (NEW.ID IS NULL) THEN NEW.ID = NEXT VALUE FOR GEN_ORDERS; ' +
    'NEW.CREATED = CURRENT_TIMESTAMP; NEW.VERSION = 1; ' +
    'IF (NEW.NAME IS NULL) THEN NEW.NAME = ''noname''; END');
  DDL('CREATE TRIGGER ORDERS_BU FOR ORDERS BEFORE UPDATE AS BEGIN ' +
    'NEW.VERSION = COALESCE(OLD.VERSION, 0) + 1; END');
  DDL('CREATE TRIGGER ORDERS_CHECK FOR ORDERS BEFORE INSERT OR UPDATE POSITION 1 AS BEGIN ' +
    'IF (NEW.AMOUNT < 0) THEN EXCEPTION E_NEGATIVE; END');
  DDL('CREATE TRIGGER ORDERS_BD FOR ORDERS BEFORE DELETE AS BEGIN ' +
    'IF (OLD.STATUS = ''locked'') THEN EXCEPTION E_LOCKED; END');
  // writes the log first, then refuses
  DDL('CREATE TRIGGER ORDERS_AI FOR ORDERS AFTER INSERT AS BEGIN ' +
    'INSERT INTO ORDER_LOG VALUES (NEW.ID, ''insert''); ' +
    'IF (NEW.NAME = ''refused'') THEN EXCEPTION E_LOCKED; END');
  DDL('CREATE TRIGGER LINES_SUM FOR LINES AFTER INSERT OR UPDATE OR DELETE AS BEGIN ' +
    'UPDATE ORDERS O SET AMOUNT = COALESCE((SELECT SUM(QTY) FROM LINES L WHERE L.ORDER_ID = O.ID), 0) ' +
    'WHERE O.ID = NEW.ORDER_ID OR O.ID = OLD.ORDER_ID; END');

  FData := TFIBDataSet.Create(nil);
  FData.Database := Database;
  FData.Transaction := Transaction;
  FData.UpdateTransaction := Transaction;
  FDetail := TFIBDataSet.Create(nil);
  FDetail.Database := Database;
  FDetail.Transaction := Transaction;
  FDetail.UpdateTransaction := Transaction;
  FSource := TDataSource.Create(nil);
  FQuery := TFIBQuery.Create(nil);
  FQuery.Database := Database;
  FQuery.Transaction := Transaction;
  FMessage := '';
end;

procedure TTriggerScenarioTests.TearDown;
begin
  FreeAndNil(FQuery);
  FreeAndNil(FDetail);
  FreeAndNil(FSource);
  FreeAndNil(FData);
  inherited;
end;

procedure TTriggerScenarioTests.DDL(const SQL: string);
var
  Query: TFIBQuery;
begin
  Query := TFIBQuery.Create(nil);
  try
    Query.Database := Database;
    Query.Transaction := Transaction;
    Query.ParamCheck := False;
    Query.SQL.Text := SQL;
    StartTransaction;
    Query.ExecQuery;
    Transaction.Commit;
  finally
    Query.Free;
  end;
end;

function TTriggerScenarioTests.Server(const SQL: string): string;
begin
  if Transaction.InTransaction then
    Result := VarToStr(Database.QueryValue(SQL, 0, Transaction))
  else
    Result := VarToStr(Database.QueryValue(SQL, 0));
end;

procedure TTriggerScenarioTests.StartTransaction;
begin
  if not Transaction.InTransaction then
    Transaction.StartTransaction;
end;

procedure TTriggerScenarioTests.SetupOpen;
begin
  FData.SelectSQL.Text := Select + ' ORDER BY ID';
  FData.AutoUpdateOptions.UpdateTableName := 'ORDERS';
  FData.AutoUpdateOptions.KeyFields := 'ID';
  StartTransaction;
end;

procedure TTriggerScenarioTests.OpenOrders;
begin
  SetupOpen;
  FData.AutoUpdateOptions.AutoReWriteSqls := True;
  FData.AutoUpdateOptions.GeneratorName := 'GEN_ORDERS';
  FData.AutoUpdateOptions.WhenGetGenID := wgBeforePost;
  FData.Open;
  FData.FieldByName('ID').Required := False;
end;

procedure TTriggerScenarioTests.OpenOrdersReturning;
begin
  SetupOpen;
  FData.AutoUpdateOptions.AutoReWriteSqls := True;
  FData.AutoUpdateOptions.UpdateOnlyModifiedFields := True;
  FData.AutoUpdateOptions.UseReturningFields := [rfAll];
  FData.Open;
  // the trigger gives it
  FData.FieldByName('ID').Required := False;
end;

procedure TTriggerScenarioTests.AddOrder(const Name: string; Amount: Integer);
begin
  FData.Append;
  FData.FieldByName('NAME').AsString := Name;
  FData.FieldByName('AMOUNT').AsInteger := Amount;
  FData.Post;
end;

procedure TTriggerScenarioTests.InsertWithReturningShowsServerValues;
begin
  OpenOrdersReturning;
  AddOrder('first', 10);
  Assert.AreEqual(1, FData.FieldByName('ID').AsInteger, 'ID of the trigger');
  Assert.AreEqual(1, FData.FieldByName('VERSION').AsInteger);
  Assert.IsFalse(FData.FieldByName('CREATED').IsNull, 'CREATED');
  Assert.AreEqual('new', FData.FieldByName('STATUS').AsString, 'default of the column');
  Assert.AreEqual(20, FData.FieldByName('TOTAL').AsInteger, 'computed column');
  AddOrder('second', 20);
  Assert.AreEqual(2, FData.FieldByName('ID').AsInteger);
  Assert.AreEqual('2', Server('SELECT COUNT(*) FROM ORDERS'));
end;

procedure TTriggerScenarioTests.UpdateShowsTriggerValues;
begin
  OpenOrdersReturning;
  AddOrder('first', 10);
  FData.Edit;
  FData.FieldByName('AMOUNT').AsInteger := 50;
  FData.Post;
  Assert.AreEqual(2, FData.FieldByName('VERSION').AsInteger, 'VERSION');
  Assert.AreEqual(100, FData.FieldByName('TOTAL').AsInteger, 'TOTAL');
  FData.Edit;
  FData.FieldByName('NAME').AsString := 'renamed';
  FData.Post;
  Assert.AreEqual(3, FData.FieldByName('VERSION').AsInteger);
  Assert.AreEqual(50, FData.FieldByName('AMOUNT').AsInteger, 'not changed');
end;

procedure TTriggerScenarioTests.RefreshAfterPostShowsServerValues;
begin
  OpenOrders;
  FData.Append;
  FData.FieldByName('AMOUNT').AsInteger := 10;
  FData.Post;
  Assert.IsTrue(FData.FieldByName('ID').AsInteger > 0);
  Assert.AreEqual('noname', FData.FieldByName('NAME').AsString);
  Assert.AreEqual(1, FData.FieldByName('VERSION').AsInteger);
  Assert.AreEqual(20, FData.FieldByName('TOTAL').AsInteger);
  Assert.IsFalse(FData.FieldByName('CREATED').IsNull);
  FData.Edit;
  FData.FieldByName('AMOUNT').AsInteger := 11;
  FData.Post;
  Assert.AreEqual(2, FData.FieldByName('VERSION').AsInteger);
  Assert.AreEqual(22, FData.FieldByName('TOTAL').AsInteger);
end;

procedure TTriggerScenarioTests.IdFromTriggerComesBackByReturning;
begin
  SetupOpen;
  FData.AutoUpdateOptions.AutoReWriteSqls := True;
  FData.AutoUpdateOptions.UseReturningFields := [rfKeyFields];
  FData.Open;
  FData.FieldByName('ID').Required := False;
  FData.Append;
  FData.FieldByName('AMOUNT').AsInteger := 10;
  FData.Post;
  Assert.AreEqual(1, FData.FieldByName('ID').AsInteger, 'returned');
  // the refresh after Post finds the row by the returned key
  Assert.AreEqual('noname', FData.FieldByName('NAME').AsString);
  Assert.AreEqual(1, FData.FieldByName('VERSION').AsInteger);
  FData.Edit;
  FData.FieldByName('AMOUNT').AsInteger := 30;
  FData.Post;
  Assert.AreEqual('30', Server('SELECT AMOUNT FROM ORDERS WHERE ID = 1'));
end;

procedure TTriggerScenarioTests.ExecuteProcedureAsInsertSQL;
begin
  DDL('CREATE PROCEDURE ADD_ORDER (A_NAME VARCHAR(40), A_AMOUNT INTEGER) ' +
    'RETURNS (ID INTEGER, VERSION INTEGER, STATUS VARCHAR(10)) AS BEGIN ' +
    'INSERT INTO ORDERS (NAME, AMOUNT) VALUES (:A_NAME, :A_AMOUNT) ' +
    'RETURNING ID, VERSION, STATUS INTO :ID, :VERSION, :STATUS; END');
  SetupOpen;
  FData.InsertSQL.Text := 'EXECUTE PROCEDURE ADD_ORDER (:NEW_NAME, :NEW_AMOUNT)';
  FData.Open;
  FData.FieldByName('ID').Required := False;
  AddOrder('by procedure', 5);
  Assert.AreEqual(1, FData.FieldByName('ID').AsInteger);
  Assert.AreEqual(1, FData.FieldByName('VERSION').AsInteger);
  Assert.AreEqual('new', FData.FieldByName('STATUS').AsString);
  Assert.AreEqual('by procedure', FData.FieldByName('NAME').AsString, 'not an output of the procedure');
  Assert.AreEqual(5, FData.FieldByName('AMOUNT').AsInteger);
end;

procedure TTriggerScenarioTests.RefusedInsertStaysInInsertState;
var
  ID: Integer;
begin
  OpenOrders;
  FData.Append;
  FData.FieldByName('NAME').AsString := 'bad';
  FData.FieldByName('AMOUNT').AsInteger := -1;
  Assert.WillRaiseDescendant(
    procedure
    begin
      FData.Post;
    end, EFIBError);
  Assert.IsTrue(FData.State = dsInsert);
  Assert.AreEqual('bad', FData.FieldByName('NAME').AsString);
  ID := FData.FieldByName('ID').AsInteger;
  FData.FieldByName('AMOUNT').AsInteger := 1;
  FData.Post;
  Assert.AreEqual(ID, FData.FieldByName('ID').AsInteger, 'the same key');
  Assert.AreEqual(1, Integer(FData.RecordCount));
  Assert.AreEqual('1', Server('SELECT COUNT(*) FROM ORDERS'));
  Assert.AreEqual('1', Server('SELECT COUNT(*) FROM ORDER_LOG'));
end;

procedure TTriggerScenarioTests.RefusedUpdateKeepsTheRow;
begin
  OpenOrders;
  AddOrder('first', 10);
  FData.Edit;
  FData.FieldByName('AMOUNT').AsInteger := -5;
  Assert.WillRaiseDescendant(
    procedure
    begin
      FData.Post;
    end, EFIBError);
  Assert.IsTrue(FData.State = dsEdit);
  FData.Cancel;
  Assert.AreEqual(10, FData.FieldByName('AMOUNT').AsInteger);
  Assert.AreEqual(1, FData.FieldByName('VERSION').AsInteger);
  Assert.AreEqual('10', Server('SELECT AMOUNT FROM ORDERS'));
  Assert.AreEqual('1', Server('SELECT VERSION FROM ORDERS'));
end;

procedure TTriggerScenarioTests.PostError(DataSet: TDataSet; E: EDatabaseError; var Action: TDataAction);
begin
  FMessage := E.Message;
  Action := daAbort;
end;

procedure TTriggerScenarioTests.PostErrorEventSeesTheMessage;
begin
  OpenOrders;
  FData.OnPostError := PostError;
  Assert.WillRaise(
    procedure
    begin
      AddOrder('bad', -1);
    end, EAbort);
  Assert.IsTrue(Pos('Amount below zero', FMessage) > 0, FMessage);
  FData.Cancel;
  Assert.AreEqual(0, Integer(FData.RecordCount));
end;

procedure TTriggerScenarioTests.RefusedDeleteKeepsTheRow;
begin
  OpenOrders;
  AddOrder('first', 1);
  AddOrder('second', 2);
  AddOrder('third', 3);
  Database.QueryValue('UPDATE ORDERS SET STATUS = ''locked'' WHERE NAME = ''second''', -1, Transaction);
  Assert.IsTrue(FData.Locate('NAME', 'second', []));
  Assert.WillRaiseDescendant(
    procedure
    begin
      FData.Delete;
    end, EFIBError);
  Assert.AreEqual(3, Integer(FData.RecordCount));
  Assert.AreEqual('second', FData.FieldByName('NAME').AsString);
  Assert.AreEqual('3', Server('SELECT COUNT(*) FROM ORDERS'));
  FData.Next;
  FData.Delete;
  Assert.AreEqual('2', Server('SELECT COUNT(*) FROM ORDERS'));
end;

procedure TTriggerScenarioTests.RefusedStatementLeavesNoTraceOfAfterTrigger;
begin
  OpenOrders;
  AddOrder('first', 1);
  Assert.WillRaiseDescendant(
    procedure
    begin
      AddOrder('refused', 2);
    end, EFIBError);
  FData.Cancel;
  AddOrder('third', 3);
  Assert.AreEqual('2', Server('SELECT COUNT(*) FROM ORDERS'));
  Assert.AreEqual('2', Server('SELECT COUNT(*) FROM ORDER_LOG'));
  Transaction.Commit;
  Assert.AreEqual('2', Server('SELECT COUNT(*) FROM ORDER_LOG'));
end;

procedure TTriggerScenarioTests.RefusedPostWithAutoCommit;
var
  Write: TFIBTransaction;
begin
  Write := TFIBTransaction.Create(nil);
  try
    Write.DefaultDatabase := Database;
    FData.UpdateTransaction := Write;
    FData.AutoCommit := True;
    OpenOrders;
    Assert.WillRaiseDescendant(
      procedure
      begin
        AddOrder('refused', 2);
      end, EFIBError);
    FData.Cancel;
    Assert.AreEqual('0', VarToStr(Database.QueryValue('SELECT COUNT(*) FROM ORDER_LOG', 0)));
    AddOrder('good', 1);
    // committed: another transaction sees it
    Assert.AreEqual('1', VarToStr(Database.QueryValue('SELECT COUNT(*) FROM ORDERS', 0)));
    Assert.AreEqual('1', VarToStr(Database.QueryValue('SELECT COUNT(*) FROM ORDER_LOG', 0)));
    FData.Close;
  finally
    FData.UpdateTransaction := Transaction;
    Write.Free;
  end;
end;

procedure TTriggerScenarioTests.CacheOrders(const Amounts: array of Integer; UseExecuteBlock: Boolean);
var
  i: Integer;
begin
  FData.CachedUpdates := True;
  FData.AutoUpdateOptions.UseExecuteBlock := UseExecuteBlock;
  OpenOrders;
  for i := Low(Amounts) to High(Amounts) do
  begin
    FData.Append;
    FData.FieldByName('ID').AsInteger := i + 1;
    FData.FieldByName('NAME').AsString := 'cached';
    FData.FieldByName('AMOUNT').AsInteger := Amounts[i];
    FData.Post;
  end;
end;

procedure TTriggerScenarioTests.FailedApplyCanBeRepeated(UseExecuteBlock: Boolean);
begin
  CacheOrders([10, -20, 30], UseExecuteBlock);
  Assert.WillRaiseDescendant(
    procedure
    begin
      Database.ApplyUpdates([FData]);
    end, EFIBError);
  // nothing of the failed save stays
  if Transaction.InTransaction then
    Transaction.Rollback;
  Assert.AreEqual('0', Server('SELECT COUNT(*) FROM ORDERS'));
  Assert.IsTrue(FData.Active, 'the cache survives the rollback');
  Assert.IsTrue(FData.UpdatesPending);
  Assert.IsTrue(FData.Locate('ID', 2, []));
  FData.Edit;
  FData.FieldByName('AMOUNT').AsInteger := 20;
  FData.Post;
  StartTransaction;
  Database.ApplyUpdates([FData]);
  Assert.AreEqual('3', Server('SELECT COUNT(*) FROM ORDERS'));
  Assert.AreEqual('60', Server('SELECT SUM(AMOUNT) FROM ORDERS'));
end;

procedure TTriggerScenarioTests.RefusedApplyUpdatesCanBeRepeated;
begin
  FailedApplyCanBeRepeated(False);
end;

procedure TTriggerScenarioTests.RefusedExecuteBlockCanBeRepeated;
begin
  FailedApplyCanBeRepeated(True);
end;

procedure TTriggerScenarioTests.SkipError(DataSet: TDataSet; E: EFIBError; UpdateKind: TUpdateKind;
  var UpdateAction: TFIBUpdateAction);
begin
  FMessage := E.Message;
  // Data.DB has values of the same names
  UpdateAction := TFIBUpdateAction.uaSkip;
end;

procedure TTriggerScenarioTests.ApplyUpdatesSkipsTheRefusedRow;
begin
  CacheOrders([10, -20, 30], False);
  FData.OnUpdateError := SkipError;
  FData.ApplyUpdates;
  Assert.IsTrue(Pos('Amount below zero', FMessage) > 0, FMessage);
  Assert.IsTrue(FData.UpdatesPending);
  Assert.AreEqual(1, Integer(FData.CountUpdatesPending));
  Assert.AreEqual('40', Server('SELECT SUM(AMOUNT) FROM ORDERS'));
  // the skipped row can be repaired and applied alone
  Assert.IsTrue(FData.Locate('ID', 2, []));
  FData.Edit;
  FData.FieldByName('AMOUNT').AsInteger := 20;
  FData.Post;
  FData.ApplyUpdates;
  Assert.IsFalse(FData.UpdatesPending);
  Assert.AreEqual('60', Server('SELECT SUM(AMOUNT) FROM ORDERS'));
  Assert.AreEqual('3', Server('SELECT COUNT(*) FROM ORDERS'));
end;

// the row before the refused one is applied, the refused one and the next one wait
procedure TTriggerScenarioTests.FailedApplyUpdatesCountsWhatWaits;
begin
  CacheOrders([10, -20, 30], False);
  Assert.WillRaiseDescendant(
    procedure
    begin
      FData.ApplyUpdates;
    end, EFIBError);
  Assert.IsTrue(FData.UpdatesPending);
  Assert.AreEqual(2, Integer(FData.CountUpdatesPending));
end;

// what the server gave must be in the cache after the apply, and the next apply must find the row
procedure TTriggerScenarioTests.CachedRowsGetServerValues;
begin
  FData.CachedUpdates := True;
  OpenOrdersReturning;
  AddOrder('first', 10);
  AddOrder('second', 20);
  FData.ApplyUpdates;
  FData.CommitUpdatesToCache;
  FData.First;
  Assert.AreEqual(1, FData.FieldByName('ID').AsInteger);
  Assert.AreEqual(1, FData.FieldByName('VERSION').AsInteger);
  FData.Next;
  Assert.AreEqual(2, FData.FieldByName('ID').AsInteger);
  FData.Edit;
  FData.FieldByName('AMOUNT').AsInteger := 25;
  FData.Post;
  FData.ApplyUpdates;
  FData.CommitUpdatesToCache;
  Assert.AreEqual('25', Server('SELECT AMOUNT FROM ORDERS WHERE ID = 2'));
  Assert.AreEqual(2, FData.FieldByName('VERSION').AsInteger);
  Assert.AreEqual('2', Server('SELECT COUNT(*) FROM ORDERS'));
end;

procedure TTriggerScenarioTests.OpenMasterAndLines;
begin
  Database.QueryValue('INSERT INTO ORDERS (ID, NAME, AMOUNT) VALUES (1, ''one'', 0)', -1);
  Database.QueryValue('INSERT INTO ORDERS (ID, NAME, AMOUNT) VALUES (2, ''two'', 0)', -1);
  Database.QueryValue('INSERT INTO LINES (ID, ORDER_ID, QTY) VALUES (1, 1, 5)', -1);
  Database.QueryValue('INSERT INTO LINES (ID, ORDER_ID, QTY) VALUES (2, 2, 7)', -1);
  OpenOrders;
  FSource.DataSet := FData;
  FDetail.SelectSQL.Text := 'SELECT ID, ORDER_ID, QTY FROM LINES WHERE ORDER_ID = :MAS_ID ORDER BY ID';
  FDetail.AutoUpdateOptions.UpdateTableName := 'LINES';
  FDetail.AutoUpdateOptions.KeyFields := 'ID';
  FDetail.AutoUpdateOptions.AutoReWriteSqls := True;
  FDetail.DataSource := FSource;
  FDetail.DetailConditions := [dcForceOpen, dcForceMasterRefresh];
  FDetail.Open;
end;

procedure TTriggerScenarioTests.MasterIsRefreshedByTheDetail;
begin
  OpenMasterAndLines;
  Assert.AreEqual(5, FData.FieldByName('AMOUNT').AsInteger);
  FDetail.Append;
  FDetail.FieldByName('ID').AsInteger := 3;
  FDetail.FieldByName('ORDER_ID').AsInteger := 1;
  FDetail.FieldByName('QTY').AsInteger := 100;
  FDetail.Post;
  // dcForceMasterRefresh: after a delete and after a refresh of the detail
  FDetail.Refresh;
  Assert.AreEqual(105, FData.FieldByName('AMOUNT').AsInteger, 'after an insert');
  FDetail.Edit;
  FDetail.FieldByName('QTY').AsInteger := 200;
  FDetail.Post;
  FDetail.Refresh;
  Assert.AreEqual(205, FData.FieldByName('AMOUNT').AsInteger, 'after an update');
  FDetail.Delete;
  Assert.AreEqual(5, FData.FieldByName('AMOUNT').AsInteger, 'after a delete');
  Assert.AreEqual(1, FData.FieldByName('ID').AsInteger);
end;

procedure TTriggerScenarioTests.CascadingDeleteOfTheMaster;
begin
  OpenMasterAndLines;
  FData.Delete;
  Assert.AreEqual(2, FData.FieldByName('ID').AsInteger);
  Assert.AreEqual(1, Integer(FDetail.RecordCount));
  Assert.AreEqual(7, FDetail.FieldByName('QTY').AsInteger, 'the lines of the next order');
  Assert.AreEqual('1', Server('SELECT COUNT(*) FROM LINES'));
end;

procedure TTriggerScenarioTests.ViewWithTriggers;
begin
  DDL('CREATE VIEW ORDER_VIEW (ID, TITLE, AMOUNT) AS SELECT ID, UPPER(NAME), AMOUNT FROM ORDERS');
  DDL('CREATE TRIGGER VIEW_BI FOR ORDER_VIEW BEFORE INSERT AS BEGIN ' +
    'INSERT INTO ORDERS (ID, NAME, AMOUNT) VALUES (NEW.ID, LOWER(NEW.TITLE), NEW.AMOUNT); END');
  DDL('CREATE TRIGGER VIEW_BU FOR ORDER_VIEW BEFORE UPDATE AS BEGIN ' +
    'UPDATE ORDERS SET NAME = LOWER(NEW.TITLE), AMOUNT = NEW.AMOUNT WHERE ID = OLD.ID; END');
  DDL('CREATE TRIGGER VIEW_BD FOR ORDER_VIEW BEFORE DELETE AS BEGIN ' +
    'DELETE FROM ORDERS WHERE ID = OLD.ID; END');
  StartTransaction;
  FData.SelectSQL.Text := 'SELECT ID, TITLE, AMOUNT FROM ORDER_VIEW ORDER BY ID';
  FData.InsertSQL.Text := 'INSERT INTO ORDER_VIEW (ID, TITLE, AMOUNT) VALUES (:NEW_ID, :NEW_TITLE, :NEW_AMOUNT)';
  FData.UpdateSQL.Text := 'UPDATE ORDER_VIEW SET TITLE = :NEW_TITLE, AMOUNT = :NEW_AMOUNT WHERE ID = :OLD_ID';
  FData.DeleteSQL.Text := 'DELETE FROM ORDER_VIEW WHERE ID = :OLD_ID';
  FData.RefreshSQL.Text := 'SELECT ID, TITLE, AMOUNT FROM ORDER_VIEW WHERE ID = :OLD_ID';
  FData.Open;
  FData.Append;
  FData.FieldByName('ID').AsInteger := 1;
  FData.FieldByName('TITLE').AsString := 'Mixed';
  FData.FieldByName('AMOUNT').AsInteger := 4;
  FData.Post;
  Assert.AreEqual('MIXED', FData.FieldByName('TITLE').AsString, 'read again through the view');
  Assert.AreEqual('mixed', Server('SELECT NAME FROM ORDERS'));
  FData.Edit;
  FData.FieldByName('TITLE').AsString := 'Other';
  FData.Post;
  Assert.AreEqual('OTHER', FData.FieldByName('TITLE').AsString);
  Assert.AreEqual('other', Server('SELECT NAME FROM ORDERS'));
  FData.Delete;
  Assert.AreEqual('0', Server('SELECT COUNT(*) FROM ORDERS'));
end;

procedure TTriggerScenarioTests.SelectableProcedureInDataSet;
begin
  Database.QueryValue('INSERT INTO ORDERS (ID, AMOUNT) VALUES (1, 10)', -1);
  Database.QueryValue('INSERT INTO ORDERS (ID, AMOUNT) VALUES (2, 20)', -1);
  Database.QueryValue('INSERT INTO ORDERS (ID, AMOUNT) VALUES (3, 30)', -1);
  DDL('CREATE PROCEDURE ORDERS_FROM (LOWEST INTEGER) RETURNS (ID INTEGER, AMOUNT INTEGER) AS BEGIN ' +
    'FOR SELECT ID, AMOUNT FROM ORDERS WHERE AMOUNT >= :LOWEST ORDER BY ID INTO :ID, :AMOUNT DO SUSPEND; END');
  StartTransaction;
  FData.SelectSQL.Text := 'SELECT ID, AMOUNT FROM ORDERS_FROM(:LOWEST)';
  FData.PrepareOptions := FData.PrepareOptions + [psAskRecordCount];
  FData.Params.ByName['LOWEST'].AsInteger := 20;
  FData.Open;
  Assert.AreEqual(2, Integer(FData.RecordCountFromSrv), 'count of the server');
  Assert.IsTrue(FData.Locate('AMOUNT', 30, []));
  Assert.AreEqual(3, FData.FieldByName('ID').AsInteger);
  FData.Params.ByName['LOWEST'].AsInteger := 0;
  FData.CloseOpen(True);
  Assert.AreEqual(3, Integer(FData.RecordCount));
  FData.Params.ByName['LOWEST'].Clear;
  FData.CloseOpen(True);
  Assert.AreEqual(0, Integer(FData.RecordCount), 'NULL parameter');
end;

procedure TTriggerScenarioTests.RefreshOfSelectableProcedure;
begin
  Database.QueryValue('INSERT INTO ORDERS (ID, AMOUNT) VALUES (1, 10)', -1);
  Database.QueryValue('INSERT INTO ORDERS (ID, AMOUNT) VALUES (2, 20)', -1);
  DDL('CREATE PROCEDURE ALL_ORDERS RETURNS (ID INTEGER, AMOUNT INTEGER) AS BEGIN ' +
    'FOR SELECT ID, AMOUNT FROM ORDERS ORDER BY ID INTO :ID, :AMOUNT DO SUSPEND; END');
  StartTransaction;
  FData.SelectSQL.Text := 'SELECT ID, AMOUNT FROM ALL_ORDERS';
  FData.RefreshSQL.Text := 'SELECT ID, AMOUNT FROM ALL_ORDERS WHERE ID = :OLD_ID';
  FData.Open;
  FData.Last;
  Database.QueryValue('UPDATE ORDERS SET AMOUNT = 99 WHERE ID = 2', -1, Transaction);
  FData.Refresh;
  Assert.AreEqual(99, FData.FieldByName('AMOUNT').AsInteger);
  Assert.AreEqual(2, FData.FieldByName('ID').AsInteger);
end;

procedure TTriggerScenarioTests.ProcedureOutputsDoNotStay;
var
  Proc: TFIBStoredProc;
  i: Integer;
begin
  DDL('CREATE PROCEDURE ECHO3 (A INTEGER, B VARCHAR(20)) RETURNS (X INTEGER, Y VARCHAR(20), Z INTEGER) AS ' +
    'BEGIN X = A; Y = B; Z = A * 2; END');
  Proc := TFIBStoredProc.Create(nil);
  try
    Proc.Database := Database;
    Proc.Transaction := Transaction;
    StartTransaction;
    Proc.StoredProcName := 'ECHO3';
    for i := 1 to 6 do
    begin
      if Odd(i) then
      begin
        Proc.ParamByName('A').AsInteger := i;
        Proc.ParamByName('B').AsString := 'text ' + IntToStr(i);
      end
      else
      begin
        Proc.ParamByName('A').Clear;
        Proc.ParamByName('B').Clear;
      end;
      Proc.ExecProc;
      if Odd(i) then
      begin
        Assert.AreEqual(i, Integer(Proc.FN('X').AsInteger));
        Assert.AreEqual('text ' + IntToStr(i), Proc.FN('Y').AsString);
        Assert.AreEqual(i * 2, Integer(Proc.FN('Z').AsInteger));
      end
      else
      begin
        Assert.IsTrue(Proc.FN('X').IsNull, 'X');
        Assert.IsTrue(Proc.FN('Y').IsNull, 'Y');
        Assert.AreEqual('', Proc.FN('Y').AsString, 'text of NULL');
        Assert.IsTrue(Proc.FN('Z').IsNull, 'Z');
      end;
    end;
  finally
    Proc.Free;
  end;
end;

procedure TTriggerScenarioTests.ErrorInTheMiddleOfProcedure;
var
  Proc: TFIBStoredProc;
  Raised: Boolean;
begin
  DDL('CREATE PROCEDURE ADD_TWO (SECOND_AMOUNT INTEGER) RETURNS (DONE INTEGER) AS BEGIN ' +
    'INSERT INTO ORDERS (AMOUNT) VALUES (1); INSERT INTO ORDERS (AMOUNT) VALUES (:SECOND_AMOUNT); ' +
    'DONE = 2; END');
  Proc := TFIBStoredProc.Create(nil);
  try
    Proc.Database := Database;
    Proc.Transaction := Transaction;
    StartTransaction;
    Proc.StoredProcName := 'ADD_TWO';
    Proc.ParamByName('SECOND_AMOUNT').AsInteger := -1;
    Raised := False;
    try
      Proc.ExecProc;
    except
      on EFIBError do
        Raised := True;
    end;
    Assert.IsTrue(Raised, 'no error from the procedure');
    Assert.AreEqual('0', Server('SELECT COUNT(*) FROM ORDERS'), 'nothing of the failed call');
    Assert.IsTrue(Transaction.InTransaction);
    Proc.ParamByName('SECOND_AMOUNT').AsInteger := 2;
    Proc.ExecProc;
    Assert.AreEqual(2, Integer(Proc.FN('DONE').AsInteger));
    Assert.AreEqual('2', Server('SELECT COUNT(*) FROM ORDERS'));
  finally
    Proc.Free;
  end;
end;

procedure TTriggerScenarioTests.ErrorWhileFetchingFromProcedure;
var
  Rows: Integer;
  Raised: Boolean;
begin
  DDL('CREATE PROCEDURE TEN_THEN_FAIL RETURNS (ID INTEGER) AS BEGIN ID = 0; ' +
    'WHILE (ID < 10) DO BEGIN ID = ID + 1; SUSPEND; END EXCEPTION E_LOCKED; END');
  StartTransaction;
  FQuery.SQL.Text := 'SELECT ID FROM TEN_THEN_FAIL';
  Rows := 0;
  try
    FQuery.ExecQuery;
    while not FQuery.Eof do
    begin
      Inc(Rows);
      FQuery.Next;
    end;
    Assert.Fail('no error from the query');
  except
    on E: EFIBError do
      Assert.IsTrue(Pos('The order is locked', E.Message) > 0, E.Message);
  end;
  // the row before the error is read together with it
  Assert.IsTrue(Rows >= 9, IntToStr(Rows));
  FQuery.Close;

  FData.SelectSQL.Text := 'SELECT ID FROM TEN_THEN_FAIL';
  FData.Open;
  Raised := False;
  try
    FData.FetchAll;
  except
    on EFIBError do
      Raised := True;
  end;
  Assert.IsTrue(Raised, 'no error from the dataset');
  Assert.IsTrue(FData.Active);
  Assert.IsTrue(FData.RecordCount >= 9, 'the rows before the error stay: ' + IntToStr(FData.RecordCount));
  FData.First;
  Assert.AreEqual(1, FData.FieldByName('ID').AsInteger);
  FData.Close;
  Assert.AreEqual('0', Server('SELECT COUNT(*) FROM ORDERS'), 'the transaction is usable');
end;

// Firebird 5 gives every changed row
procedure TTriggerScenarioTests.ReturningOfSeveralRows;
var
  Rows, Sum: Integer;
begin
  Database.QueryValue('INSERT INTO ORDERS (ID, AMOUNT) VALUES (1, 10)', -1);
  Database.QueryValue('INSERT INTO ORDERS (ID, AMOUNT) VALUES (2, 20)', -1);
  Database.QueryValue('INSERT INTO ORDERS (ID, AMOUNT) VALUES (3, 30)', -1);
  StartTransaction;
  FQuery.SQL.Text := 'UPDATE ORDERS SET AMOUNT = AMOUNT + 1 WHERE ID > :ID RETURNING ID, VERSION';
  FQuery.ParamByName('ID').AsInteger := 1;
  FQuery.ExecQuery;
  Rows := 0;
  Sum := 0;
  while not FQuery.Eof do
  begin
    Inc(Rows);
    Inc(Sum, FQuery.FieldByName('ID').AsInteger);
    Assert.AreEqual(2, Integer(FQuery.FieldByName('VERSION').AsInteger));
    FQuery.Next;
  end;
  Assert.AreEqual(2, Rows);
  Assert.AreEqual(5, Sum);
  FQuery.Close;
  FQuery.ParamByName('ID').AsInteger := 100;
  FQuery.ExecQuery;
  Assert.IsTrue(FQuery.Eof, 'no row changed');
  FQuery.Close;
  FQuery.SQL.Text := 'DELETE FROM ORDERS RETURNING AMOUNT';
  FQuery.ExecQuery;
  Sum := 0;
  while not FQuery.Eof do
  begin
    Inc(Sum, FQuery.Fields[0].AsInteger);
    FQuery.Next;
  end;
  Assert.AreEqual(62, Sum);
  Assert.AreEqual('0', Server('SELECT COUNT(*) FROM ORDERS'));
end;

initialization
  TDUnitX.RegisterTestFixture(TTriggerScenarioTests);

end.
