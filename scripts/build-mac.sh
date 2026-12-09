#!/bin/bash
# Build the macOS app package. Flavor: beta (default) or release.
# Increment 5 layers signing/notarization/DMG on top of this script.
set -euo pipefail

FLAVOR="${1:-beta}"
if [[ "$FLAVOR" != "beta" && "$FLAVOR" != "release" ]]; then
  echo "usage: $0 [beta|release]" >&2
  exit 2
fi

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DERIVED="$REPO_ROOT/build/DerivedData-mac"
STAGE="$REPO_ROOT/build/macos/$FLAVOR"

xcodebuild build \
  -scheme SocialMediaManager \
  -project "$REPO_ROOT/SocialMediaManager.xcodeproj" \
  -configuration Release \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath "$DERIVED" \
  -quiet

APP_PATH="$(find "$DERIVED/Build/Products/Release" -maxdepth 1 -name 'SocialMediaManager.app' | head -1)"
if [[ -z "$APP_PATH" ]]; then
  echo "error: SocialMediaManager.app not found in $DERIVED/Build/Products/Release" >&2
  exit 1
fi

rm -rf "$STAGE"
mkdir -p "$STAGE"
cp -R "$APP_PATH" "$STAGE/"

ARCH_INFO="$(file "$STAGE/SocialMediaManager.app/Contents/MacOS/SocialMediaManager")"
echo "built ($FLAVOR): $STAGE/SocialMediaManager.app"
echo "arch: $ARCH_INFO"