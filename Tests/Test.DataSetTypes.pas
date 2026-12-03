unit Test.DataSetTypes;

// Insert, select and update of every column type through TFIBDataSet and its fields

interface

uses
  DUnitX.TestFramework, Test.Support, Test.TypeCases, FIBDataSet;

type
  [TestFixture]
  TDataSetTypeTests = class(TDatabaseTestCase)
  private
    FDataSet: TFIBDataSet;
    // Table T (ID, V) with V of the type of the case, and the statements of the dataset
    function CreateTable(const Key: string): TTypeCase;
    procedure InsertLiteral(const C: TTypeCase; const Value: string);
    procedure CheckStored(const C: TTypeCase; const Value: string);
    procedure CheckStoredNull;
  public
    [Setup]
    procedure Setup; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    [TestCase('smallint', 'smallint')]
    [TestCase('integer', 'integer')]
    [TestCase('bigint', 'bigint')]
    [TestCase('int128', 'int128')]
    [TestCase('numeric4_2', 'numeric4_2')]
    [TestCase('numeric9_3', 'numeric9_3')]
    [TestCase('numeric18_4', 'numeric18_4')]
    [TestCase('decimal18_6', 'decimal18_6')]
    [TestCase('numeric38_10', 'numeric38_10')]
    [TestCase('decfloat16', 'decfloat16')]
    [TestCase('decfloat34', 'decfloat34')]
    [TestCase('float', 'float')]
    [TestCase('double', 'double')]
    [TestCase('boolean', 'boolean')]
    [TestCase('date', 'date')]
    [TestCase('time', 'time')]
    [TestCase('timestamp', 'timestamp')]
    [TestCase('char', 'char')]
    [TestCase('varchar', 'varchar')]
    [TestCase('varchar_unicode', 'varchar_unicode')]
    [TestCase('varchar_win1257', 'varchar_win1257')]
    [TestCase('blob_text', 'blob_text')]
    [TestCase('blob_binary', 'blob_binary')]
    [TestCase('char_octets', 'char_octets')]
    [TestCase('binary', 'binary')]
    [TestCase('varbinary', 'varbinary')]
    [TestCase('guid', 'guid')]
    procedure InsertAndPost(const Key: string);
    [Test]
    [TestCase('smallint', 'smallint')]
    [TestCase('integer', 'integer')]
    [TestCase('bigint', 'bigint')]
    [TestCase('int128', 'int128')]
    [TestCase('numeric4_2', 'numeric4_2')]
    [TestCase('numeric9_3', 'numeric9_3')]
    [TestCase('numeric18_4', 'numeric18_4')]
    [TestCase('decimal18_6', 'decimal18_6')]
    [TestCase('numeric38_10', 'numeric38_10')]
    [TestCase('decfloat16', 'decfloat16')]
    [TestCase('decfloat34', 'decfloat34')]
    [TestCase('float', 'float')]
    [TestCase('double', 'double')]
    [TestCase('boolean', 'boolean')]
    [TestCase('date', 'date')]
    [TestCase('time', 'time')]
    [TestCase('timestamp', 'timestamp')]
    [TestCase('char', 'char')]
    [TestCase('varchar', 'varchar')]
    [TestCase('varchar_unicode', 'varchar_unicode')]
    [TestCase('varchar_win1257', 'varchar_win1257')]
    [TestCase('blob_text', 'blob_text')]
    [TestCase('blob_binary', 'blob_binary')]
    [TestCase('char_octets', 'char_octets')]
    [TestCase('binary', 'binary')]
    [TestCase('varbinary', 'varbinary')]
    [TestCase('guid', 'guid')]
    procedure OpenReadsValue(const Key: string);
    [Test]
    [TestCase('smallint', 'smallint')]
    [TestCase('integer', 'integer')]
    [TestCase('bigint', 'bigint')]
    [TestCase('int128', 'int128')]
    [TestCase('numeric4_2', 'numeric4_2')]
    [TestCase('numeric9_3', 'numeric9_3')]
    [TestCase('numeric18_4', 'numeric18_4')]
    [TestCase('decimal18_6', 'decimal18_6')]
    [TestCase('numeric38_10', 'numeric38_10')]
    [TestCase('decfloat16', 'decfloat16')]
    [TestCase('decfloat34', 'decfloat34')]
    [TestCase('float', 'float')]
    [TestCase('double', 'double')]
    [TestCase('boolean', 'boolean')]
    [TestCase('date', 'date')]
    [TestCase('time', 'time')]
    [TestCase('timestamp', 'timestamp')]
    [TestCase('char', 'char')]
    [TestCase('varchar', 'varchar')]
    [TestCase('varchar_unicode', 'varchar_unicode')]
    [TestCase('varchar_win1257', 'varchar_win1257')]
    [TestCase('blob_text', 'blob_text')]
    [TestCase('blob_binary', 'blob_binary')]
    [TestCase('char_octets', 'char_octets')]
    [TestCase('binary', 'binary')]
    [TestCase('varbinary', 'varbinary')]
    [TestCase('guid', 'guid')]
    procedure EditAndPost(const Key: string);
    [Test]
    [TestCase('smallint', 'smallint')]
    [TestCase('integer', 'integer')]
    [TestCase('bigint', 'bigint')]
    [TestCase('int128', 'int128')]
    [TestCase('numeric4_2', 'numeric4_2')]
    [TestCase('numeric9_3', 'numeric9_3')]
    [TestCase('numeric18_4', 'numeric18_4')]
    [TestCase('decimal18_6', 'decimal18_6')]
    [TestCase('numeric38_10', 'numeric38_10')]
    [TestCase('decfloat16', 'decfloat16')]
    [TestCase('decfloat34', 'decfloat34')]
    [TestCase('float', 'float')]
    [TestCase('double', 'double')]
    [TestCase('boolean', 'boolean')]
    [TestCase('date', 'date')]
    [TestCase('time', 'time')]
    [TestCase('timestamp', 'timestamp')]
    [TestCase('char', 'char')]
    [TestCase('varchar', 'varchar')]
    [TestCase('varchar_unicode', 'varchar_unicode')]
    [TestCase('varchar_win1257', 'varchar_win1257')]
    [TestCase('blob_text', 'blob_text')]
    [TestCase('blob_binary', 'blob_binary')]
    [TestCase('char_octets', 'char_octets')]
    [TestCase('binary', 'binary')]
    [TestCase('varbinary', 'varbinary')]
    [TestCase('guid', 'guid')]
    procedure NullAndBack(const Key: string);
    [Test]
    [TestCase('smallint', 'smallint')]
    [TestCase('integer', 'integer')]
    [TestCase('bigint', 'bigint')]
    [TestCase('int128', 'int128')]
    [TestCase('numeric4_2', 'numeric4_2')]
    [TestCase('numeric9_3', 'numeric9_3')]
    [TestCase('numeric18_4', 'numeric18_4')]
    [TestCase('decimal18_6', 'decimal18_6')]
    [TestCase('numeric38_10', 'numeric38_10')]
    [TestCase('decfloat16', 'decfloat16')]
    [TestCase('decfloat34', 'decfloat34')]
    [TestCase('float', 'float')]
    [TestCase('double', 'double')]
    [TestCase('boolean', 'boolean')]
    [TestCase('date', 'date')]
    [TestCase('time', 'time')]
    [TestCase('timestamp', 'timestamp')]
    [TestCase('char', 'char')]
    [TestCase('varchar', 'varchar')]
    [TestCase('varchar_unicode', 'varchar_unicode')]
    [TestCase('varchar_win1257', 'varchar_win1257')]
    [TestCase('char_octets', 'char_octets')]
    [TestCase('binary', 'binary')]
    [TestCase('varbinary', 'varbinary')]
    [TestCase('guid', 'guid')]
    procedure SelectByParam(const Key: string);
  end;

