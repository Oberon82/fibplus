unit Test.Query;

interface

uses
  DUnitX.TestFramework, Test.Support, FIBQuery;

type
  [TestFixture]
  TQueryTests = class(TDatabaseTestCase)
  private
    FQuery: TFIBQuery;
    procedure Insert(ID: Integer; const Name: string);
  public
    [Setup]
    procedure Setup; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    procedure ParamsRoundTripUnicode;
    [Test]
    procedure NullParam;
    [Test]
    procedure FetchesAllRowsInOrder;
    [Test]
    procedure RowsAffectedAfterUpdate;
    [Test]
    procedure DuplicateKeyRaises;
  end;

implementation

uses
  System.SysUtils, FIB;

procedure TQueryTests.Setup;
begin
  inherited;
  ExecSQL('CREATE TABLE ITEMS (ID INTEGER NOT NULL PRIMARY KEY, NAME VARCHAR(40))');
  FQuery := TFIBQuery.Create(nil);
  FQuery.Database := Database;
  FQuery.Transaction := Transaction;
  Transaction.StartTransaction;
end;

procedure TQueryTests.TearDown;
begin
  FreeAndNil(FQuery);
  inherited;
end;

procedure TQueryTests.Insert(ID: Integer; const Name: string);
begin
  FQuery.Close;
  FQuery.SQL.Text := 'INSERT INTO ITEMS (ID, NAME) VALUES (:ID, :NAME)';
  FQuery.ParamByName('ID').AsInteger := ID;
  FQuery.ParamByName('NAME').AsString := Name;
  FQuery.ExecQuery;
end;

procedure TQueryTests.ParamsRoundTripUnicode;
const
  // Latvian and Cyrillic letters, as codes to keep the source file ASCII
  Text = #$0100#$010D#$0113#$0161#$017E' '#$0416#$044F;
begin
  Insert(1, Text);
  FQuery.SQL.Text := 'SELECT NAME FROM ITEMS WHERE ID = :ID';
  FQuery.ParamByName('ID').AsInteger := 1;
  FQuery.ExecQuery;
  Assert.AreEqual(Text, FQuery.FieldByName('NAME').AsString);
end;

procedure TQueryTests.NullParam;
begin
  FQuery.SQL.Text := 'INSERT INTO ITEMS (ID, NAME) VALUES (1, :NAME)';
  FQuery.ParamByName('NAME').IsNull := True;
  FQuery.ExecQuery;
  FQuery.Close;
  FQuery.SQL.Text := 'SELECT NAME FROM ITEMS';
  FQuery.ExecQuery;
  Assert.IsTrue(FQuery.FieldByName('NAME').IsNull);
end;

procedure TQueryTests.FetchesAllRowsInOrder;
var
  IDs: string;
begin
  Insert(3, 'c');
  Insert(1, 'a');
  Insert(2, 'b');
  FQuery.Close;
  FQuery.SQL.Text := 'SELECT ID FROM ITEMS ORDER BY ID';
  FQuery.ExecQuery;
  IDs := '';
  while not FQuery.Eof do
  begin
    IDs := IDs + FQuery.FieldByName('ID').AsString;
    FQuery.Next;
  end;
  Assert.AreEqual('123', IDs);
end;

procedure TQueryTests.RowsAffectedAfterUpdate;
begin
  Insert(1, 'a');
  Insert(2, 'b');
  FQuery.Close;
  FQuery.SQL.Text := 'UPDATE ITEMS SET NAME = ''x''';
  FQuery.ExecQuery;
  Assert.AreEqual(2, Integer(FQuery.RowsAffected));
end;

procedure TQueryTests.DuplicateKeyRaises;
begin
  Insert(1, 'a');
  Assert.WillRaise(
    procedure
    begin
      Insert(1, 'b');
    end, EFIBInterBaseError);
end;

initialization
  TDUnitX.RegisterTestFixture(TQueryTests);

end.
