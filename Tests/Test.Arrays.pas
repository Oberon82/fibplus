unit Test.Arrays;

// Array columns: element types, bounds and errors through parameters, fields, dataset and TFIBArray.

interface

uses
  DUnitX.TestFramework, Test.Support, FIBDatabase, FIBQuery, FIBDataSet;

type
  [TestFixture]
  TArrayTests = class(TDatabaseTestCase)
  private
    FQuery: TFIBQuery;
    FDataSet: TFIBDataSet;
    procedure Prepare(const SQL: string);
    // Inserts row ID with Value in Column
    procedure Insert(ID: Integer; const Column: string; const Value: Variant);
    // The value of Column in row 1, read as an array
    function ReadBack(const Column: string): Variant;
    function Matches(const Condition: string): Integer;
    function Pair(const First, Second: Variant): Variant;
    procedure OpenDataSet;
    procedure AssertInsertRaises(const Column: string; const Value: Variant);
  public
    [Setup]
    procedure Setup; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    procedure IntegerTypes;
    [Test]
    procedure FloatingAndScaledTypes;
    [Test]
    procedure Int128AndDecFloat;
    [Test]
    procedure DateAndTimestamp;
    [Test]
    procedure BooleanElements;
    [Test]
    procedure CharElementsAreTrimmed;
    [Test]
    procedure UnicodeElements;
    [Test]
    procedure NegativeBounds;
    [Test]
    procedure ShorterValueLeavesRestEmpty;
    [Test]
    procedure PreparedStatementWritesNewArrayEachTime;
    [Test]
    procedure ColumnDescription;
    [Test]
    procedure NullArrayReadsAsNull;
    [Test]
    procedure TooManyElementsRaise;
    [Test]
    procedure WrongDimensionCountRaises;
    [Test]
    procedure TooLongStringRaises;
    [Test]
    procedure CharElementOverDeclaredLengthRaises;
    [Test]
    procedure UnconvertibleElementRaises;
    [Test]
    procedure WrongIndexesRaise;
    [Test]
    procedure ArrayAccessOfOtherColumnRaises;
    [Test]
    procedure DataSetElementAccess;
    [Test]
    procedure DataSetElementOfNullArray;
    [Test]
    procedure DataSetNullValueClearsArray;
    [Test]
    procedure DataSetCancelKeepsArray;
    [Test]
    procedure ArrayObjectDescribesColumn;
    [Test]
    procedure ArrayObjectBuffer;
    [Test]
    procedure ArrayObjectSlices;
    [Test]
    procedure ArrayObjectOfOtherColumnRaises;
  end;

implementation

uses
  System.SysUtils, System.Variants, System.DateUtils, System.Math, Data.DB, Data.FmtBcd, ibase, FIB, FIBArray;

procedure TArrayTests.Setup;
begin
  inherited;
  ExecSQL('CREATE TABLE AR (ID INTEGER NOT NULL PRIMARY KEY, N INTEGER [1:3], S VARCHAR(10) [0:1, 1:2], ' +
    'C CHAR(5) [1:2], SM SMALLINT [1:2], BI BIGINT [1:2], D DOUBLE PRECISION [1:2], F FLOAT [1:2], ' +
    'M NUMERIC(9, 2) [1:2], BG NUMERIC(18, 4) [1:2], DT DATE [1:2], TS TIMESTAMP [1:2], BL BOOLEAN [1:2], ' +
    'H INT128 [1:2], DF DECFLOAT(34) [1:2], NEG INTEGER [-2:0])');
  FQuery := TFIBQuery.Create(nil);
  FQuery.Database := Database;
  FQuery.Transaction := Transaction;
end;

procedure TArrayTests.TearDown;
begin
  FreeAndNil(FDataSet);
  FreeAndNil(FQuery);
  inherited;
end;

procedure TArrayTests.Prepare(const SQL: string);
begin
  if not Transaction.InTransaction then
    Transaction.StartTransaction;
  FQuery.Close;
  FQuery.SQL.Text := SQL;
