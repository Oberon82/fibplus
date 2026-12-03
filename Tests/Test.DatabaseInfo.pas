unit Test.DatabaseInfo;

// Information about the connection, the server and the database. Most of it comes from
// isc_database_info, so it is compared with what SQL reports about the same thing

interface

uses
  DUnitX.TestFramework, Test.Support, FIBDatabase;

type
  [TestFixture]
  TDatabaseInfoTests = class(TDatabaseTestCase)
  private
    // First column of the first row, in the internal transaction
    function Number(const SQL: string): Int64;
    function Text(const SQL: string): string;
    // Inserts three rows, updates one, deletes one
    procedure ChangeRows;
  public
    [Setup]
    procedure Setup; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    procedure ServerVersionParts;
    [Test]
    procedure ServerKind;
    [Test]
    procedure DatabaseSettingsMatchMonitoringTables;
    [Test]
    procedure DatabaseFileAndConnectionKind;
    [Test]
    procedure CreationDateAndServerTime;
    [Test]
    procedure MemoryAndPageCounters;
    [Test]
    procedure AttachmentIDAndConnectionSerial;
    [Test]
    procedure InfoOfClosedConnection;
    [Test]
    procedure PingAndTestConnected;
    [Test]
    procedure TransactionLists;
    [Test]
    procedure AttachedObjects;
    [Test]
    procedure ServerTransactions;
    [Test]
    procedure UserNames;
    [Test]
    procedure OperationCountsPerTable;
    [Test]
    procedure ReadCountsPerTable;
    [Test]
    procedure TableNames;
    [Test]
    procedure FieldNames;
    [Test]
    procedure SystemContextVariable;
    [Test]
    procedure UserContextVariables;
    [Test]
    procedure CharacterSetAndCapabilities;
    [Test]
    procedure ClientLibraryInfo;
  end;

implementation

uses
  System.SysUtils, System.Classes, System.Variants, System.DateUtils, DUnitX.Exceptions, FIB, FIBQuery;

procedure TDatabaseInfoTests.Setup;
begin
  inherited;
  ExecSQL('CREATE TABLE ITEMS (ID INTEGER NOT NULL PRIMARY KEY, NAME VARCHAR(40),' +
    ' UPPER_NAME COMPUTED BY (UPPER(NAME)))');
end;

procedure TDatabaseInfoTests.TearDown;
begin
  inherited;
end;

function TDatabaseInfoTests.Number(const SQL: string): Int64;
begin
  Result := Database.QueryValue(SQL, 0);
end;

function TDatabaseInfoTests.Text(const SQL: string): string;
begin
  Result := Trim(VarToStr(Database.QueryValue(SQL, 0)));
end;

procedure TDatabaseInfoTests.ChangeRows;
begin
  ExecSQL('INSERT INTO ITEMS (ID) VALUES (1)');
  ExecSQL('INSERT INTO ITEMS (ID) VALUES (2)');
  ExecSQL('INSERT INTO ITEMS (ID) VALUES (3)');
  ExecSQL('UPDATE ITEMS SET NAME = ''x'' WHERE ID = 1');
  ExecSQL('DELETE FROM ITEMS WHERE ID = 3');
end;

procedure TDatabaseInfoTests.ServerVersionParts;
var
  Engine: string;
  Parts: TArray<string>;
begin
  Engine := Text('SELECT rdb$get_context(''SYSTEM'', ''ENGINE_VERSION'') FROM RDB$DATABASE');
  Parts := Engine.Split(['.']);
  Assert.AreEqual(StrToInt(Parts[0]), Integer(Database.ServerMajorVersion));
  Assert.AreEqual(StrToInt(Parts[1]), Integer(Database.ServerMinorVersion));
  Assert.AreEqual(StrToInt(Parts[2]), Integer(Database.ServerRelease));
  Assert.IsTrue(Database.ServerBuild > 0);
  Assert.Contains(Database.FBVersion, Engine);
  Assert.AreNotEqual('', Database.Version);
end;

