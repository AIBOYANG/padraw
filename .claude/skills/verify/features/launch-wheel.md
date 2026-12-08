# Global hotkey Launch Wheel

Global hotkey Launch Wheel lets a user press `⌥Space` from any app to pop up the compact `248×248` dark glass three-sector radial wheel (`空白画纸`, `框选截图`, `剪贴板图片`) around the cursor without stealing focus from the active app, supports two selectable visual styles (`液态深玻` and `浮空花瓣`), shows the clipboard sector as disabled (`无图片`) when no image is copied, and dismisses cleanly on `Escape`.

## Sub-features

- `wheel-hotkey-sticky` opens the floating `248×248` Launch Wheel in sticky mode on a tap of `⌥Space`.
- `wheel-style-variants` renders the selected dark glass style (`液态深玻` or `浮空花瓣`, persisted as `launchWheelStyle` inside `com.yangyuxuan.padraw.settings`).
- `wheel-clipboard-state` shows `剪贴板图片` dimmed with `无图片` when the clipboard holds text, and active when an image is copied (hold-release over a disabled sector closes without launching; sticky clicks on a disabled sector reject with feedback).
- `wheel-escape-dismiss` closes the wheel via `Escape` (`110ms` fade-out) without launching a session or stealing focus.

## How to get to it (user POV)

- Press and release `⌥Space` anywhere on macOS to open the wheel in sticky click mode.
- Hold `⌥Space`, move the pointer over a sector, and release `⌥Space` to launch immediately.
- Switch between `液态深玻` and `浮空花瓣` under `发射轮风格` in the menu bar popover.

## Driving it with control-padraw

Preconditions:

- `control-padraw doctor --run-id "$RUN_ID"` returns `"healthy": true`.
- No popover or Stage window is open (`control-padraw close-popover` if the popover is open).
- Clipboard contains plain text (no image): `control-padraw clipboard-seed-text --text "no-image-here"`.

- **Trigger Launch Wheel.** Run `.claude/skills/verify/scripts/control-padraw hotkey-wheel`. The `248×248` borderless Launch Wheel panel appears on screen (`WindowCount: 1`).
- **Capture wheel proof.** Run `.claude/skills/verify/scripts/control-padraw snapshot --out "/tmp/padraw-verify-$RUN_ID/evidence/launch-wheel/01-wheel-open.ax.txt"` and `.claude/skills/verify/scripts/control-padraw screenshot --out "/tmp/padraw-verify-$RUN_ID/evidence/launch-wheel/01-wheel-open.png"`. The snapshot reports `248x248` and container text including `空白画纸`, `取消`, `剪贴板图片`, `框选截图`, and `无图片`.
- **Dismiss with Escape.** Run `.claude/skills/verify/scripts/control-padraw hotkey-wheel --dismiss` (waits `0.25s` for the `110ms` fade-out and `orderOut`). The wheel disappears (`WindowCount: 0`).
- **Capture post-dismiss proof.** Run `.claude/skills/verify/scripts/control-padraw snapshot --out "/tmp/padraw-verify-$RUN_ID/evidence/launch-wheel/02-wheel-closed.ax.txt"`. Confirm `WindowCount: 0`.

## Gotchas

- Close the menu bar popover first (`control-padraw close-popover`) before testing `hotkey-wheel`; an open `MenuBarExtra` popover window keeps `WindowCount: 1` and can intercept focus/key events.
- Synthetic `⌥Space` via `osascript` requires macOS Accessibility permission for the calling host app; if the Carbon global hotkey does not receive synthetic key events in a locked or non-interactive GUI session, report the permission/session constraint rather than substituting the menu bar popover.
- If another app already registered `⌥Space`, `Padraw` displays a hotkey conflict banner inside the settings popover; check the popover or `doctor` output before assuming the wheel failed.
