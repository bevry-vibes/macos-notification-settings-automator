#!/bin/bash
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
MACOS_TCC_DIR=${MACOS_TCC_DIR:-$ROOT/../macos-tcc}
[ -x "$MACOS_TCC_DIR/scripts/build-helper-app.sh" ] || {
	echo "missing macos-tcc at $MACOS_TCC_DIR; set MACOS_TCC_DIR" >&2
	exit 1
}
PRODUCT=NotificationSettingsHelper

swift build --package-path "$ROOT" -c release --product "$PRODUCT"
BIN_DIR=$(swift build --package-path "$ROOT" -c release --show-bin-path)

"$MACOS_TCC_DIR/scripts/build-helper-app.sh" \
	"$BIN_DIR/$PRODUCT" \
	com.bevry.notification-settings-automator \
	"macOS Notification Settings Automator" \
	"$ROOT/apps/NotificationSettingsHelper/AppIcon.icns" \
	1.0.0 \
	"$ROOT/build"
