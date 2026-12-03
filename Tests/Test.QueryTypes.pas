unit Test.QueryTypes;

// Insert, select and update of every column type through TFIBQuery

interface

uses
  DUnitX.TestFramework, Test.Support, Test.TypeCases, FIBQuery;

type
  [TestFixture]
  TQueryTypeTests = class(TDatabaseTestCase)
  private
    FQuery: TFIBQuery;
    // Table T (ID, V) with V of the type of the case
    function CreateTable(const Key: string): TTypeCase;
    procedure Prepare(const SQL: string);
    procedure InsertLiteral(const C: TTypeCase; const Value: string);
    // The server compares the stored value with the literal
    procedure CheckStored(const C: TTypeCase; const Value: string);
    procedure CheckStoredNull;
    procedure OpenRow;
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
    procedure InsertParam(const Key: string);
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
    procedure SelectColumn(const Key: string);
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
    procedure UpdateParam(const Key: string);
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
  System.SysUtils;

procedure TQueryTypeTests.Setup;
begin
  inherited;
  FQuery := TFIBQuery.Create(nil);
  FQuery.Database := Database;
  FQuery.Transaction := Transaction;
end;

procedure TQueryTypeTests.TearDown;
begin
  FreeAndNil(FQuery);
  inherited;
end;

function TQueryTypeTests.CreateTable(const Key: string): TTypeCase;
begin
  Result := TypeCase(Key);
  ExecSQL('CREATE TABLE T (ID INTEGER NOT NULL PRIMARY KEY, V ' + Result.SQLType + ')');
  Transaction.StartTransaction;
end;

procedure TQueryTypeTests.Prepare(const SQL: string);
begin
  FQuery.Close;
  FQuery.SQL.Text := SQL;
end;

procedure TQueryTypeTests.InsertLiteral(const C: TTypeCase; const Value: string);
begin
  Prepare('INSERT INTO T (ID, V) VALUES (1, ' + SqlLiteral(C, Value) + ')');
  FQuery.ExecQuery;
end;

procedure TQueryTypeTests.CheckStored(const C: TTypeCase; const Value: string);
var
  Count: Integer;
begin
  Count := Database.QueryValue('SELECT COUNT(*) FROM T WHERE ID = 1 AND V = ' + SqlLiteral(C, Value), 0, Transaction);
  Assert.AreEqual(1, Count, 'the server does not hold ' + Value);
end;

procedure TQueryTypeTests.CheckStoredNull;
var
  Count: Integer;
begin
  Count := Database.QueryValue('SELECT COUNT(*) FROM T WHERE ID = 1 AND V IS NULL', 0, Transaction);
  Assert.AreEqual(1, Count);
end;

procedure TQueryTypeTests.OpenRow;
begin
  Prepare('SELECT V FROM T WHERE ID = 1');
  FQuery.ExecQuery;
end;

procedure TQueryTypeTests.InsertParam(const Key: string);
var
  C: TTypeCase;
begin
  C := CreateTable(Key);
  Prepare('INSERT INTO T (ID, V) VALUES (1, :V)');
  SetParam(FQuery.ParamByName('V'), C, C.First);
  FQuery.ExecQuery;
  CheckStored(C, C.First);
end;

procedure TQueryTypeTests.SelectColumn(const Key: string);
var
  C: TTypeCase;
begin
  C := CreateTable(Key);
  InsertLiteral(C, C.First);
  OpenRow;
  CheckColumn(FQuery.FieldByName('V'), C, C.First);
end;

procedure TQueryTypeTests.UpdateParam(const Key: string);
var
  C: TTypeCase;
begin
  C := CreateTable(Key);
  InsertLiteral(C, C.First);
  Prepare('UPDATE T SET V = :V WHERE ID = 1');
  SetParam(FQuery.ParamByName('V'), C, C.Second);
  FQuery.ExecQuery;
  CheckStored(C, C.Second);
  OpenRow;
  CheckColumn(FQuery.FieldByName('V'), C, C.Second);
end;

procedure TQueryTypeTests.NullAndBack(const Key: string);
var
  C: TTypeCase;
begin
  C := CreateTable(Key);
  Prepare('INSERT INTO T (ID, V) VALUES (1, :V)');
  FQuery.ParamByName('V').IsNull := True;
  FQuery.ExecQuery;
  CheckStoredNull;
  OpenRow;
  Assert.IsTrue(FQuery.FieldByName('V').IsNull);

  // the same prepared statement with a value and then null again
  Prepare('UPDATE T SET V = :V WHERE ID = 1');
  SetParam(FQuery.ParamByName('V'), C, C.First);
  FQuery.ExecQuery;
  CheckStored(C, C.First);
  FQuery.ParamByName('V').IsNull := True;
  FQuery.ExecQuery;
  CheckStoredNull;
end;

procedure TQueryTypeTests.SelectByParam(const Key: string);
var
  C: TTypeCase;
begin
  C := CreateTable(Key);
  InsertLiteral(C, C.First);
  Prepare('SELECT ID FROM T WHERE V = :V');
  SetParam(FQuery.ParamByName('V'), C, C.First);
  FQuery.ExecQuery;
  Assert.IsFalse(FQuery.Eof, 'not found by ' + C.First);
  FQuery.Close;
  SetParam(FQuery.ParamByName('V'), C, C.Second);
  FQuery.ExecQuery;
  Assert.IsTrue(FQuery.Eof, 'found by ' + C.Second);
end;

initialization
  TDUnitX.RegisterTestFixture(TQueryTypeTests);

end.
