#!/usr/bin/env python3
"""Structural repository guardrails for Padraw.

Run directly (`./scripts/lint-repo.sh`) or via `./scripts/check.sh`.
Every check targets a recurring mistake class observed in this repository and
prints the exact file, line, and supported replacement.
"""

from __future__ import annotations

import hashlib
import pathlib
import re
import subprocess
import sys

REPO_ROOT = pathlib.Path(__file__).resolve().parents[1]
PACKAGE_SWIFT = REPO_ROOT / "Packages" / "PadrawKit" / "Package.swift"
LAYER1_MODULES = frozenset(
    {"ImageStudio", "SystemIO", "ContinuityBridge", "LaunchWheelUI", "StageUI", "SettingsUI"}
)
FORBIDDEN_LAYER1_DEPS = LAYER1_MODULES | {"PadrawSession"}

errors: list[str] = []


def add_error(rule: str, path: pathlib.Path, line: int | None, message: str) -> None:
    rel = path.relative_to(REPO_ROOT)
    loc = f"{rel}:{line}" if line is not None else str(rel)
    errors.append(f"[{rule}] {loc}: {message}")


def strip_line_comments(line: str) -> str:
    idx = line.find("//")
    return line if idx == -1 else line[:idx]


def check_package_swift() -> None:
    text = PACKAGE_SWIFT.read_text(encoding="utf-8")
    # Extract .target(...) and .testTarget(...) blocks
    target_pattern = re.compile(r"\.(target|testTarget)\s*\((.*?)\n\s*\)", re.DOTALL)
    seen_names: dict[str, int] = {}

    for match in target_pattern.finditer(text):
        kind = match.group(1)
        body = match.group(2)
        start_line = text.count("\n", 0, match.start()) + 1

        name_match = re.search(r'name:\s*"([^"]+)"', body)
        if not name_match:
            continue
        name = name_match.group(1)
        if name in seen_names:
            add_error(
                "unique-targets",
                PACKAGE_SWIFT,
                start_line,
                f"duplicate SPM target '{name}' (first declared at line {seen_names[name]}). Remove the duplicate target block.",
            )
        else:
            seen_names[name] = start_line

        if kind == "target" and name in LAYER1_MODULES:
            deps_match = re.search(r"dependencies:\s*\[([^\]]*)\]", body, re.DOTALL)
            if deps_match:
                deps = re.findall(r'"([^"]+)"', deps_match.group(1))
                illegal = [d for d in deps if d in FORBIDDEN_LAYER1_DEPS]
                if illegal:
                    add_error(
                        "layer1-isolation",
                        PACKAGE_SWIFT,
                        start_line,
                        f"Layer 1 module '{name}' must not depend on {illegal}. Depend only on Layer 0 modules (PadrawModels, PadrawDesign) and wire cross-module coordination in PadrawSession or PadrawMac.",
                    )


def check_appkit_window_invariants() -> None:
    stage_panel = REPO_ROOT / "Packages" / "PadrawKit" / "Sources" / "StageUI" / "Window" / "StagePanel.swift"
    if not stage_panel.exists():
        add_error(
            "appkit-window-invariants",
            stage_panel,
            None,
            "StagePanel.swift not found at expected path; update scripts/lint-repo.sh if moved.",
        )
    else:
        for lineno, raw in enumerate(stage_panel.read_text(encoding="utf-8").splitlines(), 1):
            code = strip_line_comments(raw)
            if ".resizable" in code:
                add_error(
                    "appkit-window-invariants",
                    stage_panel,
                    lineno,
                    "StagePanel must omit `.resizable` from styleMask so macOS WindowServer never hijacks outer-edge resize or double-click reset; StageResizeContainerView owns all 8-way resizing.",
                )
            if "animator().setFrame" in code:
                add_error(
                    "appkit-window-invariants",
                    stage_panel,
                    lineno,
                    "Do not call `.animator().setFrame(...)` on StagePanel (causes AX/user drag snap-back). Animate via contentView layer transforms or coordinated NSAnimationContext instead.",
                )

    popover_candidates = sorted((REPO_ROOT / "PadrawMac").glob("*Popover*.swift")) + sorted(
        (REPO_ROOT / "Packages" / "PadrawKit" / "Sources" / "SettingsUI").rglob("*Popover*.swift")
    )
    for popover_file in popover_candidates:
        for lineno, raw in enumerate(popover_file.read_text(encoding="utf-8").splitlines(), 1):
            code = strip_line_comments(raw)
            if "setFrame(" in code or "setContentSize(" in code:
                add_error(
                    "appkit-window-invariants",
                    popover_file,
                    lineno,
                    "Do not mutate MenuBarExtra window frames via setFrame/setContentSize (breaks HotkeyRecorderView focus and closes the popover). Touch only `window.appearance` as in ObsidianPopoverWindowAppearance.",
                )


