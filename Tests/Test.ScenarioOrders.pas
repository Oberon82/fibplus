unit Test.ScenarioOrders;

// An order with its lines, the way an application would keep it: master-detail datasets with
// cached updates, keys from generators, a read transaction which stays open and a write
// transaction, and both datasets saved by TFIBDatabase.ApplyUpdates

interface

uses
  DUnitX.TestFramework, Test.Support, FIBDatabase, FIBDataSet, Data.DB;

type
  [TestFixture]
  TOrderScenarioTests = class(TDatabaseTestCase)
  private
    FOrders: TFIBDataSet;
    FLines: TFIBDataSet;
    FSource: TDataSource;
    FWrite: TFIBTransaction;
    // Another user: sees committed data only
    FOther: TFIBDatabase;
    function NewDataSet: TFIBDataSet;
    function Committed(const SQL: string): string;
    procedure OpenDataSets;
    procedure NewOrder(const Customer: string);
    procedure NewLine(LineNo: Integer; const Product: string; Qty: Integer);
    procedure Save;
    // Save raises; the application rolls the write transaction back
    procedure SaveFails;
    // An order with two lines, saved
    procedure SavedOrder;
    // Product:Qty of every line of the current order
    function Lines: string;
  public
    [Setup]
    procedure Setup; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    procedure KeysComeFromGenerators;
    [Test]
    procedure NothingIsWrittenBeforeSave;
    [Test]
    procedure OrderAndLinesAreSavedTogether;
    [Test]
    procedure SaveNeedsStartedTransaction;
    [Test]
    procedure BadLineSavesNothing;
    [Test]
    procedure BadLineStaysInTheCache;
    [Test]
    procedure CorrectedOrderCanBeSavedAgain;
    [Test]
    procedure ChangeLinesOfSavedOrder;
    [Test]
    procedure FailedChangeKeepsSavedOrder;
    [Test]
    procedure DiscardNewOrder;
    [Test]
    procedure DiscardAfterFailedSave;
    [Test]
    procedure SavedOrderIsReadBack;
  end;

implementation

uses
  System.SysUtils, System.Variants, FIB, FIBProps;

procedure TOrderScenarioTests.Setup;
begin
  inherited;
  ExecSQL('CREATE TABLE ORDERS (ID INTEGER NOT NULL PRIMARY KEY, CUSTOMER VARCHAR(40) NOT NULL)');
  ExecSQL('CREATE TABLE ORDER_LINES (ID INTEGER NOT NULL PRIMARY KEY, ' +
    'ORDER_ID INTEGER NOT NULL REFERENCES ORDERS (ID), LINE_NO INTEGER NOT NULL, ' +
    'PRODUCT VARCHAR(40) NOT NULL, QTY INTEGER NOT NULL CHECK (QTY > 0), UNIQUE (ORDER_ID, LINE_NO))');
  ExecSQL('CREATE SEQUENCE GEN_ORDERS_ID');
  ExecSQL('CREATE SEQUENCE GEN_ORDER_LINES_ID');

  FWrite := TFIBTransaction.Create(nil);
  FWrite.DefaultDatabase := Database;

  FOrders := NewDataSet;
  FOrders.SelectSQL.Text := 'SELECT ID, CUSTOMER FROM ORDERS ORDER BY ID';
  FOrders.InsertSQL.Text := 'INSERT INTO ORDERS (ID, CUSTOMER) VALUES (:ID, :CUSTOMER)';
  FOrders.UpdateSQL.Text := 'UPDATE ORDERS SET CUSTOMER = :CUSTOMER WHERE ID = :OLD_ID';
  FOrders.DeleteSQL.Text := 'DELETE FROM ORDERS WHERE ID = :OLD_ID';
  FOrders.RefreshSQL.Text := 'SELECT ID, CUSTOMER FROM ORDERS WHERE ID = :OLD_ID';
  FOrders.AutoUpdateOptions.UpdateTableName := 'ORDERS';
  FOrders.AutoUpdateOptions.KeyFields := 'ID';
  FOrders.AutoUpdateOptions.GeneratorName := 'GEN_ORDERS_ID';
  // the lines need the key of the order before it is saved
  FOrders.AutoUpdateOptions.WhenGetGenID := wgOnNewRecord;

  FSource := TDataSource.Create(nil);
  FSource.DataSet := FOrders;

  FLines := NewDataSet;
  FLines.SelectSQL.Text := 'SELECT ID, ORDER_ID, LINE_NO, PRODUCT, QTY FROM ORDER_LINES ' +
    'WHERE ORDER_ID = :ID ORDER BY LINE_NO';
  FLines.InsertSQL.Text := 'INSERT INTO ORDER_LINES (ID, ORDER_ID, LINE_NO, PRODUCT, QTY) ' +
    'VALUES (:ID, :ORDER_ID, :LINE_NO, :PRODUCT, :QTY)';
  FLines.UpdateSQL.Text := 'UPDATE ORDER_LINES SET LINE_NO = :LINE_NO, PRODUCT = :PRODUCT, QTY = :QTY ' +
    'WHERE ID = :OLD_ID';
  FLines.DeleteSQL.Text := 'DELETE FROM ORDER_LINES WHERE ID = :OLD_ID';
  FLines.RefreshSQL.Text := 'SELECT ID, ORDER_ID, LINE_NO, PRODUCT, QTY FROM ORDER_LINES WHERE ID = :OLD_ID';
  FLines.AutoUpdateOptions.UpdateTableName := 'ORDER_LINES';
  FLines.AutoUpdateOptions.KeyFields := 'ID';
  FLines.AutoUpdateOptions.GeneratorName := 'GEN_ORDER_LINES_ID';
  FLines.AutoUpdateOptions.WhenGetGenID := wgBeforePost;
  FLines.DataSource := FSource;
  FLines.DetailConditions := [dcForceOpen];

  FOther := NewConnection;
