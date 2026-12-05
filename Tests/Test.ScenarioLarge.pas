unit Test.ScenarioLarge;

// A table of 100000 rows in a dataset: fetch on demand, search, bookmarks, sort and filter on
// the client, and the limited cache which keeps only a part of the rows and reads the others
// with additional queries. What a dataset shows is compared with what the server gives

interface

uses
  DUnitX.TestFramework, Test.Support, FIBDatabase, FIBDataSet, FIBProps, Data.DB;

type
  [TestFixture]
  TLargeDataScenarioTests = class(TDatabaseTestCase)
  private
    FData: TFIBDataSet;
    // the values of the first column, as the server orders them
    function ServerIds(const SQL: string): TArray<Integer>;
    procedure OpenData(const SQL: string);
    // the limited cache with the smallest buffer, 100 rows
    procedure OpenLimited(const SQL: string);
    function CurrentID: Integer;
    // From the current row, which must be Ids[Index], Count steps with Step +1 or -1.
    // Empty when every row is the expected one, else the first which is not
    function Walk(const Ids: TArray<Integer>; Index, Count, Step: Integer): string;
    // Walk from the first row to the end, from the last to the start
    procedure CheckBothEnds(const Ids: TArray<Integer>; Count: Integer);
    // Locate ID, which must be in Ids, then Count steps back and forth
    procedure CheckAround(const Ids: TArray<Integer>; ID, Count: Integer);
    function IndexOfID(const Ids: TArray<Integer>; ID: Integer): Integer;
  public
    [Setup]
    procedure Setup; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    procedure OpenReadsOnlyTheStart;
    [Test]
    procedure LastReadsEveryRow;
    [Test]
    procedure LocateFetchesAsFarAsNeeded;
    [Test]
    procedure LocateMissingValueKeepsTheRow;
    [Test]
    procedure LocateInFetchedRecordsDoesNotFetch;
    [Test]
    procedure LocateByTwoFields;
    [Test]
    procedure BookmarkFarAway;
    [Test]
    procedure RecNoMovesToTheRow;
    [Test]
    procedure LookupDoesNotMove;

    [Test]
    procedure SortOfEveryRow;
    [Test]
    procedure SortByTwoFieldsWithNulls;
    [Test]
    procedure BookmarkSurvivesSort;
    [Test]
    procedure SearchInSortOrder;
    [Test]
    procedure SearchInSortOrderBeforeFetchAll;
    [Test]
    procedure EditedRowMovesToItsPlace;
    [Test]
    procedure SortStaysAfterReopen;
    [Test]
    procedure FilterWhileFetching;

    [Test]
    procedure LimitedScrollForward;
    [Test]
    procedure LimitedScrollFromBothEnds;
    [Test]
    procedure LimitedLocateThenScroll;
    [Test]
    procedure LimitedBookmarkFarAway;
    [Test]
    procedure LimitedDescendingOrder;
    [Test]
    procedure LimitedWhereWithOr;
    [Test]
    procedure LimitedWithParameter;
    [Test]
    procedure LimitedNullableSortField;
    [Test]
    procedure LimitedOrderWithEqualValues;
    [Test]
    procedure LimitedEditOfSortFieldMovesRow;
    [Test]
    procedure LimitedDeleteInTheMiddle;
    [Test]
    procedure LimitedInsertInTheMiddle;
    [Test]
    procedure LimitedLookupAndMissingLocate;
  end;

implementation

uses
  System.SysUtils, System.Variants, System.Diagnostics, System.Generics.Collections, FIBQuery;

const
  Rows = 100000;
  // generous, reading all rows takes a few seconds
  TimeLimit = 60000;
  Columns = 'ID, GRP, NAME, CODE, AMOUNT';
  Select = 'SELECT ' + Columns + ' FROM BIG';

function NameOf(ID: Integer): string;
begin
  Result := Format('name %.6d', [ID]);
end;

// every value of 0 .. Rows - 1 once, in another order than ID
function CodeOf(ID: Integer): Integer;
begin
  Result := Int64(ID) * 7919 mod Rows;
end;

