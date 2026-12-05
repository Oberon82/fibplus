unit Test.DatabaseMethods;

// TFIBDatabase: Execute, QueryValue(s), Gen_Id, CreateGUIDDomain, CreateDatabase and DropDatabase,
// and a database of SQL dialect 1

interface

uses
  DUnitX.TestFramework, Test.Support, FIBDatabase;

type
  [TestFixture]
  TDatabaseMethodTests = class(TDatabaseTestCase)
  private
    // A component for a second file next to the test database, not created yet
    function SecondDatabase: TFIBDatabase;
    procedure CreateSecond(Db: TFIBDatabase);
  public
    [Setup]
    procedure Setup; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    procedure ExecuteRunsStatement;
    [Test]
    procedure ExecuteErrorRaises;
    [Test]
    procedure QueryValueReturnsField;
    [Test]
    procedure QueryValueWithParams;
    [Test]
    procedure QueryValueNoRowsReturnsNull;
    [Test]
    procedure QueryValueBlobAsString;
    [Test]
    procedure QueryValuesReturnsRow;
    [Test]
    procedure QueryValuesWithParams;
    [Test]
    procedure QueryValueOwnTransactionCommits;
    [Test]
    procedure QueryValueGivenTransactionStaysActive;
    [Test]
    procedure QueryValueErrorKeepsGivenTransaction;
    [Test]
    procedure GenIdSteps;
    [Test]
    procedure GenIdInGivenTransaction;
    [Test]
    procedure GenIdUnknownRaises;
    [Test]
    procedure GenIdCache;
    [Test]
    procedure CreateGUIDDomainOnce;
    [Test]
    procedure CreateExistingDatabaseRaises;
    [Test]
    procedure CreateWhenConnectedRaises;
    [Test]
    procedure DropDatabaseRemovesFile;
    [Test]
    procedure RecreatedDatabaseHasNewPrimaryKey;
    [Test]
    procedure RecreatedDatabaseHasNewProcedure;
    [Test]
    procedure PreparedQueryAfterRecreate;
  end;

  [TestFixture]
  TDialect1Tests = class(TDatabaseTestCase)
  private
    FDb: TFIBDatabase;
    FTr: TFIBTransaction;
    procedure Run(const SQL: string);
    function Matches(const Condition: string): Integer;
  public
    [Setup]
    procedure Setup; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    procedure DatabaseHasDialect1;
    [Test]
    procedure DateKeepsTime;
    [Test]
    procedure NumericIsDouble;
    [Test]
    procedure Int64ParamBecomesDouble;
    [Test]
    procedure DoubleQuotesMakeString;
    [Test]
    procedure GenIdNameInLowerCase;
    [Test]
    procedure DataSetGeneratedSQL;
  end;

implementation

uses
  System.SysUtils, System.Classes, System.Variants, System.DateUtils, System.Math, System.IOUtils,
  ibase, FIB, FIBQuery, FIBDataSet, FIBProps, FIBStoredProc;

const
  CRLF = #13#10;

{ TDatabaseMethodTests }

procedure TDatabaseMethodTests.Setup;
begin
  inherited;
  ExecSQL('CREATE TABLE ITEMS (ID INTEGER NOT NULL PRIMARY KEY, NAME VARCHAR(20), NOTE BLOB SUB_TYPE TEXT)');
  ExecSQL('INSERT INTO ITEMS VALUES (1, ''one'', ''first note'')');
  ExecSQL('INSERT INTO ITEMS VALUES (2, ''two'', NULL)');
  ExecSQL('CREATE SEQUENCE G');
end;

procedure TDatabaseMethodTests.TearDown;
begin
  inherited;
end;

function TDatabaseMethodTests.SecondDatabase: TFIBDatabase;
begin
  Result := TFIBDatabase.Create(nil);
  UseTestAPI(Result);
  Result.DBName := Database.DBName + '.second.fdb';
  Result.LibraryName := Database.LibraryName;
  Result.SQLDialect := 3;
