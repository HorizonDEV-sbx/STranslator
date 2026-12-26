#!/usr/bin/env python3
"""Controlla che ogni lingua abbia tutti i testi usati nel codice, con gli stessi segnaposto."""
import glob, os, plistlib, re, subprocess, sys

root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
keys = []
for source in sorted(glob.glob(f"{root}/Sources/*.swift")):
    for key in re.findall(r'\bL\("((?:[^"\\]|\\.)*)"', open(source, encoding="utf-8").read()):
        if key not in keys:
            keys.append(key)
if "--keys" in sys.argv:
    print("\n".join(keys))
    sys.exit()

codes = [c for c in re.findall(r'\("([\w-]+)", "[^"]+"\)', open(f"{root}/Sources/Localization.swift", encoding="utf-8").read()) if c != "it"]
problems = [f"lingua non elencata: {d}" for d in os.listdir(f"{root}/Resources") if d.endswith(".lproj") and d[:-6] not in codes]
for code in codes:
    file = f"{root}/Resources/{code}.lproj/Localizable.strings"
    table = plistlib.loads(subprocess.run(["plutil", "-convert", "xml1", "-o", "-", file], check=True, capture_output=True).stdout)
    problems += [f"{code}: manca «{k}»" for k in keys if not table.get(k)]
    problems += [f"{code}: non più usato «{k}»" for k in table if k not in keys]
    problems += [f"{code}: segnaposto diversi in «{k}»" for k in keys if k in table and table[k].count("%@") != k.count("%@")]
    problems += [f"{code}: «%» isolato in «{k}»" for k in table if "%" in table[k].replace("%@", "")]
print("\n".join(problems) or f"ok: {len(keys)} testi completi in {len(codes) + 1} lingue")
sys.exit(bool(problems))
