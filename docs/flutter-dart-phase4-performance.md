# Dart Backend Migration: Phase 4 Performance Notes

Date: 2026-11-30

## Scope

Phase 4 covers live EPG parsing, cache behavior, and handling larger catalogue
inputs in the migrated Dart backend. Backend tests only were run; UI tests were
excluded.

## Implementation

- XMLTV account sources are read as file or HTTP streams. Gzip input is
  decompressed incrementally and XML is consumed through `package:xml` events.
  The former fixed 200 MiB source-byte ceiling is removed. The live path keeps
  the Java-compatible 2,000-program result limit and stops reading after it
  finds the next eligible programme. Connection and inactivity timeouts remain.
- EPG remains live and account-scoped. Catalogue rendering does not fetch or
  retain guide data. No EPG cache table, file cache, import job, global source,
  or refresh scheduler was added.
- M3U local and HTTP sources are decoded line by line. The channel stream API
  yields parsed entries as they arrive; list-returning methods remain available
  for existing callers.
- Xtream channel responses are read as streams and decoded one JSON array row
  at a time. The existing list API is preserved, and optional callbacks receive
  completed batches of 250 channels. Cancellation is checked between rows.
- Existing non-EPG cache policies and persistence paths were left intact.

## Synthetic Large-Input Measurements

These measurements compare the prior buffering-style Dart path with the new
streaming implementation on local synthetic files. They are not a Java-versus-
Dart comparison and contain no provider data. Retained RSS is the process RSS
delta measured after the operation; it is not peak memory. Dart VM startup and
JIT compilation dominate the process high-water RSS in these runs.

| Workload | Buffered path | Streaming path | Result |
| --- | ---: | ---: | --- |
| XMLTV, 19,998,012 bytes; 2,001 eligible rows near the beginning plus 120,000 unrelated rows | 21 ms; about 57.3 MiB retained RSS delta | 88 ms; about 2.6 MiB retained RSS delta | Both return 2,000 rows; streaming stops before consuming the irrelevant tail. |
| Xtream JSON, 24,165,781 bytes; 2,000 rows with about 12 KB metadata each | 47 ms; about 72.4 MiB retained RSS delta | 133 ms; about 2.0 MiB retained RSS delta | Both produce 2,000 channels; streaming avoids retaining the full response string and decoded root tree. |

The streaming paths substantially reduce retained duplicate input data on these
fixtures, while taking longer to parse them. These results support the memory
and large-input handling change; they do not establish lower peak RSS or faster
CPU time. The Xtream decoder was optimized from an earlier 303 ms run to 133 ms
by capturing input in chunk segments rather than writing every scanned
character individually.

## Verification

- Full backend migration suite: **1,123 tests passed across 160 test files**
  using the pure Dart runner with loopback access for local HTTP tests.
- Focused EPG, M3U, and Xtream suites passed, including gzip streaming,
  early-stop behavior, local file streaming, batch delivery before EOF,
  cancellation, and escaped JSON split across chunks.
- Dart analyzer: no issues in the changed backend sources and tests.
- Dart formatter check: all changed backend sources and tests are formatted.

