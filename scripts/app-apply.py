#!/usr/bin/env python3
"""Run a notification settings mode from the helper window using readable preferences."""

import argparse
import json
import os
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CONFIG = os.path.join(ROOT, "scripts", "configure-notifications.py")
UI = os.path.join(ROOT, "scripts", "ui-apply.py")
PY = sys.executable


def main():
	parser = argparse.ArgumentParser()
	parser.add_argument("--mode", choices=["complete", "new", "divergent"], required=True)
	args = parser.parse_args()
	cmd = [PY, UI, "--mode", args.mode]
	names_file = None
	try:
		if args.mode in ("new", "divergent"):
			flag = "--new" if args.mode == "new" else "--divergent"
			try:
				out = subprocess.check_output([PY, CONFIG, flag, "--json"], text=True)
				apps = json.loads(out).get("apps", [])
			except Exception:
				apps = []
			if not apps:
				return 0
			if args.mode == "divergent":
				names = sorted({app.get("name") for app in apps if app.get("name")})
				if names:
					fd, names_file = tempfile.mkstemp(prefix="notification-settings-", suffix=".txt")
					with os.fdopen(fd, "w", encoding="utf-8") as handle:
						handle.write("\n".join(names) + "\n")
					cmd += ["--names-file", names_file]
		return subprocess.call(cmd)
	finally:
		if names_file:
			try:
				os.remove(names_file)
			except OSError:
				pass


if __name__ == "__main__":
	sys.exit(main())