procedure TDatabaseInfoTests.ServerKind;
begin
  Assert.IsTrue(Database.IsFirebirdConnect);
  Assert.IsTrue(Database.IsFB21OrMore);
  Assert.IsTrue(Database.BaseLevel > 0);
  Assert.IsTrue(Database.DBImplementationNo > 0);
  Assert.IsTrue(Database.DBImplementationClass > 0);
end;

procedure TDatabaseInfoTests.DatabaseSettingsMatchMonitoringTables;
begin
  Assert.AreEqual(Number('SELECT MON$PAGE_SIZE FROM MON$DATABASE'), Int64(Database.PageSize));
  Assert.AreEqual(Number('SELECT MON$ODS_MAJOR FROM MON$DATABASE'), Int64(Database.ODSMajorVersion));
  Assert.AreEqual(Number('SELECT MON$ODS_MINOR FROM MON$DATABASE'), Int64(Database.ODSMinorVersion));
  Assert.AreEqual(Number('SELECT MON$SQL_DIALECT FROM MON$DATABASE'), Int64(Database.DBSQLDialect));
  Assert.AreEqual(Number('SELECT MON$FORCED_WRITES FROM MON$DATABASE'), Int64(Database.ForcedWrites));
  Assert.AreEqual(Number('SELECT MON$SWEEP_INTERVAL FROM MON$DATABASE'), Int64(Database.SweepInterval));
  Assert.AreEqual(Number('SELECT MON$READ_ONLY FROM MON$DATABASE'), Int64(Database.ReadOnly));
  Assert.AreEqual(1 - Number('SELECT MON$RESERVE_SPACE FROM MON$DATABASE'), Int64(Database.NoReserve));
end;

procedure TDatabaseInfoTests.DatabaseFileAndConnectionKind;
var
  FileName: string;
begin
  // DBName is server:path
  FileName := ExtractFileName(Database.DBName);
  Assert.IsTrue(SameText(FileName, ExtractFileName(Database.DBFileName)), Database.DBFileName);
  Assert.AreNotEqual('', Database.DBSiteName);
  Assert.IsTrue(Database.IsRemoteConnect);
end;

procedure TDatabaseInfoTests.CreationDateAndServerTime;
begin
  // the server is expected to run in the time zone of this machine
  Assert.IsTrue(MinutesBetween(Now, Database.CreationDate) < 10);
  Assert.IsTrue(MinutesBetween(Now, Database.GetServerTime) < 10);
  Assert.IsTrue(Abs(Database.DifferenceTime) < 10 / MinsPerDay);
end;

procedure TDatabaseInfoTests.MemoryAndPageCounters;
var
  Current: Int64;
begin
  ChangeRows;
  Current := Database.CurrentMemory;
  Assert.IsTrue(Current > 0);
  Assert.IsTrue(Database.MaxMemory >= Current);
  Assert.IsTrue(Database.NumBuffers > 0);
  Assert.IsTrue(Database.Allocation > 0);
  Assert.IsTrue(Database.Fetches > 0);
  Assert.IsTrue(Database.Marks > 0);
  Assert.IsTrue(Database.Reads >= 0);
  Assert.IsTrue(Database.Writes > 0);
end;

procedure TDatabaseInfoTests.AttachmentIDAndConnectionSerial;
var
  Serial: Integer;
begin
  Assert.AreEqual(Number('SELECT CURRENT_CONNECTION FROM RDB$DATABASE'), Database.AttachmentID);
  Serial := Database.ConnectionSerial;
  Database.Close;
  Assert.AreEqual(Serial, Integer(Database.ConnectionSerial));
  Database.Open;
  Assert.IsTrue(Database.ConnectionSerial > Serial);
  Assert.AreEqual(Number('SELECT CURRENT_CONNECTION FROM RDB$DATABASE'), Database.AttachmentID);
end;

procedure TDatabaseInfoTests.InfoOfClosedConnection;
var
  Names: TStringList;
