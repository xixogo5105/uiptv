# Flutter Dart backend migration testing

**Gate status: Stage 1 and Stage 2 are complete. Stage 3 is complete for the backend-only scope: the full inventory-mapped Dart regression passes with no failures or skips.**

The Java suite is the behavioural reference. Per the user’s scope direction,
Phase 1 and 2 porting covers backend tests in `core` and `api-server` only.
JavaFX desktop UI/player tests and `lightweight-ui` tests remain in the complete
Java inventory, marked out of scope for this backend migration. The application
still uses the Java backend through its HTTP client. Dart server, provider, and
persistence tests require Dart implementations at their respective entry points.

## Java test discovery

The [case inventory](flutter-dart-java-test-inventory.tsv) was captured on
`9eb135c4` with the Java test edits later committed in `6e540b1b`. It combines
source declarations with Maven Surefire results. Every reported invocation
reconciled to one source declaration. Parameterized and dynamic invocations
contribute individually to the result totals.

| Maven test source set | Java files | Test declarations | Passed | Skipped |
| --- | ---: | ---: | ---: | ---: |
| `core/src/test/java` | 151 | 754 | 767 | 1 |
| `api-server/src/test/java` | 47 | 202 | 202 | 0 |
| `javafx-app/src/test/java` | 66 | 378 | 378 | 0 |
| `lightweight-ui/src/test/java` | 1 | 8 | 8 | 0 |
| **Total** | **265** | **1,342** | **1,355** | **1** |

The 265 Java files include six support sources without a test declaration.
The root Maven configuration, module POMs, desktop profile, and CI definitions
were checked for additional test roots. The Android and shared Gradle test roots
contain Kotlin tests. Their coverage is outside this Java count.

Each inventory row points to the original method, JUnit annotations, direct
assertion and verification calls, fixture indicators, and Dart counterpart when
present. Direct call counts describe the source. Helpers, inherited lifecycle
hooks, loops, parameter sources, and generated cases need their own review
during translation. The checked-in JSON and XML fixtures are under
`core/src/test/resources` and `api-server/src/test/resources`. The Java source
remains the authority for fixture values and expected outcomes.

The baseline command ran on macOS arm64 with OpenJDK 27.0.1.1 and the Maven
wrapper. JavaFX used the Headless Glass platform and AWT headless mode.

```sh
JAVA_TOOL_OPTIONS='-Dglass.platform=Headless -Djava.awt.headless=true' ./mvnw -B -fae test
```

The reactor completed successfully with zero failures and errors. A full
rerun at `6e540b1b` returned the same totals.
`ChannelMetadataSizeProbeTest.rebuildSameCatalogueWithCompactImportMetadata`
is opt-in in Java and was skipped because `uiptv.metadata.fixture` was unset.
It passed separately with a synthetic SQLite database created from the
baseline schema in `/private/tmp`. The fixture covered Stalker, Xtream, and
M3U rows across the live, VOD, and series tables. It is a functional fixture
and is too small to establish catalogue storage or performance results.

```sh
./mvnw -B -pl core -Dtest=ChannelMetadataSizeProbeTest \
  "-Duiptv.metadata.fixture=$uiptv_probe_path/catalogue.db" \
  "-Duiptv.metadata.output=$uiptv_probe_path/out" test
```

The Dart counterpart remains due. Preserve the checks on unchanged source
data and rebuilt row equality.

## Current backend-only migration status

The user narrowed the migration to backend tests only. The raw Java inventory
contains 956 declarations in `core` and `api-server`. Twenty-two `core`
declarations are UI-only and excluded: 11 localization cases, four embedded
player layout cases, four player path display cases, two resolution display
cases, and one remote-sync UI bridge case. All `javafx-app` and
`lightweight-ui` tests are also excluded. This leaves **933 applicable backend
declarations** and one documented legacy EPG-mapping exception: its saved
matcher behavior was removed by migration 0222 and must not be restored.

| Backend-only port status | Result |
| --- | ---: |
| Applicable Java declarations mapped to Dart | 933 / 933 |
| Mapped declarations missing a Dart test | 0 |
| Documented non-portable legacy exceptions | 1 |
| Explicit mapped backend Dart test files selected | 157 |
| Visible Dart test invocations in the mapped selection | 948 |
| Passed in latest regression | 948 |
| Remaining explicit `UnimplementedError` failures | 0 |
| Hidden test-runner checks passed | 159 |
| Assertion failures | 0 |
| Skipped | 0 |
| Test-file load checks passed | 157 |
| Test-file load errors | 0 |
| Loopback integration tests | Passed with local socket permission |

The latest complete selection is report
`/private/tmp/uiptv-stage3-backend-regression-158-mapped-final.json`. It runs every Dart test file named by an applicable
`core` or `api-server` inventory row. It uses the cached `package:test` runner
directly from the writable staging copy and does not invoke Flutter test
auto-discovery. The command passes those inventory-mapped file paths explicitly,
so UI tests and the unmapped `javafx-app` update checker port are excluded. Both
broad end-to-end contracts now execute their Dart backend flows. The regression
has no assertion failures, skips, compilation errors, or test-file load errors.
The initial Stage 2
baseline had 24 assertion failures: 22 expected-exception checks reached
unimplemented operations, and two exposed player-command differences. The
command parser has since been ported and its focused tests pass. The Stalker
portal parser now preserves MAC-only versus device-identified account grouping,
identity matching, imported metadata, and account-name collision behavior; its
12 mapped tests and four adjacent Stalker parser tests pass. The local HTTPS
certificate store now persists a self-signed X.509 certificate in PKCS#12,
extends host SAN entries while preserving the RSA key, and restricts its files
to the owner. The HTTPS listener serves the local manifest; focused certificate
and loopback lifecycle tests pass.
Xtream credential JSON normalization, grouped and individual account imports,
and the account-save credential/MAC guards now follow the Java behavior. The
INI reader also preserves database-path lookup, absolute thumbnail-cache path
validation, and TTL parsing in hours or days. Their focused suites pass.
The web activity log now writes and reads bounded file-backed request entries,
describes web/API routes and result codes, and notifies listeners without
letting a failing listener interrupt logging. Its 10 focused cases pass.
Account directory reads preserve database-ID versus name-keyed lookup, hydrate
session-only Stalker tokens on every read path, clear cached tokens for blank
values or changed account credentials, and retain a resolved portal endpoint
when a pin-only save omits it. Fresh cached series lookup returns the
category-scoped cache without reconnecting. All eight account directory and
session-token cases pass. Playback media inspection applies Java-compatible
URL hints, probe headers, response content types and media signatures, with
Stalker on-demand fallback; all eight focused cases pass.
The M3U parser edge adapter now covers category fallback, title and DRM parsing,
Clear Key fallback, URL classification, source validation, and incomplete entry
boundaries; its four focused cases pass. Account snapshots retain their source
values after mutation and create independent media-mode adapters; all three
snapshot/context cases pass. Stalker bulk import now groups MAC-only and
device-bound accounts separately, merges follow-up MACs, and assigns unique
portal names; all three integration cases pass.
Stalker cache helpers now derive named genres from channel metadata, group
channels and orphan rows, add the synthetic uncategorized category only when
needed, detect stalled or incomplete pages, and parse provider catalogue JSON.
All four focused helper cases pass.
The Desktop API v1 HTTP route contract now returns the v1 health body, JSON
404s, method and bounded-pagination errors, account/reference not-found
responses, tested allowlisted translation batches, and guarded cache/bookmark
deletion results. All 14 gateway route cases pass.
The bookmark application contract now covers save validation and duplicate
detection, category/channel JSON snapshots, cached and injected live category
resolution, paging, category-grouped M3U output, ordering/deletion, recent
bookmark promotion, and account/mode bookmark-ID snapshots. All seven focused
cases pass. This remains an in-memory service contract; Dart SQLite persistence
and production account/category adapters are still unverified.
Shared account cache reload helpers now normalize provider categories, merge
channels by Java identity precedence, retain visible catalogue rows, calculate
censoring outcomes, build provider request parameters, and group local M3U
entries through the shared playlist parser. All four mapped helper cases pass.
The account reloader factory also returns fresh Stalker, Xtream, or M3U
instances per reload; its mapped request-scope case passes.
Cache clear operations now model account-scoped and global table clearing,
portal URL removal, live row replacement, and rollback outcomes for a missing
table. All four mapped cases pass against a mutable database fixture; SQLite
transactions and freelist compaction are still unverified.
Account information fields and status enums now round-trip through a
fixture-backed repository; its mapped case passes, while durable SQLite writes
remain unverified.
Player guide lookup now gates disabled/invalid requests, resolves local account,
category, and channel IDs through account-scoped adapters, and summarizes live
current/next programmes without adding guide data to catalogue rows. All three
mapped player EPG cases pass.
Static asset routes now serve CSS, JavaScript, manifest, image, font, SPA HTML,
and icon files from a canonical web root, return 404/405 for missing files and
disallowed methods, enforce MIME rules, and reject unsafe classpath paths. All
eight static asset HTTP cases pass.
The static web file resolver canonicalizes the root and target, checks regular
files remain within that root after resolving symlinks, rejects decoded
traversal, and reads resolved files as UTF-8. All four resolver cases pass.
VOD watch state now canonicalizes colon-delimited IDs, scopes exact reads and
removals by account and category, and falls back to the newest matching record
when a category variant is requested. All three watch-state service cases pass.
Provider image URLs now keep absolute and inline sources, resolve root and
relative paths against the discovered portal before the account URL, and use
the local server origin as fallback. All four image normalizer cases pass.
Episode titles now preserve descriptive names, collapse generic provider
labels, and format Urdu season and episode ordinals without duplicating the
numbered label. All four episode-title cases pass.
Version metadata now skips Maven placeholders and blank values, honors the
resource/package/Maven/local fallback order, and keeps a stable release URL and
description fallback. All four version-manager cases pass.
Backend logging now tracks quiet/verbose defaults, ignores blank level updates,
resolves runtime settings before configuration values, and recognizes and
strips every Java `show-logs` spelling. All eight logging cases pass.
Provider URL parsing, account naming, Xtream query extraction, MAC validation,
and the Stalker decorative-codepoint sanitizer now share one utility port. Its
five utility tests pass, and both account importers use those helpers.
Detached account copies isolate cache reload mutations, MAC-specific copies
start disconnected and extend the MAC list, and Stalker MAC verification
restores the original MAC after every outcome. The four account-copy tests and
five MAC-verification cases pass. The separate cache reload behavior contracts
in the same suite remain pending.
Provider fetch diagnostics now report missing targets, transport failures,
non-200 responses, and empty 200 bodies, while preserving the legacy empty
string on failure. All six diagnostic cases pass.
Watching Now VOD resolution now keeps saved titles and logos while filling
provider-only metadata; Watching Now series resolution deduplicates composite
series IDs and falls back through cached catalogue rows and saved snapshots.
All six resolver cases pass. Provider EPG time conversion and programme parsing
now handle absolute and Unix timestamps, common IANA zones, provider-declared
zones, base64 text, channel filtering, range limits, and overlapping schedule
normalization. XMLTV indexing resolves channel aliases and ambiguities, retains
icons, and completes missing programme stops; the EPG name-rule and provider
schedule routing contracts also pass. The four timestamp cases and seven EPG
guide cases are green. The timezone adapter currently recognizes the common
zones exercised by the migrated contracts and falls back to UTC for unknown
zone names. HTTP request helpers now cover pinned host headers, request options,
sensitive log redaction, bounded body reads, and delegate cancellation; all
seven HTTP helper cases pass. The live-guide HTTP projection and read-only EPG
settings endpoint also pass their four focused cases. Published M3U8 bookmark
entries, host-aware playlist responses, and binge-watch playlist/episode
redirect handling now pass all 11 HTTP migration cases. Catalog category,
channel, series detail, series episode, VOD detail, and paged web-channel JSON
handlers preserve the Java query defaults, response shapes, and bounded
pagination inputs; all eight focused handler cases pass. Configuration sync
now preserves transferable values, keeps the target's player paths by default,
copies them only when requested, and always retains the target filter-lock hash.
Its column list is generated from the SQL baseline and checked against the
baseline fixture; all three synchronization behavior cases pass.
Desktop API account summaries now expose card data while omitting credentials
and provider URLs, and channel DTOs expose playability and bookmark state without
provider IDs or playback commands; all three DTO privacy cases pass.
The reusable desktop channel, bookmark, and Watching Now episode DTOs now keep
only display data plus opaque playback references; all five mapped cases pass.
The Watching Now application fixture now covers episode cache selection, watched
flags, optional live fetches, snapshots, series watch state, and VOD row actions;
all five application cases pass. These remain fixture-backed tests and do not
replace the Java suite's SQLite persistence checks.
The Watching Now VOD and series action handlers now enforce Java's method,
required-field, and account-existence rules before calling save/remove actions;
all four handler cases pass.
Watching Now series episode HTTP output now falls back from an empty cache to
the saved snapshot and serializes watched state as Java's `"1"`/`"0"` values.
The VOD endpoint emits newest-first rows with saved title/logo precedence,
provider metadata, and a play item; all three focused HTTP cases pass.
HTTP final-URI resolution now returns the last redirect and falls back to the
request URI when the redirect list exceeds Java's configured default limit;
both mapped edge cases pass.
Stalker endpoint discovery now checks `xpcom.common.js`, probes the ordered
known paths, recognizes handshake tokens, and preserves Java URL normalization,
fallback, and network-error behavior; all seven focused cases pass.
The proxy request handler now validates methods and sources, forwards HEAD,
handles OPTIONS locally, preserves Host across numeric redirects, scopes cookies
by authority, streams live responses without an idle timeout, and limits HLS
playlist buffering to 4 MiB. All seven loopback HTTP integration contracts
pass. Stalker playback URL helpers now merge missing stream/token query values,
parse create-link responses, normalize episode placeholders and relative stream
bases, retry alternate live commands with token refresh and cancellation,
sanitize query parameters, and construct the loopback DRM browser handoff. All
15 mapped PlayerService contracts pass. The complete mapped backend run is
report 142: 846 visible passes, 104 explicit `UnimplementedError` failures,
160 hidden checks passed, and no skips, assertion failures, compilation errors,
or test-file load errors. Xtream cache reload now covers grouped credentials,
bulk lookup with category fallback, VOD-only category persistence, orphan
grouping, secondary mode categories, and keeping the previous cache after a
category failure. Its seven mapped cases pass against an injected repository
and transport fixture. Stalker reload now retries the three documented bulk request
shapes, falls back to category paging, compacts 2,000-row catalogues, retries an
explicit pagination shape, and retains the old snapshot on page failure. Its
five mapped cases pass; the 24 MB case uses a decoded fixture rather than the
Java loopback/gzip/SQLite route, so database durability and freelist validation
remain open. Null and missing-account catalogue entry points now return the
Java empty/default results; the facade's database account adapter remains open.
Bookmark save, lookup, toggle, and category cleanup also pass in the in-memory
fixture, while SQLite persistence remains open.

