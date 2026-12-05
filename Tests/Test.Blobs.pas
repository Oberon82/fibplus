unit Test.Blobs;

// BLOB values on their way between parameters, files, datasets and the swap directory,
// and BLOB writes which are stopped half way

interface

uses
  System.SysUtils, System.Classes, Data.DB, DUnitX.TestFramework, Test.Support, ibase,
  FIBDatabase, FIBQuery, FIBDataSet, FIBMiscellaneous;

type
  [TestFixture]
  TBlobTests = class(TDatabaseTestCase)
  private
    FQuery: TFIBQuery;
    FTarget: TFIBQuery;
    FFiles: TStringList;
    FProgressCount: Integer;
    FProgressSize: Integer;
    FProgressDone: Integer;
    FSwapDir: string;
    FSwapSaved: Integer;
    FSwapLoaded: Integer;
    // Size bytes which differ from segment to segment, starting with Seed
    function Pattern(Size: Integer; Seed: Byte = 1): TBytes;
    function NewFile(const Content: TBytes): string;
    function NewFileName: string;
    procedure InsertDoc(ID: Integer; const Bin: TBytes; const Txt, Short: string);
    // The stored BLOB, read in Transaction
    function Stored(const Table, Field: string; ID: Integer): TBytes;
    procedure CheckBytes(const Expected, Actual: TBytes; const Msg: string = '');
    procedure SelectDoc(ID: Integer);
    // Rows with a value, an empty BLOB and NULL, read by every way to a string with CharSet
    procedure CheckEmptyBlobs(const CharSet: string);
    function NewDocDataSet: TFIBDataSet;
    function NewBlobID(const FileName: string): TISC_QUAD;
    procedure Progress(BlobSize: Integer; BytesProcessing: Integer; var Stop: Boolean);
    procedure StopAtOnce(BlobSize: Integer; BytesProcessing: Integer; var Stop: Boolean);
    procedure StopFieldWrite(Field: TBlobField; BlobSize: Integer; Done: Integer; var Stop: Boolean);
    procedure AfterSwapSave(const TableName, FieldName: string; RecordKeyValues: array of Variant;
      const FileName: string);
    procedure AfterSwapLoad(const TableName, FieldName: string; RecordKeyValues: array of Variant;
      const FileName: string);
    procedure EnableSwap;
  public
    [Setup]
    procedure Setup; override;
    [TearDown]
    procedure TearDown; override;

    // TFIBXSQLVAR.Assign
    [Test]
    procedure AssignBlobToBlob;
    [Test]
    procedure AssignNullBlob;
    [Test]
    procedure AssignStringFieldToBlobParam;
    [Test]
    procedure AssignBlobToStringParam;
    [Test]
    procedure AssignTooLongBlobToStringParamRaises;
    [Test]
    procedure BatchToQueryCopiesBlobs;
    [Test]
    procedure ExecWPSCopiesBlobs;
    [Test]
    procedure MasterDetailByBlobParam;
    [Test]
    procedure MasterDetailByBlobParamOnReopen;

    // Empty, not NULL, BLOB values read as strings
    [Test]
    procedure EmptyBlobAsStringUTF8;
    [Test]
    procedure EmptyBlobAsStringWin1257;
    [Test]
    procedure EmptyBlobAsStringNone;
    [Test]
    procedure EmptyBlobExpressions;
    [Test]
    procedure EmptyBlobAsStringWithSwap;

    // Files
    [Test]
    procedure ParamLoadFromFileAndSaveToFile;
    [Test]
    procedure FileRoutinesReportProgress;
    [Test]
    procedure EmptyFile;
    [Test]
    procedure MissingFileGivesNoBlob;
    [Test]
    procedure BlobInfoRec;
    [Test]
    procedure BlobExistForKnownAndUnknownID;
    [Test]
    procedure FieldBlobInfo;

    // The routines which take a BLOB handle, and the filter of BLR to text
    [Test]
    procedure HandleRoutinesWriteAndRead;
    [Test]
    procedure BlrToTextFilterGivesText;

    // Stopped writes
    [Test]
    procedure StoppedFileLoadStoresNoPartialBlob;
    [Test]
    procedure StoppedFieldWriteStoresNoPartialBlob;
    [Test]
    procedure StoppedBlobToFileKeepsFirstPart;

    // Swap directory
    [Test]
    procedure SwapFileSavedAndLoaded;
    [Test]
    procedure SmallBlobIsNotSwapped;
    [Test]
    procedure ValidateBlobCacheRemovesInvalidFiles;
  end;

implementation

uses
  System.IOUtils, System.Variants, FIB, FIBProps;

const
  // several segments of DefaultBlobSegmentSize
  BigSize = 200000;

