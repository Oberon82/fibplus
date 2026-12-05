unit Test.Support;

interface

uses
  System.SysUtils, FIBDatabase;

type
  // Every test gets its own empty database, dropped in TearDown
  TDatabaseTestCase = class
  private
    FDatabase: TFIBDatabase;
    FTransaction: TFIBTransaction;
  protected
    // The API of the databases of a test: FIB_TEST_API=OO selects the object oriented one
    function TestAPI: TFIBClientAPI; virtual;
    // for a database which a test creates itself
    procedure UseTestAPI(const Db: TFIBDatabase);
    procedure ExecSQL(const SQL: string);
    // A new empty database; the caller drops and frees it
    function NewDatabase: TFIBDatabase;
    // Another attachment to the test database; the caller frees it
    function NewConnection: TFIBDatabase;
    // The server drops the attachment of Database, which does not know it yet
    procedure KillAttachment;
    // Runs Work, calling Cancel from another thread until Work has ended
    procedure RunWhileCancelling(const Work, Cancel: TProc);
    property Database: TFIBDatabase read FDatabase;
    property Transaction: TFIBTransaction read FTransaction;
  public
    procedure Setup; virtual;
    procedure TearDown; virtual;
  end;

implementation

uses
  System.Classes, System.IOUtils, System.SyncObjs, FIBQuery;

// Defaults match a local server set up for the samples; override with environment variables
function Setting(const Name, Default: string): string;
begin
  Result := GetEnvironmentVariable(Name);
  if Result = '' then
    Result := Default;
end;

function TDatabaseTestCase.TestAPI: TFIBClientAPI;
begin
  if SameText(Setting('FIB_TEST_API', ''), 'OO') then
    Result := apiOO
  else
    Result := apiLegacy;
end;

procedure TDatabaseTestCase.UseTestAPI(const Db: TFIBDatabase);
begin
  Db.ClientAPI := TestAPI;
end;

function TDatabaseTestCase.NewDatabase: TFIBDatabase;
var
  FileName: string;
begin
  // The server process creates the file, so its account needs access to the folder
  FileName := TPath.Combine(Setting('FIB_TEST_DIR', TPath.GetTempPath),
    'fibtest_' + TGUID.NewGuid.ToString.Trim(['{', '}']) + '.fdb');

  Result := TFIBDatabase.Create(nil);
  UseTestAPI(Result);
  try
    Result.DBName := Setting('FIB_TEST_SERVER', 'localhost') + ':' + FileName;
    Result.LibraryName := Setting('FIB_TEST_CLIENT', 'fbclient.dll');
    Result.SQLDialect := 3;
    Result.DBParams.Text :=
      'USER ' + QuotedStr(Setting('FIB_TEST_USER', 'SYSDBA')) + sLineBreak +
      'PASSWORD ' + QuotedStr(Setting('FIB_TEST_PASSWORD', 'masterkey')) + sLineBreak +
      'DEFAULT CHARACTER SET UTF8';
    Result.CreateDatabase;

    // CreateDatabase takes statement text in DBParams, Open takes DPB items
    Result.Close;
    Result.DBParams.Clear;
    Result.ConnectParams.UserName := Setting('FIB_TEST_USER', 'SYSDBA');
    Result.ConnectParams.Password := Setting('FIB_TEST_PASSWORD', 'masterkey');
    Result.ConnectParams.CharSet := 'UTF8';
    Result.Open;
  except
    Result.Free;
    raise;
  end;
end;

function TDatabaseTestCase.NewConnection: TFIBDatabase;
begin
  Result := TFIBDatabase.Create(nil);
  UseTestAPI(Result);
  try
    Result.DBName := FDatabase.DBName;
    Result.LibraryName := FDatabase.LibraryName;
    Result.SQLDialect := 3;
    Result.DBParams.Assign(FDatabase.DBParams);
    Result.Open;
  except
    Result.Free;
    raise;
  end;
end;

procedure TDatabaseTestCase.KillAttachment;
var
  Other: TFIBDatabase;
  ID: Int64;
begin
  ID := FDatabase.AttachmentID;
  Other := NewConnection;
  try
    Other.Execute(Format('DELETE FROM MON$ATTACHMENTS WHERE MON$ATTACHMENT_ID = %d', [ID]));
  finally
    Other.Free;
  end;
  // the server closes it asynchronously
  Sleep(500);
end;

procedure TDatabaseTestCase.RunWhileCancelling(const Work, Cancel: TProc);
var
  Done: TEvent;
  Thread: TThread;
  CancelProc: TProc;
begin
  CancelProc := Cancel;
  Done := TEvent.Create(nil, True, False, '');
  try
    Thread := TThread.CreateAnonymousThread(
      procedure
      begin
        while Done.WaitFor(300) = wrTimeout do
          try
            CancelProc();
          except
            // the test sees that Work was not cancelled
          end;
      end);
    Thread.FreeOnTerminate := False;
    Thread.Start;
    try
      Work();
    finally
      Done.SetEvent;
      Thread.WaitFor;
      Thread.Free;
    end;
  finally
    Done.Free;
  end;
end;

procedure TDatabaseTestCase.Setup;
begin
  FDatabase := NewDatabase;
  FTransaction := TFIBTransaction.Create(nil);
  FTransaction.DefaultDatabase := FDatabase;
  FDatabase.DefaultTransaction := FTransaction;
end;

procedure TDatabaseTestCase.TearDown;
begin
  try
    if (FTransaction <> nil) and FTransaction.Active then
      FTransaction.Rollback;
    if (FDatabase <> nil) and FDatabase.Connected then
    begin
      // Reconnecting ends the internal transaction, which DropDatabase would leave behind;
      // TDatabaseTests.DropDatabaseAfterMetadataLookup tests that case
      FDatabase.Close;
      FDatabase.Open;
      FDatabase.DropDatabase;
    end;
  finally
    FreeAndNil(FTransaction);
    FreeAndNil(FDatabase);
  end;
end;

// Runs one statement in its own transaction and commits it
procedure TDatabaseTestCase.ExecSQL(const SQL: string);
var
  Query: TFIBQuery;
begin
  Query := TFIBQuery.Create(nil);
  try
    Query.Database := FDatabase;
    Query.Transaction := FTransaction;
    Query.SQL.Text := SQL;
    if not FTransaction.Active then
      FTransaction.StartTransaction;
    Query.ExecQuery;
    FTransaction.Commit;
  finally
    Query.Free;
  end;
end;

end.