end;

procedure TDatabaseMethodTests.CreateSecond(Db: TFIBDatabase);
begin
  Db.DBParams.Text :=
    'USER ' + QuotedStr(Database.ConnectParams.UserName) + CRLF +
    'PASSWORD ' + QuotedStr(Database.ConnectParams.Password);
  Db.CreateDatabase;
end;

procedure TDatabaseMethodTests.ExecuteRunsStatement;
begin
  Assert.IsTrue(Database.Execute('CREATE TABLE OTHER (ID INTEGER)'));
  Assert.AreEqual(1, Integer(Database.QueryValue(
    'SELECT COUNT(*) FROM RDB$RELATIONS WHERE RDB$RELATION_NAME = ''OTHER''', 0)));
  Database.Execute('INSERT INTO OTHER VALUES (5)');
  Assert.AreEqual(5, Integer(Database.QueryValue('SELECT ID FROM OTHER', 0)));
end;

// The internal transaction is rolled back, the next call works
procedure TDatabaseMethodTests.ExecuteErrorRaises;
begin
  Assert.WillRaiseDescendant(
    procedure
    begin
      Database.Execute('INSERT INTO ITEMS VALUES (1, ''duplicate'', NULL)');
    end, EFIBError);
  Assert.WillRaiseDescendant(
    procedure
    begin
      Database.Execute('INSERT INTO MISSING VALUES (1)');
    end, EFIBError);
  Database.Execute('INSERT INTO ITEMS VALUES (3, ''three'', NULL)');
  Assert.AreEqual(3, Integer(Database.QueryValue('SELECT COUNT(*) FROM ITEMS', 0)));
end;

procedure TDatabaseMethodTests.QueryValueReturnsField;
begin
  Assert.AreEqual('two', VarToStr(Database.QueryValue('SELECT ID, NAME FROM ITEMS WHERE ID = 2', 1)));
  Assert.AreEqual(2, Integer(Database.QueryValue('SELECT ID, NAME FROM ITEMS WHERE ID = 2', 0)));
end;

procedure TDatabaseMethodTests.QueryValueWithParams;
begin
  Assert.AreEqual('one', VarToStr(Database.QueryValue('SELECT NAME FROM ITEMS WHERE ID = :ID', 0, [1])));
  // the cached query takes new values
  Assert.AreEqual('two', VarToStr(Database.QueryValue('SELECT NAME FROM ITEMS WHERE ID = :ID', 0, [2])));
  // values go by position; the parser of FIBPlus wants a name after ? too
  Assert.AreEqual(2, Integer(Database.QueryValue('SELECT ID FROM ITEMS WHERE NAME = :NAME AND ID > ?MIN_ID', 0,
    ['two', 0])));
  Assert.AreEqual('two', Database.QueryValueAsStr('SELECT NAME FROM ITEMS WHERE ID = :ID', 0, [2]));
end;

procedure TDatabaseMethodTests.QueryValueNoRowsReturnsNull;
begin
  Assert.IsTrue(VarIsNull(Database.QueryValue('SELECT NAME FROM ITEMS WHERE ID = 99', 0)));
end;

procedure TDatabaseMethodTests.QueryValueBlobAsString;
begin
  Assert.AreEqual('first note', VarToStr(Database.QueryValue('SELECT NOTE FROM ITEMS WHERE ID = 1', 0)));
end;

procedure TDatabaseMethodTests.QueryValuesReturnsRow;
var
  Row: Variant;
begin
  Row := Database.QueryValues('SELECT ID, NAME, NOTE FROM ITEMS WHERE ID = 2');
  Assert.IsTrue(VarIsArray(Row));
  Assert.AreEqual(0, VarArrayLowBound(Row, 1));
  Assert.AreEqual(2, VarArrayHighBound(Row, 1));
  Assert.AreEqual(2, Integer(Row[0]));
  Assert.AreEqual('two', VarToStr(Row[1]));
  Assert.IsTrue(VarIsNull(Row[2]) or (VarToStr(Row[2]) = ''), 'NULL BLOB');

  Row := Database.QueryValues('SELECT ID, NOTE FROM ITEMS WHERE ID = 1');
  Assert.AreEqual('first note', VarToStr(Row[1]));
