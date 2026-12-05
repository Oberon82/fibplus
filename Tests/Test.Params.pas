unit Test.Params;

// Database parameters (DBParams, ConnectParams) and transaction parameters (TRParams, TPBMode).
// What was sent is asked back from the server.

interface

uses
  System.Classes, DUnitX.TestFramework, FIBDatabase, FIBProps, Test.Support;

type
  [TestFixture]
  TDatabaseParamsTests = class(TDatabaseTestCase)
  private
    FSeenLogin: string;
    function Unopened: TFIBDatabase;
    function Context(Db: TFIBDatabase; const Name: string): string;
    function CharSetOf(Db: TFIBDatabase): string;
    procedure AssertOpenRaises(const Line: string);
    procedure ChangeCharSetBeforeConnect(Db: TFIBDatabase; LoginParams: TStrings; var DoConnect: Boolean);
    procedure RefuseConnect(Db: TFIBDatabase; LoginParams: TStrings; var DoConnect: Boolean);
  public
    [Setup]
    procedure Setup; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    procedure ConnectParamsAreLinesOfDBParams;
    [Test]
    procedure EmptyValueRemovesLine;
    [Test]
    procedure PrefixAndCaseOfNamesAreAccepted;
    [Test]
    procedure ParamLookupMatchesWholeName;
    [Test]
    procedure CharSetReachesServer;
    [Test]
    procedure RoleNameReachesServer;
    [Test]
    procedure SessionTimeZoneReachesServer;
    [Test]
    procedure DecFloatSettingsReachServer;
    [Test]
    procedure NoGarbageCollectReachesServer;
    [Test]
    procedure NoDbTriggersSkipsConnectTrigger;
    [Test]
    procedure ParallelWorkersAndWireCompressionAreStored;
    [Test]
    procedure LongConfigValueIsSent;
    [Test]
    procedure BlankLinesAreIgnored;
    [Test]
    procedure UnknownParamRaisesUntilRemoved;
    [Test]
    procedure UnsupportedParamRaises;
    [Test]
    procedure WrongDialectValueRaises;
    [Test]
    procedure ParamsAreLockedWhileConnected;
    [Test]
    procedure BeforeConnectCanChangeParams;
    [Test]
    procedure BeforeConnectCanRefuse;
    [Test]
    procedure CreateDatabaseUsesStatementParams;
  end;

  [TestFixture]
  TTransactionParamsTests = class(TDatabaseTestCase)
  private
    FTr: TFIBTransaction;
    FOther: TFIBTransaction;
    // One value of the MON$TRANSACTIONS row of Tr, read through Db in Tr
    function Monitored(Db: TFIBDatabase; Tr: TFIBTransaction; const Column: string): Integer;
    // Starts FTr with the lines, reads the column and commits
    function ServerValue(const Lines, Column: string): Integer;
    function PresetValue(Mode: TFIBTPBMode; const Column: string): Integer;
    procedure Run(Tr: TFIBTransaction; const SQL: string);
    procedure AssertStartRaises(const Lines: string);
    procedure AssertReserved(const Lines: string);
  public
    [Setup]
    procedure Setup; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    procedure PresetsWriteTheirLines;
    [Test]
    procedure PresetsReachServer;
    [Test]
    procedure IsolationLinesReachServer;
    [Test]
    procedure WaitLinesReachServer;
    [Test]
    procedure AccessAndUndoLinesReachServer;
    [Test]
    procedure PrefixCaseAndBlankLinesAreAccepted;
    [Test]
    procedure EmptyParamsTakeServerDefaults;
    [Test]
    procedure ChangedParamsAreUsedOnNextStart;
    [Test]
    procedure LockWriteReservesTable;
    [Test]
    procedure LockReadReservesTable;
    [Test]
    procedure UnknownParamRaisesUntilRemoved;
    [Test]
    procedure UnsupportedParamRaises;
    [Test]
    procedure ConflictingParamsAreRefusedByServer;
    [Test]
    procedure EachDatabaseCanHaveOwnParams;
  end;

implementation

uses
  System.SysUtils, System.IOUtils, FIB, FIBQuery, ibase;

const
  Role = 'PARAMS_ROLE';
  CRLF = #13#10;

{ TDatabaseParamsTests }