end;

procedure TArrayTests.Insert(ID: Integer; const Column: string; const Value: Variant);
begin
  Prepare(Format('INSERT INTO AR (ID, %0:s) VALUES (%1:d, :%0:s)', [Column, ID]));
  FQuery.ParamByName(Column).AsVariant := Value;
  FQuery.ExecQuery;
end;

function TArrayTests.ReadBack(const Column: string): Variant;
begin
  Prepare(Format('SELECT %s FROM AR WHERE ID = 1', [Column]));
  FQuery.ExecQuery;
  Result := FQuery.FieldByName(Column).AsVariant;
end;

function TArrayTests.Matches(const Condition: string): Integer;
begin
  if not Transaction.InTransaction then
    Transaction.StartTransaction;
  Result := Database.QueryValue('SELECT COUNT(*) FROM AR WHERE ' + Condition, 0, Transaction);
end;

function TArrayTests.Pair(const First, Second: Variant): Variant;
begin
  Result := VarArrayCreate([1, 2], varVariant);
  Result[1] := First;
  Result[2] := Second;
end;

procedure TArrayTests.AssertInsertRaises(const Column: string; const Value: Variant);
var
  V: Variant;
begin
  V := Value;
  Assert.WillRaiseDescendant(
    procedure
    begin
      Insert(1, Column, V);
    end, EFIBError, Column);
  Assert.AreEqual(0, Matches('1 = 1'));
end;

procedure TArrayTests.IntegerTypes;
var
  Read: Variant;
begin
  Insert(1, 'SM', Pair(-32768, 32767));
  Read := ReadBack('SM');
  Assert.AreEqual(-32768, Integer(Read[1]));
  Assert.AreEqual(32767, Integer(Read[2]));

  Prepare('DELETE FROM AR');
  FQuery.ExecQuery;
  Insert(1, 'BI', Pair(Low(Int64), High(Int64)));
  Read := ReadBack('BI');
  Assert.AreEqual(Low(Int64), Int64(Read[1]));
  Assert.AreEqual(High(Int64), Int64(Read[2]));
end;

procedure TArrayTests.FloatingAndScaledTypes;
var
  Read: Variant;
begin
  Insert(1, 'D', Pair(1.5, -2.25));
  Assert.AreEqual(1, Matches('D[1] = 1.5 AND D[2] = -2.25'));
  Read := ReadBack('D');
  Assert.AreEqual(-2.25, Double(Read[2]), 0.0001);

  Prepare('DELETE FROM AR');
  FQuery.ExecQuery;
  Insert(1, 'F', Pair(0.5, 100));
  Read := ReadBack('F');
  Assert.AreEqual(0.5, Double(Read[1]), 0.0001);

  Prepare('DELETE FROM AR');
  FQuery.ExecQuery;
  Insert(1, 'M', Pair(12.34, -0.005));
  // rounded half away from zero to the scale of the column
  Assert.AreEqual(1, Matches('M[1] = 12.34 AND M[2] = -0.01'));
  Read := ReadBack('M');
  Assert.AreEqual(12.34, Double(Read[1]), 0.0001);

  Prepare('DELETE FROM AR');
  FQuery.ExecQuery;
  Insert(1, 'BG', Pair('12345678901234.5678', 1));
  Assert.AreEqual(1, Matches('BG[1] = 12345678901234.5678 AND BG[2] = 1'));
end;

procedure TArrayTests.Int128AndDecFloat;
const
  Largest = '170141183460469231731687303715884105727';
var
  Read: Variant;
begin
  Insert(1, 'H', Pair(Largest, -1));
  Assert.AreEqual(1, Matches('H[1] = ' + Largest + ' AND H[2] = -1'));
  Read := ReadBack('H');
  Assert.AreEqual(Largest, BcdToStr(VarToBcd(Read[1])));

  Prepare('DELETE FROM AR');
  FQuery.ExecQuery;
  Insert(1, 'DF', Pair('1.5', -3));
  Assert.AreEqual(1, Matches('DF[1] = 1.5 AND DF[2] = -3'));
  Read := ReadBack('DF');
  Assert.AreEqual(1.5, BcdToDouble(VarToBcd(Read[1])), 0.0001);
