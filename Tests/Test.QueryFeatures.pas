unit Test.QueryFeatures;

// TFIBQuery: options, prepare, ways to run, macros, conditions, batches and events

interface

uses
  System.SysUtils, Data.DB, DUnitX.TestFramework, Test.Support, FIB, FIBQuery;

type
  [TestFixture]
  TQueryFeatureTests = class(TDatabaseTestCase)
  private
    FQuery: TFIBQuery;
    FBeforeCount: Integer;
    FAfterCount: Integer;
    FFirstFetchCount: Integer;
    FErrorCount: Integer;
    FErrorAction: TDataAction;
    FBatchErrors: Integer;
    function NewQuery: TFIBQuery;
    function Value(const SQL: string): string;
    procedure CreateCopyTable;
    procedure BeforeExecute(Sender: TObject);
    procedure AfterExecute(Sender: TObject);
    procedure AfterFirstFetch(Sender: TObject);
    procedure ExecuteError(Sender: TFIBQuery; E: EFIBError; var Action: TDataAction);
    procedure StopAfterTwo(RecordNumber: Integer; var StopFetching: Boolean);
    procedure SkipSecond(BatchOperation: TFIBBatchOperation; RecNumber: Integer; var BatchAction: TFIBBatchAction);
    procedure IgnoreBatchError(E: EFIBError; var BatchErrorAction: TFIBBatchErrorAction);
  public
    [Setup]
    procedure Setup; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    procedure NeedsActiveTransaction;
    [Test]
    procedure StartTransactionOption;
    [Test]
    procedure AutoCommitAfterModify;
    [Test]
    procedure AutoCommitOnCursorClose;
    [Test]
    procedure TrimCharFieldsOption;
    [Test]
    procedure CharKeepsDeclaredLength;
    [Test]
    procedure NullParamInWhereBecomesIsNull;
    [Test]
    procedure NoForceIsNullOption;

    [Test]
    procedure PrepareGivesMetadata;
    [Test]
    procedure ChangingSQLUnprepares;
    [Test]
    procedure ExecWPByPosition;
    [Test]
    procedure ExecWPByName;
    [Test]
    procedure ExecWPSFromQuery;
    [Test]
    procedure ExecProcedureByName;
    [Test]
    procedure ExecProcSkipsOtherStatements;
    [Test]
    procedure SelectableProcedure;
    [Test]
    procedure ExecuteImmediateDDL;
    [Test]
    procedure AllRowsAffectedCounts;
    [Test]
    procedure FetchState;
    [Test]
    procedure NoFirstRecordOnExecute;
    [Test]
    procedure MissingNames;
    [Test]
    procedure PositionedUpdateByCursorName;
    [Test]
    procedure TextBlobHelpers;

    [Test]
    procedure MacroDefaultAndValue;
    [Test]
    procedure ParamsOfAMacroValue;
    [Test]
    procedure ParamTakesAnotherVariable;
    [Test]
    procedure RepeatedParamTakesAnotherVariable;
    [Test]
    procedure ConditionsApplyAndCancel;
    [Test]
    procedure WhereAndOrderClauses;

    [Test]
    procedure BatchToQueryWithMappings;
    [Test]
    procedure BatchRawFileRoundTrip;
    [Test]
    procedure OnBatchingSkipsRow;
    [Test]
    procedure OnBatchErrorIgnoresRow;

    [Test]
    procedure ExecuteEvents;
    [Test]
    procedure OnExecuteErrorFail;
    [Test]
    procedure OnExecuteErrorAbort;
    [Test]
    procedure OnSQLFetchStops;
  end;

implementation

uses
  System.Classes, System.IOUtils, System.Variants, FIBProps;

const
  CountItems = 'SELECT COUNT(*) FROM ITEMS';

