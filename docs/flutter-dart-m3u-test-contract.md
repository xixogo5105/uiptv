# M3U ingestion test contract for Dart

This worksheet maps **58 Java test declarations and 60 executed cases** in
playlist account import, playlist parsing, and M3U cache reload. Each table
preserves the observable expectations and identifies the test boundary for
the Dart port. Use the original method for exact fixture values, assertion
messages, and setup. The Dart ports cover 32 declarations and 34 invocations.
Account persistence and cache reload integration remain open.

## Where the tests run

| Flow | Current path | Dart test boundary |
| --- | --- | --- |
| Bulk account import | `UiptvApiClient.importAccounts` sends `POST /api/v1/accounts/import`. The Java gateway calls `BulkAccountImportApplicationService`, then `TextParserService` and `M3uParser`. | Call the Dart importer directly. Verify returned account values and, where asserted, read back the persisted rows. An HTTP client mock cannot verify those writes. |
| Channel and category parsing | `M3U8Parser` exposes local path, URI, URL, and streaming entry points. `CategoryService` and `M3uCacheReloader` consume its output. | Use the production parser with UTF-8 temporary files, a controlled HTTP transport, and a stream of entries. Preserve result fields and errors at the matching entry point. |
| Cache reload | `UiptvApiClient.startCacheReload` sends `POST /api/v1/cache-reloads`. Java dispatches M3U accounts through `AccountCacheReloaderFactory` to `M3uCacheReloader.reloadCache`. | Call the Dart reload service and inspect categories, channels, and diagnostics. Use a disposable database for persistence and replacement. Use doubles for source counts, fallback paths, or source failures when the Java assertion requires them. |

Use synthetic account credentials and DRM fixture values with the same input
shape. Temporary files can contain inert example URLs. Controlled HTTP
responses cover method, header, status, and source handling without
contacting a provider. Seed a new disposable database per persistence case.
Keep account and category row IDs distinct from provider IDs when reading
back cache results.

## Account import

The first six cases call `M3uParser.parseAndSave`. The following eleven
exercise a Java test helper that assembles accounts from production URL
utilities. Run those fixture cases through the real Dart importer entry point
or its production parsing stage, preserving their assertions on the returned
accounts. The Java helper remains available for comparison. [M3uParserTest.java](../core/src/test/java/com/uiptv/util/M3uParserTest.java)

| Java case | Dart assertions to preserve |
| --- | --- |
| `convertedAccountsWithTheSameEndpointCanBeGrouped` | Three inputs across two endpoints return two accounts. Read back the grouped endpoint and verify both exact username/password pairs in its credential collection. |
| `convertedAccountsRemainSeparateWhenGroupingIsDisabled` | Two same-endpoint inputs return and persist two rows in creation order, named with the plain hostname and its `(2)` suffix. |
| `invalidFileUrlsAreSkippedBeforeNamingValidAccounts` | Reject a missing playlist and an existing file with an unsupported extension. The sole returned and persisted result is the remote account with its unsuffixed name and `M3U8_URL` type. |
| `singleRemotePlaylistUsesBaseNameWithoutSuffix` | A single remote source using a custom port returns one `M3U8_URL` account named after the hostname. |
| `localPlaylistPathImportsAsLocalAccountAndUsesItsFilename` | A UTF-8 local playlist imports as one `M3U8_LOCAL` account with the filename as its name, normalized absolute playlist path, and empty account URL. |
| `fileUrlImportsAsLocalPlaylist` | A file URI imports as one `M3U8_LOCAL` account with the normalized absolute playlist path. |
| `testParseSimpleM3uUrls` | Return three remote M3U accounts and preserve the two specifically asserted source hosts. |
| `testParseM3uUrlsWithCredentials` | Conversion disabled preserves all three remote account types and the asserted credential query parameters in the full playlist URL. |
| `testConvertM3uToXtremeAccounts` | Conversion enabled produces three `XTREME_API` accounts with non-null credentials, the three exact input credential pairs, and base URLs without playlist query parameters. |
| `testParseMixedM3uUrls` | Two plain sources stay M3U. The one credential-bearing source becomes Xtreme with the expected credentials. |
| `testParseMultipleM3uUrlsOnSameLine` | Three space-separated sources return three accounts and preserve all three hosts. |
| `testParseM3uUrlsWithVariousParameters` | Reordered and additional parameters still produce three Xtreme accounts with non-null, non-empty usernames and passwords. |
| `testParseM3uUrlsWithSpecialCharactersInCredentials` | Both URLs with punctuated usernames and percent-encoded password characters are accepted and yield non-null credentials. |
| `testM3uUrlsWithoutCredentialsNotConverted` | All three inputs stay M3U with conversion enabled, including the `get.php` source without credentials. |
| `testParseM3uUrlsWithHttps` | Both the converted endpoint and the plain playlist keep HTTPS. |
| `testParseM3uUrlsWithCustomPorts` | All three converted account URLs preserve their respective ports, 8080, 9090, and 3000. |
| `testConvertedXtremeAccountsHaveCorrectNames` | Three conversions produce three names containing the corresponding hostname components. |

