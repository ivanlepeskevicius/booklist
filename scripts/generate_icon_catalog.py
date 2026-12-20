#!/usr/bin/env python3
"""Generates the folder icon picker's data from Tabler icons and Unicode emoji.

  * Symbols — Tabler (https://tabler.io/icons, MIT) as SF Symbol templates made by Open Symbols
    (https://opensymbols.dev). Trimmed to the outline icons without the crossed-out "-off"
    variants and brand logos (~4,300). Each becomes a symbol set in
    booklist/Assets.xcassets/Tabler/ (drawn with `Image("Tabler/<name>")`), listed in
    IconCatalog.json by Tabler's own categories, with Tabler's tags as search keywords.
  * Emoji — from the official Unicode emoji-test.txt: fully-qualified emoji grouped like
    the system picker, with names for search. Skin-tone variants are skipped.

Inputs (download into an empty folder of their own, then pass the paths):
  * https://github.com/OrchardKit/open-symbols/releases/latest → tabler.zip (unzip it)
  * https://unpkg.com/@tabler/icons@<version>/icons.json — the version Open Symbols' tabler/README.md names

    python3 -I scripts/generate_icon_catalog.py <unzipped>/tabler/symbols <path>/icons.json
"""
import json
import pathlib
import re
import shutil
import sys
import urllib.request

EMOJI_VERSION = "16.0"           # newest Unicode emoji release fully supported by macOS 26

ROOT = pathlib.Path(__file__).resolve().parent.parent / "booklist"
OUTPUT = ROOT / "Resources" / "IconCatalog.json"
ASSETS = ROOT / "Assets.xcassets" / "Tabler"

# Everyday subjects first; technical ones (system, letters, numbers…) at the end.
CATEGORY_ORDER = [
    "E-commerce", "Food", "Buildings", "Nature", "Animals", "Laundry", "Sport", "Health",
    "Vehicles", "Map", "Weather", "Media", "Games", "Photography", "Design", "Document",
    "Communication", "Mood", "Gestures", "Devices", "Computers", "Currencies", "Charts",
    "Electrical", "Development", "Database", "Version control", "Extensions", "System",
    "Badges", "Symbols", "Shapes", "Arrows", "Math", "Logic", "Text", "Letters", "Numbers",
    "Gender", "Zodiac",
]

SYMBOLSET_CONTENTS = {"info": {"author": "xcode", "version": 1}}


def is_kept(name):
    return not name.endswith("-off") and not name.startswith("brand-")


def build_symbols(symbols_dir, meta):
    names = [n for n in meta if is_kept(n) and (symbols_dir / f"{n}.svg").exists()]
    by_category = {}
    for name in sorted(names):
        by_category.setdefault(meta[name].get("category") or "Other", []).append(name)
    order = CATEGORY_ORDER + sorted(set(by_category) - set(CATEGORY_ORDER))
    sections = [{"title": c, "items": by_category[c]} for c in order if c in by_category]
    keywords = {}
    for name in names:
        # Tags repeat the name's own words and include bare numbers; keep the descriptive ones.
        own = set(name.split("-"))
        tags = [str(t).lower() for t in meta[name].get("tags", []) if isinstance(t, str)]
        keywords[name] = [t for t in dict.fromkeys(tags) if t not in own and not t.isdigit()]
    return names, sections, keywords


def write_assets(symbols_dir, names):
    if ASSETS.exists():
        shutil.rmtree(ASSETS)
    ASSETS.mkdir(parents=True)
    (ASSETS / "Contents.json").write_text(json.dumps(
        {"info": {"author": "xcode", "version": 1}, "properties": {"provides-namespace": True}}, indent=2))
    for name in names:
        folder = ASSETS / f"{name}.symbolset"
        folder.mkdir()
        shutil.copyfile(symbols_dir / f"{name}.svg", folder / f"{name}.svg")
        contents = dict(SYMBOLSET_CONTENTS, symbols=[{"filename": f"{name}.svg", "idiom": "universal"}])
        (folder / "Contents.json").write_text(json.dumps(contents, indent=2))


def build_emoji():
    url = f"https://unicode.org/Public/emoji/{EMOJI_VERSION}/emoji-test.txt"
    text = urllib.request.urlopen(url, timeout=30).read().decode("utf-8")
    groups, current = [], None
    line_re = re.compile(r"^[0-9A-F ]+;\s*fully-qualified\s*#\s*(\S+)\s+E[\d.]+\s+(.+)$")
    for line in text.splitlines():
        if line.startswith("# group:"):
            title = line.split(":", 1)[1].strip()
            current = None if title == "Component" else {"title": title, "items": []}
            if current:
                groups.append(current)
            continue
        match = line_re.match(line)
        if current is None or not match:
            continue
        emoji, name = match.groups()
        if "skin tone" in name:
            continue
        current["items"].append({"emoji": emoji, "name": name})
    return [g for g in groups if g["items"]]


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    symbols_dir = pathlib.Path(sys.argv[1])
    meta = json.loads(pathlib.Path(sys.argv[2]).read_text())
    names, sections, keywords = build_symbols(symbols_dir, meta)
    write_assets(symbols_dir, names)
    emoji = build_emoji()
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(json.dumps(
        {"symbolSections": sections, "symbolKeywords": keywords, "emojiSections": emoji},
        ensure_ascii=False, separators=(",", ":"),
    ))
    emoji_count = sum(len(g["items"]) for g in emoji)
    print(f"Wrote {OUTPUT} — {len(names)} Tabler symbols in {len(sections)} categories, "
          f"{emoji_count} emoji in {len(emoji)} groups; symbol sets in {ASSETS}")


if __name__ == "__main__":
    main()