end;

procedure TDatabaseMethodTests.QueryValuesWithParams;
var
  Row: Variant;
begin
  Row := Database.QueryValues('SELECT ID, NAME FROM ITEMS WHERE ID = :ID', [1]);
  Assert.AreEqual('one', VarToStr(Row[1]));
end;

procedure TDatabaseMethodTests.QueryValueOwnTransactionCommits;
var
  Other: TFIBDatabase;
begin
  Assert.AreEqual(3, Integer(Database.QueryValue(
    'INSERT INTO ITEMS (ID, NAME) VALUES (3, ''three'') RETURNING ID', 0)));
  Other := NewConnection;
  try
    Assert.AreEqual(1, Integer(Other.QueryValue('SELECT COUNT(*) FROM ITEMS WHERE ID = 3', 0)));
  finally
    Other.Free;
  end;
end;

procedure TDatabaseMethodTests.QueryValueGivenTransactionStaysActive;
var
  Other: TFIBDatabase;
begin
  Transaction.StartTransaction;
  Assert.AreEqual(3, Integer(Database.QueryValue(
    'INSERT INTO ITEMS (ID, NAME) VALUES (3, ''three'') RETURNING ID', 0, Transaction)));
  Assert.IsTrue(Transaction.InTransaction);
  Assert.AreEqual(3, Integer(Database.QueryValue('SELECT COUNT(*) FROM ITEMS', 0, Transaction)));
  Other := NewConnection;
  try
    Assert.AreEqual(0, Integer(Other.QueryValue('SELECT COUNT(*) FROM ITEMS WHERE ID = 3', 0)), 'not committed');
  finally
    Other.Free;
  end;
  Transaction.Rollback;
  Assert.AreEqual(2, Integer(Database.QueryValue('SELECT COUNT(*) FROM ITEMS', 0)));
end;

procedure TDatabaseMethodTests.QueryValueErrorKeepsGivenTransaction;
begin
  Transaction.StartTransaction;
  Database.QueryValue('INSERT INTO ITEMS (ID, NAME) VALUES (3, ''three'') RETURNING ID', 0, Transaction);
  Assert.WillRaiseDescendant(
    procedure
    begin
      Database.QueryValue('INSERT INTO ITEMS (ID) VALUES (1) RETURNING ID', 0, Transaction);
    end, EFIBError);
  Assert.IsTrue(Transaction.InTransaction);
  Assert.AreEqual(3, Integer(Database.QueryValue('SELECT COUNT(*) FROM ITEMS', 0, Transaction)));
  Transaction.Commit;
end;

procedure TDatabaseMethodTests.GenIdSteps;
begin
  Assert.AreEqual(Int64(1), Database.Gen_Id('G', 1));
  Assert.AreEqual(Int64(11), Database.Gen_Id('G', 10));
  Assert.AreEqual(Int64(11), Database.Gen_Id('G', 0));
  Assert.AreEqual(Int64(6), Database.Gen_Id('G', -5));
  // in dialect 3 a name with lower case letters is quoted, so it is another sequence
  Assert.WillRaiseDescendant(
    procedure
    begin
      Database.Gen_Id('g', 1);
    end, EFIBError);
  Assert.AreEqual(Int64(7), Database.Gen_Id('G', 1));
end;

// The value is taken in the transaction, which stays active; a sequence is not rolled back
procedure TDatabaseMethodTests.GenIdInGivenTransaction;
begin
  Transaction.StartTransaction;
  Assert.AreEqual(Int64(1), Database.Gen_Id('G', 1, Transaction));
  Assert.IsTrue(Transaction.InTransaction);
  Transaction.Rollback;
  Assert.AreEqual(Int64(2), Database.Gen_Id('G', 1));
