unit Test.SharedHandle;

// A component which takes the attachment or transaction handle of another one.

interface

uses
  DUnitX.TestFramework, Test.Support, FIBDatabase, FIBQuery;

type
  [TestFixture]
  TSharedHandleTests = class(TDatabaseTestCase)
  private
    // Another component on the attachment of Database
    function Shared: TFIBDatabase;
    // Another component on the started Transaction
    function SharedTransaction: TFIBTransaction;
    procedure Insert(Db: TFIBDatabase; Tr: TFIBTransaction; ID: Integer; const Name: string);
    function CountThrough(Tr: TFIBTransaction): Integer;
  protected
    // handles are shared with the ISC API only
    function TestAPI: TFIBClientAPI; override;
  public
    [Setup]
    procedure Setup; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    procedure DatabaseUsesSharedAttachment;
    [Test]
    procedure TextThroughSharedAttachment;
    [Test]
    procedure QueryValueKeepsUnicodeText;
    [Test]
    procedure QueryValueAsStrKeepsUnicodeText;
    [Test]
    procedure ClosingSharedKeepsOwnerConnected;
    [Test]
    procedure FreeingSharedKeepsOwnerConnected;
    [Test]
    procedure NilHandleEndsSharing;
    [Test]
    procedure HandleOfConnectedDatabaseIsLocked;
    [Test]
    procedure TransactionSeesUncommittedRows;
    [Test]
    procedure SharedTransactionCannotCommit;
    [Test]
    procedure RollbackOfSharedOnlyForgetsHandle;
    [Test]
    procedure NilHandleForgetsTransaction;
    [Test]
    procedure FreeingSharedTransactionKeepsOwner;
    [Test]
    procedure HandleOfActiveTransactionIsLocked;
  end;

implementation

uses
  System.SysUtils, System.Variants, FIB;

function TSharedHandleTests.TestAPI: TFIBClientAPI;
begin
  Result := apiLegacy;
end;

procedure TSharedHandleTests.Setup;
begin
  inherited;
  ExecSQL('CREATE TABLE ITEMS (ID INTEGER NOT NULL PRIMARY KEY, NAME VARCHAR(40))');
end;

procedure TSharedHandleTests.TearDown;
begin
  inherited;
end;

function TSharedHandleTests.Shared: TFIBDatabase;
begin
  Result := TFIBDatabase.Create(nil);
  try
    Result.DBName := Database.DBName;
    Result.LibraryName := Database.LibraryName;
    Result.SQLDialect := 3;
    Result.Handle := Database.Handle;
  except
    Result.Free;
    raise;
  end;
end;

function TSharedHandleTests.SharedTransaction: TFIBTransaction;
begin
  Result := TFIBTransaction.Create(nil);
  try
    Result.DefaultDatabase := Database;
    Result.Handle := Transaction.Handle;
  except
    Result.Free;
    raise;
  end;
end;

procedure TSharedHandleTests.Insert(Db: TFIBDatabase; Tr: TFIBTransaction; ID: Integer; const Name: string);
var
  Query: TFIBQuery;
begin
  Query := TFIBQuery.Create(nil);
  try
    Query.Database := Db;
    Query.Transaction := Tr;
    Query.SQL.Text := 'INSERT INTO ITEMS (ID, NAME) VALUES (:ID, :NAME)';
    Query.ParamByName('ID').AsInteger := ID;
    Query.ParamByName('NAME').AsString := Name;
    Query.ExecQuery;
  finally
    Query.Free;
  end;
end;

function TSharedHandleTests.CountThrough(Tr: TFIBTransaction): Integer;
begin
  Result := Database.QueryValue('SELECT COUNT(*) FROM ITEMS', 0, Tr);
end;

procedure TSharedHandleTests.DatabaseUsesSharedAttachment;
var
  Other: TFIBDatabase;
begin
  Other := Shared;
  try
    Assert.IsTrue(Other.Connected);
    Assert.IsTrue(Other.HandleIsShared);
    Assert.IsFalse(Database.HandleIsShared);
    Assert.AreEqual(Database.AttachmentID, Other.AttachmentID);
    Assert.AreEqual(Database.QueryValueAsStr('SELECT CURRENT_CONNECTION FROM RDB$DATABASE', 0),
      Other.QueryValueAsStr('SELECT CURRENT_CONNECTION FROM RDB$DATABASE', 0));
    Assert.AreEqual(Database.ServerMajorVersion, Other.ServerMajorVersion);
  finally
    Other.Free;
  end;
end;

// The shared component takes the character set from the server, it has no parameters
procedure TSharedHandleTests.TextThroughSharedAttachment;
var
  Other: TFIBDatabase;
  OtherTransaction: TFIBTransaction;
  Text: string;
begin
  Text := Char($0101) + Char($010D) + Char($0436);
  Other := Shared;
  OtherTransaction := TFIBTransaction.Create(nil);
  try
    OtherTransaction.DefaultDatabase := Other;
    OtherTransaction.StartTransaction;
    Insert(Other, OtherTransaction, 1, Text);
    OtherTransaction.Commit;
    Assert.AreEqual(Text, VarToStr(Database.QueryValue('SELECT NAME FROM ITEMS', 0)), 'written through shared');
    Assert.AreEqual(Text, VarToStr(Other.QueryValue('SELECT NAME FROM ITEMS', 0)), 'read through shared');
  finally
    OtherTransaction.Free;
    Other.Free;
  end;
