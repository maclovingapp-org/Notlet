#!/usr/bin/env python3
"""Builds Notlet's String Catalogs (.xcstrings) from an Xcode localization export plus the
per-language translation tables in Localization/<lang>.json (English source → translation).

Usage:
  xcodebuild -exportLocalizations -project Notlet.xcodeproj -scheme Notlet \
      -localizationPath /tmp/notlet-loc -exportLanguage en
  Scripts/build_string_catalogs.py "/tmp/notlet-loc/en.xcloc/Localized Contents/en.xliff"

Strings without a translation are left for Xcode to flag as "needs translation".
"""
import json, os, re, sys
import xml.etree.ElementTree as ET

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LANGS = ["be", "de", "es", "fr", "it", "ja", "ko", "pl", "pt-BR", "ru", "uk", "zh-Hans"]
NS = "{urn:oasis:names:tc:xliff:document:1.2}"
SPEC = re.compile(r"%(\d+\$)?(@|lld|ld|d|%)")

APP_SHORTCUT_PHRASES = [
    "Show ${applicationName}", "Open ${applicationName}", "Add to ${applicationName}",
    "Append to ${applicationName}", "Get my ${applicationName} note", "Read ${applicationName}",
    "Capture a screenshot with ${applicationName}", "Screenshot to ${applicationName}",
]

def load_translations():
    tables = {}
    for lang in LANGS:
        with open(os.path.join(ROOT, "Localization", f"{lang}.json"), encoding="utf-8") as f:
            tables[lang] = json.load(f)
    return tables

def specs(s):
    return sorted(m.group(2) for m in SPEC.finditer(s))

def entry(source, comment, tables, key_source=None):
    locs = {}
    for lang, table in tables.items():
        value = table.get(source)
        if value is None or specs(value) != specs(source):
            continue
        locs[lang] = {"stringUnit": {"state": "translated", "value": value}}
    e = {"extractionState": "manual", "localizations": locs}
    if comment:
        e["comment"] = comment
    return e

def write(path, strings):
    catalog = {"sourceLanguage": "en", "strings": dict(sorted(strings.items())), "version": "1.0"}
    with open(os.path.join(ROOT, path), "w", encoding="utf-8") as f:
        json.dump(catalog, f, ensure_ascii=False, indent=2, sort_keys=False)
        f.write("\n")
    print(f"wrote {path}: {len(strings)} strings")

def main(xliff):
    tables = load_translations()
    tree = ET.parse(xliff)
    files = {}
    for f in tree.getroot().iter(NS + "file"):
        units = []
        for u in f.iter(NS + "trans-unit"):
            src = u.find(NS + "source").text or ""
            note = u.find(NS + "note")
            units.append((u.get("id"), src, note.text if note is not None else ""))
        files[f.get("original")] = units

    for original, units in files.items():
        if original.endswith("AppShortcuts.xcstrings"):
            continue
        strings = {}
        for key, src, note in units:
            if not src.strip():
                continue
            comment = note if note and note != "No comment provided by engineer." else None
            e = entry(src, comment, tables)
            if key != src:
                # Keyed entries (Info.plist keys) need the English value spelled out.
                e["localizations"]["en"] = {"stringUnit": {"state": "translated", "value": src}}
            strings[key] = e
        write(original, strings)

    # App Shortcuts phrases (the export only lists a subset; write them all).
    write("Notlet/Resources/AppShortcuts.xcstrings", {p: entry(p, None, tables) for p in APP_SHORTCUT_PHRASES})

    # Services menu title ("Add to Notlet" in every app's Services menu).
    write("Notlet/Resources/ServicesMenu.xcstrings", {"Add to Notlet": entry("Add to Notlet", "Services menu item", tables)})

if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(sys.argv[1])
