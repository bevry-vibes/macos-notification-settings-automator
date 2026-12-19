# macOS Notification Settings Automator

`macOS Notification Settings Automator.app` is a small Swift app that reads and drives the macOS System Settings interface. On macOS 27.3 or later it is approved under System & App Protection Override. On earlier macOS it uses Accessibility. Never grant a terminal or Ghostty.

## build and install

```sh
scripts/build-helper.sh
scripts/install-helper.sh
```

The build uses SwiftPM and writes `build/macOS Notification Settings Automator.app`. The install copies the app to `~/Applications`, registers it with LaunchServices, and opens it.

## permission

The app asks for access through the shared `macos-tcc` package. Opening the app shows a status window with approval steps, live System & App Protection Override progress, and live notification-store progress. On macOS 27.3 or later, open System Settings > Privacy & Security > System & App Protection Override, click +, and choose Recently Requested > macOS Notification Settings Automator (or Choose App…). The Accessibility pane lists only Apple-designated apps. For the UI pass, choose Override System Protections: the Notifications pane runs in a separate extension that Choose Apps cannot select, and synthetic clicks need the broader grant. The preference-store tools need no grant at all. Grant broad access only to this task-specific helper, never to Terminal or Ghostty. On earlier macOS, enable the helper directly in Accessibility. Relaunch the app after the grant. The app is signed with a stable identity so a rebuild does not invalidate the grant.

The prompt and the permission row name the app, not the terminal.

## protocol

The app polls `/tmp/nc_helper_cmd.json`. It writes `/tmp/nc_helper_result.json` and updates `/tmp/nc_helper_status.json`. When System & App Protection Override is granted, the status window switches from permission instructions to a What to apply choice matching the CLI modes: All apps (`complete`), New apps (`new`), and Apps with different settings (`divergent`). Apply changes runs `scripts/run.py --mode <mode>` and the window reads live progress from `~/Library/Application Support/macOS Notification Settings Automator/ui-progress.json`. The `apply` command (also accepted as `ui_start`) with an optional `mode` field starts the same flow as the Apply changes button.

Example:

```sh
printf '%s' '{"cmd":"trust"}' > /tmp/nc_helper_cmd.json
cat /tmp/nc_helper_result.json
```

## commands

| command | fields | result |
| --- | --- | --- |
| `trust` | `prompt` | `trusted` |
| `windows` | `pid` | window titles and frames |
| `dump` | `max_depth`, `max_nodes` | the System Settings AX tree |
| `find` | `text`, `role`, `max_depth`, `max_nodes` | matching nodes |
| `press` | `path` | `ok` |
| `click` | `x`, `y`, `double` | `ok` |
| `key` | `code`, `down`, `flags` | `ok` |
| `type` | `text` | `ok` |
| `focus` | `path` | `ok` |
| `setvalue` | `path`, `value` | `ok` |
| `activate` | none | `ok` |
| `quit` | none | `ok` |

A `path` is an array of child indexes from the application element. Use `find` to get a current path. Do not cache a path across a render.

## safety

The helper moves the pointer and posts key events. Before UI automation, play the three-beat cue and announce the action. Finish with two beeps. Do not operate the machine while the user is using it.
