# Security and regression testing

Validation performed for the security hardening changes on 29 November 2026.
This is a record of automated checks; no visible-device playback or second-device
LAN pairing smoke test was performed.

## Automated checks

### Baseline before changes

The initial relevant desktop/core baseline passed 38 selected tests:

```bash
./mvnw -pl javafx-app -am \
  -Dtest=ProviderIdentityContractTest,CmdLineRunnerTest,ServerUrlUtilTest,PlaybackUIServiceTest,RemoteSyncTransferCipherTest,RemoteSyncJsonTest,RemoteSyncSessionServiceTest,RemoteSyncClientServiceTest \
  -Dsurefire.failIfNoSpecifiedTests=false test
```

### Java desktop, core and API server

The following focused Maven command passed after the latest code changes:

```bash
./mvnw -pl javafx-app,api-server -am \
  -Dtest=ProviderIdentityContractTest,CmdLineRunnerTest,ServerUrlUtilTest,PlaybackUIServiceTest,RemoteSyncTransferCipherInteropTest,VerificationCodeGeneratorTest,RemoteSyncSessionServiceTest,RemoteSyncJsonTest,RemoteSyncHttpClientTest,RemoteSyncClientServiceTest,RemoteSyncApplicationServiceTest,RemoteSyncSessionAuthenticationFilterTest,WebVendorAssetsTest,LocalRequestOriginFilterTest,HttpProxyStreamServerTest,UIptvServerTest,HttpUtilTest \
  -Dsurefire.failIfNoSpecifiedTests=false test
```

This compiled the `core`, `api-server`, `lightweight-ui` and JavaFX modules and
ran 98 selected tests successfully with zero failures, errors or skips. The test groups cover provider identity,
player command parsing and URL argument handling, loopback URL publication,
remote-sync session authorization and secret handling, cipher interoperability,
origin rejection, proxy protections, API server setup and local web assets.

The LAN opt-in follow-up also passed this focused run:

```bash
./mvnw -pl javafx-app,api-server -am \
  -Dtest=LanAccessSettingsTest,ServerUrlUtilTest,I18nTest,LanAccessAuthenticationFilterTest,LocalHttpsCertificateStoreTest,LocalRequestOriginFilterTest,RemoteSyncSessionAuthenticationFilterTest,UIptvServerTest \
  -Dsurefire.failIfNoSpecifiedTests=false test
```

All 41 selected tests passed. This compiled the core, API server, lightweight
UI and JavaFX modules and covered the off-by-default setting, HTTPS-only LAN
filtering, key validation and revocation, per-address rate limiting, loopback
HTTP binding, certificate SAN updates, and all translated resource bundles.

The web icon-font regression check also passed:

```bash
./mvnw -pl api-server -am \
  -Dtest=HttpCssServerTest,WebVendorAssetsTest,UIptvServerTest \
  -Dsurefire.failIfNoSpecifiedTests=false test
```

All 9 selected API-server tests passed. The new check verifies that WOFF2 bytes
are served with the `font/woff2` content type. The service-worker cache version
was bumped so clients discard the previously cached CSS response for the font.

### Android shared host tests

```bash
cd mobile
./gradlew :shared:testAndroidHostTest
```

This task ran 123 tests successfully, including Android encryption/decryption
against the desktop transfer vector and HTTPS/loopback transport policy checks.
Android main compilation succeeded. The broader `:shared:allTests` task was
attempted, but iOS simulator compilation failed in common sources with unresolved
`java.util.Locale`, `SimpleDateFormat`, `Date`, `System` and `HashMap.putIfAbsent`
references. The Android device suite was not run because no device test was
requested or attached.

The optional Node web asset transformation was attempted but could not start:
the checkout does not have the `clean-css` package installed. Maven's packaged
resource tests did pass and verified that the local vendor assets and license
files are present in the API server classpath.

## Manual checks still required

- Launch the desktop app and confirm embedded browser playback, DRM playback,
  external VLC/MPV playback and custom player configurations on macOS, Windows
  and Linux.
- Confirm the web SPA can load each supported provider stream offline from the
  packaged static assets after the app has been installed.
- Run real desktop-to-Android and desktop-to-desktop remote sync with a trusted
  HTTPS certificate; also confirm untrusted and hostname-mismatched certs fail.
- Confirm the default setting leaves HTTP on loopback and LAN access disabled.
- Enable HTTPS LAN access with **Require access key** selected, compare the displayed HTTPS certificate fingerprint, and
  confirm a second device must authenticate before reaching APIs and playlists.
- Check keyless HTTPS separately. On an isolated network, verify that enabling LAN HTTP allows playlist access without a key. Disable LAN HTTP and confirm remote HTTP access stops.
- Disable LAN access and confirm the shared key no longer authorizes requests.
- Exercise proxy playback against valid public HLS streams and recheck that
  private, loopback, link-local and reserved upstream destinations are rejected.
- No credential-at-rest migration test exists because credential encryption
  and migration are not implemented.
- Run Windows package/runtime measurements and clean-machine checks before
  proposing a reduced Java runtime.

## Security interpretation

Passing the listed unit and compile checks demonstrates the behaviors covered by
those tests. It does not establish complete LAN authentication, credential
encryption, certificate enrollment, offline playback, native player
compatibility or Windows packaging correctness. See
`docs/SECURITY_HARDENING.md` for the current limits.
