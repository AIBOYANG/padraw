# Padraw

## Working Rules (Issue -> Claim -> Worktree -> Verify -> PR)

All non-trivial code changes follow the workflow in `CONTRIBUTING.md`:

1. **Issue first**: Do not start implementing a feature or bug fix without an approved GitHub Issue (`ready-for-agent`), unless the user explicitly asks for an immediate local edit.
2. **Claim before coding**: Before writing code for an issue, verify it has no assignee and no open `blocked_by` dependencies, then claim it:
   - `gh issue edit <n> --add-assignee @me --add-label in-progress`
3. **Isolate work**: Never implement directly on `main`. Use a dedicated branch / git worktree per issue (e.g. `feat/issue-<n>-<slug>` or `fix/issue-<n>-<slug>`).
4. **Respect domain & architecture boundaries**:
   - Use terms from `GLOSSARY.md` and check `docs/adr/` + `docs/architecture/codebase-design.md`.
   - Keep Layer 1 modules in `Packages/PadrawKit/Sources/` free of horizontal dependencies.
5. **Verify before opening a PR** (run all applicable gates):
   - **Always**: `./scripts/check.sh` (structural lint `./scripts/lint-repo.sh` + `swift test` + isolated `xcodebuild` with LaunchServices cleanup + TLC when cached).
   - **UI / visual / animation / window behavior changes**: Run the project `verify` skill (`.claude/skills/verify/SKILL.md`) against the real built `Padraw.app` and collect proof artifacts. Provide **screenshots** when static frames clearly show the result, or a **short screen recording (video)** when motion, transitions, or continuous interaction (such as dragging/resizing) need to be proved. Always state whether a physical iPad was connected or Mac-side fallback was exercised.
   - **Session lifecycle / hotkey / preemption / resume / discard changes (`PadrawSession`)**: Run the project `session-lifecycle` skill (`.claude/skills/session-lifecycle/SKILL.md`) to verify the TLA+ model with TLC.
   - **Single-instance rule for `/verify`**: `Padraw.app` shares global hotkey `⌥Space`, clipboard, and `UserDefaults`. Parallel agents may edit code and run `swift test` concurrently, but only **one** `/verify` run may execute at a time (never kill a user-launched Padraw instance automatically).
6. **PR checklist**: Link the issue (`Closes #<n>`), summarize changes, list every verification gate run and its result, and attach screenshots/video proof when applicable.

## Enforcement Rule Table

Every recurring mistake class in this repository is paired with its enforcer. If a rule is violated again and its enforcer is "Judgment / PR review", promote it to a script, type, or test in the same change.

| Rule | Mistake Class Prevented | Enforced By |
| --- | --- | --- |
| Keep Layer 1 modules free of horizontal deps & duplicate targets | Layer 1 import leaks & SPM auto-merge duplicates (PR #20) | `scripts/lint-repo.sh` (`layer1-isolation`, `unique-targets`) via `scripts/check.sh` |
| Keep production Swift files ≤ 600 lines and test files ≤ 900 lines | Monolithic UI/test files hurting AI navigation and parallel multi-agent edits | `scripts/lint-repo.sh` (`max-file-lines`) via `scripts/check.sh` |
| Keep test-only `Simulated*` adapters in `PadrawTestSupport` (never in shipped `PadrawKit` products) | Shipping test doubles in release binaries & duplicating fixtures across test suites | `Packages/PadrawKit/Package.swift` target graph + `scripts/check.sh` |
| Omit `.resizable` & `.animator().setFrame` in `StagePanel`; never mutate `MenuBarExtra` frames | WindowServer resize hijack, AX snap-back, HotkeyRecorder popover collapse | `scripts/lint-repo.sh` (`appkit-window-invariants`) via `scripts/check.sh` |
| Set `NSAppearance(named: .darkAqua)` on `StagePanel`, `LaunchWheelPanel`, and `SettingsPopoverView` | Dark glass chrome washing out to gray under macOS Light Mode | `scripts/lint-repo.sh` (`forced-dark-surface`) via `scripts/check.sh` |
| Every `public enum *Error` conforms to `LocalizedError` | Raw Swift/NSError strings leaking to Stage / Popover UI | `scripts/lint-repo.sh` (`localized-public-errors`) via `scripts/check.sh` |
| Empty-title `Toggle("", ...)` must set `.accessibilityLabel(...)` | Unclickable switches in VoiceOver and `control-padraw` | `scripts/lint-repo.sh` (`accessible-hidden-label-toggles`) via `scripts/check.sh` |
| Keep `SketchSession.tla` in sync when TLA+-verified `PadrawSession` state files change | Formal verification silently proving stale code or breaking after squash-merges | `scripts/lint-repo.sh` (`formal-verification-sync` SHA-256 over the 4 verified files) + `run-tlc.sh` via `scripts/check.sh` |
| Keep `.audit/` and `*.log` scratch trails untracked | Multi-agent scratch clutter polluting `git status` and PR diffs | `.gitignore` + `scripts/lint-repo.sh` (`no-tracked-scratch-files`) via `scripts/check.sh` |
| Isolate throwaway `xcodebuild` outputs & unregister from LaunchServices | Stale ad-hoc `DerivedData` / `/tmp` copies hijacking Screen Recording TCC | `scripts/check.sh` (`-derivedDataPath` + `lsregister -u` trap) + `control-padraw` |
| Install user-testable builds via `scripts/install-local-app.sh` to `/Applications/Padraw.app`, never `/tmp` | LaunchServices ignoring `/tmp` (`OSStatus -10814`) & breaking TCC approval | `scripts/install-local-app.sh` (atomic install + stale copy `lsregister -u` + `NSWorkspace` assertion) |
| Never kill a user-launched `Padraw.app` during verification | Disrupting user's live session / hotkey / clipboard | `control-padraw launch` (refuses with exit code `2`) & `scripts/install-local-app.sh` (refuses without `--restart`) |
| Prefer minimal diff & real-app test over multi-round speculative self-review | Bloat and UX regressions from untested theoretical reviews ("review v17") | Judgment / PR review (`verify` live proof required before PR; 3-round circuit breaker in `~/.claude/skills/poteto-mode`) |

## Agent skills

### Issue tracker

GitHub Issues via `gh` CLI (resolved from the configured `git remote`). See `docs/agents/issue-tracker.md`.

### Triage labels

Standard five triage labels (`needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`), plus `in-progress` while actively claimed. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context repo (`GLOSSARY.md` and `docs/adr/` at repo root). See `docs/agents/domain.md`.

### Project verification skills

- `.claude/skills/verify/SKILL.md` — Real macOS app end-to-end verification & proof capture.
- `.claude/skills/session-lifecycle/SKILL.md` — TLC formal verification for `SketchSessionController`.