Stage 1 is complete for the selected backend scope: every applicable Java test
declaration has a Dart counterpart, with parameterized Java cases represented
by all their Dart invocations. The 11 UI-only core declarations and every UI
module test remain explicitly out of scope. Original Java tests remain
untouched. The current Stage 3 results below do not constitute final migration
acceptance.

The latest batch added 183 declarations: account catalogue/cache persistence
(5), cache reload and MAC verification (21), popup backend persistence (3),
HTTP Desktop API v1 gateway (31), M3U8 publication (21), streaming proxy
(18), metadata lookup (18), catalogue application service and helper coverage
(23), player and Stalker playback services (24), backup archive handling (9),
backend logging (8), and the backend portions of two end-to-end flows. Each
new test file was run directly before the full selection. The final full run
reported 948 visible invocations, including parameterized cases.

Some Java-only mechanisms have explicit Dart replacements in the inventory:
reflection-only private helper checks now assert the corresponding visible
Dart behavior contract; Java embedded HTTP server cases use scripted transport
contracts; database backup and WAL cases retain archive, restoration, row, and
integrity expectations for the Dart database adapter; and the SLF4J property
checks are replaced by language-neutral backend logging and argument contracts.
The mixed end-to-end tests retain their backend account, cache, sync, playback,
and HTTP API checks. Their SPA/PWA asset checks and UI locale-formatting
assertions are excluded under the user's backend-only scope and called out in
the inventory.

The full selection remains red because Dart backend operations remain
unimplemented. The initial Stage 2 classification and current Stage 3
checkpoint are recorded separately. The original Java tests remain the source
of truth throughout the migration.

## Dart test ports

The batch notes below record earlier checkpoints and their then-current counts;
the current totals and baseline above supersede those historical snapshots.

The first 11 mapped declarations cover release metadata and version comparison,
external-player argument parsing, codec aliases, and resolution labels. They
call existing Dart code using Flutter's VM test runner. Release metadata tests
use a mock HTTP transport. The version comparison test supplies a deterministic
current version because the Dart comparator receives that version explicitly.
Command tests pass a fixed valid URL through the production argument builder
and assert the complete argument array without starting a player.

| Run on macOS arm64 with Flutter 3.50.1 and Dart 3.14.0 | Result |
| --- | --- |
| `flutter test --reporter expanded` before adding migration tests | 156 passed, 4 failed |
| `flutter test test/migration --reporter expanded` | 9 passed, 2 failed |
| `flutter test --reporter expanded` with migration tests and concurrent hover-policy tests | 168 passed, 6 failed |
| `flutter test --reporter json` rerun | 168 passed, 6 failed. Same six cases. |
| `flutter analyze` | No issues |
| `flutter analyze test/migration` | No issues |
| `dart format --output=none --set-exit-if-changed test/migration` | Clean |

Run the Dart commands from `desktop_flutter`. The two failures in the ported
tests are behavioural differences in the existing Dart player-argument builder.
The test runner reached the production function in both cases.

| Case | Java expectation | Observed Dart behaviour |
| --- | --- | --- |
| `testParseInvalidCommand` | Reject a whitespace-only command with an argument error and the original error message | Returns an argument list containing only the stream URL |
| `parseCommand_preservesQuotedArgumentsAndEscapedQuotes` | Preserve a quoted program path, a single-quoted title, and an escaped double quote | Splits the title into multiple tokens and loses the intended escaped-quote argument |

The four pre-existing Flutter failures are the two 480px account pane checks
(`390.0` and `440.0` observed), the television-logo fallback (the widget finder
returned no match), and the selected light pill opacity (`0.08` observed,
`0.13` expected). The full Flutter suite still fails before backend changes.

## Playlist parser baseline

The standalone port uses the existing Flutter project's Dart package with
`package:test`. Its fixtures call the declared Dart parser entry points.
Business logic remains unimplemented and the application keeps its current
Java-backed path. Remote fixtures use a mock HTTP client and two DRM fixture
values were replaced with synthetic values of the same format.

| Verification in the writable copy | Observed result |
| --- | --- |
| `flutter pub get --offline` | Passed using a writable copy of the cached SDK and dependencies |
| `dart test test/migration/m3u_playlist_parser_test.dart --reporter json` | 19 expected failures from missing parser functionality, zero skipped. Seventeen cases reported an unimplemented parser operation directly. The I/O tests expected their contract errors and instead received the unimplemented parser error. |
| `dart compile kernel test/migration/m3u_playlist_parser_test.dart` | Passed |
| `dart analyze lib/backend/m3u_playlist_parser.dart test/migration/m3u_playlist_parser_test.dart` | No issues |
| `dart format --output=none --set-exit-if-changed lib/backend/m3u_playlist_parser.dart test/migration/m3u_playlist_parser_test.dart` | Clean |
| `flutter test --no-pub --reporter json` | The runner failed to load all 37 test files because the sandbox denied the runner's loopback bind. This run produced no application-level results. |

The parser run provides partial Stage 2 evidence. Stage 2 requires the full
applicable port and a Flutter test runner that can bind its loopback socket.

## Account import and cache category baseline

The next batch adds 11 account parsing cases and four cache category cases.
The account fixtures cover conversion toggles, URL and naming rules, and
synthetic credentials. The cache fixtures check category order, populated
and empty groups, merged channel counts, and immutable input lists. The six
account persistence cases and the cache reload integration tests remain open.

Running the three standalone M3U files with `dart test` executed 34 cases.
All 34 reported missing backend functionality and none were skipped. This
includes the 19 playlist parser cases from the earlier run. Dart analysis and
format checks passed for `lib/backend` and `test/migration`.

```sh
dart test test/migration/m3u_account_parser_test.dart \
  test/migration/m3u_playlist_parser_test.dart \
  test/migration/m3u_cache_category_filter_test.dart --reporter json
```

A new `flutter test --no-pub --reporter json` attempt failed to load all 39
test files. The sandbox still denies the Flutter runner's loopback bind.

## Provider data utility baseline

