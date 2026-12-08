# Menu bar settings popover

Menu bar settings popover renders a forced dark obsidian glass (`.darkAqua`) `MenuBarExtra` panel showing quick-start actions, Launch Wheel style selection (`液态深玻` / `浮空花瓣`), interactive global hotkey recording, default blank-sheet tone, automatic archive saving toggle, archive folder actions, online Continuity target devices, and quit.

## Sub-features

- `settings-open-close` opens and closes the `MenuBarExtra` window popover cleanly from the menu bar status icon.
- `settings-wheel-style` switches `发射轮风格` between `液态深玻` and `浮空花瓣` (persisted as `launchWheelStyle` inside `com.yangyuxuan.padraw.settings`).
- `settings-hotkey` displays the active global shortcut (`HotkeyRecorderView`) and shows a dismissible warning banner on registration conflict.
- `settings-tone` switches `默认空白画纸底色` (`微暖浅灰白`, `纯白`, `纯黑`) and persists the choice to `com.yangyuxuan.padraw`.
- `settings-autosave` toggles `每次画完自动保存` (`toggle button`) and persists `autoSaveEnabled` to `com.yangyuxuan.padraw`.
- `settings-archive-path` displays the active isolated archive folder path and provides `更改…` and `打开` actions.
- `settings-devices` lists `在线目标设备` with a `Refresh` button and default target selection.

## How to get to it (user POV)

- Click the Padraw pencil icon in the macOS menu bar (top-right status area).

## Driving it with control-padraw

Preconditions:

- `control-padraw doctor --run-id "$RUN_ID"` returns `"healthy": true`.

- **Open popover.** Run `.claude/skills/verify/scripts/control-padraw open-popover`. A dark glass popover window (`332pt` wide) appears containing `Padraw`, `快速开始`, `发射轮风格` (`液态深玻`, `浮空花瓣`), `全局唤起快捷键`, `默认空白画纸底色` (`微暖浅灰白`, `纯白`, `纯黑`), `每次画完自动保存`, `归档目录` (`更改…`, `打开`), `在线目标设备`, and `退出 Padraw`.
- **Capture initial state.** Run `.claude/skills/verify/scripts/control-padraw snapshot --out "/tmp/padraw-verify-$RUN_ID/evidence/settings-popover/01-initial.ax.txt"` and `.claude/skills/verify/scripts/control-padraw screenshot --out "/tmp/padraw-verify-$RUN_ID/evidence/settings-popover/01-initial.png"`.
- **Toggle auto-save.** Run `.claude/skills/verify/scripts/control-padraw click --name "每次画完自动保存"`. Confirm it clicks the `toggle button` (not the static label text).
- **Verify persisted preference.** Run `defaults export com.yangyuxuan.padraw - | python3 -c 'import sys,plistlib,json; d=plistlib.loads(sys.stdin.buffer.read()); print(json.loads(d["com.yangyuxuan.padraw.settings"]))'` and confirm `'autoSaveEnabled': True`.
- **Switch Launch Wheel style and restore.** Run `.claude/skills/verify/scripts/control-padraw click --name "浮空花瓣"` (or `"液态深玻"`), confirm the `(selected)` trait moves in a snapshot and `launchWheelStyle` inside `com.yangyuxuan.padraw.settings` updates, then restore the baseline style.
- **Restore toggle and capture updated proof.** Run `.claude/skills/verify/scripts/control-padraw click --name "每次画完自动保存"` to return to baseline, then capture `.claude/skills/verify/scripts/control-padraw snapshot --out "/tmp/padraw-verify-$RUN_ID/evidence/settings-popover/02-restored.ax.txt"`.
- **Close popover.** Run `.claude/skills/verify/scripts/control-padraw close-popover`. Confirm `WindowCount: 0`.

## Gotchas

- `Escape` (`control-padraw hotkey-wheel --dismiss`) does **not** close the `MenuBarExtra` popover; always use `control-padraw close-popover` so subsequent Launch Wheel or Stage checks start from `WindowCount: 0`.
- When a menu bar manager such as Thaw hides Padraw's status icon, the popover window frame may report a negative X origin (for example `@ -4487,35`); `control-padraw snapshot` and `screenshot` still capture it via `orca` window ID.
- Do not click `更改…` in an unattended run unless you also drive the macOS `NSOpenPanel` modal sheet; it activates the app and blocks until dismissed.
- Do not click `退出 Padraw` mid-run; always let `control-padraw cleanup --run-id "$RUN_ID"` stop the tracked PID and restore defaults cleanly.