end;

procedure TOrderScenarioTests.TearDown;
begin
  FreeAndNil(FOther);
  FreeAndNil(FLines);
  FreeAndNil(FSource);
  FreeAndNil(FOrders);
  if (FWrite <> nil) and FWrite.InTransaction then
    FWrite.Rollback;
  FreeAndNil(FWrite);
  inherited;
end;

function TOrderScenarioTests.NewDataSet: TFIBDataSet;
begin
  Result := TFIBDataSet.Create(nil);
  Result.Database := Database;
  Result.Transaction := Transaction;
  Result.UpdateTransaction := FWrite;
  Result.CachedUpdates := True;
end;

function TOrderScenarioTests.Committed(const SQL: string): string;
begin
  Result := VarToStr(FOther.QueryValue(SQL, 0));
end;

procedure TOrderScenarioTests.OpenDataSets;
begin
  // read committed: the transaction of the screen sees what was saved
  Transaction.TPBMode := tpbReadCommitted;
  Transaction.StartTransaction;
  FOrders.Open;
end;

procedure TOrderScenarioTests.NewOrder(const Customer: string);
begin
  FOrders.Append;
  FOrders.FieldByName('CUSTOMER').AsString := Customer;
  FOrders.Post;
end;

procedure TOrderScenarioTests.NewLine(LineNo: Integer; const Product: string; Qty: Integer);
begin
  FLines.Append;
  FLines.FieldByName('ORDER_ID').AsInteger := FOrders.FieldByName('ID').AsInteger;
  FLines.FieldByName('LINE_NO').AsInteger := LineNo;
  FLines.FieldByName('PRODUCT').AsString := Product;
  FLines.FieldByName('QTY').AsInteger := Qty;
  FLines.Post;
end;

procedure TOrderScenarioTests.Save;
begin
  // ApplyUpdates of the database does not start the transaction (unlike that of a dataset)
  if not FWrite.InTransaction then
    FWrite.StartTransaction;
  // the order first, its lines refer to it
  Database.ApplyUpdates([FOrders, FLines]);
end;

procedure TOrderScenarioTests.SaveFails;
begin
  Assert.WillRaiseDescendant(
    procedure
    begin
      Save;
    end, EFIBError);
  Assert.IsTrue(FWrite.InTransaction, 'the caller ends the write transaction');
  FWrite.Rollback;
end;

procedure TOrderScenarioTests.SavedOrder;
begin
  OpenDataSets;
  NewOrder('Anna');
  NewLine(1, 'apple', 3);
  NewLine(2, 'pear', 5);
  Save;
end;

function TOrderScenarioTests.Lines: string;
begin
  Result := '';
  FLines.First;
  while not FLines.Eof do
  begin
    Result := Result + FLines.FieldByName('PRODUCT').AsString + ':' + FLines.FieldByName('QTY').AsString + ' ';
    FLines.Next;
  end;
  Result := Trim(Result);
end;