procedure TBlobTests.Setup;
begin
  inherited;
  ExecSQL('CREATE TABLE DOCS (ID INTEGER NOT NULL PRIMARY KEY, BIN BLOB SUB_TYPE BINARY,' +
    ' TXT BLOB SUB_TYPE TEXT, SHORT VARCHAR(100))');
  ExecSQL('CREATE TABLE COPIES (ID INTEGER NOT NULL PRIMARY KEY, BIN BLOB SUB_TYPE BINARY,' +
    ' TXT BLOB SUB_TYPE TEXT, SHORT VARCHAR(100))');
  FFiles := TStringList.Create;
  FProgressCount := 0;
  FProgressSize := 0;
  FProgressDone := 0;
  FSwapDir := '';
  FSwapSaved := 0;
  FSwapLoaded := 0;
  FQuery := TFIBQuery.Create(nil);
  FQuery.Database := Database;
  FQuery.Transaction := Transaction;
  FTarget := TFIBQuery.Create(nil);
  FTarget.Database := Database;
  FTarget.Transaction := Transaction;
  Transaction.StartTransaction;
end;

procedure TBlobTests.TearDown;
var
  i: Integer;
begin
  FreeAndNil(FTarget);
  FreeAndNil(FQuery);
  if FFiles <> nil then
    for i := 0 to FFiles.Count - 1 do
      if TFile.Exists(FFiles[i]) then
        TFile.Delete(FFiles[i]);
  FreeAndNil(FFiles);
  inherited;
  if (FSwapDir <> '') and TDirectory.Exists(FSwapDir) then
    TDirectory.Delete(FSwapDir, True);
end;

function TBlobTests.Pattern(Size: Integer; Seed: Byte): TBytes;
var
  i: Integer;
begin
  SetLength(Result, Size);
  for i := 0 to Size - 1 do
    Result[i] := Byte(Seed + i + i div 251);
end;

function TBlobTests.NewFileName: string;
begin
  Result := TPath.Combine(TPath.GetTempPath, 'fibblob_' + TGUID.NewGuid.ToString.Trim(['{', '}']) + '.bin');
  FFiles.Add(Result);
end;

function TBlobTests.NewFile(const Content: TBytes): string;
begin
  Result := NewFileName;
  TFile.WriteAllBytes(Result, Content);
end;

procedure TBlobTests.InsertDoc(ID: Integer; const Bin: TBytes; const Txt, Short: string);
var
  Query: TFIBQuery;
  Stream: TBytesStream;
begin
  Query := TFIBQuery.Create(nil);
  try
    Query.Database := Database;
    Query.Transaction := Transaction;
    Query.SQL.Text := 'INSERT INTO DOCS (ID, BIN, TXT, SHORT) VALUES (:ID, :BIN, :TXT, :SHORT)';
    Query.ParamByName('ID').AsInteger := ID;
    if Length(Bin) = 0 then
      Query.ParamByName('BIN').IsNull := True
    else
    begin
      Stream := TBytesStream.Create(Bin);
      try
        Query.ParamByName('BIN').LoadFromStream(Stream);
      finally
        Stream.Free;
      end;
    end;
    if Txt = '' then
      Query.ParamByName('TXT').IsNull := True
    else
      Query.ParamByName('TXT').AsString := Txt;
    Query.ParamByName('SHORT').AsString := Short;
    Query.ExecQuery;
  finally
    Query.Free;
  end;
end;

function TBlobTests.Stored(const Table, Field: string; ID: Integer): TBytes;
var
  Query: TFIBQuery;
  Stream: TMemoryStream;
begin
  Query := TFIBQuery.Create(nil);
  Stream := TMemoryStream.Create;
  try
    Query.Database := Database;
    Query.Transaction := Transaction;
    Query.SQL.Text := Format('SELECT %s FROM %s WHERE ID = %d', [Field, Table, ID]);
    Query.ExecQuery;
    Assert.IsFalse(Query.Eof, 'no row in ' + Table);
    SetLength(Result, 0);
    if not Query.Fields[0].IsNull then
    begin
      Query.Fields[0].SaveToStream(Stream);
      SetLength(Result, Stream.Size);
      if Stream.Size > 0 then
        Move(Stream.Memory^, Result[0], Stream.Size);
    end;
  finally
    Stream.Free;
    Query.Free;
  end;
end;

procedure TBlobTests.CheckBytes(const Expected, Actual: TBytes; const Msg: string);
begin
  Assert.AreEqual(Integer(Length(Expected)), Integer(Length(Actual)), 'size ' + Msg);
  if Length(Expected) > 0 then
    Assert.IsTrue(CompareMem(@Expected[0], @Actual[0], Length(Expected)), 'content ' + Msg);
end;

procedure TBlobTests.SelectDoc(ID: Integer);
begin
  FQuery.SQL.Text := 'SELECT ID, BIN, TXT, SHORT FROM DOCS WHERE ID = ' + IntToStr(ID);
  FQuery.ExecQuery;
  Assert.IsFalse(FQuery.Eof);