procedure TLargeDataScenarioTests.Setup;
begin
  inherited;
  ExecSQL('CREATE TABLE BIG (ID INTEGER NOT NULL PRIMARY KEY, GRP INTEGER, NAME VARCHAR(40) NOT NULL, ' +
    'CODE INTEGER NOT NULL, AMOUNT INTEGER)');
  // not EXECUTE BLOCK: FIBPlus would read :I in its text as a parameter
  ExecSQL(Format('INSERT INTO BIG (' + Columns + ') ' +
    'WITH RECURSIVE T (N) AS (SELECT 0 FROM RDB$DATABASE UNION ALL SELECT N + 1 FROM T WHERE N < 999) ' +
    'SELECT I, IIF(MOD(I, 1000) = 0, NULL, MOD(I, 100)), ''name '' || LPAD(I, 6, ''0''), ' +
    'MOD(CAST(I AS BIGINT) * 7919, %d), I ' +
    'FROM (SELECT A.N * 1000 + B.N + 1 AS I FROM T A CROSS JOIN T B WHERE A.N < %d)', [Rows, Rows div 1000]));
  ExecSQL('CREATE INDEX BIG_GRP ON BIG (GRP, ID)');
  ExecSQL('CREATE INDEX BIG_NAME ON BIG (NAME)');
  ExecSQL('CREATE INDEX BIG_CODE ON BIG (CODE)');
  ExecSQL('CREATE DESCENDING INDEX BIG_ID_DESC ON BIG (ID)');

  FData := TFIBDataSet.Create(nil);
  FData.Database := Database;
  FData.Transaction := Transaction;
  FData.UpdateTransaction := Transaction;
  FData.InsertSQL.Text := 'INSERT INTO BIG (' + Columns + ') VALUES (:ID, :GRP, :NAME, :CODE, :AMOUNT)';
  FData.UpdateSQL.Text := 'UPDATE BIG SET NAME = :NAME, CODE = :CODE WHERE ID = :OLD_ID';
  FData.DeleteSQL.Text := 'DELETE FROM BIG WHERE ID = :OLD_ID';
  // after Post and Delete the row is read again, which both options of the default Options need
  FData.RefreshSQL.Text := Select + ' WHERE ID = :OLD_ID';
  FData.AutoUpdateOptions.UpdateTableName := 'BIG';
  FData.AutoUpdateOptions.KeyFields := 'ID';
  Transaction.StartTransaction;
end;

procedure TLargeDataScenarioTests.TearDown;
begin
  FreeAndNil(FData);
  inherited;
end;

function TLargeDataScenarioTests.ServerIds(const SQL: string): TArray<Integer>;
var
  Query: TFIBQuery;
  List: TList<Integer>;
begin
  List := TList<Integer>.Create;
  Query := TFIBQuery.Create(nil);
  try
    Query.Database := Database;
    Query.Transaction := Transaction;
    Query.SQL.Text := SQL;
    Query.ExecQuery;
    while not Query.Eof do
    begin
      List.Add(Query.Fields[0].AsInteger);
      Query.Next;
    end;
    Result := List.ToArray;
  finally
    Query.Free;
    List.Free;
  end;
end;

procedure TLargeDataScenarioTests.OpenData(const SQL: string);
begin
  FData.SelectSQL.Text := SQL;
  FData.Open;
end;

procedure TLargeDataScenarioTests.OpenLimited(const SQL: string);
begin
  FData.SelectSQL.Text := SQL;
  FData.CacheModelOptions.BufferChunks := 100;
  FData.CacheModelOptions.CacheModelKind := cmkLimitedBufferSize;
  FData.Open;
end;

function TLargeDataScenarioTests.CurrentID: Integer;
begin
  Result := FData.FieldByName('ID').AsInteger;
end;

function TLargeDataScenarioTests.Walk(const Ids: TArray<Integer>; Index, Count, Step: Integer): string;
var
  i: Integer;
