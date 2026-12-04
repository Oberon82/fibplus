unit Test.ScenarioThreads;

// Several threads, each with its own connection and transaction, working at the same time. The
// threads share what the library keeps for the whole process: the client library, the caches of
// queries and metadata, the SQL parser and the error handler

interface

uses
  System.SysUtils, System.Classes, System.SyncObjs, DUnitX.TestFramework, Test.Support, FIB,
  FIBDatabase, FIBQuery, FIBDataSet,
  FIBErrorHandler, FIBStoredProc, FIBProps;

type
  TThreadWork = reference to procedure(Index: Integer; Db: TFIBDatabase; Tr: TFIBTransaction);

  [TestFixture]
  TThreadScenarioTests = class(TDatabaseTestCase)
  private
    // Work in every thread at once, each with a new connection. Fails with the errors of the
    // threads, or when they do not end
    procedure RunThreads(const Work: TThreadWork);
    // a method of its own, so that every thread keeps its index
    function NewThread(Index: Integer; const Work: TThreadWork; Start: TEvent; Errors: TStrings;
      Lock: TCriticalSection): TThread;
    function Number(const SQL: string): Int64;
  public
    [Setup]
    procedure Setup; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    procedure ConnectAndDisconnectAtOnce;
    [Test]
    procedure HelpersOfTheDatabase;
    [Test]
    procedure PreparedInserts;
    [Test]
    procedure OneRowCountedByAll;
    [Test]
    procedure ErrorsKeepTheirOwnText;
    [Test]
    procedure ErrorHandlerKeepsLastErrorPerThread;
    [Test]
    procedure DataSetsWithGeneratedSQL;
    [Test]
    procedure StoredProcedures;
    [Test]
    procedure MacrosAndClausesOfEveryThread;
    [Test]
    procedure BlobsAndTexts;
    [Test]
    procedure CancelStopsOnlyItsConnection;
  end;

implementation

uses
  System.Variants, System.Diagnostics;

const
  Threads = 8;
  // generous, every test takes a few seconds
  TimeLimit = 120000;
  Tables = 8;

procedure Check(Condition: Boolean; const Text: string);
begin
  if not Condition then
    raise Exception.Create(Text);
end;

procedure TThreadScenarioTests.Setup;
begin
  inherited;
end;

procedure TThreadScenarioTests.TearDown;
begin
  inherited;
end;

function TThreadScenarioTests.Number(const SQL: string): Int64;
begin
  Result := Database.QueryValue(SQL, 0);
end;

function TThreadScenarioTests.NewThread(Index: Integer; const Work: TThreadWork; Start: TEvent;
  Errors: TStrings; Lock: TCriticalSection): TThread;
var
  ThreadWork: TThreadWork;
begin
  ThreadWork := Work;
  Result := TThread.CreateAnonymousThread(
    procedure
    var
      Db: TFIBDatabase;
      Tr: TFIBTransaction;
    begin
      try
        Db := NewConnection;
        try
          Tr := TFIBTransaction.Create(nil);
          try
            Tr.DefaultDatabase := Db;
            Db.DefaultTransaction := Tr;
            Start.WaitFor(TimeLimit);
            ThreadWork(Index, Db, Tr);
            if Tr.InTransaction then
              Tr.Commit;
          finally
            Tr.Free;
          end;
        finally
          Db.Free;
        end;
      except
        on E: Exception do
        begin
          Lock.Enter;
          try
            Errors.Add(Format('thread %d: %s: %s', [Index, E.ClassName, E.Message]));
          finally
            Lock.Leave;
          end;
        end;
      end;
    end);
  Result.FreeOnTerminate := False;
end;

procedure TThreadScenarioTests.RunThreads(const Work: TThreadWork);
var
  Errors: TStringList;
  Lock: TCriticalSection;
  Start: TEvent;
  List: array [0 .. Threads - 1] of TThread;
  Running: Boolean;
  Watch: TStopwatch;
  i: Integer;