procedure TDatabaseParamsTests.Setup;
begin
  inherited;
end;

procedure TDatabaseParamsTests.TearDown;
begin
  inherited;
end;

// Same server, database and parameters, not connected yet
function TDatabaseParamsTests.Unopened: TFIBDatabase;
begin
  Result := TFIBDatabase.Create(nil);
  UseTestAPI(Result);
  Result.DBName := Database.DBName;
  Result.LibraryName := Database.LibraryName;
  Result.SQLDialect := 3;
  Result.DBParams.Assign(Database.DBParams);
end;

function TDatabaseParamsTests.Context(Db: TFIBDatabase; const Name: string): string;
begin
  Result := Db.QueryValueAsStr(Format('SELECT RDB$GET_CONTEXT(''SYSTEM'', ''%s'') FROM RDB$DATABASE', [Name]), 0);
end;

function TDatabaseParamsTests.CharSetOf(Db: TFIBDatabase): string;
begin
  Result := Trim(Db.QueryValueAsStr('SELECT C.RDB$CHARACTER_SET_NAME FROM MON$ATTACHMENTS A ' +
    'JOIN RDB$CHARACTER_SETS C ON C.RDB$CHARACTER_SET_ID = A.MON$CHARACTER_SET_ID ' +
    'WHERE A.MON$ATTACHMENT_ID = CURRENT_CONNECTION', 0));
end;

procedure TDatabaseParamsTests.AssertOpenRaises(const Line: string);
var
  Other: TFIBDatabase;
begin
  Other := Unopened;
  try
    Other.DBParams.Add(Line);
    Assert.WillRaiseDescendant(
      procedure
      begin
        Other.Open;
      end, EFIBError, Line);
    Assert.IsFalse(Other.Connected, Line);
  finally
    Other.Free;
  end;
end;

procedure TDatabaseParamsTests.ConnectParamsAreLinesOfDBParams;
var
  Other: TFIBDatabase;
begin
  Other := TFIBDatabase.Create(nil);
  try
    Other.ConnectParams.UserName := 'someone';
    Other.ConnectParams.Password := 'secret';
    Other.ConnectParams.RoleName := 'clerk';
    Other.ConnectParams.CharSet := 'utf8';
    Assert.AreEqual(4, Integer(Other.DBParams.Count));
    Assert.AreEqual('someone', Other.DBParamByDPB[isc_dpb_user_name]);
    Assert.AreEqual('secret', Other.DBParamByDPB[isc_dpb_password]);
    Assert.AreEqual('clerk', Other.DBParamByDPB[isc_dpb_sql_role_name]);
    // the character set name is stored in upper case
    Assert.AreEqual('UTF8', Other.DBParamByDPB[isc_dpb_lc_ctype]);

    Other.DBParams.Text := 'user_name=other' + CRLF + 'lc_ctype=WIN1257';
    Assert.AreEqual('other', Other.ConnectParams.UserName);
    Assert.AreEqual('WIN1257', Other.ConnectParams.CharSet);
    Assert.AreEqual('', Other.ConnectParams.Password);
  finally
    Other.Free;
  end;
end;

procedure TDatabaseParamsTests.EmptyValueRemovesLine;
var
  Other: TFIBDatabase;
begin
  Other := TFIBDatabase.Create(nil);
  try
    Other.ConnectParams.UserName := 'someone';
    Other.ConnectParams.RoleName := 'clerk';
    Other.ConnectParams.RoleName := '';
    Assert.AreEqual(1, Integer(Other.DBParams.Count));
    Assert.AreEqual('', Other.ConnectParams.RoleName);
  finally
    Other.Free;
  end;
end;

procedure TDatabaseParamsTests.PrefixAndCaseOfNamesAreAccepted;
var
  Other: TFIBDatabase;
begin
  Other := Unopened;
  try
    Other.DBParams.Clear;
    Other.DBParams.Add('isc_dpb_user_name=' + Database.ConnectParams.UserName);
    Other.DBParams.Add('PASSWORD=' + Database.ConnectParams.Password);
    Other.DBParams.Add('ISC_DPB_LC_CTYPE=WIN1257');
    Assert.AreEqual(Database.ConnectParams.UserName, Other.ConnectParams.UserName);
    Assert.AreEqual('WIN1257', Other.ConnectParams.CharSet);
    Other.Open;
    Assert.AreEqual('WIN1257', CharSetOf(Other));
  finally
    Other.Free;
  end;