implementation

uses
  System.SysUtils, Data.DB, FIBProps;

procedure TDataSetTypeTests.Setup;
begin
  inherited;
  FDataSet := TFIBDataSet.Create(nil);
  FDataSet.Database := Database;
  FDataSet.Transaction := Transaction;
  FDataSet.UpdateTransaction := Transaction;
  // GUID field for a GUID domain, exact values for NUMERIC with more than 4 decimals
  FDataSet.PrepareOptions := FDataSet.PrepareOptions + [psUseGuidField, psSQLINT64ToBCD];
end;

procedure TDataSetTypeTests.TearDown;
begin
  FreeAndNil(FDataSet);
  inherited;
end;

function TDataSetTypeTests.CreateTable(const Key: string): TTypeCase;
var
  ColumnType: string;
begin
  Result := TypeCase(Key);
  ColumnType := Result.SQLType;
  if Result.Kind = vkGuid then
  begin
    // psUseGuidField looks at the name of the domain
    ExecSQL('CREATE DOMAIN FIB$GUID AS ' + ColumnType);
    ColumnType := 'FIB$GUID';
  end;
  ExecSQL('CREATE TABLE T (ID INTEGER NOT NULL PRIMARY KEY, V ' + ColumnType + ')');
  Transaction.StartTransaction;

  FDataSet.SelectSQL.Text := 'SELECT ID, V FROM T ORDER BY ID';
  FDataSet.InsertSQL.Text := 'INSERT INTO T (ID, V) VALUES (:ID, :V)';
  FDataSet.UpdateSQL.Text := 'UPDATE T SET V = :V WHERE ID = :OLD_ID';
  FDataSet.DeleteSQL.Text := 'DELETE FROM T WHERE ID = :OLD_ID';
  FDataSet.RefreshSQL.Text := 'SELECT ID, V FROM T WHERE ID = :OLD_ID';