end;

function TBlobTests.NewDocDataSet: TFIBDataSet;
begin
  Result := TFIBDataSet.Create(nil);
  Result.Database := Database;
  Result.Transaction := Transaction;
  Result.UpdateTransaction := Transaction;
  Result.SelectSQL.Text := 'SELECT ID, BIN FROM DOCS ORDER BY ID';
  Result.UpdateSQL.Text := 'UPDATE DOCS SET BIN = :BIN WHERE ID = :OLD_ID';
  Result.RefreshSQL.Text := 'SELECT ID, BIN FROM DOCS WHERE ID = :OLD_ID';
end;

procedure TBlobTests.AssignBlobToBlob;
var
  Data: TBytes;
begin
  Data := Pattern(BigSize);
  InsertDoc(1, Data, 'some text', 'x');
  SelectDoc(1);
  FTarget.SQL.Text := 'INSERT INTO COPIES (ID, BIN, TXT) VALUES (1, :BIN, :TXT)';
  FTarget.Prepare;
  FTarget.ParamByName('BIN').Assign(FQuery.FieldByName('BIN'));
  FTarget.ParamByName('TXT').Assign(FQuery.FieldByName('TXT'));
  FTarget.ExecQuery;
  CheckBytes(Data, Stored('COPIES', 'BIN', 1), 'binary');
  CheckBytes(TEncoding.UTF8.GetBytes('some text'), Stored('COPIES', 'TXT', 1), 'text');
end;

procedure TBlobTests.AssignNullBlob;
begin
  InsertDoc(1, nil, '', 'x');
  SelectDoc(1);
  FTarget.SQL.Text := 'INSERT INTO COPIES (ID, BIN) VALUES (1, :BIN)';
  FTarget.Prepare;
  FTarget.ParamByName('BIN').AsString := 'to be replaced';
  FTarget.ParamByName('BIN').Assign(FQuery.FieldByName('BIN'));
  Assert.IsTrue(FTarget.ParamByName('BIN').IsNull);
  FTarget.ExecQuery;
  Assert.AreEqual(1, Integer(Database.QueryValue('SELECT COUNT(*) FROM COPIES WHERE BIN IS NULL', 0, Transaction)));
end;

procedure TBlobTests.AssignStringFieldToBlobParam;
begin
  InsertDoc(1, nil, '', 'from a varchar');
  SelectDoc(1);
  FTarget.SQL.Text := 'INSERT INTO COPIES (ID, TXT) VALUES (1, :TXT)';
  FTarget.Prepare;
  FTarget.ParamByName('TXT').Assign(FQuery.FieldByName('SHORT'));
  FTarget.ExecQuery;
  CheckBytes(TEncoding.UTF8.GetBytes('from a varchar'), Stored('COPIES', 'TXT', 1));
end;

procedure TBlobTests.AssignBlobToStringParam;
begin
  InsertDoc(1, nil, 'from a blob', 'x');
  SelectDoc(1);
  FTarget.SQL.Text := 'INSERT INTO COPIES (ID, SHORT) VALUES (1, :SHORT)';
  FTarget.Prepare;
  FTarget.ParamByName('SHORT').Assign(FQuery.FieldByName('TXT'));
  FTarget.ExecQuery;
  Assert.AreEqual('from a blob',
    string(Database.QueryValue('SELECT SHORT FROM COPIES WHERE ID = 1', 0, Transaction)));
end;

procedure TBlobTests.AssignTooLongBlobToStringParamRaises;
begin
  InsertDoc(1, nil, StringOfChar('a', 40000), 'x');
  SelectDoc(1);
  FTarget.SQL.Text := 'INSERT INTO COPIES (ID, SHORT) VALUES (1, :SHORT)';
  FTarget.Prepare;
  Assert.WillRaise(
    procedure
    begin
      FTarget.ParamByName('SHORT').Assign(FQuery.FieldByName('TXT'));
    end, EFIBClientError);
end;

procedure TBlobTests.BatchToQueryCopiesBlobs;
var
  First: TBytes;
begin
  First := Pattern(BigSize);
  InsertDoc(1, First, 'first', 'a');
  InsertDoc(2, nil, '', 'b');
  InsertDoc(3, Pattern(10, 7), 'third', 'c');
  FQuery.SQL.Text := 'SELECT ID, BIN, TXT FROM DOCS ORDER BY ID';
  FTarget.SQL.Text := 'INSERT INTO COPIES (ID, BIN, TXT) VALUES (:ID, :BIN, :TXT)';
  FQuery.BatchToQuery(FTarget, nil);
  CheckBytes(First, Stored('COPIES', 'BIN', 1), 'row 1');
  CheckBytes(nil, Stored('COPIES', 'BIN', 2), 'row 2');
  CheckBytes(Pattern(10, 7), Stored('COPIES', 'BIN', 3), 'row 3');
  CheckBytes(TEncoding.UTF8.GetBytes('third'), Stored('COPIES', 'TXT', 3), 'text');
