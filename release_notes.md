# UIPTV 1.1.8 release highlights

This release brings together desktop, Android, and browser improvements across playback, catalogue management, account security, and local-network use.

## Desktop playback

- MPV can attach to a running UIPTV session over JSON IPC, preserving playback across app restarts when enabled.
- The MPV controls include channel navigation, mute, repeat, manual reload, and a timed programme-guide panel.
- Live-stream recovery can refresh provider URLs. Automatic recovery follows the Repeat setting, while manual Reload remains available.
- VLC playback handles provider redirects, cookies, TLS, and HLS sources more reliably.
- The embedded player shows updated playback status and channel navigation.
- Playback details include stream metadata and track controls where the selected player exposes them.

## Android playback and library

- Android MPV uses native buffering defaults and requests the highest available HLS rendition.
- The Android app supports independent Stalker Portal, Xtreme Codes, and M3U accounts, or a one-way approved library pull from desktop.
- Android uses embedded MPV for ordinary streams and Android Media / ExoPlayer for supported DRM playback. Installed external players can also be selected.
- Failed or delayed provider requests no longer prevent a later channel selection from opening. Superseded channel and episode requests cannot replace the current selection.
- Playback can retry a failed startup, and a live stream can be refreshed when repeat recovery is enabled.
- Series playback supports episode selection and binge-watching through a season.
- Player controls include video details, frame rate, display sizing, audio and subtitle tracks where supported, and playback recovery.
- Android 7.0 (API 24) and newer are supported by the universal APK.
- Android playback no longer waits on unrelated startup work before opening the selected channel.

## Catalogue and account management

- Desktop can refresh a single live TV category.
- Stalker catalogue refresh checks paginated responses before replacing saved live-channel data. Incomplete results retain the previous catalogue.
- Account details show provider-recorded dates and clearer expiry indicators.
- Cache management supports account-level refresh, cache expiry settings, and provider-specific Stalker MAC handling.
- Bookmarks support batch operations, recent playback history, and Watching Now workflows.

## Desktop interface and themes

- Desktop and Android provide theme and accent controls with improved contrast and player styling.
- Windows desktop packaging now explicitly builds the jpackage installer required by the Windows workflow.
- Desktop navigation, account and category cards, dialogs, settings, and playback status have been refined.
- Localised interface resources cover supported languages, including right-to-left presentation where applicable.

## Browser player and web assets

- The local web app supports accounts, Live TV, VOD, Series, bookmarks, Watching Now, search, player controls, and selected playlist and JSON endpoints.
- The browser app and embedded player inherit desktop light/dark theme and accent selections by default, while retaining a browser-specific theme choice when set.
- Selected web tabs and filters follow the chosen desktop accent colour.
- The web player ends its guide loading state and reports when programme details are unavailable.
- Browser playback bundles its player libraries and supports HLS, DASH, MPEG-TS, and MKV workflows where available in the browser and stream.
- The self-hosted Video.js browser player bundle and stylesheet are updated to 10.10.0, including the matching HLS and DASH integrations.
- Web playback routing handles failed stream starts and subsequent channel selections more reliably, preserving responsive HLS playback recovery.
- The service-worker cache and asset URLs are refreshed so browsers can retrieve the current first-party scripts and styles.

## Security, guide, and sync

- Parental Lock can protect filter management and Stalker content marked censored by the provider.
- EPG data is fetched when playback or an explicit channel Guide action requests it. Guide data is not retained in catalogue cards or a local EPG cache.
- Android requires HTTPS for LAN sync (default HTTPS port `8443`). Android can pull a portable configuration snapshot from a running desktop after approval. Sync is one-way into Android and does not copy the desktop's cached channel catalogue.
- HTTPS LAN access can require a pairing key. Plain HTTP LAN access remains a separate opt-in and is unencrypted and unauthenticated.

## Upgrade notes

- Back up important data before upgrading or synchronising. A desktop sync applies a snapshot to Android.
- Desktop VLC playback requires VLC 3.x installed on the host. Android and browser playback use their respective embedded player stacks.
- Check the release assets for available operating systems, architectures, and package formats.

Download the universal Android APK from the release assets. See the [Android quick start](https://github.com/xixogo5105/uiptv/blob/main/ANDROID.md), [Android user guide](https://github.com/xixogo5105/uiptv/blob/main/mobile/USER_GUIDE.md), and [desktop guide](https://github.com/xixogo5105/uiptv/blob/main/GUIDE.md) for setup and detailed instructions.