end;

procedure TDataSetTypeTests.InsertLiteral(const C: TTypeCase; const Value: string);
begin
  Database.QueryValue('INSERT INTO T (ID, V) VALUES (1, ' + SqlLiteral(C, Value) + ') RETURNING ID', 0, Transaction);
end;

procedure TDataSetTypeTests.CheckStored(const C: TTypeCase; const Value: string);
var
  Count: Integer;
begin
  Count := Database.QueryValue('SELECT COUNT(*) FROM T WHERE ID = 1 AND V = ' + SqlLiteral(C, Value), 0, Transaction);
  Assert.AreEqual(1, Count, 'the server does not hold ' + Value);
end;

procedure TDataSetTypeTests.CheckStoredNull;
var
  Count: Integer;
begin
  Count := Database.QueryValue('SELECT COUNT(*) FROM T WHERE ID = 1 AND V IS NULL', 0, Transaction);
  Assert.AreEqual(1, Count);
end;

procedure TDataSetTypeTests.InsertAndPost(const Key: string);
var
  C: TTypeCase;
begin
  C := CreateTable(Key);
  FDataSet.Open;
  FDataSet.Append;
  FDataSet.FieldByName('ID').AsInteger := 1;
  SetField(FDataSet.FieldByName('V'), C, C.First);
  FDataSet.Post;
  CheckStored(C, C.First);
  // the row as RefreshSQL read it back
  CheckField(FDataSet.FieldByName('V'), C, C.First);
end;

procedure TDataSetTypeTests.OpenReadsValue(const Key: string);
var
  C: TTypeCase;
begin
  C := CreateTable(Key);
  InsertLiteral(C, C.First);
  FDataSet.Open;
  CheckField(FDataSet.FieldByName('V'), C, C.First);
end;

procedure TDataSetTypeTests.EditAndPost(const Key: string);
var
  C: TTypeCase;
begin
  C := CreateTable(Key);
  InsertLiteral(C, C.First);
  FDataSet.Open;
  FDataSet.Edit;
  SetField(FDataSet.FieldByName('V'), C, C.Second);
  FDataSet.Post;
  CheckStored(C, C.Second);
  FDataSet.Close;
  FDataSet.Open;
  CheckField(FDataSet.FieldByName('V'), C, C.Second);
end;

procedure TDataSetTypeTests.NullAndBack(const Key: string);
var
  C: TTypeCase;
begin
  C := CreateTable(Key);
  FDataSet.Open;
  FDataSet.Append;
  FDataSet.FieldByName('ID').AsInteger := 1;
  FDataSet.FieldByName('V').Clear;
  FDataSet.Post;
  CheckStoredNull;
  Assert.IsTrue(FDataSet.FieldByName('V').IsNull);

  FDataSet.Edit;
  SetField(FDataSet.FieldByName('V'), C, C.First);
  FDataSet.Post;
  CheckStored(C, C.First);

  FDataSet.Edit;
  FDataSet.FieldByName('V').Clear;
  FDataSet.Post;
  CheckStoredNull;
end;

procedure TDataSetTypeTests.SelectByParam(const Key: string);
var
  C: TTypeCase;
begin
  C := CreateTable(Key);
  InsertLiteral(C, C.First);
  FDataSet.SelectSQL.Text := 'SELECT ID, V FROM T WHERE V = :V';
  SetParam(FDataSet.ParamByName('V'), C, C.First);
  FDataSet.Open;
  Assert.IsFalse(FDataSet.IsEmpty, 'not found by ' + C.First);
  FDataSet.Close;
  SetParam(FDataSet.ParamByName('V'), C, C.Second);
  FDataSet.Open;
  Assert.IsTrue(FDataSet.IsEmpty, 'found by ' + C.Second);
end;

initialization
  TDUnitX.RegisterTestFixture(TDataSetTypeTests);

end.