The next batch ports 16 Java declarations for channel metadata compaction,
HTML entity decoding, image URL normalization, episode title formatting, and
Xtream credential selection and serialization. The compaction tests use the
same checked-in channel-field policy as Java. The image tests pass a
controlled local base URL without making requests. The title tests take
explicit English and Urdu locale tags to preserve the locale fixtures
without mutating global state. Credential fixtures are synthetic.

From `desktop_flutter`, the cumulative standalone run executed all 50 cases
with zero skips. All 50 reported missing backend operations. Dart analysis
and formatting passed for `lib/backend` and `test/migration`.

```sh
dart test test/migration/m3u_*_test.dart \
  test/migration/provider_metadata_test.dart \
  test/migration/xtreme_credentials_test.dart --reporter json
```

The full `flutter test --no-pub --reporter json` run could not load any of its
41 files because the sandbox denied the runner's loopback bind. This remains
a runner infrastructure failure.

## Account, provider catalogue, and server settings baseline

The next batch maps 45 Java declarations to new Dart tests. The batch covers
stored theme values, account status and category identities, account
snapshots and detached copies, publication selection equality, server
addressing, LAN pairing-key storage and revocation, Xtream catalogue reading,
Stalker import parsing, and playback URL selection. The Xtream cases use
lazy generated JSON for the large input and mock HTTP responses for the
provider fallback path. Stalker and playback fixtures use synthetic
hardware identifiers and credentials. The Java reflection server lifecycle
cases remain open.

All existing migration files now run with the standalone Dart test runner.
The three early test files use `package:test` in place of Flutter's test
assertion import. Their test bodies are unchanged.

| Verification from `desktop_flutter` | Observed result |
| --- | --- |
| `dart test test/migration --reporter json` | 106 cases ran with zero skips. Ten passed, 94 reached unimplemented backend operations, and two exposed the existing player argument differences. |
| `dart analyze --fatal-infos lib/backend test/migration` | No issues |
| `dart format --output=none --set-exit-if-changed lib/backend test/migration` | Clean |
| `flutter test --no-pub --reporter json` | The runner failed to load all 49 files because the sandbox denied the loopback socket. |

The test inventory maps 104 declarations to Dart. The complete Java suite
and baseline remain in place while the rest of Stage 1 is in progress.

## Catalogue, configuration, API payload, and EPG baseline

Twenty-three additional Java declarations map to 30 executable Dart cases.
The catalogue fixtures preserve local and provider identifiers, legacy
boolean encodings, episode artwork precedence, and playback metadata copying
and clearing. The INI fixtures use disposable files and preserve all eight
parameterized TTL inputs. The API cases assert both display fields and the
absence of provider-only fields. EPG cases preserve absolute versus local
time, daylight-saving boundaries, XMLTV offsets, and provider-declared
time zones. A fixed time supplies the provider parser's reference clock for
the two programme fixtures.

| Verification from `desktop_flutter` | Observed result |
| --- | --- |
| `dart test test/migration --reporter json` | 136 cases ran with zero skips. Ten passed, 124 reached unimplemented backend operations, and two reproduced the existing player argument differences. |
| `dart analyze --fatal-infos lib/backend test/migration` | No issues |
| `dart format --output=none --set-exit-if-changed lib/backend test/migration` | Clean |
| `flutter test --no-pub --reporter json` | The sandbox denied the loopback bind while the runner tried to load all 53 files. |

The inventory now maps 127 declarations. Database-backed publication and
reload cases remain open.

## Account-scoped EPG and XMLTV baseline

The next 21 declarations cover fresh account-source reads, disabled guides
and catalogue behaviour, native Stalker and Xtream routing, XMLTV channel
matching and stale programme rejection, and live guide rows and bookmark
fallbacks. The Dart suite reads the same XMLTV parity fixture as Java and
uses fixed clocks. The local-ID integration test, saved EPG setting, and
database migration tests remain open.

| Verification from `desktop_flutter` | Observed result |
| --- | --- |
| `dart test test/migration --reporter json` | 157 cases ran with zero skips. Ten passed, 145 reached unimplemented backend operations, and two reproduced the existing player argument differences. |
| `dart analyze --fatal-infos lib/backend test/migration` | No issues |
| `dart format --output=none --set-exit-if-changed lib/backend test/migration` | Clean |
| `flutter test --no-pub --reporter json` | The sandbox denied the loopback bind while the runner tried to load all 56 files. |

The inventory now maps 148 Java declarations to Dart.

## Porting applicability

The [M3U ingestion worksheet](flutter-dart-m3u-test-contract.md) maps 58
Java declarations and 60 invocations to intended Dart test boundaries. It
records the expected results for account import, playlist parsing, and cache
reload. The standalone Dart tests now cover 32 of those declarations
and 34 invocations.

Keep JavaFX and transport-specific cases in the inventory while assessing the
observed behaviour individually. Cases that assert application behaviour through
those frameworks can still have Dart counterparts. One reviewed JavaFX exception is
`MainGraphicsPipelineTest.macOsUsesSafeFallbackUnlessTheUserAlreadyConfiguredARenderer`.
It asserts the JavaFX Prism `prism.order` property on macOS and Linux. Flutter uses
its own rendering engine and has no Prism property. The original test remains
required for JavaFX. The lightweight and full launch mode tests in the same
class remain open for behaviour-level review.

The legacy `mappingServiceValidatesIdentitiesAndPersistsAndRemovesMappings`
case is a second documented exception. It calls a Java persistence helper
with no production callers and verifies the old `epgMappingsJson` saved
matcher. The repository's live EPG contract removes saved matchers, and the
Java case remains available for legacy reference. Applicable replacements
exercise account-scoped identity selection, rejection of ambiguous XMLTV
matches, and fresh source reads during explicit guide requests.

## Acceptance status

The source census and Java reference run are complete. Test review and
translation remain open for 547 applicable backend declarations, including
database integrity, providers, API conformance, security, and error recovery.
The standalone Dart runner gives a red baseline for the tests ported so far;
Stage 1 is still incomplete, so this is not the complete applicable baseline.
The Java implementation and original tests remain the reference through
acceptance.

## Player EPG and provider profile baseline

This batch maps two `PlayerEpgCoverageTest` cases and all nine
`HandshakeServiceProfileInferenceTest` cases. Player guide assertions preserve
the disabled and invalid-query results, current/next selection, empty-schedule
status, and account-scoped callback identity. Profile assertions preserve
blocked-state interpretation, expiry-date precedence and UTC conversion,
end-date overrides, MAG preference selection, password verification, and raw
profile JSON storage. The fixtures use local provider-shaped values and make no
network requests. These tests call explicit Dart backend entry points and
currently report unimplemented operations as expected missing functionality.


## Current backend-only scope and count

The full Java census remains 1,342 test declarations across 265 Java test files.
The backend migration acceptance set is 956 declarations: 754 in `core` and
202 in `api-server`. The other 386 declarations are in `javafx-app` (378) and
`lightweight-ui` (8); the inventory marks these as out of scope at the user’s
direction to ignore UI tests. The 11 `core` localization-bundle declarations
are also UI-localization checks and are marked out of scope.

At this snapshot, 306 backend declarations have Dart test mappings. Another 620
backend declarations remain to port, including the opt-in metadata-size probe
that needs a disposable database fixture. One legacy EPG mapping test has a
documented exception because the current live-guide contract removed persisted
guide mappings. Five test-helper-only methods and 11 localization/UI tests are
marked non-applicable at the user’s direction. No mapped backend test is skipped
or disabled.

The latest batch ports all nine `StalkerPortalParserTest` declarations, expanded
to 12 Dart test invocations. Assertions retain account-type collision handling,
provider URL/MAC/serial/device/signature fields, explicit and generic device-ID
labels, grouping, metadata, timezone detection, identity reuse, and mixed
extra-parameter and MAC-only imports. All fixtures are local and synthetic.
The Dart tests reach an explicit Stalker parser entry point and currently fail
with its unimplemented-operation error, as expected before backend work.


The next batch ports all four `ChannelServiceThrottleTest` declarations. It
preserves exact success and exponential backoff delays, maximum-delay capping,
reset behavior after success, and the jitter bounds. At that batch, 789 backend
declarations remained, including provider/network tests, database tests,
application-service flows, API routes, and the opt-in probe.


The latest profile batch also ports all four `HandshakeServiceTest` declarations.
It covers token extraction, profile/account field mapping and password hashes,
expiry and STB fallback rules, truthy values, array normalization, and malformed
password hashes with constant-time comparison edge cases. These tests use only
local JSON and synthetic credentials.


Four `ServerUrlUtilTest` reflection-facade cases are ported through a Dart server
lifecycle adapter contract. The replacement preserves public start/ensure/stop
results, checked and unchecked I/O handling, and unexpected invocation-cause
wrapping. Injected local callbacks replace Java static reflection; no server is
launched in the test.


`ChannelAndCategoryParsingTest` adds six parser contracts for series request
parameters, both pagination payload shapes, live channels, episode expansion
and ordering, and optional category flags. The fixtures preserve provider JSON
values and include no database or network setup.


Six `XtremeParserTest` declarations now cover credential grouping, updating an
existing account, Markdown-linked URLs with ports, ungrouped accounts, suffix
naming, and the single-account base name. The one additional database-backed
persistence case remains open until a disposable Dart SQLite test harness is
available. Five other Java methods in that class test a parser implemented
inside the test itself instead of calling `XtremeParser`; the inventory records
those as non-applicable to backend behavior rather than duplicating test code.


Three API playback-store tests now assert opaque selection scoping to local
account/category IDs, episode references retaining server-side provider IDs
and private playback commands, and rejection of non-series or missing-episode
references. These cases use in-memory stores and preserve the distinction
between local database IDs and provider IDs.


Seven API security-filter cases are now represented by local request-policy
tests. They preserve loopback-only bearer access, 401 versus 403 outcomes,
same-origin checks, DNS-rebinding hostname rejection, and loopback-only host
allowlisting. The tests make no socket or network requests.


The six `LanAccessAuthenticationFilterTest` cases are mapped with checks for
loopback bypass, TLS enforcement for LAN access, Basic pairing-key authorization,
401 challenge details, the five-attempt/300-second rate limit, and the separate
remote-sync session route. Tests use an injected clock and never bind sockets.


The two remote-sync session-filter tests retain protected-route secret checks,
health-route bypass, and `Cache-Control: no-store` on both routes. A callback
records whether secret validation runs so the health bypass remains asserted.


Four static web-file resolver tests cover temporary-root containment, URL-decoded
traversal rejection, symlink escapes, the checked-in SPA JavaScript asset, invalid
requests, and missing-file errors. The test reads the existing API-server asset
without changing or duplicating it.


