#!/usr/bin/env python3
"""Generate ForeverAppearances.lua (the appearances "Show missing" asks WoW Forever about).

    python tools/make_appearances.py                          # newest Forever build
    python tools/make_appearances.py --build 1.60.1.71619
    python tools/make_appearances.py --csv folder             # <Table>.csv files, no network

Why: Forever's client does not tell addons which appearances you are missing (most come back as visual
ID 0), but it answers for a single one if you know its ID. This list holds those IDs.

Source: the game client's own tables, read as CSV from https://wago.tools. Only items with item data in the
client (ItemSparse) and a source type players can collect from; the client can't show the others.

Run it after a Forever patch that adds items and commit the result. No dependencies; Python 3.8+.

Format (read by Missing.lua): per Enum.TransmogCollectionType one string of 9-character records, sorted by
appearance ID, digits 0-9 A-Z a-z - _ (base 64):

    3  appearance (visual) ID
    4  source (ItemModifiedAppearance) ID
    1  kind: 0 any, 1-4 cloth / leather / mail / plate, 5 main hand only, 6 off hand only
    1  who can use it: 0 every class, n = the n-th entry of `classes` (bit = class ID - 1)
"""

import argparse
import csv
import io
import json
import re
import sys
import urllib.request
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "ForeverAppearances.lua"
PRODUCT = "wowf"  # wago.tools' name for WoW Forever
BUILDS_URL = "https://wago.tools/api/builds"
CSV_URL = "https://wago.tools/db2/%s/csv?build=%s"
TABLES = ("Item", "ItemSparse", "ItemModifiedAppearance")
MIN_APPEARANCES = 3000  # fewer means a download or its format is broken

DIGITS = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-_"
RECORDS_PER_LINE = 20

# Transmog source types: 1 boss, 2 quest, 3 vendor, 4 world drop, 7 achievement, 8 profession, 10+ newer ones.
NOT_COLLECTABLE = {0, 5, 6, 9}  # none, hidden until collected, can't be collected, not valid for transmog
NOT_FOR_PLAYERS = re.compile(r"\b(test|deprecated|unused|monster|npc|zz\w*|ph|placeholder)\b|(?-i:^OLD[A-Z])|\(old\)|^\[", re.I)

WEAPON, ARMOR = 2, 4
# Inventory type -> category
ARMOR_SLOTS = {1: 1, 3: 2, 16: 3, 5: 4, 20: 4, 4: 5, 19: 6, 9: 7, 10: 8, 6: 9, 7: 10, 8: 11, 14: 18, 23: 19}
WITH_ARMOR_TYPE = {1, 2, 4, 7, 8, 9, 10, 11}
# Weapon subclass -> category
WEAPONS = {0: 13, 1: 20, 2: 25, 3: 26, 4: 15, 5: 22, 6: 24, 7: 14, 8: 21, 9: 28, 10: 23, 13: 17, 15: 16, 18: 27, 19: 12}
MAIN_HAND_ONLY, OFF_HAND_ONLY = 21, 22
ALL_CLASSES = sum(1 << (n - 1) for n in (1, 2, 3, 4, 5, 7, 8, 9, 11))  # Forever's classes


def fetch(url):
    request = urllib.request.Request(url, headers={"User-Agent": "appearance-list-generator/1.0"})
    with urllib.request.urlopen(request, timeout=180) as response:
        return response.read().decode("utf-8-sig")


def encode(number, width):
    text = ""
    for _ in range(width):
        number, digit = divmod(number, 64)
        text = DIGITS[digit] + text
    if number:
        sys.exit("ID too large for %d digits: change the format here and in Missing.lua" % width)
    return text


def category_and_kind(item):
    kind, subclass, slot = int(item["ClassID"]), int(item["SubclassID"]), int(item["InventoryType"])
    if kind == WEAPON:
        hand = 5 if slot == MAIN_HAND_ONLY else 6 if slot == OFF_HAND_ONLY else 0
        return WEAPONS.get(subclass), hand
    if kind == ARMOR:
        category = ARMOR_SLOTS.get(slot)
        return category, subclass if category in WITH_ARMOR_TYPE and 1 <= subclass <= 4 else 0
    return None, 0


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--build", help="game build to read instead of the newest one")
    parser.add_argument("--csv", type=Path, help="folder with already downloaded tables")
    args = parser.parse_args()

    build = args.build or ("local files" if args.csv else json.loads(fetch(BUILDS_URL))[PRODUCT][0]["version"])
    tables = {}
    for name in TABLES:
        text = (args.csv / (name + ".csv")).read_text(encoding="utf-8-sig") if args.csv else fetch(CSV_URL % (name, build))
        tables[name] = list(csv.DictReader(io.StringIO(text)))
    items = {row["ID"]: row for row in tables["Item"]}
    details = {row["ID"]: row for row in tables["ItemSparse"]}

    masks, records, appearances = [], defaultdict(list), set()
    for row in tables["ItemModifiedAppearance"]:
        item, detail = items.get(row["ItemID"]), details.get(row["ItemID"])
        if not item or not detail or int(row["TransmogSourceTypeEnum"]) in NOT_COLLECTABLE:
            continue
        name = detail["Display_lang"]
        if not name or NOT_FOR_PLAYERS.search(name):
            continue
        category, kind = category_and_kind(item)
        visual = int(row["ItemAppearanceID"])
        if not category or not visual:
            continue
        mask = int(detail["AllowableClass"]) & ALL_CLASSES
        if mask == ALL_CLASSES or mask == 0:
            who = 0
        else:
            if mask not in masks:
                masks.append(mask)
            who = masks.index(mask) + 1
        records[category].append((visual, int(row["ID"]), kind, who))
        appearances.add(visual)
    if len(appearances) < MIN_APPEARANCES:
        sys.exit("only %d appearances found, not writing anything" % len(appearances))

    lines = [
        "-- GENERATED by tools/make_appearances.py. Do not edit by hand.",
        "-- WoW Forever %s: %d appearances. Only loaded on Forever (see the TOC)." % (build, len(appearances)),
        "local _, ns = ...",
        "ns.AppearanceList = {",
        "classes = { %s }," % ", ".join(map(str, masks)),
    ]
    for category in sorted(records):
        packed = [encode(v, 3) + encode(s, 4) + encode(k, 1) + encode(w, 1) for v, s, k, w in sorted(records[category])]
        lines.append("[%d] = [[" % category)
        lines += ["".join(packed[i:i + RECORDS_PER_LINE]) for i in range(0, len(packed), RECORDS_PER_LINE)]
        lines.append("]],")
    lines.append("}")
    text = "\n".join(lines) + "\n"
    OUT.write_text(text, encoding="ascii", newline="\n")
    print("%s: %d appearances, %d KB, %d class masks" % (OUT.name, len(appearances), len(text) // 1024, len(masks)))


if __name__ == "__main__":
    main()
