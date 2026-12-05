unit Test.ScenarioLatvian;

// Latvian letters wherever a text passes through the library: parameters, fields, BLOBs, SQL
// text, names of tables and columns, error messages, search, filter and sort on the client and
// batch files. Run with every combination of UTF8 and WIN1257 for the columns and for the
// connection. The Windows code page of the test machine need not have these letters

interface

uses
  System.SysUtils, DUnitX.TestFramework, Test.Support, FIB, FIBDatabase, FIBQuery, FIBDataSet,
  FIBStoredProc, Data.DB;

type
  TLatvianScenarioTests = class(TDatabaseTestCase)
  private
    // the connection of the tests; Database, in UTF8, creates the objects and checks
    FConn: TFIBDatabase;
    FTr, FWrite: TFIBTransaction;
    FQuery: TFIBQuery;
    FData: TFIBDataSet;
    procedure FillPeople;
    procedure Run(const SQL: string);
    // a value as the checking connection reads it
    function Stored(const SQL: string): string;
    procedure OpenPeople;
    // the NAME of every visible row, joined with commas
    function VisibleNames: string;
    // the message of the error which Run raises, empty without one
    function ErrorOf(const SQL: string): string;
  protected
    function ColumnCharSet: string; virtual; abstract;
    function ConnectionCharSet: string; virtual; abstract;
  public
    [Setup]
    procedure Setup; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    procedure ParametersAndFields;
    [Test]
    procedure LiteralsInTheStatement;
    [Test]
    procedure CommentBeforeTheParameters;
    [Test]
    procedure TextBlobs;
    [Test]
    procedure QueryHelpers;
    [Test]
    procedure DataSetPostsAndRefreshes;
    [Test]
    procedure CachedUpdatesWithExecuteBlock;
    [Test]
    procedure LocateAndLookup;
    [Test]
    procedure LocateIgnoringCase;
    [Test]
    procedure FilterOnTheClient;
    [Test]
    procedure SortOnTheClient;
    [Test]
    procedure SaveAndLoadTheCache;
    [Test]
    procedure MacrosAndConditions;
    [Test]
    procedure NamesOfTablesAndColumns;
    [Test]
    procedure StoredProcedure;
    [Test]
    procedure ErrorMessages;
    [Test]
    procedure LetterOutsideTheCharSet;
    [Test]
    procedure RawBatchFile;
    [Test]
    procedure DelimitedBatchFile;
  end;

  [TestFixture]
  TLatvianUtf8Tests = class(TLatvianScenarioTests)
  protected
    function ColumnCharSet: string; override;
    function ConnectionCharSet: string; override;
  end;

  [TestFixture]
  TLatvianWin1257Tests = class(TLatvianScenarioTests)
  protected
    function ColumnCharSet: string; override;
    function ConnectionCharSet: string; override;
  end;

  [TestFixture]
  TLatvianWin1257ColumnsUtf8ConnectionTests = class(TLatvianScenarioTests)
  protected
    function ColumnCharSet: string; override;
    function ConnectionCharSet: string; override;
  end;

  [TestFixture]
  TLatvianUtf8ColumnsWin1257ConnectionTests = class(TLatvianScenarioTests)
  protected
    function ColumnCharSet: string; override;
    function ConnectionCharSet: string; override;
  end;

implementation

uses
  System.Classes, System.Variants, System.IOUtils, System.Generics.Collections, System.Generics.Defaults,
  FIBProps, FIBMiscellaneous;

