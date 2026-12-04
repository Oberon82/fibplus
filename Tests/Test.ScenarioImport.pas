unit Test.ScenarioImport;

// Importing many rows: a prepared INSERT with commits on the way, rows which are refused, batch
// files, and cached updates of a dataset, with and without EXECUTE BLOCK. Every value of row N
// follows from N, so that the server can check all of them

interface

uses
  DUnitX.TestFramework, Test.Support, FIBDatabase, FIBDataSet, FIBQuery, FIB, Data.DB;

type
  [TestFixture]
  TImportScenarioTests = class(TDatabaseTestCase)
  private
    FQuery: TFIBQuery;
    FData: TFIBDataSet;
    FWrite: TFIBTransaction;
    FIgnored: Integer;
    // what BatchOutput and BatchInput returned for the delimited file
    FWritten, FRead: Boolean;
    procedure PrepareInsert(const Table: string = 'IMPORT');
    procedure SetRow(N: Integer);
    procedure InsertRows(First, Last: Integer);
    // N rows in IMPORT, committed
    procedure FillImport(N: Integer);
    function Count(const Condition: string = '1 = 1'; const Table: string = 'IMPORT'): Integer;
    procedure AssertRows(N: Integer; const Table: string = 'IMPORT');
    procedure OpenDataSet(UseExecuteBlock: Boolean);
    procedure AppendRows(First, Last: Integer);
    // Database.ApplyUpdates in the write transaction, which commits
    procedure Save;
    procedure ExecuteBlockImport(DecimalSeparator: Char);
    procedure DelimitedRoundTrip(const AColumns, Condition: string);
    procedure DelimitedCopy(const AColumns, Source, Target: string);
    // a number or a boolean, then NULL, before the statement is prepared
    procedure SetNullAfterAValue(const Name: string);
    procedure IgnoreBatchError(E: EFIBError; var Action: TFIBBatchErrorAction);
  public
    [Setup]
    procedure Setup; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    procedure PreparedInsertOfManyRows;
    [Test]
    procedure NullsAndValuesAlternate;
    [Test]
    procedure NullAfterAnIntegerForABoolean;
    [Test]
    procedure NullAfterANumberForADate;
    [Test]
    procedure StringsOfEveryLength;
    [Test]
    procedure BlobOfEveryRow;
    [Test]
    procedure BlobParameterStaysForTheNextRows;
    [Test]
    procedure RefusedRowsAreSkipped;
    [Test]
    procedure BadBatchIsRolledBackToSavepoint;
    [Test]
    procedure RollbackKeepsRetainedBatches;
    [Test]
    procedure SecondImportUpdatesRows;
    [Test]
    procedure ReturningGivesEveryKey;

    [Test]
    procedure RawFileOfManyRows;
    [Test]
    procedure RawFileWithRefusedRows;
    [Test]
    procedure DelimitedFileOfManyRows;
    [Test]
    procedure DelimitedFileWithBoolean;
    [Test]
    procedure DelimitedFileReportsSuccess;
    [Test]
    procedure DelimitedFileKeepsDatesAndTimes;

    [Test]
    procedure CachedRowsOfADataSet;
    [Test]
    procedure ExecuteBlockWithDecimalPoint;
    [Test]
    procedure ExecuteBlockWithDecimalComma;
    [Test]
    procedure ExecuteBlockKeepsTexts;
    [Test]
    procedure FailedExecuteBlockSaveCanBeRepeated;
    [Test]
    procedure ExecuteBlockDeletesAreNotPendingAfterSave;
  end;

implementation

uses
  System.SysUtils, System.Variants, System.IOUtils, System.Diagnostics, FIBProps, FIBMiscellaneous;

const
  Columns = 'ID, NAME, QTY, PRICE, WEIGHT, BORN, CHANGED, ACTIVE';
  Values = ':ID, :NAME, :QTY, :PRICE, :WEIGHT, :BORN, :CHANGED, :ACTIVE';
  // what SetRow and AppendRows give
  RowIsRight = 'NAME = ''name '' || ID AND QTY = ID AND PRICE = ID + 0.25 AND WEIGHT = ID * 0.5 ' +
    'AND BORN = DATE ''1950-01-01'' + ID AND CHANGED = TIMESTAMP ''2000-01-01 12:00:00'' + ID ' +
    'AND ACTIVE IS NOT DISTINCT FROM (MOD(ID, 2) = 1)';
  // generous, an import of this size takes a few seconds
  TimeLimit = 60000;