end;

procedure TBlobTests.ExecWPSCopiesBlobs;
var
  Data: TBytes;
begin
  // zero and high bytes: the value goes through a Variant
  Data := Pattern(1000, 0);
  InsertDoc(1, Data, 'text', 'a');
  SelectDoc(1);
  FTarget.SQL.Text := 'INSERT INTO COPIES (ID, BIN, TXT) VALUES (:ID, :BIN, :TXT)';
  FTarget.ExecWPS(FQuery);
  CheckBytes(Data, Stored('COPIES', 'BIN', 1), 'binary');
  CheckBytes(TEncoding.UTF8.GetBytes('text'), Stored('COPIES', 'TXT', 1), 'text');
end;

procedure TBlobTests.MasterDetailByBlobParam;
var
  Master, Detail: TFIBDataSet;
  Source: TDataSource;
begin
  InsertDoc(1, Pattern(100, 1), '', 'a');
  InsertDoc(2, Pattern(100, 2), '', 'b');
  ExecSQL('INSERT INTO COPIES (ID, BIN) SELECT 10, BIN FROM DOCS WHERE ID = 2');
  Transaction.StartTransaction;
  Master := NewDocDataSet;
  Detail := NewDocDataSet;
  Source := TDataSource.Create(nil);
  try
    Source.DataSet := Master;
    Detail.SelectSQL.Text := 'SELECT ID FROM COPIES WHERE BIN = :BIN';
    Detail.DataSource := Source;
    Detail.DetailConditions := [dcForceOpen];
    Master.Open;
    Assert.IsTrue(Detail.Active);
    Assert.IsTrue(Detail.IsEmpty, 'no copy of the first row');
    Master.Next;
    Assert.IsFalse(Detail.IsEmpty);
    Assert.AreEqual(10, Integer(Detail.FieldByName('ID').AsInteger));
    Master.Prior;
    Assert.IsTrue(Detail.IsEmpty, 'back on the first row');
  finally
    Detail.Free;
    Source.Free;
    Master.Free;
  end;
end;

// The copy of the value apart from noticing that the master has changed
procedure TBlobTests.MasterDetailByBlobParamOnReopen;
var
  Master, Detail: TFIBDataSet;
  Source: TDataSource;
begin
  InsertDoc(1, Pattern(100, 1), '', 'a');
  InsertDoc(2, Pattern(100, 2), '', 'b');
  ExecSQL('INSERT INTO COPIES (ID, BIN) SELECT 10, BIN FROM DOCS WHERE ID = 2');
  Transaction.StartTransaction;
  Master := NewDocDataSet;
  Detail := NewDocDataSet;
  Source := TDataSource.Create(nil);
  try
    Source.DataSet := Master;
    Detail.SelectSQL.Text := 'SELECT ID FROM COPIES WHERE BIN = :BIN';
    Detail.DataSource := Source;
    Master.Open;
    Master.Next;
    Detail.CloseOpen(False);
    Assert.IsFalse(Detail.IsEmpty);
    Assert.AreEqual(10, Integer(Detail.FieldByName('ID').AsInteger));
  finally
    Detail.Free;
    Source.Free;
    Master.Free;
  end;
end;

procedure TBlobTests.CheckEmptyBlobs(const CharSet: string);
const
  // ID 1 and 5 have a value, 2 and 3 an empty BLOB, 4 NULL
  Texts: array [1 .. 5] of string = ('abc', '', '', '', 'xyz');
var
  Other: TFIBDatabase;
  Reading: TFIBTransaction;
  Query: TFIBQuery;
  Stream: TMemoryStream;
  Field, Where: string;
  ID: Integer;
