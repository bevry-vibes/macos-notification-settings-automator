#!/usr/bin/env python3
"""Report, apply, verify, and restore macOS notification preferences."""

import argparse
import datetime
import hashlib
import json
import os
import plistlib
import shutil
import subprocess
import sys
import time

LIVE = os.path.expanduser(
	"~/Library/Group Containers/group.com.apple.usernoted/Library/Preferences/group.com.apple.usernoted.plist"
)
LEGACY = os.path.expanduser("~/Library/Preferences/com.apple.ncprefs.plist")
BACKUP_ROOT = os.path.expanduser(
	"~/Library/Application Support/macOS Notification Settings Automator/backups"
)

STATE_PATH = os.path.expanduser(
	"~/Library/Application Support/macOS Notification Settings Automator/state.json"
)

CAPABILITY_LIMITED = {"com.apple.shortcuts", "com.google.Chrome", "com.apple.iChat"}

BITS = {
	"hide_from_notification_centre": 0,
	"badge": 1,
	"sound": 2,
	"temporary": 3,
	"desktop": 4,
	"hide_from_lock_screen": 12,
	"allow": 25,
	"critical": 26,
	"time_sensitive": 29,
	"summarise_off": 34,
}

TARGET_SET = (1 << BITS["allow"]) | (1 << BITS["hide_from_lock_screen"])
TARGET_CLEAR = (
	(1 << BITS["hide_from_notification_centre"])
	| (1 << BITS["badge"])
	| (1 << BITS["sound"])
	| (1 << BITS["temporary"])
	| (1 << BITS["desktop"])
	| (1 << BITS["summarise_off"])
)

FEATURE_MASK = TARGET_SET | TARGET_CLEAR | (1 << BITS["critical"]) | (1 << BITS["time_sensitive"])

STORES = (("live", LIVE), ("legacy", LEGACY))


def load(path):
	with open(path, "rb") as handle:
		return plistlib.load(handle)


def load_readable(path):
	try:
		return load(path)
	except (PermissionError, OSError):
		return None


def write_store(path, data):
	temporary = path + ".tmp"
	with open(temporary, "wb") as handle:
		plistlib.dump(data, handle, fmt=plistlib.FMT_BINARY)
	os.chmod(temporary, 0o600)
	os.replace(temporary, path)


def select_apps(apps, filters, include_hidden):
	for app in apps:
		bundle = app.get("bundle-id")
		if not bundle:
			continue
		if not include_hidden and bundle.startswith("_SYSTEM_CENTER_"):
			continue
		if filters and bundle not in filters:
			continue
		yield app


def app_name(app):
	path = app.get("path") or ""
	base = os.path.basename(path.rstrip("/"))
	if base.endswith(".app"):
		base = base[:-4]
	elif not base or base.endswith(".bundle"):
		base = (app.get("bundle-id") or "").split(".")[-1]
	return base


def load_state():
	if os.path.exists(STATE_PATH):
		try:
			with open(STATE_PATH, "r", encoding="utf-8") as handle:
				return json.load(handle)
		except Exception:
			pass
	return {"version": 1, "bundles": [], "row_names": [], "complete_at": None}


def save_state(state):
	os.makedirs(os.path.dirname(STATE_PATH), exist_ok=True)
	with open(STATE_PATH, "w", encoding="utf-8") as handle:
		json.dump(state, handle, indent=2)
		handle.write("\n")


def current_apps(include_hidden):
	result = {}
	for label, path in STORES:
		if not os.path.exists(path):
			continue
		data = load_readable(path)
		if data is None:
			continue
		for app in data.get("apps", []):
			bundle = app.get("bundle-id")
			if not bundle:
				continue
			if not include_hidden and bundle.startswith("_SYSTEM_CENTER_"):
				continue
			entry = result.setdefault(
				bundle,
				{"bundle": bundle, "name": app_name(app), "path": app.get("path"), "stores": []},
			)
			if label not in entry["stores"]:
				entry["stores"].append(label)
	return sorted(result.values(), key=lambda item: item["bundle"])