begin
  Errors := TStringList.Create;
  Lock := TCriticalSection.Create;
  Start := TEvent.Create(nil, True, False, '');
  for i := 0 to Threads - 1 do
  begin
    List[i] := NewThread(i, Work, Start, Errors, Lock);
    List[i].Start;
  end;
  Start.SetEvent;
  Watch := TStopwatch.StartNew;
  repeat
    CheckSynchronize(10);
    Running := False;
    for i := 0 to Threads - 1 do
      Running := Running or not List[i].Finished;
  until not Running or (Watch.ElapsedMilliseconds > TimeLimit);
  // the objects of hanging threads are left, they are still in use
  Assert.IsFalse(Running, 'the threads did not end');
  for i := 0 to Threads - 1 do
    List[i].Free;
  try
    Assert.AreEqual('', Errors.Text);
  finally
    Start.Free;
    Lock.Free;
    Errors.Free;
  end;
end;

// every connection also makes and removes its place in the query cache of the process
procedure TThreadScenarioTests.ConnectAndDisconnectAtOnce;
begin
  RunThreads(
    procedure(Index: Integer; Db: TFIBDatabase; Tr: TFIBTransaction)
    var
      i: Integer;
      Other: TFIBDatabase;
    begin
      for i := 1 to 40 do
      begin
        Other := NewConnection;
        try
          Check(Other.QueryValue('SELECT ' + IntToStr(i) + ' FROM RDB$DATABASE', 0) = i, 'wrong value');
        finally
          Other.Free;
        end;
      end;
    end);
end;

procedure TThreadScenarioTests.HelpersOfTheDatabase;
const
  Loops = 300;
var
  Keys: array [0 .. Threads - 1, 1 .. Loops] of Int64;
  Seen: array [1 .. Threads * Loops] of Boolean;
  Key: Int64;
  i, j: Integer;
begin
  ExecSQL('CREATE SEQUENCE GEN_T');
  RunThreads(
    procedure(Index: Integer; Db: TFIBDatabase; Tr: TFIBTransaction)
    var
      i, N: Integer;
    begin
      for i := 1 to Loops do
      begin
        N := Index * 1000 + i;
        Check(Db.QueryValue('SELECT CAST(?V AS INTEGER) * 2 FROM RDB$DATABASE', 0, [N]) = N * 2,
          'QueryValue ' + IntToStr(N));
        Keys[Index, i] := Db.Gen_Id('GEN_T', 1);
      end;
    end);
  FillChar(Seen, SizeOf(Seen), 0);
  for i := 0 to Threads - 1 do
    for j := 1 to Loops do
    begin
      Key := Keys[i, j];
      Assert.IsTrue((Key >= 1) and (Key <= Threads * Loops), 'key out of range ' + IntToStr(Key));
      Assert.IsFalse(Seen[Key], 'key twice ' + IntToStr(Key));
      Seen[Key] := True;
    end;
end;

procedure TThreadScenarioTests.PreparedInserts;
const
  Rows = 1000;
begin
  ExecSQL('CREATE TABLE LOG (ID INTEGER NOT NULL PRIMARY KEY, THREAD INTEGER, NAME VARCHAR(60))');
  RunThreads(
    procedure(Index: Integer; Db: TFIBDatabase; Tr: TFIBTransaction)
    var
      Query: TFIBQuery;
      i: Integer;
    begin
      Query := TFIBQuery.Create(nil);
      try
        Query.Database := Db;
        Query.Transaction := Tr;
        Query.SQL.Text := 'INSERT INTO LOG (ID, THREAD, NAME) VALUES (:ID, :THREAD, :NAME)';
        Tr.StartTransaction;
        for i := 1 to Rows do
        begin
          Query.ParamByName('ID').AsInteger := Index * Rows + i;
          Query.ParamByName('THREAD').AsInteger := Index;
          Query.ParamByName('NAME').AsString := Format('thread %d row %d', [Index, i]);
          Query.ExecQuery;
          if i mod 100 = 0 then
            Tr.CommitRetaining;
        end;
        Tr.Commit;
      finally
        Query.Free;
      end;
    end);
  Assert.AreEqual(Int64(Threads * Rows), Number('SELECT COUNT(*) FROM LOG'));
  Assert.AreEqual(Int64(Threads * Rows), Number(Format('SELECT COUNT(*) FROM LOG WHERE THREAD = (ID - 1) / %d ' +
    'AND NAME = ''thread '' || THREAD || '' row '' || (ID - THREAD * %0:d)', [Rows])));