end;

// A longer name which starts the same way is another parameter
procedure TDatabaseParamsTests.ParamLookupMatchesWholeName;
var
  Other: TFIBDatabase;
begin
  Other := TFIBDatabase.Create(nil);
  try
    Other.DBParams.Add('shutdown_delay=5');
    Assert.AreEqual('', Other.DBParamByDPB[isc_dpb_shutdown], 'reading shutdown');

    Other.DBParams.Text := 'password_enc=abc';
    Other.ConnectParams.Password := 'secret';
    Assert.AreEqual(2, Integer(Other.DBParams.Count), 'password_enc must stay');
    Assert.AreEqual('password_enc=abc', Other.DBParams[0]);
  finally
    Other.Free;
  end;
end;

procedure TDatabaseParamsTests.CharSetReachesServer;
var
  Other: TFIBDatabase;
begin
  Assert.AreEqual('UTF8', CharSetOf(Database));
  Other := Unopened;
  try
    Other.ConnectParams.CharSet := 'win1257';
    Other.Open;
    Assert.AreEqual('WIN1257', CharSetOf(Other));
    // changed parameters are sent by the next open
    Other.Close;
    Other.ConnectParams.CharSet := 'NONE';
    Other.Open;
    Assert.AreEqual('NONE', CharSetOf(Other));
  finally
    Other.Free;
  end;
end;

procedure TDatabaseParamsTests.RoleNameReachesServer;
var
  Other: TFIBDatabase;
begin
  ExecSQL('CREATE ROLE ' + Role);
  ExecSQL('GRANT ' + Role + ' TO USER ' + Database.ConnectParams.UserName);
  Other := Unopened;
  try
    Other.ConnectParams.RoleName := Role;
    Other.Open;
    Assert.AreEqual(Role, Trim(Other.QueryValueAsStr('SELECT CURRENT_ROLE FROM RDB$DATABASE', 0)));
  finally
    Other.Free;
  end;
end;

procedure TDatabaseParamsTests.SessionTimeZoneReachesServer;
var
  Other: TFIBDatabase;
begin
  Other := Unopened;
  try
    Other.DBParams.Add('session_time_zone=+03:00');
    Other.Open;
    Assert.AreEqual('+03:00', Context(Other, 'SESSION_TIMEZONE'));
  finally
    Other.Free;
  end;
end;

procedure TDatabaseParamsTests.DecFloatSettingsReachServer;
var
  Other: TFIBDatabase;
begin
  Other := Unopened;
  try
    Other.DBParams.Add('decfloat_round=CEILING');
    Other.DBParams.Add('decfloat_traps=Underflow');
    Other.Open;
    Assert.AreEqual('CEILING', Context(Other, 'DECFLOAT_ROUND').ToUpper);
    Assert.AreEqual('UNDERFLOW', Context(Other, 'DECFLOAT_TRAPS').ToUpper);
  finally
    Other.Free;
  end;
end;

procedure TDatabaseParamsTests.NoGarbageCollectReachesServer;
const
  SQL = 'SELECT MON$GARBAGE_COLLECTION FROM MON$ATTACHMENTS WHERE MON$ATTACHMENT_ID = CURRENT_CONNECTION';
var
  Other: TFIBDatabase;
begin
  Assert.AreEqual('1', Database.QueryValueAsStr(SQL, 0));
  Other := Unopened;
  try
    Other.DBParams.Add('no_garbage_collect');
    Other.Open;
    Assert.AreEqual('0', Other.QueryValueAsStr(SQL, 0));
  finally
    Other.Free;
  end;
end;

procedure TDatabaseParamsTests.NoDbTriggersSkipsConnectTrigger;
const
  SQL = 'SELECT COALESCE(RDB$GET_CONTEXT(''USER_SESSION'', ''SEEN''), ''0'') FROM RDB$DATABASE';
var
  Other: TFIBDatabase;