def check_localized_public_errors() -> None:
    enum_re = re.compile(r"\bpublic\s+(?:nonisolated\s+)?enum\s+([A-Za-z0-9_]*Error)\s*:\s*([^{]+)\{")
    for swift_file in sorted((REPO_ROOT / "Packages" / "PadrawKit" / "Sources").rglob("*.swift")):
        text = swift_file.read_text(encoding="utf-8")
        for match in enum_re.finditer(text):
            name = match.group(1)
            conformances = match.group(2)
            lineno = text.count("\n", 0, match.start()) + 1
            if "LocalizedError" not in conformances:
                add_error(
                    "localized-public-errors",
                    swift_file,
                    lineno,
                    f"public error enum '{name}' must conform to `LocalizedError` with user-facing `errorDescription` so raw Swift/NSError strings never leak into Stage or Popover UI.",
                )


def check_accessible_hidden_label_toggles() -> None:
    roots = [REPO_ROOT / "PadrawMac", REPO_ROOT / "Packages" / "PadrawKit" / "Sources"]
    for root in roots:
        for swift_file in sorted(root.rglob("*.swift")):
            lines = swift_file.read_text(encoding="utf-8").splitlines()
            for idx, raw in enumerate(lines):
                code = strip_line_comments(raw)
                if 'Toggle("",' in code or 'Toggle("")' in code:
                    window = "\n".join(strip_line_comments(l) for l in lines[idx : idx + 9])
                    if ".accessibilityLabel(" not in window:
                        add_error(
                            "accessible-hidden-label-toggles",
                            swift_file,
                            idx + 1,
                            'Empty-title `Toggle("", ...)` must attach `.accessibilityLabel("...")` so VoiceOver and `control-padraw click --name` can toggle the switch.',
                        )


TLA_VERIFIED_SESSION_FILES = (
    "Packages/PadrawKit/Sources/PadrawSession/SessionState.swift",
    "Packages/PadrawKit/Sources/PadrawSession/SketchSessionController.swift",
    "Packages/PadrawKit/Sources/PadrawSession/SketchSessionController+RoundLifecycle.swift",
    "Packages/PadrawKit/Sources/PadrawSession/SketchSessionController+StageActions.swift",
)
MAX_SOURCE_FILE_LINES = 600
MAX_TEST_FILE_LINES = 900


def padraw_session_fingerprint() -> str:
    hasher = hashlib.sha256()
    for rel in sorted(TLA_VERIFIED_SESSION_FILES):
        swift_file = REPO_ROOT / rel
        if not swift_file.exists():
            add_error(
                "formal-verification-sync",
                swift_file,
                None,
                "TLA+-verified PadrawSession file is missing; update TLA_VERIFIED_SESSION_FILES in scripts/lint-repo.sh and SketchSession.tla.",
            )
            continue
        hasher.update(rel.encode("utf-8"))
        hasher.update(b"\0")
        hasher.update(swift_file.read_bytes())
        hasher.update(b"\0")
    return hasher.hexdigest()[:16]