procedure TOrderScenarioTests.KeysComeFromGenerators;
begin
  OpenDataSets;
  FOrders.Append;
  Assert.AreEqual(1, FOrders.FieldByName('ID').AsInteger, 'the order has its key at once');
  FOrders.FieldByName('CUSTOMER').AsString := 'Anna';
  FOrders.Post;
  Assert.IsTrue(FLines.Active);
  NewLine(1, 'apple', 3);
  Assert.AreEqual(1, FLines.FieldByName('ID').AsInteger);
  NewLine(2, 'pear', 5);
  Assert.AreEqual(2, FLines.FieldByName('ID').AsInteger);
end;

procedure TOrderScenarioTests.NothingIsWrittenBeforeSave;
begin
  OpenDataSets;
  NewOrder('Anna');
  NewLine(1, 'apple', 3);
  Assert.IsTrue(FOrders.UpdatesPending);
  Assert.IsTrue(FLines.UpdatesPending);
  Assert.AreEqual('0', Committed('SELECT COUNT(*) FROM ORDERS'));
  Assert.AreEqual('0', Committed('SELECT COUNT(*) FROM ORDER_LINES'));
end;

procedure TOrderScenarioTests.OrderAndLinesAreSavedTogether;
begin
  SavedOrder;
  Assert.IsFalse(FWrite.InTransaction, 'committed');
  Assert.IsFalse(FOrders.UpdatesPending);
  Assert.IsFalse(FLines.UpdatesPending);
  Assert.AreEqual('Anna', Committed('SELECT CUSTOMER FROM ORDERS WHERE ID = 1'));
  Assert.AreEqual('2', Committed('SELECT COUNT(*) FROM ORDER_LINES WHERE ORDER_ID = 1'));
  Assert.AreEqual('8', Committed('SELECT SUM(QTY) FROM ORDER_LINES'));
  // the screen still shows the order
  Assert.IsTrue(Transaction.InTransaction);
  Assert.AreEqual('Anna', FOrders.FieldByName('CUSTOMER').AsString);
  Assert.AreEqual('apple:3 pear:5', Lines);
end;

// Without AutoReconnect the caller of TFIBDatabase.ApplyUpdates starts the update transaction
procedure TOrderScenarioTests.SaveNeedsStartedTransaction;
begin
  OpenDataSets;
  NewOrder('Anna');
  NewLine(1, 'apple', 3);
  Assert.WillRaiseDescendant(
    procedure
    begin
      Database.ApplyUpdates([FOrders, FLines]);
    end, EFIBError);
  Assert.IsFalse(FWrite.InTransaction);
  Assert.IsTrue(FOrders.UpdatesPending);
  Assert.AreEqual('0', Committed('SELECT COUNT(*) FROM ORDERS'));
end;

procedure TOrderScenarioTests.BadLineSavesNothing;
begin
  OpenDataSets;
  NewOrder('Anna');
  NewLine(1, 'apple', 3);
  NewLine(2, 'pear', 0);
  SaveFails;
  Assert.AreEqual('0', Committed('SELECT COUNT(*) FROM ORDERS'));
  Assert.AreEqual('0', Committed('SELECT COUNT(*) FROM ORDER_LINES'));
end;

procedure TOrderScenarioTests.BadLineStaysInTheCache;
begin
  OpenDataSets;
  NewOrder('Anna');
  NewLine(1, 'apple', 3);
  NewLine(2, 'pear', 0);
  SaveFails;
  Assert.IsTrue(FOrders.UpdatesPending, 'order');
  Assert.IsTrue(FLines.UpdatesPending, 'lines');
  Assert.AreEqual(1, Integer(FOrders.RecordCount));
  Assert.AreEqual('Anna', FOrders.FieldByName('CUSTOMER').AsString);
  Assert.AreEqual('apple:3 pear:0', Lines);
end;

// The user corrects the line and saves once more: the order and the good line are written
// again, as the first attempt was rolled back
procedure TOrderScenarioTests.CorrectedOrderCanBeSavedAgain;
begin
  OpenDataSets;
  NewOrder('Anna');
  NewLine(1, 'apple', 3);
  NewLine(2, 'pear', 0);
  SaveFails;

  Assert.IsTrue(FLines.Locate('LINE_NO', 2, []));
  FLines.Edit;
  FLines.FieldByName('QTY').AsInteger := 4;
  FLines.Post;
  Save;

  Assert.AreEqual('1', Committed('SELECT COUNT(*) FROM ORDERS'));
  Assert.AreEqual('2', Committed('SELECT COUNT(*) FROM ORDER_LINES'));
  Assert.AreEqual('7', Committed('SELECT SUM(QTY) FROM ORDER_LINES'));
  Assert.IsFalse(FOrders.UpdatesPending);
  Assert.IsFalse(FLines.UpdatesPending);
  Assert.AreEqual('apple:3 pear:4', Lines);
