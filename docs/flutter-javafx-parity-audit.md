# Flutter and JavaFX desktop parity audit

Source comparison of the Flutter branch on 29 November 2026. JavaFX defines the workflows. The desktop handoff also requires the catalogue to stay usable in floating playback and EPG to load only during playback or explicit Guide actions. Native-window behavior, visual matching, and real provider playback require desktop verification.

The follow-up implementation added Xtreme credentials, account cache clearing,
provider-ID category search, provider episode refresh, server-side Watching Now
search, publication configuration, remote sync, settings data clearing, and
Flutter release archive jobs. The table below records the original audit
findings. The [desktop API notes](desktop-api-v1.md#desktop-management-workflows)
describe the workflows added afterward.

| Area | Behavior found in Flutter | Confirmed gap or verification needed |
| --- | --- | --- |
| Navigation and settings menu | Favourites, Accounts and Watching navigation. Settings menu includes bulk import, cache reload, logs, parental lock, display and theme switches, Help, updates and About. | Compare keyboard focus and enabled states on all three platforms. Flutter startup previously bypassed the saved Lightweight Mode preference. The Java entry point now honors it before choosing the Flutter or JavaFX interface. |
| Localization | The shell and individual dialogs request Java bundle labels. | The shell's batch previously failed because four requested keys were rejected by the gateway. The allowlist and language-change refresh are fixed. Review remaining literal labels and native menus separately. |
| Favourites and Recent | Persisted category pills, separate Recent playback, search, Manage, category move, multi-selection, playback, and individual Recent removal. | Added the five JavaFX sort choices, search matching and empty-search feedback, and the JavaFX confirmation for context-menu deletion. Saved drag order is still missing. The Flutter gateway and manager support category creation and deletion. The handoff also asks for category rename and reorder. |
| Accounts and editing | Search, type filtering, cards, mode switching, account editing, deletion, MAC selection and verification, and cache reload. | Local M3U creation and editing now have a file picker. JavaFX also has dedicated Xtreme credential management and a confirmed per-account cache clear. Those workflows are absent from the Flutter account editor. |
| Categories and channels | Mode-aware category browsing, live/VOD/series lists, paging, playback resolution, saved channel actions, and a channel guide action. | JavaFX category search matches title and provider category ID. Flutter matches title and alias. Implement provider-ID matching on Java's side while keeping requests that identify a category keyed by its local row ID. Compare plain-text table behavior, card badges, and provider paging with real accounts. |
| Series episodes | Catalogue and Watching Now open series details and season lists and load episodes in batches. | The Reload from server button repeats the ordinary listing request. JavaFX has a dedicated reload flow. Fixed overlapping responses from a previous open of the same series and disabled the button while episodes load. |
| Watching Now | Separate Series/VOD views, debounced search, details, episode actions, external-player options and removal. | Flutter filters the entries it has loaded and requests additional pages as the list scrolls. Verify matches beyond the loaded page and independent paging for each mode. Resume position across sessions and metadata parity need end-to-end evidence. |
| Embedded playback | Wide and narrow layouts, player-level keyboard handlers, fullscreen, channel navigation, tracks and a hover bar. | Compare control order, focus, the idle timer and seekability against JavaFX across widths and stream types. The Flutter layout mounts the persistent guide footer in the wide-view branch. Validate guide placement against the required narrow layout. |
| Picture in picture | Flutter can park the app window as a movable player and restore the previous bounds. The layout code separately contains an in-window floating surface. | The current PiP action converts the main window into the player. JavaFX uses a separate PiP stage and the handoff requires continued catalogue access. The Flutter action never reaches the in-window floating layout because window PiP takes precedence. |
| Stream requests | Flutter passes a supplied headers map to media_kit and asks Java for the playback URL. | Verify the API response includes required headers across provider and proxy paths. Test headers, retries, audio, subtitles, and layout transitions with live and seekable streams. |
| Settings, backups and publication | Player paths, theme, zoom, language, parental filters, EPG, web server settings, TMDB, local archive creation and restoration. | JavaFX also exposes published M3U category configuration, remote import/export with approval and progress, and settings actions to clear all cache or Watching Now. The corresponding Flutter workflows are absent. |
| Packaging and platform checks | Java development launcher invokes Flutter with loopback settings. Flutter runner code exists for macOS, Windows and Linux. | Repository release workflows do not build a Flutter desktop distribution. Native pickers, PiP, fullscreen, window restore, and production packaging remain to be checked on each OS. |

## Source entry points

- JavaFX navigation and settings use `RootApplication`, `BaseMainApplicationUI`, and `ConfigurationUI`.
- JavaFX catalogue, Favourites and Watching Now use `AccountListUI`, `ManageAccountUI`, `CategoryListUI`, `ChannelListUI`, `BookmarkChannelListUI`, `WatchingNowUI`, and `BaseEpisodesListUI`.
- JavaFX playback and window behavior use `BaseVideoPlayer`, `VlcVideoPlayer`, and `MacOsPipWindowSupport`.
- Flutter composes the workflows in `UiptvDesktopShell`, `DesktopAccountEditor`, `DesktopWatchingNowScreen`, `DesktopSettingsScreen`, `DesktopPlayerLayout`, and `UiptvPlayer`.
- The Java boundary uses `HttpDesktopApiV1GatewayServer`, `DesktopApiV1Dtos`, `HttpPlayerJsonServer`, and the core application services.
