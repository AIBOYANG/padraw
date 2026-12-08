# Blank sheet sketch lifecycle

Blank sheet sketch lets a user open a fresh drawing sheet in the non-activating, 8-way resizable dark glass Stage window, finish the round to get an auto-copied PNG, toggle between auto-cropped and full-sheet output, save idempotently to the archive folder, resume drawing (`补两笔`), and either discard (showing brief restore feedback and restoring pre-session clipboard content) or close (keeping the finished PNG on the clipboard).

## Sub-features

- `blank-start` starts a blank-sheet session from the menu bar quick action and shows the live Stage window (`480×396` default, 8-way resizable with corner double-click reset).
- `blank-finish-copy` finishes the round via Mac `完成`, transitions Stage to completed mode, and copies the finished PNG to the clipboard (`复制` micro-feedback transitions to `已复制` on manual re-copy).
- `blank-crop-toggle` switches between `已自动裁边` and `整张画纸` (with brief toast feedback) while updating the clipboard PNG when ink strokes are present.
- `blank-archive-save` saves the active PNG into the archive folder once and updates the button to selected `已保存` (idempotent; repeated clicks do not write duplicate files).
- `blank-resume` re-enters live drawing via `补两笔` from the completed Stage.
- `blank-discard-restore` closes the Stage via `放弃`, briefly shows `已恢复原剪贴板` (`0.22s` hold + fade), and restores the pre-session clipboard text.
- `blank-close-keep` closes the Stage via `关闭` while leaving the finished PNG on the clipboard.

## How to get to it (user POV)

- Click the Padraw pencil icon in the macOS menu bar and click `空白画纸`.
- Press `⌥Space` to open the radial Launch Wheel and select the top `空白画纸` sector (either hold-release or tap-click).

## Driving it with control-padraw

Preconditions:

- `control-padraw doctor --run-id "$RUN_ID"` returns `"healthy": true`.
- No Padraw windows are open.
- Clipboard contains baseline text: `control-padraw clipboard-seed-text --text "padraw-verify-baseline"`.

- **Open menu bar popover.** Run `.claude/skills/verify/scripts/control-padraw open-popover`. The dark glass settings popover opens showing `快速开始`, `空白画纸`, `框选截图`, and `剪贴板图片`.
- **Start blank sheet.** Run `.claude/skills/verify/scripts/control-padraw click --name "空白画纸"`. The popover closes and the floating Stage panel opens showing `正在同步绘制 · <设备名>` (or `正在点亮 · <设备名>` / `正在同步绘制` when no device is online), `设备` menu button when devices are online, `完成`, and `关闭`.
- **Capture live-stage proof.** Run `.claude/skills/verify/scripts/control-padraw snapshot --out "/tmp/padraw-verify-$RUN_ID/evidence/blank-sheet/01-live.ax.txt"` and `.claude/skills/verify/scripts/control-padraw screenshot --out "/tmp/padraw-verify-$RUN_ID/evidence/blank-sheet/01-live.png"`.
- **Finish round from Mac.** Run `.claude/skills/verify/scripts/control-padraw click --name "完成"`. Stage transitions to completed mode showing `已完成 · 已复制`, `可拖出图片`, `已自动裁边` (or `整张画纸` when strokes were drawn), `保存`, `补两笔`, `复制`, `放弃`, and `关闭`.
- **Verify clipboard auto-copy.** Run `.claude/skills/verify/scripts/control-padraw clipboard-check`. Output reports `"hasPNG": true` and `"pngBytes" > 0`.
- **Toggle crop mode.** Run `.claude/skills/verify/scripts/control-padraw click --name "已自动裁边"` (if shown). Label toggles to `整张画纸` and `clipboard-check` still reports `"hasPNG": true`.
- **Save to isolated archive and verify side effect.** Run `.claude/skills/verify/scripts/control-padraw click --name "保存"`, then run `.claude/skills/verify/scripts/control-padraw archive-list --run-id "$RUN_ID"`. `count` is `1` with valid PNG `dimensions`, and the button updates to `button (selected) 已保存` (still clickable in AX, but idempotent).
- **Capture completed-stage proof.** Run `.claude/skills/verify/scripts/control-padraw snapshot --out "/tmp/padraw-verify-$RUN_ID/evidence/blank-sheet/02-completed.ax.txt"` and `.claude/skills/verify/scripts/control-padraw screenshot --out "/tmp/padraw-verify-$RUN_ID/evidence/blank-sheet/02-completed.png"`.
- **Resume (`补两笔`) and finish again.** Run `.claude/skills/verify/scripts/control-padraw click --name "补两笔"`. Stage returns to live mode (`正在同步绘制…`). Click `完成` again via `.claude/skills/verify/scripts/control-padraw click --name "完成"`.
- **Discard and verify clipboard restoration.** Run `.claude/skills/verify/scripts/control-padraw click --name "放弃"` (auto-waits `0.45s` for the `0.22s` `"已恢复原剪贴板"` hold + fade-out). Stage closes (`WindowCount: 0` in snapshot) and `.claude/skills/verify/scripts/control-padraw clipboard-check` reports `"hasPNG": false` and `"text": "padraw-verify-baseline"`.
- **Capture post-discard proof.** Run `.claude/skills/verify/scripts/control-padraw snapshot --out "/tmp/padraw-verify-$RUN_ID/evidence/blank-sheet/03-after-discard.ax.txt"`.
- **Verify close keeps clipboard PNG (`blank-close-keep`).** Open popover, click `空白画纸`, click `完成`, then run `.claude/skills/verify/scripts/control-padraw click --name "关闭"`. Confirm `WindowCount: 0` in snapshot and `control-padraw clipboard-check` still reports `"hasPNG": true`.

## Gotchas

- Without a nearby unlocked iPad signed into the same Apple Account, `MarkupUI` enters `manualToolbarFallback` or local Mac preview; the Mac `完成` button still exercises the real `MarkupViewController` export and `ImageStudio.finalize` pipeline, but physical iPad Continuity stroke sync remains unverified and must be reported as skipped.
- A blank sheet with zero drawn strokes has no ink bounding box to crop, so `canToggleCrop` is `false` and the `已自动裁边 / 整张画纸` toggle only appears once at least one stroke has been drawn.
- `已保存` is rendered with the AX `selected` trait rather than `disabled` so the chrome stays legible; verify idempotency by checking `archive-list` count rather than expecting `(disabled)` in AX.
- Always wait for the `0.22s` discard feedback hold + exit animation (`control-padraw click --name "放弃"` handles this automatically) before asserting `WindowCount: 0`.
- Always run `clipboard-seed-text` immediately before starting the session, and avoid copying text in other apps during the run; concurrent copies overwrite the baseline clipboard text.