end;

procedure TArrayTests.DateAndTimestamp;
var
  Day, Moment: TDateTime;
  Read: Variant;
begin
  Day := EncodeDate(2024, 6, 15);
  Moment := EncodeDateTime(1850, 1, 2, 3, 4, 5, 6);
  Insert(1, 'DT', Pair(VarFromDateTime(Day), VarFromDateTime(EncodeDate(1800, 1, 1))));
  Assert.AreEqual(1, Matches('DT[1] = DATE ''2024-06-15'' AND DT[2] = DATE ''1800-01-01'''));
  Read := ReadBack('DT');
  Assert.IsTrue(SameDate(Day, VarToDateTime(Read[1])));

  Prepare('DELETE FROM AR');
  FQuery.ExecQuery;
  Insert(1, 'TS', Pair(VarFromDateTime(Moment), VarFromDateTime(Day)));
  Assert.AreEqual(1, Matches('TS[1] = TIMESTAMP ''1850-01-02 03:04:05.0060'''));
  Read := ReadBack('TS');
  Assert.IsTrue(SameDateTime(Moment, VarToDateTime(Read[1])));
end;

procedure TArrayTests.BooleanElements;
var
  Read: Variant;
begin
  Insert(1, 'BL', Pair(True, False));
  Assert.AreEqual(1, Matches('BL[1] AND NOT BL[2]'));
  Read := ReadBack('BL');
  Assert.IsTrue(Boolean(Read[1]));
  Assert.IsFalse(Boolean(Read[2]));
end;

procedure TArrayTests.CharElementsAreTrimmed;
var
  Read: Variant;
begin
  Insert(1, 'C', Pair('ab', 'abcde'));
  Assert.AreEqual(1, Matches('C[1] = ''ab'' AND C[2] = ''abcde'''));
  Read := ReadBack('C');
  Assert.AreEqual('ab', VarToStr(Read[1]));
  Assert.AreEqual('abcde', VarToStr(Read[2]));
end;

procedure TArrayTests.UnicodeElements;
var
  Text: string;
  Value, Read: Variant;
  I, J: Integer;
begin
  // ten characters of two bytes: the whole declared length
  Text := StringOfChar(Char($0101), 10);
  Value := VarArrayCreate([0, 1, 1, 2], varVariant);
  for I := 0 to 1 do
    for J := 1 to 2 do
      Value[I, J] := Text;
  Value[1, 2] := '';
  Insert(1, 'S', Value);
  Read := ReadBack('S');
  Assert.AreEqual(Text, VarToStr(Read[0, 1]));
  Assert.AreEqual('', VarToStr(Read[1, 2]));
  Assert.AreEqual(10, Integer(Database.QueryValue('SELECT CHAR_LENGTH(S[1, 1]) FROM AR', 0, Transaction)));
end;

procedure TArrayTests.NegativeBounds;
var
  Value, Read: Variant;
  I: Integer;
begin
  Value := VarArrayCreate([-2, 0], varVariant);
  for I := -2 to 0 do
    Value[I] := I * 10;
  Insert(1, 'NEG', Value);
  Assert.AreEqual(1, Matches('NEG[-2] = -20 AND NEG[0] = 0'));
  Read := ReadBack('NEG');
  Assert.AreEqual(-2, Integer(VarArrayLowBound(Read, 1)));
  Assert.AreEqual(-10, Integer(Read[-1]));
  Assert.AreEqual(-20, Integer(FQuery.FieldByName('NEG').GetArrayElement([-2])));
end;

procedure TArrayTests.ShorterValueLeavesRestEmpty;
var
  Value: Variant;
