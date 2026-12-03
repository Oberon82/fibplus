unit Test.LeakMonitor;

// Memory leak check of every test, on when the environment variable FIB_TEST_LEAKS is 1
// (run-tests.ps1 -Leaks). It counts the blocks of the memory manager of the RTL, so memory
// that FIBPlus keeps on purpose (caches, the first use of a class) shows as a leak too:
// a test which leaks in every run is the one to look at.

interface

procedure RegisterLeakMonitor;

implementation

uses
  System.SysUtils, DUnitX.TestFramework, DUnitX.ServiceLocator;

type
  TRtlLeakMonitor = class(TInterfacedObject, IMemoryLeakMonitor)
  private
    FPreSetup, FPostSetup: Int64;
    FPreTest, FPostTest: Int64;
    FPreTearDown, FPostTearDown: Int64;
    class function Allocated: Int64; static;
  public
    procedure PreSetup;
    procedure PostSetUp;
    procedure PreTest;
    procedure PostTest;
    procedure PreTearDown;
    procedure PostTearDown;
    function SetUpMemoryAllocated: Int64;
    function TearDownMemoryAllocated: Int64;
    function TestMemoryAllocated: Int64;
  end;

{$WARN SYMBOL_PLATFORM OFF}
class function TRtlLeakMonitor.Allocated: Int64;
var
  State: TMemoryManagerState;
  Small: TSmallBlockTypeState;
begin
  GetMemoryManagerState(State);
  Result := Int64(State.TotalAllocatedMediumBlockSize) + Int64(State.TotalAllocatedLargeBlockSize);
  for Small in State.SmallBlockTypeStates do
    Inc(Result, Int64(Small.UseableBlockSize) * Int64(Small.AllocatedBlockCount));
end;
{$WARN SYMBOL_PLATFORM ON}

procedure TRtlLeakMonitor.PreSetup;
begin
  FPreSetup := Allocated;
end;

procedure TRtlLeakMonitor.PostSetUp;
begin
  FPostSetup := Allocated;
end;

procedure TRtlLeakMonitor.PreTest;
begin
  FPreTest := Allocated;
end;

procedure TRtlLeakMonitor.PostTest;
begin
  FPostTest := Allocated;
end;

procedure TRtlLeakMonitor.PreTearDown;
begin
  FPreTearDown := Allocated;
end;

procedure TRtlLeakMonitor.PostTearDown;
begin
  FPostTearDown := Allocated;
end;

function TRtlLeakMonitor.SetUpMemoryAllocated: Int64;
begin
  Result := FPostSetup - FPreSetup;
end;

function TRtlLeakMonitor.TearDownMemoryAllocated: Int64;
begin
  Result := FPostTearDown - FPreTearDown;
end;

function TRtlLeakMonitor.TestMemoryAllocated: Int64;
begin
  Result := FPostTest - FPreTest;
end;

procedure RegisterLeakMonitor;
begin
  if GetEnvironmentVariable('FIB_TEST_LEAKS') <> '1' then
    Exit;
  TDUnitXServiceLocator.DefaultContainer.RegisterType<IMemoryLeakMonitor>(
    function: IMemoryLeakMonitor
    begin
      Result := TRtlLeakMonitor.Create;
    end);
end;

end.
