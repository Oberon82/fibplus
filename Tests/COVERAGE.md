# Test coverage plan

Goal: a safety net before `IFIBClientLibrary` is wrapped. Priority: everything that reaches the
client library (data and transactions). Member lists are in `..\Docs\reference`.

Status: [x] written, [ ] to do. "Written" does not mean passed.

## Known behaviour which fails a test
- `TFIBQuery` returns a `CHAR(10)` value padded to its byte length, 40 characters with a UTF8
  connection (`CharKeepsDeclaredLength`). Left unchanged: applications may rely on it.
- a `config` value over 255 bytes is refused with "maximum size 255 bytes", although the DPB is
  written in version 2 (`LongConfigValueIsSent`). Probably a limit of Firebird, not proven.

## Win64
- `*TypeTests.*.double` fails for -2.5E-300: probably `StrToFloat` of the test, which has no
  80 bit `Extended` there, gives another last bit than the server does. Not proven.

## Memory
`run-tests.ps1 -Leaks` still reports about two dozen tests which keep 20 to 840 bytes, mostly one
per fixture. Not analysed.

## Library errors found by these tests (2026-12-03)
The tests need these fixes in the library; without them they fail.
- `QueryValueAsStr` converted to the system code page and lost other characters
  (`QueryValueAsStrKeepsUnicodeText`)
- a `CHAR` array element longer than declared, but within its bytes, was written without an
  error and could not be read by SQL afterwards (`CharElementOverDeclaredLengthRaises`)
- `OnUpdateRecord` with `uaSkip` left the record pending, but `UpdatesPending` was False
  (`UpdateRecordSkipKeepsPending`)
- `AsBcd` of a parameter rejected 39 digit INT128 values (`*TypeTests.*.int128`)
- a dataset value which starts with byte 0 was posted as NULL (`*DataSet*.char_octets`,
  `varbinary`)
- after `ApplyUpdatesToDatabase` the rows were pending but `UpdatesPending` was False, so
  `CancelUpdates` after a failed `TFIBDatabase.ApplyUpdates` did nothing (`DiscardAfterFailedSave`)
- a database created again under the name of a dropped one got its metadata
  (`RecreatedDatabaseHasNewPrimaryKey`, `RecreatedDatabaseHasNewProcedure`)
- `DropDatabase` kept statement handles (`PreparedQueryAfterRecreate`)
- `DropDatabase` after a metadata lookup: freeing the database raised 08003
  (`DropDatabaseAfterMetadataLookup`; `TearDown` of the other tests reconnects first)
- `isc_cancel_blob` was never loaded: stopping a BLOB write from a progress callback called
  address 0 (`StoppedFileLoadStoresNoPartialBlob`, `StoppedFieldWriteStoresNoPartialBlob`)
- a master-detail link did not reopen the detail when a BLOB parameter changed
  (`MasterDetailByBlobParam`)
- a parameter was found by the start of its name: `shutdown` read `shutdown_delay`
  (`ParamLookupMatchesWholeName`)

## Status vector (`Test.StatusVector.pas`)
The status vector will be wrapped too: errors and warnings must keep reaching the user unchanged.
- [x] codes, `SQLCode`, `SQLState`, arguments, numbers, messages, unicode
- [x] raw `StatusVectorArray`, `CheckStatusVector`, per thread, `OnWarning`
- [x] `TFIBErrorHandler`, lost connection errors, statement timeout (`Test.ErrorHandler.pas`)
- [ ] `TFIBErrorHandler`: `keSecurity`, `ErrorLexems`; `OnExecuteError` with a status vector

## Database and transaction parameters (`Test.Params.pas`)
- [x] `DBParams`, `ConnectParams`, `BeforeConnect`, `CreateDatabase`: asked back from the server
- [x] `TRParams`, `TPBMode`, table reservation, parameters per database: asked back from the server
- [ ] `lc_messages`, `num_buffers`, `force_write` and the other maintenance items

## Arrays, shared handles, error events
- [x] array columns through parameters, fields, dataset and `TFIBArray` (`Test.Arrays.pas`)
- [x] shared database and transaction `Handle` (`Test.SharedHandle.pas`)
- [x] error and update events of datasets and queries (`Test.ErrorPaths.pas`)
- [ ] `OnEditError`, update objects, `daRetry` of `OnDeleteError`

## TFIBTransaction (`Test.Transaction.pas`)
- [x] start / commit / rollback, state errors
- [x] retaining operations
- [x] savepoints, `ExecSQLImmediate`
- [x] `TRParams`, `TPBMode`: isolation, read only, lock conflict
- [x] events, `TransactionID`
- [x] several databases (`AddDatabase`)
- [x] `TimeoutAction` on disconnect
- [ ] `Timeout` timer, `WatchUncommitedUpdates`

## TFIBDatabase (`Test.Database.pas`)
- [x] open, close, wrong password
- [x] `ConnectParams`, `DBParams`, character sets (`Test.Params.pas`)
- [x] create / drop, recreate under the same name, SQL dialect 1 (`Test.DatabaseMethods.pas`)
- [x] `Execute`, `QueryValue(s)`, `Gen_Id` and its cache, `CreateGUIDDomain`
- [x] information (`Test.DatabaseInfo.pas`): server and database info, statistics, transaction
  lists, `GetTableNames`, `GetFieldNames`, context variables, `GetServerTime`, `Capabilities`
- [x] garbage collection counts and write-ahead log values (only form and no failure),
  `Session` timeouts, cancel operation, lost and dropped connection (`Test.Connection.pas`)
