#!/usr/bin/env python3
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
"""Checks that every L("…") text has one English translation, and only those,
and that the commands that the two READMEs, which are the help, name are there."""
import re
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
STRING = r'"((?:[^"\\]|\\.)*)"'
SPECIFIER = re.compile(r"%(?:ld|@|\.\d+f)")

used = set()
for file in (ROOT / "app/Sources").rglob("*.swift"):
    used.update(re.findall(r"\bL\(\s*" + STRING, file.read_text("utf-8")))
table = (ROOT / "resources/en.lproj/Localizable.strings").read_text("utf-8")
pairs = re.findall(STRING + r"\s*=\s*" + STRING + ";", table)
english = dict(pairs)

problems = [f"missing: {key}" for key in sorted(used - english.keys())]
problems += [f"twice: {key}" for key, count in Counter(key for key, _ in pairs).items() if count > 1]
problems += [f"unused: {key}" for key in sorted(english.keys() - used)]
problems += [f"specifiers differ: {k}" for k, v in english.items() if SPECIFIER.findall(k) != SPECIFIER.findall(v)]

# **File > Export…** in README.md, in the languages of the app. macOS itself names the menus.
MACOS = {"File", "View", "Edit", "Window", "Help", "Dosya", "Görünüm", "Düzen", "Pencere", "Yardım", "Gümüşay"}
for readme, texts in (("README.md", set(english.values())), ("README.tr.md", english.keys())):
    for path in re.findall(r"\*\*([^*\n]+ > [^*\n]+)\*\*", (ROOT / readme).read_text("utf-8")):
        names = path.split(" > ")
        if names[0] not in ("System Settings", "Sistem Ayarları"):
            problems += [f"{readme}: no command “{name}” ({path})" for name in names if name not in texts and name not in MACOS]
sys.stdout.reconfigure(encoding="utf-8")
print("\n".join(problems) or f"{len(used)} texts OK")
sys.exit(bool(problems))