begin
  Result := '';
  FData.DisableControls;
  try
    for i := 0 to Count do
    begin
      if i > 0 then
      begin
        if Step > 0 then
          FData.Next
        else
          FData.Prior;
        Inc(Index, Step);
      end;
      if (Index < 0) or (Index > High(Ids)) then
        Break;
      if CurrentID <> Ids[Index] then
        Exit(Format('step %d of %d (%d): ID %d instead of %d', [i, Count, Step, CurrentID, Ids[Index]]));
    end;
    // past the end of the result there is nothing more
    if Index > High(Ids) then
    begin
      if not FData.Eof then
        Result := Format('not at the end, ID %d', [CurrentID]);
    end
    else if Index < 0 then
      if not FData.Bof then
        Result := Format('not at the start, ID %d', [CurrentID]);
  finally
    FData.EnableControls;
  end;
end;

procedure TLargeDataScenarioTests.CheckBothEnds(const Ids: TArray<Integer>; Count: Integer);
begin
  FData.Last;
  Assert.AreEqual('', Walk(Ids, High(Ids), Count, -1), 'back from Last');
  FData.First;
  Assert.AreEqual('', Walk(Ids, 0, Count, 1), 'forward from First');
end;

function TLargeDataScenarioTests.IndexOfID(const Ids: TArray<Integer>; ID: Integer): Integer;
var
  i: Integer;
begin
  for i := 0 to High(Ids) do
    if Ids[i] = ID then
      Exit(i);
  Result := -1;
end;

procedure TLargeDataScenarioTests.CheckAround(const Ids: TArray<Integer>; ID, Count: Integer);
var
  Index: Integer;
begin
  Index := IndexOfID(Ids, ID);
  Assert.IsTrue(Index >= 0, 'the row is not in the result');
  Assert.IsTrue(FData.Locate('ID', ID, []), 'Locate');
  Assert.AreEqual('', Walk(Ids, Index, Count, -1), 'back');
  Assert.IsTrue(FData.Locate('ID', ID, []), 'Locate again');
  Assert.AreEqual('', Walk(Ids, Index, Count, 1), 'forward');
end;

procedure TLargeDataScenarioTests.OpenReadsOnlyTheStart;
begin
  OpenData(Select + ' ORDER BY ID');
  Assert.IsFalse(FData.AllFetched);
  Assert.IsTrue(FData.RecordCount < 1000, IntToStr(FData.RecordCount));
  Assert.AreEqual(1, CurrentID);
end;

procedure TLargeDataScenarioTests.LastReadsEveryRow;
var
  Watch: TStopwatch;
begin
  Watch := TStopwatch.StartNew;
  OpenData(Select + ' ORDER BY ID');
  FData.Last;
  Assert.IsTrue(Watch.ElapsedMilliseconds < TimeLimit, Format('%d ms', [Watch.ElapsedMilliseconds]));
  Assert.IsTrue(FData.AllFetched);
  Assert.AreEqual(Rows, Integer(FData.RecordCount));
  Assert.AreEqual(Rows, CurrentID);
  Assert.AreEqual(NameOf(Rows), FData.FieldByName('NAME').AsString);
end;

procedure TLargeDataScenarioTests.LocateFetchesAsFarAsNeeded;
begin
  OpenData(Select + ' ORDER BY ID');
  Assert.IsTrue(FData.Locate('ID', 50000, []));
  Assert.AreEqual(50000, CurrentID);
  Assert.AreEqual(NameOf(50000), FData.FieldByName('NAME').AsString);
  Assert.IsFalse(FData.AllFetched);
  Assert.IsTrue(FData.RecordCount < 51000, IntToStr(FData.RecordCount));
  FData.Next;
  Assert.AreEqual(50001, CurrentID);
end;

procedure TLargeDataScenarioTests.LocateMissingValueKeepsTheRow;
begin
  OpenData(Select + ' ORDER BY ID');
  Assert.IsTrue(FData.Locate('ID', 100, []));
  Assert.IsFalse(FData.Locate('ID', Rows + 1, []));
  Assert.AreEqual(100, CurrentID);
  Assert.AreEqual(Rows, Integer(FData.RecordCount));
  FData.Next;
  Assert.AreEqual(101, CurrentID);
end;

procedure TLargeDataScenarioTests.LocateInFetchedRecordsDoesNotFetch;
var
  Fetched: Integer;
