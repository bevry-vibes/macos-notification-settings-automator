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
- avoid a terminal-wide permission grant;
- keep a safe backup and a restore path.

The non-goals are:

- iOS or iPadOS;
- global Focus or Do Not Disturb changes;
- notifications that an app never requested;
- a network service.

## 2. Architecture

The project has two parts.

**macOS Notification Settings Automator.app** is a native Swift app. It has `LSUIElement` set and no Dock icon. It runs an AppKit status window with permission steps, notification settings progress, and a What to apply choice matching the CLI modes: All apps (`complete`), New apps (`new`), and Apps with different settings (`divergent`). Closing the window leaves the polling helper running. The helper polls a JSON command file. For the UI pass on macOS 27.3 or later it needs the broad Override System Protections grant because the Notifications pane runs in a separate extension; the preference-store tools need no grant. It can dump the System Settings AX tree, find elements, click, type, and press. The helper has no network listener.

**`scripts/configure-notifications.py`** is a stdlib Python CLI. It reads the preference stores, reports the current state, backs up both stores, applies the target state, verifies the result, and restores a backup.

**`scripts/ui-apply.py`** is the authoritative pass. It opens every app in the Settings list, including rows below the fold, and sets the controls. It writes progress to `ui-progress.json` for the helper window. Use it after the fast plist apply, or to verify the visible list. The "Off" subtitle is expected for a Notification-Centre-only app.

**`scripts/run.py`** and **`scripts/app-apply.py`** run the three modes. `run.py` is the CLI wrapper: it applies the store, opens System Settings, and runs the UI pass. `app-apply.py` is the helper fallback when the helper cannot read the live store: it plans from readable preferences and runs the matching UI pass. When the helper can read the live store, it uses `run.py` directly.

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

### why both the store apply and the UI pass are required

For most ordinary apps, the store apply already does the work. The UI pass is the authoritative fallback and verification for the visible Settings list, not a workaround for a store apply that cannot set flags.

| | Store apply | UI pass |
| --- | --- | --- |
| Mechanism | Writes both notification plists directly and restarts `usernoted` | Drives System Settings through System & App Protection Override |
| Permissions | No System & App Protection Override grant; the helper needs Files & Folders access to read and write the live store directly | Override System Protections for this task-specific helper |
| Strong at | Fast bulk updates; no UI; works for new apps | Official editor; handles nonstandard per-app layouts; updates the visible Settings list |
| Weak at | Undocumented format; some agents re-encode bits after restart; cannot refresh the Settings UI cache | Slow; needs the override grant; cannot enable capabilities the app lacks |

The reasons both paths exist:

- The plist format is undocumented. Most ordinary apps follow the verified bit layout, but some use a different layout. The store apply writes the known bits quickly; the UI pass handles the official per-app controls.
- Some system agents rewrite bits after `usernoted` restarts. A direct store write can verify at one moment and be re-encoded later.
- The Settings list can remain stale until the official UI writes or resolves it. The visible list is only refreshed by the UI pass.
- `--verify` reported 27 remaining mismatches after the store apply in testing. They were all system-managed agents or capability-limited apps: Chrome, Vivaldi, Shortcuts, iChat, and Control Center agents. The UI pass cannot fix them because macOS disables their controls or the system re-encodes their bits. They are reported as warnings rather than treated as store-apply failures.
- Before Override System Protections was granted, the Notifications pane exposed no app rows to the helper, so the UI pass found nothing to process. With the override grant, the UI pass opens every visible app row and becomes the authoritative visible-list verification.

The practical rule: the store apply is sufficient for most ordinary apps. Run the UI pass if the visible Settings list still shows wrong labels or when an authoritative visible-list check is needed. If the list already looks correct, the UI pass and the override grant are not needed. If the list still shows apps as Off after the store apply, the UI pass is the only way to refresh those rows.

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

The Home settings page is the reference state. The screenshot and the AX values agree.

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

The baseline lives in `state.json` as `bundles` and `row_names`. The helper window offers the same three choices as human-readable labels: All apps, New apps, and Apps with different settings. The divergent scan reads the preference stores. The `usernoted` SQLite database stores badges and delivered records, not notification settings. The UI pass opens rows below the fold through AX actions, uses short waits with verification and retries, starts `caffeinate`, and stops if the screen locks.

### helper protocol

The helper uses two files:

- `/tmp/nc_helper_cmd.json` for a command;
- `/tmp/nc_helper_result.json` for the result;
- `/tmp/nc_helper_status.json` for the current status.

The helper writes the result atomically. The commands are `trust`, `windows`, `dump`, `find`, `press`, `click`, `key`, `type`, `focus`, `setvalue`, `activate`, `apply`, and `quit`. `apply` (also accepted as `ui_start`) takes an optional `mode` of `complete`, `new`, or `divergent` and runs the same flow as the Apply changes button. The status window reads live progress from `ui-progress.json` and supports all three modes.

`trust` reports `MacosTCC.accessibility(targets: ["com.apple.systempreferences", "com.apple.Notifications-Settings.extension"])`. If the command has `prompt: true`, it calls `MacosTCC.requestAccessibility(targets: ["com.apple.systempreferences", "com.apple.Notifications-Settings.extension"])`. The shared `macos-tcc` package owns both calls. On macOS 27.3 or later, per-target Choose Apps can select System Settings but not the Notifications extension; the preference-store tools need no grant. For the UI pass, approve Override System Protections for this task-specific helper under System & App Protection Override; never grant Terminal or Ghostty.

