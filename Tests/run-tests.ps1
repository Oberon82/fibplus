# Runs the compiled tests and writes bin\results.xml (NUnit) and bin\results.log (console)
param(
  [string]$Filter = '',          # e.g. Test.Transaction or Test.Database.TDatabaseTests
  [int]$TimeoutSeconds = 600
)
$bin = Join-Path $PSScriptRoot 'bin'
$exe = Join-Path $bin 'FIBTests.exe'
$xml = Join-Path $bin 'results.xml'
$log = Join-Path $bin 'results.log'
if (-not (Test-Path $exe)) { throw "Build FIBTests.dproj first: $exe is missing" }
Remove-Item $xml, $log -ErrorAction SilentlyContinue

# the client from the server folder finds firebird.msg, so error texts are complete
$client = "${env:ProgramFiles(x86)}\Firebird\Firebird_5_0\fbclient.dll"
if (-not $env:FIB_TEST_CLIENT -and (Test-Path $client)) { $env:FIB_TEST_CLIENT = $client }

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
Write-Output "$($cases.Count) tests, $($failed.Count) failed or with errors"
foreach ($case in $failed) {
  Write-Output "--- $($case.name)"
  Write-Output $case.failure.message.InnerText.Trim()
}
exit $process.ExitCode