Five catalog HTTP handler tests preserve category mode parsing and fallback,
empty-category output, channel serialization, and series/VOD detail response
fields. The replacement tests invoke handlers with local request targets and
injected catalog-service callbacks, with no HTTP server or provider access.


Seven static asset server declarations cover CSS, JavaScript, manifest, image,
SPA, and icon responses, including missing files, non-GET rejection, supported
image MIME types, unsafe classpath paths, and real packaged assets. The Dart
tests reference the Java server’s existing web resources without copying them
into the migration patch.


The backend-only Dart baseline currently runs 401 invocations across 82 mapped
test files. It reports 381 errors from unimplemented Dart operations, nine
assertion failures at unimplemented exception or guard contracts, two existing
player-command behavior differences, and nine passing tests. No test was
skipped, and all backend test files load and compile. The exception-contract
assertions cover Xtream and M3U error handling, XMLTV cancellation, malformed
Stalker and Xtream catalogue inputs, the bounded HTTP request body, transfer
cipher authentication, and remote-sync heartbeat payload handling. The two
existing behavior differences accept a whitespace-only external-player
command and split quoted player arguments.

The backend-only run selects test files from the Java inventory and excludes
the migration-only `UpdateChecker` tests because they have no mapped Java
backend declaration. They are not part of backend migration acceptance. The Flutter runner itself remains unable to load the
full project suite in this sandbox because it cannot bind its local loopback
socket; the standalone Dart runner executes the backend migration suite. The
following format check passes:

```sh
dart format --output=none --set-exit-if-changed lib/backend test/migration
```

The analyzer could not complete because its plugin manager attempted to write
user-level state outside the writable workspace.
Stage 2 remains partial while 547 applicable backend declarations have no Dart test port.


Three further catalog-handler cases preserve series episode JSON serialization,
the watched flag, empty episode output, and paged-channel metadata (`nextPage`
and `hasMore`). Query arguments are asserted at the injected application-service
boundary.

## Backend-only continuation snapshot

The latest batches add API gateway and handler coverage for player delegation,
player EPG JSON, safe player JSON fields, media and DRM classification, proxy
URL handling, bounded request permits, binge-watch route failures, remote-sync
request/upload/status/download/health responses, static font and packaged web
assets, and API v1 route validation. Core ports add remote-sync JSON and
direction contracts, transfer-secret shape, OS-name classification, fresh
cache-reloader creation, streaming Stalker catalogue mapping, HTTP response
helpers, database exception propagation, version fallback contracts, and web
activity descriptions/logging. The OS-name replacement passes names as values
instead of relying on Java classloader isolation. These are backend service and
HTTP contracts; JavaFX and lightweight UI tests remain excluded.

The current inventory maps 388 of the 956 backend declarations. It leaves 547
open for porting, one documented legacy EPG exception, and five test-helper-only
methods that do not exercise production behavior. The separate 11 localization
declarations are excluded as UI checks. The full Java test sources and original
reference suite remain unchanged.


The latest utility batch maps all five `UiptUtilsTest` declarations and both
`HlsPlaylistResolverTest` declarations. It
preserves URL and Xtream playlist checks, MAC-address forms, malformed-input
fallbacks, provider name derivation, non-printable text replacement, decorative
Stalker codepoint normalization, and account-name collision handling. The Dart
name allocator accepts a lookup callback in place of Java's static account
service mock. These tests currently stop at the unimplemented provider-utility
entry point, as expected before backend implementation.

The HLS tests preserve selection of the highest-bandwidth variant, query
retention across relative playlist URLs, terminal and malformed source handling,
and fallback after a failed response. An injected fetch callback replaces the
Java static `HttpUtil` mock and keeps the fixture local.


The remote-sync cryptography batch maps all three `RemoteSyncTransferCipherInteropTest`
declarations. It carries the shared version-two byte vector, deterministic nonce
bytes, file round-trip expectations, wrong-secret rejection, and tampered-tag
rejection into Dart. The vector tests fail at the unimplemented Dart cipher; the
negative case also records that the current placeholder does not yet provide the
expected typed authentication error.


The M3U account-import batch adds six cases from
`M3uParserTest`: repeated Xtreme endpoints stay separate when grouping is off,
with credentials and disambiguated names intact, a single remote playlist
uses the host name without a numeric suffix, and repeated credentials for the
same provider endpoint group into one candidate while another endpoint remains
separate. Three file-source cases cover invalid-file filtering and both local
path and `file:` URI imports, including normalized local paths and file names. Both share the existing parser
fixture and remain red at its unimplemented operation.


The Xtream account-import batch maps both `XtremeParserCoverageTest` cases.
The fixtures retain labelled and unlabeled credentials, blocks rejected for a
missing URL or credential, invalid trailing records, control-character noise,
and the expected account type. They reuse the callback-backed account-save
fixture from the existing Xtream import tests.


The EPG settings batch ports `enableSwitchPersistsAndCanBeDisabled` with an
in-memory persistence callback. Both enable and disable writes remain asserted;
the Dart application-service operation is still unimplemented.


The EPG HTTP batch also maps the client schedule-limit case, retaining the
requested page size, hard maximum of 100, invalid-limit default, and minimum
non-empty result.


The EPG settings API batch maps the three remaining settings cases: configuration
responses default to disabled and omit private source/mapping fields; web writes
cannot alter the desktop EPG preference and reads are non-cacheable; malformed
account and channel IDs still return empty direct-guide responses while EPG is
disabled. These assertions use in-memory settings and lookup callbacks.


The remote-sync heartbeat batch maps the pong sequence case. The Dart fixture
retains the short-payload tolerance and records the guest heartbeat only for a
matching eight-byte sequence.


At the previous endpoint snapshot, 319 backend declarations were mapped and 620
remained open for porting, alongside one documented legacy EPG exception and five helper-only
methods. The latest additions complete the EPG settings API test class, Xtream parser
coverage class, M3U account import and cache helper classes, HLS resolver class,
provider utility class, transfer-cipher interoperability class, and reload-budget
class. UI tests remain
excluded.


The provider identity batch maps all five Java `ProviderIdentityContractTest`
cases. The final baseline after this addition contains 331 invocations: 311
errors at unimplemented Dart operations, nine exception or guard assertion
failures, two player-command behavior differences, and nine passes. No tests
were skipped or failed to load. The assertions keep local account, category, and channel row IDs separate
from provider category, series, and channel IDs across catalogue lookup, Stalker
request parameters, direct live playback, all-category playback, and series
playback. The new Dart contract uses local repository and player callbacks as
test seams; its translation operations remain unimplemented.


The watching-now API batch maps the snapshot fallback for series episodes when
the episode cache is empty. It preserves episode order, IDs, and the per-episode
watched flag in the JSON response using local snapshot and watch-state fixtures.


The reload-budget batch maps all four Java `ReloadBudgetTest` declarations. A
controllable clock preserves fresh-budget behavior, zero and negative unlimited
settings, duration expiry, and non-positive duration handling without timing
flakiness.


The M3U reload batch maps the raw-query stream case and hidden-category helper
case. It preserves the unescaped `|` query separator, UIPTV user-agent and GET
request, entry title/group, hidden channel removal, immutable-list cleanup,
channel identity keys, null-safe helpers, and eligible remote-source checks.


The provider-fetch diagnostic batch maps all six Java `FetchAPIDiagnosticsTest`
cases with an injected transport fixture. It preserves successful response data,
non-200 and empty-body failures, connection-refused details, missing-host
handling, and the legacy empty-string failure result without opening sockets.


## Backend-only continuation: RemoteSync, categories, and VOD

This batch maps both `RemoteSyncHttpClientTest` cases, all three
`CategoryResolverTest` cases, and both `HttpWatchingNowVodJsonServerTest`
cases. RemoteSync assertions cover HTTPS/loopback policy, health and session
requests, protected upload/download/completion calls, transfer-secret headers,
and snapshot bytes. The category cases preserve All-category insertion,
uncategorized filtering when a cached M3U catalogue has no matching channels,
and keeping live uncategorized categories when caching is disabled. The VOD API
cases preserve descending update order, provider metadata, watch-state fallback,
JSON playback data, and rejection of non-GET requests. Injectable local
transports and repository-shaped fixtures keep the Dart tests off real network
sockets and databases. All seven tests currently stop at explicit unimplemented
Dart backend operations.

At the category and VOD batch snapshot, 326 Java declarations were mapped to
339 Dart test invocations across 67 files. It reported 319
`UnimplementedError` test errors, nine assertion failures because exception or
guard contracts were reached through unimplemented operations, two existing
player-command behavior differences, and nine passing tests. There were no
skips, test-file load errors, or compilation errors. Stage 1 remained incomplete
with 613 applicable backend Java declarations unmapped; no substantive backend
implementation had begun.


## M3U playlist HTTP batch

Three API-server declarations are now mapped: one direct M3U playlist response
and two bookmark-playlist cases. Assertions preserve command restoration, quoted
name escaping, a single `#EXTM3U` header, bookmark-entry URLs, `Misc` assignment
for uncategorized bookmarks, omission of the synthetic All tab, and category
ordering from the bookmark sequence. Local playlist and bookmark fixtures avoid
HTTP sockets and database setup. Each Dart case reaches a new explicit handler
contract and is currently red at its unimplemented operation.

At the M3U batch snapshot, 329 Java declarations were mapped, 610 applicable
declarations remained open, and 342 Dart invocations ran across 69 files. Results
were 322 `UnimplementedError` errors, nine exception or guard assertion failures
caused by unimplemented operations, two player-command behavior differences, and
nine passes. There were zero skips, load errors, or compilation errors.


## Core logging and platform utility batch

The two `UtilityCoverageTest` declarations now have Dart counterparts. The log
case retains notification of a healthy listener and isolation from a listener
that throws. The platform case retains non-empty home-path and `/web` root
checks and verifies that a failed command launch does not escape as an error. A
fake command runner avoids launching a process in the test. Both tests currently
stop at their explicit unimplemented Dart utility entry points.

At the utility batch snapshot, 331 of the 956 backend Java declarations were
mapped to 344 Dart test invocations across 70 files. It reported 324
`UnimplementedError` errors, nine assertion failures where exception or guard
contracts encountered unimplemented methods, two existing player-command behavior
differences, and nine passing tests. No tests were skipped, no files failed to
load, and no errors came from test infrastructure. Stage 1 was incomplete with
608 applicable backend Java declarations still to port.


## Player API request and write-error batch