procedure TQueryFeatureTests.Setup;
begin
  inherited;
  ExecSQL('CREATE TABLE ITEMS (ID INTEGER NOT NULL PRIMARY KEY, NAME VARCHAR(40), CODE CHAR(10))');
  ExecSQL('INSERT INTO ITEMS (ID, NAME, CODE) VALUES (1, ''a'', ''ab'')');
  ExecSQL('INSERT INTO ITEMS (ID, NAME) VALUES (2, ''b'')');
  ExecSQL('INSERT INTO ITEMS (ID) VALUES (3)');
  FQuery := NewQuery;
  Transaction.StartTransaction;
  FBeforeCount := 0;
  FAfterCount := 0;
  FFirstFetchCount := 0;
  FErrorCount := 0;
  FErrorAction := daFail;
  FBatchErrors := 0;
end;

procedure TQueryFeatureTests.TearDown;
begin
  FreeAndNil(FQuery);
  inherited;
end;

function TQueryFeatureTests.NewQuery: TFIBQuery;
begin
  Result := TFIBQuery.Create(nil);
  Result.Database := Database;
  Result.Transaction := Transaction;
end;

// The first column of the first row, read in the test transaction
function TQueryFeatureTests.Value(const SQL: string): string;
var
  Query: TFIBQuery;
begin
  if not Transaction.InTransaction then
    Transaction.StartTransaction;
  Query := NewQuery;
  try
    Query.SQL.Text := SQL;
    Query.ExecQuery;
    Result := Query.Fields[0].AsString;
  finally
    Query.Free;
  end;
end;

procedure TQueryFeatureTests.CreateCopyTable;
begin
  ExecSQL('CREATE TABLE COPIES (ID INTEGER NOT NULL PRIMARY KEY, TITLE VARCHAR(40))');
  Transaction.StartTransaction;
end;

procedure TQueryFeatureTests.NeedsActiveTransaction;
begin
  Transaction.Rollback;
  FQuery.SQL.Text := CountItems;
  Assert.WillRaiseAny(
    procedure
    begin
      FQuery.ExecQuery;
    end);
  Assert.IsFalse(Transaction.InTransaction);
end;

procedure TQueryFeatureTests.StartTransactionOption;
begin
  Transaction.Rollback;
  FQuery.Options := [qoStartTransaction];
  FQuery.SQL.Text := CountItems;
  FQuery.ExecQuery;
  Assert.IsTrue(Transaction.InTransaction);
  Assert.AreEqual(3, Integer(FQuery.Fields[0].AsInteger));
end;

procedure TQueryFeatureTests.AutoCommitAfterModify;
begin
  FQuery.Options := [qoAutoCommit];
  FQuery.SQL.Text := 'DELETE FROM ITEMS WHERE ID = 3';
  FQuery.ExecQuery;
  Assert.IsFalse(Transaction.InTransaction);
  Assert.AreEqual('2', Value(CountItems));
end;

procedure TQueryFeatureTests.AutoCommitOnCursorClose;
begin
  FQuery.Options := [qoAutoCommit];
  FQuery.SQL.Text := 'SELECT ID FROM ITEMS ORDER BY ID';
  FQuery.ExecQuery;
  Assert.IsTrue(Transaction.InTransaction, 'committed while the cursor is open');
  FQuery.Close;
  Assert.IsFalse(Transaction.InTransaction);
end;

procedure TQueryFeatureTests.TrimCharFieldsOption;
begin
  FQuery.SQL.Text := 'SELECT CODE FROM ITEMS WHERE ID = 1';
  FQuery.ExecQuery;
  Assert.IsTrue(Length(FQuery.Fields[0].AsString) > 2, 'blanks are trimmed without the option');
  Assert.AreEqual('ab', TrimRight(FQuery.Fields[0].AsString));
  FQuery.Close;
  FQuery.Options := [qoTrimCharFields];
  FQuery.ExecQuery;
  Assert.AreEqual('ab', FQuery.Fields[0].AsString);
end;

// CHAR(10) has 10 characters, whatever the number of bytes in the connection charset
procedure TQueryFeatureTests.CharKeepsDeclaredLength;
begin
  FQuery.SQL.Text := 'SELECT CODE FROM ITEMS WHERE ID = 1';
  FQuery.ExecQuery;
  Assert.AreEqual('ab        ', FQuery.Fields[0].AsString);