## Playlist parsing

The factory `resolvesChannelUrlVariants` is **three independent fixtures**.
For streaming parity compare ordered signatures containing ID, group, title,
source URL, logo, DRM type and license URL, clear keys, input stream add-on,
and manifest type. Keep the missing-file cases separate from HTTP status
errors and from syntactically invalid or empty entries.
[M3U8ParserTest.java](../core/src/test/java/com/uiptv/util/M3U8ParserTest.java)
[M3U8ParserCoverageTest.java](../core/src/test/java/com/uiptv/util/M3U8ParserCoverageTest.java)

| Java case | Dart assertions to preserve |
| --- | --- |
| `resolvesChannelUrlVariants` | One result with the exact title and source URL for each fixture. Cover a standard entry, a decorative separator before the URL, and a text heading before the URL. |
| `normalizesEscapedUrlForms` | One entry whose Unicode-escaped slashes are decoded to the exact normalized source URL. |
| `parsesKodiPipeSeparatedHttpHeadersFromStreamUrls` | The source URL excludes the pipe suffix. Preserve the exact user-agent and referrer values in VLC options and the referrer in the URL-header metadata. |
| `mapsComClearKeyAlphaAndParsesClearKeys` | One entry, normalized `org.w3.clearkey` type, non-null key collection, and exact synthetic key ID to key mapping. |
| `doesNotCreateEntryWhenNoValidUrlExists` | The invalid first entry yields no channel and the next valid entry yields exactly one correctly titled channel. |
| `splitsSemicolonSeparatedGroupTitlesForChannelEntries` | Trim group names and deduplicate repeats. Return exactly two entries with the same title and the exact two groups. |
| `splitsSemicolonSeparatedGroupTitlesForCategories` | A temporary playlist exposes both specified categories through category parsing. |
| `retainsKodiPlaylistAttributesAndDirectivesAndUsesExtgrpForCategories` | Six channel rows with the exact set of groups. The next entry inherits the active directive groups. Assert ID, channel number, guide title, catchup, VLC user-agent and referrer, web manifest metadata, playlist type, and both directive groups in the category path. |
| `parsesUrlSourcesForHttpAndFileProtocols` | The HTTP source uses GET with `User-Agent: UIPTV`. Assert count, exact remote channel ID and logo, and remote group. A file URI preserves the relative stream and exposes the local group. |
| `rejectsHttpErrorInsteadOfTreatingErrorPageAsEmptyPlaylist` | A controlled HTTP 403 with an HTML body produces an I/O failure carrying the HTTP status. |
| `streamingChannelParsersMatchCollectingParsers` | Local-path and file-URI streams match collecting output for the full ordered entry signature across multi-group, DRM, and uncategorized entries. |
| `wrapsIoFailuresForInvalidPathsAndUrls` | Missing local path and missing file URI produce I/O failures in both the channel and category entry points. |
| `coversDrmMetadataAndUrlHeuristics` | Seven entries. Preserve the ungrouped fallback, relative and absolute sources, Widevine type and license fields, add-on and manifest, clear-key JSON, empty malformed keys, and a retained license URL for an unknown type. |
| `categoryParsingAddsUncategorizedAndSkipsInvalidGroups` | Return synthetic All and Uncategorized groups, and exclude an explicit All entry with the asserted ID and title pair. |
| `categoryParsingAddsUncategorizedWhenOnlyBlankGroupsExist` | The blank-group-only playlist still exposes Uncategorized. |
| `privateParserBranchesCoverErrorsAndLowLevelHelpers` | Preserve the All fallback on reader failure, rejection of an invalid category operation, empty title, unknown DRM, empty keys, empty URL normalization, rejection of blanks/comments/plain text, acceptance of a folder path, Uncategorized fallback, and rejection of a blank category. Use equivalent Dart inputs or justify any internal-only invariant individually. |
| `privateParserHelpersCoverUrlFormsAndClearKeyFallbacks` | Preserve escaped punctuation normalization, six accepted URL/path forms, legacy key-pair filtering, fallback after malformed key JSON, absence of DRM for plain AES-128 and unknown types, and both known type aliases. |
| `uriAndConsumerEntryPointsCoverLocalAndNullConsumerBranches` | A local URI yields one channel and exposes its group. Preserve the two no-throw cases for an absent consumer, or document the equivalent if the Dart API uses an optional stream subscription. |
| `coversSourceAndEntryParserBoundaryBranches` | Preserve null and blank source handling, uppercase HTTP and HTTPS recognition, the missing URI argument error, no result from flushing an incomplete entry, and one correctly titled result from the next complete entry. |
| `parsesDirectivesDrmHeadersAndRelativeStreamForms` | Three results. Assert first ID, source URL, normalized DRM, manifest, and header metadata. Preserve the second relative source and the third directive group. Exclude the incomplete trailing entry. |
| `parsesCategoriesAndHandlesEmptyOrMalformedInputs` | The Java method calls the **channel** source parser. Preserve the single result for its valid file fixture, the empty result for a null source, and the successful repeat parse. |