begin
  ExecSQL('CREATE TRIGGER ON_CONNECT ACTIVE ON CONNECT AS ' +
    'BEGIN RDB$SET_CONTEXT(''USER_SESSION'', ''SEEN'', ''1''); END');
  Other := Unopened;
  try
    Other.Open;
    Assert.AreEqual('1', Other.QueryValueAsStr(SQL, 0));
    Other.Close;
    Other.DBParams.Add('no_db_triggers');
    Other.Open;
    Assert.AreEqual('0', Other.QueryValueAsStr(SQL, 0));
  finally
    Other.Free;
  end;
end;

procedure TDatabaseParamsTests.ParallelWorkersAndWireCompressionAreStored;
var
  Other: TFIBDatabase;
begin
  Other := Unopened;
  try
    Other.ConnectParams.ParallelWorkers := 1;
    Other.ConnectParams.WireCompression := True;
    Assert.AreEqual(1, Other.ConnectParams.ParallelWorkers);
    Assert.IsTrue(Other.ConnectParams.WireCompression);
    Assert.AreEqual('true', Other.ConfigParam['WireCompression']);
    Other.Open;
    Assert.IsTrue(Other.Connected);
    Other.Close;

    Other.ConnectParams.ParallelWorkers := 0;
    Other.ConnectParams.WireCompression := False;
    Assert.AreEqual(Integer(Database.DBParams.Count), Integer(Other.DBParams.Count));
  finally
    Other.Free;
  end;
end;

// Values over 255 bytes need the second DPB version
procedure TDatabaseParamsTests.LongConfigValueIsSent;
var
  Other: TFIBDatabase;
begin
  Other := Unopened;
  try
    Other.ConfigParam['AuthClient'] := 'Srp256,' + StringOfChar(' ', 300) + 'Srp';
    Other.Open;
    Assert.AreEqual(Database.ConnectParams.UserName.ToUpper,
      Trim(Other.QueryValueAsStr('SELECT CURRENT_USER FROM RDB$DATABASE', 0)));
  finally
    Other.Free;
  end;
end;

procedure TDatabaseParamsTests.BlankLinesAreIgnored;
var
  Other: TFIBDatabase;
begin
  Other := Unopened;
  try
    Other.DBParams.Insert(0, '');
    Other.DBParams.Add('   ');
    Other.Open;
    Assert.IsTrue(Other.Connected);
  finally
    Other.Free;
  end;
end;

procedure TDatabaseParamsTests.UnknownParamRaisesUntilRemoved;
var
  Other: TFIBDatabase;
begin
  Other := Unopened;
  try
    Other.DBParams.Add('no_such_param=1');
    Assert.WillRaiseDescendant(
      procedure
      begin
        Other.Open;
      end, EFIBError);
    // the failed buffer is not kept
    Assert.WillRaiseDescendant(
      procedure
      begin
        Other.Open;
      end, EFIBError);
    Other.DBParams.Delete(Other.DBParams.Count - 1);
    Other.Open;
    Assert.IsTrue(Other.Connected);
  finally
    Other.Free;
  end;
end;

procedure TDatabaseParamsTests.UnsupportedParamRaises;
begin
  AssertOpenRaises('journal=x');
  AssertOpenRaises('wal_bufsize=1');
end;

procedure TDatabaseParamsTests.WrongDialectValueRaises;
begin
  AssertOpenRaises('sql_dialect=5');
  AssertOpenRaises('sql_dialect=abc');
end;

procedure TDatabaseParamsTests.ParamsAreLockedWhileConnected;
var
  Count: Integer;
begin
  Count := Integer(Database.DBParams.Count);
  Assert.WillRaiseDescendant(
    procedure
    begin
      Database.DBParams.Add('lc_messages=none');
    end, EFIBError);
  Assert.WillRaiseDescendant(
    procedure
    begin
      Database.ConnectParams.CharSet := 'NONE';
    end, EFIBError);
  Assert.AreEqual(Count, Integer(Database.DBParams.Count));
  Assert.AreEqual('UTF8', Database.ConnectParams.CharSet);
end;

procedure TDatabaseParamsTests.ChangeCharSetBeforeConnect(Db: TFIBDatabase; LoginParams: TStrings;
  var DoConnect: Boolean);
begin
  FSeenLogin := Db.ConnectParams.UserName;
  LoginParams.Values['lc_ctype'] := 'WIN1257';