begin
  Database.Close;
  try
    Assert.AreEqual(Int64(0), Database.AttachmentID);
    Assert.IsFalse(Database.TestConnected);
    Assert.AreEqual(0, Integer(Database.PingAttachment));
    Names := TStringList.Create;
    try
      Assert.WillRaise(
        procedure
        begin
          Database.GetTableNames(Names, False);
        end, EFIBClientError);
    finally
      Names.Free;
    end;
  finally
    // TearDown drops the database through an open connection
    Database.Open;
  end;
end;

procedure TDatabaseInfoTests.PingAndTestConnected;
begin
  Assert.AreEqual(0, Integer(Database.PingAttachment));
  Assert.IsTrue(Database.TestConnected);
  Assert.IsFalse(Database.Busy);
end;

procedure TDatabaseInfoTests.TransactionLists;
var
  Before: Integer;
  Other: TFIBTransaction;
begin
  Before := Database.TransactionCount;
  Assert.AreEqual(0, Integer(Database.ActiveTransactionCount));
  Assert.IsNull(Database.FirstActiveTransaction);

  Other := TFIBTransaction.Create(nil);
  try
    Other.DefaultDatabase := Database;
    Assert.AreEqual(Before + 1, Integer(Database.TransactionCount));
    Other.StartTransaction;
    Assert.AreEqual(1, Integer(Database.ActiveTransactionCount));
    Assert.IsTrue(Database.FirstActiveTransaction = Other);
    Other.Commit;
  finally
    Other.Free;
  end;
  Assert.AreEqual(Before, Integer(Database.TransactionCount));
end;

procedure TDatabaseInfoTests.AttachedObjects;
var
  Before: Integer;
  Query: TFIBQuery;
begin
  Before := Database.FIBBaseCount;
  Query := TFIBQuery.Create(nil);
  try
    Query.Database := Database;
    Assert.AreEqual(Before + 1, Integer(Database.FIBBaseCount));
  finally
    Query.Free;
  end;
  Assert.AreEqual(Before, Integer(Database.FIBBaseCount));
end;

procedure TDatabaseInfoTests.ServerTransactions;
var
  ID: Integer;
begin
  Transaction.StartTransaction;
  ID := Transaction.TransactionID;
  Assert.IsTrue(Database.ServerActiveTransactions.IndexOf(IntToStr(ID)) >= 0);
  Assert.IsTrue(Database.OldestTransactionID > 0);
  Assert.IsTrue(Database.OldestActiveTransactionID > 0);
  Assert.IsTrue(Database.OldestActiveTransactionID <= ID);
  Transaction.Commit;
  Assert.AreEqual(-1, Integer(Database.ServerActiveTransactions.IndexOf(IntToStr(ID))));
end;

procedure TDatabaseInfoTests.UserNames;
var
  User: string;
begin
  User := Text('SELECT CURRENT_USER FROM RDB$DATABASE');
  Assert.IsTrue(Database.UserNames.IndexOf(User) >= 0);
end;

procedure TDatabaseInfoTests.OperationCountsPerTable;
var
  Step: string;
begin
  // the failing call is named in the message
  try
    Step := 'ChangeRows';
    ChangeRows;
    Step := 'InsertCount';
    Assert.IsTrue(Database.InsertCount.Count > 0, Step);
    Step := 'UpdateCount';
    Assert.IsTrue(Database.UpdateCount.Count > 0, Step);
    Step := 'DeleteCount';
    Assert.IsTrue(Database.DeleteCount.Count > 0, Step);
    Step := 'InsertsCount';
    Assert.AreEqual(3, Integer(Database.InsertsCount['ITEMS']), Step);
    Step := 'UpdatesCount';
    Assert.AreEqual(1, Integer(Database.UpdatesCount['ITEMS']), Step);
    Step := 'DeletesCount';
    Assert.AreEqual(1, Integer(Database.DeletesCount['ITEMS']), Step);
    Step := 'AllModifications';
    Assert.IsTrue(Database.AllModifications >= 5, Step);
  except
    on E: ETestFailure do
      raise;
    on E: Exception do
      Assert.Fail(Step + ': ' + E.ClassName + ': ' + E.Message);
  end;
end;