function BornOf(N: Integer): TDateTime;
begin
  Result := EncodeDate(1950, 1, 1) + N;
end;

function ChangedOf(N: Integer): TDateTime;
begin
  Result := EncodeDate(2000, 1, 1) + N + 0.5;
end;

procedure TImportScenarioTests.Setup;
const
  Structure = ' (ID INTEGER NOT NULL PRIMARY KEY, NAME VARCHAR(40), QTY INTEGER, PRICE NUMERIC(18, 4), ' +
    'WEIGHT DOUBLE PRECISION, BORN DATE, CHANGED TIMESTAMP, ACTIVE BOOLEAN, NOTE BLOB SUB_TYPE TEXT)';
begin
  inherited;
  ExecSQL('CREATE TABLE IMPORT' + Structure);
  ExecSQL('CREATE TABLE IMPORT_COPY' + Structure);

  FQuery := TFIBQuery.Create(nil);
  FQuery.Database := Database;
  FQuery.Transaction := Transaction;

  FWrite := TFIBTransaction.Create(nil);
  FWrite.DefaultDatabase := Database;

  FData := TFIBDataSet.Create(nil);
  FData.Database := Database;
  FData.Transaction := Transaction;
  FData.UpdateTransaction := FWrite;
  FIgnored := 0;
end;

procedure TImportScenarioTests.TearDown;
begin
  FreeAndNil(FData);
  FreeAndNil(FQuery);
  if (FWrite <> nil) and FWrite.InTransaction then
    FWrite.Rollback;
  FreeAndNil(FWrite);
  inherited;
end;

procedure TImportScenarioTests.PrepareInsert(const Table: string);
begin
  FQuery.SQL.Text := 'INSERT INTO ' + Table + ' (' + Columns + ', NOTE) VALUES (' + Values + ', :NOTE)';
  if not Transaction.InTransaction then
    Transaction.StartTransaction;
  FQuery.Prepare;
end;

procedure TImportScenarioTests.SetRow(N: Integer);
begin
  FQuery.ParamByName('ID').AsInteger := N;
  FQuery.ParamByName('NAME').AsString := 'name ' + IntToStr(N);
  FQuery.ParamByName('QTY').AsInteger := N;
  FQuery.ParamByName('PRICE').AsCurrency := N + 0.25;
  FQuery.ParamByName('WEIGHT').AsDouble := N * 0.5;
  FQuery.ParamByName('BORN').AsDateTime := BornOf(N);
  FQuery.ParamByName('CHANGED').AsDateTime := ChangedOf(N);
  FQuery.ParamByName('ACTIVE').AsBoolean := Odd(N);
end;

procedure TImportScenarioTests.InsertRows(First, Last: Integer);
var
  N: Integer;
begin
  for N := First to Last do
  begin
    SetRow(N);
    FQuery.ExecQuery;
  end;
end;

procedure TImportScenarioTests.FillImport(N: Integer);
begin
  PrepareInsert;
  InsertRows(1, N);
  Transaction.Commit;
end;

function TImportScenarioTests.Count(const Condition, Table: string): Integer;
begin
  Result := Database.QueryValue('SELECT COUNT(*) FROM ' + Table + ' WHERE ' + Condition, 0);
end;

procedure TImportScenarioTests.AssertRows(N: Integer; const Table: string);
begin
  Assert.AreEqual(N, Count('1 = 1', Table), 'rows of ' + Table);
  Assert.AreEqual(N, Count(RowIsRight, Table), 'rows of ' + Table + ' with the right values');
end;

procedure TImportScenarioTests.PreparedInsertOfManyRows;
const
  Rows = 20000;
var
  N: Integer;
  Watch: TStopwatch;
begin
  Watch := TStopwatch.StartNew;
  PrepareInsert;
  for N := 1 to Rows do
  begin
    SetRow(N);
    FQuery.ExecQuery;
    if N mod 1000 = 0 then
    begin
      Transaction.CommitRetaining;
      Assert.IsTrue(FQuery.Prepared, 'prepared after commit retaining');
    end;
  end;
  Transaction.Commit;
  Assert.IsTrue(Watch.ElapsedMilliseconds < TimeLimit, Format('%d ms', [Watch.ElapsedMilliseconds]));
  AssertRows(Rows);