The three remaining `HttpPlayerJsonServerTest` cases are now mapped. The direct
playback case carries query fields into the player channel and verifies the
series ID, nullable episode ID, player mode, response URL, and DRM JSON. The VOD
case preserves lookup fallback by account after the requested category lookup
misses, while keeping the stored account action unchanged and passing a VOD
copy with the same local account ID to playback. The disconnect case verifies a
broken response pipe is ignored without logging the server failure message.
Injected account, channel, player, and response callbacks keep the Dart cases
local.

At the player API batch snapshot, 334 Java declarations were mapped to 347 Dart
invocations across 70 files, leaving 605 applicable declarations unmapped. It
had 327 errors at unimplemented operations, nine assertion failures where
exception or guard contracts met unimplemented methods, two player-command
behavior differences, and nine passes. There were zero skips, load errors, or
compilation errors. Stage 1 remained in progress; backend implementation had
not started.


## Account resolution batch

Both `AccountResolverTest` declarations are now mapped. The pinned-account case
checks pin and web-proxy flags plus the head/stem SVG paths, fills, view box,
and scale. The second case keeps a false pin flag false. Local account-row values
replace the Java isolated database fixture while retaining the resolver output
contract; the Dart resolver is an explicit unimplemented stub.

At the account-resolution batch snapshot, 336 of the 956 backend Java
declarations were mapped to 349 Dart invocations across 71 files, with 603
applicable declarations still open. It reported 329 `UnimplementedError` test
errors, nine exception or guard assertion failures from unimplemented
operations, two existing player-command behavior differences, and nine passes.
There were no skips, test-file load errors, or compilation errors.


## Watching Now series resolver batch

Four `WatchingNowSeriesResolverTest` cases are now represented. The port
preserves snapshot title and poster precedence, deduplication of numeric and
composite series identities by the newest watch state, skipping numeric IDs with
no matching cache or snapshot, fallback to saved Watching Now snapshots, and
matching a snapshot stored under a composite series ID. Local state, catalogue,
and snapshot values stand in for the Java isolated SQLite records. The Dart
resolver remains an explicit unimplemented contract.

At the Watching Now series resolver snapshot, 340 declarations were mapped with
353 Dart test invocations across 72 files; 599 applicable backend declarations
remained unmapped. Results were 333 `UnimplementedError` errors, nine exception
or guard assertion failures at unimplemented operations, two player-command
behavior differences, and nine passes. No tests were skipped; there were no
file-load, compilation, or test-infrastructure errors.


## Watching Now VOD resolver batch

Both `WatchingNowVodResolverTest` cases are now ported. They check that provider
plot, release date, rating, and duration enrich a saved watch state while its
saved title and logo remain the display and playback fallbacks. They also cover
a missing provider row, where the saved title and logo remain available. The
fixtures are local provider and watch-state values; the Dart resolver entry
point remains unimplemented.

The latest baseline maps 349 backend Java declarations to 362 Dart invocations
across 75 files, with 590 applicable backend declarations still to port. It
reports 342 unimplemented-operation errors, nine exception or guard assertion
failures at unimplemented operations, two player-command behavior differences,
and nine passes. There are no skips, test load errors, or infrastructure
failures. Stage 1 remains incomplete.


## Stalker bulk account import batch

Three `TextParserServiceIntegrationTest` declarations now preserve Stalker bulk
import grouping for MAC-only and device-bound account blocks, provider identity
fields, account-name collision suffixes, updates across repeated imports, and
the rule that a later MAC-only group must not absorb a device-bound base account.
The replacement supplies an in-memory account store and local input text, with
no database or network access. The Dart import entry point remains an explicit
unimplemented contract.

The latest backend-only baseline maps 349 of 956 backend declarations to 362
Dart invocations across 75 files. It reports 342 `UnimplementedError` test
errors, nine assertion failures at unimplemented exception or guard contracts,
two player-command behavior differences, and nine passing tests. No tests were
skipped, and there are no test-file load or compilation errors. The remaining
590 applicable backend declarations still need Dart test ports; backend
implementation has not started.


## Watching Now action API batch

Both VOD action endpoint declarations and both series action endpoint
declarations are now ported. The tests retain 405 handling for unsupported
methods, 400 handling for missing identifiers, 404 handling for an unknown
account during upsert, successful state and snapshot writes, and successful
deletes that remove the saved rows. The series request fixture also retains the
JSON-encoded episode entry and its local database category identifier. In-memory
account and state callbacks replace the Java isolated SQLite fixture. Both Dart
action entry points remain explicit unimplemented contracts.

The latest inventory maps 349 of 956 backend declarations to 362 Dart test
invocations across 75 files, with 590 applicable backend declarations open.
The baseline has 342 unimplemented-operation errors, nine exception or guard
contract assertion failures, two player-command behavior differences, and nine
passes. It has no skipped tests or test-file load failures; backend
implementation remains on hold.


## Watching Now JSON listing batch

The three `HttpWatchingNowJsonServerTest` declarations now have Dart
counterparts. Their local resolved-row fixtures preserve JSON output for the
newest episode and sorted-series examples, snapshot metadata when a numeric
series has no cached metadata, slug fallback titles, and a normalized composite
series ID. The series resolver’s identity and snapshot behavior is also covered
by the separate resolver tests above. These API tests exercise the listing
response projection with an injected application-service callback; the Dart
JSON handler remains an explicit unimplemented contract.

The latest inventory maps 352 of 956 backend declarations to 365 invocations
across 76 Dart test files. There are 587 applicable backend declarations still
open. The baseline reports 345 unimplemented-operation errors, nine exception
or guard contract assertion failures, two existing player-command behavior
differences, and nine passes. It has zero skips or test-file load failures.
Backend implementation remains on hold until Stage 1 is complete.


## Live guide and remote-sync application facade batch

The two live-guide API tests preserve GET-only handling, separate local `dbId`
and provider `channelId` values in the serialized channel, and programme title,
start, and stop times. They use a local resolved row instead of constructing a
Java HTTP exchange or fetching a guide.

The two remote-sync application-service tests preserve rejected-session status
and upload, download, and completion errors. They also assert that a successful
upload result and snapshot path pass through the application facade unchanged.
An injected delegate replaces Java singleton reflection and the static service
mock; no network or file transfer is performed. The Dart HTTP handler and facade
remain explicit unimplemented contracts.

The latest inventory maps 356 of 956 backend declarations to 369 invocations
across 78 Dart test files, leaving 583 applicable backend declarations open.
The complete backend-only baseline reports 349 unimplemented-operation errors,
nine exception or guard contract assertion failures, two existing
player-command behavior differences, and nine passes. It has no skipped tests
or test-file load failures. Backend implementation remains on hold pending
Stage 1 completion.


## Account, bookmark, and binge-watch API batch

Four account and configuration API cases now retain account-list JSON values,
the three theme selection values, rejection of a theme write without changing
the stored selection, and thumbnail/proxy flags. Four binge-watch session cases
retain method and required-payload validation, missing-account handling,
failed-session preparation, parsed episode fields, and token/playlist URL output.
Four bookmark API cases retain POST/GET/DELETE round trips, category listing,
bookmark ordering, empty-order rejection, invalid order filtering, and visibility
of bookmarks omitted from an update. The tests use local records and callback
stores in place of Java's isolated SQLite and service singletons; the Dart HTTP
handlers remain explicit unimplemented contracts.

The latest inventory maps 368 of 956 backend declarations to 381 Dart
invocations across 81 test files. It leaves 571 applicable backend declarations
open. The complete backend-only baseline reports 361 unimplemented-operation
errors, nine exception or guard contract assertion failures, two player-command
behavior differences, and nine passing tests. There were zero skips or test
file load errors. Backend implementation remains on hold until the applicable
backend test inventory is ported.


## Published M3U8 and API v1 continuation

The remaining `HttpM3u8ServersTest` declarations now have Dart mappings. They
preserve `.m3u8` and `.m3u` publication output, request-host bookmarks, missing
bookmark handling, series/channel/VOD/legacy redirect cases, global and account
master-playlist resolution flags, published-entry activity descriptions, and
dynamic binge-watch playlist and episode redirects. Tests use local files and
injected resolver callbacks; they make no network requests.

Nine more `HttpDesktopApiV1GatewayServerTest` cases are mapped. Five cover the
API translation allowlist and supported key batches, and four cover unknown
opaque Watching Now references, missing or expired episode references, local
account cache-delete validation, and bookmark-delete validation. These are API
backend contracts. JavaFX and lightweight UI tests remain out of scope.

The latest inventory maps 388 of 956 backend declarations to 401 Dart test
invocations across 82 files. It leaves 547 applicable backend declarations
open. The full backend-only baseline reports 381 unimplemented-operation
errors, nine exception or guard contract assertion failures, two player-command
behavior differences, and nine passes. There are zero skips, test-file load
failures, or compilation errors. Stage 1 remains incomplete; backend
implementation has not started.

## Stage 3 implementation progress — 2026-11-30

The backend-only Java inventory and Dart test port are complete: all 933
applicable `core` and `api-server` test declarations have Dart mappings. The
single exception is the legacy saved EPG matcher test removed by migration
0222; current guide and settings tests cover the replacement contract. JavaFX,
lightweight UI, and Flutter UI tests remain excluded. The inventory TSV is the
current mapping record; earlier progress snapshots above are historical.

Implemented seven backend slices against their migrated tests:

- HTTP request resource permits, with limits of four event streams and twelve
  proxy streams and idempotent release.
- Stalker request delay scheduling, including capped exponential backoff, reset
  after success, and bounded jitter.
- Remote-sync session authorization, including protected paths, open health
  checks, and `no-store` caching.
- Remote-sync request, completion, upload, status, download, and health handlers,
  including method/error responses, transfer limits, and download failures.
- Shared HTTP utilities for query parsing, bounded request bodies, response
  headers, and file responses.
- Remote-sync request and session JSON models, secret-safe state serialization,
  and secure 128-bit transfer-secret generation.
- Remote-sync heartbeat sequence validation and guest lease renewal.

Corrected the remote-sync download test fixture to make its bad-session
`readSnapshot` callback throw `missing download`, matching the Java test's
`getDownloadSnapshot("bad")` mock. The original 400/message assertions remain.