begin
  OpenData(Select + ' ORDER BY ID');
  FData.FetchNext(100);
  Fetched := FData.RecordCount;
  Assert.IsFalse(FData.ExtLocate('ID', 50000, [eloInFetchedRecords]));
  Assert.AreEqual(Fetched, Integer(FData.RecordCount));
  Assert.IsTrue(FData.ExtLocate('ID', 50, [eloInFetchedRecords]));
end;

procedure TLargeDataScenarioTests.LocateByTwoFields;
begin
  OpenData(Select + ' ORDER BY ID');
  Assert.IsTrue(FData.Locate('GRP;NAME', VarArrayOf([7, NameOf(50007)]), []));
  Assert.AreEqual(50007, CurrentID);
  Assert.IsFalse(FData.Locate('GRP;NAME', VarArrayOf([8, NameOf(50007)]), []));
  Assert.IsTrue(FData.Locate('GRP;ID', VarArrayOf([Null, 3000]), []), 'a NULL key');
  Assert.AreEqual(3000, CurrentID);
end;

procedure TLargeDataScenarioTests.BookmarkFarAway;
var
  Mark: TBookmark;
begin
  OpenData(Select + ' ORDER BY ID');
  Assert.IsTrue(FData.Locate('ID', 70000, []));
  Mark := FData.GetBookmark;
  FData.First;
  FData.GotoBookmark(Mark);
  Assert.AreEqual(70000, CurrentID);
  FData.Last;
  FData.GotoBookmark(Mark);
  Assert.AreEqual(70000, CurrentID);
end;

procedure TLargeDataScenarioTests.RecNoMovesToTheRow;
begin
  OpenData(Select + ' ORDER BY ID');
  FData.FetchAll;
  FData.RecNo := 70000;
  Assert.AreEqual(70000, CurrentID);
  Assert.AreEqual(70000, Integer(FData.RecNo));
end;

procedure TLargeDataScenarioTests.LookupDoesNotMove;
begin
  OpenData(Select + ' ORDER BY ID');
  Assert.AreEqual(NameOf(60000), VarToStr(FData.Lookup('ID', 60000, 'NAME')));
  Assert.AreEqual(1, CurrentID);
  Assert.IsTrue(VarIsNull(FData.Lookup('ID', Rows + 1, 'NAME')));
  Assert.AreEqual(1, CurrentID);
end;

procedure TLargeDataScenarioTests.SortOfEveryRow;
var
  Watch: TStopwatch;
begin
  OpenData(Select + ' ORDER BY ID');
  Assert.IsTrue(FData.Locate('ID', 500, []));
  Watch := TStopwatch.StartNew;
  FData.DoSort(['CODE'], [True]);
  Assert.IsTrue(Watch.ElapsedMilliseconds < TimeLimit, Format('%d ms', [Watch.ElapsedMilliseconds]));
  Assert.AreEqual(500, CurrentID, 'the current row stays');
  Assert.AreEqual(Rows, Integer(FData.RecordCount));
  FData.First;
  Assert.AreEqual('', Walk(ServerIds('SELECT ID FROM BIG ORDER BY CODE'), 0, Rows, 1));
end;

procedure TLargeDataScenarioTests.SortByTwoFieldsWithNulls;
begin
  OpenData(Select + ' ORDER BY ID');
  FData.DoSort(['GRP', 'ID'], [True, False]);
  FData.First;
  Assert.AreEqual('', Walk(ServerIds('SELECT ID FROM BIG ORDER BY GRP ASC NULLS FIRST, ID DESC'), 0, Rows, 1));
end;

procedure TLargeDataScenarioTests.BookmarkSurvivesSort;
var
  Mark: TBookmark;
begin
  OpenData(Select + ' ORDER BY ID');
  Assert.IsTrue(FData.Locate('ID', 70000, []));
  Mark := FData.GetBookmark;
  FData.DoSort(['CODE'], [False]);
  FData.First;
  FData.GotoBookmark(Mark);
  Assert.AreEqual(70000, CurrentID);
end;

// without the codes ending in 5, so that there is something to miss
procedure TLargeDataScenarioTests.SearchInSortOrder;
var
  i, Code: Integer;
  Wrong: string;