end;

procedure TImportScenarioTests.NullsAndValuesAlternate;
const
  Names: array [0 .. 6] of string = ('NAME', 'QTY', 'PRICE', 'WEIGHT', 'BORN', 'CHANGED', 'ACTIVE');
  Right: array [0 .. 6] of string = ('NAME = ''name '' || ID', 'QTY = ID', 'PRICE = ID + 0.25',
    'WEIGHT = ID * 0.5', 'BORN = DATE ''1950-01-01'' + ID', 'CHANGED = TIMESTAMP ''2000-01-01 12:00:00'' + ID',
    'ACTIVE IS NOT DISTINCT FROM (MOD(ID, 2) = 1)');
var
  N, i: Integer;
  Wrong: string;

  procedure Check(const What, Condition: string);
  begin
    if Count(Condition) > 0 then
      Wrong := Wrong + Format('%s: %d rows, first ID %s; ', [What, Count(Condition),
        VarToStr(Database.QueryValue('SELECT MIN(ID) FROM IMPORT WHERE ' + Condition, 0))]);
  end;

begin
  PrepareInsert;
  for N := 1 to 1000 do
  begin
    SetRow(N);
    if Odd(N) then
      for i := 1 to FQuery.Params.Count - 1 do
        FQuery.Params[i].IsNull := True;
    FQuery.ExecQuery;
  end;
  Transaction.Commit;
  Assert.AreEqual(1000, Count);
  Wrong := '';
  for i := Low(Names) to High(Names) do
  begin
    Check(Names[i] + ' not null in an odd row', 'MOD(ID, 2) = 1 AND ' + Names[i] + ' IS NOT NULL');
    Check(Names[i] + ' wrong in an even row', 'MOD(ID, 2) = 0 AND NOT COALESCE(' + Right[i] + ', FALSE)');
  end;
  Assert.AreEqual('', Wrong);
end;

procedure TImportScenarioTests.SetNullAfterAValue(const Name: string);
begin
  FQuery.SQL.Text := 'INSERT INTO IMPORT (ID, ' + Name + ') VALUES (:ID, :' + Name + ')';
  Transaction.StartTransaction;
  FQuery.ParamByName('ID').AsInteger := 1;
  FQuery.ParamByName(Name).AsInteger := 1;
  FQuery.ParamByName(Name).IsNull := True;
  FQuery.ExecQuery;
end;

procedure TImportScenarioTests.NullAfterAnIntegerForABoolean;
begin
  SetNullAfterAValue('ACTIVE');
  // the parameter takes values again
  FQuery.ParamByName('ID').AsInteger := 2;
  FQuery.ParamByName('ACTIVE').AsBoolean := True;
  FQuery.ExecQuery;
  Transaction.Commit;
  Assert.AreEqual(1, Count('ID = 1 AND ACTIVE IS NULL'), 'NULL');
  Assert.AreEqual(1, Count('ID = 2 AND ACTIVE IS TRUE'), 'the value after it');
end;

procedure TImportScenarioTests.NullAfterANumberForADate;
begin
  SetNullAfterAValue('BORN');
  Transaction.Commit;
  Assert.AreEqual(1, Count('ID = 1 AND BORN IS NULL'));
end;

// 0 to 40 characters, with letters which take two bytes in UTF-8
procedure TImportScenarioTests.StringsOfEveryLength;
var
  N: Integer;
  Letters: string;
begin
  Letters := #$0101#$010D#$0113#$0123#$012B#$0137#$013C#$0146#$0161#$016B;
  Letters := Letters + Letters + Letters + Letters;
  PrepareInsert;
  for N := 0 to 400 do
  begin
    SetRow(N);
    FQuery.ParamByName('NAME').AsString := Copy(Letters, 1, N mod 41);
    FQuery.ExecQuery;
  end;
  Transaction.Commit;
  Assert.AreEqual(401, Count('CHAR_LENGTH(NAME) = MOD(ID, 41)'));
  Assert.AreEqual(Letters, VarToStr(Database.QueryValue('SELECT NAME FROM IMPORT WHERE ID = 40', 0)));
end;

procedure TImportScenarioTests.BlobOfEveryRow;
var
  N: Integer;