const
  // every Latvian letter with a diacritical mark is in one of them
  People: array [1 .. 13] of string = (
    #$017D'agars', 'Anna', #$0100'boli'#$0146#$0161, #$010C'akste', #$0112#$0137'is',
    #$0122#$0113'rmanis', #$012A'le', #$0136#$0113'ni'#$0146#$0161, #$013B'audis', #$0145'uk'#$0161'a',
    #$0160'mits', #$016A'dris', 'Zari'#$0146#$0161);
  // a sentence with the small letters
  Sentence = 'gl'#$0101#$010D' b'#$0113'rni '#$0123#$012B#$0137#$013C#$0146#$0161#$016B#$017E;
  // Cyrillic, not in WIN1257
  Outside = #$0444;

function Quoted(const S: string): string;
begin
  Result := QuotedStr(S);
end;

{ TLatvianScenarioTests }

procedure TLatvianScenarioTests.Setup;
var
  Structure: string;
begin
  inherited;
  Structure := Format(' (ID INTEGER NOT NULL PRIMARY KEY, NAME VARCHAR(80) CHARACTER SET %0:s, ' +
    'NOTE BLOB SUB_TYPE TEXT CHARACTER SET %0:s)', [ColumnCharSet]);
  ExecSQL('CREATE TABLE PEOPLE' + Structure);
  ExecSQL('CREATE TABLE PEOPLE_COPY' + Structure);

  FConn := TFIBDatabase.Create(nil);
  UseTestAPI(FConn);
  FConn.DBName := Database.DBName;
  FConn.LibraryName := Database.LibraryName;
  FConn.SQLDialect := 3;
  FConn.DBParams.Assign(Database.DBParams);
  FConn.ConnectParams.CharSet := ConnectionCharSet;
  FConn.Open;

  FTr := TFIBTransaction.Create(nil);
  FTr.DefaultDatabase := FConn;
  FConn.DefaultTransaction := FTr;
  FWrite := TFIBTransaction.Create(nil);
  FWrite.DefaultDatabase := FConn;

  FQuery := TFIBQuery.Create(nil);
  FQuery.Database := FConn;
  FQuery.Transaction := FTr;

  FData := TFIBDataSet.Create(nil);
  FData.Database := FConn;
  FData.Transaction := FTr;
  FData.UpdateTransaction := FTr;
end;

procedure TLatvianScenarioTests.TearDown;
begin
  FreeAndNil(FData);
  FreeAndNil(FQuery);
  if (FWrite <> nil) and FWrite.InTransaction then
    FWrite.Rollback;
  if (FTr <> nil) and FTr.InTransaction then
    FTr.Rollback;
  FreeAndNil(FWrite);
  FreeAndNil(FTr);
  FreeAndNil(FConn);
  inherited;
end;

procedure TLatvianScenarioTests.FillPeople;
var
  i: Integer;
begin
  if not FTr.InTransaction then
    FTr.StartTransaction;
  FQuery.Close;
  FQuery.SQL.Text := 'INSERT INTO PEOPLE (ID, NAME, NOTE) VALUES (:ID, :NAME, :NOTE)';
  for i := Low(People) to High(People) do
  begin
    FQuery.ParamByName('ID').AsInteger := i;
    FQuery.ParamByName('NAME').AsString := People[i];
    FQuery.ParamByName('NOTE').AsString := People[i] + ' ' + Sentence;
    FQuery.ExecQuery;
  end;
  FTr.Commit;
  FTr.StartTransaction;
end;

procedure TLatvianScenarioTests.Run(const SQL: string);
begin
  if not FTr.InTransaction then
    FTr.StartTransaction;
  FQuery.Close;
  FQuery.SQL.Text := SQL;
  FQuery.ExecQuery;
end;

function TLatvianScenarioTests.Stored(const SQL: string): string;
begin
  Result := Database.QueryValueAsStr(SQL, 0);
end;

procedure TLatvianScenarioTests.OpenPeople;
begin
  if not FTr.InTransaction then
    FTr.StartTransaction;
  FData.SelectSQL.Text := 'SELECT ID, NAME, NOTE FROM PEOPLE ORDER BY ID';
  FData.AutoUpdateOptions.UpdateTableName := 'PEOPLE';
  FData.AutoUpdateOptions.KeyFields := 'ID';
  FData.AutoUpdateOptions.AutoReWriteSqls := True;
  FData.Open;
end;

function TLatvianScenarioTests.VisibleNames: string;
begin
  Result := '';
  FData.First;
  while not FData.Eof do
  begin
    if Result <> '' then
      Result := Result + ',';
    Result := Result + FData.FieldByName('NAME').AsString;
    FData.Next;
  end;
end;

function TLatvianScenarioTests.ErrorOf(const SQL: string): string;
begin
  Result := '';
  try
    Run(SQL);
  except
    on E: Exception do
      Result := E.Message;
  end;
end;

procedure TLatvianScenarioTests.ParametersAndFields;
var
  i: Integer;
begin
  FillPeople;
  for i := Low(People) to High(People) do
    Assert.AreEqual(People[i], Stored('SELECT NAME FROM PEOPLE WHERE ID = ' + IntToStr(i)), 'on the server');
  Run('SELECT NAME FROM PEOPLE ORDER BY ID');
  for i := Low(People) to High(People) do
  begin
    Assert.AreEqual(People[i], FQuery.Fields[0].AsString, 'read');
    FQuery.Next;
  end;
  FQuery.Close;
  FQuery.SQL.Text := 'SELECT ID FROM PEOPLE WHERE NAME = :NAME';
  for i := Low(People) to High(People) do
  begin
    FQuery.Close;
    FQuery.ParamByName('NAME').AsString := People[i];
    FQuery.ExecQuery;
    Assert.AreEqual(i, Integer(FQuery.Fields[0].AsInteger), 'found by parameter');
  end;
end;

procedure TLatvianScenarioTests.LiteralsInTheStatement;
begin
  Run('INSERT INTO PEOPLE (ID, NAME, NOTE) VALUES (1, ' + Quoted(Sentence) + ', ' + Quoted(Sentence) + ')');
  FTr.Commit;
  Assert.AreEqual(Sentence, Stored('SELECT NAME FROM PEOPLE'));
  Assert.AreEqual(Sentence, Stored('SELECT NOTE FROM PEOPLE'));
  Run('SELECT ID FROM PEOPLE WHERE NAME = ' + Quoted(Sentence));
  Assert.AreEqual(1, Integer(FQuery.Fields[0].AsInteger));
end;

// the places of the parameters must not move with letters of two bytes before them
procedure TLatvianScenarioTests.CommentBeforeTheParameters;
begin
  FillPeople;
  FQuery.Close;
  FQuery.SQL.Text := '/* ' + Sentence + ' :x ? */' + sLineBreak + '-- ' + Sentence + sLineBreak +
    'SELECT ' + Quoted(Sentence + ' :y') + ', NAME FROM PEOPLE WHERE NAME = :NAME AND ID = :ID';
  Assert.AreEqual(2, Integer(FQuery.Params.Count));
  FQuery.ParamByName('NAME').AsString := People[3];
  FQuery.ParamByName('ID').AsInteger := 3;
  FQuery.ExecQuery;
  // a literal is a CHAR, padded to its bytes in UTF8: TQueryFeatureTests.CharKeepsDeclaredLength
  Assert.AreEqual(Sentence + ' :y', TrimRight(FQuery.Fields[0].AsString));
  Assert.AreEqual(People[3], FQuery.Fields[1].AsString);
end;

procedure TLatvianScenarioTests.TextBlobs;
var
  Long: string;
begin
  // more than one segment
  Long := '';
  while Length(Long) < 100000 do
    Long := Long + Sentence + sLineBreak;
  FTr.StartTransaction;
  FQuery.SQL.Text := 'INSERT INTO PEOPLE (ID, NOTE) VALUES (1, :NOTE)';
  FQuery.ParamByName('NOTE').AsString := Long;
  FQuery.ExecQuery;
  FTr.Commit;
  Assert.IsTrue(Stored('SELECT NOTE FROM PEOPLE') = Long, 'on the server');
  Run('SELECT NOTE FROM PEOPLE');
  Assert.IsTrue(FQuery.Fields[0].AsString = Long, 'read by the query');
  FQuery.Close;
  OpenPeople;
  Assert.IsTrue(FData.FieldByName('NOTE').AsString = Long, 'read by the dataset');
end;

procedure TLatvianScenarioTests.QueryHelpers;
begin
  FillPeople;
  Assert.AreEqual(People[3], VarToStr(FConn.QueryValue('SELECT NAME FROM PEOPLE WHERE ID = 3', 0)));
  Assert.AreEqual(People[4], FConn.QueryValueAsStr('SELECT NAME FROM PEOPLE WHERE ID = 4', 0));
  Assert.AreEqual(5, Integer(FConn.QueryValue('SELECT ID FROM PEOPLE WHERE NAME = ?NAME', 0, [People[5]])));
end;

procedure TLatvianScenarioTests.DataSetPostsAndRefreshes;
begin
  FillPeople;
  OpenPeople;
  FData.Append;
  FData.FieldByName('ID').AsInteger := 100;
  FData.FieldByName('NAME').AsString := Sentence;
  FData.FieldByName('NOTE').AsString := Sentence;
  FData.Post;
  Assert.AreEqual(Sentence, FData.FieldByName('NAME').AsString, 'after Post');
  FData.Edit;
  FData.FieldByName('NAME').AsString := People[3] + People[4];
  FData.Post;
  FData.Refresh;
  Assert.AreEqual(People[3] + People[4], FData.FieldByName('NAME').AsString, 'after Refresh');
  Assert.AreEqual(Sentence, FData.FieldByName('NOTE').AsString);
  FTr.Commit;
  Assert.AreEqual(People[3] + People[4], Stored('SELECT NAME FROM PEOPLE WHERE ID = 100'));
end;

procedure TLatvianScenarioTests.CachedUpdatesWithExecuteBlock;
var
  i: Integer;
begin
  FData.UpdateTransaction := FWrite;
  FData.CachedUpdates := True;
  FData.AutoUpdateOptions.UseExecuteBlock := True;
  OpenPeople;
  for i := Low(People) to High(People) do
  begin
    FData.Append;
    FData.FieldByName('ID').AsInteger := i;
    FData.FieldByName('NAME').AsString := People[i];
    FData.Post;
  end;
  FWrite.StartTransaction;
  FConn.ApplyUpdates([FData]);
  for i := Low(People) to High(People) do
    Assert.AreEqual(People[i], Stored('SELECT NAME FROM PEOPLE WHERE ID = ' + IntToStr(i)));
end;

procedure TLatvianScenarioTests.LocateAndLookup;
var
  i: Integer;
begin
  FillPeople;
  OpenPeople;
  for i := High(People) downto Low(People) do
  begin
    Assert.IsTrue(FData.Locate('NAME', People[i], []), 'Locate ' + IntToStr(i));
    Assert.AreEqual(i, FData.FieldByName('ID').AsInteger);
    Assert.AreEqual(i, Integer(FData.Lookup('NAME', People[i], 'ID')), 'Lookup');
  end;
  // without the mark it is another letter
  Assert.IsFalse(FData.Locate('NAME', 'Cakste', []));
end;

procedure TLatvianScenarioTests.LocateIgnoringCase;
var
  i: Integer;
begin
  FillPeople;
  OpenPeople;
  for i := Low(People) to High(People) do
  begin
    FData.First;
    Assert.IsTrue(FData.Locate('NAME', AnsiUpperCase(People[i]), [loCaseInsensitive]), 'upper ' + IntToStr(i));
    Assert.AreEqual(i, FData.FieldByName('ID').AsInteger);
    FData.First;
    Assert.IsTrue(FData.Locate('NAME', AnsiLowerCase(Copy(People[i], 1, 3)), [loCaseInsensitive, loPartialKey]),
      'start in lower case ' + IntToStr(i));
    Assert.AreEqual(i, FData.FieldByName('ID').AsInteger);
    FData.First;
    Assert.IsTrue(FData.ExtLocate('NAME', '%' + AnsiUpperCase(Copy(People[i], 2, 10)),
      [eloWildCards, eloCaseInsensitive]), 'mask ' + IntToStr(i));
    Assert.AreEqual(People[i], FData.FieldByName('NAME').AsString);
  end;
end;

procedure TLatvianScenarioTests.FilterOnTheClient;
begin
  FillPeople;
  OpenPeople;
  FData.Filtered := True;
  FData.Filter := 'NAME = ' + Quoted(People[4]);
  Assert.AreEqual(People[4], VisibleNames, 'equal');
  FData.Filter := 'NAME like ' + Quoted(#$0100'%');
  Assert.AreEqual(People[3], VisibleNames, 'mask');
  FData.Filter := 'UPPER(NAME) = ' + Quoted(AnsiUpperCase(People[8]));
  Assert.AreEqual(People[8], VisibleNames, 'UPPER');
  FData.FilterOptions := [foCaseInsensitive];
  FData.Filter := 'NAME = ' + Quoted(AnsiLowerCase(People[11]));
  Assert.AreEqual(People[11], VisibleNames, 'ignoring case');
end;

// the documented order is that of the Windows locale
procedure TLatvianScenarioTests.SortOnTheClient;
var
  Expected: TArray<string>;
  i: Integer;
begin
  FillPeople;
  OpenPeople;
  SetLength(Expected, Length(People));
  for i := Low(People) to High(People) do
    Expected[i - Low(People)] := People[i];
  TArray.Sort<string>(Expected, TComparer<string>.Construct(
    function(const Left, Right: string): Integer
    begin
      Result := AnsiCompareStr(Left, Right);
    end));
  FData.DoSort(['NAME'], [True]);
  Assert.AreEqual(string.Join(',', Expected), VisibleNames);
  for i := Low(People) to High(People) do
  begin
    Assert.IsTrue(FData.ExtLocate('NAME', People[i], [eloInSortedDS]), 'search in sort order ' + IntToStr(i));
    Assert.AreEqual(i, FData.FieldByName('ID').AsInteger);
  end;
end;

procedure TLatvianScenarioTests.SaveAndLoadTheCache;
var
  Stream: TMemoryStream;
  Before: string;
begin
  FillPeople;
  OpenPeople;
  Before := VisibleNames;
  Stream := TMemoryStream.Create;
  try
    FData.SaveToStream(Stream, True);
    FData.Close;
    Stream.Position := 0;
    FData.LoadFromStream(Stream, True);
    Assert.AreEqual(Before, VisibleNames);
    FData.Last;
    Assert.AreEqual(People[High(People)] + ' ' + Sentence, FData.FieldByName('NOTE').AsString);
  finally
    Stream.Free;
  end;
end;

procedure TLatvianScenarioTests.MacrosAndConditions;
begin
  FillPeople;
  FTr.Commit;
  FTr.StartTransaction;
  FQuery.Close;
  FQuery.SQL.Text := 'SELECT ID FROM PEOPLE WHERE @@F%1=0@';
  FQuery.ParamByName('F').AsString := 'NAME = ' + Quoted(People[10]);
  FQuery.ExecQuery;
  Assert.AreEqual(10, Integer(FQuery.Fields[0].AsInteger), 'macro');

  FQuery.Close;
  FQuery.SQL.Text := 'SELECT ID FROM PEOPLE';
  FQuery.Conditions.AddCondition('Name', 'NAME = ' + Quoted(People[6]), True);
  FQuery.Conditions.Apply;
  FQuery.ExecQuery;
  Assert.AreEqual(6, Integer(FQuery.Fields[0].AsInteger), 'condition');

  FQuery.Close;
  FQuery.Conditions.CancelApply;
  FQuery.Conditions.Clear;
  FQuery.MainWhereClause := 'NAME = ' + Quoted(People[12]);
  FQuery.ExecQuery;
  Assert.AreEqual(12, Integer(FQuery.Fields[0].AsInteger), 'MainWhereClause');
end;

procedure TLatvianScenarioTests.NamesOfTablesAndColumns;
const
  TableName = '"Klienti_'#$0101#$010D#$0113'"';
  ColumnName = 'V'#$0101'rds';
begin
  ExecSQL('CREATE TABLE ' + TableName + ' (NR INTEGER NOT NULL PRIMARY KEY, "' + ColumnName +
    '" VARCHAR(40) CHARACTER SET ' + ColumnCharSet + ')');
  FTr.StartTransaction;
  FData.SelectSQL.Text := 'SELECT NR, "' + ColumnName + '" FROM ' + TableName + ' ORDER BY NR';
  FData.AutoUpdateOptions.UpdateTableName := TableName;
  FData.AutoUpdateOptions.AutoReWriteSqls := True;
  FData.Open;
  Assert.AreEqual(ColumnName, FData.Fields[1].FieldName);
  FData.Append;
  FData.FieldByName('NR').AsInteger := 1;
  FData.FieldByName(ColumnName).AsString := People[3];
  FData.Post;
  FData.Edit;
  FData.FieldByName(ColumnName).AsString := People[4];
  FData.Post;
  FData.Refresh;
  Assert.AreEqual(People[4], FData.FieldByName(ColumnName).AsString);
  Assert.IsTrue(FData.Locate(ColumnName, People[4], []));
  FData.Close;
  FTr.Commit;
  Assert.AreEqual(People[4], Stored('SELECT "' + ColumnName + '" FROM ' + TableName));
end;

procedure TLatvianScenarioTests.StoredProcedure;
var
  Proc: TFIBStoredProc;
begin
  ExecSQL(Format('CREATE PROCEDURE TWICE (A VARCHAR(80) CHARACTER SET %0:s) ' +
    'RETURNS (R VARCHAR(160) CHARACTER SET %0:s) AS BEGIN R = A || A; END', [ColumnCharSet]));
  Proc := TFIBStoredProc.Create(nil);
  try
    Proc.Database := FConn;
    Proc.Transaction := FTr;
    FTr.StartTransaction;
    Proc.StoredProcName := 'TWICE';
    Proc.ParamByName('A').AsString := Sentence;
    Proc.ExecProc;
    Assert.AreEqual(Sentence + Sentence, Proc.FN('R').AsString);
  finally
    Proc.Free;
  end;
end;

procedure TLatvianScenarioTests.ErrorMessages;
const
  Text = 'K'#$013C#$016B'da: nepietiek l'#$012B'dzek'#$013C'u';
  Column = 'V'#$0101'rds';
var
  Message: string;
begin
  ExecSQL('CREATE EXCEPTION E_LV ' + Quoted(Text));
  ExecSQL('CREATE UNIQUE INDEX UQ_PEOPLE_NAME ON PEOPLE (NAME)');
  FillPeople;

  Message := ErrorOf('EXECUTE BLOCK AS BEGIN EXCEPTION E_LV; END');
  Assert.IsTrue(Pos(Text, Message) > 0, 'message of the exception: ' + Message);
  Message := ErrorOf('EXECUTE BLOCK AS BEGIN EXCEPTION E_LV ' + Quoted(Sentence) + '; END');
  Assert.IsTrue(Pos(Copy(Sentence, 2, 100), Message) > 0, 'message of the statement: ' + Message);
  Message := ErrorOf('INSERT INTO PEOPLE (ID, NAME) VALUES (100, ' + Quoted(People[3]) + ')');
  Assert.IsTrue(Pos(People[3], Message) > 0, 'key value: ' + Message);
  Message := ErrorOf('SELECT "' + Column + '" FROM PEOPLE');
  Assert.IsTrue(Pos(Column, Message) > 0, 'unknown column: ' + Message);
end;

// never stored as another character
procedure TLatvianScenarioTests.LetterOutsideTheCharSet;
var
  Holds: Boolean;
  Message: string;
begin
  Holds := (ColumnCharSet = 'UTF8') and (ConnectionCharSet = 'UTF8');
  Message := '';
  FTr.StartTransaction;
  FQuery.SQL.Text := 'INSERT INTO PEOPLE (ID, NAME) VALUES (1, :NAME)';
  try
    FQuery.ParamByName('NAME').AsString := 'x' + Outside;
    FQuery.ExecQuery;
  except
    on E: Exception do
      Message := E.Message;
  end;
  FTr.Commit;
  if Holds then
  begin
    Assert.AreEqual('', Message);
    Assert.AreEqual('x' + Outside, Stored('SELECT NAME FROM PEOPLE'));
  end
  else
    Assert.AreNotEqual('', Message, 'stored as "' + Stored('SELECT NAME FROM PEOPLE') + '"');
end;

procedure TLatvianScenarioTests.RawBatchFile;
var
  FileName: string;
  i: Integer;
begin
  FillPeople;
  FileName := TPath.GetTempFileName;
  try
    FQuery.Close;
    FQuery.SQL.Text := 'SELECT ID, NAME, NOTE FROM PEOPLE';
    FQuery.BatchOutputRawFile(FileName);
    FQuery.Close;
    FQuery.SQL.Text := 'INSERT INTO PEOPLE_COPY (ID, NAME, NOTE) VALUES (:ID, :NAME, :NOTE)';
    FQuery.BatchInputRawFile(FileName);
    FTr.Commit;
  finally
    TFile.Delete(FileName);
  end;
  for i := Low(People) to High(People) do
  begin
    Assert.AreEqual(People[i], Stored('SELECT NAME FROM PEOPLE_COPY WHERE ID = ' + IntToStr(i)));
    Assert.AreEqual(People[i] + ' ' + Sentence, Stored('SELECT NOTE FROM PEOPLE_COPY WHERE ID = ' + IntToStr(i)));
  end;
end;

procedure TLatvianScenarioTests.DelimitedBatchFile;
var
  FileName: string;
  Output: TFIBOutputDelimitedFile;
  Input: TFIBInputDelimitedFile;
  i: Integer;
begin
  FillPeople;
  FileName := TPath.GetTempFileName;
  try
    FQuery.Close;
    FQuery.SQL.Text := 'SELECT ID, NAME FROM PEOPLE';
    Output := TFIBOutputDelimitedFile.Create;
    try
      Output.FileName := FileName;
      Assert.IsTrue(FQuery.BatchOutput(Output));
    finally
      Output.Free;
    end;
    FQuery.Close;
    FQuery.SQL.Text := 'INSERT INTO PEOPLE_COPY (ID, NAME) VALUES (:ID, :NAME)';
    Input := TFIBInputDelimitedFile.Create;
    try
      Input.FileName := FileName;
      Assert.IsTrue(FQuery.BatchInput(Input));
    finally
      Input.Free;
    end;
    FTr.Commit;
  finally
    TFile.Delete(FileName);
  end;
  for i := Low(People) to High(People) do
    Assert.AreEqual(People[i], Stored('SELECT NAME FROM PEOPLE_COPY WHERE ID = ' + IntToStr(i)));
end;

{ the combinations }

function TLatvianUtf8Tests.ColumnCharSet: string;
begin
  Result := 'UTF8';
end;

function TLatvianUtf8Tests.ConnectionCharSet: string;
begin
  Result := 'UTF8';
end;

function TLatvianWin1257Tests.ColumnCharSet: string;
begin
  Result := 'WIN1257';
end;

function TLatvianWin1257Tests.ConnectionCharSet: string;
begin
  Result := 'WIN1257';
end;

function TLatvianWin1257ColumnsUtf8ConnectionTests.ColumnCharSet: string;
begin
  Result := 'WIN1257';
end;

function TLatvianWin1257ColumnsUtf8ConnectionTests.ConnectionCharSet: string;
begin
  Result := 'UTF8';
end;

function TLatvianUtf8ColumnsWin1257ConnectionTests.ColumnCharSet: string;
begin
  Result := 'UTF8';
end;

function TLatvianUtf8ColumnsWin1257ConnectionTests.ConnectionCharSet: string;
begin
  Result := 'WIN1257';
end;

initialization
  TDUnitX.RegisterTestFixture(TLatvianUtf8Tests);
  TDUnitX.RegisterTestFixture(TLatvianWin1257Tests);
  TDUnitX.RegisterTestFixture(TLatvianWin1257ColumnsUtf8ConnectionTests);
  TDUnitX.RegisterTestFixture(TLatvianUtf8ColumnsWin1257ConnectionTests);

end.