begin
  OpenData(Select + ' WHERE MOD(CODE, 10) <> 5 ORDER BY CODE');
  FData.FetchAll;
  Assert.IsTrue(FData.Sorted, 'sorted by ORDER BY');
  Wrong := '';
  for i := 0 to 999 do
  begin
    Code := i * 97 mod Rows;
    if FData.ExtLocate('CODE', Code, [eloInSortedDS]) <> (Code mod 10 <> 5) then
      Wrong := Wrong + IntToStr(Code) + ' ';
    if (Code mod 10 <> 5) and (FData.FieldByName('CODE').AsInteger <> Code) then
      Wrong := Wrong + 'at ' + IntToStr(Code) + ' ';
  end;
  Assert.AreEqual('', Wrong);
  Assert.IsFalse(FData.ExtLocate('CODE', 12345, [eloInSortedDS, eloNearest]));
  Assert.AreEqual(12346, FData.FieldByName('CODE').AsInteger, 'nearest');
end;

procedure TLargeDataScenarioTests.SearchInSortOrderBeforeFetchAll;
begin
  OpenData(Select + ' ORDER BY CODE');
  Assert.IsTrue(FData.ExtLocate('CODE', 60000, [eloInSortedDS]));
  Assert.AreEqual(60000, FData.FieldByName('CODE').AsInteger);
end;

procedure TLargeDataScenarioTests.EditedRowMovesToItsPlace;
begin
  FData.Options := FData.Options + [poKeepSorting];
  OpenData(Select + ' ORDER BY ID');
  FData.DoSort(['CODE'], [True]);
  Assert.IsTrue(FData.Locate('ID', 500, []));
  FData.Edit;
  FData.FieldByName('CODE').AsInteger := -1;
  FData.Post;
  Assert.AreEqual(500, CurrentID);
  Assert.AreEqual(1, Integer(FData.RecNo));
  FData.Edit;
  FData.FieldByName('CODE').AsInteger := Rows;
  FData.Post;
  Assert.AreEqual(500, CurrentID);
  Assert.AreEqual(Rows, Integer(FData.RecNo));
  Assert.IsTrue(FData.Sorted);
end;

procedure TLargeDataScenarioTests.SortStaysAfterReopen;
begin
  FData.Options := FData.Options + [poPersistentSorting];
  OpenData(Select + ' ORDER BY ID');
  FData.DoSort(['CODE'], [True]);
  FData.CloseOpen(False);
  FData.First;
  Assert.AreEqual(0, FData.FieldByName('CODE').AsInteger);
  FData.Next;
  Assert.AreEqual(1, FData.FieldByName('CODE').AsInteger);
end;

procedure TLargeDataScenarioTests.FilterWhileFetching;
var
  Count: Integer;
  Wrong: Integer;
begin
  OpenData(Select + ' ORDER BY ID');
  FData.Filter := 'GRP = 5';
  FData.Filtered := True;
  Assert.IsFalse(FData.AllFetched, 'the filter alone does not read every row');
  Count := 0;
  Wrong := 0;
  FData.DisableControls;
  try
    FData.First;
    while not FData.Eof do
    begin
      Inc(Count);
      if FData.FieldByName('ID').AsInteger mod 100 <> 5 then
        Inc(Wrong);
      FData.Next;
    end;
  finally
    FData.EnableControls;
  end;
  Assert.AreEqual(Rows div 100, Count);
  Assert.AreEqual(0, Wrong);
  Assert.AreEqual(Rows div 100, Integer(FData.VisibleRecordCount));
  Assert.IsFalse(FData.Locate('ID', 6, []), 'a row which the filter hides');
  Assert.IsTrue(FData.Locate('ID', 50005, []));
  FData.Filtered := False;
  Assert.AreEqual(Rows, Integer(FData.VisibleRecordCount));
end;

procedure TLargeDataScenarioTests.LimitedScrollForward;
begin
  OpenLimited(Select + ' ORDER BY ID');
  Assert.AreEqual('', Walk(ServerIds('SELECT ID FROM BIG ORDER BY ID'), 0, Rows, 1));
end;

