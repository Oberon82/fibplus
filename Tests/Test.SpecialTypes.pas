unit Test.SpecialTypes;

// Types and values that do not fit the table of Test.TypeCases

interface

uses
  DUnitX.TestFramework, Test.Support, FIBQuery;

type
  [TestFixture]
  TSpecialTypeTests = class(TDatabaseTestCase)
  private
    FQuery: TFIBQuery;
    procedure Prepare(const SQL: string);
    // Rows of T that match the condition
    function Matches(const Condition: string): Integer;
    procedure CreateArrayTable;
  public
    [Setup]
    procedure Setup; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    procedure ArrayThroughQuery;
    [Test]
    procedure TwoDimensionArrayThroughQuery;
    [Test]
    procedure ArrayThroughDataSet;
    [Test]
    procedure TimestampWithOffset;
    [Test]
    procedure TimestampWithRegion;
    [Test]
    procedure TimeWithOffset;
    [Test]
    procedure LongVarChar;
    [Test]
    procedure LargeTextBlob;
    [Test]
    procedure LargeBinaryBlob;
    [Test]
    procedure EmptyStringIsNotNull;
    [Test]
    procedure CurrencyAndExtendedAccessors;
    [Test]
    procedure ValueAsVariant;
  end;

implementation

uses
  System.SysUtils, System.Classes, System.Variants, System.DateUtils, System.Math, Data.DB, FIBDataSet;

procedure TSpecialTypeTests.Setup;
begin
  inherited;
  FQuery := TFIBQuery.Create(nil);
  FQuery.Database := Database;
  FQuery.Transaction := Transaction;
end;

procedure TSpecialTypeTests.TearDown;
begin
  FreeAndNil(FQuery);
  inherited;
end;

procedure TSpecialTypeTests.Prepare(const SQL: string);
begin
  if not Transaction.InTransaction then
    Transaction.StartTransaction;
  FQuery.Close;
  FQuery.SQL.Text := SQL;
end;

function TSpecialTypeTests.Matches(const Condition: string): Integer;
begin
  Result := Database.QueryValue('SELECT COUNT(*) FROM T WHERE ' + Condition, 0, Transaction);
end;

procedure TSpecialTypeTests.CreateArrayTable;
begin
  ExecSQL('CREATE TABLE T (ID INTEGER NOT NULL PRIMARY KEY, N INTEGER [1:3], S VARCHAR(10) [0:1, 1:2])');
end;

procedure TSpecialTypeTests.ArrayThroughQuery;
var
  Value, Read: Variant;
  I: Integer;
begin
  CreateArrayTable;
  Value := VarArrayCreate([1, 3], varVariant);
  for I := 1 to 3 do
    Value[I] := I * 10;
  Prepare('INSERT INTO T (ID, N) VALUES (1, :N)');
  FQuery.ParamByName('N').AsVariant := Value;
  FQuery.ExecQuery;
  Assert.AreEqual(1, Matches('N[1] = 10 AND N[2] = 20 AND N[3] = 30'));

  Prepare('SELECT N FROM T');
  FQuery.ExecQuery;
  Read := FQuery.FieldByName('N').AsVariant;
  Assert.AreEqual(20, Integer(Read[2]));
  Assert.AreEqual(30, Integer(FQuery.FieldByName('N').GetArrayElement([3])));

  Value[2] := 25;
  Prepare('UPDATE T SET N = :N WHERE ID = 1');
  FQuery.ParamByName('N').AsVariant := Value;
  FQuery.ExecQuery;
  Assert.AreEqual(1, Matches('N[2] = 25'));
end;

procedure TSpecialTypeTests.TwoDimensionArrayThroughQuery;
var
  Value, Read: Variant;
  I, J: Integer;
begin
  CreateArrayTable;
  Value := VarArrayCreate([0, 1, 1, 2], varVariant);
  for I := 0 to 1 do
    for J := 1 to 2 do
      Value[I, J] := Format('%d-%d', [I, J]);
  Prepare('INSERT INTO T (ID, S) VALUES (1, :S)');
  FQuery.ParamByName('S').AsVariant := Value;
  FQuery.ExecQuery;
  Assert.AreEqual(1, Matches('S[0, 1] = ''0-1'' AND S[1, 2] = ''1-2'''));

  Prepare('SELECT S FROM T');
  FQuery.ExecQuery;
  Read := FQuery.FieldByName('S').AsVariant;
  Assert.AreEqual('1-1', Trim(VarToStr(Read[1, 1])));
end;

procedure TSpecialTypeTests.ArrayThroughDataSet;
var
  DataSet: TFIBDataSet;
  Value: Variant;
  I: Integer;
