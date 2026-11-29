#!/usr/bin/env bash
set -euo pipefail

platform=${1:?Usage: package-flutter-desktop.sh macos|windows|linux}
cd "$(dirname "$0")/.."

case "$platform" in
  macos)
    bundle="desktop_flutter/build/macos/Build/Products/Release/UIPTV.app"
    binary="../Resources/UIPTV.app/Contents/MacOS/UIPTV"
    image="UIPTV Flutter.app"
    test -x "$bundle/Contents/MacOS/UIPTV"
    ;;
  windows)
    bundle="desktop_flutter/build/windows/x64/runner/Release/."
    binary="flutter/desktop_flutter.exe"
    image="UIPTV Flutter"
    ;;
  linux)
    bundle="desktop_flutter/build/linux/x64/release/bundle/."
    binary="flutter/desktop_flutter"
    image="UIPTV Flutter"
    ;;
  *)
    echo "Unsupported Flutter target: $platform" >&2
    exit 2
    ;;
esac

version=$(awk -F '[<>]' '/^    <version>/ { print $3; exit }' pom.xml)
test -n "$version"

destination="target/flutter-desktop"
mkdir -p "$destination"
staging=$(mktemp -d "$PWD/$destination/staging.XXXXXX")
trap 'rm -rf "$staging"' EXIT

input="$staging/input"
package_destination="$staging/image"
mkdir -p "$input" "$package_destination"
cp javafx-app/target/jpackage-app/UIPTV.jar "$input/"
if [[ -d javafx-app/target/jpackage-app/web ]]; then
  cp -R javafx-app/target/jpackage-app/web "$input/"
fi

if [[ "$platform" != macos ]]; then
  mkdir -p "$input/flutter"
  cp -R "$bundle" "$input/flutter/"
  test -f "$input/$binary"
fi

if [[ "$platform" == windows ]]; then
  # jpackage is a Windows executable. Preserve its literal app-directory macro.
  export MSYS2_ARG_CONV_EXCL='*'
  input=$(cygpath -w "$input")
  package_destination=$(cygpath -w "$package_destination")
fi

jpackage --type app-image --name 'UIPTV Flutter' --app-version "$version" \
  --input "$input" --dest "$package_destination" \
  --main-jar UIPTV.jar --main-class com.uiptv.Main \
  --add-modules java.se,jdk.httpserver,jdk.crypto.ec,jdk.unsupported,jdk.zipfs \
  --java-options "-Duiptv.flutter.executable=\$APPDIR/$binary" \
  --java-options '-Duser.dir=$APPDIR'

archive="UIPTV-flutter-$platform.zip"
case "$platform" in
  macos)
    # Preserve the Flutter framework bundles and their existing signatures.
    # jpackage's scanner would otherwise try to sign their nested executables.
    app="$staging/image/$image"
    ditto "$bundle" "$app/Contents/Resources/UIPTV.app"
    codesign --force --sign - "$app"
    codesign --verify --deep "$app"
    ditto -c -k --sequesterRsrc --keepParent "$app" "$staging/$archive"
    ;;
  windows)
    image_path=$(cygpath -w "$staging/image/$image")
    archive_path=$(cygpath -w "$staging/$archive")
    pwsh -NoProfile -Command "Compress-Archive -LiteralPath '$image_path' -DestinationPath '$archive_path'"
    ;;
  linux) (cd "$staging/image" && zip -qyr "../$archive" "$image") ;;
esac

mv -f "$staging/$archive" "$destination/$archive"