- [ ] connection and transaction events, `OnWarning`
- [ ] restore connect timer
- [ ] `ShutDown` / `Online`, blob filters, `LibraryName`

## TFIBQuery (`Test.Query.pas`)
- [x] unicode and null parameters, fetch, `RowsAffected`, duplicate key
- [x] every data type: insert, select, update, null, search (`Test.TypeCases`, `Test.QueryTypes`,
  `Test.DataSetTypes`); BLOB, array, time zones, large values (`Test.SpecialTypes`)
- [x] BLOB copy between parameters, files, progress, stopped writes, swap directory
  (`Test.Blobs.pas`)
- [x] `INT128`, `DECFLOAT` and time zone values in the server format, NaN / infinity, time zones in a
  dataset (`Test.Fb4Types.pas`)
- [ ] BLOB filters
- [x] options `qoStartTransaction`, `qoAutoCommit`, `qoTrimCharFields`, `qoNoForceIsNull`
  (`Test.QueryFeatures.pas`)
- [x] `Prepare`, `Plan`, `ExecWP`, `ExecWPS`, `ExecProcedure`, `ExecuteImmediate`, `CursorName`
- [x] macros, conditions, `MainWhereClause`, `OrderClause`
- [ ] `GroupByClause`, `FieldsClause`, `PlanClause`, several `WHERE` clauses
- [x] batch to query, raw file, `OnBatching`, `OnBatchError`
- [ ] delimited files
- [x] execute events, `OnExecuteError`, `OnSQLFetch`
- [x] `StatementTimeout` (`Test.Connection.pas`)
- [x] `daRetry`, `TransactionEnding` / `TransactionEnded` (`Test.ErrorPaths.pas`)

## TFIBStoredProc (`Test.StoredProc.pas`)
- [x] SQL built from metadata, input and output parameters, deferred build
- [x] `GetParamDefValue`, procedure exception, quoted names

## TFIBDataSet (`Test.DataSet.pas`)
- [x] open, insert, edit, delete, `Locate`
- [x] fetching, `RecordCount`, bookmarks, `UniDirectional` (`Test.DataSetFeatures.pas`)
- [ ] limited cache
- [x] refresh methods and options, generated SQL, generators
- [x] `AutoCommit`, separate update transaction, end of transaction behaviour
- [x] cached updates, `poProtectedEdit` locking
- [x] `OnUpdateRecord`, `OnUpdateError` (`Test.ErrorPaths.pas`)
- [ ] update objects
- [x] master-detail
- [x] sort, filter, extended locate
- [x] save / load, `Cache...` methods
- [x] array fields
- [ ] field classes

## Realistic scenarios
- [x] order with lines: master-detail, generators, cached updates, `TFIBDatabase.ApplyUpdates`,
  failed save and retry or discard (`Test.ScenarioOrders.pas`)
- [x] two users on one row: wait, nowait and snapshot conflicts, stale and deleted rows,
  `poProtectedEdit` locking through commit, rollback and `AutoCommit` (`Test.ScenarioTwoUsers.pas`)
- [x] report while others write: snapshot and read consistency, master-detail, retaining,
  BLOB read later, a writing thread, `psAskRecordCount` (`Test.ScenarioReport.pas`)
- [x] large import: a prepared INSERT with commits on the way, refused rows, savepoints, raw and
  delimited batch files, cached updates with and without `EXECUTE BLOCK` (`Test.ScenarioImport.pas`)
- [x] large dataset of 100000 rows: fetch on demand, `Locate`, bookmarks, sort and filter on the
  client, `cmkLimitedBufferSize` (`Test.ScenarioLarge.pas`)
- [x] threads, each with its own connection: connect and disconnect, query cache, errors and the
  error handler, metadata caches, SQL parsing, BLOBs, cancel (`Test.ScenarioThreads.pas`)
- [x] Latvian letters with `UTF8` and `WIN1257` columns and connection: data, SQL text, names,
  error messages, search, filter and sort on the client, batch files (`Test.ScenarioLatvian.pas`)
- [x] triggers and procedures: server values by RETURNING and refresh, refused insert, update and
  delete, cached updates, cascades, views, selectable procedures (`Test.ScenarioTriggers.pas`)
- [x] component lifecycle: a data module from a stream, freeing in any order, close, reconnect and
  lost connection, nothing left on the server (`Test.ScenarioLifecycle.pas`); two open issues

## Elsewhere, also on the client library (later)
`TFIBEventAlerter`, `TFIBServices`, `TFIBScripter`.

## Client library calls without a test (static analysis, 2026-12-03)
Found by reading which methods call `IFIBClientLibrary` and what the tests use; not measured at run time.
- `TFIBServices`: `isc_service_attach` / `detach` / `query` / `start` (postponed)
- `TFIBEventAlerter`: `isc_event_block`, `isc_que_events`, `isc_event_counts`, `isc_cancel_events`,
  `isc_free` (postponed)
Tests written for the rest of the list (`Test.Connection.pas`, `Test.Blobs.pas`). Left over:
- `isc_database_info` oldest snapshot: `TFIBDatabase.GetOldestSnapshot` is private and has no
  property, nothing calls it
- `ReadBlob` of a BLOB column when `NeedUTFEncodeDDL` (old servers only)
- master-detail takes a binary BLOB only: a text BLOB (`ftMemo`) of the master has no branch in
  `SetParamsFromMaster` (read from the source, not tested)