end;

procedure TQueryFeatureTests.NullParamInWhereBecomesIsNull;
begin
  FQuery.SQL.Text := 'SELECT COUNT(*) FROM ITEMS WHERE NAME = :N';
  FQuery.ParamByName('N').IsNull := True;
  FQuery.ExecQuery;
  Assert.AreEqual(1, Integer(FQuery.Fields[0].AsInteger));
  FQuery.Close;
  // back to a value, the statement is prepared again
  FQuery.ParamByName('N').AsString := 'a';
  FQuery.ExecQuery;
  Assert.AreEqual(1, Integer(FQuery.Fields[0].AsInteger));
  FQuery.Close;
  FQuery.SQL.Text := 'SELECT COUNT(*) FROM ITEMS WHERE NAME <> :N';
  FQuery.ParamByName('N').IsNull := True;
  FQuery.ExecQuery;
  Assert.AreEqual(2, Integer(FQuery.Fields[0].AsInteger));
end;

procedure TQueryFeatureTests.NoForceIsNullOption;
begin
  FQuery.Options := [qoNoForceIsNull];
  FQuery.SQL.Text := 'SELECT COUNT(*) FROM ITEMS WHERE NAME = :N';
  FQuery.ParamByName('N').IsNull := True;
  FQuery.ExecQuery;
  Assert.AreEqual(0, Integer(FQuery.Fields[0].AsInteger));
end;

procedure TQueryFeatureTests.PrepareGivesMetadata;
begin
  FQuery.SQL.Text := 'SELECT ID, NAME FROM ITEMS WHERE ID > :A AND ID < :B';
  Assert.IsFalse(FQuery.Prepared);
  Assert.AreEqual(2, Integer(FQuery.Params.Count));
  FQuery.Prepare;
  Assert.IsTrue(FQuery.Prepared);
  Assert.IsFalse(FQuery.Open);
  Assert.IsTrue(FQuery.SQLType = SQLSelect);
  Assert.AreEqual(2, Integer(FQuery.FieldCount));
  Assert.Contains(FQuery.Plan, 'ITEMS');
  Assert.AreEqual('ID', string(FQuery.Fields[0].Name));
  Assert.AreEqual('ITEMS', string(FQuery.Fields[1].RelationName));
  FQuery.FreeHandle;
  Assert.IsFalse(FQuery.Prepared);
end;

procedure TQueryFeatureTests.ChangingSQLUnprepares;
begin
  FQuery.SQL.Text := CountItems;
  FQuery.Prepare;
  FQuery.SQL.Text := 'SELECT ID FROM ITEMS';
  Assert.IsFalse(FQuery.Prepared);
end;

procedure TQueryFeatureTests.ExecWPByPosition;
begin
  FQuery.SQL.Text := 'INSERT INTO ITEMS (ID, NAME) VALUES (:ID, :NAME)';
  FQuery.ExecWP([4, 'd']);
  FQuery.ExecWP([5, Null]);
  Assert.AreEqual('d', Value('SELECT NAME FROM ITEMS WHERE ID = 4'));
  Assert.AreEqual('5', Value(CountItems));
  Assert.AreEqual('1', Value('SELECT COUNT(*) FROM ITEMS WHERE ID = 5 AND NAME IS NULL'));
end;

procedure TQueryFeatureTests.ExecWPByName;
begin
  FQuery.SQL.Text := 'INSERT INTO ITEMS (ID, NAME) VALUES (:ID, :NAME)';
  FQuery.ExecWP('NAME;ID', ['e', 6]);
  Assert.AreEqual('e', Value('SELECT NAME FROM ITEMS WHERE ID = 6'));
  Assert.WillRaiseAny(
    procedure
    begin
      FQuery.ExecWP('ID;NAME', [7]);
    end);
end;