end;

procedure TDatabaseMethodTests.GenIdUnknownRaises;
begin
  Assert.WillRaiseDescendant(
    procedure
    begin
      Database.Gen_Id('MISSING', 1);
    end, EFIBError);
  Assert.AreEqual(Int64(1), Database.Gen_Id('G', 1));
end;

// Values of a step are given by the client, the server is called for the next step
procedure TDatabaseMethodTests.GenIdCache;
var
  FileName: string;
  I: Integer;
begin
  FileName := TPath.Combine(TPath.GetTempPath, 'fibtest_gen_' + TGUID.NewGuid.ToString.Trim(['{', '}']) + '.ini');
  try
    Database.GeneratorsCache.CacheFileName := FileName;
    Database.GeneratorsCache.DefaultStep := 5;
    Database.GeneratorsCache.UseGeneratorCache := forAll;
    for I := 1 to 7 do
      Assert.AreEqual(Int64(I), Database.Gen_Id('G', 1), 'value ' + IntToStr(I));
    // two steps of 5 were taken from the server
    Assert.AreEqual(10, Integer(Database.QueryValue('SELECT GEN_ID(G, 0) FROM RDB$DATABASE', 0)));
    Assert.IsTrue(TFile.Exists(FileName), 'cache file');
    // another step than 1 goes to the server
    Assert.AreEqual(Int64(12), Database.Gen_Id('G', 2));
  finally
    Database.GeneratorsCache.UseGeneratorCache := No;
    Database.GeneratorsCache.CacheFileName := '';
    if TFile.Exists(FileName) then
      TFile.Delete(FileName);
  end;
end;

procedure TDatabaseMethodTests.CreateGUIDDomainOnce;
const
  CountSQL = 'SELECT COUNT(*) FROM RDB$FIELDS WHERE RDB$FIELD_NAME = ''TGUID''';
begin
  Database.CreateGUIDDomain;
  Assert.AreEqual(1, Integer(Database.QueryValue(CountSQL, 0)));
  Database.CreateGUIDDomain;
  Assert.AreEqual(1, Integer(Database.QueryValue(CountSQL, 0)));
  Database.Execute('CREATE TABLE WITH_GUID (G TGUID)');
end;

procedure TDatabaseMethodTests.CreateExistingDatabaseRaises;
var
  Other: TFIBDatabase;
begin
  Other := SecondDatabase;
  try
    Other.DBName := Database.DBName;
    Assert.WillRaiseDescendant(
      procedure
      begin
        CreateSecond(Other);
      end, EFIBError);
    Assert.IsFalse(Other.Connected);
    // the existing database is not touched
    Assert.AreEqual(2, Integer(Database.QueryValue('SELECT COUNT(*) FROM ITEMS', 0)));
  finally
    Other.Free;
  end;
end;

procedure TDatabaseMethodTests.CreateWhenConnectedRaises;
begin
  Assert.WillRaiseDescendant(
    procedure
    begin
      Database.CreateDatabase;
    end, EFIBError);
  Assert.IsTrue(Database.Connected);
end;

procedure TDatabaseMethodTests.DropDatabaseRemovesFile;
var
  Other: TFIBDatabase;
begin
  Other := SecondDatabase;
  try
    CreateSecond(Other);
    Assert.IsTrue(Other.Connected);
    Other.Execute('CREATE TABLE T (ID INTEGER)');
    Other.DropDatabase;
    Assert.IsFalse(Other.Connected);
    Other.DBParams.Assign(Database.DBParams);
    Assert.WillRaiseDescendant(
      procedure
      begin
        Other.Open;
      end, EFIBError);
  finally
    Other.Free;
  end;
end;

