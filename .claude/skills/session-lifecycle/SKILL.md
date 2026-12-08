---
name: session-lifecycle
description: "Formally verify Padraw's SketchSessionController async session lifecycle (wheel overlay, region capture preemption, Continuity Markup callbacks, clipboard snapshot restore, resume/补两笔, and idempotent archive saving) using TLC on a TLA+ model. Use whenever editing PadrawSession or changing session transitions, preemption, hotkey wheel overlay, capture cancellation, resume, or discard/close behavior."
---

# Session Lifecycle Formal Verification

This skill checks every reachable interleaving (up to a bounded number of session token increments) of `SketchSessionController` against user-visible safety invariants using TLA+ and TLC.

## Coverage and Sync Record

- **Sync commit:** `1d62500` (Wave 4 `hasTransparency` pass-through; state machine unchanged)
- **Sync fingerprint:** `31e730a1c6f75af9` (deterministic SHA-256 prefix over the 4 TLA+-verified `PadrawSession` state files in `TLA_VERIFIED_SESSION_FILES`; survives squash-merges and shallow clones)
- **Covered files and functions:**
  - `Packages/PadrawKit/Sources/PadrawSession/SessionState.swift` — `SessionPhase`
  - `Packages/PadrawKit/Sources/PadrawSession/SketchSessionController.swift` — `handleHotkey(_:)`, `startSession(from:)`, `presentWheel(at:)` / `completeWheelSelection(...)` (including re-entrant hotkey presses while wheel is already open), `cancelWheelSelection(forceDismiss:)`, `cancelActiveCapture()`
  - `Packages/PadrawKit/Sources/PadrawSession/SketchSessionController+RoundLifecycle.swift` — `prepareBaseImage(for:token:)` (including region capture failure), `beginDrawingRound(base:archivedModel:preferredDeviceID:token:)`, `handleMarkupEvent(_:token:)` (`.deviceConnected`, `.remoteCompleted`, `.deviceDisconnected`), `completeCurrentRound(rendered:archivedModel:)`, `endActiveMarkupIfNeeded()`, `clearRoundArtifacts()`, `failSessionPreservingClipboard(message:recovery:)`, `hideStageIfVisible()`
  - `Packages/PadrawKit/Sources/PadrawSession/SketchSessionController+StageActions.swift` — `handleStageAction(_:)`, `switchDevice(to:)`, `refreshAvailableDevices()`, `finishCurrentSessionFromMac()`, `toggleAutoCrop()`, `saveActiveArtworkToArchive()`, `resumeCurrentSketch()`, `discardCurrentSession()`, `closeCurrentSession()`
- **Model files:**
  - `verification/formal/session-lifecycle/SketchSession.tla`
  - `verification/formal/session-lifecycle/SketchSession.cfg`
  - `verification/formal/session-lifecycle/SketchSession.view.mjs`
  - `verification/formal/session-lifecycle/run-tlc.sh`

### Check whether your change touches verified code

`./scripts/check.sh` automatically enforces this via `scripts/lint-repo.sh` (`formal-verification-sync`) and runs TLC whenever `~/.cache/padraw-tla/tla2tools-1.7.4.jar` is present. You can also inspect changes manually:

```sh
git diff --stat 1d62500..HEAD -- Packages/PadrawKit/Sources/PadrawSession/
```

If `formal-verification-sync` fails or any covered file changed since the sync record above, inspect the diff, update `SketchSession.tla` so every atomic `@MainActor` step between `await` points still matches the Swift code 1-to-1, rerun `./verification/formal/session-lifecycle/run-tlc.sh`, and update the sync record above **only after** you confirm the model matches the code.

**Controller vs. UI visual animation boundary:** `SketchSession.tla` models synchronous `@MainActor` transitions in `SketchSessionController` (for example `hideStageIfVisible()` transitioning `phase` to `.idle` immediately). Async UI exit animations — such as `StagePanel.hideAfterDiscardFeedback()` holding `"已恢复原剪贴板"` for `0.22s` before `orderOut` — live strictly inside `StageUI` and are verified by `StageUITests` and `.claude/skills/verify/`, not by the controller TLA+ model.

## Properties Verified (Plain Language)

| Invariant | Promise | User harm if broken |
| --- | --- | --- |
| `StageMatchesPhase` | The floating Stage window is hidden whenever the session is `idle`, and shown during `drawing`, `completed`, and `failed`. | A dead "ghost" Stage stays floating over the user's workspace after cancelling, or a drawing/completed session has no visible Stage. |
| `MarkupLifecycleConsistent` | The controller's `isMarkupActive` flag matches the underlying Continuity Markup session, and no Continuity session stays open outside `drawing` (or a wheel overlaid on `drawing`). | The user's iPad stays stuck in a dead Markup screen after closing or preempting a session, or strokes fail to sync. |
| `NoOrphanWheelInDrawing` | Entering `drawing` never leaves the radial Launch Wheel stranded on screen. | The dark radial wheel blocks the screen and intercepts clicks while the user is already drawing. |
| `NoGhostOverlayOnResume` | Clicking「补两笔」(`resumeSketch`) never dispatches a flattened artwork image together with an `archivedModel`. | Erasing previous ink on iPad reveals double-baked ghost pixels underneath. |
| `ArchiveIdempotency` | Saving to the archive writes at most once per crop state per completed round, and `savedURL` reflects whether the active crop state is already saved. | Clicking「保存」or toggling「已自动裁边 / 整张画纸」produces duplicate PNG files in `~/Pictures/Padraw`. |
| `ClipboardSnapshotDiscipline` | A pre-session clipboard snapshot is held throughout active sessions and cleared when returning to `idle`. | Clicking「放弃」cannot restore the user's pre-sketch clipboard content, or an old snapshot leaks into a later session. |
| `ConnectedStateConsistent` | The live `isConnected` device indicator is only `true` while an active Continuity Markup session is open in `drawing` (or a wheel overlaid on `drawing`). | The Stage shows a connected green badge after disconnecting, completing, or discarding a session. |

