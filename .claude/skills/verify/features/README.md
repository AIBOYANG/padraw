# Padraw verification map

This directory is the maintained source for verifying the user-facing behavior of Padraw (`Padraw.app`). Read this index before driving the app, then follow the matching feature recipe.

## Baseline preconditions

- Confirm no user-launched `Padraw` process is running; `control-padraw launch` refuses to double-drive.
- Build and launch with a fresh `RUN_ID`:
  - `.claude/skills/verify/scripts/control-padraw build`
  - `.claude/skills/verify/scripts/control-padraw launch --run-id "$RUN_ID"`
- Confirm `.claude/skills/verify/scripts/control-padraw doctor --run-id "$RUN_ID"` reports `"healthy": true` and `isolatedArchiveActive: true`.
- Seed clipboard text `"padraw-verify-baseline"` before journeys that check clipboard restoration or disabled-clipboard states.
- Never drive a `Padraw` instance that was not started by this verification run.

## Driving conventions

- Start each recipe from idle (no visible Padraw windows) unless its preconditions state otherwise.
- Drive UI controls through `.claude/skills/verify/scripts/control-padraw` using visible accessible titles (`"空白画纸"`, `"框选截图"`, `"剪贴板图片"`, `"每次画完自动保存"`, `"液态深玻"`, `"浮空花瓣"`, `"完成"`, `"保存"`, `"补两笔"`, `"复制"`, `"放弃"`, `"关闭"`) rather than hardcoded screen coordinates.
- Use `control-padraw close-popover` to dismiss the menu bar popover (`Escape` does not close a non-key `MenuBarExtra` popover).
- Treat every command as literal and keep Chinese UI labels unchanged.
- Capture both intermediate and final states under `/tmp/padraw-verify-$RUN_ID/evidence/<feature>/`.
- Run `cleanup --run-id "$RUN_ID"` after every run (pass or fail) and confirm evidence files remain intact.

## Proof and skip reporting

- Capture the triggering action, intermediate UI state, and final observable state.
- UI proof includes both an AX snapshot (`.ax.txt`) and a window screenshot (`.png`).
- Side-effect proof includes `clipboard-check` JSON (for copy/restore) and `archive-list` JSON (for PNG save/idempotency).
- Record the feature ID and entry point used alongside every artifact.
- If a precondition is unmet (for example, Screen Recording permission denied for region capture or no physical iPad online for Continuity stroke sync), report the skipped path and exact unmet precondition honestly. Never mark a skipped entry point as verified via a different path.

## Feature entry contract

Each feature file starts with an H1 title and one summary paragraph, followed by exactly four H2 sections in this order:

1. `Sub-features`
2. `How to get to it (user POV)`
3. `Driving it with control-padraw`
4. `Gotchas`

## Features

- [Blank sheet sketch lifecycle](./blank-sheet-sketch.md) covers opening a blank sheet, live Stage presentation, finishing to auto-cropped artwork, clipboard auto-copy, crop toggle, idempotent archive save, resume (`补两笔`), discard with clipboard restore, and close keeping clipboard PNG.
- [Global hotkey Launch Wheel](./launch-wheel.md) covers `⌥Space` sticky radial wheel presentation (`248×248`), dual dark glass style variants (`液态深玻` / `浮空花瓣`), disabled clipboard sector (`无图片`), and `Escape` dismissal.
- [Clipboard image sketch](./clipboard-image-sketch.md) covers launching markup from a copied image (PNG/TIFF/NSImage) and preserving original dimensions without auto-crop.
- [Interactive region capture](./region-capture.md) covers launching `screencapture -i -x`, cancelling cleanly with `Escape` while preserving clipboard content, and Screen Recording TCC permission error handling with one-click System Settings access.
- [Menu bar settings popover](./settings-popover.md) covers dark obsidian `.darkAqua` quick-start actions, Launch Wheel style switching, hotkey recorder display, default blank-sheet tone, auto-save toggle, archive folder actions, and online target devices.
