#!/usr/bin/env python3
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
"""Checks that the presets of the effects use settings that the engine has,
with values that it takes, and that the app has a name for every setting."""

import re
import sys
from pathlib import Path

root = Path(__file__).parent.parent
engine = (root / "engine/src/effects.cpp").read_text(encoding="utf-8")
app = (root / "app/Sources/GumusayCore/EffectSettings.swift").read_text(encoding="utf-8")
plugins = (root / "app/Sources/GumusayCore/Plugin.swift").read_text(encoding="utf-8")

numbers = {"lowest": 20.0, "highest": 20000.0, "notes.size() - 1.0": 10.0}
effects, usuals = {}, {}
for part in re.split(r"static constexpr auto \*id = ", engine)[1:]:
    name = re.match(r'"([^"]+)"', part)[1]
    effects[name] = {
        setting: [numbers.get(value) if value in numbers else float(value) for value in (low, high)]
        for setting, low, high in re.findall(r'\{ "(\w+)", "[^"]+", ([^,]+), ([^,]+), [^,]+, Scale::', part)
    }
    usuals[name] = {
        setting: numbers[value] if value in numbers else float(value)
        for setting, value in re.findall(r'\{ "(\w+)", "[^"]+", [^,]+, [^,]+, ([^,]+), Scale::', part)
    }

problems = []
if len(effects) != 14 or not all(effects.values()):
    problems.append(f"the settings in effects.cpp cannot be read: {effects}")
problems += [f"Plugin.swift has no name for {effect}" for effect in effects if f'case "{effect}": L(' not in plugins]
names = set(re.findall(r'case "(\w+)": L\(', app))
instruments = re.findall(r'\{ "(\w+)", "[^"]+", [^,]+, [^,]+, [^,]+, Scale::', "".join((root / f"engine/src/{name}.cpp").read_text(encoding="utf-8") for name in ("instruments", "sampler")))
# The hand drums have six levels of their own.
hands = re.search(r'drumGroups> groups \{(.*?)\} \};', (root / "engine/src/instruments.cpp").read_text(encoding="utf-8"), re.S)
instruments += re.findall(r'\{ "(\w+)", "', hands[1]) if hands else []
if len(instruments) != 36:
    problems.append(f"the settings in instruments.cpp and sampler.cpp cannot be read: {instruments}")
for effect, settings in [*effects.items(), ("instruments", instruments)]:
    problems += [f"{effect}: no name for {setting}" for setting in settings if setting not in names]

# The same numbers once more, for other programs.
standard = (root / "app/Sources/GumusayCore/DAWProjectEffects.swift").read_text(encoding="utf-8")
for list_name, effect in ("compressor = [", "Gumusay:compressor"), ("gate = [", "Gumusay:gate"), ("equalizer: [", "Gumusay:eq"):
    part = standard[standard.index("static let " + list_name) :]
    rows = re.findall(r'Setting\("\w+", "(\w+)", "\w+", ([-.\d]+)\.\.\.([-.\d]+), ([-.\d]+)\)', part[: part.index("\n        ]")])
    if not rows:
        problems.append(f"the settings of {effect} in DAWProjectEffects.swift cannot be read")
    for setting, low, high, usual in rows:
        if effects[effect].get(setting) != [float(low), float(high)] or usuals[effect][setting] != float(usual):
            problems.append(f"DAWProjectEffects.swift: {effect} has another {setting}")

count = 0
presets = app[app.index("static func presets") : app.index("/// What a setting is called")]
for part in re.split(r'case (?=")', presets)[1:]:
    effect = re.match(r'"([^"]+)"', part)[1]
    for text in re.findall(r'text: "([^"]+)"', part):
        count += 1
        for entry in text.split(";"):
            setting, value = entry.split("=")
            low, high = effects.get(effect, {}).get(setting, (1, 0))
            if not low <= float(value) <= high:
                problems.append(f"{effect}: {entry} is not possible")
# The ready chains have settings of their own.
chains = (root / "app/Sources/GumusayCore/EffectChain.swift").read_text(encoding="utf-8")
links = re.findall(r'\("([\w-]+)", "([^"]+=[^"]+)"\)', chains)
if len(links) < 50:
    problems.append("the chains in EffectChain.swift cannot be read")
for kind, text in links:
    count += 1
    for entry in text.split(";"):
        setting, value = entry.split("=")
        low, high = effects.get("Gumusay:" + kind, {}).get(setting, (1, 0))
        if not low <= float(value) <= high:
            problems.append(f"a chain with {kind}: {entry} is not possible")
print("\n".join(problems) or f"{count} presets are right.")
sys.exit(bool(problems))
