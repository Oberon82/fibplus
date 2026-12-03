unit Test.DataSet;

interface

uses
  DUnitX.TestFramework, Test.Support, FIBDataSet;

type
  [TestFixture]
  TDataSetTests = class(TDatabaseTestCase)
  private
    FDataSet: TFIBDataSet;
    function ServerValue(const SQL: string): string;
  public
    [Setup]
    procedure Setup; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    procedure OpenReadsRows;
    [Test]
    procedure InsertIsWrittenToServer;
    [Test]
    procedure EditIsWrittenToServer;
    [Test]
    procedure DeleteRemovesRowOnServer;
    [Test]
    procedure LocateFindsRow;
  end;

implementation

uses
  System.SysUtils, System.Variants, Data.DB;

procedure TDataSetTests.Setup;
begin
  inherited;
  ExecSQL('CREATE TABLE ITEMS (ID INTEGER NOT NULL PRIMARY KEY, NAME VARCHAR(40))');
  ExecSQL('INSERT INTO ITEMS (ID, NAME) VALUES (1, ''one'')');
  ExecSQL('INSERT INTO ITEMS (ID, NAME) VALUES (2, ''two'')');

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
  FDataSet.Open;
end;

procedure TDataSetTests.TearDown;
begin
  FreeAndNil(FDataSet);
  inherited;
end;

// Read in the same transaction as the dataset writes
function TDataSetTests.ServerValue(const SQL: string): string;
begin
  Result := VarToStr(Database.QueryValue(SQL, 0, Transaction));
end;

procedure TDataSetTests.OpenReadsRows;
begin
  FDataSet.FetchAll;
  Assert.AreEqual(2, FDataSet.RecordCount);
  FDataSet.First;
  Assert.AreEqual('one', FDataSet.FieldByName('NAME').AsString);
end;

procedure TDataSetTests.InsertIsWrittenToServer;
begin
  FDataSet.Append;
  FDataSet.FieldByName('ID').AsInteger := 3;
  FDataSet.FieldByName('NAME').AsString := 'three';
  FDataSet.Post;
  Assert.AreEqual('three', ServerValue('SELECT NAME FROM ITEMS WHERE ID = 3'));
end;

procedure TDataSetTests.EditIsWrittenToServer;
begin
  FDataSet.Edit;
  FDataSet.FieldByName('NAME').AsString := 'changed';
  FDataSet.Post;
  Assert.AreEqual('changed', ServerValue('SELECT NAME FROM ITEMS WHERE ID = 1'));
end;

procedure TDataSetTests.DeleteRemovesRowOnServer;
begin
  FDataSet.Delete;
  Assert.AreEqual('1', ServerValue('SELECT COUNT(*) FROM ITEMS'));
end;

procedure TDataSetTests.LocateFindsRow;
begin
  Assert.IsTrue(FDataSet.Locate('NAME', 'two', []));
  Assert.AreEqual(2, FDataSet.FieldByName('ID').AsInteger);
  Assert.IsFalse(FDataSet.Locate('NAME', 'missing', []));
end;

initialization
  TDUnitX.RegisterTestFixture(TDataSetTests);

end.
