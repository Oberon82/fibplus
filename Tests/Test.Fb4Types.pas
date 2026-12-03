unit Test.Fb4Types;

// Firebird 4 types set in the server format (SetAsInt128, SetAsDec16/34, SetAsTimeTZ,
// SetAsTimeStampTZ), the special DECFLOAT values and time zones in TFIBDataSet

interface

uses
  DUnitX.TestFramework, Test.Support, FIBQuery, FIBDataSet;

type
  [TestFixture]
  TFb4TypeTests = class(TDatabaseTestCase)
  private
    FQuery: TFIBQuery;
    procedure Prepare(const SQL: string);
    // Rows of T that match the condition
    function Matches(const Condition: string): Integer;
    function NewDataSet: TFIBDataSet;
  public
    [Setup]
    procedure Setup; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    procedure Int128FromRaw;
    [Test]
    procedure Int128FromRawWithScale;
    [Test]
    procedure Dec16FromRaw;
    [Test]
    procedure Dec34FromRaw;
    [Test]
    procedure DecFloatSpecialValuesAsString;
    [Test]
    procedure DecFloatSpecialValuesFromRaw;
    [Test]
    procedure DecFloatSpecialValuesFromServer;
    [Test]
    procedure DecFloatNaNAsBcdRaises;
    [Test]
    procedure DecFloatSpecialValuesInDataSet;
    [Test]
    procedure DataSetCannotWriteInfinity;
    [Test]
    procedure TimeStampTZFromRaw;
    [Test]
    procedure TimeTZFromRaw;
    [Test]
    procedure RegionZoneByID;
    [Test]
    procedure SessionZoneIDWritesLocalTime;
    [Test]
    procedure DataSetReadsLocalTimeAndZone;
    [Test]
    procedure DataSetEditKeepsOffsetZone;
    [Test]
    procedure DataSetEditInRegionZone;
    [Test]
    procedure DataSetInsertUsesSessionZone;
    [Test]
    procedure DataSetTimeWithZone;
  end;

implementation

uses
  System.SysUtils, System.Variants, System.DateUtils, System.Math, Data.DB, Data.FmtBcd,
  ibase, FIB, FIBTypes, FIBDatabase;

const
  // TDateTime 0 (1899-12-30) as a Firebird date (days since 1858-11-17)
  FBDateDelta = 15018;
  TimeUnitsPerSecond = 10000;

function Decimal(const S: string): TFIBDecimal;
begin
  if not StrToFBDecimal(S, Result) then
    raise Exception.Create('not a number: ' + S);
end;

procedure TFb4TypeTests.Setup;
begin
  inherited;
  FQuery := TFIBQuery.Create(nil);
  FQuery.Database := Database;
  FQuery.Transaction := Transaction;
end;

procedure TFb4TypeTests.TearDown;
begin
  FreeAndNil(FQuery);
  inherited;
end;

procedure TFb4TypeTests.Prepare(const SQL: string);
begin
  if not Transaction.InTransaction then
    Transaction.StartTransaction;
  FQuery.Close;
  FQuery.SQL.Text := SQL;
end;

function TFb4TypeTests.Matches(const Condition: string): Integer;
begin
  Result := Database.QueryValue('SELECT COUNT(*) FROM T WHERE ' + Condition, 0, Transaction);
end;

function TFb4TypeTests.NewDataSet: TFIBDataSet;
begin
  if not Transaction.InTransaction then
    Transaction.StartTransaction;
  Result := TFIBDataSet.Create(nil);
  Result.Database := Database;
  Result.Transaction := Transaction;
  Result.UpdateTransaction := Transaction;
  Result.SelectSQL.Text := 'SELECT ID, V FROM T ORDER BY ID';
  Result.InsertSQL.Text := 'INSERT INTO T (ID, V) VALUES (:ID, :V)';
  Result.UpdateSQL.Text := 'UPDATE T SET V = :V WHERE ID = :OLD_ID';
  Result.RefreshSQL.Text := 'SELECT ID, V FROM T WHERE ID = :OLD_ID';
end;

procedure TFb4TypeTests.Int128FromRaw;
const
  MaxText = '170141183460469231731687303715884105727';
var
  Value: TFB_I128;
begin
  ExecSQL('CREATE TABLE T (V INT128)');
  Assert.IsTrue(FBDecimalToInt128(Decimal(MaxText), 0, Value));
  Prepare('INSERT INTO T (V) VALUES (:V)');
  FQuery.ParamByName('V').SetAsInt128(Value);
  FQuery.ExecQuery;
  Assert.AreEqual(1, Matches('V = ' + MaxText));

  Prepare('SELECT V FROM T');
  FQuery.ExecQuery;
  Assert.AreEqual(MaxText, FQuery.FieldByName('V').AsString);