begin
  CreateArrayTable;
  Transaction.StartTransaction;
  Value := VarArrayCreate([1, 3], varVariant);
  for I := 1 to 3 do
    Value[I] := I;
  DataSet := TFIBDataSet.Create(nil);
  try
    DataSet.Database := Database;
    DataSet.Transaction := Transaction;
    DataSet.UpdateTransaction := Transaction;
    DataSet.SelectSQL.Text := 'SELECT ID, N FROM T';
    DataSet.InsertSQL.Text := 'INSERT INTO T (ID, N) VALUES (:ID, :N)';
    DataSet.UpdateSQL.Text := 'UPDATE T SET N = :N WHERE ID = :OLD_ID';
    DataSet.RefreshSQL.Text := 'SELECT ID, N FROM T WHERE ID = :OLD_ID';
    DataSet.Open;

    DataSet.Append;
    DataSet.FieldByName('ID').AsInteger := 1;
    DataSet.SetArrayValue(DataSet.FieldByName('N'), Value);
    DataSet.Post;
    Assert.AreEqual(1, Matches('N[1] = 1 AND N[3] = 3'));
    Assert.AreEqual(2, Integer(DataSet.ArrayFieldValue(DataSet.FieldByName('N'))[2]));

    Value[3] := 33;
    DataSet.Edit;
    DataSet.SetArrayValue(DataSet.FieldByName('N'), Value);
    DataSet.Post;
    Assert.AreEqual(1, Matches('N[3] = 33'));
  finally
    DataSet.Free;
  end;
end;

procedure TSpecialTypeTests.TimestampWithOffset;
var
  Local: TDateTime;
begin
  ExecSQL('CREATE TABLE T (V TIMESTAMP WITH TIME ZONE)');
  Local := EncodeDateTime(2024, 6, 15, 12, 0, 0, 0);
  Prepare('INSERT INTO T (V) VALUES (:V)');
  FQuery.ParamByName('V').SetAsDateTimeTZ(Local, '+02:00');
  FQuery.ExecQuery;
  Assert.AreEqual(1, Matches('V = CAST(''2024-06-15 12:00:00 +02:00'' AS TIMESTAMP WITH TIME ZONE)'));

  Prepare('SELECT V FROM T');
  FQuery.ExecQuery;
  Assert.IsTrue(SameDateTime(Local, FQuery.FieldByName('V').AsDateTime));
  Assert.IsTrue(SameDateTime(IncHour(Local, -2), FQuery.FieldByName('V').AsUTCDateTime));
  Assert.AreEqual(120, Integer(FQuery.FieldByName('V').AsTimeZoneOffset));
end;

procedure TSpecialTypeTests.TimestampWithRegion;
var
  Local: TDateTime;
begin
  ExecSQL('CREATE TABLE T (V TIMESTAMP WITH TIME ZONE)');
  // summer time in Riga is UTC+3
  Local := EncodeDateTime(2024, 6, 15, 12, 0, 0, 0);
  Prepare('INSERT INTO T (V) VALUES (:V)');
  FQuery.ParamByName('V').SetAsDateTimeTZ(Local, 'Europe/Riga');
  FQuery.ExecQuery;

  Prepare('SELECT V FROM T');
  FQuery.ExecQuery;
  Assert.AreEqual('Europe/Riga', FQuery.FieldByName('V').AsTimeZoneName);
  Assert.IsTrue(SameDateTime(IncHour(Local, -3), FQuery.FieldByName('V').AsUTCDateTime));
end;

procedure TSpecialTypeTests.TimeWithOffset;
begin
  ExecSQL('CREATE TABLE T (V TIME WITH TIME ZONE)');
  Prepare('INSERT INTO T (V) VALUES (:V)');
  FQuery.ParamByName('V').SetAsDateTimeTZ(EncodeTime(12, 30, 0, 0), '+02:00');
  FQuery.ExecQuery;
  Assert.AreEqual(1, Matches('V = CAST(''12:30:00 +02:00'' AS TIME WITH TIME ZONE)'));

  Prepare('SELECT V FROM T');
  FQuery.ExecQuery;
  Assert.AreEqual('12:30:00', FormatDateTime('hh":"nn":"ss', FQuery.FieldByName('V').AsDateTime));
  Assert.AreEqual(120, Integer(FQuery.FieldByName('V').AsTimeZoneOffset));
end;

procedure TSpecialTypeTests.LongVarChar;
var
  Value: string;
