* Assisted-by: OpenCode · DeepSeek V4.1 Flash <opencode-opencodego-deepseekv41flash@local>

# Design

## 1. Problem and goals

macOS stores per-app notification settings in an undocumented preference format. The System Settings UI is the only official editor. The user wants one target state for every app:

- allow notifications;
- show notifications only in Notification Centre;
- use persistent alerts;
- disable badges and sounds;
- use the default preview setting;
- group notifications automatically;
- summarise notifications;
- enable time-sensitive and critical alerts where the app supports them.

The goals are:

- read the live state;
- apply the target state to every app;
- verify the result;
- avoid a terminal-wide Accessibility grant;
- keep a safe backup and a restore path.

The non-goals are:

- iOS or iPadOS;
- global Focus or Do Not Disturb changes;
- notifications that an app never requested;
- a network service.

## 2. Architecture

The project has two parts.

**Notification Settings Helper.app** is a native Swift app. It has `LSUIElement` set and no Dock icon. It polls a JSON command file. It has a dedicated Accessibility grant. It can dump the System Settings Accessibility tree, find elements, click, type, and press. The helper has no network listener.

**`scripts/configure-notifications.py`** is a stdlib Python CLI. It reads the preference stores, reports the current state, backs up both stores, applies the target state, verifies the result, and restores a backup.

**`scripts/ui-apply.py`** is the authoritative pass. It opens every app in the Settings list and sets the controls. Use it after the fast plist apply, or to verify the visible list. The "Off" subtitle is expected for a Notification-Centre-only app.

The source is in `apps/NotificationSettingsHelper`. The preference reference is in `docs/preferences.md`.

## 3. Protocol and data decisions

### preference stores

- The live store is `~/Library/Group Containers/group.com.apple.usernoted/Library/Preferences/group.com.apple.usernoted.plist`.
- The legacy store is `~/Library/Preferences/com.apple.ncprefs.plist`.
- On macOS 27.2.1, the System Settings UI updated the live store. It did not update the legacy store. Treat the live store as the source of truth.
- The legacy store is the boot source. `usernoted` reads it at startup. The live store is the daemon cache. The tool writes both stores.
- The live store has an `apps` array. Each entry has `bundle-id`, `flags`, `auth`, `content_visibility`, `grouping`, and `path`. Some entries also have `push`, `src`, or `universal-app-id`.
- `flags` is a 64-bit bitmask.
- `content_visibility` controls previews. The assumed values are 0 = Default, 1 = Never, 2 = When Unlocked, and 3 = Always. The value 0 is verified for Home.
- `grouping` controls grouping. The assumed values are 0 = Automatic, 1 = By App, and 2 = Off. The value 0 is verified for Home.
- `auth` records the requested authorization options. Bits 16 and 256 appear for critical and time-sensitive support. This is inferred from the Home and Messages values.

### verified and inferred flags

| bit | meaning | sense | evidence |
| --- | --- | --- | --- |
| 0 | hide from Notification Centre | set means hidden | verified by toggling Notification Centre on Home |
| 1 | badge application icon | set means on | inferred from the older layout; not verified on macOS 27 |
| 2 | play sound for notification | set means on | verified by toggling Play sound on Home |
| 3 | Temporary alert style | set means Temporary; clear means Persistent | verified on Notes |
| 4 | show notifications on desktop | set means on | verified on Home and Notes; some apps use a different bit |
| 12 | hide from lock screen | set means hidden | verified by toggling Lock Screen on Home |
| 25 | allow notifications | set means on | verified by toggling Allow notifications on Home |
| 26 | critical alerts | set means on | verified by toggling Critical alerts on Home |
| 29 | time-sensitive notifications | set means on | verified by toggling Time Sensitive on Home |
| 34 | summarise notifications | set means off | verified by toggling Summarise notifications on Home |

The bit layout can differ for some apps. Chrome used bit 6 for the Desktop state and forced Temporary style. The verifier compares only the known feature bits and ignores unknown bits.

### Home reference state

The Home settings page is the reference state. The screenshot and the Accessibility values agree.

| setting | value |
| --- | --- |
| Allow notifications | on |
| Desktop | off |
| Notification Centre | on |
| Lock Screen | off |
| Alert Style | Persistent |
| Time Sensitive Notifications | on |
| Critical alerts | on |
| Badge application icon | off |
| Play sound for notification | off |
| Show previews | Default |
| Notification grouping | Automatic |
| Summarise notifications | on |

After the target apply, Home has `flags = 0x37881140` in the live store and `0x37a81140` in the legacy store. The unknown bit 21 differs. Notes has `flags = 0x12803140` in both stores. The verifier ignores unknown bits.

### run modes

`scripts/run.py` has three modes:

- `complete` applies the target to every app, runs the UI pass, and records the baseline.
- `new` scans the stores for bundles that are not in the baseline, applies only those bundles, and runs the UI pass for the new rows.
- `divergent` scans both stores for visible apps whose known feature bits differ from the target, applies only those bundles, and runs the UI pass for the matching names. It excludes capability-limited bundles (Shortcuts, Chrome, iChat). Add `--all-stores` to the scan to include system agents and capability-limited apps.

The baseline lives in `state.json` as `bundles` and `row_names`. A complete run on the test Mac recorded 182 bundles and 86 row names. The fast UI pass toggled Notes Desktop off in a verification test. The divergent scan reads the preference stores. The `usernoted` SQLite database stores badges and delivered records, not notification settings. The UI pass uses short waits with verification and retries. It starts `caffeinate` and stops if the screen locks.