end;

// The raw value is the unscaled integer, the scale comes with it
procedure TFb4TypeTests.Int128FromRawWithScale;
const
  Text = '-12345678901234567890123456789012.3456';
var
  Value: TFB_I128;
begin
  ExecSQL('CREATE TABLE T (V NUMERIC(38, 4))');
  Assert.IsTrue(FBDecimalToInt128(Decimal(Text), -4, Value));
  Prepare('INSERT INTO T (V) VALUES (:V)');
  FQuery.ParamByName('V').SetAsInt128(Value, -4);
  FQuery.ExecQuery;
  Assert.AreEqual(1, Matches('V = ' + Text));

  Prepare('SELECT V FROM T');
  FQuery.ExecQuery;
  Assert.AreEqual(Text, FQuery.FieldByName('V').AsString);
end;

procedure TFb4TypeTests.Dec16FromRaw;
var
  Value: TFB_DEC16;
begin
  ExecSQL('CREATE TABLE T (V DECFLOAT(16))');
  Assert.IsTrue(FBDecimalToDec16(Decimal('1234567890.123456'), Value));
  Prepare('INSERT INTO T (V) VALUES (:V)');
  FQuery.ParamByName('V').SetAsDec16(Value);
  FQuery.ExecQuery;
  Assert.AreEqual(1, Matches('V = 1234567890.123456'));

  Prepare('SELECT V FROM T');
  FQuery.ExecQuery;
  Assert.AreEqual('1234567890.123456', FQuery.FieldByName('V').AsString);
end;

procedure TFb4TypeTests.Dec34FromRaw;
const
  Text = '-1.234567890123456789012345678901234E+100';
var
  Value: TFB_DEC34;
begin
  ExecSQL('CREATE TABLE T (V DECFLOAT(34))');
  Assert.IsTrue(FBDecimalToDec34(Decimal(Text), Value));
  Prepare('INSERT INTO T (V) VALUES (:V)');
  FQuery.ParamByName('V').SetAsDec34(Value);
  FQuery.ExecQuery;
  Assert.AreEqual(1, Matches('V = CAST(''' + Text + ''' AS DECFLOAT(34))'));
end;

procedure TFb4TypeTests.DecFloatSpecialValuesAsString;
const
  Texts: array [1 .. 3] of string = ('NaN', 'Infinity', '-Infinity');
var
  I: Integer;
begin
  ExecSQL('CREATE TABLE T (ID INTEGER, V DECFLOAT(34))');
  Prepare('INSERT INTO T (ID, V) VALUES (:ID, :V)');
  for I := 1 to 3 do
  begin
    FQuery.ParamByName('ID').AsInteger := I;
    FQuery.ParamByName('V').AsString := Texts[I];
    FQuery.ExecQuery;
  end;
  for I := 1 to 3 do
    Assert.AreEqual(1, Matches(Format('ID = %d AND CAST(V AS VARCHAR(50)) = ''%s''', [I, Texts[I]])), Texts[I]);

  Prepare('SELECT V FROM T ORDER BY ID');
  FQuery.ExecQuery;
  Assert.AreEqual('NaN', FQuery.FieldByName('V').AsString);
  Assert.IsTrue(IsNan(FQuery.FieldByName('V').AsDouble), 'NaN as Double');
  FQuery.Next;
  Assert.AreEqual('Infinity', FQuery.FieldByName('V').AsString);
  Assert.IsTrue(IsInfinite(FQuery.FieldByName('V').AsDouble) and (FQuery.FieldByName('V').AsDouble > 0));
  FQuery.Next;
  Assert.AreEqual('-Infinity', FQuery.FieldByName('V').AsString);
  Assert.IsTrue(IsInfinite(FQuery.FieldByName('V').AsDouble) and (FQuery.FieldByName('V').AsDouble < 0));
end;

procedure TFb4TypeTests.DecFloatSpecialValuesFromRaw;
var
  Value16: TFB_DEC16;
  Value34: TFB_DEC34;
begin
  ExecSQL('CREATE TABLE T (A DECFLOAT(16), B DECFLOAT(34))');
  Assert.IsTrue(FBDecimalToDec16(Decimal('-Infinity'), Value16));
  Assert.IsTrue(FBDecimalToDec34(Decimal('NaN'), Value34));
  Prepare('INSERT INTO T (A, B) VALUES (:A, :B)');
  FQuery.ParamByName('A').SetAsDec16(Value16);
  FQuery.ParamByName('B').SetAsDec34(Value34);
  FQuery.ExecQuery;
  Assert.AreEqual(1, Matches('CAST(A AS VARCHAR(50)) = ''-Infinity'' AND CAST(B AS VARCHAR(50)) = ''NaN'''));