begin
  PrepareInsert;
  for N := 1 to 2000 do
  begin
    SetRow(N);
    case N mod 4 of
      0: FQuery.ParamByName('NOTE').IsNull := True;
      1: FQuery.ParamByName('NOTE').AsString := '';
    else
      FQuery.ParamByName('NOTE').AsString := StringOfChar('x', N);
    end;
    FQuery.ExecQuery;
  end;
  Transaction.Commit;
  Assert.AreEqual(500, Count('NOTE IS NULL AND MOD(ID, 4) = 0'));
  Assert.AreEqual(500, Count('CHAR_LENGTH(NOTE) = 0 AND MOD(ID, 4) = 1'));
  Assert.AreEqual(1000, Count('CHAR_LENGTH(NOTE) = ID AND MOD(ID, 4) > 1'));
end;

// as any other parameter keeps its value
procedure TImportScenarioTests.BlobParameterStaysForTheNextRows;
begin
  PrepareInsert;
  FQuery.ParamByName('NOTE').AsString := 'the same for all';
  InsertRows(1, 5);
  Transaction.Commit;
  Assert.AreEqual(5, Count('NOTE = ''the same for all'''));
end;

procedure TImportScenarioTests.RefusedRowsAreSkipped;
var
  N, Refused: Integer;
begin
  ExecSQL('INSERT INTO IMPORT (ID) VALUES (500)');
  ExecSQL('INSERT INTO IMPORT (ID) VALUES (700)');
  PrepareInsert;
  Refused := 0;
  for N := 1 to 1000 do
  begin
    SetRow(N);
    try
      FQuery.ExecQuery;
    except
      on EFIBError do
        Inc(Refused);
    end;
  end;
  Transaction.Commit;
  Assert.AreEqual(2, Refused);
  Assert.AreEqual(1000, Count);
  Assert.AreEqual(998, Count(RowIsRight));
end;

procedure TImportScenarioTests.BadBatchIsRolledBackToSavepoint;
var
  Batch, N: Integer;
begin
  ExecSQL('INSERT INTO IMPORT (ID) VALUES (250)');
  PrepareInsert;
  for Batch := 0 to 4 do
  begin
    Transaction.SetSavePoint('BATCH');
    try
      for N := Batch * 100 + 1 to Batch * 100 + 100 do
      begin
        SetRow(N);
        FQuery.ExecQuery;
      end;
      Transaction.ReleaseSavePoint('BATCH');
    except
      on EFIBError do
        Transaction.RollBackToSavePoint('BATCH');
    end;
  end;
  Transaction.Commit;
  Assert.AreEqual(401, Count);
  Assert.AreEqual(1, Count('ID BETWEEN 201 AND 300'));
end;

procedure TImportScenarioTests.RollbackKeepsRetainedBatches;
begin
  PrepareInsert;
  InsertRows(1, 1000);
  Transaction.CommitRetaining;
  InsertRows(1001, 2000);
  Transaction.CommitRetaining;
  InsertRows(2001, 2500);
  Transaction.Rollback;
  AssertRows(2000);
end;

procedure TImportScenarioTests.SecondImportUpdatesRows;
var
  N: Integer;
begin
  FillImport(500);
  FQuery.SQL.Text := 'UPDATE OR INSERT INTO IMPORT (ID, QTY) VALUES (:ID, :QTY) MATCHING (ID)';
  Transaction.StartTransaction;
  for N := 251 to 750 do
  begin
    FQuery.ParamByName('ID').AsInteger := N;
    FQuery.ParamByName('QTY').AsInteger := N * 10;
    FQuery.ExecQuery;
  end;
  Transaction.Commit;
  Assert.AreEqual(750, Count);
  Assert.AreEqual(250, Count(RowIsRight));
  Assert.AreEqual(500, Count('QTY = ID * 10'));
end;

procedure TImportScenarioTests.ReturningGivesEveryKey;
var
  N: Integer;
  Sum: Int64;