end;

procedure TThreadScenarioTests.OneRowCountedByAll;
const
  Loops = 50;
begin
  ExecSQL('CREATE TABLE COUNTERS (ID INTEGER NOT NULL PRIMARY KEY, N INTEGER NOT NULL)');
  ExecSQL('INSERT INTO COUNTERS VALUES (1, 0)');
  RunThreads(
    procedure(Index: Integer; Db: TFIBDatabase; Tr: TFIBTransaction)
    var
      Query: TFIBQuery;
      i, Tries: Integer;
      Done: Boolean;
    begin
      Query := TFIBQuery.Create(nil);
      try
        Query.Database := Db;
        Query.Transaction := Tr;
        Query.SQL.Text := 'UPDATE COUNTERS SET N = N + 1 WHERE ID = 1';
        Tr.TPBMode := tpbDefault;
        Tr.TRParams.Text := 'write' + sLineBreak + 'nowait' + sLineBreak + 'read_committed' + sLineBreak +
          'rec_version';
        for i := 1 to Loops do
        begin
          Tries := 0;
          repeat
            Done := False;
            Tr.StartTransaction;
            try
              Query.ExecQuery;
              Tr.Commit;
              Done := True;
            except
              on EFIBError do
              begin
                Tr.Rollback;
                Inc(Tries);
                Check(Tries < 10000, 'never got the row');
                Sleep(Random(3));
              end;
            end;
          until Done;
        end;
      finally
        Query.Free;
      end;
    end);
  Assert.AreEqual(Int64(Threads * Loops), Number('SELECT N FROM COUNTERS'));
end;