end;

// Values made by the server, not written by the client first
procedure TFb4TypeTests.DecFloatSpecialValuesFromServer;
begin
  Prepare('SELECT CAST(''NaN'' AS DECFLOAT(16)), CAST(''-Infinity'' AS DECFLOAT(34)), ' +
    'CAST(''sNaN'' AS DECFLOAT(34)) FROM RDB$DATABASE');
  FQuery.ExecQuery;
  Assert.AreEqual('NaN', FQuery.Fields[0].AsString);
  Assert.AreEqual('-Infinity', FQuery.Fields[1].AsString);
  Assert.AreEqual('sNaN', FQuery.Fields[2].AsString);
  Assert.IsTrue(IsNan(FQuery.Fields[2].AsDouble));
end;

// TBcd has no NaN
procedure TFb4TypeTests.DecFloatNaNAsBcdRaises;
begin
  Prepare('SELECT CAST(''NaN'' AS DECFLOAT(34)) FROM RDB$DATABASE');
  FQuery.ExecQuery;
  Assert.WillRaiseDescendant(
    procedure
    var
      Value: TBcd;
    begin
      Value := FQuery.Fields[0].AsBcd;
    end, EFIBError);
end;

procedure TFb4TypeTests.DecFloatSpecialValuesInDataSet;
var
  DataSet: TFIBDataSet;
begin
  ExecSQL('CREATE TABLE T (ID INTEGER NOT NULL PRIMARY KEY, V DECFLOAT(34))');
  ExecSQL('INSERT INTO T VALUES (1, ''NaN'')');
  ExecSQL('INSERT INTO T VALUES (2, ''-Infinity'')');
  ExecSQL('INSERT INTO T VALUES (3, 2.5)');
  DataSet := NewDataSet;
  try
    DataSet.Open;
    Assert.AreEqual('NaN', DataSet.FieldByName('V').AsString);
    Assert.IsFalse(DataSet.FieldByName('V').IsNull);
    Assert.IsTrue(IsNan(DataSet.FieldByName('V').AsFloat), 'NaN as Float');
    DataSet.Next;
    Assert.AreEqual('-Infinity', DataSet.FieldByName('V').AsString);
    Assert.IsTrue(IsInfinite(DataSet.FieldByName('V').AsFloat));
    DataSet.Next;
    Assert.AreEqual('2.5', DataSet.FieldByName('V').AsString);
    // the row of another column can still be changed
    DataSet.First;
    DataSet.Edit;
    DataSet.FieldByName('ID').AsInteger := 1;
    DataSet.Post;
    Assert.AreEqual(1, Matches('ID = 1 AND CAST(V AS VARCHAR(50)) = ''NaN'''));
  finally
    DataSet.Free;
  end;
end;

// The field keeps values in TBcd, which has no NaN and no Infinity
procedure TFb4TypeTests.DataSetCannotWriteInfinity;
var
  DataSet: TFIBDataSet;
begin
  ExecSQL('CREATE TABLE T (ID INTEGER NOT NULL PRIMARY KEY, V DECFLOAT(34))');
  ExecSQL('INSERT INTO T VALUES (1, 1)');
  DataSet := NewDataSet;
  try
    DataSet.Open;
    DataSet.Edit;
    Assert.WillRaiseDescendant(
      procedure
      begin
        DataSet.FieldByName('V').AsFloat := Infinity;
      end, EFIBError);
    DataSet.Cancel;
    Assert.AreEqual(1, Matches('V = 1'));
  finally
    DataSet.Free;
  end;
end;

procedure TFb4TypeTests.TimeStampTZFromRaw;
var
  Value: TISC_TIMESTAMP_TZ;
  UTC: TDateTime;
begin
  ExecSQL('CREATE TABLE T (V TIMESTAMP WITH TIME ZONE)');
  // 12:00 at +02:00
  UTC := EncodeDateTime(2024, 6, 15, 10, 0, 0, 0);
  Value.utc_timestamp.timestamp_date := Trunc(UTC) + FBDateDelta;
  Value.utc_timestamp.timestamp_time := 10 * 3600 * TimeUnitsPerSecond;
  Value.time_zone := FBOffsetToZoneID(120);
  Prepare('INSERT INTO T (V) VALUES (:V)');
  FQuery.ParamByName('V').SetAsTimeStampTZ(Value);
  FQuery.ExecQuery;
  Assert.AreEqual(1, Matches('V = CAST(''2024-06-15 12:00:00 +02:00'' AS TIMESTAMP WITH TIME ZONE)'));

  Prepare('SELECT V FROM T');
  FQuery.ExecQuery;
  Assert.AreEqual(120, Integer(FQuery.FieldByName('V').AsTimeZoneOffset));
  Assert.IsTrue(SameDateTime(UTC, FQuery.FieldByName('V').AsUTCDateTime));