Additional focused backend slices now cover Java-compatible external-player
command parsing, Xtream failure and temporary-action handling, account-row
persistence, M3U playlist and bulk-account parsing, EPG schedule and XMLTV time
handling, bookmark identity lifecycle, Stalker account grouping and category
paging, SQLite table synchronization, authenticated AES-GCM remote-sync
transfers, M3U cache category and source helpers, and playback URL resolution.
The IMDb metadata service now has bounded title/query helpers, metadata cache
and defensive copies, IMDb/Cinemeta/TMDB/TVMaze mappers, authenticated localized
TMDB fetch handling, and best-effort provider merging. `ThumbnailMetadataService`
delegates to that lookup. Review of the original Java assertions also corrected
two Dart translations that had changed upper-bound/containment checks into exact
list assertions. All 18 IMDb metadata tests pass; the thumbnail-mode test passes.
The earlier 28 M3U/cache/playback tests pass as well. Local server addressing
now resolves fallback/configured ports, keeps HTTP loopback-only, enables HTTPS
for LAN access, and accepts injected site-local IPv4 binds. Pairing keys use
32-byte random keys with only salted SHA-256 digests persisted. The LAN request
policy enforces HTTPS, Basic pairing authorization, remote-sync route exemption,
and the five-failure rate limit. All 14 server-addressing and LAN policy tests
pass.

Verification used the isolated Dart runner in `/private/tmp` because the
checkout and shared Flutter SDK state are read-only. Focused passing slices
include the seven bookmark application cases, four Stalker cache helper cases,
the 12 Stalker portal cases plus four adjacent Stalker cases, 17
Xtream importer and credential cases, four account-save guard cases, 15 INI
reader cases, 10 web activity log cases, five provider utility cases, six
provider fetch diagnostic cases, four account-copy tests, five
MAC-verification cases, eight playback media-inspection cases, and eight
account directory/session-token cases, four M3U parser edge cases, three
account snapshot/media-context cases, three Stalker bulk-import cases, and 14
Desktop API v1 route cases. The historical full backend-only regression (report
`/private/tmp/uiptv-stage3-backend-regression-104.json`) ran the 158 migration
test files referenced by applicable inventory rows, excluding UI suites and the
documented legacy EPG matcher exception. It executed 952 backend test
invocations: 655 passed and 297 errored at explicit unimplemented contracts.
There were zero assertion failures or skips, all 158 test-file load checks
passed, and runner stderr was empty. The suite exited nonzero because backend
contracts remained unimplemented. There were no test-file load or compilation
errors. No test was disabled or weakened. Static analysis had earlier been
unable to finish because its analyzer server attempted to write state under the
locked user profile. Account status, special category matching, theme preference
resolution, configuration theme persistence, and migration ordering pass 22
focused Dart tests. Catalogue reload deadlines pass four focused cases, and
category cache removal passes three cases for live, VOD, and series cache rows.
Bookmark metadata resolution passes its four cases for saved snapshots,
saved cache policy, and cache fallback. The Dart snapshot fixture now preserves
the nested clear-keys JSON that the Java test exercises. Loopback API token and
request-origin security pass all seven focused cases.
The bookmarks HTTP handler passes all four mapped route cases.
Binge-watch session HTTP passes all four route cases after correcting its Dart
fixture to retain the default episode included by Java's request helper.
Account and configuration JSON routes pass all four mapped cases.
Core category, channel, web channel, and series episode JSON handlers pass all
eight mapped cases.
Category resolution passes all three M3U and synthetic “All” cases.
IPTV channel, provider category, and streamed VOD filtering pass all seven
mapped cases.
The Stalker catalogue request, pagination, live/VOD episode, and category
parser tests pass all six focused cases. Watching Now series JSON passes all
three latest-row, snapshot-metadata, and output-order tests.
The provider identity contract passes all five catalogue, Stalker request, and
direct playback ID-translation cases. Handshake profile inference, expiry
normalization, account-info mapping, allowed-device selection, and password
hash behavior pass all nine focused cases. Player bookmark resolution now
preserves series/channel/VOD snapshots, legacy command decoding, series
provider-category ID translation, and snapshot-only playback; all seven
focused cases pass. The live guide service now applies enabled/account guards,
forces ITV context for live schedule hydration, classifies native providers,
and falls back to saved bookmark channel data; all four focused cases pass. The
player JSON handler now emits safe playback metadata, resolves strategy and
media-inspection hints, applies proxy URL rules, handles live/VOD channel
fallbacks, and ignores client disconnects while writing; all nine focused
cases pass. The Dart account-copy assertion now matches the Java test's
behavioral checks, which verify the new playback action and unchanged source
account without requiring object identity.
Recent playback contract behavior now covers replay snapshots, identity
separation by account and mode, play counts, and favourite/history removal;
all four focused tests pass. Its state is process-local in this Dart contract,
so this pass does not establish SQLite durability or database integrity.
Player and live-guide EPG HTTP handlers now enforce the 100-programme maximum,
preserve account and provider IDs in queries and output, avoid lookups when EPG
is disabled, and return uncached now/next and requested detail data; all three
focused player EPG cases pass.
Watching Now series snapshots now normalize and canonicalize series IDs,
round-trip episode JSON, ignore malformed payloads, fall back to the newest
matching account snapshot across categories, and clear matching ID aliases.
All three mapped cases pass against an isolated in-memory fixture. SQLite
upsert/delete durability and database integrity remain unverified.
Catalogue and shared model behavior now covers category/channel/episode JSON,
provider episode URLs and metadata fallbacks, Java-compatible watched and
clear-key serialization, season/episode title comparison, DRM metadata copies,
and bookmark metadata. All six mapped cases pass. OS classification also
matches the Java Windows/Linux/macOS flags for the tested platform names.
Xtream helper coverage now passes grouped and standalone credential handling
with standalone object identity, provider-action classification, global lookup
channel checks, known-category grouping and orphan routing, synthetic
Uncategorized detection, and empty fetch handling. All three mapped cases pass.
Stalker create_link helpers now merge missing query parameters, resolve relative
bases, normalize series stream placeholders, parse response JSON and URL
queries, and recover an unusable candidate URL from channel commands. All three
mapped helper cases pass; their original assertions remain in the Dart suite.
Stalker series and live helper branches also pass explicit-series, episode-ID
fallback, account-mode request parameters, blank stream rejection, relative
URL resolution, query preservation, no-candidate behavior, and timeout checks.
All nine mapped Stalker player service cases now pass, including asynchronous
timeout cancellation, timeout continuation, cancellation propagation, and the
single token refresh after a timeout-free failed candidate pass.
Stalker category paging also passes the 30-page fixture and later-page failure
case; a failed refresh leaves the prior cache fixture intact.
The backend platform utility test now passes Java-compatible user-home and web
root selection, with command launch failure contained by the wrapper.
The utility edge-case suite passes account-type and string helpers, the full
Arabic, Hindi and Urdu ordinal resource lookup, URL/MAC parsing, Stalker text
normalization, injected portal request construction, safe URI/method handling,
and final redirect selection with the Java pathological-chain fallback.
HLS playlist resolution follows the highest-bandwidth variant, carries forward
the master-playlist query, and stops for terminal or invalid responses; both
focused cases pass.
Bookmark playlist generation preserves saved ordering, puts uncategorized
entries in the `Misc` group, and escapes quoted M3U attributes. Binge-watch
HTTP now validates method and parameters, distinguishes not-found from
resolution failures, and redirects resolved episodes with an empty 307
response body; the focused suites pass.
Account row resolution preserves pin, cache, and proxy settings with the Java
SVG metadata constants. Desktop cache reload jobs now pause for a user decision,
continue on request, and skip later accounts when a failed provider host is
marked bad; both focused job tests pass.
Playback selection IDs now expire after 15 minutes, remain account/category
scoped, and retain Watching Now series and episode references server-side; all
three focused selection-store cases pass.
Configuration settings now apply the Java defaults and validation rules for
cache expiry and VLC buffering, resolve global/account proxy and deep-redirect
overrides, and preserve values through state-backed save/read operations. All
13 mapped configuration-service cases pass. The current state store is not a
SQLite adapter, so database durability and schema parity remain unverified.
The M3U playlist reload projection covers category replacement, semicolon
groups, the all-channel bucket, and uncategorized rows. A separate reload
planner now covers empty reload preservation, category normalization, failure
isolation, empty buckets, and category/channel censoring; all 12 mapped
reloader cases pass. Both pieces return in-memory projections, so they do not
establish that the production reload path replaces persisted SQLite
category/channel rows or preserves database integrity. Those Java persistence
checks remain open.
Series episode portal reload now bypasses an existing category cache, returns
fresh provider results as save rows, and falls back to cached episodes after a
refresh failure. Cached episode title fallbacks recover season and episode
numbers using the Java patterns. All three mapped refresh tests pass; the Dart
SQLite episode write path remains open.
Bookmark CRUD now covers service/database save distinctions, composite identity,
category reassignment, ordered pages, batch add/remove, revisions, and order
row cleanup. Twelve mapped state-behavior cases pass. The Java recent-history
case still reports the absent SQLite freelist check as an explicit
implementation error; the in-memory state model does not establish transaction
rollback, SQLite compaction, or durability across restart.
Playback playlist assembly now performs cache-versus-live channel resolution,
refreshes the account handshake, decodes the stored command for player
resolution, restores the original command, and emits the M3U response. Both
mapped cases pass through injected provider/database adapters. The server
reflection facade's four lifecycle cases also pass. Application log listeners
now register, unregister, sanitize, and isolate listener failures. These do
not imply that the Desktop HTTP/HTTPS server runtime is implemented.