procedure TLargeDataScenarioTests.LimitedScrollFromBothEnds;
begin
  OpenLimited(Select + ' ORDER BY ID');
  CheckBothEnds(ServerIds('SELECT ID FROM BIG ORDER BY ID'), 1000);
end;

procedure TLargeDataScenarioTests.LimitedLocateThenScroll;
var
  Ids: TArray<Integer>;
begin
  OpenLimited(Select + ' ORDER BY ID');
  Ids := ServerIds('SELECT ID FROM BIG ORDER BY ID');
  CheckAround(Ids, 50000, 500);
  // close to the ends
  CheckAround(Ids, 3, 200);
  CheckAround(Ids, Rows - 2, 200);
end;

procedure TLargeDataScenarioTests.LimitedBookmarkFarAway;
var
  Mark: TBookmark;
begin
  OpenLimited(Select + ' ORDER BY ID');
  Assert.IsTrue(FData.Locate('ID', 70000, []));
  Mark := FData.GetBookmark;
  FData.First;
  Assert.AreEqual(1, CurrentID);
  FData.GotoBookmark(Mark);
  Assert.AreEqual(70000, CurrentID);
  Assert.AreEqual('', Walk(ServerIds('SELECT ID FROM BIG ORDER BY ID'), 69999, 300, -1));
  FData.Last;
  FData.GotoBookmark(Mark);
  Assert.AreEqual(70000, CurrentID);
  FData.Next;
  Assert.AreEqual(70001, CurrentID);
end;

procedure TLargeDataScenarioTests.LimitedDescendingOrder;
var
  Ids: TArray<Integer>;
begin
  OpenLimited(Select + ' ORDER BY ID DESC');
  Ids := ServerIds('SELECT ID FROM BIG ORDER BY ID DESC');
  CheckBothEnds(Ids, 500);
  CheckAround(Ids, 50000, 300);
end;

// the condition of the additional queries must not mix with the one of the statement
procedure TLargeDataScenarioTests.LimitedWhereWithOr;
var
  Ids: TArray<Integer>;
begin
  OpenLimited(Select + ' WHERE GRP = 5 OR GRP = 7 ORDER BY ID');
  Ids := ServerIds('SELECT ID FROM BIG WHERE GRP = 5 OR GRP = 7 ORDER BY ID');
  CheckBothEnds(Ids, 500);
  CheckAround(Ids, 50007, 300);
end;

procedure TLargeDataScenarioTests.LimitedWithParameter;
var
  Ids: TArray<Integer>;
begin
  FData.SelectSQL.Text := Select + ' WHERE ID > :MIN_ID ORDER BY ID';
  FData.CacheModelOptions.BufferChunks := 100;
  FData.CacheModelOptions.CacheModelKind := cmkLimitedBufferSize;
  FData.Params.ByName['MIN_ID'].AsInteger := 40000;
  FData.Open;
  Ids := ServerIds('SELECT ID FROM BIG WHERE ID > 40000 ORDER BY ID');
  CheckBothEnds(Ids, 500);
  CheckAround(Ids, 70000, 300);

  FData.Close;
  FData.Params.ByName['MIN_ID'].AsInteger := 90000;
  FData.Open;
  CheckBothEnds(ServerIds('SELECT ID FROM BIG WHERE ID > 90000 ORDER BY ID'), 500);
end;

// the NULL group is at the start, 100 rows of it
procedure TLargeDataScenarioTests.LimitedNullableSortField;
var
  Ids: TArray<Integer>;
begin
  OpenLimited(Select + ' ORDER BY GRP, ID');
  Ids := ServerIds('SELECT ID FROM BIG ORDER BY GRP, ID');
  CheckBothEnds(Ids, 1500);
  CheckAround(Ids, 100000, 300);
  CheckAround(Ids, 1, 300);
end;