end;

// No sharing here: the Variant of QueryValue, written and read by the owner
procedure TSharedHandleTests.QueryValueKeepsUnicodeText;
var
  Text: string;
begin
  Text := Char($0101) + Char($010D) + Char($0436);
  Transaction.StartTransaction;
  Insert(Database, Transaction, 1, Text);
  Assert.AreEqual(Text, VarToStr(Database.QueryValue('SELECT NAME FROM ITEMS', 0, Transaction)));
end;

// Characters which the system code page may not have
procedure TSharedHandleTests.QueryValueAsStrKeepsUnicodeText;
var
  Text: string;
begin
  Text := Char($0101) + Char($010D) + Char($0436);
  Transaction.StartTransaction;
  Insert(Database, Transaction, 1, Text);
  Transaction.Commit;
  Assert.AreEqual(Text, Database.QueryValueAsStr('SELECT NAME FROM ITEMS', 0));
end;

procedure TSharedHandleTests.ClosingSharedKeepsOwnerConnected;
var
  Other: TFIBDatabase;
begin
  Other := Shared;
  try
    Other.Close;
    Assert.IsFalse(Other.Connected);
    Assert.IsFalse(Other.HandleIsShared);
    Assert.AreEqual('0', Database.QueryValueAsStr('SELECT COUNT(*) FROM ITEMS', 0));
  finally
    Other.Free;
  end;
end;

procedure TSharedHandleTests.FreeingSharedKeepsOwnerConnected;
begin
  Shared.Free;
  Assert.IsTrue(Database.Connected);
  Assert.AreEqual('0', Database.QueryValueAsStr('SELECT COUNT(*) FROM ITEMS', 0));
end;

procedure TSharedHandleTests.NilHandleEndsSharing;
var
  Other: TFIBDatabase;
begin
  Other := Shared;
  try
    Other.Handle := nil;
    Assert.IsFalse(Other.Connected);
    Assert.IsFalse(Other.HandleIsShared);
    Assert.AreEqual('0', Database.QueryValueAsStr('SELECT COUNT(*) FROM ITEMS', 0));
  finally
    Other.Free;
  end;
end;

procedure TSharedHandleTests.HandleOfConnectedDatabaseIsLocked;
begin
  Assert.WillRaiseDescendant(
    procedure
    begin
      Database.Handle := nil;
    end, EFIBError);
  Assert.IsTrue(Database.Connected);
end;

procedure TSharedHandleTests.TransactionSeesUncommittedRows;
var
  Other: TFIBTransaction;
begin
  Transaction.StartTransaction;
  Insert(Database, Transaction, 1, 'one');
  Other := SharedTransaction;
  try
    Assert.IsTrue(Other.InTransaction);
    Assert.IsTrue(Other.HandleIsShared);
    Assert.AreEqual(1, CountThrough(Other));
    Insert(Database, Other, 2, 'two');
    Assert.AreEqual(2, CountThrough(Transaction));
  finally
    Other.Free;
  end;
end;

procedure TSharedHandleTests.SharedTransactionCannotCommit;
var
  Other: TFIBTransaction;
begin
  Transaction.StartTransaction;
  Other := SharedTransaction;
  try
    Assert.WillRaiseDescendant(
      procedure
      begin
        Other.Commit;
      end, EFIBError);
    Assert.IsTrue(Other.InTransaction);
    Assert.IsTrue(Transaction.InTransaction);
  finally
    Other.Free;
  end;
end;

procedure TSharedHandleTests.RollbackOfSharedOnlyForgetsHandle;
var
  Other: TFIBTransaction;
begin
  Transaction.StartTransaction;
  Insert(Database, Transaction, 1, 'one');
  Other := SharedTransaction;
  try
    Other.Rollback;
    Assert.IsFalse(Other.InTransaction);
    Assert.IsFalse(Other.HandleIsShared);
    Assert.AreEqual(1, CountThrough(Transaction));
    Transaction.Commit;
  finally
    Other.Free;
  end;
  Assert.AreEqual('1', Database.QueryValueAsStr('SELECT COUNT(*) FROM ITEMS', 0));
end;

procedure TSharedHandleTests.NilHandleForgetsTransaction;
var
  Other: TFIBTransaction;
begin
  Transaction.StartTransaction;
  Insert(Database, Transaction, 1, 'one');
  Other := SharedTransaction;
  try
    Other.Handle := nil;
    Assert.IsFalse(Other.InTransaction);
    Assert.AreEqual(1, CountThrough(Transaction));
  finally
    Other.Free;
  end;
end;

procedure TSharedHandleTests.FreeingSharedTransactionKeepsOwner;
begin
  Transaction.StartTransaction;
  Insert(Database, Transaction, 1, 'one');
  SharedTransaction.Free;
  Assert.IsTrue(Transaction.InTransaction);
  Assert.AreEqual(1, CountThrough(Transaction));
  Transaction.Commit;
end;

procedure TSharedHandleTests.HandleOfActiveTransactionIsLocked;
begin
  Transaction.StartTransaction;
  Assert.WillRaiseDescendant(
    procedure
    begin
      Transaction.Handle := nil;
    end, EFIBError);
  Assert.IsTrue(Transaction.InTransaction);
end;

initialization
  TDUnitX.RegisterTestFixture(TSharedHandleTests);

end.
