unit Test.ApiOO;

// The ground of the implementation over the OO API: the master interface and how its status
// reaches the status vector

interface

uses
  System.SysUtils, DUnitX.TestFramework, Test.Support, ib_externals;

type
  [TestFixture]
  TApiOOTests = class(TDatabaseTestCase)
  public
    [Setup]
    procedure Setup; override;
    [TearDown]
    procedure TearDown; override;

    [Test]
    procedure ClientHasMasterInterface;
    [Test]
    procedure ErrorOfACallReachesTheStatus;
    [Test]
    procedure SuccessfulCallClearsTheStatus;
    [Test]
    procedure WarningsAloneAreNoError;
    [Test]
    procedure WarningsFollowTheErrors;
    [Test]
    procedure TextsOutliveTheSource;
    [Test]
    procedure LongStatusIsCutBetweenArguments;
  end;

implementation

uses
  Firebird, FIB, FIBApi, FIBApiLegacy, FIBApiOO, ibase;

const
  // any two error codes
  FirstCode = 335544321;
  SecondCode = 335544322;

procedure TApiOOTests.Setup;
begin
  inherited;
end;

procedure TApiOOTests.TearDown;
begin
  inherited;
end;

procedure TApiOOTests.ClientHasMasterInterface;
begin
  Assert.IsTrue(FIBOOMaster(Database.ClientLibrary) <> nil);
end;

// an attach which the server refuses
function FailedAttach(const Master: IMaster): Boolean;
var
  Provider: IProvider;
  Call: TFIBOOStatus;
begin
  Provider := Master.getDispatcher();
  try
    Call.Start(Master);
    try
      Provider.attachDatabase(Call.Status, 'localhost:no_such_dir/no_such_database.fdb', 0, nil);
    except
      on FbException do ;
    end;
    Result := not Call.Finish;
  finally
    Provider.release();
  end;
end;

procedure TApiOOTests.ErrorOfACallReachesTheStatus;
var
  Status: IFIBApiStatus;
begin
  Assert.IsTrue(FailedAttach(FIBOOMaster(Database.ClientLibrary)), 'failed');
  Status := FIBLegacyApi(Database.ClientLibrary).Status;
  Assert.IsTrue(Status.HasError, 'HasError');
  Assert.IsTrue(Status.ErrorCode <> 0, 'ErrorCode');
  Assert.IsTrue(Length(Status.Messages) > 0, 'Messages');
  Assert.IsTrue(Length(Status.Messages[0].Text) > 0, 'message text');
  Assert.AreEqual(5, Integer(Length(Status.SQLState)), 'SQLState');
end;

procedure TApiOOTests.SuccessfulCallClearsTheStatus;
var
  Master: IMaster;
  Provider: IProvider;
  Call: TFIBOOStatus;
begin
  Master := FIBOOMaster(Database.ClientLibrary);
  Assert.IsTrue(FailedAttach(Master), 'failed');
  Provider := Master.getDispatcher();
  try
    Call.Start(Master);
    try
      Provider.setDbCryptCallback(Call.Status, nil);
    except
      on FbException do ;
    end;
    Assert.IsTrue(Call.Finish, 'succeeded');
  finally
    Provider.release();
  end;
  Assert.IsFalse(FIBLegacyApi(Database.ClientLibrary).Status.HasError);
end;

procedure TApiOOTests.WarningsAloneAreNoError;
var
  Warnings: array [0 .. 2] of ISC_STATUS;
  V: PFIBStatusVector;
begin
  Warnings[0] := isc_arg_gds;
  Warnings[1] := FirstCode;
  Warnings[2] := isc_arg_end;
  FIBSetStatusVector(nil, @Warnings[0]);
  V := StatusVectorArray;
  Assert.AreEqual(Int64(isc_arg_gds), Int64(V^[0]));
  Assert.AreEqual(Int64(0), Int64(V^[1]));
  Assert.AreEqual(Int64(isc_arg_warning), Int64(V^[2]));
  Assert.AreEqual(Int64(FirstCode), Int64(V^[3]));
  Assert.AreEqual(Int64(isc_arg_end), Int64(V^[4]));
end;

procedure TApiOOTests.WarningsFollowTheErrors;
var
  Errors: array [0 .. 4] of ISC_STATUS;
  Warnings: array [0 .. 2] of ISC_STATUS;
  Status: IFIBApiStatus;
begin
  Errors[0] := isc_arg_gds;
  Errors[1] := FirstCode;
  Errors[2] := isc_arg_number;
  Errors[3] := 42;
  Errors[4] := isc_arg_end;
  Warnings[0] := isc_arg_warning;
  Warnings[1] := SecondCode;
  Warnings[2] := isc_arg_end;
  FIBSetStatusVector(@Errors[0], @Warnings[0]);

  Status := FIBLegacyApi(Database.ClientLibrary).Status;
  Assert.AreEqual(1, Integer(Length(Status.Errors)), 'errors');
  Assert.AreEqual(Integer(FirstCode), Integer(Status.Errors[0].Code));
  Assert.AreEqual(42, Integer(Status.Errors[0].Numbers[0]));
  Assert.AreEqual(1, Integer(Length(Status.Warnings)), 'warnings');
  Assert.AreEqual(Integer(SecondCode), Integer(Status.Warnings[0].Code));
end;

procedure TApiOOTests.TextsOutliveTheSource;
var
  First, Second: AnsiString;
  Errors: array [0 .. 7] of ISC_STATUS;
  Status: IFIBApiStatus;
begin
  First := AnsiString('first text');
  UniqueString(First);
  Second := AnsiString('second text, longer');
  UniqueString(Second);
  Errors[0] := isc_arg_gds;
  Errors[1] := FirstCode;
  Errors[2] := isc_arg_string;
  Errors[3] := ISC_STATUS(NativeInt(PAnsiChar(First)));
  // with a length, without a terminating zero where the text ends
  Errors[4] := isc_arg_cstring;
  Errors[5] := 6;
  Errors[6] := ISC_STATUS(NativeInt(PAnsiChar(Second)));
  Errors[7] := isc_arg_end;
  FIBSetStatusVector(@Errors[0], nil);
  FillChar(Pointer(First)^, Length(First), 'x');
  FillChar(Pointer(Second)^, Length(Second), 'x');

  Status := FIBLegacyApi(Database.ClientLibrary).Status;
  Assert.AreEqual(2, Integer(Length(Status.Errors[0].Texts)));
  Assert.AreEqual('first text', string(AnsiString(Status.Errors[0].Texts[0])));
  Assert.AreEqual('second', string(AnsiString(Status.Errors[0].Texts[1])));
end;

procedure TApiOOTests.LongStatusIsCutBetweenArguments;
var
  Errors: array [0 .. 40] of ISC_STATUS;
  I: Integer;
  V: PFIBStatusVector;
begin
  for I := 0 to 19 do
  begin
    Errors[I * 2] := isc_arg_gds;
    Errors[I * 2 + 1] := FirstCode;
  end;
  Errors[40] := isc_arg_end;
  FIBSetStatusVector(@Errors[0], nil);
  V := StatusVectorArray;
  // nine codes and the end fit into the 20 values
  Assert.AreEqual(Int64(FirstCode), Int64(V^[17]));
  Assert.AreEqual(Int64(isc_arg_end), Int64(V^[18]));
end;

initialization

TDUnitX.RegisterTestFixture(TApiOOTests);

end.