// 1000 rows have the same value, ten times the buffer
procedure TLargeDataScenarioTests.LimitedOrderWithEqualValues;
begin
  OpenLimited(Select + ' ORDER BY GRP');
  // the server does not promise an order within a group, only that GRP does not go back
  FData.Last;
  FData.DisableControls;
  try
    var Count := 0;
    var Previous := MaxInt;
    var Seen := TDictionary<Integer, Boolean>.Create;
    try
      while not FData.Bof and (Count < 3000) do
      begin
        var Group := FData.FieldByName('GRP').AsInteger;
        Assert.IsTrue(Group <= Previous, Format('group %d after %d', [Group, Previous]));
        Previous := Group;
        Assert.IsFalse(Seen.ContainsKey(CurrentID), Format('ID %d twice, row %d', [CurrentID, Count]));
        Seen.Add(CurrentID, True);
        Inc(Count);
        FData.Prior;
      end;
      Assert.AreEqual(3000, Count, 'rows read back from the end');
      // three whole groups: 99, 98 and 97
      Assert.AreEqual(97, Previous, 'group after 3000 rows');
    finally
      Seen.Free;
    end;
  finally
    FData.EnableControls;
  end;
end;

procedure TLargeDataScenarioTests.LimitedEditOfSortFieldMovesRow;
begin
  OpenLimited(Select + ' ORDER BY NAME, ID');
  Assert.IsTrue(FData.Locate('ID', 500, []));
  FData.Edit;
  FData.FieldByName('NAME').AsString := NameOf(50000) + 'a';
  FData.Post;
  Assert.AreEqual(500, CurrentID, 'the edited row stays current');
  FData.Prior;
  Assert.AreEqual(50000, CurrentID, 'before it');
  FData.Next;
  Assert.AreEqual(500, CurrentID);
  FData.Next;
  Assert.AreEqual(50001, CurrentID, 'after it');
  CheckAround(ServerIds('SELECT ID FROM BIG ORDER BY NAME, ID'), 499, 5);
end;

procedure TLargeDataScenarioTests.LimitedDeleteInTheMiddle;
var
  Ids: TArray<Integer>;
begin
  OpenLimited(Select + ' ORDER BY ID');
  Assert.IsTrue(FData.Locate('ID', 50000, []));
  FData.Delete;
  Assert.AreEqual(50001, CurrentID);
  FData.Prior;
  Assert.AreEqual(49999, CurrentID);
  Ids := ServerIds('SELECT ID FROM BIG ORDER BY ID');
  Assert.AreEqual(Rows - 1, Integer(Length(Ids)));
  CheckAround(Ids, 49999, 300);
  CheckAround(Ids, 50001, 300);
end;

procedure TLargeDataScenarioTests.LimitedInsertInTheMiddle;
begin
  OpenLimited(Select + ' ORDER BY NAME, ID');
  Assert.IsTrue(FData.Locate('ID', 100, []));
  FData.Insert;
  FData.FieldByName('ID').AsInteger := Rows + 1;
  FData.FieldByName('NAME').AsString := NameOf(50000) + 'a';
  FData.FieldByName('CODE').AsInteger := Rows;
  FData.Post;
  Assert.AreEqual(Rows + 1, CurrentID, 'the new row is current');
  FData.Prior;
  Assert.AreEqual(50000, CurrentID, 'before it');
  FData.Next;
  FData.Next;
  Assert.AreEqual(50001, CurrentID, 'after it');
  CheckAround(ServerIds('SELECT ID FROM BIG ORDER BY NAME, ID'), Rows + 1, 300);
end;

procedure TLargeDataScenarioTests.LimitedLookupAndMissingLocate;
begin
  OpenLimited(Select + ' ORDER BY ID');
  Assert.IsTrue(FData.Locate('ID', 100, []));
  Assert.AreEqual(NameOf(60000), VarToStr(FData.Lookup('ID', 60000, 'NAME')));
  Assert.AreEqual(100, CurrentID, 'after Lookup');
  Assert.IsFalse(FData.Locate('ID', Rows + 1, []));
  Assert.AreEqual(100, CurrentID, 'after a failed Locate');
  FData.Next;
  Assert.AreEqual(101, CurrentID);
  Assert.IsTrue(FData.Locate('NAME', NameOf(60000), []), 'a field which is not the order');
  Assert.AreEqual(60000, CurrentID);
  FData.Prior;
  Assert.AreEqual(59999, CurrentID);
end;

initialization
  TDUnitX.RegisterTestFixture(TLargeDataScenarioTests);

end.
