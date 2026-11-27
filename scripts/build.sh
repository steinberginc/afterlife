#!/bin/bash
# Builds Afterlife.app into ./build.
#   scripts/build.sh            build only
#   scripts/build.sh --install  build, copy to ~/Applications and (re)launch
#
# Signing: uses $AFTERLIFE_SIGN_IDENTITY if set, else a keychain identity named
# "Afterlife Local Code Signing" (see scripts/create-signing-cert.sh), else ad-hoc.
# With a stable identity macOS keeps the app's privacy permissions across rebuilds;
# with ad-hoc signing you must re-allow Input Monitoring and Accessibility after each build.
set -euo pipefail
cd "$(dirname "$0")/.."

NAME="Afterlife"
VERSION="$(cat VERSION)"
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
APP="build/$NAME.app"

swift build -c release --arch arm64
BIN_DIR="$(swift build -c release --arch arm64 --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/$NAME" "$APP/Contents/MacOS/$NAME"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD_NUMBER/" Resources/Info.plist > "$APP/Contents/Info.plist"

IDENTITY="${AFTERLIFE_SIGN_IDENTITY:-}"
if [ -z "$IDENTITY" ]; then
  IDENTITY="$(security find-identity -p codesigning 2>/dev/null | awk '/"Afterlife Local Code Signing"/ {print $2; exit}')"
fi
if [ -z "$IDENTITY" ]; then
  IDENTITY="-"
  echo "note: signing ad-hoc; permissions must be re-granted after each build"
fi
codesign --force --sign "$IDENTITY" "$APP"
codesign --verify --strict "$APP"
echo "Built $APP ($VERSION, build $BUILD_NUMBER)"

if [ "${1:-}" = "--install" ]; then
  # Wait for the running copy to exit; otherwise the new one sees it and quits (single-instance check).
  pkill -x "$NAME" 2>/dev/null || true
  for _ in $(seq 1 50); do pgrep -x "$NAME" >/dev/null || break; sleep 0.1; done
  mkdir -p ~/Applications
  rm -rf ~/Applications/"$NAME.app"
  cp -R "$APP" ~/Applications/
  open ~/Applications/"$NAME.app"
  echo "Installed and launched ~/Applications/$NAME.app"
fi