begin
  ExecSQL('CREATE SEQUENCE GEN_IMPORT');
  FQuery.SQL.Text := 'INSERT INTO IMPORT (ID, QTY) VALUES (NEXT VALUE FOR GEN_IMPORT, :QTY) RETURNING ID';
  Transaction.StartTransaction;
  Sum := 0;
  for N := 1 to 1000 do
  begin
    FQuery.ParamByName('QTY').AsInteger := N;
    FQuery.ExecQuery;
    Inc(Sum, FQuery.FieldByName('ID').AsInteger);
  end;
  Transaction.Commit;
  Assert.AreEqual(VarToStr(Database.QueryValue('SELECT SUM(ID) FROM IMPORT', 0)), IntToStr(Sum));
  Assert.AreEqual(1000, Count);
end;

procedure TImportScenarioTests.RawFileOfManyRows;
var
  FileName: string;
begin
  FillImport(10000);
  ExecSQL('UPDATE IMPORT SET NOTE = NAME');
  FileName := TPath.GetTempFileName;
  try
    Transaction.StartTransaction;
    FQuery.SQL.Text := 'SELECT ' + Columns + ', NOTE FROM IMPORT';
    FQuery.BatchOutputRawFile(FileName);
    PrepareInsert('IMPORT_COPY');
    FQuery.BatchInputRawFile(FileName);
    Transaction.Commit;
  finally
    TFile.Delete(FileName);
  end;
  AssertRows(10000, 'IMPORT_COPY');
  Assert.AreEqual(10000, Count('NOTE = NAME', 'IMPORT_COPY'));
end;

procedure TImportScenarioTests.IgnoreBatchError(E: EFIBError; var Action: TFIBBatchErrorAction);
begin
  Inc(FIgnored);
  Action := beIgnore;
end;

procedure TImportScenarioTests.RawFileWithRefusedRows;
var
  FileName: string;
begin
  FillImport(100);
  ExecSQL('INSERT INTO IMPORT_COPY (ID) VALUES (10)');
  ExecSQL('INSERT INTO IMPORT_COPY (ID) VALUES (90)');
  FileName := TPath.GetTempFileName;
  try
    Transaction.StartTransaction;
    FQuery.SQL.Text := 'SELECT ' + Columns + ', NOTE FROM IMPORT';
    FQuery.BatchOutputRawFile(FileName);
    PrepareInsert('IMPORT_COPY');
    FQuery.OnBatchError := IgnoreBatchError;
    FQuery.BatchInputRawFile(FileName);
    Transaction.Commit;
  finally
    TFile.Delete(FileName);
  end;
  Assert.AreEqual(2, FIgnored);
  Assert.AreEqual(100, Count('1 = 1', 'IMPORT_COPY'));
  Assert.AreEqual(98, Count(RowIsRight, 'IMPORT_COPY'));
end;

// What BatchOutput writes, BatchInput reads. Row 7 has no values at all
procedure TImportScenarioTests.DelimitedRoundTrip(const AColumns, Condition: string);
begin
  FillImport(1000);
  ExecSQL('UPDATE IMPORT SET NAME = NULL, QTY = NULL, PRICE = NULL, WEIGHT = NULL, BORN = NULL, ' +
    'CHANGED = NULL, ACTIVE = NULL WHERE ID = 7');
  DelimitedCopy(AColumns, 'IMPORT', 'IMPORT_COPY');
  Assert.AreEqual(1000, Count('1 = 1', 'IMPORT_COPY'));
  Assert.AreEqual(999, Count(Condition, 'IMPORT_COPY'));
end;

procedure TImportScenarioTests.DelimitedCopy(const AColumns, Source, Target: string);
var
  FileName, Params: string;
  Output: TFIBOutputDelimitedFile;
  Input: TFIBInputDelimitedFile;
begin
  Params := ':' + StringReplace(AColumns, ', ', ', :', [rfReplaceAll]);
  FileName := TPath.GetTempFileName;
  try
    Transaction.StartTransaction;
    FQuery.SQL.Text := 'SELECT ' + AColumns + ' FROM ' + Source;
    Output := TFIBOutputDelimitedFile.Create;
    try
      Output.FileName := FileName;
      FWritten := FQuery.BatchOutput(Output);
    finally
      Output.Free;
    end;

    FQuery.SQL.Text := 'INSERT INTO ' + Target + ' (' + AColumns + ') VALUES (' + Params + ')';
    Input := TFIBInputDelimitedFile.Create;
    try
      Input.FileName := FileName;
      Input.ReadBlanksAsNull := True;
      FRead := FQuery.BatchInput(Input);
    finally
      Input.Free;
    end;
    Transaction.Commit;
  finally
    TFile.Delete(FileName);
  end;
