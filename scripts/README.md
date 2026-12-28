# scripts

| script | purpose |
| --- | --- |
| `build-helper.sh` | build `macOS Notification Settings Automator.app` into `build/` through macos-tcc's `build-helper-app.sh` |
| `install-helper.sh` | build, install through macos-tcc's `install-helper-app.sh`, write the helper config, and open the helper |
| `configure-notifications.py` | report, apply, verify, and restore the notification state |
| `run.py` | run complete, new, or divergent modes from the CLI |
| `app-apply.py` | run the same modes from the helper window using readable preferences when the live store is protected |
| `ui_client.py` | send commands to the running macOS Notification Settings Automator |
| `ui-apply.py` | open every app in the Settings list, set the target controls, and write `ui-progress.json` for the helper window |

## safety

The helper moves the pointer and posts key events. Before UI automation, play the three-beat cue and announce the action. Finish with two beeps. Do not operate the machine while the user is using it.

`configure-notifications.py --apply --yes` writes both stores. `--verify` checks the target. `--strict` fails on every difference.

`ui-apply.py` is the authoritative UI pass. Run it (or `run.py --mode complete|new|divergent`) while System Settings is on the Notifications pane and the helper is approved under System & App Protection Override. It opens every app row in the list, including rows below the fold, and sets the controls. It skips controls that macOS disables and writes progress to `ui-progress.json` for the helper window.

The UI pass needs PyObjC for the screen-lock check. Use the GUI automation venv or install `pyobjc-framework-Quartz`. It starts `caffeinate -dimsu` to keep the Mac awake, and it stops if the screen locks.
