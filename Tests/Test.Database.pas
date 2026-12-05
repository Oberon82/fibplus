unit Test.Database;

interface

uses
  DUnitX.TestFramework, Test.Support;

type
  [TestFixture]
  TDatabaseTests = class(TDatabaseTestCase)
  private
    procedure InsertRow;
  public
    [Setup]
    procedure Setup; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    procedure OpenAndClose;
    [Test]
    procedure WrongPasswordRaises;
    [Test]
    procedure CommitKeepsRow;
    [Test]
    procedure RollbackDiscardsRow;
    [Test]
    procedure DropDatabaseWithActiveTransaction;
    [Test]
    procedure DropDatabaseAfterMetadataLookup;
  end;

implementation

uses
  System.SysUtils, FIB, FIBDatabase, FIBQuery;

procedure TDatabaseTests.Setup;
begin
  inherited;
  ExecSQL('CREATE TABLE ITEMS (ID INTEGER NOT NULL PRIMARY KEY)');
end;

procedure TDatabaseTests.TearDown;
begin
  inherited;
end;

// In Transaction; Database.Execute would run in the internal transaction and commit
procedure TDatabaseTests.InsertRow;
var
  Query: TFIBQuery;
begin
  Query := TFIBQuery.Create(nil);
  try
    Query.Database := Database;
    Query.Transaction := Transaction;
    Query.SQL.Text := 'INSERT INTO ITEMS (ID) VALUES (1)';
    Query.ExecQuery;
  finally
    Query.Free;
  end;
end;

procedure TDatabaseTests.OpenAndClose;
begin
  Assert.IsTrue(Database.Connected);
  Database.Close;
  Assert.IsFalse(Database.Connected);
  Database.Open;
  Assert.IsTrue(Database.Connected);
end;

procedure TDatabaseTests.WrongPasswordRaises;
var
  Other: TFIBDatabase;
begin
  Other := TFIBDatabase.Create(nil);
  UseTestAPI(Other);
  try
    Other.DBName := Database.DBName;
    Other.LibraryName := Database.LibraryName;
    Other.ConnectParams.UserName := Database.ConnectParams.UserName;
    Other.ConnectParams.Password := 'not-' + Database.ConnectParams.Password;
    Assert.WillRaise(
      procedure
      begin
        Other.Open;
      end, EFIBInterBaseError);
    Assert.IsFalse(Other.Connected);
  finally
    Other.Free;
  end;
end;

procedure TDatabaseTests.CommitKeepsRow;
begin
  Transaction.StartTransaction;
  InsertRow;
  Transaction.Commit;
  Assert.AreEqual('1', Database.QueryValueAsStr('SELECT COUNT(*) FROM ITEMS', 0));
end;

procedure TDatabaseTests.RollbackDiscardsRow;
begin
  Transaction.StartTransaction;
  InsertRow;
  Transaction.Rollback;
  Assert.AreEqual('0', Database.QueryValueAsStr('SELECT COUNT(*) FROM ITEMS', 0));
end;

// The transaction component must not keep a handle of the dropped database
procedure TDatabaseTests.DropDatabaseWithActiveTransaction;
var
  Other: TFIBDatabase;
  OtherTransaction: TFIBTransaction;
begin
  Other := NewDatabase;
  OtherTransaction := TFIBTransaction.Create(nil);
  try
    OtherTransaction.DefaultDatabase := Other;
    OtherTransaction.StartTransaction;
    Other.DropDatabase;
    Assert.IsFalse(Other.Connected);
  finally
    Assert.WillNotRaise(
      procedure
      begin
        FreeAndNil(OtherTransaction);
        FreeAndNil(Other);
      end);
  end;
end;

// A metadata lookup leaves the internal transaction of the database active
procedure TDatabaseTests.DropDatabaseAfterMetadataLookup;
var
  Other: TFIBDatabase;
begin
  Other := NewDatabase;
  try
    Other.Execute('CREATE TABLE T (ID INTEGER)');
    Assert.AreEqual(0, Integer(Other.InsertsCount['T']));
    Other.DropDatabase;
  finally
    Assert.WillNotRaise(
      procedure
      begin
        FreeAndNil(Other);
      end);
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TDatabaseTests);

end.
