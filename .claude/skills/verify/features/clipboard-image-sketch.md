# Clipboard image sketch

Clipboard image sketch lets a user annotate an image already on the macOS clipboard (PNG, TIFF, or `NSImage`-readable formats), keeping the original image dimensions intact on completion (no border strip and no auto-crop toggle), while supporting `补两笔`, idempotent `保存`, `放弃` (clipboard restore), and `关闭` (keep PNG).

## Sub-features

- `clipboard-enable` disables `剪贴板图片` with `无图片` when the clipboard has no image, and enables it once an image is placed on the clipboard.
- `clipboard-start-finish` launches a live session with the copied image, finishes via `完成`, and writes the finished PNG back to the clipboard.
- `clipboard-no-crop` omits the `已自动裁边 / 整张画纸` toggle on the completed Stage because external images are never auto-cropped.
- `clipboard-archive-dimensions` preserves original pixel dimensions when saved to the archive folder.

## How to get to it (user POV)

- Copy any image to the macOS clipboard, open the Padraw menu bar popover, and click `剪贴板图片`.
- Copy any image to the macOS clipboard, press `⌥Space`, and select the bottom-left `剪贴板图片` sector.

## Driving it with control-padraw

Preconditions:

- `control-padraw doctor --run-id "$RUN_ID"` returns `"healthy": true`.
- Seed a deterministic 160×120 PNG onto the clipboard:
  `.claude/skills/verify/scripts/control-padraw clipboard-seed-png --path "/tmp/padraw-verify-$RUN_ID/scratch/seed-160x120.png" --generate`

- **Open menu bar popover.** Run `.claude/skills/verify/scripts/control-padraw open-popover`. `剪贴板图片` is enabled (no `无图片` subtitle).
- **Start clipboard image sketch.** Run `.claude/skills/verify/scripts/control-padraw click --name "剪贴板图片"`. The floating Stage opens in live mode (`正在同步绘制 · <设备名>` when a device is online, or `正在同步绘制`).
- **Capture live proof.** Run `.claude/skills/verify/scripts/control-padraw snapshot --out "/tmp/padraw-verify-$RUN_ID/evidence/clipboard-image/01-live.ax.txt"` and `.claude/skills/verify/scripts/control-padraw screenshot --out "/tmp/padraw-verify-$RUN_ID/evidence/clipboard-image/01-live.png"`.
- **Finish and inspect completed Stage.** Run `.claude/skills/verify/scripts/control-padraw click --name "完成"`. Completed Stage shows `已完成 · 已复制`, `可拖出图片`, `保存`, `补两笔`, `复制`, `放弃`, `关闭`, and **does not** show `已自动裁边` or `整张画纸`.
- **Save and verify dimensions.** Run `.claude/skills/verify/scripts/control-padraw click --name "保存"`, then run `.claude/skills/verify/scripts/control-padraw archive-list --run-id "$RUN_ID"`. Confirm the saved PNG has dimensions `[160, 120]` and the button becomes `button (selected) 已保存`.
- **Capture completed proof.** Run `.claude/skills/verify/scripts/control-padraw snapshot --out "/tmp/padraw-verify-$RUN_ID/evidence/clipboard-image/02-completed.ax.txt"` and `.claude/skills/verify/scripts/control-padraw screenshot --out "/tmp/padraw-verify-$RUN_ID/evidence/clipboard-image/02-completed.png"`.
- **Close keeping PNG on clipboard.** Run `.claude/skills/verify/scripts/control-padraw click --name "关闭"`. Confirm `WindowCount: 0` and `.claude/skills/verify/scripts/control-padraw clipboard-check` reports `"hasPNG": true`.

## Gotchas

- The menu bar popover refreshes `hasClipboardImage` on appear and when its window becomes key. Seed the clipboard **before** running `open-popover`.
- If a prior test left `每次画完自动保存` enabled, `保存` will already be in the `已保存` state and `archive-list` will already show the saved file upon completion.
