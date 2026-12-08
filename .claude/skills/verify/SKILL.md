---
name: verify
description: "Build, launch, drive, and collect proof from the real Padraw.app macOS menu bar desktop app (MenuBarExtra settings popover, Option+Space radial Launch Wheel, floating non-activating Stage panel, clipboard copy/restore, and PNG archive persistence). Use whenever you need to prove user-facing Padraw behavior works end-to-end instead of relying only on unit tests."
---

# Verify Padraw

Drive the real `Padraw.app` macOS menu bar application through macOS Accessibility (`orca computer` + `System Events`), real Carbon hotkeys, real `NSPasteboard.general`, and an isolated archive directory, then capture verifiable proof artifacts.

All commands use the executable helper script `.claude/skills/verify/scripts/control-padraw`. Read the feature map at [features/README.md](features/README.md) before driving a feature.

## Isolation & Single-Instance Rules

Padraw is a **single-instance macOS menu bar app** (`LSUIElement = YES`, no Dock icon). Running two instances side by side is **unsafe** because they share the login session's Carbon global hotkey (`⌥Space`), `NSPasteboard.general`, and `UserDefaults` domain (`com.yangyuxuan.padraw`).

- `control-padraw launch` **refuses to start** if any `Padraw` process is already running (exit code `2`). Never kill an existing user-launched Padraw instance automatically; ask the user to quit it first.
- Builds go to `.build/verify` so they never overwrite a user's `.build/app` or `/Applications/Padraw.app` install.
- **LaunchServices & Screen Recording TCC hygiene:** both `control-padraw build` and `control-padraw cleanup` run `lsregister -u` on `.build/verify/Build/Products/Debug/Padraw.app` and re-register `/Applications/Padraw.app` when installed, so temporary ad-hoc verify builds never hijack macOS Screen Recording TCC resolution. Whenever shipping a user-testable build for manual QA, install it to `/Applications/Padraw.app` and **never** under `/tmp` (LaunchServices ignores `/tmp` with `OSStatus -10814` and breaks TCC consent).
- `launch` backs up `com.yangyuxuan.padraw` defaults and redirects `archiveFolderPath` to `/tmp/padraw-verify-$RUN_ID/archive`, keeping `~/Pictures/Padraw` untouched.

## Launch

Pick a unique `RUN_ID` (for example `RUN_ID="run-$(date +%s)"`), build the verification bundle once, and launch:

```sh
RUN_ID="run-$(date +%s)"
.claude/skills/verify/scripts/control-padraw build
.claude/skills/verify/scripts/control-padraw launch --run-id "$RUN_ID"
```

Optional launch flags for baseline settings:
- `--tone warmGray|pureWhite|pureBlack` (default: `warmGray`)
- `--auto-save` (enable automatic archive save on round completion; default: off)

**Ready means usable:** `launch` does not return until the tracked PID is alive **and** macOS `System Events` reports Padraw's `menu bar item 1 of menu bar 2` (`status menu`) owned by that exact PID.

## Doctor

Run this read-only check before driving any feature and whenever anything looks off:

```sh
.claude/skills/verify/scripts/control-padraw doctor --run-id "$RUN_ID"
```

`doctor` exits `0` only when:
1. The exact tracked PID is alive and running `.build/verify/Build/Products/Debug/Padraw.app/Contents/MacOS/Padraw`.
2. Zero competing `Padraw` processes exist.
3. The menu bar `status menu` is accessible via `System Events`.
4. `com.yangyuxuan.padraw` has `archiveFolderPath` pointed at `/tmp/padraw-verify-$RUN_ID/archive`.

It also prints current visible windows, clipboard status (`hasPNG`, `pngBytes`, `text`), and the `evidenceDir` path.

## Drive

Every recipe in [features/](features/README.md) drives Padraw through real UI controls and OS surfaces:

- Open or close the menu bar popover (`close-popover` toggles the status item closed when open; `Escape` does not dismiss a non-key `MenuBarExtra` popover):
  ```sh
  .claude/skills/verify/scripts/control-padraw open-popover
  .claude/skills/verify/scripts/control-padraw close-popover
  ```