procedure TDatabaseInfoTests.ReadCountsPerTable;
begin
  ChangeRows;
  Number('SELECT COUNT(*) FROM ITEMS');
  Assert.IsTrue(Database.NonIndexedReadCount['ITEMS'] > 0);
  Number('SELECT ID FROM ITEMS WHERE ID = 2');
  Assert.IsTrue(Database.IndexedReadCount['ITEMS'] > 0);
  Assert.IsTrue(Database.ReadSeqCount.Count > 0);
  Assert.IsTrue(Database.ReadIdxCount.Count > 0);
end;

procedure TDatabaseInfoTests.TableNames;
var
  Names: TStringList;
begin
  ExecSQL('CREATE VIEW ITEMS_VIEW AS SELECT ID FROM ITEMS');
  Names := TStringList.Create;
  try
    Database.GetTableNames(Names, False);
    Assert.AreEqual('ITEMS', Trim(Names.CommaText));
    Database.GetTableNames(Names, True);
    Assert.IsTrue(Names.IndexOf('ITEMS') >= 0);
    Assert.IsTrue(Names.IndexOf('RDB$RELATIONS') >= 0);
    Assert.AreEqual(-1, Integer(Names.IndexOf('ITEMS_VIEW')));
  finally
    Names.Free;
  end;
end;

procedure TDatabaseInfoTests.FieldNames;
var
  Names: TStringList;
begin
  Names := TStringList.Create;
  try
    Database.GetFieldNames('ITEMS', Names);
    Assert.AreEqual('ID,NAME,UPPER_NAME', Names.CommaText);
    Database.GetFieldNames('ITEMS', Names, False);
    Assert.AreEqual('ID,NAME', Names.CommaText);
    Database.GetFieldNames('NO_SUCH', Names);
    Assert.AreEqual(0, Integer(Names.Count));
  finally
    Names.Free;
  end;
end;

procedure TDatabaseInfoTests.SystemContextVariable;
begin
  Assert.AreEqual(Text('SELECT CURRENT_USER FROM RDB$DATABASE'),
    VarToStr(Database.GetContextVariable(csSystem, 'CURRENT_USER')));
end;

procedure TDatabaseInfoTests.UserContextVariables;
begin
  Database.SetContextVariable(csSession, 'IN_SESSION', 's');
  Assert.AreEqual('s', VarToStr(Database.GetContextVariable(csSession, 'IN_SESSION')));

  Transaction.StartTransaction;
  Database.SetContextVariable(csTransaction, 'IN_TRANSACTION', 't', Transaction);
  Assert.AreEqual('t', VarToStr(Database.GetContextVariable(csTransaction, 'IN_TRANSACTION', Transaction)));
  Transaction.Commit;
  // gone with its transaction
  Assert.IsTrue(VarIsNull(Database.GetContextVariable(csTransaction, 'IN_TRANSACTION')));
end;

procedure TDatabaseInfoTests.CharacterSetAndCapabilities;
begin
  Assert.IsTrue(Database.IsUnicodeConnect);
  Assert.AreEqual(4, Integer(Database.UTF8CharSetID));
  Assert.AreEqual(4, Integer(Database.BytesInUnicodeChar(4)));
  Assert.IsFalse(Database.ReturnDeclaredFieldSize);
  Assert.AreEqual(4, Integer(Database.Capabilities.AttachmentCharSetID));
  Assert.AreEqual(65001, Integer(Database.Capabilities.CodePage));
  // Firebird 4 and later
  Assert.AreEqual(63, Integer(Database.Capabilities.MaxIdentifierLength));
  Assert.IsTrue(Database.Capabilities.ReadConsistency);
  Assert.IsTrue(Database.Capabilities.SessionTimeouts);
end;

procedure TDatabaseInfoTests.ClientLibraryInfo;
begin
  Assert.AreNotEqual('', Database.ClientVersion);
  Assert.IsTrue(Database.ClientLibrary <> nil);
  Assert.IsTrue(FileExists(Database.LibraryFilePath), Database.LibraryFilePath);
end;

initialization
  TDUnitX.RegisterTestFixture(TDatabaseInfoTests);

end.
