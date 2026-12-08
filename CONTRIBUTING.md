# Contributing to Padraw

Padraw uses an **Issue-first, multi-agent-friendly** workflow so multiple contributors or AI agents can work in parallel without stepping on each other.

## 1. End-to-End Workflow

1. **Discuss & File an Issue**
   - Propose bugs, UX improvements, or features as a GitHub Issue first (using `.github/ISSUE_TEMPLATE/task.md`).
   - Use canonical domain terms from [`GLOSSARY.md`](GLOSSARY.md) and flag any conflict with [`docs/adr/`](docs/adr/).
   - Once scoped and confirmed, the issue receives the `ready-for-agent` (or `ready-for-human`) label.

2. **Claim the Issue**
   - Only pick open issues that are **unassigned**, have no open blockers (`blocked_by`), and are labeled `ready-for-agent` (for AI agents) or `ready-for-human`.
   - Claim it before writing code:
     ```sh
     gh issue edit <number> --add-assignee @me --add-label in-progress
     ```

3. **Develop in an Isolated Branch / Worktree**
   - Never commit work directly on `main`.
   - Create a dedicated branch (or git worktree when running parallel agents), e.g.:
     - `feat/issue-<n>-<short-name>`
     - `fix/issue-<n>-<short-name>`
   - Respect module boundaries in [`docs/architecture/codebase-design.md`](docs/architecture/codebase-design.md) (Layer 1 modules in `Packages/PadrawKit/Sources/` stay decoupled).

4. **Verify Before Opening a PR**
   Run every gate that applies to your change:

   | Change Type | Required Verification | Evidence Required |
   | --- | --- | --- |
   | **All code changes** | `./scripts/check.sh` (`scripts/lint-repo.sh` + `swift test` + isolated `xcodebuild` + TLC when cached) | Command pass result |
   | **UI / visual / motion / window behavior** (`LaunchWheelUI`, `StageUI`, `SettingsUI`, `PadrawMac`) | Run `.claude/skills/verify/SKILL.md` on real `Padraw.app` | **Screenshots** if static frames prove it clearly; **short video** if motion, transitions, or continuous interaction (e.g. resizing/dragging) need to be shown. Note whether a physical iPad was connected or Mac-side fallback was used. |
   | **Session state machine / hotkey / preemption / resume / discard** (`PadrawSession`) | Run `.claude/skills/session-lifecycle/SKILL.md` (TLC model check) | TLC pass summary |

   > **Parallel Agent Note (Single-Instance App):** `Padraw.app` is a single-instance menu bar app sharing `⌥Space`, clipboard, and `UserDefaults`. Multiple agents can code and run `swift test` in parallel, but only **one** real-app `/verify` run may execute at a time. Never kill a user-launched `Padraw` instance automatically.

5. **Open a Pull Request**
   - Fill out `.github/PULL_REQUEST_TEMPLATE.md` completely.
   - Include `Closes #<number>` so the issue closes on merge.
   - Attach the required test results and real-machine screenshots/video so the reviewer can verify the visual and behavioral outcome directly.

## 2. Issue Labels

| Label | Meaning |
| --- | --- |
| `needs-triage` | Needs maintainer review |
| `needs-info` | Waiting for clarification |
| `ready-for-agent` | Scoped and ready for an agent to claim |
| `ready-for-human` | Requires human implementation |
| `in-progress` | Claimed and actively being implemented |
| `wontfix` | Will not be actioned |

See also [`docs/agents/issue-tracker.md`](docs/agents/issue-tracker.md) and [`docs/agents/triage-labels.md`](docs/agents/triage-labels.md).
