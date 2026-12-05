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
| `FIB_TEST_API` | legacy; `OO` runs the tests with `ClientAPI = apiOO` |

## Running from a script

Build in the IDE, then run `.\run-tests.ps1` (optionally `-Filter Test.Transaction`). It writes
`bin\results.xml` and `bin\results.log` and prints the failed tests.

- `-Platform Win64` runs `bin\Win64\FIBTests.exe` (build the Win64 target first). It needs a 64-bit
  `fbclient.dll`: `FIB_TEST_CLIENT64`, the folder of a 64-bit Firebird 5 server, or `bin\Win64`.
- `-Api OO` runs the tests with the object oriented API (sets `FIB_TEST_API`).
- `-Leaks` checks every test for memory leaks (`Test.LeakMonitor.pas`). The check counts the memory of
  the RTL memory manager, so memory kept on purpose (caches, the first use of a class) shows as well.
