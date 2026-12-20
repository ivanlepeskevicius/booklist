#!/usr/bin/env python3
"""Generates the folder icon picker's data: Tabler icons, hand-picked extras, Unicode emoji.

  * Symbols — Tabler (https://tabler.io/icons, MIT) as SF Symbol templates made by Open Symbols
    (https://opensymbols.dev). Trimmed to the outline icons without the crossed-out "-off"
    variants and brand logos (~4,300). Each becomes a symbol set in
    booklist/Assets.xcassets/Tabler/ (drawn with `Image("Tabler/<name>")`), listed in
    IconCatalog.json by Tabler's own categories, with Tabler's tags as search keywords.
  * Extras — icons Tabler lacks (instruments, music notation, garments, appliances, toys…),
    picked from other Open Symbols sets in scripts/icon_extras.txt, which also defines the
    themed sections shown first (Music, Clothes & Accessories, Home, Wishlist). Written to
    booklist/Assets.xcassets/Extras/ and listed under "extraSymbols".
  * Emoji — from the official Unicode emoji-test.txt: fully-qualified emoji grouped like
    the system picker, with names for search. Skin-tone variants are skipped.
  * booklist/Resources/Credits.rtf (the About window) — every icon set's licence.

Inputs (download into an empty folder of their own, then pass the paths):
  * https://github.com/OrchardKit/open-symbols/releases/latest → tabler.zip, lucide.zip,
    hugeicons.zip, phosphor.zip, iconoir.zip, pictogrammers-material-design.zip; unzip all
    into one folder (each makes <set>/symbols/ and its licence file)
  * https://unpkg.com/@tabler/icons@<version>/icons.json — the version Open Symbols' tabler/README.md names

    python3 -I scripts/generate_icon_catalog.py <unzipped sets folder> <path>/icons.json
"""
import json
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.request

EMOJI_VERSION = "16.0"           # newest Unicode emoji release fully supported by macOS 26

ROOT = pathlib.Path(__file__).resolve().parent.parent / "booklist"
OUTPUT = ROOT / "Resources" / "IconCatalog.json"
ASSETS = ROOT / "Assets.xcassets" / "Tabler"
EXTRA_ASSETS = ROOT / "Assets.xcassets" / "Extras"
EXTRAS_LIST = pathlib.Path(__file__).resolve().parent / "icon_extras.txt"
CREDITS = ROOT / "Resources" / "Credits.rtf"
APACHE_LICENSE_URL = "https://www.apache.org/licenses/LICENSE-2.0.txt"

# Short names used in icon_extras.txt → Open Symbols set folder, credit line.
SETS = {
    "lu": ("lucide", "Lucide (https://lucide.dev)"),
    "huge": ("hugeicons", "Hugeicons (https://hugeicons.com)"),
    "ph": ("phosphor", "Phosphor Icons (https://phosphoricons.com)"),
    "iconoir": ("iconoir", "Iconoir (https://iconoir.com)"),
    "mdi": ("pictogrammers-material-design", "Material Design Icons by Pictogrammers (https://pictogrammers.com)"),
}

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


def write_assets(assets, sources):
    """`sources`: asset name → svg file. Replaces the folder, so removed icons disappear."""
    if assets.exists():
        shutil.rmtree(assets)
    assets.mkdir(parents=True)
    (assets / "Contents.json").write_text(json.dumps(
        {"info": {"author": "xcode", "version": 1}, "properties": {"provides-namespace": True}}, indent=2))
    for name, svg in sources.items():
        folder = assets / f"{name}.symbolset"
        folder.mkdir()
        shutil.copyfile(svg, folder / f"{name}.svg")
        contents = dict(SYMBOLSET_CONTENTS, symbols=[{"filename": f"{name}.svg", "idiom": "universal"}])
        (folder / "Contents.json").write_text(json.dumps(contents, indent=2))


