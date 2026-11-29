# Security hardening implementation

Status: partial implementation on `main`, 29 November 2026.

This document records the security changes implemented from the review in
[issue #198](https://github.com/xixogo5105/uiptv/issues/198), what the tests
demonstrate, and the remaining work. It does not claim that every acceptance
criterion in that review is complete.

## Findings confirmed in the repository

- External playback previously concatenated the configured player command and
  stream URL before tokenizing them. A URL containing whitespace or quotes
  could alter process arguments.
- Jetty previously listened on discovered LAN interfaces as well as loopback.
  Most web APIs, playback gateways, published playlists and the proxy had no
  client authentication. Origin checks are useful browser protections but are
  not client authentication.
- Remote sync used a four-digit verification value, exposed it in status data,
  permitted unencrypted remote HTTP, used PBKDF2-HMAC-SHA1 with 120,000
  iterations and did not authorize session operations separately from knowing
  a session identifier.
- The SPA loaded player libraries and icons from unpkg and jsDelivr.
- Account-provider credentials remain stored as plaintext SQLite values.
- The existing VLC lifecycle notes correctly identify that a wedged native
  operation cannot be safely terminated from the same JVM.

## Implemented protections

### External player process arguments

`ExternalPlayerCommand` parses configured commands into immutable argument
lists, validates playback URL schemes, and appends the URL as one final process
argument. URLs are no longer concatenated into a command string. `--` is added
only for executable names recognized as VLC or MPV. The parser supports quoted
arguments and executable paths with spaces. Logs and launch failures do not
include the URL, command arguments, or process environment.

The accepted schemes are `http`, `https`, `rtsp`, `rtsps`, `rtmp`, `rtmps`,
`udp`, `rtp`, `mms`, `mmsh`, `ftp`, `file` and `srt`. Add another scheme only
after confirming it is used by supported account or local-playback flows.

### Local web server boundary

The HTTP connector always binds only to `127.0.0.1`. LAN access is an explicit,
machine-local setting in the Web Server section and is disabled by default.
When enabled, HTTPS binds to loopback and active site-local IPv4 addresses; it
does not bind public, link-local or IPv6 addresses. Existing Origin and Host
validation remains enabled.

Non-loopback HTTPS requests require HTTP Basic authentication with username
`uiptv` and a generated 256-bit shared access key. The key is shown once when
LAN access is enabled, stored only as a salted SHA-256 hash in Java Preferences,
and revoked when LAN access is disabled. Invalid keys are rate-limited per
client address. Remote-sync routes use their existing verification/approval
flow and session-secret authorization instead of the shared LAN key. The LAN
setting is intentionally outside SQLite so it is not transferred by database
restore or device sync.

The setup dialog lists LAN HTTPS URLs and the self-signed certificate's
SHA-256 fingerprint. Users must compare the fingerprint before trusting that
certificate in a browser. Android's normal TLS trust checks stay enabled;
automatic certificate enrollment for Android remote sync is not implemented.
A real second-device pairing and playback smoke test remains outstanding.
Third-party playlist clients also need support for Basic authentication and
the locally generated certificate; credentials are not embedded in playlist
URLs.

### Remote sync transport, session authorization and encryption

- Pairing transfer secrets are generated from 128 random bits and encoded as
  22 URL-safe Base64 characters. The session-creation approval workflow remains
  in place.
- Non-loopback sync URLs must use HTTPS; HTTP is accepted only for literal or
  named loopback hosts. Redirect following is disabled for sync HTTP requests.
  Android now uses the platform TLS trust store and hostname verification;
  the former trust-all certificate and hostname checks have been removed.
- After session creation, the transfer secret is sent in the
  `X-UIPTV-Remote-Sync-Secret` header, not in a query string. A shared API
  filter checks it for session status, upload, download, completion and
  keepalive operations. The WebSocket upgrade handler performs the same check.
  Session-secret comparison uses `MessageDigest.isEqual`; session endpoints
  return `Cache-Control: no-store`.
- Session-status JSON no longer returns the transfer secret. The new header is
  redacted by HTTP diagnostics. Existing query redaction covers `sessionId`.
- Desktop and Android now use transfer format `UIPTVRS2`: PBKDF2-HMAC-SHA256
  with 210,000 iterations derives a 256-bit key for AES-GCM, with a random
  16-byte salt, 12-byte nonce and 128-bit authentication tag. Key byte arrays
  and password character arrays are cleared where practical.
- A fixed interoperability vector is checked by desktop and Android tests,
  alongside wrong-secret and altered-tag rejection.

Legacy `UIPTVRS1` remote transfer files are rejected; no fallback decrypt path
was added. The cipher is used for remote-sync temporary transfers, not ordinary
database backup/export files. Because non-loopback HTTPS uses normal system
certificate and hostname validation, a self-signed certificate generated by
UIPTV is not automatically trusted by another device. Fingerprint pairing or
another safe certificate enrollment flow remains unimplemented, so remote
sync to such a certificate fails closed until it is installed in the Android
trust store. The desktop now provides an opt-in HTTPS LAN listener, but Android
certificate enrollment remains manual and has not been validated.

### Local web dependencies

The versions previously referenced by the SPA are now served from packaged
resources: Vue 3.5.44, Shaka Player 5.2.14, MPEG-TS.js 1.8.2, Mediabunny
1.62.1, Bootstrap Icons 1.13.2 and Video.js CDN package 10.1.0. Mediabunny's
AC-3 module is local as well. Video.js ESM dependencies and required CSS/fonts
are included. Third-party license and notice files are under
`api-server/src/main/resources/web/vendor/`; the web asset builder copies vendor
files without obfuscating them.

The runtime HTML and JavaScript no longer load these dependencies from unpkg or
jsDelivr. The existing app still intentionally loads provider media, playlist,
EPG and license URLs at runtime. No Content Security Policy was introduced:
the current SPA has inline code and media connections to provider-controlled
origins, and a restrictive policy has not yet been validated against browser,
DRM and playback behavior.

## Registered HTTP endpoint inventory

Every route is available over loopback HTTP when the server is running. With
LAN access enabled, routes are also available over HTTPS on site-local IPv4
addresses. Non-loopback requests require the shared LAN key except remote-sync
bootstrap and session routes, which use their own verification and session
authorization.

| Route group | Registered paths | Current treatment |
| --- | --- | --- |
| SPA and static resources | `/`, `/index.html`, `/drm.html`, `/manifest.json`, `/epg-labels.json`, `/sw.js`, `/icon*`, `/javascript/*`, `/js/*`, `/css/*`, `/images/*`, `/*` fallback | Loopback HTTP; optional LAN HTTPS plus shared-key Basic authentication and Origin/Host checks |
| Stream proxy and binge playback | `/proxy-stream/*`, `/bingewatch.m3u8`, `/bingwatch/*` | Loopback HTTP; optional LAN HTTPS plus shared-key Basic authentication; upstream URL and DNS protections retained |
| Catalog and account data | `/accounts`, `/categories`, `/channels`, `/seriesEpisodes`, `/seriesDetails`, `/vodDetails`, `/liveGuide`, `/playerEpg` | Loopback HTTP; optional LAN HTTPS plus shared-key Basic authentication |
| Playback and watching state | `/player/*`, `/bingeWatchSession`, `/watchingNow`, `/watchingNowSeriesEpisodes`, `/watchingNowSeriesAction`, `/watchingNowVod`, `/watchingNowVodAction` | Loopback HTTP; optional LAN HTTPS plus shared-key Basic authentication |
| Bookmarks, settings and playlists | `/bookmarks`, `/config`, `/playlist.m3u8`, `/bookmarkEntry.ts`, `/bookmarks.m3u8`, `/iptv.m3u8`, `/iptv.m3u` | Loopback HTTP; optional LAN HTTPS plus shared-key Basic authentication |
| Remote sync bootstrap | `/remote-sync/health`, `/remote-sync/request` | Loopback HTTP; optional LAN HTTPS; pairing verification and approval remain required |
| Remote sync session operations | `/remote-sync/status`, `/remote-sync/upload`, `/remote-sync/download`, `/remote-sync/complete`, `/remote-sync/keepalive` | Loopback HTTP or optional LAN HTTPS plus transfer-secret header validation; WebSocket handshake also validates the secret |

Per-device identity, per-device revocation and certificate enrollment are not
implemented. The LAN key is shared by all browser clients; disabling LAN access
revokes it for all of them.

## Not implemented

- **Credential encryption at rest:** provider usernames, passwords and other
  account secrets remain plaintext in SQLite. No keystore abstraction or
  database migration has been added. This is a material remaining exposure.
- **Device-specific LAN pairing:** the LAN key is shared across clients; there
  is no device registry or individual device revocation.
- **Certificate enrollment:** UIPTV displays a SHA-256 fingerprint, but does
  not install or automatically trust its self-signed certificate on browsers or
  Android devices. Default TLS verification remains fail-closed.
- **KDF performance measurement:** 210,000 PBKDF2 iterations were selected for
  the upgraded format, but the derivation cost has not been benchmarked across
  supported Android devices and desktop hardware.
- **Content Security Policy:** assessed but not enabled; browser behavior has
  not been validated with a CSP.
- **Windows runtime optimization:** no Windows package was available here for
  `jdeps`, runtime-image analysis, size comparison or clean-machine validation.
- **VLC isolation implementation:** no player architecture was changed. See
  `docs/VLC_WORKER_PROCESS_PROPOSAL.md` for the requested future proposal.

These omissions should be resolved before describing the entire security plan
or issue #198 as fully fixed.

The complete changed-file inventory for this implementation is in
`docs/SECURITY_CHANGE_MANIFEST.md`.