begin
  Value := VarArrayCreate([0, 1], varVariant);
  Value[0] := 7;
  Value[1] := 8;
  Insert(1, 'N', Value);
  // elements are taken from the start, whatever the bounds of the value
  Assert.AreEqual(1, Matches('N[1] = 7 AND N[2] = 8 AND N[3] = 0'));
end;

procedure TArrayTests.PreparedStatementWritesNewArrayEachTime;
var
  I: Integer;
begin
  Prepare('INSERT INTO AR (ID, N) VALUES (:ID, :N)');
  FQuery.Prepare;
  for I := 1 to 3 do
  begin
    FQuery.ParamByName('ID').AsInteger := I;
    FQuery.ParamByName('N').AsVariant := VarArrayOf([I, I * 2, I * 3]);
    FQuery.ExecQuery;
  end;
  Assert.AreEqual(3, Matches('N[1] = ID AND N[2] = ID * 2 AND N[3] = ID * 3'));
end;

procedure TArrayTests.ColumnDescription;
var
  Field: TFIBXSQLVAR;
begin
  Prepare('SELECT S, M, ID FROM AR');
  FQuery.ExecQuery;
  Field := FQuery.FieldByName('S');
  Assert.IsTrue(Field.IsArray);
  Assert.AreEqual(2, Field.DimensionCount);
  Assert.AreEqual(0, Integer(Field.Dimension[0].array_bound_lower));
  Assert.AreEqual(1, Integer(Field.Dimension[0].array_bound_upper));
  Assert.AreEqual(1, Integer(Field.Dimension[1].array_bound_lower));
  Assert.AreEqual(2, Integer(Field.Dimension[1].array_bound_upper));
  Assert.IsTrue(Field.ElementType = ftString);
  Assert.IsTrue(FQuery.FieldByName('M').ElementType = ftBCD);
  Assert.AreEqual(8, Integer(FQuery.FieldByName('M').ArraySize));
  Assert.IsFalse(FQuery.FieldByName('ID').IsArray);
end;

procedure TArrayTests.NullArrayReadsAsNull;
begin
  Prepare('INSERT INTO AR (ID) VALUES (1)');
  FQuery.ExecQuery;
  Assert.IsTrue(VarIsNull(ReadBack('N')));
  Assert.IsTrue(FQuery.FieldByName('N').IsNull);
  Assert.IsTrue(VarIsNull(FQuery.FieldByName('N').GetArrayValues));
  Assert.IsTrue(VarIsNull(FQuery.FieldByName('N').GetArrayElement([1])));
end;

procedure TArrayTests.TooManyElementsRaise;
begin
  AssertInsertRaises('N', VarArrayOf([1, 2, 3, 4]));
end;

procedure TArrayTests.WrongDimensionCountRaises;
begin
  AssertInsertRaises('S', VarArrayOf(['a', 'b']));
end;

// CHAR(5) of UTF8 takes 20 bytes
procedure TArrayTests.TooLongStringRaises;
begin
  AssertInsertRaises('C', Pair(StringOfChar('a', 21), 'a'));
end;

// Six characters fit in the bytes of the element but not in its declared length
procedure TArrayTests.CharElementOverDeclaredLengthRaises;
begin
  try
    Insert(1, 'C', Pair('abcdef', 'a'));
  except
    on E: EFIBError do
    begin
      Assert.Pass;
      Exit;
    end;
  end;
  // the server cannot read such an element: "string right truncation, expected length 5"
  Assert.Fail('the element was written without an error');
end;

procedure TArrayTests.UnconvertibleElementRaises;
begin
  AssertInsertRaises('SM', Pair(40000, 1));
end;

procedure TArrayTests.WrongIndexesRaise;
begin
  Insert(1, 'N', VarArrayOf([1, 2, 3]));
  ReadBack('N');
  Assert.WillRaiseDescendant(
    procedure
    begin
      FQuery.FieldByName('N').GetArrayElement([4]);
    end, EFIBError);
  Assert.WillRaiseDescendant(
    procedure
    begin
      FQuery.FieldByName('N').GetArrayElement([1, 1]);
    end, EFIBError);
  // the error leaves the cursor and the field usable
  Assert.AreEqual(3, Integer(FQuery.FieldByName('N').GetArrayElement([3])));
