#!/bin/bash
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
APP_NAME="macOS Notification Settings Automator"
APP="$ROOT/build/$APP_NAME.app"
PRODUCT="NotificationSettingsHelper"
ICON="$ROOT/apps/NotificationSettingsHelper/AppIcon.icns"

find_identity() {
	# Created by ../macos-tcc/scripts/make-signing-identity.sh. The verbose
	# find-identity list omits untrusted self-signed certs, so probe by name.
	if [ -n "${BEVRY_SIGN_IDENTITY:-}" ]; then
		printf '%s\n' "$BEVRY_SIGN_IDENTITY"
		return
	fi
	if security find-certificate -c 'Bevry Self-Signing' -p >/dev/null 2>&1; then
		printf '%s\n' 'Bevry Self-Signing'
		return
	fi
	printf '%s\n' "-"
}

IDENTITY=$(find_identity)

swift build --package-path "$ROOT" -c release --product "$PRODUCT"
BIN_DIR=$(swift build --package-path "$ROOT" -c release --show-bin-path)

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/$PRODUCT" "$APP/Contents/MacOS/$PRODUCT"
cp "$ROOT/apps/NotificationSettingsHelper/Info.plist" "$APP/Contents/Info.plist"
cp "$ICON" "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign "$IDENTITY" "$APP"

printf 'built %s\n' "$APP"
printf 'signed with %s\n' "$IDENTITY"