## How to Run

### 1. Fast CLI check (pinned TLC `1.7.4`, ~1 second)

```sh
./verification/formal/session-lifecycle/run-tlc.sh
```

The runner finds Java (preferring Homebrew OpenJDK at `/opt/homebrew/opt/openjdk/bin/java`), caches `tla2tools.jar` `v1.7.4` under `~/.cache/padraw-tla/`, verifies its SHA-256 checksum, and runs TLC with `-workers 1 -fp 0`.

### 2. Visual statechart and shortest counterexamples

Always read TLC results with the pstack `/statechart` skill, passing:
- spec: `verification/formal/session-lifecycle/SketchSession.tla`
- config: `verification/formal/session-lifecycle/SketchSession.cfg`
- view: `verification/formal/session-lifecycle/SketchSession.view.mjs`

If your shell needs the resolved `JAVA` and `TLA2TOOLS` environment variables for `/statechart`, print them first with:

```sh
eval "$(./verification/formal/session-lifecycle/run-tlc.sh --print-env)"
```

`/statechart` reports every invariant violation as its shortest step-by-step path in plain words, and draws the state transition chart when within budget (or the bug-path subgraph when larger).

## Telling a Real Bug from a Modeling Error

Never weaken an invariant to make TLC pass. When TLC reports a violation:

1. Read the counterexample trace step by step in `SketchSession.tla` and map each action back to its cited Swift file and line range.
2. Replay the exact action sequence in a Swift Testing test against `SketchSessionController` (using `SessionTestRig` + a suspending `RegionCapturer` if capture timing is involved).
3. **If the Swift test reproduces the bad end state:** it is a real bug in `SketchSessionController`. Keep the finding, fix the Swift code (when authorized), add the regression test, update `SketchSession.tla` to reflect the fix, and rerun TLC.
4. **If the Swift code prevents the step or reaches a valid state:** the model drifted from the code. Fix the model action so it accurately reflects the Swift guard/state update, document the code lines in the TLA+ comment, and rerun TLC.

## Updating the Verification for Intentional Changes

When you intentionally change `SketchSessionController` behavior:

1. Update the corresponding action(s) in `SketchSession.tla` and keep each `@MainActor` segment between `await` points as its own atomic action.
2. Update `SketchSession.view.mjs` if new phases or user-visible actions were added.
3. Prove any new or modified invariant can fail by temporarily breaking the guard on a scratch edit and confirming TLC catches it, then revert the scratch edit.
4. Run `./verification/formal/session-lifecycle/run-tlc.sh` and inspect with `/statechart`.
5. Update the **Sync commit** and covered function list in this file once the code change is committed.

## Scope, Bounds, and Verification Baseline

- **Model bound:** `MaxToken = 3` (explores 844 distinct states across 3,680 generated states at sync commit `9e41e3a`, covering multi-round preemption, re-entrant hotkey presses while wheel is open, `.deviceConnected` updates under an overlaid wheel, region capture cancellation & permission failure, stale callbacks, crop toggling, archive saving, resume, discard, and close).
- **Baseline status at `9e41e3a`:** All 9 checked rules hold (`TypeOK`, `StageMatchesPhase`, `MarkupLifecycleConsistent`, `NoOrphanWheelInDrawing`, `NoGhostOverlayOnResume`, `ArchiveIdempotency`, `ClipboardSnapshotDiscipline`, `ConnectedStateConsistent`, `NoDeadlock`).
- **What is not covered:** pixel rendering/auto-crop math (`ImageStudio`), private ObjC runtime calls & KVO bridge (`ContinuityBridge`), real iPad Wi-Fi/Bluetooth Continuity transport timing, `LaunchWheelUI` gesture/window lifecycle, `StagePanel.hideAfterDiscardFeedback()` async visual hold timing, `RegionCapturer` Screen Recording TCC preflight, and `SettingsStore` UserDefaults persistence.
- **Historical findings caught and fixed at `0ca89dd`:**
  1. `StageMatchesPhase` (4-step trace): blank sheet -> hotkey opens wheel -> pick region capture -> cancel capture previously left a ghost Stage panel because `startSession` checked `isStageVisiblePhase(.pickingOrigin)`. Fixed via explicit `isStageVisible` + `hideStageIfVisible()`.
  2. `NoOrphanWheelInDrawing` (3-step trace): region capture -> hotkey opens wheel -> capture completes previously entered `.drawing` without dismissing the wheel. Fixed via `cancelWheelSelection()` on drawing entry, capture cancel, and failure.