begin
  ExecSQL('INSERT INTO DOCS (ID, BIN, TXT) VALUES (1, ''abc'', ''abc'')');
  ExecSQL('INSERT INTO DOCS (ID, BIN, TXT) VALUES (2, '''', '''')');
  // an empty string given as a parameter
  Transaction.StartTransaction;
  FTarget.SQL.Text := 'INSERT INTO DOCS (ID, BIN, TXT) VALUES (3, :BIN, :TXT)';
  FTarget.ParamByName('BIN').AsString := '';
  FTarget.ParamByName('TXT').AsString := '';
  FTarget.ExecQuery;
  Transaction.Commit;
  ExecSQL('INSERT INTO DOCS (ID) VALUES (4)');
  ExecSQL('INSERT INTO DOCS (ID, BIN, TXT) VALUES (5, ''xyz'', ''xyz'')');

  Other := NewConnection;
  Reading := TFIBTransaction.Create(nil);
  Query := TFIBQuery.Create(nil);
  Stream := TMemoryStream.Create;
  try
    Other.Close;
    Other.ConnectParams.CharSet := CharSet;
    Other.Open;
    Reading.DefaultDatabase := Other;
    Query.Database := Other;
    Query.Transaction := Reading;
    Query.SQL.Text := 'SELECT ID, TXT, BIN FROM DOCS ORDER BY ID';
    Reading.StartTransaction;
    Query.ExecQuery;
    ID := 0;
    while not Query.Eof do
    begin
      Inc(ID);
      for Field in TArray<string>.Create('TXT', 'BIN') do
      begin
        Where := Format('%s of row %d', [Field, ID]);
        if (ID = 1) or (ID = 2) or (ID = 5) then
          Assert.IsFalse(Query.FieldByName(Field).IsNull, 'IsNull ' + Where);
        Assert.AreEqual(Texts[ID], Query.FieldByName(Field).AsString, 'AsString ' + Where);
        Assert.AreEqual(Texts[ID], string(Query.FieldByName(Field).AsAnsiString), 'AsAnsiString ' + Where);
        Assert.AreEqual(Texts[ID], string(Query.FieldByName(Field).AsWideString), 'AsWideString ' + Where);
        Assert.AreEqual(Texts[ID], VarToStr(Query.FieldByName(Field).Value), 'Value ' + Where);
        if not Query.FieldByName(Field).IsNull then
        begin
          Stream.Clear;
          Query.FieldByName(Field).SaveToStream(Stream);
          Assert.AreEqual(Integer(Length(Texts[ID])), Integer(Stream.Size), 'SaveToStream ' + Where);
        end;
      end;
      Query.Next;
    end;
    Assert.AreEqual(5, ID);
  finally
    Stream.Free;
    Query.Free;
    if Reading.InTransaction then
      Reading.Rollback;
    Reading.Free;
    Other.Free;
  end;
end;

procedure TBlobTests.EmptyBlobAsStringUTF8;
begin
  CheckEmptyBlobs('UTF8');
end;

procedure TBlobTests.EmptyBlobAsStringWin1257;
begin
  CheckEmptyBlobs('WIN1257');
end;

procedure TBlobTests.EmptyBlobAsStringNone;
begin
  CheckEmptyBlobs('NONE');
end;

// Empty BLOB values which are not stored in a table
procedure TBlobTests.EmptyBlobExpressions;
var
  i: Integer;
begin
  FQuery.SQL.Text := 'SELECT CAST('''' AS BLOB SUB_TYPE TEXT), CAST('''' AS BLOB SUB_TYPE BINARY),' +
    ' CAST('''' AS BLOB SUB_TYPE TEXT) || '''' FROM RDB$DATABASE';
  FQuery.ExecQuery;
  for i := 0 to 2 do
  begin
    Assert.IsFalse(FQuery.Fields[i].IsNull, IntToStr(i));
    Assert.AreEqual('', FQuery.Fields[i].AsString, IntToStr(i));
    Assert.AreEqual('', VarToStr(FQuery.Fields[i].Value), IntToStr(i));
  end;
end;

