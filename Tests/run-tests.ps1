# Runs the compiled tests and writes results.xml (NUnit) and results.log (console)
# next to the exe: bin\ for Win32, bin\Win64\ for Win64
param(
  [string]$Filter = '',          # e.g. Test.Transaction or Test.Database.TDatabaseTests
  [int]$TimeoutSeconds = 600,
  [ValidateSet('Win32', 'Win64')]
  [string]$Platform = 'Win32',
  [ValidateSet('Legacy', 'OO')]
  [string]$Api = 'Legacy',    # TFIBDatabase.ClientAPI of the test databases
  [switch]$Leaks                 # memory leak check of every test, see Test.LeakMonitor.pas
)
$bin = Join-Path $PSScriptRoot 'bin'
if ($Platform -eq 'Win64') { $bin = Join-Path $bin 'Win64' }
$exe = Join-Path $bin 'FIBTests.exe'
$xml = Join-Path $bin 'results.xml'
$log = Join-Path $bin 'results.log'
if (-not (Test-Path $exe)) { throw "Build FIBTests.dproj for $Platform first: $exe is missing" }
Remove-Item $xml, $log -ErrorAction SilentlyContinue

# the client from the server folder finds firebird.msg, so error texts are complete;
# a 64-bit exe needs a 64-bit client: FIB_TEST_CLIENT64, a 64-bit server folder or bin\Win64
if ($Platform -eq 'Win64') {
  $client = $env:FIB_TEST_CLIENT64
  if (-not $client) {
    foreach ($candidate in @("$env:ProgramFiles\Firebird\Firebird_5_0\fbclient.dll", (Join-Path $bin 'fbclient.dll'))) {
      if (Test-Path $candidate) { $client = $candidate; break }
    }
  }
  if (-not $client) { throw 'No 64-bit fbclient.dll: set FIB_TEST_CLIENT64 or put it in bin\Win64' }
  $env:FIB_TEST_CLIENT = $client
}
else {
  $client = "${env:ProgramFiles(x86)}\Firebird\Firebird_5_0\fbclient.dll"
  if (-not $env:FIB_TEST_CLIENT -and (Test-Path $client)) { $env:FIB_TEST_CLIENT = $client }
}
if ($Leaks) { $env:FIB_TEST_LEAKS = '1' } else { $env:FIB_TEST_LEAKS = '' }

$env:FIB_TEST_API = $Api

$arguments = @("-xml:`"$xml`"", '-exitbehavior:Continue')
if ($Filter) { $arguments += "-run:$Filter" }
$process = Start-Process $exe -ArgumentList $arguments -WorkingDirectory $bin -NoNewWindow -PassThru `
  -RedirectStandardOutput $log
$null = $process.Handle
if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
  $process.Kill()
  Write-Output "TIMEOUT after $TimeoutSeconds s, see $log"
  exit 3
}

if (-not (Test-Path $xml)) {
  Write-Output "No result file, exit code $($process.ExitCode), see $log"
  exit 2
}
[xml]$result = Get-Content $xml -Raw -Encoding UTF8
$cases = $result.SelectNodes('//test-case')
$failed = @($cases | Where-Object { $_.success -eq 'False' })
Write-Output "$Platform $Api`: $($cases.Count) tests, $($failed.Count) failed or with errors"
foreach ($case in $failed) {
  Write-Output "--- $($case.name)"
  Write-Output $case.failure.message.InnerText.Trim()
}
exit $process.ExitCode
