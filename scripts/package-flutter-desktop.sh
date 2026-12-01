#!/usr/bin/env bash
set -euo pipefail

platform=${1:?Usage: package-flutter-desktop.sh macos|windows|linux}
cd "$(dirname "$0")/.."

case "$platform" in
  macos)
    bundle="desktop_flutter/build/macos/Build/Products/Release/UIPTV.app"
    app_name="UIPTV.app"
    test -x "$bundle/Contents/MacOS/UIPTV"
    ;;
  windows)
    bundle="desktop_flutter/build/windows/x64/runner/Release/."
    binary="desktop_flutter.exe"
    app_name="UIPTV"
    ;;
  linux)
    bundle="desktop_flutter/build/linux/x64/release/bundle/."
    binary="desktop_flutter"
    app_name="UIPTV"
    ;;
  *)
    echo "Unsupported Flutter target: $platform" >&2
    exit 2
    ;;
esac

version=$(awk '$1 == "version:" { print $2; exit }' desktop_flutter/pubspec.yaml)
version=${version%%+*}
test -n "$version"

destination="target/flutter-desktop"
mkdir -p "$destination"
staging=$(mktemp -d "$PWD/$destination/staging.XXXXXX")
trap 'rm -rf "$staging"' EXIT

app="$staging/$app_name"
archive="UIPTV-flutter-$platform.zip"
case "$platform" in
  macos)
    # Keep the native Flutter app bundle intact, including its framework signatures.
    ditto "$bundle" "$app"
    ditto -c -k --sequesterRsrc --keepParent "$app" "$staging/$archive"
    ;;
  windows)
    mkdir -p "$app"
    cp -R "$bundle" "$app/"
    test -f "$app/$binary"
    image_path=$(cygpath -w "$app")
    archive_path=$(cygpath -w "$staging/$archive")
    pwsh -NoProfile -Command "Compress-Archive -LiteralPath '$image_path' -DestinationPath '$archive_path'"
    ;;
  linux)
    mkdir -p "$app"
    cp -R "$bundle" "$app/"
    test -f "$app/$binary"
    (cd "$staging" && zip -qyr "$archive" "$app_name")
    ;;
esac

mv -f "$staging/$archive" "$destination/$archive"