end;

procedure TFb4TypeTests.TimeTZFromRaw;
var
  Value: TISC_TIME_TZ;
begin
  ExecSQL('CREATE TABLE T (V TIME WITH TIME ZONE)');
  // 12:30 at -03:00
  Value.utc_time := (15 * 3600 + 30 * 60) * TimeUnitsPerSecond;
  Value.time_zone := FBOffsetToZoneID(-180);
  Prepare('INSERT INTO T (V) VALUES (:V)');
  FQuery.ParamByName('V').SetAsTimeTZ(Value);
  FQuery.ExecQuery;
  Assert.AreEqual(1, Matches('V = CAST(''12:30:00 -03:00'' AS TIME WITH TIME ZONE)'));

  Prepare('SELECT V FROM T');
  FQuery.ExecQuery;
  Assert.AreEqual(-180, Integer(FQuery.FieldByName('V').AsTimeZoneOffset));
  Assert.AreEqual('12:30:00', FormatDateTime('hh":"nn":"ss', FQuery.FieldByName('V').AsDateTime));
end;

procedure TFb4TypeTests.RegionZoneByID;
var
  ZoneID: Word;
  Local: TDateTime;
begin
  Assert.IsTrue(FBTimeZoneIDByName('Europe/Riga', ZoneID));
  ExecSQL('CREATE TABLE T (V TIMESTAMP WITH TIME ZONE)');
  // winter time in Riga is UTC+2
  Local := EncodeDateTime(2024, 1, 15, 8, 45, 0, 0);
  Prepare('INSERT INTO T (V) VALUES (:V)');
  FQuery.ParamByName('V').SetAsDateTimeTZ(Local, ZoneID);
  FQuery.ExecQuery;
  Assert.AreEqual(1, Matches('V = CAST(''2024-01-15 08:45:00 Europe/Riga'' AS TIMESTAMP WITH TIME ZONE)'));

  Prepare('SELECT V FROM T');
  FQuery.ExecQuery;
  Assert.AreEqual(Integer(ZoneID), Integer(FQuery.FieldByName('V').AsTimeZoneID));
  Assert.AreEqual('Europe/Riga', FQuery.FieldByName('V').AsTimeZoneName);
  Assert.IsTrue(SameDateTime(Local, FQuery.FieldByName('V').AsDateTime));
end;

// The session zone takes the value as the local time of the attachment
procedure TFb4TypeTests.SessionZoneIDWritesLocalTime;
var
  Local: TDateTime;
begin
  ExecSQL('CREATE TABLE T (V TIMESTAMP WITH TIME ZONE)');
  Local := EncodeDateTime(2024, 3, 1, 9, 15, 0, 0);
  Prepare('INSERT INTO T (V) VALUES (:V)');
  FQuery.ParamByName('V').SetAsDateTimeTZ(Local, FBSessionZoneID);
  FQuery.ExecQuery;
  Assert.AreEqual(1, Matches('V = CAST(''2024-03-01 09:15:00'' AS TIMESTAMP WITH TIME ZONE)'));
end;

procedure TFb4TypeTests.DataSetReadsLocalTimeAndZone;
var
  DataSet: TFIBDataSet;
  ZoneID: Word;
  ExtOffset: SmallInt;
begin
  ExecSQL('CREATE TABLE T (ID INTEGER NOT NULL PRIMARY KEY, V TIMESTAMP WITH TIME ZONE)');
  ExecSQL('INSERT INTO T VALUES (1, ''2024-06-15 12:00:00 +02:00'')');
  ExecSQL('INSERT INTO T VALUES (2, NULL)');
  DataSet := NewDataSet;
  try
    DataSet.Open;
    Assert.AreEqual(Ord(ftDateTime), Ord(DataSet.FieldByName('V').DataType));
    Assert.IsTrue(SameDateTime(EncodeDateTime(2024, 6, 15, 12, 0, 0, 0), DataSet.FieldByName('V').AsDateTime));
    Assert.IsTrue(DataSet.TimeZoneFieldZone(DataSet.FieldByName('V'), False, ZoneID, ExtOffset));
    Assert.AreEqual(120, FBZoneIDToOffset(ZoneID));
    DataSet.Next;
    Assert.IsTrue(DataSet.FieldByName('V').IsNull);
    Assert.IsFalse(DataSet.TimeZoneFieldZone(DataSet.FieldByName('V'), False, ZoneID, ExtOffset));
  finally
    DataSet.Free;
  end;
