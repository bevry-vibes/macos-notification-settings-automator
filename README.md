# macOS Notification Settings

Set every app on your Mac to quiet, Notification-Centre-only notifications.

The tool sets this target for every app in the Notifications list:

- Allow notifications: on.
- Desktop: off.
- Notification Centre: on.
- Lock Screen: off.
- Alert Style: Persistent when the app allows it.
- Badge application icon: off.
- Play sound for notification: off.
- Show previews: Default.
- Notification grouping: Automatic.
- Summarise notifications: on.
- Time Sensitive and Critical alerts: on when the app supports them.

**Status:** tested on macOS 27.2.1 (build 26B131). The full app list was verified with no remaining changes.

## quick start

1. Build and install the helper.

   ```sh
   scripts/build-helper.sh
   scripts/install-helper.sh
   ```

2. Enable Accessibility for `Notification Settings Helper` in System Settings > Privacy & Security > Accessibility. Relaunch the helper after the grant.

3. Apply the target state.

   ```sh
   python3 scripts/configure-notifications.py --apply --yes
   ```

4. Verify the result.

   ```sh
   python3 scripts/configure-notifications.py --verify
   ```

5. Run the UI pass when you want the authoritative visible-list check.

   ```sh
   python3 scripts/ui-apply.py
   ```

   The UI pass opens every app row. It takes about ten minutes. It plays a cue before it starts and two beeps when it finishes. It keeps the Mac awake and stops if the screen locks.

`--apply` needs no Accessibility grant. The helper and the UI pass need Accessibility.

## run modes

Use the wrapper for repeat runs:

```sh
python3 scripts/run.py --mode complete
python3 scripts/run.py --mode new
python3 scripts/run.py --mode divergent
```

| mode | what it does |
| --- | --- |
| `complete` | apply to every app, run the UI pass, and record the baseline |
| `new` | find apps that are not in the baseline, apply only those, and run the UI pass for the new rows |
| `divergent` | scan both preference stores for visible apps that differ from the target, apply only those, and run the UI pass for the matching rows |

The divergent scan is quick. It reads the preference stores, not the `usernoted` SQLite database. That database does not contain these settings.

The divergent scan focuses on visible, fixable apps. Add `--all-stores` to `configure-notifications.py --divergent` to include system agents and capability-limited apps.

Add `--dry-run` to print the commands. Add `--quiet` to skip the start and finish cues for an unattended run.

The baseline is stored at `~/Library/Application Support/Notification Settings Helper/state.json`.

## reading the Settings list

The subtitle in the Notifications list is not the Allow notifications toggle. It lists Desktop, Lock Screen, Time Sensitive, and Critical. It does not list Notification Centre.

- "Off" means Desktop and Lock Screen are off. This is the expected label for an app that is only in Notification Centre.
- "Desktop" or "Lock Screen" means that presence is on.
- "Time Sensitive" and "Critical" are capability tags.
- Open the app page to see Allow notifications and Notification Centre.

The list is live. Toggling Desktop on Notes changes its row from "Notes, Off" to "Notes, Desktop". Toggling it off restores "Notes, Off".

## commands

| command | what it does |
| --- | --- |
| `python3 scripts/configure-notifications.py --report` | print the live state |
| `python3 scripts/configure-notifications.py --apply --yes` | back up, write both stores, and restart the daemon |
| `python3 scripts/configure-notifications.py --verify` | check the known settings; report system-managed and capability-limited entries as warnings |
| `python3 scripts/configure-notifications.py --verify --strict` | fail on any store difference |
| `python3 scripts/configure-notifications.py --backup` | copy both stores to the backup folder |
| `python3 scripts/configure-notifications.py --restore "<backup directory>"` | restore a backup |
| `python3 scripts/configure-notifications.py --report --json` | print a machine-readable report |

Add `--app BUNDLE` to limit a command to one app. Repeat it for more apps. Add `--include-hidden` to include `_SYSTEM_CENTER_` entries.

The UI pass supports `--only NAME`, `--from NAME`, `--skip NAMES`, and `--dry-run`. Use `--from` to resume at a named app and `--skip` to omit apps that are already done.

## how it works

The project has two parts.

1. **Notification Settings Helper** is a native Swift app. It has a scoped Accessibility grant. It exposes a file-based command interface under `/tmp`. It does not open a network listener.

2. **`scripts/configure-notifications.py`** writes the legacy boot store and the live `usernoted` cache, restarts `usernoted`, and verifies the known settings. The legacy store is read at startup. The group store is the daemon cache.

`scripts/ui-apply.py` uses the helper to open every app in the Settings list and set the same controls a person would use. It is the authoritative pass for the visible list.

The helper is signed with a stable identity. A stable signature keeps the Accessibility grant valid across rebuilds.

## permissions and safety

- Grant Accessibility only to `Notification Settings Helper`. Do not grant it to a terminal, Ghostty, or OpenCode.
- Before UI automation, play the three-beat cue and announce the action with a voice. Finish with two beeps.
- Do not run UI automation while the user is using the machine.
- Backups are stored under `~/Library/Application Support/Notification Settings Helper/backups`.

The [say-voice](https://github.com/bevry-vibes/say-voice) tool speaks the action with an installed Siri voice.

## known limits

- Some apps expose only Temporary alerts. macOS disables the Alert Style control for them. Google Chrome is one example. The tool cannot make those apps persistent.
- A few system notification agents keep Desktop on in the live cache after a restart. The tool reports them. They are not user-facing app settings.
- An app that never requested notification authorization may show Allow notifications on, but macOS may not deliver notifications until the app requests permission.
- The `flags` encoding can differ for some apps. The verifier compares the known feature bits and ignores unknown bits.

## development

- Build with `scripts/build-helper.sh`. Install with `scripts/install-helper.sh`.
- The build uses SwiftPM and the shared `macos-tcc` package. It uses `BEVRY_SIGN_IDENTITY` when set, then the shared `Bevry Self-Signing` identity created by `../macos-tcc/scripts/make-signing-identity.sh`, then ad-hoc signing with a warning.
- Read [DESIGN.md](DESIGN.md) for the architecture, verified flag bits, and decision register. Read [docs/preferences.md](docs/preferences.md) for the preference reference.
- Read [apps/NotificationSettingsHelper/README.md](apps/NotificationSettingsHelper/README.md) for the helper protocol.
- CI runs Python compilation, shell syntax checks, and a Swift build on macOS.

<!-- LICENSE/ -->

## License

Unless stated otherwise all works are:

- Copyright &copy; [Benjamin Lupton](https://balupton.com)

and licensed under:

- [Reciprocal Public License 1.5](http://spdx.org/licenses/RPL-1.5.html)

<!-- /LICENSE -->