end;

// Written with regional settings which put the day first, with years before 1899 and milliseconds
procedure TImportScenarioTests.DelimitedFileKeepsDatesAndTimes;
const
  Structure = ' (ID INTEGER, D DATE, T TIME, TS TIMESTAMP, TTZ TIME WITH TIME ZONE, ' +
    'TSTZ TIMESTAMP WITH TIME ZONE)';
  Names: array [0 .. 4] of string = ('D', 'T', 'TS', 'TTZ', 'TSTZ');
var
  Saved: TFormatSettings;
  i: Integer;
  Wrong: string;
begin
  ExecSQL('CREATE TABLE MOMENTS' + Structure);
  ExecSQL('CREATE TABLE MOMENTS_COPY' + Structure);
  ExecSQL('INSERT INTO MOMENTS VALUES (1, ''1850-06-05'', ''13:45:30.123'', ''1850-06-05 13:45:30.123'', ' +
    '''10:20:30.456 +02:00'', ''2024-03-05 10:20:30.456 Europe/Riga'')');
  ExecSQL('INSERT INTO MOMENTS (ID) VALUES (2)');
  Saved := FormatSettings;
  FormatSettings.ShortDateFormat := 'dd/MM/yyyy';
  FormatSettings.DateSeparator := '/';
  FormatSettings.TimeSeparator := '.';
  try
    DelimitedCopy('ID, D, T, TS, TTZ, TSTZ', 'MOMENTS', 'MOMENTS_COPY');
  finally
    FormatSettings := Saved;
  end;
  Wrong := '';
  for i := Low(Names) to High(Names) do
    if Database.QueryValue(Format('SELECT COUNT(*) FROM MOMENTS A JOIN MOMENTS_COPY B ON B.ID = A.ID ' +
      'WHERE A.%0:s IS NOT DISTINCT FROM B.%0:s', [Names[i]]), 0) <> 2 then
      Wrong := Wrong + Names[i] + ' ';
  Assert.AreEqual('', Wrong, 'columns which differ');
end;

procedure TImportScenarioTests.DelimitedFileOfManyRows;
begin
  DelimitedRoundTrip('ID, NAME, QTY, PRICE, WEIGHT, BORN, CHANGED',
    'NAME = ''name '' || ID AND QTY = ID AND PRICE = ID + 0.25 AND WEIGHT = ID * 0.5 ' +
    'AND BORN = DATE ''1950-01-01'' + ID AND CHANGED = TIMESTAMP ''2000-01-01 12:00:00'' + ID');
end;

procedure TImportScenarioTests.DelimitedFileWithBoolean;
begin
  DelimitedRoundTrip('ID, ACTIVE', 'ACTIVE IS NOT DISTINCT FROM (MOD(ID, 2) = 1)');
end;

procedure TImportScenarioTests.DelimitedFileReportsSuccess;
begin
  DelimitedRoundTrip('ID, QTY', 'QTY = ID');
  Assert.IsTrue(FWritten, 'BatchOutput');
  Assert.IsTrue(FRead, 'BatchInput');
end;

procedure TImportScenarioTests.OpenDataSet(UseExecuteBlock: Boolean);
begin
  FData.SelectSQL.Text := 'SELECT ' + Columns + ' FROM IMPORT ORDER BY ID';
  FData.InsertSQL.Text := 'INSERT INTO IMPORT (' + Columns + ') VALUES (' + Values + ')';
  FData.UpdateSQL.Text := 'UPDATE IMPORT SET NAME = :NAME, QTY = :QTY WHERE ID = :OLD_ID';
  FData.DeleteSQL.Text := 'DELETE FROM IMPORT WHERE ID = :OLD_ID';
  FData.AutoUpdateOptions.UpdateTableName := 'IMPORT';
  FData.AutoUpdateOptions.KeyFields := 'ID';
  FData.AutoUpdateOptions.UseExecuteBlock := UseExecuteBlock;
  FData.CachedUpdates := True;
  Transaction.TPBMode := tpbReadCommitted;
  Transaction.StartTransaction;
  FData.Open;
end;

procedure TImportScenarioTests.AppendRows(First, Last: Integer);
var
  N: Integer;
begin
  FData.DisableControls;
  try
    for N := First to Last do
    begin
      FData.Append;
      FData.FieldByName('ID').AsInteger := N;
      FData.FieldByName('NAME').AsString := 'name ' + IntToStr(N);
      FData.FieldByName('QTY').AsInteger := N;
      FData.FieldByName('PRICE').AsCurrency := N + 0.25;
      FData.FieldByName('WEIGHT').AsFloat := N * 0.5;
      FData.FieldByName('BORN').AsDateTime := BornOf(N);
      FData.FieldByName('CHANGED').AsDateTime := ChangedOf(N);
      FData.FieldByName('ACTIVE').AsBoolean := Odd(N);
      FData.Post;
    end;
  finally
    FData.EnableControls;
  end;
end;

procedure TImportScenarioTests.Save;
begin
  if not FWrite.InTransaction then
    FWrite.StartTransaction;
  Database.ApplyUpdates([FData]);
end;

procedure TImportScenarioTests.CachedRowsOfADataSet;
var
  Watch: TStopwatch;
begin
  Watch := TStopwatch.StartNew;
  OpenDataSet(False);
  AppendRows(1, 10000);
  Save;
  Assert.IsTrue(Watch.ElapsedMilliseconds < TimeLimit, Format('%d ms', [Watch.ElapsedMilliseconds]));
  Assert.IsFalse(FData.UpdatesPending);
  AssertRows(10000);
end;

// The values are written into the text of the statements, whatever the program shows numbers with
procedure TImportScenarioTests.ExecuteBlockImport(DecimalSeparator: Char);
var
  Saved: Char;
begin
  OpenDataSet(True);
  AppendRows(1, 1000);
  Saved := FormatSettings.DecimalSeparator;
  FormatSettings.DecimalSeparator := DecimalSeparator;
  try
    Save;
  finally
    FormatSettings.DecimalSeparator := Saved;
  end;
  Assert.IsFalse(FData.UpdatesPending);
  AssertRows(1000);
end;

procedure TImportScenarioTests.ExecuteBlockWithDecimalPoint;
begin
  ExecuteBlockImport('.');
end;

procedure TImportScenarioTests.ExecuteBlockWithDecimalComma;
begin
  ExecuteBlockImport(',');
end;

procedure TImportScenarioTests.ExecuteBlockKeepsTexts;
const
  Texts: array [1 .. 6] of string = ('O''Brien', 'a:b ?c', '-- not a comment', 'one;two END',
    #$0160#$0137#$016B#$0146#$0069, '');
var
  N: Integer;
begin
  OpenDataSet(True);
  for N := Low(Texts) to High(Texts) do
  begin
    FData.Append;
    FData.FieldByName('ID').AsInteger := N;
    FData.FieldByName('NAME').AsString := Texts[N];
    FData.Post;
  end;
  Save;
  for N := Low(Texts) to High(Texts) - 1 do
    Assert.AreEqual(Texts[N],
      VarToStr(Database.QueryValue('SELECT NAME FROM IMPORT WHERE ID = ' + IntToStr(N), 0)));
end;

// The row which fails is not in the first block
procedure TImportScenarioTests.FailedExecuteBlockSaveCanBeRepeated;
begin
  ExecSQL('INSERT INTO IMPORT (ID) VALUES (600)');
  OpenDataSet(True);
  AppendRows(1, 1000);
  Assert.WillRaiseDescendant(
    procedure
    begin
      Save;
    end, EFIBError);
  FWrite.Rollback;
  Assert.IsTrue(FData.UpdatesPending);
  Assert.AreEqual(1, Count, 'nothing of the failed save');

  // the row which was in the way is gone; not in the transaction of the dataset
  Database.Execute('DELETE FROM IMPORT');
  Save;
  Assert.AreEqual(1000, Count, 'rows saved by the second attempt');
end;

procedure TImportScenarioTests.ExecuteBlockDeletesAreNotPendingAfterSave;
begin
  FillImport(10);
  OpenDataSet(True);
  FData.FetchAll;
  FData.First;
  FData.Delete;
  FData.Delete;
  Save;
  Assert.AreEqual(8, Count);
  Assert.IsFalse(FData.UpdatesPending);
  Assert.AreEqual(0, Integer(FData.CountUpdatesPending));
end;

initialization
  TDUnitX.RegisterTestFixture(TImportScenarioTests);

end.