## M3U cache reload

Observe category names, provider channel identities, channel counts,
diagnostics, and persistence side effects. Source call counts and streaming
versus collecting behaviour are part of the corresponding tests. The
playlist-switch cases require the real persistence path.
[M3uCacheReloaderTest.java](../core/src/test/java/com/uiptv/service/cache/M3uCacheReloaderTest.java)
[M3uCacheReloaderUnitTest.java](../core/src/test/java/com/uiptv/service/cache/M3uCacheReloaderUnitTest.java)
[M3uCacheReloaderPlaylistSwitchTest.java](../core/src/test/java/com/uiptv/service/cache/M3uCacheReloaderPlaylistSwitchTest.java)

| Java case | Dart assertions to preserve |
| --- | --- |
| `m3uReloader_skipsPersistenceWhenCategoryFetchIsEmpty` | No persisted categories and the diagnostic reports no categories. |
| `m3uReloader_persistsChannelsForSuccessfulCategories_andIgnoresFailures` | One persisted category and channel, a success diagnostic, and an empty-group diagnostic for Sports. |
| `m3uReloader_buildsChannelMapOncePerReload` | Exactly one source-map build and three persisted categories. |
| `m3uReloader_singleNonAllCategoryTreatedAsAll` | All is the sole persisted category, holds both channels, and the single-group diagnostic is emitted. |
| `m3uReloader_uncategorizedOnlyCreatedWhenItHasChannels` | Exactly All and Sports survive. Uncategorized is absent. |
| `m3uReloader_uncategorizedCreatedWhenItHasChannelsAndOtherCategoriesExist` | Three persisted categories and an Uncategorized bucket for its populated input. |
| `m3uReloader_noUncategorizedWhenOnlyAllExists` | All is the sole persisted category. |
| `m3uReloader_multipleCategoriesPreservedWhenNotSingleCategory` | Persist exactly three categories including All, News, and Sports. |
| `m3uReloader_appliesActiveFiltersBeforeSavingCache` | Preserve ordered All, Sports, and News. The two filtered provider channel IDs are absent by account and four channel rows remain. Diagnostics report one censored group and two censored channels. |
| `m3uReloader_emptyEntriesFilteredOut` | Exactly All and Sports remain. News is absent and reported as filtered out. |
| `m3uReloader_singleUndefinedCategoryMergedToAll` | All is the sole category with three channels and the single-group diagnostic. |
| `m3uReloader_allEmptyCategoriesMergedToAll` | An empty import writes no categories, including no synthetic All row. |
| `remoteM3uSourceAllowsRawQuerySeparators` | Preserve raw pipe separators when handing the playlist source to the HTTP transport, including the expected GET and user agent. Return one correctly titled and grouped entry. |
| `createAllCategoryWithAccumulatedChannels_whenNoMatchingCategories` | Produce only All and add its bucket with both accumulated channels when none of the named category buckets match. |
| `singleNonAllCategory_mergesChannelsIntoExistingAll_withImmutableLists` | Preserve All as the sole result, with both channels merged even when the inputs are immutable lists. |
| `singleNonAllCategory_noChannels_createsAllWhenMissing` | Create the sole All category when absent without creating an empty channel bucket. |
| `privateM3uHelpersCoverHiddenBucketsAndSourceEligibility` | Identify the hidden group key and remove its bucket. Remove its shared hidden channel from the visible bucket while preserving the visible channel. Account for null-safe filtering, counting and key collection, channel keys, collection cleanup with immutable input, and eligibility of null, blank, and valid remote sources. |
| `categoryFilteringDropsEmptyUncategorizedAndRetainsPopulatedGroups` | Exact result order is All followed by News. Exclude empty Uncategorized and the empty named group. |
| `reloadCache_replacesOldCategoriesWhenPlaylistGroupingChanges` | On one saved account, reload News and Sports, rewrite the same source, and reload again. The final set is exactly All, English, Spanish, and French. News and Sports are absent. |
| `reloadCache_streamsReadableLocalPlaylistAndKeepsAllBucketComplete` | Use the streaming path. Assert the exact four category names, channel memberships in each bucket, and six stored rows for the account. All contains the shared, ungrouped, and All-only channels. Both named groups contain the shared channel. |

