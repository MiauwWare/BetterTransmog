#!/usr/bin/env python3
"""Make the pictures of the What's new window (media/whats-new/<name>.jpg).

1. In a dev checkout, open the transmog window at a transmogrifier and type `/btm shots`
   (tools/WhatsNewShots.lua), then reload when it asks. Then the same with the Collections window open on its
   Appearances tab: it has pictures of its own. `/btm shots <words>` takes only the pictures you name.
2. python tools/whats_new_pictures.py                  # cut the pictures out of those screenshots
   python tools/whats_new_pictures.py --install "d:/World of Warcraft" --client _retail_

A picture that is there already is kept (it may be released, and be a better one). To replace it, name it, or a word
of its name:
   python tools/whats_new_pictures.py jump-to-a-page

Or from any image of your own (the middle is used if it is not twice as wide as high):
   python tools/whats_new_pictures.py --name jump-to-a-page --from art/my-screenshot.png

Then run `python tools/make_changelog.py`: it finds the pictures by the names of the notes. New files only
show up in the game after a full restart, not after /reload. The screenshots are only read.

Needs Pillow (`pip install pillow`).
"""

import argparse
import datetime
import re
import sys
from pathlib import Path

try:
    from PIL import Image
except ImportError:
    sys.exit("This needs Pillow: pip install pillow")

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "media" / "whats-new"
# Powers of two, twice as wide as high (Changelog.lua draws it at 492 x 246). Small sources are not blown up.
SIZES = ((512, 256), (1024, 512))
QUALITY = 88
MAX_SECONDS = 3     # between the time the addon noted and the one in the screenshot's file name
STAMP = "%m%d%y_%H%M%S"


def save(image, name):
    image = image.convert("RGB")
    width, height = image.size
    if abs(width / height - 2) > 0.02:  # cut the middle out
        new_w, new_h = (height * 2, height) if width > height * 2 else (width, width // 2)
        left, top = (width - new_w) // 2, (height - new_h) // 2
        image = image.crop((left, top, left + new_w, top + new_h))
    OUT.mkdir(parents=True, exist_ok=True)
    path = OUT / (name + ".jpg")
    source = image.size
    size = SIZES[0] if image.width <= 540 else SIZES[1]
    image.resize(size, Image.LANCZOS).save(path, quality=QUALITY, optimize=True)
    print("%s  %d x %d, %d KB (from %d x %d)" % (path.relative_to(ROOT), *size, path.stat().st_size // 1024, *source))


def read_shots(client):
    """The newest ns.db.devShots of all accounts."""
    files = sorted(client.glob("WTF/Account/*/SavedVariables/BetterTransmog.lua"), key=lambda p: p.stat().st_mtime)
    for path in reversed(files):
        text = path.read_text(encoding="utf-8")
        start = text.find('["devShots"]')
        if start < 0:
            continue
        # A list of flat tables: { { ... }, { ... } }, up to the first "}" that has no "{" of its own.
        m = re.match(r"[^{]*\{((?:[^{}]*\{[^{}]*\})*)", text[start:], re.S)
        shots = []
        for block in re.findall(r"\{([^{}]*)\}", m.group(1)) if m else []:
            shot = dict(re.findall(r'\["(\w+)"\]\s*=\s*"?([^",\n]+)"?', block))
            if "name" in shot:
                shots.append(shot)
        if shots:
            return shots
    sys.exit("No pictures noted by the addon. Type /btm shots in the game, then reload.")


def find_screenshot(folder, stamp):
    wanted = datetime.datetime.strptime(stamp, STAMP)
    best = None
    for path in folder.glob("WoWScrnShot_*"):
        m = re.search(r"(\d{6}_\d{6})", path.name)
        if m:
            seconds = abs((datetime.datetime.strptime(m.group(1), STAMP) - wanted).total_seconds())
            if seconds <= MAX_SECONDS and (best is None or seconds < best[0]):
                best = (seconds, path)
    return best and best[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("words", nargs="*", help="only pictures with one of these words in their name, replacing existing ones")
    parser.add_argument("--install", default="d:/World of Warcraft", help="the game's folder")
    parser.add_argument("--client", default="_retail_", help="_retail_ or _forever_")
    parser.add_argument("--name", help="with --from: the picture's name")
    parser.add_argument("--from", dest="source", help="use this image instead of the addon's screenshots")
    args = parser.parse_args()

    if args.source or args.name:
        if not (args.source and args.name):
            parser.error("--name and --from go together")
        save(Image.open(args.source), args.name)
        return 0

    client = Path(args.install) / args.client
    missing = 0
    for shot in read_shots(client):
        if args.words and not any(word in shot["name"] for word in args.words):
            continue
        if not args.words and (OUT / (shot["name"] + ".jpg")).exists():
            print("%s: kept the one that is there (name it to replace it)" % shot["name"])
            continue
        path = find_screenshot(client / "Screenshots", shot["time"])
        if not path:
            print("No screenshot found for %s (%s)" % (shot["name"], shot["time"]), file=sys.stderr)
            missing += 1
            continue
        with Image.open(path) as image:
            width, height = image.size
            box = [float(shot[key]) for key in ("left", "top", "right", "bottom")]
            box = [max(0.0, min(1.0, value)) for value in box]
            save(image.crop((round(box[0] * width), round(box[1] * height),
                             round(box[2] * width), round(box[3] * height))), shot["name"])
    return 1 if missing else 0


if __name__ == "__main__":
    sys.exit(main())