def divergent_apps(filters, include_hidden, visible_only=True):
	known_names = set(load_state().get("row_names", []))
	result = []
	for label, path in STORES:
		if not os.path.exists(path):
			continue
		data = load_readable(path)
		if data is None:
			continue
		for app in select_apps(data.get("apps", []), filters, include_hidden):
			bundle = app.get("bundle-id")
			if visible_only:
				if bundle in CAPABILITY_LIMITED:
					continue
				if known_names and app_name(app) not in known_names:
					continue
			old = app.get("flags", 0)
			new = target_flags(app)
			if (
				(old & FEATURE_MASK) != (new & FEATURE_MASK)
				or app.get("content_visibility") != 0
				or app.get("grouping") != 0
			):
				result.append(
					{
						"store": label,
						"bundle": app.get("bundle-id"),
						"name": app_name(app),
						"path": app.get("path"),
						"flags": old,
						"target": new,
						"content_visibility": app.get("content_visibility"),
						"grouping": app.get("grouping"),
					}
				)
	return result


def new_apps(include_hidden, filters=None):
	known = set(load_state().get("bundles", []))
	rows = [app for app in current_apps(include_hidden) if app["bundle"] not in known]
	if filters:
		wanted = set(filters)
		rows = [app for app in rows if app["bundle"] in wanted]
	return rows


def record_baseline(include_hidden):
	state = load_state()
	apps = current_apps(include_hidden)
	state["version"] = 1
	state["bundles"] = sorted({app["bundle"] for app in apps})
	state["names"] = sorted({app["name"] for app in apps if app.get("name")})
	state["complete_at"] = datetime.datetime.now(datetime.timezone.utc).isoformat()
	save_state(state)
	print(f"baseline: {len(state['bundles'])} apps")
	return 0


def print_list(rows, as_json):
	if as_json:
		print(json.dumps({"apps": rows}, indent=2))
		return
	for row in rows:
		if "store" in row:
			print(f"{row['store']}\t{row['bundle']}\t{row['name']}\t{hex(row['flags'])}\t->\t{hex(row['target'])}")
		else:
			print(f"{row['bundle']}\t{row['name']}\t{','.join(row['stores'])}")



def target_flags(app):
	flags = app.get("flags", 0)
	flags |= TARGET_SET
	flags &= ~TARGET_CLEAR
	auth = app.get("auth") or 0
	if auth & (1 << 8):
		flags |= 1 << BITS["time_sensitive"]
	if auth & (1 << 4):
		flags |= 1 << BITS["critical"]
	return flags


def changes(data, filters, include_hidden):
	result = []
	for app in select_apps(data.get("apps", []), filters, include_hidden):
		old = app.get("flags", 0)
		new = target_flags(app)
		if (
			(old & FEATURE_MASK) != (new & FEATURE_MASK)
			or app.get("content_visibility") != 0
			or app.get("grouping") != 0
		):
			result.append((app, new))
	return result


def apply_data(data, items):
	for app, new in items:
		app["flags"] = new
		app["content_visibility"] = 0
		app["grouping"] = 0


def decode(flags):
	return {
		"notification_centre": not bool(flags & (1 << BITS["hide_from_notification_centre"])),
		"desktop": bool(flags & (1 << BITS["desktop"])),
		"lock_screen": not bool(flags & (1 << BITS["hide_from_lock_screen"])),
		"badge": bool(flags & (1 << BITS["badge"])),
		"sound": bool(flags & (1 << BITS["sound"])),
		"critical": bool(flags & (1 << BITS["critical"])),
		"time_sensitive": bool(flags & (1 << BITS["time_sensitive"])),
		"summarise": not bool(flags & (1 << BITS["summarise_off"])),
		"allow": bool(flags & (1 << BITS["allow"])),
		"style": "Temporary" if flags & (1 << BITS["temporary"]) else "Persistent",
	}


