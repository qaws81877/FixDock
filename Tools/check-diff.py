#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 FixDock contributors
"""Checks on a change, not the tree. Usage: check-diff.py <git diff range>, e.g. origin/main...HEAD"""

import re
import subprocess
import sys

HEADER_LINE = "Copyright (C) 2026 FixDock contributors"


def git(*args):
    return subprocess.run(["git", *args], check=True, capture_output=True, text=True).stdout


def changed_lines(spec, path):
    """New-file line numbers of every hunk (a pure deletion counts at its position)."""
    lines = []
    for start, count in re.findall(r"^@@ -\S+ \+(\d+)(?:,(\d+))? @@", git("diff", "-U0", spec, "--", path), re.M):
        start, count = int(start), int(count or 1)
        lines.extend(range(start, start + max(count, 1)))
    return lines


def main(spec):
    errors = []
    for path in git("diff", "--diff-filter=M", "--name-only", spec, "--", "Sources/*.swift").split():
        with open(path, encoding="utf-8") as handle:
            if HEADER_LINE not in "".join(handle.readlines()[:6]):
                errors.append(f"{path} was modified without the '{HEADER_LINE}' header line")
    if changed := changed_lines(spec, "README.md"):
        with open("README.md", encoding="utf-8") as handle:
            readme = handle.read().splitlines()
        english = readme.index("## English") + 1
        korean = readme.index("## 한국어") + 1
        touched = {"English": any(english <= n < korean for n in changed), "Korean": any(n >= korean for n in changed)}
        if touched["English"] != touched["Korean"]:
            done = [k for k, v in touched.items() if v][0]
            errors.append(f"README.md: the {done} section changed but the other language did not")
    for error in errors:
        print(f"FAIL: {error}", file=sys.stderr)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1]))