The latest Stage 3 increment implemented fixture-backed SeriesEpisodeService
cache selection and provider page conversion, plus process-local BingeWatch
session ordering and playlist output. All 14 mapped SeriesEpisode/BingeWatch
tests pass. The SeriesWatchStateService fixture now covers forward-only and
cross-season progression, manual updates, category fallback and isolation,
season-aware matching, snapshot preservation, ID parsing, and listener guards;
all 13 mapped cases pass. The episode cache now uses account/category/series
keys and checks its cache age, and the EPG setting delegates to its injected
configuration writer; both focused tests pass. Report 120 ran all 158 selected
files: 719 backend tests passed, 231 stopped at explicit unimplemented
contracts, all 158 file-load checks passed, and there were no skips, assertion
failures, load errors, compilation errors, or runner stderr. The full command
still exits nonzero because those 247 backend operations remain unimplemented.
The popup account/bookmark persistence fixture now uses the existing Stalker
MAC persistence guard and bookmark category store, so all three mapped popup
backend cases pass, including removal by local category ID when names collide.
The desktop server port accessors now apply the Java HTTP (`8888`) and HTTPS
(`8443`) defaults to blank configuration; those two mapped tests pass. The
other five desktop server lifecycle cases still reach explicit unimplemented
server startup or lifecycle entry points. The secure temporary file helper now
creates isolated application temp files and directories, enforces and verifies
owner-only POSIX modes, rejects wrong path types, and models the Java ACL
apply-and-verify contract. All six mapped secure temp tests pass on this host;
the Windows ACL command path has not been exercised on Windows. Stalker’s
empty-genre fallback now fetches the global channel fixture once, derives named
categories, and places channels with unnamed provider IDs under Uncategorized;
both mapped cases pass. Those checks cover grouping and log decisions through
the Dart fixture, while database persistence remains unverified.
Channel lookup helpers now page cached results in 100-row batches, scope
provider-ID lookup to the local account, deduplicate requested IDs, return
empty results for null or blank inputs, fall back from live channel ID to
normalized name, resolve VOD/series categories by local ID/title/provider ID,
and build the tested Stalker series request parameters. All seven focused
cases pass; the lookup fixtures are in-memory and do not validate SQLite query
ordering. The channel parser also handles Stalker pagination response shapes,
deduplicates duplicate live rows, falls back to a VOD cover resolved against
the server portal, and sorts series episodes; that migrated case and the
existing parser suite pass together.
The remote-sync client URL builder also preserves HTTP versus HTTPS, accepts
bare host values, and replaces an existing port; its migrated four-assertion
case passes through the production helper.
The account lifecycle fixture also clears all VOD watch-state rows when its
account is deleted; its focused test and the adjacent VOD watch-state cases
pass. The remote-sync client now enforces HTTPS outside loopback, rejects
credential/query/path URL forms, authenticates session calls, serializes JSON,
transfers snapshot bytes, and rejects transfers larger than the Java 256 MiB
limit; both mapped client tests pass through an injected transport fixture.
The metadata-size probe's Dart replacement now rebuilds its synthetic row set,
compacts only provider channel metadata, and verifies every other source column
and the input row set stay unchanged. Its focused test passes; SQLite integrity
and on-disk size measurement remain Java-only.
The EPG removal migration fixture now drops the retired guide tables, clears
obsolete global guide settings, retains account EPG sources and the enable flag,
and stays idempotent; its mapped test passes. The VOD/series database fixtures
now exercise category and channel cache identity, lookup, freshness, deletion,
ID filtering, and expected database errors; all four mapped tests pass. These
migration and repository tests still do not execute SQL against SQLite.
The remote sync application facade now passes both mapped delegation cases for
rejected sessions and successful upload/download operations.

Published M3U selection sync also remaps category/channel selections to target
account IDs by matching account names and keeps the synthetic bookmarks ID; its
focused case passes. Compact channel import now keeps Java's dedicated playback
columns separate from the allowlisted compact metadata, uses the VOD artwork
fallback order, expands series children without copying parent arrays, and
generates the Xtream stream ID/extension URL; all three mapped import cases
pass. These watch-state, episode-cache, import, and sync tests use in-memory
fixtures; SQLite durability, migrations, real HTTP transport, and live provider
calls remain unverified. The ordinary M3U8 playback playlist route
also passes its mapped test for attribute escaping and stored-command
restoration; the Dart counterpart exercises the request/response projection
without opening a server socket.

The channel-service helper tests now pass for category resolution by local ID,
title, and provider ID; VOD logo preference and extra-JSON fallback; portal URL
normalization; duplicate channel handling; and Stalker throttle delays. The
adjacent helper branches for parental-lock bypass, cancellation, page limits,
progress clamping, and portal-origin parsing pass too. A fixture-backed
account/action category cache now covers fresh VOD reads, fetch-and-store,
non-live cache JSON, and local M3U category grouping. These category tests use
in-memory state and do not establish SQLite durability. The channel-service and
catalogue-parser focused suites pass all 21 mapped cases. The proxy safety
helpers now cover cookie scoping, forwarded headers, portal origin/referer
rewriting, reserved IPv4/IPv6 addresses, URL validation, redirect and fallback
rules, and HLS child-playlist, key, and segment URI rewriting.

The M3U reload engine is now wired into the CacheService behavior cases for
active and paused filters, Uncategorized-to-All aggregation, legacy All lookup,
and preserving the previous cache when a filter removes every item. These six
focused cases pass; they still do not verify SQLite persistence. The desktop
lifecycle now starts a loopback HTTP listener and an ephemeral bearer-protected
health endpoint; ensure-start and repeated shutdown pass. The focused and full
runs required loopback socket permission because the default sandbox rejects
local binds. TLS serving and certificate persistence remain unimplemented.
The account caching increment now covers default-on cache settings, the
disabled reload summary, asynchronous clearing of all seven catalogue tables,
uncached M3U category and channel streaming, and uncached Xtream category, VOD,
and episode reads while stale cache fixtures remain intact. All five mapped
tests pass; these fixtures do not establish SQLite durability. Stalker live
catalogue loading now uses one bulk response, derives categories, stops after
one transport failure without category fan-out, and preserves the previous
snapshot on empty input. Stalker page fallback, detached provider phase copies,
phase-aware progress, resolved portal URL updates, and account-scoped lookup
also pass their Java contracts. These tests cover request decisions and memory
fixtures; production HTTP transport and SQLite persistence remain open. The
series-rating enrichment now preserves playback commands, season and episode
fields across the channels, episodes, and web catalogue route fixtures. The
full regression (report 131) ran all 158 selected backend files: 771 visible
tests passed and 179 stopped at explicit `UnimplementedError` entry points. All
remaining errors were those unimplemented contracts; there were no assertion
failures, skips, load errors, compilation errors, or stderr output.
At report 131, only the Dart proxy helper tests passed; later Stage 3 work added
and verified the loopback HTTP proxy behavior, including HEAD forwarding,
redirect host and cookie scope, OPTIONS handling, idle response streaming, and
playlist-size limits.

The Xtream category-only network contract now probes the all-stream request
once, falls back to each of 62 category IDs, removes non-allowlisted provider
fields such as `cmds`, and requests VOD and series categories. Its injected
transport test passes; it still does not prove local HTTP behavior or SQLite
publication. Artwork lookup is suppressed during catalogue reload, and failed
catalogue fetches are throttled across repeated channel resolution attempts.
Database-change refresh and bookmark change notifications now cover one update
per observer, revision and timestamp propagation, null listener handling, and
listener failure isolation. Those four mapped tests pass through Dart policy
and in-memory notifier fixtures. A newly exposed nullable-progress compile
error in the channel-service contract was fixed; its complete focused suite now
passes all 15 channel and category cases.

Report 153 was an earlier full backend regression: 158 selected files, 915 visible
passes, 35 explicit `UnimplementedError` failures, and 160 hidden checks
passed. Later regressions reduced this to the two end-to-end contracts listed
in report 157.

The new SQLite FFI adapter uses prepared statements and bound values, exposes
transactions, integrity checks, and SQLite's online backup API. Restore checks
snapshot integrity and WAL page-size compatibility before writing. All five
snapshot concurrency contracts pass against a real temporary SQLite database,
including WAL reader, writer conflict, and post-restore writes. Verification
was on macOS only; the Windows `sqlite3.dll` packaging and Linux runtime library
availability still need platform verification.

The backup archive service now creates Android-compatible ZIP archives with
schema metadata from the shared format helper, snapshots committed WAL data,
accepts raw SQLite files, and validates/restores ZIP entries through the native
SQLite backup path. ZIP input is streamed to a staged file, checks entry count,
expanded size, duplicate database entries, SQLite header, and entry checksum,
and preserves the live target when input validation fails. Its eight archive
operations and shared-constant test pass, as does the gateway export/restore
contract against a real temporary SQLite database. The archive tests use a
minimal `Account` fixture; the Dart restore path does not yet run the Java
migration chain or prove parity against the full production schema. The gateway
contract checks the API response shape but does not exercise a live Dart HTTP
listener.

The desktop v1 gateway now has Dart account DTO and edit policy fixtures, safe
Stalker MAC result projection, database-ID account update/delete semantics,
M3U import parsing with credential-free list projection, category deletion by
local row ID, `All` rejection, typed desktop settings with hidden secret fields,
filter-lock PBKDF2 lifecycle, playlist publication selection round-tripping,
cache reload job handling for disabled accounts, explicit remote-sync approval
decisions, and bounded redacted log storage. The Watching Now reload route
resolves opaque playback references to local account IDs and provider category
and series IDs. The mapped contracts pass in report 152. The account, settings,
publication, and approval adapters are still in-memory fixtures; they do not
provide durable SQLite state or prove live HTTP routing, and MAC validation
uses an injected provider result. Backup archive export/restore is implemented
at the service and gateway-contract level; durable application schema migration
and live Dart HTTP routing remain open.

The account, category, channel, and configuration CRUD migration contracts now
exercise native SQLite inserts, reads, updates, scoped lookups, deletes, default
values, and case-insensitive channel deduplication. They use a fresh in-memory
SQLite database per test with a focused table schema. This verifies persistence
and query behavior for those cases but does not yet establish compatibility
with the full generated application schema or its migration chain.

VOD and series database wrapper contracts now also use SQLite for cache rows,
freshness checks, account scoping, duplicate provider-ID retrieval, freshest
episode selection, and account cascade deletion. Those cases pass in report
152. Full database baseline compatibility and migration application remain
separate unfinished work.

The API gateway bookmark cases now use the shared bookmark CRUD state model and
`DesktopApiDtos` safe projection for bounded listing, saved-category filtering,
bookmark-category create/delete, recent playback listing and clearing, and
moving a recent row into saved favourites. Bookmark creation resolves account,
category, and channel by their local database IDs, retains provider identities
only in the saved row, and returns an opaque bookmark ID. Watching Now series
details resolve the opaque playback reference and invoke only the injected
metadata lookup, without account, provider, or handshake work. These eight
focused cases pass against in-memory bookmark/catalogue fixtures; their SQLite
and live HTTP route behavior remains unverified.

## Stage 3 completion checkpoint

The complete backend-only mapped selection passes: 948 visible invocations and
159 hidden test-runner checks across 157 Dart test files, with zero failures,
load errors, or skips. The report is
`/private/tmp/uiptv-stage3-backend-regression-158-mapped-final.json`. Loopback
HTTP, proxy, and server lifecycle tests ran with local socket permission.

The two final Java integration contracts now have runnable Dart counterparts.
The core flow covers configuration, account parsing and updates, provider
catalogue/cache paths, cancellation, DRM and provider playback URLs, bookmark
watch progression, SQLite database sync, account cache clearing, and account
deletion. The web flow exercises the Dart configuration, account, catalogue,
series, VOD, watching-state, bookmark, player, playlist, proxy-validation, and
web-channel handlers. The API-server test's SPA and static bootstrap assertions
remain excluded as web UI asset checks; static asset behavior has separate
backend tests in the mapped suite.