def yes_no(value):
	return "yes" if value else "no"


def report(path, as_json, filters, include_hidden):
	if not os.path.exists(path):
		print(f"missing store: {path}", file=sys.stderr)
		return 1
	data = load(path)
	rows = []
	for app in select_apps(data.get("apps", []), filters, include_hidden):
		flags = app.get("flags", 0)
		rows.append(
			{
				"bundle": app.get("bundle-id"),
				"flags": flags,
				"auth": app.get("auth"),
				"content_visibility": app.get("content_visibility"),
				"grouping": app.get("grouping"),
				**decode(flags),
			}
		)
	if as_json:
		print(json.dumps({"path": path, "apps": rows}, indent=2))
		return 0
	header = (
		"bundle",
		"flags",
		"auth",
		"previews",
		"group",
		"allow",
		"nc",
		"desk",
		"lock",
		"style",
		"badge",
		"sound",
		"ts",
		"crit",
		"summ",
	)
	print("\t".join(header))
	for row in rows:
		print(
			"\t".join(
				[
					row["bundle"],
					hex(row["flags"]),
					str(row["auth"]),
					str(row["content_visibility"]),
					str(row["grouping"]),
					yes_no(row["allow"]),
					yes_no(row["notification_centre"]),
					yes_no(row["desktop"]),
					yes_no(row["lock_screen"]),
					row["style"],
					yes_no(row["badge"]),
					yes_no(row["sound"]),
					yes_no(row["time_sensitive"]),
					yes_no(row["critical"]),
					yes_no(row["summarise"]),
				]
			)
		)
	return 0


def digest(path):
	if not os.path.exists(path):
		return None
	sha = hashlib.sha256()
	with open(path, "rb") as handle:
		for chunk in iter(lambda: handle.read(1024 * 1024), b""):
			sha.update(chunk)
	return sha.hexdigest()


def backup():
	stamp = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
	target = os.path.join(BACKUP_ROOT, stamp)
	os.makedirs(target, exist_ok=True)
	manifest = {"created": stamp, "files": []}
	for label, path in STORES:
		if os.path.exists(path):
			name = f"{label}-{os.path.basename(path)}"
			dest = os.path.join(target, name)
			shutil.copy2(path, dest)
			manifest["files"].append(
				{"label": label, "source": path, "backup": dest, "sha256": digest(path)}
			)
	with open(os.path.join(target, "manifest.json"), "w", encoding="utf-8") as handle:
		json.dump(manifest, handle, indent=2)
		handle.write("\n")
	return target


def restart_usernoted():
	subprocess.run(["killall", "System Settings"], check=False, capture_output=True)
	subprocess.run(["killall", "usernoted"], check=False, capture_output=True)
	for _ in range(30):
		time.sleep(0.1)
		if subprocess.run(["pgrep", "-x", "usernoted"], capture_output=True).returncode != 0:
			break
	time.sleep(8)


def print_summary(store_items):
	for label, items in store_items:
		for app, new in items:
			print(f"{label}\t{app.get('bundle-id')}\t{hex(app.get('flags', 0))}\t->\t{hex(new)}")
		print(f"{label}\t{len(items)} app(s)")


def apply_changes(args):
	loaded = []
	for label, path in STORES:
		if os.path.exists(path):
			data = load(path)
			loaded.append((label, path, data, changes(data, args.app, args.include_hidden)))
	store_items = [(label, items) for label, path, data, items in loaded]
	total = sum(len(items) for label, items in store_items)
	if total == 0:
		print("already in the target state")
		return 0
	print_summary(store_items)
	if not args.yes:
		print("refusing to write without --yes", file=sys.stderr)
		return 2
	backup_path = backup()
	print(f"backup: {backup_path}")
	subprocess.run(["killall", "System Settings"], check=False, capture_output=True)
	for label, path, data, items in loaded:
		if items:
			apply_data(data, items)
			write_store(path, data)
	restart_usernoted()
	print(f"applied the target state to {total} store app(s)")
	return 0