// three kinds of errors, each with something only this thread and step has
procedure TThreadScenarioTests.ErrorsKeepTheirOwnText;
begin
  ExecSQL('CREATE TABLE ITEMS (ID INTEGER NOT NULL, CONSTRAINT PK_ITEMS PRIMARY KEY (ID))');
  ExecSQL('CREATE EXCEPTION E_T ''x''');
  // one row for every thread
  ExecSQL(Format('INSERT INTO ITEMS WITH RECURSIVE T (N) AS (SELECT 0 FROM RDB$DATABASE ' +
    'UNION ALL SELECT N + 1 FROM T WHERE N < %d) SELECT 100 + N FROM T', [Threads - 1]));
  RunThreads(
    procedure(Index: Integer; Db: TFIBDatabase; Tr: TFIBTransaction)
    var
      Query: TFIBQuery;
      i, Code: Integer;
      SQL, Expected: string;
    begin
      Query := TFIBQuery.Create(nil);
      try
        Query.Database := Db;
        Query.Transaction := Tr;
        Tr.StartTransaction;
        for i := 1 to 150 do
        begin
          case i mod 3 of
            0:
              begin
                SQL := Format('INSERT INTO ITEMS VALUES (%d)', [100 + Index]);
                Expected := Format('= %d', [100 + Index]);
                Code := -803;
              end;
            1:
              begin
                Expected := Format('NOSUCH_T%d_%d', [Index, i]);
                SQL := 'SELECT * FROM ' + Expected;
                Code := -204;
              end;
          else
            Expected := Format('Thread %d step %d.', [Index, i]);
            SQL := 'EXECUTE BLOCK AS BEGIN EXCEPTION E_T ''' + Expected + '''; END';
            Code := -836;
          end;
          try
            Query.Close;
            Query.SQL.Text := SQL;
            Query.ExecQuery;
            Check(False, 'no error from ' + SQL);
          except
            on E: EFIBInterBaseError do
            begin
              Check(E.SQLCode = Code, Format('SQLCode %d instead of %d: %s', [E.SQLCode, Code, E.Message]));
              Check(Pos(Expected, E.Message) > 0, 'expected "' + Expected + '" in: ' + E.Message);
            end;
          end;
        end;
      finally
        Query.Free;
      end;
    end);
end;

procedure TThreadScenarioTests.ErrorHandlerKeepsLastErrorPerThread;
var
  Handler: TFIBErrorHandler;
begin
  ExecSQL('CREATE TABLE ITEMS (ID INTEGER NOT NULL, AMOUNT INTEGER,' +
    ' CONSTRAINT PK_ITEMS PRIMARY KEY (ID), CONSTRAINT CK_ITEMS CHECK (AMOUNT > 0))');
  ExecSQL('INSERT INTO ITEMS VALUES (1, 1)');
  Handler := TFIBErrorHandler.Create(nil);
  try
    Handler.Options := [oeException, oeUniqueViolation, oeCheck];
    RunThreads(
      procedure(Index: Integer; Db: TFIBDatabase; Tr: TFIBTransaction)
      var
        Query: TFIBQuery;
        i: Integer;
        Kind: TFIBErrorKind;
        Constraint: string;
      begin
        if Odd(Index) then
        begin
          Kind := keUniqueViolation;
          Constraint := 'PK_ITEMS';
        end
        else
        begin
          Kind := keCheck;
          Constraint := 'CK_ITEMS';
        end;
        Query := TFIBQuery.Create(nil);
        try
          Query.Database := Db;
          Query.Transaction := Tr;
          if Odd(Index) then
            Query.SQL.Text := 'INSERT INTO ITEMS VALUES (1, 1)'
          else
            Query.SQL.Text := 'INSERT INTO ITEMS VALUES (2, 0)';
          Tr.StartTransaction;
          for i := 1 to 100 do
          begin
            try
              Query.ExecQuery;
              Check(False, 'no error');
            except
              on EFIBInterBaseError do
              begin
                Sleep(Random(2));
                Check(Handler.LastError = Kind, 'LastError of another thread');
                Check(Handler.ConstraintName = Constraint, 'ConstraintName ' + Handler.ConstraintName);
              end;
            end;
          end;
        finally
          Query.Free;
        end;
      end);
  finally
    Handler.Free;
  end;
end;

// the threads ask for the primary keys of the same tables at the same time
procedure TThreadScenarioTests.DataSetsWithGeneratedSQL;
const
  Rows = 20;
var
  t: Integer;
begin
  for t := 0 to Tables - 1 do
    ExecSQL(Format('CREATE TABLE P%d (ID INTEGER NOT NULL PRIMARY KEY, OWNER INTEGER, NAME VARCHAR(40))', [t]));
  ExecSQL('CREATE SEQUENCE GEN_P');
  RunThreads(
    procedure(Index: Integer; Db: TFIBDatabase; Tr: TFIBTransaction)
    var
      Data: TFIBDataSet;
      t, i, Table: Integer;
    begin
      for t := 0 to Tables - 1 do
      begin
        Table := (Index + t) mod Tables;
        Data := TFIBDataSet.Create(nil);
        try
          Data.Database := Db;
          Data.Transaction := Tr;
          Data.UpdateTransaction := Tr;
          Data.SelectSQL.Text := Format('SELECT ID, OWNER, NAME FROM P%d WHERE OWNER = %d ORDER BY ID',
            [Table, Index]);
          Data.AutoUpdateOptions.UpdateTableName := 'P' + IntToStr(Table);
          Data.AutoUpdateOptions.AutoReWriteSqls := True;
          Data.AutoUpdateOptions.GeneratorName := 'GEN_P';
          Data.AutoUpdateOptions.WhenGetGenID := wgBeforePost;
          Tr.StartTransaction;
          Data.Open;
          for i := 1 to Rows do
          begin
            Data.Append;
            Data.FieldByName('OWNER').AsInteger := Index;
            Data.FieldByName('NAME').AsString := 'new';
            Data.Post;
          end;
          Check(Data.RecordCount = Rows, 'rows in the dataset');
          Data.First;
          for i := 1 to 5 do
          begin
            Data.Edit;
            Data.FieldByName('NAME').AsString := Format('edited by %d', [Index]);
            Data.Post;
            Data.Next;
          end;
          Data.Last;
          Data.Delete;
          Data.Close;
          Tr.Commit;
        finally
          Data.Free;
        end;
      end;
    end);
  for t := 0 to Tables - 1 do
  begin
    Assert.AreEqual(Int64(Threads * (Rows - 1)), Number(Format('SELECT COUNT(*) FROM P%d', [t])));
    Assert.AreEqual(Int64(Threads * 5),
      Number(Format('SELECT COUNT(*) FROM P%d WHERE NAME = ''edited by '' || OWNER', [t])));
  end;
end;

procedure TThreadScenarioTests.StoredProcedures;
var
  p: Integer;
begin
  // every second procedure has one more parameter
  for p := 0 to Tables - 1 do
    if Odd(p) then
      ExecSQL(Format('CREATE PROCEDURE PR%d (A INTEGER, B INTEGER) RETURNS (R INTEGER) AS ' +
        'BEGIN R = A + B + %0:d; END', [p]))
    else
      ExecSQL(Format('CREATE PROCEDURE PR%d (A INTEGER) RETURNS (R INTEGER) AS BEGIN R = A + %0:d; END', [p]));
  RunThreads(
    procedure(Index: Integer; Db: TFIBDatabase; Tr: TFIBTransaction)
    var
      Proc: TFIBStoredProc;
      i, p, Expected: Integer;
    begin
      Proc := TFIBStoredProc.Create(nil);
      try
        Proc.Database := Db;
        Proc.Transaction := Tr;
        Tr.StartTransaction;
        for i := 1 to 100 do
        begin
          p := (Index + i) mod Tables;
          Proc.StoredProcName := 'PR' + IntToStr(p);
          Proc.ParamByName('A').AsInteger := i * 10;
          Expected := i * 10 + p;
          if Odd(p) then
          begin
            Proc.ParamByName('B').AsInteger := Index * 1000;
            Inc(Expected, Index * 1000);
          end;
          Proc.ExecProc;
          Check(Proc.FN('R').AsInteger = Expected, Format('PR%d gave %d instead of %d',
            [p, Proc.FN('R').AsInteger, Expected]));
        end;
      finally
        Proc.Free;
      end;
    end);
end;

// every thread has its own text to parse, change and prepare
procedure TThreadScenarioTests.MacrosAndClausesOfEveryThread;
begin
  ExecSQL('CREATE TABLE NUMBERS (ID INTEGER NOT NULL PRIMARY KEY, GRP INTEGER)');
  ExecSQL('INSERT INTO NUMBERS (ID, GRP) WITH RECURSIVE T (N) AS (SELECT 1 FROM RDB$DATABASE ' +
    'UNION ALL SELECT N + 1 FROM T WHERE N < 800) SELECT N, MOD(N, 8) FROM T');
  RunThreads(
    procedure(Index: Integer; Db: TFIBDatabase; Tr: TFIBTransaction)
    var
      Data: TFIBDataSet;
      i, ID, Count, Expected, Limit: Integer;
    begin
      Tr.StartTransaction;
      for i := 1 to 60 do
      begin
        Data := TFIBDataSet.Create(nil);
        try
          Data.Database := Db;
          Data.Transaction := Tr;
          Data.SelectSQL.Text := Format('SELECT ID, GRP /* thread %d, %d */ FROM NUMBERS ' +
            'WHERE @@F%%1=0@ AND ID <= :LIMIT ORDER BY ID', [Index, i]);
          Data.OrderClause := 'ID DESC';
          Data.Conditions.AddCondition('Low', 'ID > ' + IntToStr(Index * 8), True);
          Data.Conditions.Apply;
          Data.Params.ByName['F'].AsString := 'GRP = ' + IntToStr(Index);
          Limit := 400 + i;
          Data.Params.ByName['LIMIT'].AsInteger := Limit;
          Data.Open;
          Count := 0;
          while not Data.Eof do
          begin
            Check(Data.FieldByName('GRP').AsInteger = Index, 'a row of another group');
            Check(Data.FieldByName('ID').AsInteger > Index * 8, 'a row below the condition');
            Check(Data.FieldByName('ID').AsInteger <= Limit, 'a row above the limit');
            Inc(Count);
            Data.Next;
          end;
          Expected := 0;
          for ID := Index * 8 + 1 to Limit do
            if ID mod 8 = Index then
              Inc(Expected);
          Check(Count = Expected, Format('%d rows instead of %d', [Count, Expected]));
        finally
          Data.Free;
        end;
      end;
    end);
end;

procedure TThreadScenarioTests.BlobsAndTexts;
begin
  ExecSQL('CREATE TABLE NOTES (ID INTEGER NOT NULL PRIMARY KEY, TITLE VARCHAR(40), BODY BLOB SUB_TYPE TEXT)');
  RunThreads(
    procedure(Index: Integer; Db: TFIBDatabase; Tr: TFIBTransaction)
    var
      Query: TFIBQuery;
      i, ID: Integer;
      Title, Body: string;
    begin
      Query := TFIBQuery.Create(nil);
      try
        Query.Database := Db;
        Query.Transaction := Tr;
        for i := 1 to 100 do
        begin
          ID := Index * 1000 + i;
          // Latvian letters, two bytes each in UTF-8
          Title := #$0101#$010D#$0113#$0123 + IntToStr(ID);
          Body := StringOfChar(Char($0161 + Index), 20000 + i * 50);
          Tr.StartTransaction;
          Query.Close;
          Query.SQL.Text := 'INSERT INTO NOTES VALUES (:ID, :TITLE, :BODY)';
          Query.ParamByName('ID').AsInteger := ID;
          Query.ParamByName('TITLE').AsString := Title;
          Query.ParamByName('BODY').AsString := Body;
          Query.ExecQuery;
          Query.Close;
          Query.SQL.Text := 'SELECT TITLE, BODY FROM NOTES WHERE ID = :ID';
          Query.ParamByName('ID').AsInteger := ID;
          Query.ExecQuery;
          Check(Query.FieldByName('TITLE').AsString = Title, 'title of ' + IntToStr(ID));
          Check(Query.FieldByName('BODY').AsString = Body, 'body of ' + IntToStr(ID));
          Query.Close;
          Tr.Commit;
        end;
      finally
        Query.Free;
      end;
    end);
  Assert.AreEqual(Int64(Threads * 100), Number('SELECT COUNT(*) FROM NOTES'));
end;

// thread 0 cancels the statement of thread 1 while the others work
procedure TThreadScenarioTests.CancelStopsOnlyItsConnection;
var
  Victim: TFIBDatabase;
  VictimDone, Cancelled: Boolean;
begin
  ExecSQL('CREATE PROCEDURE SPIN (N BIGINT) AS DECLARE I BIGINT = 0; BEGIN WHILE (I < N) DO I = I + 1; END');
  Victim := nil;
  VictimDone := False;
  Cancelled := False;
  RunThreads(
    procedure(Index: Integer; Db: TFIBDatabase; Tr: TFIBTransaction)
    var
      i: Integer;
    begin
      case Index of
        0:
          begin
            for i := 1 to 200 do
            begin
              Sleep(100);
              if VictimDone then
                Break;
              if Victim <> nil then
                Victim.RaiseCancelOperations;
            end;
          end;
        1:
          begin
            Db.EnableCancelOperations;
            Victim := Db;
            try
              try
                Db.Execute('EXECUTE PROCEDURE SPIN(300000000)');
              except
                on E: EFIBInterBaseError do
                  Cancelled := True;
              end;
            finally
              Victim := nil;
              VictimDone := True;
            end;
            // thread 0 may still be cancelling
            Sleep(300);
          end;
      else
        for i := 1 to 100 do
          Check(Db.QueryValue('SELECT ' + IntToStr(i) + ' FROM RDB$DATABASE', 0) = i, 'wrong value');
        Db.Execute('EXECUTE PROCEDURE SPIN(2000000)');
      end;
    end);
  Assert.IsTrue(Cancelled, 'the long statement was not cancelled');
end;

initialization
  TDUnitX.RegisterTestFixture(TThreadScenarioTests);

end.