- Click a control by accessible label/title (uses `orca computer` element index lookup, prioritizing `toggle button` / `button` / `menu button` over static text; automatically waits `0.45s` after clicking `放弃` or `关闭` so exit animations settle, or pass `--settle <sec>`):
  ```sh
  .claude/skills/verify/scripts/control-padraw click --name "空白画纸"
  .claude/skills/verify/scripts/control-padraw click --name "完成"
  .claude/skills/verify/scripts/control-padraw click --name "保存"
  .claude/skills/verify/scripts/control-padraw click --name "放弃"
  .claude/skills/verify/scripts/control-padraw click --name "关闭"
  ```
- Trigger or dismiss the global `⌥Space` Launch Wheel (`--dismiss` waits `0.25s` for the 110ms fade-out animation and `orderOut` to settle):
  ```sh
  .claude/skills/verify/scripts/control-padraw hotkey-wheel
  .claude/skills/verify/scripts/control-padraw hotkey-wheel --dismiss
  ```
- Seed or inspect the system clipboard:
  ```sh
  .claude/skills/verify/scripts/control-padraw clipboard-seed-text --text "before-padraw-marker"
  .claude/skills/verify/scripts/control-padraw clipboard-seed-png --path "/tmp/padraw-verify-$RUN_ID/scratch/seed.png" --generate
  .claude/skills/verify/scripts/control-padraw clipboard-check
  ```
- Read-only check of archived PNG files:
  ```sh
  .claude/skills/verify/scripts/control-padraw archive-list --run-id "$RUN_ID"
  ```
- Inspect structured `PadrawLog` runtime logs (`subsystem: com.yangyuxuan.padraw`, `--info` included):
  ```sh
  .claude/skills/verify/scripts/control-padraw logs --last 2m
  .claude/skills/verify/scripts/control-padraw logs --last 2m --category session
  ```

## Evidence

Store all proof artifacts under `/tmp/padraw-verify-$RUN_ID/evidence/<feature-id>/`:

```sh
.claude/skills/verify/scripts/control-padraw snapshot --out "/tmp/padraw-verify-$RUN_ID/evidence/<feature>/<step>.ax.txt"
.claude/skills/verify/scripts/control-padraw screenshot --out "/tmp/padraw-verify-$RUN_ID/evidence/<feature>/<step>.png"
```

**Proof standards:**
- Exercise the real user entry point (menu bar popover click, `⌥Space` hotkey, Stage button clicks), never test-only setters or private selectors.
- Capture **both** the action/intermediate state (e.g. live Stage / open Launch Wheel) **and** the resulting state (completed Stage / hidden Stage), not just the final screen.
- Verify side effects alongside UI: confirm `clipboard-check` PNG bytes/text restoration and `archive-list` PNG file creation & pixel dimensions.
- Live Continuity handoff to a physical iPad cannot be synthesized without a nearby unlocked iPad signed into the same Apple Account. When no iPad is online, Padraw enters its real production `manualToolbarFallback` or local Mac `完成` flow; record in the proof report whether a physical iPad was connected or Mac-side fallback/export was exercised. Never claim physical iPad drawing was verified without a real iPad.
- **Menu bar managers (e.g. Thaw):** if the user hides Padraw's status icon in a secondary bar, macOS may position the opened popover window at a negative X coordinate (such as `@ -4487,35`). `control-padraw snapshot` and `screenshot` (via `orca computer --window-id`) still capture it reliably, whereas display-coordinate `screencapture -R` falls back or misses off-screen bounds.

## Cleanup

Always run cleanup — including after failed runs — so no verification process, LaunchServices registration, or altered defaults remain behind:

```sh
.claude/skills/verify/scripts/control-padraw cleanup --run-id "$RUN_ID"
```

`cleanup`:
- Terminates **only** the exact PID recorded in `/tmp/padraw-verify-$RUN_ID/scratch/run-state.json` (never kills by process name).
- Restores the backed-up `com.yangyuxuan.padraw` defaults and recorded pre-run clipboard text.
- Removes `scratch/` and the disposable `archive/` directory.
- **Preserves `/tmp/padraw-verify-$RUN_ID/evidence/`** and prints every retained artifact path so you can confirm the proof survived teardown.

## Helpers

- [scripts/control-padraw](scripts/control-padraw) — Executable Python 3 helper (stdlib only; drives `xcodebuild`, `osascript`, `orca computer`, `screencapture`, `defaults`, and `pbcopy`). Run `.claude/skills/verify/scripts/control-padraw --help` for the full subcommand reference.
