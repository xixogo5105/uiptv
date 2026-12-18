<img src="https://github.com/xixogo5105/uiptv/assets/161976171/5563a042-157e-4ae7-bb6e-a72b38c8aa62" width="64" height="64" alt="UIPTV logo">

# UIPTV

[![GitHub release](https://img.shields.io/github/v/release/xixogo5105/uiptv)](https://github.com/xixogo5105/uiptv/releases/latest)
[![GitHub license](https://img.shields.io/github/license/xixogo5105/uiptv?branch=main)](LICENSE)
[![Main build](https://github.com/xixogo5105/uiptv/actions/workflows/build.yml/badge.svg?branch=main)](https://github.com/xixogo5105/uiptv/actions/workflows/build.yml)
[![Maintainability Rating](https://sonarcloud.io/api/project_badges/measure?project=xixogo5105_uiptv&metric=sqale_rating)](https://sonarcloud.io/summary/new_code?id=xixogo5105_uiptv)
[![Coverage](https://sonarcloud.io/api/project_badges/measure?project=xixogo5105_uiptv&metric=coverage)](https://sonarcloud.io/summary/new_code?id=xixogo5105_uiptv)
[![Codecov](https://codecov.io/gh/xixogo5105/uiptv/branch/main/graph/badge.svg)](https://app.codecov.io/github/xixogo5105/uiptv)

UIPTV brings Stalker Portal, Xtreme Codes, and M3U sources into one organised library for Live TV, VOD, and Series. Use it on Windows, Linux, macOS, Android, or through the browser app served by UIPTV Desktop.

The desktop application manages provider accounts and cached catalogues. Browse and search content, filter categories, manage bookmarks and viewing history, use Parental Lock, and choose an embedded or external player. Android can run independently or pull an approved configuration snapshot from desktop. The local web app provides browser access to the desktop library and selected playlist and JSON endpoints.

<img src="website/uiptv-desktop.png" alt="UIPTV desktop account browser, channel list, embedded player, and About window" width="960">

## Get UIPTV

- [Latest GitHub release](https://github.com/xixogo5105/uiptv/releases/latest) for current installers and APKs. Available operating systems, architectures, and package formats are listed with each release.
- [Android quick start](ANDROID.md) and [full Android user guide](mobile/USER_GUIDE.md).
- [Upcoming release notes](release_notes.md) for the changes currently prepared in this checkout.

## Features

- **Provider accounts** for Stalker Portal, Xtreme Codes, and local or remote M3U playlists.
- **Unified library** for Live TV, VOD, and Series, with search, category filters, bookmarks, recent playback, and Watching Now.
- **Player choices** across embedded VLC on desktop, configurable external players, embedded MPV for ordinary Android streams, ExoPlayer for supported Android DRM playback, and a browser player in the local web app. Desktop embedded VLC requires VLC 3.x on the host system. Codec, DRM, and stream compatibility depend on the provider and selected player.
- **Programme guide** fetched from account-level provider or XMLTV sources for playback and explicit Guide actions. Guide data is not cached in catalogue cards or local EPG tables. See [EPG behavior](EPG.md).
- **Parental Lock** for protected filter settings and Stalker content marked censored by the provider.
- **Local web access** for browsing accounts, Live TV, VOD, Series, bookmarks, Watching Now, and available playlist and JSON endpoints.
- **Playlist publishing** with controls for selecting accounts, categories, or channels.
- **One-way remote sync** where Android requests and desktop approves a portable configuration snapshot. The desktop catalogue cache is not copied to Android.
- **Maintenance and data tools** for refreshing provider catalogues, managing cache expiry, backups, and local database sync.

When enabling network access, review the server security settings. HTTPS LAN access can require a pairing key. Plain HTTP LAN access is an explicit opt-in and sends traffic without encryption or authentication.

## Documentation

- [Desktop user guide](GUIDE.md)
- [Android quick start](ANDROID.md)
- [Android user guide](mobile/USER_GUIDE.md)
- [Account import formats](ACCOUNT_IMPORT_GUIDES.md)
- [EPG guide](EPG.md)
- [Release history](https://github.com/xixogo5105/uiptv/releases)
- [Translation contributions](TRANSLATIONS.md)

## Build from source

Desktop builds use Java 25 and the Maven wrapper. Run commands from the repository root.

```bash
./mvnw clean package
```

Native desktop packages can be built for the supported target profiles. Windows installer builds require WiX Toolset on `PATH`. Linux DEB builds require `fakeroot`, and RPM builds require `rpm`.

```bash
./mvnw clean package -P windows-x86_64
./mvnw clean package -P mac-aarch64
./mvnw clean package -P linux-x86_64,pkg-deb
./mvnw clean package -P linux-x86_64,pkg-rpm
```

The desktop distribution output is written to `javafx-app/target/dist`. For Android prerequisites, native libmpv setup, test commands, signing, and APK paths, see [mobile/README.md](mobile/README.md).

## Project modules

- `core/` contains shared domain models, persistence, migrations, import parsers, cache reloaders, services, and application orchestration.
- `api-server/` contains the local HTTP server, JSON and playlist endpoints, and bundled browser application.
- `javafx-app/` contains the desktop UI, playback implementations, and native packaging configuration.
- `lightweight-ui/` provides the server-only desktop control window.
- `mobile/` contains the Android app and Kotlin Multiplatform shared code.
- `website/` contains the project website published separately from the in-app browser application.
- `coverage-aggregate/` combines test coverage reports.

## Contributing

Bug reports, fixes, and improvements are welcome. Start with the user guides and architecture notes relevant to your change. Run the focused tests for affected modules, then the broader test suite when practical. Translation contributions and corrections are described in [TRANSLATIONS.md](TRANSLATIONS.md).

This project organises access to provider-supplied services and streams. Users are responsible for ensuring they have the rights and permissions required for the content they access.