end;

procedure TArrayTests.ArrayAccessOfOtherColumnRaises;
begin
  Insert(1, 'N', VarArrayOf([1, 2, 3]));
  ReadBack('ID');
  Assert.WillRaiseDescendant(
    procedure
    begin
      FQuery.FieldByName('ID').GetArrayValues;
    end, EFIBError);
end;

procedure TArrayTests.OpenDataSet;
begin
  if not Transaction.InTransaction then
    Transaction.StartTransaction;
  FDataSet := TFIBDataSet.Create(nil);
  FDataSet.Database := Database;
  FDataSet.Transaction := Transaction;
  FDataSet.UpdateTransaction := Transaction;
  FDataSet.SelectSQL.Text := 'SELECT ID, N FROM AR ORDER BY ID';
  FDataSet.InsertSQL.Text := 'INSERT INTO AR (ID, N) VALUES (:ID, :N)';
  FDataSet.UpdateSQL.Text := 'UPDATE AR SET N = :N WHERE ID = :OLD_ID';
  FDataSet.RefreshSQL.Text := 'SELECT ID, N FROM AR WHERE ID = :OLD_ID';
  FDataSet.Open;
end;

procedure TArrayTests.DataSetElementAccess;
var
  Field: TField;
begin
  Insert(1, 'N', VarArrayOf([1, 2, 3]));
  OpenDataSet;
  Field := FDataSet.FieldByName('N');
  Assert.AreEqual(2, Integer(FDataSet.GetElementFromValue(Field, [2])));
  FDataSet.Edit;
  FDataSet.SetArrayElementValue(Field, 20, [2]);
  Assert.AreEqual(20, Integer(FDataSet.GetElementFromValue(Field, [2])));
  FDataSet.Post;
  Assert.AreEqual(1, Matches('N[1] = 1 AND N[2] = 20 AND N[3] = 3'));
end;

procedure TArrayTests.DataSetElementOfNullArray;
var
  Field: TField;
begin
  Prepare('INSERT INTO AR (ID) VALUES (1)');
  FQuery.ExecQuery;
  OpenDataSet;
  Field := FDataSet.FieldByName('N');
  Assert.IsTrue(VarIsNull(FDataSet.ArrayFieldValue(Field)));
  Assert.IsTrue(VarIsNull(FDataSet.GetElementFromValue(Field, [1])));
  FDataSet.Edit;
  FDataSet.SetArrayElementValue(Field, 5, [2]);
  FDataSet.Post;
  Assert.AreEqual(1, Matches('N[1] = 0 AND N[2] = 5 AND N[3] = 0'));
end;

procedure TArrayTests.DataSetNullValueClearsArray;
begin
  Insert(1, 'N', VarArrayOf([1, 2, 3]));
  OpenDataSet;
  FDataSet.Edit;
  FDataSet.SetArrayValue(FDataSet.FieldByName('N'), Null);
  FDataSet.Post;
  Assert.AreEqual(1, Matches('N IS NULL'));
end;

procedure TArrayTests.DataSetCancelKeepsArray;
var
  Field: TField;
begin
  Insert(1, 'N', VarArrayOf([1, 2, 3]));
  OpenDataSet;
  Field := FDataSet.FieldByName('N');
  FDataSet.Edit;
  FDataSet.SetArrayElementValue(Field, 100, [1]);
  FDataSet.Cancel;
  Assert.AreEqual(1, Integer(FDataSet.GetElementFromValue(Field, [1])));
  Assert.AreEqual(1, Matches('N[1] = 1'));
end;

procedure TArrayTests.ArrayObjectDescribesColumn;
var
  Arr: TFIBArray;