end;

procedure TDatabaseParamsTests.RefuseConnect(Db: TFIBDatabase; LoginParams: TStrings; var DoConnect: Boolean);
begin
  DoConnect := False;
end;

procedure TDatabaseParamsTests.BeforeConnectCanChangeParams;
var
  Other: TFIBDatabase;
begin
  Other := Unopened;
  try
    Other.BeforeConnect := ChangeCharSetBeforeConnect;
    Other.Open;
    Assert.AreEqual(Database.ConnectParams.UserName, FSeenLogin);
    Assert.AreEqual('WIN1257', CharSetOf(Other));
  finally
    Other.Free;
  end;
end;

procedure TDatabaseParamsTests.BeforeConnectCanRefuse;
var
  Other: TFIBDatabase;
begin
  Other := Unopened;
  try
    Other.BeforeConnect := RefuseConnect;
    Other.Open;
    Assert.IsFalse(Other.Connected);
  finally
    Other.Free;
  end;
end;

procedure TDatabaseParamsTests.CreateDatabaseUsesStatementParams;
var
  Other: TFIBDatabase;
begin
  Other := Unopened;
  try
    // a second file next to the test database
    Other.DBName := Database.DBName + '.params.fdb';
    Other.DBParams.Text :=
      'USER ' + QuotedStr(Database.ConnectParams.UserName) + CRLF +
      'PASSWORD ' + QuotedStr(Database.ConnectParams.Password) + CRLF +
      'PAGE_SIZE 16384' + CRLF +
      'DEFAULT CHARACTER SET WIN1257';
    Other.CreateDatabase;
    // CreateDatabase takes statement text in DBParams, Open takes DPB items
    Other.Close;
    Other.DBParams.Assign(Database.DBParams);
    Other.Open;
    try
      Assert.AreEqual(16384, Integer(Other.PageSize));
      Assert.AreEqual('WIN1257',
        Trim(Other.QueryValueAsStr('SELECT RDB$CHARACTER_SET_NAME FROM RDB$DATABASE', 0)));
    finally
      Other.DropDatabase;
    end;
  finally
    Other.Free;
  end;
end;

{ TTransactionParamsTests }

procedure TTransactionParamsTests.Setup;
begin
  inherited;
  ExecSQL('CREATE TABLE ITEMS (ID INTEGER)');
  FTr := TFIBTransaction.Create(nil);
  FTr.DefaultDatabase := Database;
  FOther := TFIBTransaction.Create(nil);
  FOther.DefaultDatabase := Database;
end;

procedure TTransactionParamsTests.TearDown;
begin
  if (FTr <> nil) and FTr.Active then
    FTr.Rollback;
  if (FOther <> nil) and FOther.Active then
    FOther.Rollback;
  FreeAndNil(FTr);
  FreeAndNil(FOther);
  inherited;
end;

function TTransactionParamsTests.Monitored(Db: TFIBDatabase; Tr: TFIBTransaction; const Column: string): Integer;
var
  Query: TFIBQuery;
begin
  Query := TFIBQuery.Create(nil);
  try
    Query.Database := Db;
    Query.Transaction := Tr;
    Query.SQL.Text := Format('SELECT %s FROM MON$TRANSACTIONS WHERE MON$TRANSACTION_ID = CURRENT_TRANSACTION',
      [Column]);
    Query.ExecQuery;
    Result := Query.Fields[0].AsInteger;
    Query.Close;
  finally
    Query.Free;
  end;
end;

function TTransactionParamsTests.ServerValue(const Lines, Column: string): Integer;
begin
  FTr.TRParams.Text := Lines;
  FTr.StartTransaction;
  try
    Result := Monitored(Database, FTr, Column);
  finally
    FTr.Commit;
  end;
end;

function TTransactionParamsTests.PresetValue(Mode: TFIBTPBMode; const Column: string): Integer;
begin
  FTr.TPBMode := Mode;
  FTr.StartTransaction;
  try
    Result := Monitored(Database, FTr, Column);
  finally
    FTr.Commit;
  end;
end;

procedure TTransactionParamsTests.Run(Tr: TFIBTransaction; const SQL: string);
var
  Query: TFIBQuery;
