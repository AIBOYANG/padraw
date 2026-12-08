# Interactive region capture

Interactive region capture launches macOS `screencapture -i -x` after preflighting Screen Recording permission (`CGPreflightScreenCaptureAccess`), opens the captured region in the floating Stage with original dimensions (no auto-crop), returns cleanly to idle with the pre-session clipboard preserved on `Escape`, and displays an actionable dark glass error card (`打开录屏设置`) if Screen Recording permission is denied.

## Sub-features

- `region-launch` starts interactive region selection (`/usr/sbin/screencapture -i -x`) from the menu bar popover or Launch Wheel.
- `region-cancel-escape` cancels region selection via `Escape`, returning cleanly to `idle` (`WindowCount: 0`) without altering the pre-session clipboard.
- `region-tcc-error-card` shows the compact error card (`需要「录屏与系统录音」权限才能框选截图，请在系统设置中允许当前 Padraw 后重启`) with `打开录屏设置`, `放弃（恢复原剪贴板）`, and `关闭` when Screen Recording permission is unavailable.

## How to get to it (user POV)

- Click the Padraw pencil icon in the macOS menu bar and click `框选截图`.
- Press `⌥Space` to open the radial Launch Wheel and select the bottom-right `框选截图` sector.

## Driving it with control-padraw

Preconditions:

- `control-padraw doctor --run-id "$RUN_ID"` returns `"healthy": true`.
- No Padraw windows are open.
- Clipboard contains baseline text: `control-padraw clipboard-seed-text --text "padraw-region-baseline"`.

- **Open popover and start region capture.** Run `.claude/skills/verify/scripts/control-padraw open-popover`, then `.claude/skills/verify/scripts/control-padraw click --name "框选截图"`.
- **Observe active capture or TCC error card.** Wait `0.5s`, then check `ps -Ao pid=,command= | grep '/usr/sbin/screencapture'` and capture `.claude/skills/verify/scripts/control-padraw snapshot --out "/tmp/padraw-verify-$RUN_ID/evidence/region-capture/01-after-click.ax.txt"`.
  - **When Screen Recording permission is granted:** `/usr/sbin/screencapture -i -x` is running interactively and `WindowCount: 0`.
  - **When Screen Recording permission is denied for the Debug verify build:** the compact Stage error card appears showing the permission message and `打开录屏设置`, `放弃（恢复原剪贴板）`, and `关闭`.
- **Cancel cleanly and verify idle + clipboard preservation.**
  - If `screencapture` is running: send `Escape` via `osascript -e 'tell application "System Events" to key code 53'`, wait `0.5s`, confirm no `/usr/sbin/screencapture` process remains, and capture `.claude/skills/verify/scripts/control-padraw snapshot --out "/tmp/padraw-verify-$RUN_ID/evidence/region-capture/02-after-escape.ax.txt"` (`WindowCount: 0`).
  - If the error card is shown: click `关闭` via `.claude/skills/verify/scripts/control-padraw click --name "关闭"` and verify `WindowCount: 0`.
- **Verify clipboard preserved.** Run `.claude/skills/verify/scripts/control-padraw clipboard-check` and confirm `"hasPNG": false` and `"text": "padraw-region-baseline"`.

## Gotchas

- macOS binds Screen Recording TCC permission to the installed app bundle path and code signature (`/Applications/Padraw.app`). An ad-hoc Debug verify build in `.build/verify` may hit the permission error card if its signature is not granted; record whether interactive `screencapture` launched or the TCC permission error card was exercised.
- Never leave an interactive `screencapture -i -x` process running; always dismiss it with `Escape` before running further UI steps or teardown.
- Do not click `打开录屏设置` in an unattended run unless you intend to bring macOS System Settings to the foreground.
