unit Test.StoredProc;

interface

uses
  DUnitX.TestFramework, Test.Support, FIBStoredProc;

type
  [TestFixture]
  TStoredProcTests = class(TDatabaseTestCase)
  private
    FProc: TFIBStoredProc;
    function NewProc: TFIBStoredProc;
    function ItemCount: Integer;
  public
    [Setup]
    procedure Setup; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    procedure BuildsSQLFromMetadata;
    [Test]
    procedure ExecProcReturnsOutputs;
    [Test]
    procedure ParamByNameFindsOutput;
    [Test]
    procedure RepeatedCalls;
    [Test]
    procedure RollbackUndoesProcedureWork;
    [Test]
    procedure NullInputAndOutput;
    [Test]
    procedure ValuesOfSeveralTypes;
    [Test]
    procedure ProcedureWithoutParams;
    [Test]
    procedure ProcedureException;
    [Test]
    procedure MissingProcedureRaisesOnExec;
    [Test]
    procedure ChangingNameRebuildsSQL;
    [Test]
    procedure NameBeforeDatabase;
    [Test]
    procedure NameWhileDisconnected;
    [Test]
    procedure QuotedProcedureName;
    [Test]
    procedure ParamDefaultValues;
  end;

implementation

uses
  System.SysUtils, System.DateUtils, FIB, FIBQuery, IB_ErrorCodes;

procedure TStoredProcTests.Setup;
begin
  inherited;
  ExecSQL('CREATE TABLE ITEMS (ID INTEGER NOT NULL PRIMARY KEY, NAME VARCHAR(40))');
  ExecSQL('CREATE SEQUENCE SEQ_ITEMS');
  ExecSQL('CREATE PROCEDURE ADD_ITEM (A_NAME VARCHAR(40)) RETURNS (NEW_ID INTEGER, LEN INTEGER) AS ' +
    'BEGIN ' +
    '  NEW_ID = NEXT VALUE FOR SEQ_ITEMS; ' +
    '  LEN = CHAR_LENGTH(A_NAME); ' +
    '  INSERT INTO ITEMS (ID, NAME) VALUES (:NEW_ID, :A_NAME); ' +
    'END');
  FProc := NewProc;
  Transaction.StartTransaction;
end;

procedure TStoredProcTests.TearDown;
begin
  FreeAndNil(FProc);
  inherited;
end;

function TStoredProcTests.NewProc: TFIBStoredProc;
begin
  Result := TFIBStoredProc.Create(nil);
  Result.Database := Database;
  Result.Transaction := Transaction;
end;

function TStoredProcTests.ItemCount: Integer;
var
  Query: TFIBQuery;
begin
  Query := TFIBQuery.Create(nil);
  try
    Query.Database := Database;
    Query.Transaction := Transaction;
    Query.SQL.Text := 'SELECT COUNT(*) FROM ITEMS';
    Query.ExecQuery;
    Result := Query.Fields[0].AsInteger;
  finally
    Query.Free;
  end;
end;

procedure TStoredProcTests.BuildsSQLFromMetadata;
begin
  FProc.StoredProcName := 'ADD_ITEM';
  Assert.Contains(FProc.SQL.Text, 'EXECUTE PROCEDURE ADD_ITEM');
  Assert.AreEqual(1, Integer(FProc.Params.Count));
  Assert.AreEqual('A_NAME', string(FProc.Params[0].Name));
  Assert.IsTrue(FProc.IsProc);
end;

procedure TStoredProcTests.ExecProcReturnsOutputs;
begin
  FProc.StoredProcName := 'ADD_ITEM';
  FProc.ParamByName('A_NAME').AsString := 'Alpha';
  FProc.ExecProc;
  Assert.AreEqual(1, Integer(FProc.FN('NEW_ID').AsInteger));
  Assert.AreEqual(5, Integer(FProc.FieldByName('LEN').AsInteger));
  Assert.IsFalse(FProc.Open, 'EXECUTE PROCEDURE has no cursor');
  Assert.AreEqual(1, ItemCount);
end;

procedure TStoredProcTests.ParamByNameFindsOutput;
begin
  FProc.StoredProcName := 'ADD_ITEM';
  FProc.ParamByName('A_NAME').AsString := 'Beta';
  FProc.ExecProc;
  Assert.AreEqual(4, Integer(FProc.ParamByName('LEN').AsInteger));
  Assert.WillRaiseAny(
    procedure
    begin
      FProc.ParamByName('NO_SUCH');
    end);