procedure TBlobTests.EmptyBlobAsStringWithSwap;
begin
  ExecSQL('INSERT INTO DOCS (ID, TXT) VALUES (1, '''')');
  Transaction.StartTransaction;
  EnableSwap;
  FQuery.SQL.Text := 'SELECT ID, TXT FROM DOCS';
  FQuery.ExecQuery;
  Assert.AreEqual('', FQuery.FieldByName('TXT').AsString);
end;

procedure TBlobTests.ParamLoadFromFileAndSaveToFile;
var
  Data: TBytes;
  Saved: string;
begin
  Data := Pattern(BigSize);
  FTarget.SQL.Text := 'INSERT INTO DOCS (ID, BIN) VALUES (1, :BIN)';
  FTarget.ParamByName('BIN').LoadFromFile(NewFile(Data));
  FTarget.ExecQuery;
  CheckBytes(Data, Stored('DOCS', 'BIN', 1), 'stored');

  SelectDoc(1);
  Saved := NewFileName;
  FQuery.FieldByName('BIN').SaveToFile(Saved);
  CheckBytes(Data, TFile.ReadAllBytes(Saved), 'saved');
end;

procedure TBlobTests.Progress(BlobSize: Integer; BytesProcessing: Integer; var Stop: Boolean);
begin
  Inc(FProgressCount);
  FProgressSize := BlobSize;
  FProgressDone := BytesProcessing;
end;

function TBlobTests.NewBlobID(const FileName: string): TISC_QUAD;
begin
  Result := FileToBlob(FileName, Database, Transaction, nil);
end;

procedure TBlobTests.FileRoutinesReportProgress;
var
  Data: TBytes;
  ID: TISC_QUAD;
  Saved: string;
begin
  Data := Pattern(BigSize);
  ID := FileToBlob(NewFile(Data), Database, Transaction, Progress);
  Assert.IsTrue(FProgressCount > 1, 'FileToBlob');
  Assert.AreEqual(BigSize, FProgressSize);
  Assert.AreEqual(BigSize, FProgressDone);

  FProgressCount := 0;
  FProgressDone := 0;
  Saved := NewFileName;
  BlobToFile(ID, Saved, Database, Transaction, Progress);
  Assert.IsTrue(FProgressCount > 1, 'BlobToFile');
  Assert.AreEqual(BigSize, FProgressDone);
  CheckBytes(Data, TFile.ReadAllBytes(Saved));
end;

procedure TBlobTests.EmptyFile;
var
  ID: TISC_QUAD;
  Saved: string;
begin
  ID := NewBlobID(NewFile(nil));
  Saved := NewFileName;
  BlobToFile(ID, Saved, Database, Transaction, nil);
  // no file is made for an empty BLOB
  Assert.IsFalse(TFile.Exists(Saved));
end;

procedure TBlobTests.MissingFileGivesNoBlob;
var
  ID: TISC_QUAD;
begin
  ID := NewBlobID(NewFileName);
  Assert.AreEqual(0, Integer(ID.gds_quad_high));
  Assert.AreEqual(0, Integer(ID.gds_quad_low));
end;

procedure TBlobTests.BlobInfoRec;
var
  ID: TISC_QUAD;
  Info: TFIBBlobInfo;
  Success: Boolean;
begin
  InsertDoc(1, Pattern(BigSize), '', 'a');
  SelectDoc(1);
  Info := GetBlobInfoRec(Database, Transaction, FQuery.FieldByName('BIN').AsQuad, Success);
  Assert.IsTrue(Success);
  Assert.AreEqual(BigSize, Integer(Info.TotalSize));
  Assert.IsTrue(Info.NumSegments > 1, 'segments');
  Assert.IsTrue(Info.MaxSegmentSize > 0, 'segment size');

  ID := FQuery.FieldByName('BIN').AsQuad;
  FQuery.Close;
  Transaction.Commit;
  // no active transaction
  GetBlobInfoRec(Database, Transaction, ID, Success);
  Assert.IsFalse(Success);
end;

procedure TBlobTests.BlobExistForKnownAndUnknownID;
var
  ID: TISC_QUAD;
begin
  // takes ISC handles
  if TestAPI <> apiLegacy then
  begin
    Assert.Pass('legacy API only');
    Exit;
  end;
  InsertDoc(1, Pattern(100), '', 'a');
  SelectDoc(1);
  ID := FQuery.FieldByName('BIN').AsQuad;
  Assert.IsTrue(BlobExist(Database.ClientLibrary, Database.Handle, Transaction.Handle, ID));
  ID.gds_quad_high := 12345;
  ID.gds_quad_low := 67890;
  Assert.IsFalse(BlobExist(Database.ClientLibrary, Database.Handle, Transaction.Handle, ID));
end;

procedure TBlobTests.HandleRoutinesWriteAndRead;
var
  Data, Loaded: TBytes;
  ID: TISC_QUAD;
  Handle: TISC_BLOB_HANDLE;
  Buffer: PAnsiChar;
  NumSegments, MaxSegmentSize, TotalSize, Size: Integer;
  BlobType: SmallInt;
begin
  // routines for BLOB handles of the ISC API
  if TestAPI <> apiLegacy then
  begin
    Assert.Pass('legacy API only');
    Exit;
  end;
  Data := Pattern(BigSize);
  Handle := nil;
  Assert.AreEqual(0, Integer(Database.ClientLibrary.isc_create_blob2(StatusVector, @Database.Handle,
    @Transaction.Handle, @Handle, @ID, 0, nil)), 'create');
  WriteBlob(Database.ClientLibrary, @Handle, PAnsiChar(@Data[0]), Length(Data));
  Assert.AreEqual(0, Integer(Database.ClientLibrary.isc_close_blob(StatusVector, @Handle)), 'close');

  Assert.AreEqual(0, Integer(Database.ClientLibrary.isc_open_blob2(StatusVector, @Database.Handle,
    @Transaction.Handle, @Handle, @ID, 0, nil)), 'open');
  try
    GetBlobInfo(Database.ClientLibrary, @Handle, NumSegments, MaxSegmentSize, TotalSize, BlobType);
    Assert.AreEqual(BigSize, TotalSize);
    Assert.IsTrue(NumSegments > 1, 'segments');
    Size := TotalSize;
    GetMem(Buffer, Size);
    try
      ReadBlob(Database.ClientLibrary, @Handle, Buffer, Size);
      SetLength(Loaded, Size);
      Move(Buffer^, Loaded[0], Size);
    finally
      FreeMem(Buffer);
    end;
    CheckBytes(Data, Loaded);
  finally
    Database.ClientLibrary.isc_close_blob(StatusVector, @Handle);
  end;
end;

procedure TBlobTests.BlrToTextFilterGivesText;
var
  Stream: TFIBBlobStream;
  Text: string;
begin
  ExecSQL('CREATE PROCEDURE P_BLR RETURNS (N INTEGER) AS BEGIN N = 1; SUSPEND; END');
  Database.UseBlrToTextFilter := True;
  Transaction.StartTransaction;
  FQuery.SQL.Text := 'SELECT RDB$PROCEDURE_BLR FROM RDB$PROCEDURES WHERE RDB$PROCEDURE_NAME = ''P_BLR''';
  FQuery.ExecQuery;
  Stream := TFIBBlobStream.CreateNew(0, nil);
  try
    Stream.Database := Database;
    Stream.Transaction := Transaction;
    Stream.BlobSubType := isc_blob_blr;
    Stream.Mode := bmRead;
    Stream.BlobID := FQuery.Fields[0].AsQuad;
    Text := string(Stream.AsString);
    Assert.IsTrue(Stream.Handle = nil, 'the BLOB is closed');
  finally
    Stream.Free;
  end;
  Assert.Contains(Text, 'blr_');
end;

procedure TBlobTests.FieldBlobInfo;
var
  DataSet: TFIBDataSet;
  Info: TFIBBlobInfo;
begin
  InsertDoc(1, Pattern(BigSize), '', 'a');
  DataSet := NewDocDataSet;
  try
    DataSet.Open;
    Info := TFIBBlobField(DataSet.FieldByName('BIN')).GetBlobInfo;
    Assert.AreEqual(BigSize, Integer(Info.TotalSize));
    Assert.IsTrue(Info.NumSegments > 1);
  finally
    DataSet.Free;
  end;
end;

procedure TBlobTests.StopAtOnce(BlobSize: Integer; BytesProcessing: Integer; var Stop: Boolean);
begin
  Inc(FProgressCount);
  Stop := True;
end;

// Whether the stopped load raises or leaves NULL is not fixed here, only that no part of the file is stored
procedure TBlobTests.StoppedFileLoadStoresNoPartialBlob;
var
  Data: TBytes;
  Size: Integer;
begin
  Data := Pattern(BigSize);
  FTarget.SQL.Text := 'INSERT INTO DOCS (ID, BIN) VALUES (1, :BIN)';
  try
    FTarget.ParamByName('BIN').LoadFromFile(NewFile(Data), StopAtOnce);
    FTarget.ExecQuery;
  except
    on E: EFIBError do
      ;
  end;
  Assert.AreEqual(1, FProgressCount, 'the callback stops at the first segment');
  Size := Database.QueryValue('SELECT COALESCE(MAX(OCTET_LENGTH(BIN)), 0) FROM DOCS', 0, Transaction);
  Assert.IsTrue((Size = 0) or (Size = BigSize), 'stored ' + IntToStr(Size) + ' bytes');
end;

procedure TBlobTests.StopFieldWrite(Field: TBlobField; BlobSize: Integer; Done: Integer; var Stop: Boolean);
begin
  Inc(FProgressCount);
  Stop := True;
end;

procedure TBlobTests.StoppedFieldWriteStoresNoPartialBlob;
var
  DataSet: TFIBDataSet;
  Violation: string;
  Original: TBytes;
  Stream: TStream;
  Data: TBytes;
  Size: Integer;
begin
  Original := Pattern(100);
  InsertDoc(1, Original, '', 'a');
  Data := Pattern(BigSize, 9);
  Violation := '';
  DataSet := NewDocDataSet;
  try
    DataSet.OnWriteBlobField := StopFieldWrite;
    DataSet.Open;
    DataSet.Edit;
    Stream := DataSet.CreateBlobStream(DataSet.FieldByName('BIN'), bmWrite);
    try
      Stream.WriteBuffer(Data[0], Length(Data));
    finally
      Stream.Free;
    end;
    try
      DataSet.Post;
    except
      on E: Exception do
      begin
        // Post may refuse the stopped value, but it must not crash
        if E is EAccessViolation then
          Violation := E.Message;
        DataSet.Cancel;
      end;
    end;
    Assert.IsTrue(FProgressCount > 0, 'OnWriteBlobField was not called');
    Assert.AreEqual('', Violation);
  finally
    DataSet.Free;
  end;
  Size := Database.QueryValue('SELECT COALESCE(OCTET_LENGTH(BIN), 0) FROM DOCS WHERE ID = 1', 0, Transaction);
  Assert.IsTrue((Size = 0) or (Size = Length(Original)) or (Size = BigSize), 'stored ' + IntToStr(Size) + ' bytes');
end;

procedure TBlobTests.StoppedBlobToFileKeepsFirstPart;
var
  ID: TISC_QUAD;
  Saved: string;
  Size: Int64;
begin
  ID := NewBlobID(NewFile(Pattern(BigSize)));
  Saved := NewFileName;
  BlobToFile(ID, Saved, Database, Transaction, StopAtOnce);
  Assert.AreEqual(1, FProgressCount);
  Size := Length(TFile.ReadAllBytes(Saved));
  Assert.IsTrue((Size > 0) and (Size < BigSize), 'saved ' + IntToStr(Size) + ' bytes');
  // the BLOB is closed and can be read again
  BlobToFile(ID, Saved, Database, Transaction, nil);
  Assert.AreEqual(BigSize, Integer(Length(TFile.ReadAllBytes(Saved))));
end;

procedure TBlobTests.AfterSwapSave(const TableName, FieldName: string; RecordKeyValues: array of Variant;
  const FileName: string);
begin
  Inc(FSwapSaved);
end;

procedure TBlobTests.AfterSwapLoad(const TableName, FieldName: string; RecordKeyValues: array of Variant;
  const FileName: string);
begin
  Inc(FSwapLoaded);
end;

procedure TBlobTests.EnableSwap;
begin
  FSwapDir := TPath.Combine(TPath.GetTempPath, 'fibswap_' + TGUID.NewGuid.ToString.Trim(['{', '}'])) + '\';
  ForceDirectories(FSwapDir);
  Database.BlobSwapSupport.SwapDir := FSwapDir;
  Database.BlobSwapSupport.Active := True;
  Database.AfterSaveBlobToSwap := AfterSwapSave;
  Database.AfterLoadBlobFromSwap := AfterSwapLoad;
end;

procedure TBlobTests.SwapFileSavedAndLoaded;
var
  DataSet: TFIBDataSet;
  Data: TBytes;

  procedure ReadBlobValue;
  var
    Stream: TStream;
    Actual: TBytes;
  begin
    DataSet.Open;
    Stream := DataSet.CreateBlobStream(DataSet.FieldByName('BIN'), bmRead);
    try
      SetLength(Actual, Stream.Size);
      Stream.Position := 0;
      Stream.ReadBuffer(Actual[0], Length(Actual));
    finally
      Stream.Free;
    end;
    CheckBytes(Data, Actual);
    DataSet.Close;
  end;

begin
  Data := Pattern(5000);
  InsertDoc(1, Data, '', 'a');
  Transaction.Commit;
  Transaction.StartTransaction;
  EnableSwap;
  DataSet := NewDocDataSet;
  try
    ReadBlobValue;
    Assert.AreEqual(1, FSwapSaved, 'saved');
    Assert.AreEqual(0, FSwapLoaded);
    Assert.AreEqual(1, Integer(Length(TDirectory.GetFiles(FSwapDir, '*.blb', TSearchOption.soAllDirectories))));
    ReadBlobValue;
    Assert.AreEqual(1, FSwapLoaded, 'loaded');
    Assert.AreEqual(1, FSwapSaved, 'saved again');
  finally
    DataSet.Free;
  end;
end;

procedure TBlobTests.SmallBlobIsNotSwapped;
var
  DataSet: TFIBDataSet;
  Stream: TStream;
begin
  InsertDoc(1, Pattern(100), '', 'a');
  EnableSwap;
  Database.BlobSwapSupport.MinBlobSizeToSwap := 1000;
  DataSet := NewDocDataSet;
  try
    DataSet.Open;
    Stream := DataSet.CreateBlobStream(DataSet.FieldByName('BIN'), bmRead);
    try
      Assert.AreEqual(100, Integer(Stream.Size));
    finally
      Stream.Free;
    end;
    Assert.AreEqual(0, FSwapSaved);
  finally
    DataSet.Free;
  end;
end;

// The directory is checked by a thread with a connection of its own
procedure TBlobTests.ValidateBlobCacheRemovesInvalidFiles;
var
  Bogus: string;
  i: Integer;
begin
  EnableSwap;
  Bogus := FSwapDir + 'bogus.blb';
  TFile.WriteAllText(Bogus, 'not a swap file');
  ValidateBlobCacheDirectory(Database);
  for i := 1 to 100 do
  begin
    if not TFile.Exists(Bogus) then
      Break;
    Sleep(100);
  end;
  Assert.IsFalse(TFile.Exists(Bogus));
  // the thread disconnects before the database is dropped
  for i := 1 to 100 do
  begin
    Sleep(100);
    if Integer(Database.QueryValue('SELECT COUNT(*) FROM MON$ATTACHMENTS WHERE MON$SYSTEM_FLAG = 0', 0)) = 1 then
      Break;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TBlobTests);

end.
