* Assisted-by: OpenCode · DeepSeek V4.1 Flash <opencode-opencodego-deepseekv41flash@local>
* Companion: [1796960231464-scaffold-macos-notification-settings-automator.companion.md](1796960231464-scaffold-macos-notification-settings-automator.companion.md)

# Scaffold macOS Notification Settings

## goal

Create a public `bevry-vibes` repository for the macOS notification settings tool. Preserve the verified findings, the native helper app, and a safe path to the batch configurator.

## context

macOS has no public interface for another app's notification settings. The project uses the usernoted group preference file and a dedicated Accessibility helper. The helper works. The live preference format is partially mapped. The allow-notifications and alert-style bits are still unknown.

## decisions

- The repository is `bevry-vibes/macos-notification-settings-automator` and it is public.
- The helper app is native Swift with a stable signature.
- The live store is `group.com.apple.usernoted.plist`. The legacy `com.apple.ncprefs.plist` is not the primary store on macOS 27.
- The project does not apply changes until the full mapping is known.
- The project announces UI automation with a three-beat cue and a voice. It does not operate the machine while the user is working.

## steps

1. Scaffold the Bevry base files, license, `AGENTS.md`, `DESIGN.md`, and this plan.
2. Copy the helper source, Info.plist, icon, and icon generator into `apps/NotificationSettingsHelper`.
3. Add the build and install scripts for the helper.
4. Add the report and backup modes for the preference tool.
5. Record the verified and inferred preference facts in `docs/preferences.md`.
6. Create the public GitHub repository and push the scaffold.

## verification

- `bash -n scripts/*.sh` passes.
- `python3 -m compileall -q scripts` passes.
- `scripts/build-helper.sh` builds the app.
- The Accessiblity prompt names `Notification Settings Helper`.
- The report reads the live store and prints Home values that match the System Settings UI.

## open items

- Map the allow-notifications and alert-style bits.
- Implement `--apply`, `--verify`, and `--restore`.
- Verify the badge, preview, and grouping values.
- Determine whether the allow bit grants notifications to an app that never requested authorization.
- Add a release workflow and a signed app.
- Generate the transcript companion.