begin
  ExecSQL('CREATE TABLE T (V VARCHAR(8000))');
  Value := StringOfChar(#$0101, 8000);
  Prepare('INSERT INTO T (V) VALUES (:V)');
  FQuery.ParamByName('V').AsString := Value;
  FQuery.ExecQuery;
  Assert.AreEqual(1, Matches('CHAR_LENGTH(V) = 8000'));

  Prepare('SELECT V FROM T');
  FQuery.ExecQuery;
  Assert.IsTrue(Value = FQuery.FieldByName('V').AsString);
end;

procedure TSpecialTypeTests.LargeTextBlob;
var
  Value: string;
begin
  ExecSQL('CREATE TABLE T (V BLOB SUB_TYPE TEXT)');
  // more than one segment and more than a VARCHAR can hold
  Value := StringOfChar(#$0101, 500000) + 'end';
  Prepare('INSERT INTO T (V) VALUES (:V)');
  FQuery.ParamByName('V').AsString := Value;
  FQuery.ExecQuery;
  Assert.AreEqual(1, Matches('CHAR_LENGTH(V) = 500003'));

  Prepare('SELECT V FROM T');
  FQuery.ExecQuery;
  Assert.IsTrue(Value = FQuery.FieldByName('V').AsString);
end;

procedure TSpecialTypeTests.LargeBinaryBlob;
var
  Source, Target: TMemoryStream;
  I: Integer;
  B: Byte;
begin
  ExecSQL('CREATE TABLE T (V BLOB SUB_TYPE BINARY)');
  Source := TMemoryStream.Create;
  Target := TMemoryStream.Create;
  try
    for I := 0 to 300000 do
    begin
      B := Byte(I);
      Source.WriteBuffer(B, 1);
    end;
    Source.Position := 0;
    Prepare('INSERT INTO T (V) VALUES (:V)');
    FQuery.ParamByName('V').LoadFromStream(Source);
    FQuery.ExecQuery;
    Assert.AreEqual(1, Matches('OCTET_LENGTH(V) = 300001'));

    Prepare('SELECT V FROM T');
    FQuery.ExecQuery;
    FQuery.FieldByName('V').SaveToStream(Target);
    Assert.AreEqual(Source.Size, Target.Size);
    Assert.IsTrue(CompareMem(Source.Memory, Target.Memory, Source.Size));
  finally
    Source.Free;
    Target.Free;
  end;
end;

procedure TSpecialTypeTests.EmptyStringIsNotNull;
begin
  ExecSQL('CREATE TABLE T (V VARCHAR(10))');
  Prepare('INSERT INTO T (V) VALUES (:V)');
  FQuery.ParamByName('V').AsString := '';
  FQuery.ExecQuery;
  Assert.AreEqual(1, Matches('V = '''' AND V IS NOT NULL'));

  Prepare('SELECT V FROM T');
  FQuery.ExecQuery;
  Assert.IsFalse(FQuery.FieldByName('V').IsNull);
  Assert.AreEqual('', FQuery.FieldByName('V').AsString);
end;

procedure TSpecialTypeTests.CurrencyAndExtendedAccessors;
var
  Value: Currency;
begin
  ExecSQL('CREATE TABLE T (C NUMERIC(18,4), E NUMERIC(18,2))');
  Value := 1234567.8901;
  Prepare('INSERT INTO T (C, E) VALUES (:C, :E)');
  FQuery.ParamByName('C').AsCurrency := Value;
  FQuery.ParamByName('E').AsExtended := 1234.5;
  FQuery.ExecQuery;
  Assert.AreEqual(1, Matches('C = 1234567.8901 AND E = 1234.50'));

  Prepare('SELECT C, E FROM T');
  FQuery.ExecQuery;
  Assert.IsTrue(Value = FQuery.FieldByName('C').AsCurrency,
    'AsCurrency: ' + CurrToStr(FQuery.FieldByName('C').AsCurrency));
  // a scaled integer converted to a floating point value is not exact
  Assert.IsTrue(SameValue(FQuery.FieldByName('E').AsExtended, 1234.5, 1E-9),
    'AsExtended: ' + FloatToStr(FQuery.FieldByName('E').AsExtended));
end;

procedure TSpecialTypeTests.ValueAsVariant;
begin
  ExecSQL('CREATE TABLE T (I INTEGER, S VARCHAR(10), D DOUBLE PRECISION, B BOOLEAN)');
  Prepare('INSERT INTO T (I, S, D, B) VALUES (:I, :S, :D, :B)');
  FQuery.ParamByName('I').Value := 7;
  FQuery.ParamByName('S').Value := 'seven';
  FQuery.ParamByName('D').Value := 7.5;
  FQuery.ParamByName('B').Value := True;
  FQuery.ExecQuery;
  Assert.AreEqual(1, Matches('I = 7 AND S = ''seven'' AND D = 7.5 AND B IS TRUE'));

  Prepare('SELECT I, S, D, B FROM T');
  FQuery.ExecQuery;
  Assert.AreEqual(7, Integer(FQuery.FieldByName('I').Value));
  Assert.AreEqual('seven', VarToStr(FQuery.FieldByName('S').Value));
  Assert.IsTrue(Boolean(FQuery.FieldByName('B').Value));
end;

initialization
  TDUnitX.RegisterTestFixture(TSpecialTypeTests);

end.
