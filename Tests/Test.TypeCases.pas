unit Test.TypeCases;

// Every column type with two values, and how to pass, read and write each of them

interface

uses
  FIBQuery, Data.DB;

type
  TValueKind = (vkInteger, vkInt64, vkBcd, vkSingle, vkDouble, vkBoolean, vkDate, vkTime, vkTimestamp,
    vkChar, vkString, vkBlobText, vkBlob, vkOctets, vkGuid);

  // Values are texts: numbers with a point, dates as yyyy-mm-dd hh:nn:ss.zzz, binary data in hex
  TTypeCase = record
    Key: string;
    SQLType: string;
    Kind: TValueKind;
    First: string;
    Second: string;
  end;

function TypeCase(const Key: string): TTypeCase;
// The value written in SQL, so the server can compare it without any FIBPlus conversion
function SqlLiteral(const C: TTypeCase; const Value: string): string;

procedure SetParam(Param: TFIBXSQLVAR; const C: TTypeCase; const Value: string);
procedure CheckColumn(Column: TFIBXSQLVAR; const C: TTypeCase; const Expected: string);

procedure SetField(Field: TField; const C: TTypeCase; const Value: string);
procedure CheckField(Field: TField; const C: TTypeCase; const Expected: string);

implementation

uses
  System.SysUtils, System.Classes, System.DateUtils, System.Math, Data.FmtBcd, DUnitX.TestFramework,
  FIBDataSet, FIBPlatforms;