// The metadata cache is keyed by the database name: a new database of the same name
// must not get the primary key of the dropped one
procedure TDatabaseMethodTests.RecreatedDatabaseHasNewPrimaryKey;

  function KeyOfT(Db: TFIBDatabase): string;
  var
    Tr: TFIBTransaction;
    DataSet: TFIBDataSet;
  begin
    Tr := TFIBTransaction.Create(nil);
    DataSet := TFIBDataSet.Create(nil);
    try
      Tr.DefaultDatabase := Db;
      DataSet.Database := Db;
      DataSet.Transaction := Tr;
      DataSet.SelectSQL.Text := 'SELECT ID, CODE FROM T';
      Tr.StartTransaction;
      DataSet.Open;
      Result := DataSet.PrimaryKeyFields('T');
      DataSet.Close;
      Tr.Commit;
    finally
      DataSet.Free;
      Tr.Free;
    end;
  end;

var
  Other: TFIBDatabase;
begin
  Other := SecondDatabase;
  try
    CreateSecond(Other);
    Other.Execute('CREATE TABLE T (ID INTEGER NOT NULL PRIMARY KEY, CODE INTEGER)');
    Assert.AreEqual('ID', KeyOfT(Other));
    Other.DropDatabase;

    CreateSecond(Other);
    try
      Other.Execute('CREATE TABLE T (ID INTEGER, CODE INTEGER NOT NULL PRIMARY KEY)');
      Assert.AreEqual('CODE', KeyOfT(Other));
    finally
      Other.DropDatabase;
    end;
  finally
    Other.Free;
  end;
end;

procedure TDatabaseMethodTests.RecreatedDatabaseHasNewProcedure;

  function Call(Db: TFIBDatabase; const Values: array of Integer): Integer;
  var
    Tr: TFIBTransaction;
    Proc: TFIBStoredProc;
    I: Integer;
  begin
    Tr := TFIBTransaction.Create(nil);
    Proc := TFIBStoredProc.Create(nil);
    try
      Tr.DefaultDatabase := Db;
      Proc.Database := Db;
      Proc.Transaction := Tr;
      Proc.StoredProcName := 'P';
      Tr.StartTransaction;
      for I := 0 to High(Values) do
        Proc.Params[I].AsInteger := Values[I];
      Proc.ExecProc;
      Result := Proc.FieldByName('R').AsInteger;
      Tr.Commit;
    finally
      Proc.Free;
      Tr.Free;
    end;
  end;

var
  Other: TFIBDatabase;
begin
  Other := SecondDatabase;
  try
    CreateSecond(Other);
    Other.Execute('CREATE PROCEDURE P (A INTEGER) RETURNS (R INTEGER) AS BEGIN R = A; END');
    Assert.AreEqual(5, Call(Other, [5]));
    Other.DropDatabase;

    CreateSecond(Other);
    try
      Other.Execute('CREATE PROCEDURE P (A INTEGER, B INTEGER) RETURNS (R INTEGER) AS BEGIN R = A + B; END');
      Assert.AreEqual(3, Call(Other, [1, 2]));
    finally
      Other.DropDatabase;
    end;
  finally
    Other.Free;
  end;
end;

// DropDatabase frees the statement like Close does, the query prepares itself again
procedure TDatabaseMethodTests.PreparedQueryAfterRecreate;
var
  Other: TFIBDatabase;
  Tr: TFIBTransaction;
  Query: TFIBQuery;
begin
  Other := SecondDatabase;
  Tr := TFIBTransaction.Create(nil);
  Query := TFIBQuery.Create(nil);
  try
    Tr.DefaultDatabase := Other;
    Query.Database := Other;
    Query.Transaction := Tr;
    Query.SQL.Text := 'SELECT COUNT(*) FROM RDB$RELATIONS WHERE RDB$RELATION_NAME = ''T''';
    CreateSecond(Other);
    Tr.StartTransaction;
    Query.ExecQuery;
    Assert.AreEqual(0, Query.Fields[0].AsInteger);
    Query.Close;
    Tr.Commit;
    Assert.IsTrue(Query.Prepared);
    Other.DropDatabase;
    Assert.IsFalse(Query.Prepared, 'prepared after the drop');

    CreateSecond(Other);
    try
      Other.Execute('CREATE TABLE T (ID INTEGER)');
      Tr.StartTransaction;
      Query.ExecQuery;
      Assert.AreEqual(1, Query.Fields[0].AsInteger);
      Query.Close;
      Tr.Commit;
    finally
      Other.DropDatabase;
    end;
  finally
    Query.Free;
    Tr.Free;
    Other.Free;
  end;