procedure TQueryFeatureTests.ExecWPSFromQuery;
var
  Source: TFIBQuery;
begin
  CreateCopyTable;
  Source := NewQuery;
  try
    Source.SQL.Text := 'SELECT ID, NAME AS TITLE FROM ITEMS ORDER BY ID';
    Source.ExecQuery;
    FQuery.SQL.Text := 'INSERT INTO COPIES (ID, TITLE) VALUES (:ID, :TITLE)';
    FQuery.ExecWPS(Source);
    Assert.IsTrue(Source.Eof);
  finally
    Source.Free;
  end;
  Assert.AreEqual('3', Value('SELECT COUNT(*) FROM COPIES'));
  Assert.AreEqual('b', Value('SELECT TITLE FROM COPIES WHERE ID = 2'));
end;

procedure TQueryFeatureTests.ExecProcedureByName;
begin
  ExecSQL('CREATE PROCEDURE ADD_ITEM (A_ID INTEGER, A_NAME VARCHAR(40)) RETURNS (TOTAL INTEGER) AS ' +
    'BEGIN INSERT INTO ITEMS (ID, NAME) VALUES (:A_ID, :A_NAME); SELECT COUNT(*) FROM ITEMS INTO :TOTAL; END');
  Transaction.StartTransaction;
  FQuery.ExecProcedure('ADD_ITEM', [10, 'ten']);
  Assert.AreEqual(4, Integer(FQuery.FN('TOTAL').AsInteger));
  Assert.IsTrue(FQuery.ProcExecuted);
  Assert.AreEqual('ten', Value('SELECT NAME FROM ITEMS WHERE ID = 10'));
end;

procedure TQueryFeatureTests.ExecProcSkipsOtherStatements;
begin
  FQuery.SQL.Text := 'DELETE FROM ITEMS';
  Assert.IsFalse(FQuery.IsProc);
  FQuery.ExecProc;
  Assert.AreEqual('3', Value(CountItems));
end;

procedure TQueryFeatureTests.SelectableProcedure;
var
  Sum: Integer;
begin
  ExecSQL('CREATE PROCEDURE NUMBERS (UP_TO INTEGER) RETURNS (N INTEGER) AS ' +
    'BEGIN N = 1; WHILE (N <= UP_TO) DO BEGIN SUSPEND; N = N + 1; END END');
  Transaction.StartTransaction;
  FQuery.SQL.Text := 'SELECT N FROM NUMBERS(:UP_TO)';
  FQuery.ParamByName('UP_TO').AsInteger := 4;
  FQuery.ExecQuery;
  Sum := 0;
  while not FQuery.Eof do
  begin
    Inc(Sum, FQuery.Fields[0].AsInteger);
    FQuery.Next;
  end;
  Assert.AreEqual(10, Sum);
end;

procedure TQueryFeatureTests.ExecuteImmediateDDL;
begin
  FQuery.SQL.Text := 'CREATE TABLE EXTRA (ID INTEGER)';
  FQuery.ExecuteImmediate;
  Assert.IsFalse(FQuery.Prepared);
  Transaction.Commit;
  Assert.AreEqual('0', Value('SELECT COUNT(*) FROM EXTRA'));
end;

procedure TQueryFeatureTests.AllRowsAffectedCounts;
begin
  FQuery.SQL.Text := 'UPDATE ITEMS SET NAME = ''x'' WHERE ID < 3';
  FQuery.ExecQuery;
  Assert.AreEqual(2, FQuery.AllRowsAffected.Updates);
  Assert.AreEqual(0, FQuery.AllRowsAffected.Deletes);
  FQuery.SQL.Text := 'DELETE FROM ITEMS';
  FQuery.ExecQuery;
  Assert.AreEqual(3, FQuery.AllRowsAffected.Deletes);
  Assert.AreEqual(3, Integer(FQuery.RowsAffected));
  FQuery.SQL.Text := 'INSERT INTO ITEMS (ID) VALUES (1)';
  FQuery.ExecQuery;
  Assert.AreEqual(1, FQuery.AllRowsAffected.Inserts);