def check_formal_verification_sync() -> None:
    skill_md = REPO_ROOT / ".claude" / "skills" / "session-lifecycle" / "SKILL.md"
    if not skill_md.exists():
        return
    content = skill_md.read_text(encoding="utf-8")
    current_fp = padraw_session_fingerprint()
    m = re.search(r"\*\*Sync fingerprint:\*\*\s*`([0-9a-f]{16})`", content)
    if not m:
        add_error(
            "formal-verification-sync",
            skill_md,
            None,
            f"missing `**Sync fingerprint:** \\`{current_fp}\\`` record in session-lifecycle/SKILL.md (content-based fingerprint survives squash-merges and shallow clones).",
        )
        return
    recorded_fp = m.group(1)
    if recorded_fp != current_fp:
        add_error(
            "formal-verification-sync",
            skill_md,
            None,
            f"PadrawSession content fingerprint changed ({recorded_fp} -> {current_fp}). Update verification/formal/session-lifecycle/SketchSession.tla, run ./verification/formal/session-lifecycle/run-tlc.sh, and set `**Sync fingerprint:** \\`{current_fp}\\`` in .claude/skills/session-lifecycle/SKILL.md.",
        )


def check_forced_dark_surfaces() -> None:
    required_dark_surfaces = [
        REPO_ROOT / "Packages" / "PadrawKit" / "Sources" / "StageUI" / "Window" / "StagePanel.swift",
        REPO_ROOT / "Packages" / "PadrawKit" / "Sources" / "LaunchWheelUI" / "Window" / "LaunchWheelPanel.swift",
        REPO_ROOT / "Packages" / "PadrawKit" / "Sources" / "SettingsUI" / "SettingsPopoverView.swift",
    ]
    for swift_file in required_dark_surfaces:
        if not swift_file.exists():
            add_error(
                "forced-dark-surface",
                swift_file,
                None,
                "required dark surface file missing; update scripts/lint-repo.sh if moved.",
            )
            continue
        code_lines = [strip_line_comments(l) for l in swift_file.read_text(encoding="utf-8").splitlines()]
        if not any("NSAppearance(named: .darkAqua)" in line for line in code_lines):
            add_error(
                "forced-dark-surface",
                swift_file,
                None,
                "dark glass window surface must set `NSAppearance(named: .darkAqua)` so macOS Light Mode never washes out the obsidian chrome.",
            )


def check_no_tracked_scratch_files() -> None:
    tracked = subprocess.run(
        ["git", "-C", str(REPO_ROOT), "ls-files"],
        text=True,
        capture_output=True,
        check=True,
    )
    for rel in tracked.stdout.splitlines():
        if rel.startswith(".audit/") or rel.endswith(".log"):
            add_error(
                "no-tracked-scratch-files",
                REPO_ROOT / rel,
                None,
                "scratch/audit artifacts must stay untracked (ignored via .gitignore).",
            )


def check_max_file_lines() -> None:
    source_roots = [REPO_ROOT / "PadrawMac", REPO_ROOT / "Packages" / "PadrawKit" / "Sources"]
    for root in source_roots:
        for swift_file in sorted(root.rglob("*.swift")):
            line_count = len(swift_file.read_text(encoding="utf-8").splitlines())
            if line_count > MAX_SOURCE_FILE_LINES:
                add_error(
                    "max-file-lines",
                    swift_file,
                    None,
                    f"source file has {line_count} lines (limit {MAX_SOURCE_FILE_LINES}). Split cohesive collaborators into sibling files inside the same module.",
                )

    test_root = REPO_ROOT / "Packages" / "PadrawKit" / "Tests"
    for swift_file in sorted(test_root.rglob("*.swift")):
        line_count = len(swift_file.read_text(encoding="utf-8").splitlines())
        if line_count > MAX_TEST_FILE_LINES:
            add_error(
                "max-file-lines",
                swift_file,
                None,
                f"test file has {line_count} lines (limit {MAX_TEST_FILE_LINES}). Split unrelated suites into separate test files.",
            )


def main() -> int:
    check_package_swift()
    check_appkit_window_invariants()
    check_localized_public_errors()
    check_accessible_hidden_label_toggles()
    check_formal_verification_sync()
    check_forced_dark_surfaces()
    check_no_tracked_scratch_files()
    check_max_file_lines()

    if errors:
        print("Padraw repo lint FAILED:", file=sys.stderr)
        for err in errors:
            print(f"  - {err}", file=sys.stderr)
        return 1
    print(
        "Padraw repo lint PASSED (8 checks: layer1-isolation/unique-targets, appkit-window-invariants, "
        "localized-public-errors, accessible-hidden-label-toggles, formal-verification-sync, "
        "forced-dark-surface, no-tracked-scratch-files, max-file-lines)."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