begin
  Query := TFIBQuery.Create(nil);
  try
    Query.Database := Database;
    Query.Transaction := Tr;
    Query.SQL.Text := SQL;
    Query.ExecQuery;
    Query.Close;
  finally
    Query.Free;
  end;
end;

procedure TTransactionParamsTests.AssertStartRaises(const Lines: string);
begin
  FTr.TRParams.Text := Lines;
  Assert.WillRaiseDescendant(
    procedure
    begin
      FTr.StartTransaction;
    end, EFIBError, Lines);
  Assert.IsFalse(FTr.Active, Lines);
end;

procedure TTransactionParamsTests.PresetsWriteTheirLines;

  procedure Check(Mode: TFIBTPBMode; const Expected: string);
  begin
    FTr.TPBMode := Mode;
    Assert.AreEqual(Expected, string.Join(',', FTr.TRParams.ToStringArray));
  end;

begin
  Check(tpbRepeatableRead, 'write,isc_tpb_nowait,concurrency');
  Check(tpbReadCommitted, 'write,isc_tpb_nowait,read_committed,rec_version');
  Check(tpbReadConsistency, 'write,isc_tpb_nowait,read_committed,read_consistency');
  Check(tpbDefault, '');
end;

// MON$ISOLATION_MODE: 0 consistency, 1 concurrency, 2 and 3 read committed with and without record
// versions, 4 read consistency, which firebird.conf may force on read committed transactions
procedure TTransactionParamsTests.PresetsReachServer;
begin
  Assert.IsTrue(PresetValue(tpbReadCommitted, 'MON$ISOLATION_MODE') in [2, 4]);
  Assert.AreEqual(1, PresetValue(tpbRepeatableRead, 'MON$ISOLATION_MODE'));
  Assert.AreEqual(4, PresetValue(tpbReadConsistency, 'MON$ISOLATION_MODE'));
  Assert.AreEqual(0, PresetValue(tpbRepeatableRead, 'MON$LOCK_TIMEOUT'));
  Assert.AreEqual(0, PresetValue(tpbReadCommitted, 'MON$READ_ONLY'));
end;

procedure TTransactionParamsTests.IsolationLinesReachServer;
begin
  Assert.AreEqual(0, ServerValue('consistency', 'MON$ISOLATION_MODE'));
  Assert.AreEqual(1, ServerValue('concurrency', 'MON$ISOLATION_MODE'));
  Assert.IsTrue(ServerValue('read_committed' + CRLF + 'rec_version', 'MON$ISOLATION_MODE') in [2, 4]);
  Assert.IsTrue(ServerValue('read_committed' + CRLF + 'no_rec_version', 'MON$ISOLATION_MODE') in [3, 4]);
  Assert.AreEqual(4, ServerValue('read_committed' + CRLF + 'read_consistency', 'MON$ISOLATION_MODE'));
end;

procedure TTransactionParamsTests.WaitLinesReachServer;
begin
  Assert.AreEqual(-1, ServerValue('concurrency' + CRLF + 'wait', 'MON$LOCK_TIMEOUT'));
  Assert.AreEqual(0, ServerValue('concurrency' + CRLF + 'nowait', 'MON$LOCK_TIMEOUT'));
  Assert.AreEqual(7, ServerValue('concurrency' + CRLF + 'wait' + CRLF + 'lock_timeout=7', 'MON$LOCK_TIMEOUT'));
end;

procedure TTransactionParamsTests.AccessAndUndoLinesReachServer;
begin
  Assert.AreEqual(1, ServerValue('read' + CRLF + 'concurrency', 'MON$READ_ONLY'));
  Assert.AreEqual(0, ServerValue('write' + CRLF + 'concurrency', 'MON$READ_ONLY'));
  Assert.AreEqual(1, ServerValue('write' + CRLF + 'concurrency', 'MON$AUTO_UNDO'));
  Assert.AreEqual(0, ServerValue('write' + CRLF + 'concurrency' + CRLF + 'no_auto_undo', 'MON$AUTO_UNDO'));
end;

procedure TTransactionParamsTests.PrefixCaseAndBlankLinesAreAccepted;
begin
  Assert.AreEqual(1, ServerValue('ISC_TPB_READ' + CRLF + CRLF + '  isc_tpb_concurrency  ', 'MON$READ_ONLY'));
  Assert.AreEqual(1, ServerValue('Read' + CRLF + 'Concurrency', 'MON$ISOLATION_MODE'));