begin
  Transaction.StartTransaction;
  Arr := TFIBArray.Create(Database, Transaction, 'AR', 'M');
  try
    Assert.AreEqual('AR', Arr.TableName);
    Assert.AreEqual('M', Arr.FieldName);
    Assert.AreEqual(1, Arr.DimensionCount);
    Assert.AreEqual(1, Integer(Arr.Dimension[0].array_bound_lower));
    Assert.AreEqual(2, Integer(Arr.Dimension[0].array_bound_upper));
    Assert.IsTrue(Arr.ArrayType = ftBCD);
    Assert.AreEqual(2, Integer(Arr.Scale));
    Assert.AreEqual(8, Arr.ArraySize);
    Assert.IsTrue(Arr.Matches(Database, 'AR', 'M'));
    Assert.IsFalse(Arr.Matches(Database, 'AR', 'N'));
    Assert.WillRaiseDescendant(
      procedure
      var
        Bound: TISC_ARRAY_BOUND;
      begin
        Bound := Arr.Dimension[1];
      end, EFIBError);
  finally
    Arr.Free;
  end;
end;

procedure TArrayTests.ArrayObjectBuffer;
var
  Arr: TFIBArray;
  Buffer: TBytes;
  Value: Variant;
begin
  Transaction.StartTransaction;
  Arr := TFIBArray.Create(Database, Transaction, 'AR', 'N');
  try
    SetLength(Buffer, Arr.ArraySize);
    Arr.InitBuffer(PAnsiChar(Buffer));
    Arr.SetBufferElement(PAnsiChar(Buffer), [2], 42);
    Assert.AreEqual(0, Integer(Arr.GetBufferElement(PAnsiChar(Buffer), [1])));
    Assert.AreEqual(42, Integer(Arr.GetBufferElement(PAnsiChar(Buffer), [2])));
    Arr.VariantToBuffer(VarArrayOf([4, 5, 6]), PAnsiChar(Buffer));
    Value := Arr.BufferToVariant(PAnsiChar(Buffer));
    Assert.AreEqual(1, Integer(VarArrayLowBound(Value, 1)));
    Assert.AreEqual(6, Integer(Value[3]));
    Assert.WillRaiseDescendant(
      procedure
      begin
        Arr.CheckIndexes([0]);
      end, EFIBError);
  finally
    Arr.Free;
  end;
end;

procedure TArrayTests.ArrayObjectSlices;
var
  Arr: TFIBArray;
  Buffer: TBytes;
  ID: TISC_QUAD;
begin
  Insert(1, 'N', VarArrayOf([1, 2, 3]));
  ReadBack('N');
  Arr := TFIBArray.Create(Database, Transaction, 'AR', 'N');
  try
    SetLength(Buffer, Arr.ArraySize);
    ID := FQuery.FieldByName('N').AsQuad;
    Assert.AreEqual(Arr.ArraySize, Arr.GetSlice(@ID, PAnsiChar(Buffer), FQuery.DBHandle, FQuery.TRHandle));
    Assert.AreEqual(3, Integer(Arr.GetBufferElement(PAnsiChar(Buffer), [3])));

    Arr.SetBufferElement(PAnsiChar(Buffer), [3], 30);
    ID.gds_quad_high := 0;
    ID.gds_quad_low := 0;
    Arr.PutSlice(PAnsiChar(Buffer), ID, FQuery.DBHandle, FQuery.TRHandle);
    Assert.IsTrue((ID.gds_quad_high <> 0) or (ID.gds_quad_low <> 0));
  finally
    Arr.Free;
  end;
end;

procedure TArrayTests.ArrayObjectOfOtherColumnRaises;
begin
  Transaction.StartTransaction;
  Assert.WillRaiseDescendant(
    procedure
    begin
      TFIBArray.Create(Database, Transaction, 'AR', 'ID').Free;
    end, EFIBError);
  Assert.WillRaiseDescendant(
    procedure
    begin
      TFIBArray.Create(Database, Transaction, 'AR', 'NO_SUCH').Free;
    end, EFIBError);
end;

initialization
  TDUnitX.RegisterTestFixture(TArrayTests);

end.
