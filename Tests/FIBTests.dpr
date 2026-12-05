program FIBTests;

{$APPTYPE CONSOLE}
{$STRONGLINKTYPES ON}

uses
  System.SysUtils,
  {$IFDEF TESTINSIGHT}
  TestInsight.DUnitX,
  {$ENDIF}
  DUnitX.Loggers.Console,
  DUnitX.Loggers.Xml.NUnit,
  DUnitX.TestFramework,
  Test.Support in 'Test.Support.pas',
  Test.Database in 'Test.Database.pas',
  Test.Query in 'Test.Query.pas',
  Test.DataSet in 'Test.DataSet.pas',
  Test.Transaction in 'Test.Transaction.pas',
  Test.StatusVector in 'Test.StatusVector.pas',
  Test.DatabaseInfo in 'Test.DatabaseInfo.pas',
  Test.TypeCases in 'Test.TypeCases.pas',
  Test.QueryTypes in 'Test.QueryTypes.pas',
  Test.DataSetTypes in 'Test.DataSetTypes.pas',
  Test.SpecialTypes in 'Test.SpecialTypes.pas',
  Test.StoredProc in 'Test.StoredProc.pas',
  Test.QueryFeatures in 'Test.QueryFeatures.pas',
  Test.DataSetFeatures in 'Test.DataSetFeatures.pas',
  Test.Connection in 'Test.Connection.pas',
  Test.Blobs in 'Test.Blobs.pas',
  Test.ErrorHandler in 'Test.ErrorHandler.pas',
  Test.Params in 'Test.Params.pas',
  Test.Arrays in 'Test.Arrays.pas',
  Test.SharedHandle in 'Test.SharedHandle.pas',
  Test.ErrorPaths in 'Test.ErrorPaths.pas',
  Test.Fb4Types in 'Test.Fb4Types.pas',
  Test.DatabaseMethods in 'Test.DatabaseMethods.pas',
  Test.LeakMonitor in 'Test.LeakMonitor.pas',
  Test.ScenarioOrders in 'Test.ScenarioOrders.pas',
  Test.ScenarioTwoUsers in 'Test.ScenarioTwoUsers.pas',
  Test.ScenarioReport in 'Test.ScenarioReport.pas',
  Test.ScenarioImport in 'Test.ScenarioImport.pas',
  Test.ScenarioLarge in 'Test.ScenarioLarge.pas',
  Test.ScenarioThreads in 'Test.ScenarioThreads.pas',
  Test.ScenarioLatvian in 'Test.ScenarioLatvian.pas',
  Test.ScenarioTriggers in 'Test.ScenarioTriggers.pas',
  Test.ScenarioLifecycle in 'Test.ScenarioLifecycle.pas',
  Test.ApiOO in 'Test.ApiOO.pas';

procedure RunConsole;
var
  Runner: ITestRunner;
  Results: IRunResults;
begin
  TDUnitX.CheckCommandLine;
  RegisterLeakMonitor;
  Runner := TDUnitX.CreateRunner;
  Runner.UseRTTI := True;
  Runner.FailsOnNoAsserts := True;
  if TDUnitX.Options.ConsoleMode <> TDunitXConsoleMode.Off then
    Runner.AddLogger(TDUnitXConsoleLogger.Create(TDUnitX.Options.ConsoleMode = TDunitXConsoleMode.Quiet));
  Runner.AddLogger(TDUnitXXMLNUnitFileLogger.Create(TDUnitX.Options.XMLOutputFile));
  Results := Runner.Execute;
  if not Results.AllPassed then
    System.ExitCode := EXIT_ERRORS;
  if TDUnitX.Options.ExitBehavior = TDUnitXExitBehavior.Pause then
  begin
    System.Write('Done.. press <Enter> key to quit.');
    System.Readln;
  end;
end;

begin
  try
    {$IFDEF TESTINSIGHT}
    // run-tests.ps1 passes parameters and gets the console runner with its log files
    if ParamCount = 0 then
      TestInsight.DUnitX.RunRegisteredTests
    else
      RunConsole;
    {$ELSE}
    RunConsole;
    {$ENDIF}
  except
    on E: Exception do
    begin
      System.Writeln(E.ClassName, ': ', E.Message);
      System.ExitCode := 2;
    end;
  end;
end.
