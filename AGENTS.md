# AGENTS.md

This project conforms to Bevry's skills.
Reference their remote URLs only — do not pull their contents into this file.
When a referenced skill applies with your project's tweaks, the local `<name>.md` file at this repo root references the remote URL and lists the tweaks underneath;
this process is documented in the upstream repo's [local tweaks pattern](https://github.com/bevry-vibes/skills#local-tweaks-pattern).

- https://github.com/bevry-vibes/skills/blob/main/policy.md — **applies**. Check reciprocity with `agent-detect` before agent work.
- https://github.com/bevry-vibes/skills/blob/main/license.md — **applies**. Use RPL-1.5 for agent-generated work.
- https://github.com/bevry-vibes/skills/blob/main/conventions.md — **applies**. Follow Simplified Technical English and keep plans in `.plans/`.
- https://github.com/bevry-vibes/skills/blob/main/secrets.md — **applies**. Keep secrets out of this repository.
- https://github.com/bevry-vibes/skills/blob/main/author.md — **applies**. Use the system git identity and fresh `agent-detect` trailers.
- https://github.com/bevry-vibes/skills/blob/main/commits.md — **applies**. Use Conventional Commits and one logical change per commit.
- https://github.com/bevry-vibes/skills/blob/main/plans.md — **applies**. Keep plans and transcript companions in `.plans/`.
- https://github.com/bevry-vibes/skills/blob/main/design.md — **applies**. Keep evergreen decisions in `DESIGN.md`.
- https://github.com/bevry-vibes/skills/blob/main/build.md — **applies**. The helper is a macOS app with TCC and a stable signature.
- https://github.com/bevry-vibes/skills/blob/main/automate.md — **applies**. Never grant a terminal or general harness; use this task-specific helper app.
- https://github.com/bevry-vibes/skills/blob/main/python.md — **applies**. Use the standard library for the scripts in `scripts/`.
- https://github.com/bevry-vibes/skills/blob/main/powershell.md — **does not apply**. The project has no PowerShell code.
- https://github.com/bevry-vibes/skills/blob/main/zig.md — **does not apply**. The project has no Zig code.
- https://github.com/bevry-vibes/skills/blob/main/zcode.md — **does not apply**. This session has no ZCode delegation.
- https://github.com/bevry-vibes/skills/blob/main/minimax.md — **does not apply**. This project uses no MiniMax model tweaks.
- https://github.com/bevry-vibes/skills/blob/main/emdash.md — **does not apply**. This project has no EmDash deployment.
- https://github.com/bevry-vibes/skills/blob/main/cloudflare.md — **does not apply**. This project has no Cloudflare deployment.

## project rules

- Request System & App Protection Override only for `macOS Notification Settings Automator.app`. Never request it for a terminal, Ghostty, or OpenCode. On macOS 27.3 the pane is System & App Protection Override; on earlier macOS it is Accessibility.
- Use `macos-tcc` for permission status and requests, helper-app packaging, signing, and install. Do not call `AXIsProcessTrusted` directly or duplicate the macos-tcc scripts. Scripts use the sibling clone at `../macos-tcc` or `MACOS_TCC_DIR`.
- On macOS 27.3 or later, request targets `com.apple.systempreferences` and `com.apple.Notifications-Settings.extension` through `MacosTCC.accessibility(targets:)` and `MacosTCC.requestAccessibility(targets:)`. The preference-store tools need no grant. For the UI pass, the Notifications pane runs in a system extension that Choose Apps cannot select; grant Override System Protections only to this task-specific helper, never to Terminal or Ghostty.
- Prefer `AXPress` over synthetic clicks. Per-target access does not permit synthetic input; the UI pass uses the helper broad override for clicks.
- Pin Swift to the latest stable version through `Package.swift` and CI.
- Before UI automation, play one beep, wait one second, play a second beep, wait one second, play a third beep, then announce the action with `say-voice`. Finish with a beep and the success beep. Do not operate the machine while the user is using it.
- Treat `group.com.apple.usernoted.plist` as the live store on macOS 27. Treat `com.apple.ncprefs.plist` as a legacy cache. Check the active store before a write.
- Back up both preference files before a write. Restart `usernoted` after a write. Wait for the five-second debounce before verification.
- Use true `CGEvent` clicks for SwiftUI controls. Use `AXPress` only for controls that honour it. Re-find each element by its label or position after every render.
- Keep the helper signed with a stable identity. Ad-hoc signing breaks the permission grant on every rebuild.
- Keep the helper command protocol file-based under `/tmp`. Do not add a network listener.
- Track `docs/`. The base `.gitignore` ignores it, so the custom section re-includes it.
- Do not write a device serial number, MAC address, or notification content into logs or documents.
