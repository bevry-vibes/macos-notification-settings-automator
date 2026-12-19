#!/bin/bash
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
APP_NAME="macOS Notification Settings Automator"
LEGACY="$HOME/Applications/Notification Settings Helper.app"
SOURCE="$ROOT/build/$APP_NAME.app"
DEST="$HOME/Applications/$APP_NAME.app"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

"$ROOT/scripts/build-helper.sh"
mkdir -p "$HOME/Applications"
rm -rf "$DEST" "$LEGACY"
cp -R "$SOURCE" "$DEST"
"$LSREGISTER" -f "$DEST"

# Record where the local scripts and the Python that runs them live, so the
# status window can start the UI pass and report its progress.
CONFIG_DIR="$HOME/Library/Application Support/macOS Notification Settings Automator"
mkdir -p "$CONFIG_DIR"
PYTHON="${AUTOMATOR_PYTHON:-}"
if [ -z "$PYTHON" ]; then
	for candidate in /opt/homebrew/opt/python@3.15/bin/python3.15 /opt/homebrew/bin/python3 /usr/local/bin/python3; do
		if [ -x "$candidate" ]; then PYTHON="$candidate"; break; fi
	done
fi
if [ -z "$PYTHON" ]; then PYTHON="$(command -v python3)"; fi
export AUTOMATOR_CONFIG_DIR="$CONFIG_DIR" AUTOMATOR_ROOT="$ROOT" AUTOMATOR_PYTHON="$PYTHON"
python3 - <<'PYCONFIG'
import json, os
path = os.path.join(os.environ["AUTOMATOR_CONFIG_DIR"], "config.json")
data = {
	"repo_root": os.environ["AUTOMATOR_ROOT"],
	"python": os.environ["AUTOMATOR_PYTHON"],
	"path": os.environ.get("PATH", ""),
}
with open(path, "w", encoding="utf-8") as handle:
	json.dump(data, handle, indent=2)
	handle.write(chr(10))
PYCONFIG

open "$DEST"

cat <<'TEXT'
Installed the helper at ~/Applications/macOS Notification Settings Automator.app.

Opening the macOS Notification Settings Automator status window now.

The window shows permission steps, notification settings progress, and a
"What to apply" choice: All apps, New apps, or Apps with different settings.
Approving while the window is open starts applying All apps automatically;
once approved, click Apply changes to run or re-run any choice.

On macOS 27.3 or later:
System Settings > Privacy & Security > System & App Protection Override
Click +, choose Recently Requested > macOS Notification Settings Automator.
Preference-store tools (--apply, --verify) need no grant at all.
For the UI pass, choose Override System Protections for this helper only; the Notifications
pane is a separate extension that Choose Apps cannot select.
Never grant Terminal or Ghostty.

On earlier macOS, enable the helper in Privacy & Security > Accessibility instead.
TEXT
