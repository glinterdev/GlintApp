#!/bin/sh
# Builds Glint for Apple silicon at the version you give, checks that the built
# app really reports that version, and packages it as a disk image.
#
#   sh scripts/make-release.sh 1.0.1
#
# The output is build/release/Glint-<version>-arm64.dmg. It holds Glint.app and
# an Applications shortcut, so people drag it across like any Mac app. Attach
# that file to a GitHub release tagged v<version>; the in-app updater looks for
# a .dmg on the latest release.
set -eu

VERSION="${1:-}"
if [ -z "$VERSION" ]; then
    echo "usage: sh scripts/make-release.sh <version>   (for example 1.0.1)" >&2
    exit 1
fi

case "$VERSION" in
    *[!0-9.]*|.*|*.|*..*)
        echo "The version must be dotted numbers only, for example 1.0.1." >&2
        exit 1 ;;
esac

cd "$(dirname "$0")/.."

DERIVED="build/DerivedData"
APP="$DERIVED/Build/Products/Release/Glint.app"
RELEASE="build/release"
DMG="$RELEASE/Glint-$VERSION-arm64.dmg"
STAGE="build/dmg-stage"

# Apple silicon only: the app is built for arm64 and nothing else.
# OTHER_SWIFT_FLAGS=-disable-sandbox lets the SwiftUI macros run when the build
# is started from inside a sandbox. It changes nothing in the app itself.
xcodebuild -scheme Glint -configuration Release -destination 'generic/platform=macOS' \
    -derivedDataPath "$DERIVED" \
    ARCHS=arm64 ONLY_ACTIVE_ARCH=YES \
    MARKETING_VERSION="$VERSION" \
    OTHER_SWIFT_FLAGS="-disable-sandbox" \
    build

BUILT=$(plutil -extract CFBundleShortVersionString raw -o - "$APP/Contents/Info.plist")
if [ "$BUILT" != "$VERSION" ]; then
    echo "The app was built as version $BUILT, not $VERSION." >&2
    exit 1
fi

ARCH=$(lipo -archs "$APP/Contents/MacOS/Glint")
if [ "$ARCH" != "arm64" ]; then
    echo "The app contains '$ARCH', but this release must be arm64 only." >&2
    exit 1
fi

# Stage the disk image contents: the app and a link to /Applications.
rm -rf "$STAGE"
mkdir -p "$STAGE" "$RELEASE"
cp -R "$APP" "$STAGE/Glint.app"
ln -s /Applications "$STAGE/Applications"

rm -f "$DMG"
hdiutil create -volname "Glint $VERSION" \
    -srcfolder "$STAGE" \
    -ov -format UDZO \
    "$DMG"

rm -rf "$STAGE"

echo "Wrote $DMG"
echo "Next: on GitHub, create a release tagged v$VERSION (not a draft) and attach that .dmg."
