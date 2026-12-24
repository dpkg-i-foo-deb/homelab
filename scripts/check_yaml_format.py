#!/usr/bin/env python3
"""Agent-internal static YAML formatting check (zero secrets, no external deps).

Checks modified YAML files (or explicit paths / --all) for:
  - missing trailing newline
  - extra trailing blank lines at EOF
  - trailing spaces or tabs
  - tab characters

Usage:
  ./scripts/check_yaml_format.py [base_ref]     # default: diff against origin/main
  ./scripts/check_yaml_format.py --all          # check all tracked *.yml/*.yaml
  ./scripts/check_yaml_format.py path/to/a.yml  # check explicit files
"""

import pathlib
import subprocess
import sys


def list_files(args: list[str]) -> list[pathlib.Path]:
    if not args:
        base = "origin/main"
        out = subprocess.check_output(
            ["git", "diff", "--name-only", f"{base}...HEAD"], text=True
        )
        return [
            pathlib.Path(f)
            for f in out.splitlines()
            if f.endswith((".yml", ".yaml"))
        ]
    if args == ["--all"]:
        out = subprocess.check_output(
            ["git", "ls-files", "*.yml", "*.yaml"], text=True
        )
        return [pathlib.Path(f) for f in out.splitlines()]
    if len(args) == 1 and not pathlib.Path(args[0]).exists():
        base = args[0]
        out = subprocess.check_output(
            ["git", "diff", "--name-only", f"{base}...HEAD"], text=True
        )
        return [
            pathlib.Path(f)
            for f in out.splitlines()
            if f.endswith((".yml", ".yaml"))
        ]
    return [pathlib.Path(a) for a in args if a.endswith((".yml", ".yaml"))]


def check_file(path: pathlib.Path) -> list[str]:
    txt = path.read_text(encoding="utf-8")
    issues: list[str] = []
    if not txt.endswith("\n"):
        issues.append("missing trailing newline")
    elif txt.endswith("\n\n"):
        extra = len(txt) - len(txt.rstrip("\n"))
        issues.append(f"extra trailing blank lines ({extra} newlines at EOF)")
    for idx, line in enumerate(txt.splitlines(), 1):
        if line.endswith((" ", "\t")):
            issues.append(f"trailing whitespace on line {idx}")
        if "\t" in line:
            issues.append(f"tab character on line {idx}")
    return issues


def main() -> int:
    files = list_files(sys.argv[1:])
    bad = 0
    for path in files:
        if not path.is_file():
            continue
        issues = check_file(path)
        if issues:
            print(f"{path}: {', '.join(issues)}")
            bad += 1
    if bad:
        print(f"FAILED: {bad} YAML file(s) with formatting issues.")
        return 1
    print(f"OK: {len(files)} YAML file(s) checked, zero formatting issues.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
