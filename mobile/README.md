# UIPTV Mobile

This directory contains UIPTV's Android application and shared Kotlin Multiplatform code. The Android app can be configured independently with Stalker Portal, Xtreme Codes, or M3U accounts, or paired with desktop for an approved one-way configuration sync.

## Modules

- `shared`: Kotlin Multiplatform module for shared Compose UI, sync contracts, account/cache contracts, and Android database migration support. Android is the supported application target. iOS framework targets remain deferred and are buildable for development.
- `androidApp`: Android application module that hosts the shared Compose UI, applies the compatible database migrations, and provides Android storage, cache maintenance, playback, and pull-from-desktop sync.

The Android interface uses Material 3 Compose controls. Account forms use outlined fields and dropdowns. Stalker account forms include a searchable timezone selector.

## EPG behavior

EPG has one enable/disable setting. Playback and explicit Guide actions request data from the account's native provider or XMLTV source. Catalogue cards do not fetch or retain programme summaries. Long-press a live channel or bookmark for guide and player options. The embedded player's edge-swipe guide opens even when no programmes are available.

The app does not retain an EPG database, downloaded guide file, or response cache. See [EPG behavior](../EPG.md) for source setup and provider limitations.

## Local Requirements

- End users installing a built APK do not need Android SDK, Gradle, or any other build tools. The APK packages the required libmpv and FFmpeg native libraries.
- Mobile CI uses JDK 21. Developers compiling from source need Android SDK Platform 37.1. The app targets API 36 and supports Android 7.0 (API 24) and newer.
- `ANDROID_HOME` set, or `sdk.dir=/path/to/android/sdk` in `mobile/local.properties`.
- Xcode command-line tools are required only for iOS framework linking. iOS targets are deferred and only enabled automatically when `xcrun xcodebuild -version` works, or explicitly with `-Puiptv.enableIosTargets=true`.

### libmpv Dependency

The app depends on an Android 7/API 24 rebuild of `dev.jdtech.mpv:libmpv`. CI restores the prebuilt AAR from the GitHub Actions cache; on a cache miss it rebuilds the AAR with `scripts/build-mobile-with-libmpv.sh`. Mobile CI must not create or consume UIPTV GitHub Releases for this dependency.

The upstream source commit is pinned in [`scripts/libmpv-android.ref`](../scripts/libmpv-android.ref). The build embeds that commit in the AAR and checks it before reusing a cached AAR, so CI cannot silently package a library from an older upstream revision.

```bash
./scripts/build-mobile-with-libmpv.sh :androidApp:assembleDebug
```

Run this command from the repository root. If `mobile/androidApp/libs/libmpv-android-api24.aar` already exists and `UIPTV_LIBMPV_REUSE_AAR=1` is set, the script reuses it. Otherwise it clones or updates `../libmpv-android`, applies the API 24 compatibility patch, builds `libmpv-release.aar`, copies it to `mobile/androidApp/libs/libmpv-android-api24.aar`, then runs the requested Gradle tasks.

To update libmpv, change the pinned revision and rebuild. Use a dedicated sibling checkout because the script restores patched files and checks out the pinned commit. The generated `mobile/androidApp/libs/` directory is intentionally ignored by git.

### Android SDK Setup

The simplest setup on every desktop platform is Android Studio:

1. Install a current Android Studio release with support for API 37.1 and Android Gradle Plugin 9.5.3.
2. Open SDK Manager.
3. Install Android SDK Platform 37.1.
4. Install Android SDK Platform-Tools and the compatible Android SDK Build-Tools. Native libmpv rebuilds also require the Android NDK and CMake.
5. Point Gradle at the SDK with `ANDROID_HOME` or `mobile/local.properties`.

macOS example:

```bash
export ANDROID_HOME="$HOME/Library/Android/sdk"
export PATH="$ANDROID_HOME/platform-tools:$ANDROID_HOME/cmdline-tools/latest/bin:$PATH"
sdkmanager "platforms;android-37.1" "platform-tools"
```

Linux example:

```bash
export ANDROID_HOME="$HOME/Android/Sdk"
export PATH="$ANDROID_HOME/platform-tools:$ANDROID_HOME/cmdline-tools/latest/bin:$PATH"
sdkmanager "platforms;android-37.1" "platform-tools"
```

