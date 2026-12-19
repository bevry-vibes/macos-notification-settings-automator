# macOS Notification Settings Automator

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

**Status:** tested on macOS 27.3 and 27.2.1. The helper window offers All apps, New apps, and Apps with different settings, matching the CLI modes.

## quick start

1. Build and install the helper.

   ```sh
   scripts/build-helper.sh
   scripts/install-helper.sh
   ```

2. Grant System & App Protection Override to `macOS Notification Settings Automator`. Opening the installed app shows a status window with permission steps, notification settings progress, and a What to apply choice (All apps, New apps, or Apps with different settings, matching the CLI modes). Approving while the window is open starts applying All apps automatically; once approved, click Apply changes to run any choice. Closing the window leaves the helper running. On macOS 27.3 or later, open System Settings > Privacy & Security > System & App Protection Override, click +, and choose Recently Requested > macOS Notification Settings Automator (or Choose App…):
   - The preference-store tools (`--report`, `--apply`, `--verify`) need no grant at all.
   - For the UI pass, choose Override System Protections. The Notifications pane runs in a separate system extension that Choose Apps cannot select, and UI clicks need the broader grant. Grant it only to this task-specific helper, never to Terminal or Ghostty.
   On earlier macOS, enable the helper in Privacy & Security > Accessibility. Relaunch the helper after the grant.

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

`--apply` needs no System & App Protection Override grant. The UI pass needs the override grant.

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

The baseline is stored at `~/Library/Application Support/macOS Notification Settings Automator/state.json`.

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

1. **macOS Notification Settings Automator** is a native Swift app. It runs under the System & App Protection Override grant for the UI pass. Its window shows permission steps, notification settings progress, and a What to apply choice that matches the CLI modes: All apps (`complete`), New apps (`new`), and Apps with different settings (`divergent`). Apply changes runs the chosen mode and shows live progress. The helper exposes a file-based command interface under `/tmp` and does not open a network listener.

2. **`scripts/configure-notifications.py`** writes the legacy boot store and the live `usernoted` cache, restarts `usernoted`, and verifies the known settings. The legacy store is read at startup. The group store is the daemon cache.

`scripts/ui-apply.py` uses the helper to open every app in the Settings list and set the same controls a person would use. It is the authoritative pass for the visible list. It opens rows below the fold through accessibility actions and writes live progress for the helper window.

The helper is signed with a stable identity. A stable signature keeps the System & App Protection Override grant valid across rebuilds. When the helper runs a mode, it uses `run.py` if it can read the live store; otherwise it uses `app-apply.py`, which plans from readable preferences and runs the matching UI pass.

## why both the store apply and the UI pass are required

For most ordinary apps, **the store apply already does the work**. The UI pass exists as an authoritative fallback and verification, not because the store apply cannot set flags.

| | Store apply | UI pass |
| --- | --- | --- |
| Mechanism | Writes both notification plists directly and restarts `usernoted` | Drives System Settings through System & App Protection Override |
| Permissions | No System & App Protection Override grant; the helper needs Files & Folders access to read and write the live store directly | Override System Protections for this task-specific helper |
| Strong at | Fast bulk updates; no UI; works for new apps | Official editor; handles nonstandard per-app layouts; updates the visible Settings list |
| Weak at | Undocumented format; some agents re-encode bits after restart; cannot refresh the Settings UI cache | Slow; needs the override grant; cannot enable capabilities the app lacks |

**Why both are in the procedure:** the plist format is undocumented. Some apps use different flag layouts, some system agents rewrite bits after `usernoted` restarts, and the Settings list can remain stale until the official UI writes or resolves it. The UI pass is therefore the authoritative verification and fallback for the visible list.

**What verification showed:** the store apply changed the target bits, but `--verify` still reported 27 remaining mismatches in testing. All were system-managed agents or capability-limited apps such as Chrome, Vivaldi, Shortcuts, iChat, and Control Center agents. The UI pass cannot fix those because their controls are disabled or the system re-encodes them. Without the override grant, the Notifications pane also exposes no app rows to the helper, so the UI pass has nothing to process.

**Practical rule:** the store apply is sufficient for most ordinary apps. Run the UI pass if the visible Settings list still shows wrong labels or you want the authoritative visible-list check. If the list looks correct, the UI pass and override grant are not needed. If the list shows apps as Off after the store apply, the UI pass is the only way to refresh those rows.

## permissions and safety

- Grant System & App Protection Override only to `macOS Notification Settings Automator`. Do not grant it to a terminal, Ghostty, or OpenCode.
- Before UI automation, play the three-beat cue and announce the action with a voice. Finish with two beeps.
- Do not run UI automation while the user is using the machine.
- Backups are stored under `~/Library/Application Support/macOS Notification Settings Automator/backups`.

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