end;

{ TDialect1Tests }

procedure TDialect1Tests.Setup;
begin
  inherited;
  FDb := TFIBDatabase.Create(nil);
  UseTestAPI(FDb);
  FDb.DBName := Database.DBName + '.dialect1.fdb';
  FDb.LibraryName := Database.LibraryName;
  FDb.SQLDialect := 1;
  FDb.DBParams.Text :=
    'USER ' + QuotedStr(Database.ConnectParams.UserName) + CRLF +
    'PASSWORD ' + QuotedStr(Database.ConnectParams.Password) + CRLF +
    'DEFAULT CHARACTER SET UTF8';
  FDb.CreateDatabase;
  FDb.Close;
  FDb.DBParams.Assign(Database.DBParams);
  FDb.Open;
  FTr := TFIBTransaction.Create(nil);
  FTr.DefaultDatabase := FDb;
  FDb.DefaultTransaction := FTr;
end;

procedure TDialect1Tests.TearDown;
begin
  try
    if (FTr <> nil) and FTr.Active then
      FTr.Rollback;
    if (FDb <> nil) and FDb.Connected then
    begin
      FDb.Close;
      FDb.Open;
      FDb.DropDatabase;
    end;
  finally
    FreeAndNil(FTr);
    FreeAndNil(FDb);
    inherited;
  end;
end;

procedure TDialect1Tests.Run(const SQL: string);
begin
  if FTr.InTransaction then
    FTr.Commit;
  FDb.Execute(SQL);
end;

function TDialect1Tests.Matches(const Condition: string): Integer;
begin
  if not FTr.InTransaction then
    FTr.StartTransaction;
  Result := FDb.QueryValue('SELECT COUNT(*) FROM T WHERE ' + Condition, 0, FTr);
end;

procedure TDialect1Tests.DatabaseHasDialect1;
begin
  Assert.AreEqual(1, Integer(FDb.DBSQLDialect));
  Assert.AreEqual(1, FDb.SQLDialect);
end;

// DATE of dialect 1 is a timestamp
procedure TDialect1Tests.DateKeepsTime;
var
  Query: TFIBQuery;
  Value: TDateTime;
begin
  Run('CREATE TABLE T (V DATE)');
  Value := EncodeDateTime(2024, 5, 6, 10, 20, 30, 0);
  FTr.StartTransaction;
  Query := TFIBQuery.Create(nil);
  try
    Query.Database := FDb;
    Query.Transaction := FTr;
    Query.SQL.Text := 'INSERT INTO T (V) VALUES (:V)';
    Query.ParamByName('V').AsDateTime := Value;
    Query.ExecQuery;
    Query.Close;
    Query.SQL.Text := 'SELECT V FROM T';
    Query.ExecQuery;
    Assert.AreEqual(SQL_TIMESTAMP, Query.Fields[0].SQLType);
    Assert.IsTrue(SameDateTime(Value, Query.Fields[0].AsDateTime));
  finally
    Query.Free;
  end;
end;

// NUMERIC with more than 9 digits is DOUBLE PRECISION in dialect 1
procedure TDialect1Tests.NumericIsDouble;
var
  Query: TFIBQuery;