### helper protocol

The helper uses two files:

- `/tmp/nc_helper_cmd.json` for a command;
- `/tmp/nc_helper_result.json` for the result;
- `/tmp/nc_helper_status.json` for the current status.

The helper writes the result atomically. The commands are `trust`, `windows`, `dump`, `find`, `press`, `click`, `key`, `type`, `focus`, `setvalue`, `activate`, and `quit`.

`trust` reports `MacosTCC.status(.accessibility)`. If the command has `prompt: true`, it calls `MacosTCC.request(.accessibility)`. The shared `macos-tcc` package owns both calls, and the prompt names `Notification Settings Helper`.

`find` searches by text and role. `press` performs `AXPress`. `click` posts a true `CGEvent` mouse click at native screen coordinates. `type` posts Unicode key events.

The helper is signed with the shared `Bevry Self-Signing` identity, created by `../macos-tcc/scripts/make-signing-identity.sh`. The build script uses `BEVRY_SIGN_IDENTITY` when set, then that identity, then ad-hoc signing with a warning.

## 4. Hard-won lessons and revisions

### the legacy plist is not the live store

The first assumption was wrong. On macOS 27.2.1, `com.apple.ncprefs.plist` is a legacy cache. The System Settings UI wrote only `group.com.apple.usernoted.plist`. A write to the legacy file did not change the Settings UI or the effective settings. Do not treat the legacy file as the primary store.

### the live store has a write delay

The live store updates after a delay of about five seconds. A read before the delay shows stale flags. Wait at least five seconds after a UI change. Restart `usernoted` after a direct write, then wait again.

### a terminal-wide Accessibility grant is not acceptable

The user rejected Accessibility for Ghostty and Terminal. The correct scope is a dedicated app. A native app bundle launched by LaunchServices is its own TCC subject. The prompt names the app. Use a stable signature so the grant survives rebuilds.

### a Python helper is not the app

A launcher that `exec`s Python becomes Python for TCC. The grant did not apply to the app. A native Swift binary solved the attribution problem. Keep the helper logic in the app binary.

### the probe app is a weak calibration tool

A custom app can read its own notification settings. Authorization state and the live store made the probe slow and unstable. The System Settings UI for Home is a better calibration source. Read the UI values, toggle one control, wait, and diff the live flags.

### the Accessibility tree re-renders

`AXPress` can work for a SwiftUI checkbox, but the tree re-renders and node paths change. Re-find each control by its label or by its position after every change. Use a true click when `AXPress` does not change the value.

### the first bit sweep was noisy

The first sweep used stale paths and read the store too soon. Use one control at a time. Verify the UI value. Wait for the debounce. Restore the control before the next test.

### the daemon holds the live state

`usernoted` holds the effective state in memory. A direct write to the live store alone does not change the Settings UI. Write the legacy boot store and restart `usernoted`. The live store is a cache that the daemon rewrites.

### the Off subtitle is not Allow

The Notifications list subtitle lists Desktop, Lock Screen, Time Sensitive, and Critical. It does not list Notification Centre. An app with Allow on, Notification Centre on, Desktop off, and Lock Screen off shows "Off". Toggling Desktop on changes the subtitle to "Desktop". Toggling it off restores "Off". The app page and the stored flags are authoritative. The UI pass opens every app.

### the UI pass is authoritative

The plist apply is fast, but the daemon can re-encode some apps. The UI pass uses the same interface as a person. It is the final check for the visible app list.

### Chrome enforces Temporary alerts

Chrome exposes only Temporary alerts. macOS disables the Alert Style control for Chrome. The tool cannot make Chrome persistent. The rest of the Chrome target state is correct.

### the user shares the machine

The user is often using the machine. Announce automation with the three-beat cue and a voice. Stop when the user asks. Do not click while the user is working.

## 5. Decision register

| decision | reason | reopen when |
| --- | --- | --- |
| Use a dedicated helper app for Accessibility | the user rejected a terminal-wide grant | a supported public API replaces the UI automation |
| Use a native Swift helper | a Python child did not receive the app's TCC identity | a stable signed Python app is proven to work |
| Use the usernoted group plist as the live store | the System Settings UI updates it on macOS 27 | a new macOS version changes the store |
| Use a stable signing identity | ad-hoc signing breaks the grant on every build | the project ships a notarised release |
| Use `macos-tcc` for Accessibility checks | the TCC calls are shared across the macOS projects | a public API replaces the need |
| Use a file-based command protocol | no network listener and simple debugging | a supported XPC interface becomes available |
| Wait for the five-second debounce | the live store is written asynchronously | the delay changes |
| Announce UI automation with sound and voice | the user shares the machine | the user opts out |
| Write both stores and restart usernoted | a live-store write alone does not reach the daemon | a supported settings API becomes available |
| Verify the known feature bits only | some apps encode other settings in unknown bits | the full per-app encoding is documented |
| Report system-managed differences as warnings | system agents re-encode Desktop after a restart | the agents expose a user-facing setting |
| Run the UI pass after the plist apply | the daemon and per-app encoding can override some flags | a supported settings API replaces the UI |

## 6. Open items

- Determine whether setting the allow bit grants notifications to an app that never requested authorization.
- Verify the badge bit and the preview and grouping values on more apps.
- Run the UI pass after each macOS update. Chrome and Shortcuts keep Temporary alerts because macOS disables their style control.
- Add a release workflow for the signed helper app.
- Add a UI verification mode that reads the Settings page for a named app.
- Generate the transcript companion for the finish plan.