def read_extras(sets_dir, tabler_names):
    """Themed sections from icon_extras.txt: [(title, [names])], extra name → (svg, set key),
    extra name → keywords."""
    sections, extras, keywords = [], {}, {}
    for number, raw in enumerate(EXTRAS_LIST.read_text().splitlines(), 1):
        line = raw.split("#", 1)[0].strip()
        if not line:
            continue
        if line.startswith("=="):
            sections.append((line[2:].strip(), []))
            continue
        head, _, words = line.partition("|")
        parts = head.split()
        name = parts[0]
        if len(parts) == 1:
            if name not in tabler_names and name not in extras:
                sys.exit(f"icon_extras.txt:{number}: {name} is neither a Tabler icon nor an extra defined above")
        else:
            key, _, file = parts[1].partition(":")
            svg = sets_dir / SETS[key][0] / "symbols" / f"{file}.svg"
            if not svg.exists():
                sys.exit(f"icon_extras.txt:{number}: {svg} not found")
            if name in tabler_names or name in extras:
                sys.exit(f"icon_extras.txt:{number}: {name} is already a Tabler icon or an extra")
            extras[name] = (svg, key)
            keywords[name] = [w for w in words.split() if w not in set(name.split("-"))]
        sections[-1][1].append(name)
    return sections, extras, keywords


def licence_text(folder):
    for candidate in ("LICENSE", "License", "LICENSE.md"):
        path = folder / candidate
        if path.exists():
            return path.read_text().strip()
    sys.exit(f"No licence file in {folder}")


def write_credits(sets_dir, used_keys):
    blocks = ["Folder icons, as SF Symbols by Open Symbols (https://opensymbols.dev):",
              "Tabler Icons (https://tabler.io/icons)\n\n" + licence_text(sets_dir / "tabler")]
    for key, (folder, credit) in SETS.items():
        if key in used_keys:
            blocks.append(credit + "\n\n" + licence_text(sets_dir / folder))
    if "mdi" in used_keys:
        apache = urllib.request.urlopen(APACHE_LICENSE_URL, timeout=30).read().decode("utf-8").strip()
        blocks.append("Apache License 2.0 (Material Design Icons)\n\n" + apache)
    with tempfile.NamedTemporaryFile("w", suffix=".txt", delete=False) as text:
        text.write("\n\n\n".join(blocks) + "\n")
    subprocess.run(["textutil", "-convert", "rtf", "-font", "Helvetica", "-fontsize", "11",
                    "-inputencoding", "UTF-8", text.name, "-output", str(CREDITS)], check=True)
    pathlib.Path(text.name).unlink()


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
    sets_dir = pathlib.Path(sys.argv[1])
    symbols_dir = sets_dir / "tabler" / "symbols"
    meta = json.loads(pathlib.Path(sys.argv[2]).read_text())
    names, sections, keywords = build_symbols(symbols_dir, meta)
    themed, extras, extra_keywords = read_extras(sets_dir, set(names))
    write_assets(ASSETS, {n: symbols_dir / f"{n}.svg" for n in names})
    write_assets(EXTRA_ASSETS, {n: svg for n, (svg, _) in extras.items()})
    write_credits(sets_dir, {key for _, key in extras.values()})
    emoji = build_emoji()
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(json.dumps(
        {"symbolSections": [{"title": t, "items": items} for t, items in themed] + sections,
         "symbolKeywords": keywords | extra_keywords,
         "extraSymbols": sorted(extras),
         "emojiSections": emoji},
        ensure_ascii=False, separators=(",", ":"),
    ))
    emoji_count = sum(len(g["items"]) for g in emoji)
    print(f"Wrote {OUTPUT} — {len(names)} Tabler symbols in {len(sections)} categories, "
          f"{len(extras)} extras in {len(themed)} themed sections, "
          f"{emoji_count} emoji in {len(emoji)} groups; symbol sets in {ASSETS} and {EXTRA_ASSETS}")


if __name__ == "__main__":
    main()