No Java source tests were changed. The backend inventory still records 933/933
applicable declarations mapped to Dart and one documented legacy EPG exception
for removed persisted matcher behavior. This closes Stage 3 for the
user-selected backend scope; desktop UI tests remain out of scope.

## Phase 5 progress: external Remote Sync HTTP adapter

`DesktopRemoteSyncShelfHandler` now adapts the external `/remote-sync/*` REST
routes to the existing Dart handlers. It applies the session-secret header and
`sessionId` query contract before protected operations, sets `Cache-Control:
no-store`, bounds JSON bodies at 8 MiB and transfers at 256 MiB, and times out
stalled request bodies. The `complete` client now includes `sessionId` in the
query string required by Java's authentication filter.

The keepalive route checks the secret and permits only pending, approved, or
ready-for-download sessions. The initial implementation used Dart's native
WebSocket ping timeout, which accepts any pong. The latest implementation now
frames the keepalive control messages directly, sends Jetty-compatible
monotonically increasing 8-byte ping sequences, renews a lease only for the
matching pong, and closes the connection when a sequence is missed. A raw-frame
regression sends repeated mismatched 8-byte pongs and asserts the lease is not
renewed; the ordinary Dart WebSocket client test confirms matching pong renewal.

The adapter is currently tested as a handler with a loopback Shelf test server;
it is not yet mounted in the Dart application's production server lifecycle.
Production service composition and compatibility against the live Java
endpoint remain open. The LAN listener and HTTPS state are described below.

The latest full backend-only regression ran the migration suite with `dart
test --concurrency=1`: **1,003 tests passed, zero failures**. The prior 1,002-test JSON report
is `/private/tmp/uiptv-migration.5CJXsA/phase5-backend-regression-router.jsonl`;
the latest run used compact console output and did not write a report file.
Focused Remote Sync tests cover REST authorization, bounded bodies, completion
query compatibility, WebSocket upgrade and `no-store`, eligible session
states, heartbeat renewal, and a client that withholds pong frames. M3U,
Binge Watch, and bookmark Shelf tests cover the publication paths, Host and
query forwarding, GET and HEAD method rules, redirects, error bodies, CORS
headers, streaming proxy requests, and loopback HTTP.
Formatting and focused analysis reported no issues. Earlier formatter and
analyzer commands were affected by sandbox access to the Dart telemetry log;
checks now use a temporary home directory.

Initial route classification from `UIptvServer.configureServer`:

- `/api/v1/*` is the bearer-protected desktop gateway. Its account, catalogue,
  settings, cache, bookmark, EPG and playback operations are internal Flutter
  transport and should move to direct Dart application-service calls.
- `/remote-sync/*` is external inter-device transport and needs the REST,
  authentication and keepalive contracts preserved.
- `/playlist.m3u8`, `/bookmarks.m3u8`, `/iptv.m3u`, `/iptv.m3u8`,
  `/bookmarkEntry.ts`, `/proxy-stream/*`, `/bingewatch.m3u8`, and `/bingwatch/*`
  serve published playlists or external/web playback.
- Static SPA/PWA paths and legacy JSON paths (`/accounts`, `/categories`,
  `/channels`, `/player*`, `/watchingNow*`, `/liveGuide`, `/playerEpg`,
  `/bookmarks`, `/config`, and related series/VOD routes) are used by the
  retained web client. They remain external-facing while that client exists.

This is only a route ownership inventory. Per-route methods, payloads, status
codes, authorization, resource limits and migrated-test mappings still need a
complete matrix before the Shelf server gate can pass.

The external `/iptv.m3u8` and `/iptv.m3u` publication routes now have a Shelf
adapter. It accepts only those exact paths and the uppercase `GET` method,
passes the request `Host` header to playlist publication, and returns Java's
literal `vnd.apple.mpegurl` content type and CORS headers. The public
`/bingewatch.m3u8` and `/bingwatch/*` routes also have a Shelf adapter; it
preserves the playlist route's 404-before-method-check behavior, redirects
episode entries for GET and HEAD, and returns Java's error bodies, CORS headers,
and Allow values. `/bookmarks.m3u8`, `/bookmarkEntry.ts`, and `/playlist.m3u8`
also have Shelf adapters. They preserve Host-based bookmark entry URLs, GET and
HEAD bookmark redirects, query decoding for single-channel playlists, and the
Java error and CORS responses. `/proxy-stream/*` now also has a Shelf adapter
over the existing proxy pipeline. Media bodies remain streamed; only HLS
playlists are buffered for rewriting, with their existing 4 MiB limit. Proxy
GET, HEAD, OPTIONS, CORS, target rejection, and HLS rewrite behavior pass over
loopback HTTP. `ExternalPlaybackShelfRouter` composes these route handlers with
Remote Sync dispatch. `DesktopBackendShelfRouter` now classifies the Java
legacy, desktop API, playback, static SPA/PWA and fallback routes; handlers
remain injected and tests use sentinels for that dispatch contract.
`DesktopShelfServer` now supplies loopback HTTP and configured HTTPS listeners,
binds LAN addresses only through HTTPS, applies `LanAccessPolicy`, and uses the
local certificate store. Its test verifies loopback HTTP/HTTPS startup,
requests and shutdown. Dart's native verifier rejected the generated
self-signed server certificate when explicitly installed as a root, so the
test exercises exact stored-certificate SHA-256 pinning, hostname SAN matching,
and certificate validity dates; an incorrect fingerprint is rejected. The
pin-check helper is not yet integrated with a LAN client flow. A real LAN
interface and Java interoperability have not been verified. `WebFileResolver`
now rejects encoded and literal dot segments before URI normalization.

The Flutter app now opens the production database from Java's configured path,
owns `DesktopShelfServer`, and sends connected account, settings, catalogue,
publication, and Remote Sync calls to local Dart services. Keep the literal
legacy media type for Java compatibility; HTTP libraries that parse the type as
a standard MIME value may reject it. Remaining provider/player routes, other
unconnected Desktop API operations, peer self-signed certificate trust, and
live Java/LAN compatibility remain open. The exact Java servlet mappings,
current Dart route owners and implementation gaps are in
[`flutter-dart-phase5-route-matrix.md`](flutter-dart-phase5-route-matrix.md).

## Latest Stage 5 verification

After database bootstrap, local account/settings calls, and AccountInfo summary
parity were added, the backend-only migration suite completed with
`dart test test/migration --concurrency=1`: **1,017 tests passed, zero failures**.
After adding the settings Shelf adapter and direct cached-category calls, the
latest full backend-only run passed **1,024 tests, zero failures**.
Cached live channel reads and category-cache removal were then added to the
desktop client and verified by focused SQLite integration tests; the
subsequent full backend-only regression run passed **1,028 tests, zero
failures**. The latest full backend-only run, including production Shelf
startup, LAN/TLS integration, and SQLite-backed legacy account/category routes,
plus cached legacy ITV channels and Desktop API catalog routes, passed **1,036
tests, zero failures**. The existing `health()` method remains an
HTTP connectivity/authentication probe by contract.
The Shelf server guard also enforces the desktop API loopback/bearer filter;
focused loopback HTTP tests verify missing-token rejection and valid-token
acceptance while HTTPS pinning remains covered.
Focused Dart analysis on the changed production files reported no issues. The
Flutter-aware `flutter analyze --no-pub` run found no errors, but reported 30
lint warnings and infos across backend contract files and tests; none point to
the changed production files.
`git diff --check` passed, and the bundled Java migration SQL files exactly
match `core/src/main/resources/db/migrations`.

### Remote Sync production integration update

`DesktopBackendServerRuntime` now creates `DesktopRemoteSyncRuntimeService`
over the application's open SQLite connection and mounts all external
`/remote-sync/*` paths plus `/api/v1/remote-sync`. Pairing requests create UI
approval items; imports snapshot the live database and restore through the same
SQLite handle; outbound sync progress is exposed to the existing UI. The
desktop `UiptvApiClient` now calls this application service directly, while the
authenticated gateway remains available to local API clients. Runtime tests
cover the public health/request routes, incoming approval, explicit rejection,
protected session status, and the authenticated internal gateway. Focused
analysis reported no issues. The isolated pong sequence suite passes; it once
reported a connection reset during a combined focused run. The complete backend
migration regression suite subsequently passed with **1,039 tests and zero
failures**, including the runtime Remote Sync route coverage.

### EPG and Binge Watch runtime integration update

The production server runtime now mounts `/liveGuide`, `/playerEpg`,
`/api/v1/epg/live`, `/api/v1/epg/player`, `/bingeWatchSession`,
`/bingewatch.m3u8`, `/bingwatch`, and `/bingwatch/*`. XMLTV account schedules
and Xtream schedules are connected to the account-scoped EPG service. Runtime
integration tests verify XMLTV guide output, the legacy live-guide projection,
Binge Watch session creation, playlist generation, and episode redirect
behavior. Stalker native EPG fetch and provider-specific Binge Watch playback
resolution remain unsupported; those paths use only the configured XMLTV
fallback or cached/direct HTTP(S) episode command respectively.

The backend-only suite was rerun after these integrations with
`dart test test/migration --concurrency=1`: **1,039 tests passed, zero
failures**.

### Player gateway runtime integration update

`DesktopPlayerRuntimeService` now mounts `/player`, `/player/*`, and
`/api/v1/player`. It resolves direct URL requests plus cached ITV rows using
account and local database IDs, cached VOD rows using account/channel/category
provider IDs, and cached series episodes using account, series, channel, and
category identity. Runtime assertions cover those response URLs, actions, and
channel metadata. Provider link creation, uncached catalogues, bookmark and
watching-now selections, Binge Watch player resolution, and media inspection
are still explicit 501 gaps. The mismatched-pong test also now installs its
socket observer immediately after the WebSocket upgrade, before making its
separate health request; this preserves all assertions while avoiding a race
where a slow health request could consume the short keep-alive timeout before
the test began observing close frames.

After the player runtime change and cache-disabled lookup guard,
`dart test test/migration --concurrency=1 --reporter=failures-only` passed
**1,039 tests, zero failures**. Focused Dart analysis and `git diff --check`
passed. Stage 5 acceptance remains open:
uncached provider and Desktop API operations remain unavailable, peer
self-signed certificate trust has no user-managed flow, live Java
interoperability has not been exercised, and the route matrix still lacks the
complete per-operation Java test/request/response/security/limit mapping.
