#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

APP_NAME="HyperSwitcher"
APP_BUNDLE="$ROOT_DIR/dist/${APP_NAME}.app"
ICON_PATH="$ROOT_DIR/Resources/AppIcon.icns"
DMG_PATH="$ROOT_DIR/dist/${APP_NAME}.dmg"

BUILD_ARGS=()
for arg in "$@"; do
  case "$arg" in
    --regen-icon)
      BUILD_ARGS+=("$arg")
      ;;
    *)
      echo "Unknown option: $arg" >&2
      exit 1
      ;;
  esac
done

echo "[1/5] Building ${APP_NAME}.app..."
if [[ ${#BUILD_ARGS[@]} -gt 0 ]]; then
  "$ROOT_DIR/scripts/build_app.sh" "${BUILD_ARGS[@]}"
else
  "$ROOT_DIR/scripts/build_app.sh"
fi

if [[ ! -d "$APP_BUNDLE" ]]; then
  echo "Error: app bundle not found at $APP_BUNDLE" >&2
  exit 1
fi

VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP_BUNDLE/Contents/Info.plist")"
ARCHS="$(lipo -archs "$APP_BUNDLE/Contents/MacOS/$APP_NAME")"
if [[ "$ARCHS" == *"arm64"* && "$ARCHS" == *"x86_64"* ]]; then
  ARCH_LABEL="universal"
elif [[ "$ARCHS" == *"arm64"* ]]; then
  ARCH_LABEL="arm64"
else
  ARCH_LABEL="x86_64"
fi

RELEASE_DMG_NAME="${APP_NAME}-v${VERSION}-macOS-${ARCH_LABEL}.dmg"
RELEASE_DMG_PATH="$ROOT_DIR/dist/${RELEASE_DMG_NAME}"

STAGING_DIR="$(mktemp -d "${TMPDIR:-/tmp}/${APP_NAME}-dmg-XXXXXX")"
cleanup() {
  rm -rf "$STAGING_DIR"
}
trap cleanup EXIT

echo "[2/5] Preparing DMG staging folder..."
ditto "$APP_BUNDLE" "$STAGING_DIR/${APP_NAME}.app"
ln -s /Applications "$STAGING_DIR/Applications"

if [[ -f "$ICON_PATH" ]]; then
  cp "$ICON_PATH" "$STAGING_DIR/.VolumeIcon.icns"
  if [[ -x /usr/bin/SetFile ]]; then
    /usr/bin/SetFile -a C "$STAGING_DIR" || true
  fi
fi

echo "[3/5] Creating compressed DMG at $DMG_PATH..."
mkdir -p "$ROOT_DIR/dist"
rm -f "$DMG_PATH" "$ROOT_DIR/dist/${APP_NAME}-v"*.dmg "$ROOT_DIR/dist/SHA256SUMS.txt"
hdiutil create \
  -volname "$APP_NAME" \
  -srcfolder "$STAGING_DIR" \
  -ov \
  -format UDZO \
  -imagekey zlib-level=9 \
  "$DMG_PATH"

echo "[4/5] Verifying DMG and generating versioned release artifact..."
hdiutil verify "$DMG_PATH"
cp "$DMG_PATH" "$RELEASE_DMG_PATH"
hdiutil verify "$RELEASE_DMG_PATH"

echo "[5/5] Writing SHA256SUMS.txt..."
(
  cd "$ROOT_DIR/dist"
  shasum -a 256 "$RELEASE_DMG_NAME" > SHA256SUMS.txt
)

echo "Done:"
echo "  - $DMG_PATH"
echo "  - $RELEASE_DMG_PATH"
echo "  - $ROOT_DIR/dist/SHA256SUMS.txt"