end;

procedure TQueryFeatureTests.FetchState;
begin
  FQuery.SQL.Text := 'SELECT ID FROM ITEMS ORDER BY ID';
  FQuery.ExecQuery;
  Assert.IsTrue(FQuery.Open);
  Assert.IsFalse(FQuery.Eof);
  Assert.AreEqual(1, Integer(FQuery.RecordCount));
  while not FQuery.Eof do
    FQuery.Next;
  Assert.AreEqual(3, Integer(FQuery.RecordCount));
  FQuery.Close;
  Assert.IsFalse(FQuery.Open);
  Assert.IsTrue(FQuery.Eof);
end;

procedure TQueryFeatureTests.NoFirstRecordOnExecute;
begin
  FQuery.GoToFirstRecordOnExecute := False;
  FQuery.SQL.Text := 'SELECT ID FROM ITEMS ORDER BY ID';
  FQuery.ExecQuery;
  Assert.AreEqual(0, Integer(FQuery.RecordCount));
  FQuery.Next;
  Assert.AreEqual(1, Integer(FQuery.Fields[0].AsInteger));
end;

procedure TQueryFeatureTests.MissingNames;
begin
  FQuery.SQL.Text := 'SELECT ID FROM ITEMS WHERE ID = :ID';
  FQuery.ParamByName('ID').AsInteger := 1;
  FQuery.ExecQuery;
  Assert.IsTrue(FQuery.FindField('NO_SUCH') = nil, 'FindField');
  Assert.IsTrue(FQuery.FindParam('NO_SUCH') = nil, 'FindParam');
  Assert.IsTrue(FQuery.FindField('id') <> nil, 'FindField by a lower case name');
  Assert.WillRaise(
    procedure
    begin
      FQuery.FieldByName('NO_SUCH');
    end, EFIBClientError);
  Assert.WillRaiseAny(
    procedure
    begin
      FQuery.ParamByName('NO_SUCH');
    end);
end;

procedure TQueryFeatureTests.PositionedUpdateByCursorName;
var
  Update: TFIBQuery;
begin
  FQuery.SQL.Text := 'SELECT ID, NAME FROM ITEMS WHERE ID = 2 FOR UPDATE';
  FQuery.CursorName := 'CUR_ITEMS';
  FQuery.ExecQuery;
  Update := NewQuery;
  try
    Update.SQL.Text := 'UPDATE ITEMS SET NAME = ''positioned'' WHERE CURRENT OF CUR_ITEMS';
    Update.ExecQuery;
  finally
    Update.Free;
  end;
  FQuery.Close;
  Assert.AreEqual('positioned', Value('SELECT NAME FROM ITEMS WHERE ID = 2'));
  Assert.AreEqual('a', Value('SELECT NAME FROM ITEMS WHERE ID = 1'));
end;

procedure TQueryFeatureTests.TextBlobHelpers;
var
  Lines: TStringList;