Windows PowerShell example:

```powershell
$env:ANDROID_HOME = "$env:LOCALAPPDATA\Android\Sdk"
$env:Path = "$env:ANDROID_HOME\platform-tools;$env:ANDROID_HOME\cmdline-tools\latest\bin;$env:Path"
sdkmanager.bat "platforms;android-37.1" "platform-tools"
```

Instead of setting `ANDROID_HOME`, you can create `mobile/local.properties`:

```properties
sdk.dir=/absolute/path/to/android/sdk
```

On Windows, forward slashes are accepted:

```properties
sdk.dir=C:/Users/<you>/AppData/Local/Android/Sdk
```

## Compile And Test

Run all mobile commands from the `mobile/` directory.

Shared tests and build/compile checks are headless. Do not run UI actions that
open native dialogs or launch other apps in automated tests. Connected Android
instrumentation tests launch the app on the attached device, so keep them out of
the headless test run unless a separate device smoke test is explicitly needed.

Check shared Kotlin code, coverage, Android compilation, APK packaging, and Android test compilation:

```bash
../scripts/build-mobile-with-libmpv.sh :shared:allTests :shared:koverVerify :androidApp:testDebugUnitTest :androidApp:lintRelease :androidApp:assembleDebug :androidApp:compileDebugAndroidTestKotlin
```

Build a debug APK only:

```bash
../scripts/build-mobile-with-libmpv.sh :androidApp:assembleDebug
```

Build a release APK:

```bash
../scripts/build-mobile-with-libmpv.sh :androidApp:assembleRelease
```

Run instrumented Android tests on an attached device or emulator:

```bash
./gradlew :androidApp:connectedDebugAndroidTest
```

Build the shared metadata classes without packaging an APK:

```bash
./gradlew :shared:metadataCommonMainClasses
```

Build the deferred iOS simulator framework on macOS:

```bash
./gradlew :shared:linkDebugFrameworkIosSimulatorArm64 -Puiptv.enableIosTargets=true
```

## APK Outputs

The Android APK output is written under:

- Debug APK: `androidApp/build/outputs/apk/debug/androidApp-debug.apk`
- Release APK: `androidApp/build/outputs/apk/release/androidApp-release.apk`

The current Gradle configuration does not enable ABI splits, so `assembleDebug` and `assembleRelease` produce one universal APK. That APK includes all native libraries provided by dependencies, including `armeabi-v7a`, `arm64-v8a`, `x86`, and `x86_64`, and is the safest artifact for phones, tablets, and emulators.

For local testing, debug builds use test ads. Signed release builds use production ads by default. Pass `-Puiptv.useTestAds=true` when testing a signed build. See [release verification](RELEASE.md).

## CI Build

`.github/workflows/mobile.yml` builds the debug APK on pushes and pull requests and uploads it as a workflow artifact named `uiptv-mobile-debug-apk`. The main build workflow runs shared mobile tests and coverage and builds the signed Android release artifact.

The supported combined release process starts with the repository-root `release.sh` script. It updates desktop and Android version values and pushes the `vX.Y.Z` tag. The main build workflow then publishes the desktop packages and universal Android APK together.

## User And Release Docs

- [USER_GUIDE.md](USER_GUIDE.md): independent setup, desktop pairing and one-way sync, cache refresh, browsing, playback, backups, and troubleshooting.
- [RELEASE.md](RELEASE.md): verification commands, manual smoke test, signing variables, and artifact paths.

Release signing is driven by environment variables so keystores and passwords stay outside the repository:

```bash
export UIPTV_ANDROID_KEYSTORE=/absolute/path/uiptv-release.jks
export UIPTV_ANDROID_KEYSTORE_PASSWORD=...
export UIPTV_ANDROID_KEY_ALIAS=...
export UIPTV_ANDROID_KEY_PASSWORD=...
../scripts/build-mobile-with-libmpv.sh :androidApp:assembleRelease
```

Without those variables, local release builds use debug signing. Public GitHub releases require the persistent keystore secrets documented in [RELEASE.md](RELEASE.md); the release workflow fails if they are missing so it cannot publish an APK signed with a temporary CI debug key.