const
  Cases: array [0 .. 26] of TTypeCase = (
    (Key: 'smallint'; SQLType: 'SMALLINT'; Kind: vkInteger;
      First: '-32768';
      Second: '32767'),
    (Key: 'integer'; SQLType: 'INTEGER'; Kind: vkInteger;
      First: '-2147483648';
      Second: '2147483647'),
    (Key: 'bigint'; SQLType: 'BIGINT'; Kind: vkInt64;
      First: '-9223372036854775808';
      Second: '9223372036854775807'),
    (Key: 'int128'; SQLType: 'INT128'; Kind: vkBcd;
      First: '-170141183460469231731687303715884105728';
      Second: '170141183460469231731687303715884105727'),
    (Key: 'numeric4_2'; SQLType: 'NUMERIC(4,2)'; Kind: vkBcd;
      First: '-12.34';
      Second: '99.99'),
    (Key: 'numeric9_3'; SQLType: 'NUMERIC(9,3)'; Kind: vkBcd;
      First: '-123456.789';
      Second: '0.001'),
    (Key: 'numeric18_4'; SQLType: 'NUMERIC(18,4)'; Kind: vkBcd;
      First: '-12345678901234.5678';
      Second: '99999999999999.9999'),
    (Key: 'decimal18_6'; SQLType: 'DECIMAL(18,6)'; Kind: vkBcd;
      First: '123456789012.345678';
      Second: '-0.000001'),
    (Key: 'numeric38_10'; SQLType: 'NUMERIC(38,10)'; Kind: vkBcd;
      First: '1234567890123456789012345678.0123456789';
      Second: '-0.0000000001'),
    (Key: 'decfloat16'; SQLType: 'DECFLOAT(16)'; Kind: vkBcd;
      First: '1234567.890123456';
      Second: '-0.5'),
    (Key: 'decfloat34'; SQLType: 'DECFLOAT(34)'; Kind: vkBcd;
      First: '12345678901234567890.12345678901234';
      Second: '-7'),
    (Key: 'float'; SQLType: 'FLOAT'; Kind: vkSingle;
      First: '1.5';
      Second: '-2.25'),
    (Key: 'double'; SQLType: 'DOUBLE PRECISION'; Kind: vkDouble;
      First: '1234567.890625';
      Second: '-2.5E-300'),
    (Key: 'boolean'; SQLType: 'BOOLEAN'; Kind: vkBoolean;
      First: 'TRUE';
      Second: 'FALSE'),
    (Key: 'date'; SQLType: 'DATE'; Kind: vkDate;
      First: '2024-02-29';
      Second: '1850-03-15'),
    (Key: 'time'; SQLType: 'TIME'; Kind: vkTime;
      First: '13:45:30.123';
      Second: '00:00:00.000'),
    (Key: 'timestamp'; SQLType: 'TIMESTAMP'; Kind: vkTimestamp;
      First: '2024-02-29 13:45:30.123';
      Second: '1850-03-15 23:59:59.999'),
    (Key: 'char'; SQLType: 'CHAR(10)'; Kind: vkChar;
      First: 'abc';
      Second: 'O''Brien'),
    (Key: 'varchar'; SQLType: 'VARCHAR(40)'; Kind: vkString;
      First: 'Hello, World';
      Second: '  two spaces'),
    (Key: 'varchar_unicode'; SQLType: 'VARCHAR(40)'; Kind: vkString;
      First: #$0100#$010D#$0113#$0161#$017E' '#$0416#$044F;
      Second: 'smile '#$D83D#$DE00),
    (Key: 'varchar_win1257'; SQLType: 'VARCHAR(40) CHARACTER SET WIN1257'; Kind: vkString;
      First: #$0101#$010D#$0113#$0123#$012B#$0137#$013C#$0146#$0161#$016B#$017E;
      Second: 'abc'),
    (Key: 'blob_text'; SQLType: 'BLOB SUB_TYPE TEXT'; Kind: vkBlobText;
      First: 'text in a blob';
      Second: #$0100#$010D#$0113#$0161#$017E' '#$0416#$044F),
    (Key: 'blob_binary'; SQLType: 'BLOB SUB_TYPE BINARY'; Kind: vkBlob;
      First: '00FF10800D0A00';
      Second: 'DEADBEEF'),
    (Key: 'char_octets'; SQLType: 'CHAR(4) CHARACTER SET OCTETS'; Kind: vkOctets;
      First: '00FF1080';
      Second: '41424344'),
    (Key: 'binary'; SQLType: 'BINARY(4)'; Kind: vkOctets;
      First: '01000200';
      Second: 'FFFFFFFF'),
    (Key: 'varbinary'; SQLType: 'VARBINARY(10)'; Kind: vkOctets;
      First: '00FF10';
      Second: '0102030405060708090A'),
    (Key: 'guid'; SQLType: 'CHAR(16) CHARACTER SET OCTETS'; Kind: vkGuid;
      First: '4E46EF02-B207-4C8E-A41A-2FBCA07C11F9';
      Second: '00000000-0000-0000-0000-000000000001'));

function TypeCase(const Key: string): TTypeCase;
var
  C: TTypeCase;
begin
  for C in Cases do
    if SameText(C.Key, Key) then
      Exit(C);
  raise Exception.Create('Unknown type case ' + Key);
end;

// FIBPlus stores a GUID as the bytes of TGUID in memory; CHAR_TO_UUID orders
// the first three groups the other way round
function GuidLiteral(const Value: string): string;
var
  Guid: TGUID;
  Bytes: array [0 .. SizeOf(TGUID) - 1] of Byte absolute Guid;
  i: Integer;
begin
  Guid := StringToGUID('{' + Value + '}');
  Result := 'x''';
  for i := 0 to High(Bytes) do
    Result := Result + IntToHex(Bytes[i], 2);
  Result := Result + '''';
end;

function SqlLiteral(const C: TTypeCase; const Value: string): string;
begin
  case C.Kind of
    vkChar, vkString, vkBlobText:
      Result := QuotedStr(Value);
    vkBoolean:
      Result := Value;
    vkBlob, vkOctets:
      Result := 'x' + QuotedStr(Value);
    vkGuid:
      Result := GuidLiteral(Value);
  else
    Result := 'CAST(' + QuotedStr(Value) + ' AS ' + C.SQLType + ')';
  end;
end;

function Number: TFormatSettings;
begin
  Result := TFormatSettings.Invariant;
end;

function ToDateTime(Kind: TValueKind; const Value: string): TDateTime;

  function Part(Start, Count: Integer): Word;
  begin
    Result := StrToInt(Copy(Value, Start, Count));
  end;

begin
  case Kind of
    vkDate:
      Result := EncodeDate(Part(1, 4), Part(6, 2), Part(9, 2));
    vkTime:
      Result := EncodeTime(Part(1, 2), Part(4, 2), Part(7, 2), Part(10, 3));
  else
    Result := EncodeDateTime(Part(1, 4), Part(6, 2), Part(9, 2), Part(12, 2), Part(15, 2), Part(18, 2), Part(21, 3));
  end;
end;

function DateText(Kind: TValueKind; Value: TDateTime): string;
const
  Formats: array [vkDate .. vkTimestamp] of string = ('yyyy-mm-dd', 'hh:nn:ss.zzz', 'yyyy-mm-dd hh:nn:ss.zzz');
begin
  Result := FormatDateTime(Formats[Kind], Value, Number);
end;

function HexToRaw(const Hex: string): RawByteString;
var
  I: Integer;
begin
  SetLength(Result, Length(Hex) div 2);
  for I := 1 to Length(Result) do
    Result[I] := AnsiChar(StrToInt('$' + Copy(Hex, 2 * I - 1, 2)));
end;

function BytesToHex(P: PByte; Count: Integer): string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to Count - 1 do
    Result := Result + IntToHex(P[I], 2);
end;

function RawToHex(const Value: RawByteString): string;
begin
  Result := BytesToHex(PByte(PAnsiChar(Value)), Length(Value));
end;

function StreamToHex(Stream: TBytesStream): string;
begin
  Result := BytesToHex(PByte(Stream.Memory), Stream.Size);
end;

function HexStream(const Hex: string): TBytesStream;
var
  Raw: RawByteString;
begin
  Raw := HexToRaw(Hex);
  Result := TBytesStream.Create;
  if Raw <> '' then
    Result.WriteBuffer(PAnsiChar(Raw)^, Length(Raw));
  Result.Position := 0;
end;

procedure CheckText(const Expected, Actual: string);
begin
  // exact, case sensitive
  Assert.IsTrue(Expected = Actual, Format('expected [%s] but got [%s]', [Expected, Actual]));
end;

procedure CheckBcd(const Expected: string; const Actual: TBcd);
begin
  Assert.IsTrue(BcdCompare(StrToBcd(Expected, Number), Actual) = 0,
    Format('expected %s but got %s', [Expected, BcdToStr(Actual, Number)]));
end;

procedure CheckSingle(const Expected: string; Actual: Single);
var
  Value: Single;
begin
  Value := StrToFloat(Expected, Number);
  Assert.IsTrue(Value = Actual, Format('expected %s but got %g', [Expected, Actual]));
end;

procedure CheckDouble(const Expected: string; Actual: Double);
var
  Value: Double;
begin
  Value := StrToFloat(Expected, Number);
  Assert.IsTrue(Value = Actual, Format('expected %s but got %g', [Expected, Actual]));
end;

procedure SetParam(Param: TFIBXSQLVAR; const C: TTypeCase; const Value: string);
var
  Stream: TBytesStream;
begin
  case C.Kind of
    vkInteger: Param.AsInteger := StrToInt(Value);
    vkInt64: Param.AsInt64 := StrToInt64(Value);
    vkBcd: Param.AsBcd := StrToBcd(Value, Number);
    vkSingle: Param.AsSingle := StrToFloat(Value, Number);
    vkDouble: Param.AsDouble := StrToFloat(Value, Number);
    vkBoolean: Param.AsBoolean := SameText(Value, 'TRUE');
    vkDate: Param.AsDate := ToDateTime(C.Kind, Value);
    vkTime: Param.AsTime := ToDateTime(C.Kind, Value);
    vkTimestamp: Param.AsDateTime := ToDateTime(C.Kind, Value);
    vkChar, vkString, vkBlobText: Param.AsString := Value;
    vkOctets: Param.AsAnsiString := AnsiString(HexToRaw(Value));
    vkGuid: Param.AsGuid := StringToGUID('{' + Value + '}');
    vkBlob:
      begin
        Stream := HexStream(Value);
        try
          Param.LoadFromStream(Stream);
        finally
          Stream.Free;
        end;
      end;
  end;
end;

procedure CheckColumn(Column: TFIBXSQLVAR; const C: TTypeCase; const Expected: string);
var
  Stream: TBytesStream;
begin
  Assert.IsFalse(Column.IsNull, 'the column is null');
  case C.Kind of
    vkInteger: Assert.AreEqual(StrToInt(Expected), Integer(Column.AsInteger));
    vkInt64: Assert.AreEqual(StrToInt64(Expected), Int64(Column.AsInt64));
    vkBcd: CheckBcd(Expected, Column.AsBcd);
    vkSingle: CheckSingle(Expected, Column.AsSingle);
    vkDouble: CheckDouble(Expected, Column.AsDouble);
    vkBoolean: Assert.AreEqual(SameText(Expected, 'TRUE'), Boolean(Column.AsBoolean));
    vkDate, vkTime, vkTimestamp: CheckText(Expected, DateText(C.Kind, Column.AsDateTime));
    // CHAR comes padded with blanks
    vkChar: CheckText(Expected, TrimRight(Column.AsString));
    vkString, vkBlobText: CheckText(Expected, Column.AsString);
    vkOctets: CheckText(Expected, RawToHex(RawByteString(Column.AsAnsiString)));
    vkGuid: CheckText('{' + Expected + '}', GUIDToString(Column.AsGuid));
    vkBlob:
      begin
        Stream := TBytesStream.Create;
        try
          Column.SaveToStream(Stream);
          CheckText(Expected, StreamToHex(Stream));
        finally
          Stream.Free;
        end;
      end;
  end;
end;

procedure SetField(Field: TField; const C: TTypeCase; const Value: string);
var
  Stream: TBytesStream;
begin
  case C.Kind of
    vkInteger: Field.AsInteger := StrToInt(Value);
    vkInt64, vkBcd:
      if Field is TFloatField then
        Field.AsFloat := StrToFloat(Value, Number)
      else
        Field.AsBCD := StrToBcd(Value, Number);
    vkSingle, vkDouble: Field.AsFloat := StrToFloat(Value, Number);
    vkBoolean: Field.AsBoolean := SameText(Value, 'TRUE');
    vkDate, vkTime, vkTimestamp: Field.AsDateTime := ToDateTime(C.Kind, Value);
    vkChar, vkString, vkBlobText: Field.AsString := Value;
    vkOctets: (Field as TFIBStringField).AsOctetsData := FIBByteString(HexToRaw(Value));
    // CHAR(16) OCTETS in a GUID domain with psUseGuidField
    vkGuid: (Field as TFIBGuidField).AsGuid := StringToGUID('{' + Value + '}');
    vkBlob:
      begin
        Stream := HexStream(Value);
        try
          (Field as TBlobField).LoadFromStream(Stream);
        finally
          Stream.Free;
        end;
      end;
  end;
end;

procedure CheckField(Field: TField; const C: TTypeCase; const Expected: string);
var
  Stream: TBytesStream;
begin
  Assert.IsFalse(Field.IsNull, 'the field is null');
  case C.Kind of
    vkInteger: Assert.AreEqual(StrToInt(Expected), Integer(Field.AsInteger));
    vkInt64, vkBcd:
      if Field is TFloatField then
        Assert.IsTrue(SameValue(StrToFloat(Expected, Number), Field.AsFloat, 1E-9), Field.AsString)
      else
        CheckBcd(Expected, Field.AsBCD);
    vkSingle: CheckSingle(Expected, Field.AsFloat);
    vkDouble: CheckDouble(Expected, Field.AsFloat);
    vkBoolean: Assert.AreEqual(SameText(Expected, 'TRUE'), Boolean(Field.AsBoolean));
    vkDate, vkTime, vkTimestamp: CheckText(Expected, DateText(C.Kind, Field.AsDateTime));
    vkChar: CheckText(Expected, TrimRight(Field.AsString));
    vkString, vkBlobText: CheckText(Expected, Field.AsString);
    vkOctets: CheckText(Expected, RawToHex(RawByteString((Field as TFIBStringField).AsNativeData)));
    vkGuid: CheckText('{' + Expected + '}', GUIDToString((Field as TFIBGuidField).AsGuid));
    vkBlob:
      begin
        Stream := TBytesStream.Create;
        try
          (Field as TBlobField).SaveToStream(Stream);
          CheckText(Expected, StreamToHex(Stream));
        finally
          Stream.Free;
        end;
      end;
  end;
end;

end.