end;

procedure TOrderScenarioTests.ChangeLinesOfSavedOrder;
begin
  SavedOrder;

  FOrders.Edit;
  FOrders.FieldByName('CUSTOMER').AsString := 'Berta';
  FOrders.Post;
  Assert.IsTrue(FLines.Locate('LINE_NO', 1, []));
  FLines.Edit;
  FLines.FieldByName('QTY').AsInteger := 10;
  FLines.Post;
  Assert.IsTrue(FLines.Locate('LINE_NO', 2, []));
  FLines.Delete;
  NewLine(3, 'plum', 2);
  Assert.AreEqual('8', Committed('SELECT SUM(QTY) FROM ORDER_LINES'), 'before the save');
  Save;

  Assert.AreEqual('Berta', Committed('SELECT CUSTOMER FROM ORDERS WHERE ID = 1'));
  Assert.AreEqual('2', Committed('SELECT COUNT(*) FROM ORDER_LINES'));
  Assert.AreEqual('12', Committed('SELECT SUM(QTY) FROM ORDER_LINES'));
  Assert.AreEqual('apple:10 plum:2', Lines);
end;

// A duplicate line number fails after the order and other lines were already sent
procedure TOrderScenarioTests.FailedChangeKeepsSavedOrder;
begin
  SavedOrder;

  FOrders.Edit;
  FOrders.FieldByName('CUSTOMER').AsString := 'Berta';
  FOrders.Post;
  Assert.IsTrue(FLines.Locate('LINE_NO', 1, []));
  FLines.Edit;
  FLines.FieldByName('QTY').AsInteger := 10;
  FLines.Post;
  NewLine(2, 'plum', 2);
  SaveFails;

  Assert.AreEqual('Anna', Committed('SELECT CUSTOMER FROM ORDERS WHERE ID = 1'));
  Assert.AreEqual('2', Committed('SELECT COUNT(*) FROM ORDER_LINES'));
  Assert.AreEqual('8', Committed('SELECT SUM(QTY) FROM ORDER_LINES'));
  Assert.IsTrue(FOrders.UpdatesPending);
  Assert.IsTrue(FLines.UpdatesPending);
  Assert.AreEqual('Berta', FOrders.FieldByName('CUSTOMER').AsString);
end;

procedure TOrderScenarioTests.DiscardNewOrder;
begin
  SavedOrder;
  NewOrder('Berta');
  NewLine(1, 'plum', 2);

  // the lines first: cancelling the order moves to another one
  FLines.CancelUpdates;
  FOrders.CancelUpdates;
  Assert.IsFalse(FOrders.UpdatesPending);
  Assert.IsFalse(FLines.UpdatesPending);
  FOrders.First;
  Assert.AreEqual('Anna', FOrders.FieldByName('CUSTOMER').AsString);
  Assert.AreEqual('apple:3 pear:5', Lines);
  FOrders.Next;
  Assert.IsTrue(FOrders.Eof, 'only the saved order is left');
  Assert.AreEqual('1', Committed('SELECT COUNT(*) FROM ORDERS'));
end;

// The user gives up after the save has failed
procedure TOrderScenarioTests.DiscardAfterFailedSave;
begin
  OpenDataSets;
  NewOrder('Anna');
  NewLine(1, 'apple', 0);
  SaveFails;

  FLines.CancelUpdates;
  FOrders.CancelUpdates;
  Assert.IsTrue(FOrders.IsEmpty, 'the order which was not saved is still there');
  Assert.AreEqual(0, Integer(FOrders.CountUpdatesPending));
end;

procedure TOrderScenarioTests.SavedOrderIsReadBack;
begin
  SavedOrder;
  NewOrder('Berta');
  NewLine(1, 'plum', 2);
  Save;

  FOrders.CloseOpen(False);
  Assert.AreEqual('Anna', FOrders.FieldByName('CUSTOMER').AsString);
  Assert.AreEqual('apple:3 pear:5', Lines);
  FOrders.Next;
  Assert.AreEqual('Berta', FOrders.FieldByName('CUSTOMER').AsString);
  Assert.AreEqual('plum:2', Lines);
end;

initialization
  TDUnitX.RegisterTestFixture(TOrderScenarioTests);

end.