## Reference run and status

The [Dart account parser tests](../desktop_flutter/test/migration/m3u_account_parser_test.dart)
cover the 11 cases that relied on the Java parsing helper. Their fixture
hosts use reserved example domains and synthetic credentials. The six
`parseAndSave` cases are still open because they exercise the Java
persistence path.

The [Dart cache category tests](../desktop_flutter/test/migration/m3u_cache_category_filter_test.dart)
cover four category-selection cases and preserve their assertions on the
mutated channel buckets. The remaining cache cases still require ports,
including the SQLite-backed reload and replacement checks.

The [Dart parser tests](../desktop_flutter/test/migration/m3u_playlist_parser_test.dart)
cover the public parsing cases listed above, with a temporary filesystem
fixture and an injected HTTP transport. The parser entry points report that
the implementation is absent. Four Java cases remain open for the private
helper, URI, callback, and parser lifecycle behaviours described in the table.

All 60 M3U invocations passed in the full headless Java reactor on
`6e540b1b`. The command and repository-wide totals are in the
[migration testing report](flutter-dart-migration-testing.md).
The [case inventory](flutter-dart-java-test-inventory.tsv) remains the source
of truth for Dart counterpart status. Stage 1 stays open until these and the
rest of the applicable cases have executable Dart counterparts.
