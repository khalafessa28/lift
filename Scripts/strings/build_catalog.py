#!/usr/bin/env python3
"""Rebuild Resources/Localizable.xcstrings from the compiler's extracted strings + Scripts/strings/ar.json.

1. Build once so the compiler writes *.stringsdata (SWIFT_EMIT_LOC_STRINGS = YES):
       xcodebuild -project Lift.xcodeproj -scheme Lift -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
                  -derivedDataPath build/DerivedData build
2. Run from the repo root:   python3 -I Scripts/strings/build_catalog.py
Keys without an Arabic translation are listed and the script exits with status 1.
"""
import glob
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
AR = json.loads((ROOT / "Scripts" / "strings" / "ar.json").read_text(encoding="utf-8"))
OUT = ROOT / "Resources" / "Localizable.xcstrings"
PATTERN = str(ROOT / "build" / "DerivedData" / "Build" / "Intermediates.noindex" / "Lift.build" / "**" / "*.stringsdata")

keys = set()
for path in glob.glob(PATTERN, recursive=True):
    data = json.loads(pathlib.Path(path).read_text(encoding="utf-8"))
    for table, items in data.get("tables", {}).items():
        if table == "Localizable":
            keys.update(item["key"] for item in items)
keys.discard("")

if not keys:
    sys.exit("No extracted strings found — build the app first.")

strings = {}
missing = []
for key in sorted(keys):
    entry = {}
    if key in AR:
        entry["localizations"] = {"ar": {"stringUnit": {"state": "translated", "value": AR[key]}}}
    else:
        missing.append(key)
    strings[key] = entry

OUT.write_text(json.dumps({"sourceLanguage": "en", "strings": strings, "version": "1.0"},
                          ensure_ascii=False, indent=2, sort_keys=True) + "\n", encoding="utf-8")
unused = sorted(set(AR) - keys)
print(f"{len(keys)} keys, {len(keys) - len(missing)} translated → {OUT.relative_to(ROOT)}")
if unused:
    print("Unused translations:", *unused, sep="\n  ")
if missing:
    print("Missing Arabic:", *missing, sep="\n  ")
    sys.exit(1)