end;

procedure TStoredProcTests.RepeatedCalls;
var
  i: Integer;
begin
  FProc.StoredProcName := 'ADD_ITEM';
  for i := 1 to 3 do
  begin
    FProc.ParamByName('A_NAME').AsString := StringOfChar('x', i);
    FProc.ExecProc;
    Assert.AreEqual(i, Integer(FProc.FN('NEW_ID').AsInteger));
    Assert.AreEqual(i, Integer(FProc.FN('LEN').AsInteger));
  end;
  Assert.AreEqual(3, ItemCount);
end;

procedure TStoredProcTests.RollbackUndoesProcedureWork;
begin
  FProc.StoredProcName := 'ADD_ITEM';
  FProc.ParamByName('A_NAME').AsString := 'x';
  FProc.ExecProc;
  Transaction.Rollback;
  Transaction.StartTransaction;
  Assert.AreEqual(0, ItemCount);
end;

procedure TStoredProcTests.NullInputAndOutput;
begin
  FProc.StoredProcName := 'ADD_ITEM';
  FProc.ParamByName('A_NAME').IsNull := True;
  FProc.ExecProc;
  Assert.IsTrue(FProc.FN('LEN').IsNull);
  Assert.IsFalse(FProc.FN('NEW_ID').IsNull);
end;

procedure TStoredProcTests.ValuesOfSeveralTypes;
const
  // Latvian letters, as codes to keep the source file ASCII
  Text = #$0100#$010D#$0113;
var
  Amount: Currency;
begin
  ExecSQL('CREATE PROCEDURE ECHO_VALUES (I BIGINT, S VARCHAR(10), N NUMERIC(18,4), D DATE, ' +
    'B BOOLEAN, M BLOB SUB_TYPE TEXT) ' +
    'RETURNS (RI BIGINT, RS VARCHAR(10), RN NUMERIC(18,4), RD DATE, RB BOOLEAN, RM BLOB SUB_TYPE TEXT) AS ' +
    'BEGIN RI = I; RS = S; RN = N; RD = D; RB = B; RM = M; END');
  Transaction.StartTransaction;
  FProc.StoredProcName := 'ECHO_VALUES';
  Amount := 12345.6789;
  FProc.ParamByName('I').AsInt64 := 1234567890123;
  FProc.ParamByName('S').AsString := Text;
  FProc.ParamByName('N').AsCurrency := Amount;
  FProc.ParamByName('D').AsDate := EncodeDate(2024, 2, 29);
  FProc.ParamByName('B').AsBoolean := True;
  FProc.ParamByName('M').AsString := 'memo ' + Text;
  FProc.ExecProc;
  Assert.AreEqual(Int64(1234567890123), Int64(FProc.FN('RI').AsInt64));
  Assert.AreEqual(Text, FProc.FN('RS').AsString);
  Assert.IsTrue(Amount = FProc.FN('RN').AsCurrency, 'RN: ' + FProc.FN('RN').AsString);
  Assert.IsTrue(SameDate(EncodeDate(2024, 2, 29), FProc.FN('RD').AsDateTime), 'RD');
  Assert.IsTrue(FProc.FN('RB').AsBoolean, 'RB');
  Assert.AreEqual('memo ' + Text, FProc.FN('RM').AsString);
end;

procedure TStoredProcTests.ProcedureWithoutParams;
begin
  ExecSQL('CREATE PROCEDURE FILL_ONE AS BEGIN INSERT INTO ITEMS (ID) VALUES (100); END');
  Transaction.StartTransaction;
  FProc.StoredProcName := 'FILL_ONE';
  Assert.AreEqual(0, Integer(FProc.Params.Count));
  FProc.ExecProc;
  Assert.AreEqual(1, ItemCount);
end;

procedure TStoredProcTests.ProcedureException;
var
  Raised: Boolean;