end;

procedure TFb4TypeTests.DataSetEditKeepsOffsetZone;
var
  DataSet: TFIBDataSet;
begin
  ExecSQL('CREATE TABLE T (ID INTEGER NOT NULL PRIMARY KEY, V TIMESTAMP WITH TIME ZONE)');
  ExecSQL('INSERT INTO T VALUES (1, ''2024-06-15 12:00:00 +02:00'')');
  DataSet := NewDataSet;
  try
    DataSet.Open;
    DataSet.Edit;
    DataSet.FieldByName('V').AsDateTime := EncodeDateTime(2024, 6, 15, 13, 30, 0, 0);
    DataSet.Post;
    Assert.AreEqual(1, Matches('V = CAST(''2024-06-15 13:30:00 +02:00'' AS TIMESTAMP WITH TIME ZONE) ' +
      'AND EXTRACT(TIMEZONE_HOUR FROM V) = 2'));
    Assert.IsTrue(SameDateTime(EncodeDateTime(2024, 6, 15, 13, 30, 0, 0), DataSet.FieldByName('V').AsDateTime));
  finally
    DataSet.Free;
  end;
end;

// The local time is kept, the server finds the offset of the new date (winter time)
procedure TFb4TypeTests.DataSetEditInRegionZone;
var
  DataSet: TFIBDataSet;
begin
  ExecSQL('CREATE TABLE T (ID INTEGER NOT NULL PRIMARY KEY, V TIMESTAMP WITH TIME ZONE)');
  ExecSQL('INSERT INTO T VALUES (1, ''2024-06-15 12:00:00 Europe/Riga'')');
  DataSet := NewDataSet;
  try
    DataSet.Open;
    DataSet.Edit;
    DataSet.FieldByName('V').AsDateTime := EncodeDateTime(2024, 12, 15, 12, 0, 0, 0);
    DataSet.Post;
    Assert.AreEqual(1, Matches('V = CAST(''2024-12-15 12:00:00 Europe/Riga'' AS TIMESTAMP WITH TIME ZONE) ' +
      'AND EXTRACT(TIMEZONE_HOUR FROM V) = 2'));
    DataSet.Refresh;
    Assert.IsTrue(SameDateTime(EncodeDateTime(2024, 12, 15, 12, 0, 0, 0), DataSet.FieldByName('V').AsDateTime));
  finally
    DataSet.Free;
  end;
end;

procedure TFb4TypeTests.DataSetInsertUsesSessionZone;
var
  DataSet: TFIBDataSet;
begin
  ExecSQL('CREATE TABLE T (ID INTEGER NOT NULL PRIMARY KEY, V TIMESTAMP WITH TIME ZONE)');
  DataSet := NewDataSet;
  try
    DataSet.Open;
    DataSet.Append;
    DataSet.FieldByName('ID').AsInteger := 1;
    DataSet.FieldByName('V').AsDateTime := EncodeDateTime(2024, 1, 10, 10, 0, 0, 0);
    DataSet.Post;
    Assert.AreEqual(1, Matches('V = CAST(''2024-01-10 10:00:00'' AS TIMESTAMP WITH TIME ZONE)'));
    Assert.IsTrue(SameDateTime(EncodeDateTime(2024, 1, 10, 10, 0, 0, 0), DataSet.FieldByName('V').AsDateTime));
  finally
    DataSet.Free;
  end;
end;

procedure TFb4TypeTests.DataSetTimeWithZone;
var
  DataSet: TFIBDataSet;
begin
  ExecSQL('CREATE TABLE T (ID INTEGER NOT NULL PRIMARY KEY, V TIME WITH TIME ZONE)');
  ExecSQL('INSERT INTO T VALUES (1, ''12:30:00 +02:00'')');
  DataSet := NewDataSet;
  try
    DataSet.Open;
    Assert.AreEqual(Ord(ftTime), Ord(DataSet.FieldByName('V').DataType));
    Assert.AreEqual('12:30:00', FormatDateTime('hh":"nn":"ss', DataSet.FieldByName('V').AsDateTime));
    DataSet.Edit;
    DataSet.FieldByName('V').AsDateTime := EncodeTime(14, 0, 0, 0);
    DataSet.Post;
    Assert.AreEqual(1, Matches('V = CAST(''14:00:00 +02:00'' AS TIME WITH TIME ZONE)'));
  finally
    DataSet.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TFb4TypeTests);

end.