end;

procedure TTransactionParamsTests.EmptyParamsTakeServerDefaults;
begin
  Assert.AreEqual(1, ServerValue('', 'MON$ISOLATION_MODE'));
  Assert.AreEqual(-1, ServerValue('', 'MON$LOCK_TIMEOUT'));
  Assert.AreEqual(0, ServerValue('', 'MON$READ_ONLY'));
end;

procedure TTransactionParamsTests.ChangedParamsAreUsedOnNextStart;
begin
  Assert.AreEqual(1, ServerValue('concurrency', 'MON$ISOLATION_MODE'));
  Assert.AreEqual(0, ServerValue('consistency', 'MON$ISOLATION_MODE'));
  FTr.TRParams[0] := 'concurrency';
  FTr.StartTransaction;
  Assert.AreEqual(1, Monitored(Database, FTr, 'MON$ISOLATION_MODE'));
end;

// A protected reservation keeps other transactions from writing, even before the first change
procedure TTransactionParamsTests.AssertReserved(const Lines: string);
begin
  FOther.TRParams.Text := 'write' + CRLF + 'nowait' + CRLF + 'concurrency';
  FOther.StartTransaction;
  Run(FOther, 'INSERT INTO ITEMS (ID) VALUES (1)');
  FOther.Rollback;

  FTr.TRParams.Text := Lines;
  FTr.StartTransaction;
  FOther.StartTransaction;
  Assert.WillRaiseDescendant(
    procedure
    begin
      Run(FOther, 'INSERT INTO ITEMS (ID) VALUES (2)');
    end, EFIBError);
end;

procedure TTransactionParamsTests.LockWriteReservesTable;
begin
  AssertReserved('write' + CRLF + 'concurrency' + CRLF + 'nowait' + CRLF + 'lock_write=ITEMS' + CRLF + 'protected');
end;

procedure TTransactionParamsTests.LockReadReservesTable;
begin
  AssertReserved('write' + CRLF + 'concurrency' + CRLF + 'nowait' + CRLF + 'lock_read=ITEMS' + CRLF + 'protected');
end;

procedure TTransactionParamsTests.UnknownParamRaisesUntilRemoved;
begin
  AssertStartRaises('concurrency' + CRLF + 'no_such_param');
  // the failed buffer is not kept
  Assert.WillRaiseDescendant(
    procedure
    begin
      FTr.StartTransaction;
    end, EFIBError);
  FTr.TRParams.Delete(1);
  FTr.StartTransaction;
  Assert.IsTrue(FTr.Active);
end;

procedure TTransactionParamsTests.UnsupportedParamRaises;
begin
  AssertStartRaises('autocommit');
  AssertStartRaises('verb_time');
end;

procedure TTransactionParamsTests.ConflictingParamsAreRefusedByServer;
begin
  AssertStartRaises('concurrency' + CRLF + 'nowait' + CRLF + 'lock_timeout=5');
end;

procedure TTransactionParamsTests.EachDatabaseCanHaveOwnParams;
var
  Second: TFIBDatabase;
  Index: Integer;
begin
  Second := NewDatabase;
  try
    FTr.TRParams.Text := 'write' + CRLF + 'concurrency';
    Index := FTr.AddDatabase(Second, 'read' + CRLF + 'consistency');
    FTr.StartTransaction;
    Assert.AreEqual(1, Monitored(Database, FTr, 'MON$ISOLATION_MODE'));
    Assert.AreEqual(0, Monitored(Database, FTr, 'MON$READ_ONLY'));
    Assert.AreEqual(0, Monitored(Second, FTr, 'MON$ISOLATION_MODE'));
    Assert.AreEqual(1, Monitored(Second, FTr, 'MON$READ_ONLY'));
    FTr.Commit;
    FTr.RemoveDatabase(Index);
  finally
    if FTr.Active then
      FTr.Rollback;
    if Second.Connected then
      Second.DropDatabase;
    Second.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TDatabaseParamsTests);
  TDUnitX.RegisterTestFixture(TTransactionParamsTests);

end.