`find` searches by text and role. `press` performs `AXPress`. `click` posts a true `CGEvent` mouse click at native screen coordinates. `type` posts Unicode key events.

Helper packaging, signing, and install follow [macos-tcc](https://github.com/bevry-vibes/macos-tcc): the build script delegates to its `build-helper-app.sh` and `sign-helper-app.sh`, using `BEVRY_SIGN_IDENTITY` when set, then the shared `Bevry Self-Signing` identity, then ad-hoc signing with a warning. Do not duplicate those steps here.

## 4. Hard-won lessons and revisions

### the legacy plist is not the live store

The first assumption was wrong. On macOS 27.2.1, `com.apple.ncprefs.plist` is a legacy cache. The System Settings UI wrote only `group.com.apple.usernoted.plist`. A write to the legacy file did not change the Settings UI or the effective settings. Do not treat the legacy file as the primary store.

### the live store has a write delay

The live store updates after a delay of about five seconds. A read before the delay shows stale flags. Wait at least five seconds after a UI change. Restart `usernoted` after a direct write, then wait again.

### a terminal-wide permission grant is not acceptable

The user rejected granting System & App Protection Override to Ghostty and Terminal. The correct scope is a dedicated app. A native app bundle launched by LaunchServices is its own TCC subject. The prompt names the app. Use a stable signature so the grant survives rebuilds.

### a Python helper is not the app

A launcher that `exec`s Python becomes Python for TCC. The grant did not apply to the app. A native Swift binary solved the attribution problem. Keep the helper logic in the app binary.

### the probe app is a weak calibration tool

A custom app can read its own notification settings. Authorization state and the live store made the probe slow and unstable. The System Settings UI for Home is a better calibration source. Read the UI values, toggle one control, wait, and diff the live flags.

### per-target access on macOS 27.3

On macOS 27.3, the permission is System & App Protection Override; the Accessibility pane lists only Apple-designated apps. The helper requests `com.apple.systempreferences` and `com.apple.Notifications-Settings.extension` as targets. Per-target access permits actions such as `AXPress`, but it does not permit synthetic `CGEvent` input. The Notifications extension is an `XPC!` extension, not an app bundle, and Choose Apps cannot select it. Use the preference-store tools without a grant; for the full UI pass, grant Override System Protections to this task-specific helper.

### Settings panes are separate permission targets

On macOS 27.3 the Notifications pane runs in a separate ExtensionKit process, `com.apple.Notifications-Settings.extension` (shown as “Notifications (System Settings)”). A per-target grant for `com.apple.systempreferences` alone exposes only the sidebar and title of System Settings; the app list and controls are in the extension. The extension is `XPC!`, so Choose Apps cannot select it, and `NSWorkspace.urlForApplication` returns nil. Choosing Override System Protections for the task-specific helper is the supported path for the UI pass; store writes do not need a grant.

### the AX tree re-renders

`AXPress` can work for a SwiftUI checkbox, but the tree re-renders and node paths change. Re-find each control by its label or by its position after every change. Use a true click when `AXPress` does not change the value.

### the first bit sweep was noisy

The first sweep used stale paths and read the store too soon. Use one control at a time. Verify the UI value. Wait for the debounce. Restore the control before the next test.

### the daemon holds the live state

`usernoted` holds the effective state in memory. A direct write to the live store alone does not change the Settings UI. Write the legacy boot store and restart `usernoted`. The live store is a cache that the daemon rewrites.

### the Off subtitle is not Allow

The Notifications list subtitle lists Desktop, Lock Screen, Time Sensitive, and Critical. It does not list Notification Centre. An app with Allow on, Notification Centre on, Desktop off, and Lock Screen off shows "Off". Toggling Desktop on changes the subtitle to "Desktop". Toggling it off restores "Off". The app page and the stored flags are authoritative. The UI pass opens every app.

### the UI pass is authoritative

The plist apply is fast, but the daemon can re-encode some apps. The UI pass uses the same interface as a person. It is the final check for the visible app list. See "why both the store apply and the UI pass are required" above for the trade-offs between the two paths.

### Chrome enforces Temporary alerts

Chrome exposes only Temporary alerts. macOS disables the Alert Style control for Chrome. The tool cannot make Chrome persistent. The rest of the Chrome target state is correct.

### the user shares the machine

The user is often using the machine. Announce automation with the three-beat cue and a voice. Stop when the user asks. Do not click while the user is working.

## 5. Decision register

| decision | reason | reopen when |
| --- | --- | --- |
| Use a dedicated helper app for the permission | the user rejected a terminal-wide grant | a supported public API replaces the UI automation |
| Use a native Swift helper | a Python child did not receive the app's TCC identity | a stable signed Python app is proven to work |
| Use the usernoted group plist as the live store | the System Settings UI updates it on macOS 27 | a new macOS version changes the store |
| Use a stable signing identity | ad-hoc signing breaks the grant on every build | the project ships a notarised release |
| Use `macos-tcc` for permission checks | the TCC calls are shared across the macOS projects | a public API replaces the need |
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
- Sign and notarise the release artifact with a stable identity.
- Add a UI verification mode that reads the Settings page for a named app.
- Generate the transcript companion for the finish plan.
