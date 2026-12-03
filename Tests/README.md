# FIBPlus tests

DUnitX tests that compile FIBPlus from `..\Source`. Open `FIBTests.dproj` and run it (Win32).

Each test creates an empty database in the temporary folder and drops it afterwards. A running
Firebird server is needed. Environment variables override the defaults:

| Variable | Default |
|----------|---------|
| `FIB_TEST_SERVER` | `localhost` |
| `FIB_TEST_DIR` | temporary folder of the user; the server account must be able to write there |
| `FIB_TEST_CLIENT` | `fbclient.dll` |
| `FIB_TEST_USER` | `SYSDBA` |
| `FIB_TEST_PASSWORD` | `masterkey` |

## Running from a script

Build in the IDE, then run `.\run-tests.ps1` (optionally `-Filter Test.Transaction`). It writes
`bin\results.xml` and `bin\results.log` and prints the failed tests.