begin
  FQuery.SQL.Text := 'SELECT CAST(''first'' || ASCII_CHAR(13) || ASCII_CHAR(10) || ''second'' ' +
    'AS BLOB SUB_TYPE TEXT) AS M FROM RDB$DATABASE';
  FQuery.ExecQuery;
  Assert.AreEqual('first'#13#10'second', FQuery.BlobAsString('M'));
  Lines := TStringList.Create;
  try
    Assert.IsTrue(FQuery.BlobToStrings('M', Lines));
    Assert.AreEqual(2, Integer(Lines.Count));
    Assert.AreEqual('second', Lines[1]);
    Assert.IsFalse(FQuery.BlobToStrings('NO_SUCH', Lines));
  finally
    Lines.Free;
  end;
end;

procedure TQueryFeatureTests.MacroDefaultAndValue;
begin
  CreateCopyTable;
  FQuery.SQL.Text := 'SELECT COUNT(*) FROM @@TBL%ITEMS@ WHERE ID > :ID';
  Assert.AreEqual(2, Integer(FQuery.Params.Count), 'the macro is a member of Params');
  FQuery.ParamByName('ID').AsInteger := 0;
  FQuery.ExecQuery;
  Assert.AreEqual(3, Integer(FQuery.Fields[0].AsInteger));
  FQuery.Close;
  FQuery.ParamByName('TBL').AsString := 'COPIES';
  FQuery.ExecQuery;
  Assert.AreEqual(0, Integer(FQuery.Fields[0].AsInteger));
  Assert.Contains(FQuery.ReadySQLText, 'COPIES');
  FQuery.Close;
  FQuery.RestoreMacroDefaultValues;
  FQuery.ExecQuery;
  Assert.AreEqual(3, Integer(FQuery.Fields[0].AsInteger));
end;

procedure TQueryFeatureTests.ConditionsApplyAndCancel;
begin
  FQuery.SQL.Text := CountItems;
  FQuery.Conditions.AddCondition('Big', 'ID > 1', True);
  FQuery.Conditions.AddCondition('Named', 'NAME IS NOT NULL', False);
  FQuery.Conditions.Apply;
  FQuery.ExecQuery;
  Assert.AreEqual(2, Integer(FQuery.Fields[0].AsInteger));
  FQuery.Close;
  FQuery.Conditions.ByName('Named').Enabled := True;
  FQuery.Conditions.Apply;
  FQuery.ExecQuery;
  Assert.AreEqual(1, Integer(FQuery.Fields[0].AsInteger));
  FQuery.Close;
  FQuery.Conditions.CancelApply;
  FQuery.ExecQuery;
  Assert.AreEqual(3, Integer(FQuery.Fields[0].AsInteger));
end;

procedure TQueryFeatureTests.WhereAndOrderClauses;
begin
  FQuery.SQL.Text := 'SELECT ID FROM ITEMS WHERE ID > 0 ORDER BY ID';
  Assert.AreEqual('ID > 0', Trim(FQuery.MainWhereClause));
  FQuery.MainWhereClause := 'ID < 3';
  FQuery.OrderClause := 'ID DESC';
  FQuery.ExecQuery;
  Assert.AreEqual(2, Integer(FQuery.Fields[0].AsInteger));
  FQuery.Next;
  Assert.AreEqual(1, Integer(FQuery.Fields[0].AsInteger));
  FQuery.Next;
  Assert.IsTrue(FQuery.Eof);
end;

procedure TQueryFeatureTests.ParamsOfAMacroValue;
begin
  // the parameter of the macro comes before the one written in the text
  FQuery.SQL.Text := 'SELECT ID FROM ITEMS WHERE @@F%1=1@ AND ID > :LOW ORDER BY ID';
  FQuery.ParamByName('F').AsString := 'ID < :HIGH';
  FQuery.ParamByName('HIGH').AsInteger := 3;
  FQuery.ParamByName('LOW').AsInteger := 1;
  FQuery.ExecQuery;
  Assert.AreEqual(2, Integer(FQuery.Fields[0].AsInteger));
  FQuery.Next;
  Assert.IsTrue(FQuery.Eof);
end;

procedure TQueryFeatureTests.ParamTakesAnotherVariable;
var
  Target: TFIBQuery;
begin
  CreateCopyTable;
  Target := NewQuery;
  try
    Target.SQL.Text := 'INSERT INTO COPIES (ID, TITLE) VALUES (:ID, :TITLE)';
    Target.Prepare;
    FQuery.SQL.Text := 'SELECT ID, NAME FROM ITEMS ORDER BY ID';
    FQuery.ExecQuery;
    // the last row has a NULL name, after values
    while not FQuery.Eof do
    begin
      Target.ParamByName('ID').AsXSQLVAR := FQuery.FieldByName('ID').AsXSQLVAR;
      Target.ParamByName('TITLE').AsXSQLVAR := FQuery.FieldByName('NAME').AsXSQLVAR;
      Target.ExecQuery;
      FQuery.Next;
    end;
  finally
    Target.Free;
  end;
  Assert.AreEqual('3', Value('SELECT COUNT(*) FROM COPIES'));
  Assert.AreEqual('b', Value('SELECT TITLE FROM COPIES WHERE ID = 2'));
  Assert.AreEqual('1', Value('SELECT COUNT(*) FROM COPIES WHERE ID = 3 AND TITLE IS NULL'));
end;

procedure TQueryFeatureTests.RepeatedParamTakesAnotherVariable;
var
  Target: TFIBQuery;
begin
  Target := NewQuery;
  try
    Target.SQL.Text := 'SELECT COUNT(*) FROM ITEMS WHERE NAME = :N OR CODE = :N OR NAME = :N';
    Target.Prepare;
    FQuery.SQL.Text := 'SELECT NAME FROM ITEMS WHERE ID = 2';
    FQuery.ExecQuery;
    Target.ParamByName('N').AsXSQLVAR := FQuery.Fields[0].AsXSQLVAR;
    Target.ExecQuery;
    Assert.AreEqual(1, Integer(Target.Fields[0].AsInteger));
  finally
    Target.Free;
  end;
end;

procedure TQueryFeatureTests.BatchToQueryWithMappings;
var
  Target: TFIBQuery;
  Mappings: TStringList;
begin
  CreateCopyTable;
  Target := NewQuery;
  Mappings := TStringList.Create;
  try
    Mappings.Add('TITLE=NAME');
    FQuery.SQL.Text := 'SELECT ID, NAME FROM ITEMS ORDER BY ID';
    Target.SQL.Text := 'INSERT INTO COPIES (ID, TITLE) VALUES (:ID, :TITLE)';
    FQuery.BatchToQuery(Target, Mappings);
  finally
    Mappings.Free;
    Target.Free;
  end;
  Assert.AreEqual('3', Value('SELECT COUNT(*) FROM COPIES'));
  Assert.AreEqual('a', Value('SELECT TITLE FROM COPIES WHERE ID = 1'));
end;

procedure TQueryFeatureTests.BatchRawFileRoundTrip;
var
  FileName: string;
begin
  CreateCopyTable;
  FileName := TPath.GetTempFileName;
  try
    FQuery.SQL.Text := 'SELECT ID, NAME AS TITLE FROM ITEMS ORDER BY ID';
    FQuery.BatchOutputRawFile(FileName);
    FQuery.SQL.Text := 'INSERT INTO COPIES (ID, TITLE) VALUES (:ID, :TITLE)';
    FQuery.BatchInputRawFile(FileName);
  finally
    TFile.Delete(FileName);
  end;
  Assert.AreEqual('3', Value('SELECT COUNT(*) FROM COPIES'));
  Assert.AreEqual('b', Value('SELECT TITLE FROM COPIES WHERE ID = 2'));
  Assert.AreEqual('1', Value('SELECT COUNT(*) FROM COPIES WHERE TITLE IS NULL'));
end;

procedure TQueryFeatureTests.SkipSecond(BatchOperation: TFIBBatchOperation; RecNumber: Integer;
  var BatchAction: TFIBBatchAction);
begin
  if RecNumber = 2 then
    BatchAction := baSkip
  else
    BatchAction := baContinue;
end;

procedure TQueryFeatureTests.OnBatchingSkipsRow;
var
  Target: TFIBQuery;
begin
  CreateCopyTable;
  Target := NewQuery;
  try
    FQuery.SQL.Text := 'SELECT ID FROM ITEMS ORDER BY ID';
    Target.SQL.Text := 'INSERT INTO COPIES (ID) VALUES (:ID)';
    FQuery.OnBatching := SkipSecond;
    FQuery.BatchToQuery(Target, nil);
  finally
    Target.Free;
  end;
  Assert.AreEqual('2', Value('SELECT COUNT(*) FROM COPIES'));
  Assert.AreEqual('0', Value('SELECT COUNT(*) FROM COPIES WHERE ID = 2'));
end;

procedure TQueryFeatureTests.IgnoreBatchError(E: EFIBError; var BatchErrorAction: TFIBBatchErrorAction);
begin
  Inc(FBatchErrors);
  BatchErrorAction := beIgnore;
end;

procedure TQueryFeatureTests.OnBatchErrorIgnoresRow;
var
  Target: TFIBQuery;
begin
  CreateCopyTable;
  // the second row of the source is a duplicate key in the target
  ExecSQL('INSERT INTO COPIES (ID) VALUES (2)');
  Transaction.StartTransaction;
  Target := NewQuery;
  try
    FQuery.SQL.Text := 'SELECT ID FROM ITEMS ORDER BY ID';
    Target.SQL.Text := 'INSERT INTO COPIES (ID) VALUES (:ID)';
    FQuery.OnBatchError := IgnoreBatchError;
    FQuery.BatchToQuery(Target, nil);
  finally
    Target.Free;
  end;
  Assert.AreEqual(1, FBatchErrors);
  Assert.AreEqual('3', Value('SELECT COUNT(*) FROM COPIES'));
end;

procedure TQueryFeatureTests.BeforeExecute(Sender: TObject);
begin
  Inc(FBeforeCount);
end;

procedure TQueryFeatureTests.AfterExecute(Sender: TObject);
begin
  Inc(FAfterCount);
end;

procedure TQueryFeatureTests.AfterFirstFetch(Sender: TObject);
begin
  Inc(FFirstFetchCount);
end;

procedure TQueryFeatureTests.ExecuteEvents;
begin
  FQuery.BeforeExecute := BeforeExecute;
  FQuery.AfterExecute := AfterExecute;
  FQuery.AfterFirstFetch := AfterFirstFetch;
  FQuery.SQL.Text := 'SELECT ID FROM ITEMS';
  FQuery.ExecQuery;
  while not FQuery.Eof do
    FQuery.Next;
  Assert.AreEqual(1, FBeforeCount);
  Assert.AreEqual(1, FAfterCount);
  Assert.AreEqual(1, FFirstFetchCount);
end;

procedure TQueryFeatureTests.ExecuteError(Sender: TFIBQuery; E: EFIBError; var Action: TDataAction);
begin
  Inc(FErrorCount);
  Action := FErrorAction;
end;

procedure TQueryFeatureTests.OnExecuteErrorFail;
begin
  FQuery.OnExecuteError := ExecuteError;
  FQuery.SQL.Text := 'INSERT INTO ITEMS (ID) VALUES (1)';
  Assert.WillRaise(
    procedure
    begin
      FQuery.ExecQuery;
    end, EFIBInterBaseError);
  Assert.AreEqual(1, FErrorCount);
end;

procedure TQueryFeatureTests.OnExecuteErrorAbort;
begin
  FErrorAction := daAbort;
  FQuery.OnExecuteError := ExecuteError;
  FQuery.SQL.Text := 'INSERT INTO ITEMS (ID) VALUES (1)';
  Assert.WillRaise(
    procedure
    begin
      FQuery.ExecQuery;
    end, EAbort);
  Assert.AreEqual(1, FErrorCount);
end;

procedure TQueryFeatureTests.StopAfterTwo(RecordNumber: Integer; var StopFetching: Boolean);
begin
  StopFetching := RecordNumber >= 2;
end;

procedure TQueryFeatureTests.OnSQLFetchStops;
var
  Rows: Integer;
begin
  FQuery.OnSQLFetch := StopAfterTwo;
  FQuery.SQL.Text := 'SELECT ID FROM ITEMS ORDER BY ID';
  FQuery.ExecQuery;
  Rows := 0;
  while not FQuery.Eof do
  begin
    Inc(Rows);
    FQuery.Next;
  end;
  Assert.AreEqual(2, Rows);
end;

initialization
  TDUnitX.RegisterTestFixture(TQueryFeatureTests);

end.