def verify_count(args):
	count = 0
	for label, path in STORES:
		if os.path.exists(path):
			count += len(changes(load(path), args.app, args.include_hidden))
	return count


def verify_changes(args):
	mismatches = 0
	found = set()
	for label, path in STORES:
		if not os.path.exists(path):
			continue
		data = load(path)
		for app in select_apps(data.get("apps", []), args.app, args.include_hidden):
			found.add(app.get("bundle-id"))
		for app, new in changes(data, args.app, args.include_hidden):
			print(
				f"mismatch\t{label}\t{app.get('bundle-id')}\t{hex(app.get('flags', 0))}\t->\t{hex(new)}",
				file=sys.stderr,
			)
			mismatches += 1
	if args.app:
		missing = sorted(set(args.app) - found)
		for bundle in missing:
			print(f"missing app: {bundle}", file=sys.stderr)
			mismatches += 1
	if mismatches:
		print(
			f"{mismatches} store mismatch(es); system-managed or capability-limited bits may differ",
			file=sys.stderr,
		)
		return 1 if args.strict else 0
	print("target state verified")
	return 0


def restore_changes(path):
	manifest_path = os.path.join(path, "manifest.json")
	if not os.path.exists(manifest_path):
		print(f"missing manifest: {manifest_path}", file=sys.stderr)
		return 1
	with open(manifest_path, "r", encoding="utf-8") as handle:
		manifest = json.load(handle)
	subprocess.run(["killall", "System Settings"], check=False, capture_output=True)
	for entry in manifest.get("files", []):
		source = entry.get("backup")
		dest = entry.get("source")
		if not source or not dest or not os.path.exists(source):
			continue
		shutil.copy2(source, dest)
		print(f"restored {dest}")
	restart_usernoted()
	return 0


def main():
	parser = argparse.ArgumentParser(description=__doc__)
	parser.add_argument("--report", action="store_true", help="print the live state")
	parser.add_argument("--json", action="store_true", help="print JSON with --report")
	parser.add_argument("--backup", action="store_true", help="copy both preference stores")
	parser.add_argument("--apply", action="store_true", help="apply the target state")
	parser.add_argument("--verify", action="store_true", help="verify the target state")
	parser.add_argument("--restore", metavar="DIR", help="restore a backup directory")
	parser.add_argument("--app", action="append", help="limit the change to a bundle identifier")
	parser.add_argument("--include-hidden", action="store_true", help="include _SYSTEM_CENTER_ entries")
	parser.add_argument("--yes", action="store_true", help="confirm a write")
	parser.add_argument("--strict", action="store_true", help="fail verification on any mismatch")
	parser.add_argument("--new", action="store_true", help="list apps not in the baseline")
	parser.add_argument("--divergent", action="store_true", help="list apps that differ from the target")
	parser.add_argument("--record-baseline", action="store_true", help="save the current app list as the baseline")
	parser.add_argument("--all-stores", action="store_true", help="include system agents and capability-limited apps")
	args = parser.parse_args()
	if args.record_baseline:
		return record_baseline(args.include_hidden)
	if args.new:
		print_list(new_apps(args.include_hidden, args.app), args.json)
		return 0
	if args.divergent:
		print_list(divergent_apps(args.app, args.include_hidden, visible_only=not args.all_stores), args.json)
		return 0
	if args.restore:
		return restore_changes(args.restore)
	if args.verify:
		return verify_changes(args)
	if args.apply:
		return apply_changes(args)
	if args.backup:
		backup()
		return 0
	return report(LIVE, args.json, args.app, args.include_hidden)


if __name__ == "__main__":
	sys.exit(main())