begin
  ExecSQL('CREATE EXCEPTION E_BAD ''Bad value''');
  ExecSQL('CREATE PROCEDURE FAILS AS BEGIN ' +
    'INSERT INTO ITEMS (ID) VALUES (100); EXCEPTION E_BAD; END');
  Transaction.StartTransaction;
  FProc.StoredProcName := 'FAILS';
  Raised := False;
  try
    FProc.ExecProc;
  except
    on E: EFIBInterBaseError do
    begin
      Raised := True;
      Assert.IsTrue(E.HasErrorCode(isc_except));
      Assert.Contains(E.Message, 'Bad value');
    end;
  end;
  Assert.IsTrue(Raised, 'no exception');
  // the server undoes the whole statement, the transaction stays usable
  Assert.IsTrue(Transaction.InTransaction);
  Assert.AreEqual(0, ItemCount);
end;

procedure TStoredProcTests.MissingProcedureRaisesOnExec;
begin
  Assert.WillRaise(
    procedure
    begin
      FProc.StoredProcName := 'NO_SUCH_PROC';
      FProc.ExecProc;
    end, EFIBInterBaseError);
end;

procedure TStoredProcTests.ChangingNameRebuildsSQL;
begin
  ExecSQL('CREATE PROCEDURE TWICE (V INTEGER) RETURNS (R INTEGER) AS BEGIN R = V * 2; END');
  Transaction.StartTransaction;
  FProc.StoredProcName := 'ADD_ITEM';
  FProc.StoredProcName := 'TWICE';
  Assert.AreEqual(1, Integer(FProc.Params.Count));
  FProc.ParamByName('V').AsInteger := 21;
  FProc.ExecProc;
  Assert.AreEqual(42, Integer(FProc.FN('R').AsInteger));
  FProc.StoredProcName := '';
  Assert.AreEqual('', Trim(FProc.SQL.Text));
end;

procedure TStoredProcTests.NameBeforeDatabase;
var
  Proc: TFIBStoredProc;
begin
  Proc := TFIBStoredProc.Create(nil);
  try
    Proc.StoredProcName := 'ADD_ITEM';
    Assert.AreEqual('', Trim(Proc.SQL.Text));
    Proc.Database := Database;
    Proc.Transaction := Transaction;
    Assert.Contains(Proc.SQL.Text, 'EXECUTE PROCEDURE ADD_ITEM');
  finally
    Proc.Free;
  end;
end;

procedure TStoredProcTests.NameWhileDisconnected;
begin
  Transaction.Commit;
  Database.Close;
  FProc.StoredProcName := 'ADD_ITEM';
  Assert.AreEqual('', Trim(FProc.SQL.Text));
  Assert.IsTrue(FProc.IsProc, 'a deferred call is still a procedure call');
  Database.Open;
  Transaction.StartTransaction;
  // ExecProc builds the deferred SQL
  FProc.ExecProc;
  Assert.AreEqual(1, Integer(FProc.Params.Count));
  Assert.AreEqual(1, ItemCount);
end;

procedure TStoredProcTests.QuotedProcedureName;
begin
  ExecSQL('CREATE PROCEDURE "MixedProc" ("inValue" INTEGER) RETURNS (R INTEGER) AS ' +
    'BEGIN R = "inValue" + 1; END');
  Transaction.StartTransaction;
  FProc.StoredProcName := '"MixedProc"';
  Assert.AreEqual(1, Integer(FProc.Params.Count));
  FProc.Params[0].AsInteger := 1;
  FProc.ExecProc;
  Assert.AreEqual(2, Integer(FProc.FN('R').AsInteger));
end;

procedure TStoredProcTests.ParamDefaultValues;
begin
  ExecSQL('CREATE PROCEDURE DEFAULTS (D INTEGER, A INTEGER = 5, B VARCHAR(10) = ''abc'', ' +
    'C INTEGER DEFAULT 7) AS BEGIN END');
  Transaction.StartTransaction;
  FProc.StoredProcName := 'DEFAULTS';
  Assert.AreEqual(4, Integer(FProc.Params.Count));
  Assert.AreEqual('', FProc.GetParamDefValue(0));
  Assert.AreEqual('5', FProc.GetParamDefValue(1));
  Assert.AreEqual('''abc''', FProc.GetParamDefValue('B'));
  Assert.AreEqual('7', FProc.GetParamDefValue('C'));
end;

initialization
  TDUnitX.RegisterTestFixture(TStoredProcTests);

end.
