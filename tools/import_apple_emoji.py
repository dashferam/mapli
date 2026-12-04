#!/usr/bin/env python3
"""Copies the iPhone (Apple) emoji into assets/emoji/apple/ as LOSSLESS WebP
(pixel-identical to the PNG, ~35% smaller). Needs: pip install pillow

Usage:  python3 tools/import_apple_emoji.py <folder with the Apple PNGs>

File names in the pack look like  zombie_1f9df.png  or
woman-surfing-type-1-2_1f3c4-1f3fb-200d-2640-fe0f.png ; the codepoints part
becomes the new name (1f9df.webp). Also writes index.json (file, emoji, name).
"""
import io, json, re, sys
from pathlib import Path
from PIL import Image

src = Path(sys.argv[1]) if len(sys.argv) > 1 else sys.exit(__doc__)
dst = Path(__file__).resolve().parent.parent / "assets" / "emoji" / "apple"
dst.mkdir(parents=True, exist_ok=True)
H = re.compile(r"^[0-9a-f]{2,6}(-[0-9a-f]{2,6})*$")
TONE = {"1-2": "1f3fb", "3": "1f3fc", "4": "1f3fd", "5": "1f3fe", "6": "1f3ff"}

def key_of(stem):
    parts = stem.lower().split("_")
    k = next((p for p in parts[1:] if H.match(p)), None)
    if k is None or k == "1f":  # a few files in the pack have a cut-off code
        m = re.search(r"fitzpatrick-type-([0-9-]+)", stem)
        if m and parts[0].startswith("raised-hand-with-part"):
            k = "1f596-" + TONE[m.group(1)]
        else:
            return None
    return "-".join(x for x in k.split("-") if x != "fe0f")

index, skipped, seen = [], [], set()
for f in sorted(src.rglob("*.png")):
    key = key_of(f.stem)
    if not key or key in seen:
        skipped.append(f.name)
        continue
    seen.add(key)
    im = Image.open(f).convert("RGBA")  # original size kept (72x72): no quality loss
    im.save(dst / (key + ".webp"), "WEBP", lossless=True, quality=100, method=4, exact=True)
    cps = [int(c, 16) for c in key.split("-")]
    index.append({"file": key + ".webp", "emoji": "".join(map(chr, cps)),
                  "name": f.stem.split("_")[0].replace("-", " ")})
(dst / "index.json").write_text(json.dumps(index, ensure_ascii=False, indent=0), encoding="utf-8")
print(f"done: {len(index)} emoji -> {dst}")
if skipped: print("skipped:", *skipped, sep="\n  ")