begin
  Run('CREATE TABLE T (V NUMERIC(15, 2))');
  FTr.StartTransaction;
  Query := TFIBQuery.Create(nil);
  try
    Query.Database := FDb;
    Query.Transaction := FTr;
    Query.SQL.Text := 'INSERT INTO T (V) VALUES (:V)';
    Query.ParamByName('V').AsCurrency := 1234.56;
    Query.ExecQuery;
    Assert.AreEqual(1, Matches('V = 1234.56'));
    Query.Close;
    Query.SQL.Text := 'SELECT V FROM T';
    Query.ExecQuery;
    Assert.AreEqual(SQL_DOUBLE, Query.Fields[0].SQLType);
    Assert.IsTrue(SameValue(1234.56, Query.Fields[0].AsDouble, 1E-9));
    Assert.IsTrue(Currency(1234.56) = Query.Fields[0].AsCurrency, CurrToStr(Query.Fields[0].AsCurrency));
  finally
    Query.Free;
  end;
end;

// Dialect 1 has no BIGINT
procedure TDialect1Tests.Int64ParamBecomesDouble;
var
  Query: TFIBQuery;
begin
  Run('CREATE TABLE T (A DOUBLE PRECISION, B INTEGER)');
  FTr.StartTransaction;
  Query := TFIBQuery.Create(nil);
  try
    Query.Database := FDb;
    Query.Transaction := FTr;
    Query.SQL.Text := 'INSERT INTO T (A, B) VALUES (:A, :B)';
    Query.ParamByName('A').AsInt64 := 5000000000;
    Query.ParamByName('B').AsInt64 := 7;
    Query.ExecQuery;
    Assert.AreEqual(1, Matches('A = 5000000000 AND B = 7'));
  finally
    Query.Free;
  end;
end;

procedure TDialect1Tests.DoubleQuotesMakeString;
begin
  // CHAR(3) UTF8 comes padded to its 12 bytes, see TQueryFeatureTests.CharKeepsDeclaredLength
  Assert.AreEqual('abc', TrimRight(VarToStr(FDb.QueryValue('SELECT "abc" FROM RDB$DATABASE', 0))));
end;

procedure TDialect1Tests.GenIdNameInLowerCase;
begin
  Run('CREATE GENERATOR G1');
  Assert.AreEqual(Int64(1), FDb.Gen_Id('g1', 1));
  Assert.AreEqual(Int64(3), FDb.Gen_Id('G1', 2));
end;

// SQL generated for a table named in lower case
procedure TDialect1Tests.DataSetGeneratedSQL;
var
  DataSet: TFIBDataSet;
begin
  Run('CREATE TABLE T (ID INTEGER NOT NULL PRIMARY KEY, NAME VARCHAR(20))');
  Run('INSERT INTO T VALUES (1, ''one'')');
  FTr.StartTransaction;
  DataSet := TFIBDataSet.Create(nil);
  try
    DataSet.Database := FDb;
    DataSet.Transaction := FTr;
    DataSet.UpdateTransaction := FTr;
    DataSet.SelectSQL.Text := 'select id, name from t order by id';
    DataSet.AutoUpdateOptions.UpdateTableName := 't';
    DataSet.AutoUpdateOptions.KeyFields := 'id';
    DataSet.AutoUpdateOptions.AutoReWriteSqls := True;
    DataSet.Open;
    Assert.AreEqual('one', DataSet.FieldByName('NAME').AsString);

    DataSet.Edit;
    DataSet.FieldByName('NAME').AsString := 'uno';
    DataSet.Post;
    Assert.AreEqual(1, Matches('ID = 1 AND NAME = ''uno'''));

    DataSet.Append;
    DataSet.FieldByName('ID').AsInteger := 2;
    DataSet.FieldByName('NAME').AsString := 'two';
    DataSet.Post;
    Assert.AreEqual(1, Matches('ID = 2 AND NAME = ''two'''));

    DataSet.First;
    DataSet.Delete;
    Assert.AreEqual(0, Matches('ID = 1'));
    Assert.AreEqual(1, Integer(DataSet.RecordCount));
  finally
    DataSet.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TDatabaseMethodTests);
  TDUnitX.RegisterTestFixture(TDialect1Tests);

end.
