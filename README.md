# Padraw

Padraw is a macOS-only menu bar sketch tool that uses Apple's native Continuity Markup to wake a nearby iPad or iPhone for drawing—no iPad app installation or paid developer signing required.

Press the global hotkey from any app to open the launch wheel around your cursor, pick **Blank Sheet**, **Region Capture**, or **Clipboard Image**, draw live on your iPad while strokes stream into the non-activating macOS stage window, and finish to auto-crop, copy the result to your clipboard, or archive it to disk.

## Requirements

- macOS 26.0 or later
- Xcode 26.5 or later
- A nearby iPad or iPhone signed into the same Apple Account with Continuity Markup enabled

## Project Layout

- `Padraw.xcodeproj`: Xcode 26 host app project (`PadrawMac` target, non-sandboxed `LSUIElement` menu bar app with folder-synchronized groups).
- `PadrawMac/`: Thin Layer 3 Composition Root (`PadrawMacApp`, `PadrawAppContainer`) hosting `MenuBarExtra` and wiring concrete adapters.
- `Packages/PadrawKit/`: Local Swift package organized as a single-direction star:
  - Layer 0 / 0.5: `PadrawModels`, `PadrawDiagnostics` (`PadrawLog` unified `os.Logger`), `PadrawDesign`
  - Layer 1 (strictly decoupled peers): `ImageStudio`, `ContinuityBridge`, `SystemIO`, `LaunchWheelUI`, `StageUI`, `SettingsUI`
  - Layer 2: `PadrawSession` (TLA+-verified session controller)
  - Test-only internal target (never shipped in release products): `PadrawTestSupport` + Swift Testing suites
- `scripts/check.sh`: Full local/CI gate running `scripts/lint-repo.sh` (8 structural & file-size guardrails), `swift test`, isolated `xcodebuild` (with LaunchServices cleanup), and TLC formal verification when cached.
- `scripts/install-local-app.sh`: Builds and atomically installs `Padraw.app` to `/Applications/Padraw.app` while cleaning stale LaunchServices registrations so macOS Screen Recording TCC stays healthy.

## Build & Test

Run the full lint, unit test suite, isolated macOS app build, and TLC check from the repository root:

```sh
./scripts/check.sh
```

To build and install `Padraw.app` locally for everyday use:

```sh
./scripts/install-local-app.sh --restart
```

(Or open `Padraw.xcodeproj` in Xcode and run the `PadrawMac` scheme. Padraw runs silently in the menu bar (`pencil.and.scribble`) without a Dock icon.)

## Usage

- **Default global hotkey**: `⌥Space` (customizable from the menu bar popover).
  - Hold `⌥Space`, flick toward a sector, and release to launch immediately—or tap `⌥Space` to keep the launch wheel open and click a sector.
  - Press `Esc` or click outside the wheel to cancel.
- **Permissions**: Global hotkeys use Carbon's `RegisterEventHotKey` and do **not** require Accessibility permission. Screen Recording permission is requested on demand only when you use **Region Capture**.
- **Archive folder**: Defaults to `~/Pictures/Padraw` (configurable in the menu bar popover, with optional auto-save on every finished sketch).

## First Launch (Ad-hoc / Unsigned Builds)

When launching an ad-hoc or unsigned build distributed outside the Mac App Store, macOS Gatekeeper may block the first launch. Open **System Settings → Privacy & Security** and click **Open Anyway** (系统设置 → 隐私与安全性 → 仍要打开) once to allow `Padraw.app` permanently.

## Contributing & Verification

Padraw follows an **Issue → Claim → Isolated Branch/Worktree → Verify → PR** workflow designed for both humans and parallel AI agents.

- **Workflow & PR rules**: [`CONTRIBUTING.md`](CONTRIBUTING.md) and [`CLAUDE.md`](CLAUDE.md)
- **Domain glossary & architecture**: [`GLOSSARY.md`](GLOSSARY.md), [`docs/adr/`](docs/adr/), and [`docs/architecture/codebase-design.md`](docs/architecture/codebase-design.md)
- **Real-app verification skill**: [`.claude/skills/verify/SKILL.md`](.claude/skills/verify/SKILL.md) (drives real `Padraw.app` and captures screenshot/AX proof)
- **Session lifecycle formal verification**: [`.claude/skills/session-lifecycle/SKILL.md`](.claude/skills/session-lifecycle/SKILL.md) (TLA+/TLC model checking)

