#!/usr/bin/env python3
"""Generate ChangelogData.lua (the in-game "What's new" window) from CHANGELOG.md.

CHANGELOG.md is the ONLY place release notes are written. It is also what CurseForge shows
(.pkgmeta manual-changelog). Run this after editing it:

    python tools/make_changelog.py           # rewrite ChangelogData.lua, add missing pictures to CHANGELOG.md
    python tools/make_changelog.py --check   # exit 1 if either is out of date
    python tools/make_changelog.py --stamp-beta v1.3.0-beta1   # only for GitHub Actions, see below

In GitHub Actions on a tag push, --check also requires that the newest version heading equals the
tag (so a release can't ship with "## Unreleased" or a forgotten heading). A beta tag (v1.3.0-beta1) may
keep "## Unreleased": --stamp-beta then puts the beta's name there, only in the files that get packaged.

How a note becomes a row in the window: "- **Name.** First sentence. The rest." shows the name and the
first sentence; the rest and any nested bullets show when the player opens the row. So: a short name, one
short sentence, details in nested bullets, the last one "Where: ...". "- **Name**: text" works too; a bullet
without a name is shown as plain text.

Pictures and icons go by the name in lower case with dashes ("Search by color" -> search-by-color):
    media/whats-new/<name>.jpg      shown in the opened row (tools/whats_new_pictures.py makes them)
    tools/whats_new_icons.json      {"<name>": <the icon's file ID>}, for rows under New
Every note under New in the newest version needs an icon: without one, --check fails. A picture is wanted wherever
there is something to see; this script lists the notes that have none. It also puts the picture below its note in CHANGELOG.md, for CurseForge and GitHub: never
write picture links by hand. They point at the main branch, so don't move or rename pictures that were released.

Supported Markdown (keep notes to this subset):
    # Title                     ignored
    ## v1.2.3 (2026-12-02)      a version; the date is optional ("## v1.2.3 - 2026-12-02" works too)
    ## Unreleased               work in progress (shown in dev checkouts; a release must rename it)
    ### New / Improved / Fixed  a section inside a version
    - item                      bullet; indent by 2 spaces per nesting level; wrapped lines continue it
    plain text                  a paragraph
    ![text](url)              a picture on its own line: left out in game
    **bold**  `code`  [text](url)  inline formatting (bold = gold, code = light blue, links = text)

No dependencies; Python 3.8+.
"""

import datetime
import json
import os
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "CHANGELOG.md"
OUT = ROOT / "ChangelogData.lua"
PICTURES = ROOT / "media" / "whats-new"
ICONS = ROOT / "tools" / "whats_new_icons.json"

BETA_RE = re.compile(r"^v\d+\.\d+\.\d+-beta\d+$")
UNRELEASED_RE = re.compile(r"^##[ \t]+unreleased[ \t]*$", re.IGNORECASE | re.MULTILINE)
VERSION_RE = re.compile(r"^##\s+(?P<rest>.+?)\s*$")
SECTION_RE = re.compile(r"^###\s+(?P<title>.+?)\s*$")
BULLET_RE = re.compile(r"^(?P<indent>\s*)[-*+]\s+(?P<text>.*)$")
DATE_RE = re.compile(r"\d{4}-\d{2}-\d{2}")
# "**Name.** text", "**Name:** text", "**Name**: text" (not bold words that just start a sentence)
NAME_RE = re.compile(r"^\*\*(?P<name>[^*]+?)(?:(?P<end>[.!?:])\*\*|\*\*(?P<colon>:))(?:\s+(?P<text>.*))?$")
IMAGE_RE = re.compile(r"^\s*!\[[^\]]*\]\([^)]*\)\s*$")
SENTENCE_RE = re.compile(r"(?<=[.!?])\s+(?=[A-Z\"'`*(/])")

BOLD_COLOR = "ffd100"
CODE_COLOR = "8fd3ff"


def inline(text):
    """Markdown inline -> WoW escape codes. '|' is WoW's escape character, so it is doubled first."""
    text = text.strip().replace("|", "||")
    text = re.sub(r"\[([^\]]+)\]\([^)]*\)", r"\1", text)                     # links -> text
    text = re.sub(r"`([^`]+)`", r"|cff" + CODE_COLOR + r"\1|r", text)        # code
    text = re.sub(r"\*\*(.+?)\*\*", r"|cff" + BOLD_COLOR + r"\1|r", text)    # bold
    text = re.sub(r"__(.+?)__", r"|cff" + BOLD_COLOR + r"\1|r", text)
    text = re.sub(r"(?<![\w*])\*(?!\s)(.+?)(?<!\s)\*(?![\w*])", r"\1", text)  # italics: no italics in WoW
    text = re.sub(r"\\([\\`*_\[\]()#+\-.!])", r"\1", text)                    # backslash escapes
    return text


def slug(name):
    return re.sub(r"[^a-z0-9]+", "-", name.lower().replace("'", "")).strip("-")


def first_sentence(text):
    """(first sentence, the rest). Never cuts inside **bold**, `code` or parentheses, or after a question
    (it says nothing without its answer)."""
    for m in SENTENCE_RE.finditer(text):
        head = text[:m.start()]
        if head.endswith("?"):
            continue
        if head.count("**") % 2 == 0 and head.count("`") % 2 == 0 and head.count("(") == head.count(")"):
            return head, text[m.end():]
    return text, ""


def make_item(raw):
    """raw = [text, [(level, nested text), ...]] -> {name, line, more, slug}; more = the details, or []."""
    text, nested = raw
    m = NAME_RE.match(text)
    name = None
    if m:
        name = m.group("name") + (m.group("end") if m.group("end") in ("!", "?") else "")
        text = m.group("text") or ""
        text = text[:1].upper() + text[1:]
    line, rest = first_sentence(text) if name else (text, "")
    more = [rest] if rest else []
    more += [("- " if level > 2 else "") + t for level, t in nested]
    return {"name": inline(name) if name else None, "line": inline(line) if line else None,
            "more": [inline(t) for t in more], "slug": slug(name) if name else None}


def parse(markdown):
    """Returns [{version, date, text, sections}] newest first. text: paragraphs above the first section;
    sections: [{title, items}] (title None: bullets without a section), items: see make_item."""
    releases = []
    current = None
    para = None    # lines of the paragraph being collected
    bullet = None  # the last bullet, a list whose last element is its text (continuation lines extend it)

    def section():
        if not current["sections"]:
            current["sections"].append({"title": None, "items": []})
        return current["sections"][-1]

    def flush_para():
        nonlocal para
        if para and current is not None:
            text = " ".join(para)
            if current["sections"]:
                section()["items"].append([text, []])
            else:
                current["text"].append(inline(text))
        para = None

    for raw in markdown.splitlines():
        line = raw.rstrip()
        if not line.strip():
            flush_para()
            bullet = None
            continue
        if IMAGE_RE.match(line):
            continue  # the window shows its own copy (add_media)
        if line.startswith("# ") and not line.startswith("## "):
            continue  # document title

        m = VERSION_RE.match(line)
        if m and not line.startswith("###"):
            flush_para()
            bullet = None
            rest = m.group("rest")
            version = rest.split()[0].strip("()[]")
            date = DATE_RE.search(rest)
            current = {"version": version, "date": date.group(0) if date else None, "text": [], "sections": []}
            releases.append(current)
            continue

        if current is None:
            continue  # text before the first version heading

        m = SECTION_RE.match(line)
        if m:
            flush_para()
            bullet = None
            current["sections"].append({"title": inline(m.group("title")), "items": []})
            continue

        m = BULLET_RE.match(line)
        if m:
            flush_para()
            level = min(3, len(m.group("indent").expandtabs(2)) // 2 + 1)
            items = section()["items"]
            if level == 1 or not items:
                bullet = [m.group("text").strip()]
                items.append([bullet, []])
            else:
                bullet = [level, m.group("text").strip()]
                items[-1][1].append(bullet)
            continue

        if bullet is not None and raw[:1].isspace():
            bullet[-1] += " " + line.strip()  # wrapped bullet line
            continue

        bullet = None
        para = (para or []) + [line.strip()]

    flush_para()
    for r in releases:
        for sec in r["sections"]:
            sec["items"] = [make_item([t[-1] if isinstance(t, list) else t, nested]) for t, nested in sec["items"]]
        r["sections"] = [sec for sec in r["sections"] if sec["items"]]
    return releases


def add_media(releases):
    """Adds "picture" and "icon" to the items that have one. Returns the names that match no item."""
    pictures = {p.stem for p in PICTURES.glob("*.jpg")}
    icons = json.loads(ICONS.read_text(encoding="utf-8")) if ICONS.exists() else {}
    used = set()
    for r in releases:
        for sec in r["sections"]:
            for item in sec["items"]:
                # The newest item with this name gets them (releases are newest first).
                if item["slug"] and item["slug"] not in used and (item["slug"] in pictures or item["slug"] in icons):
                    used.add(item["slug"])
                    item["picture"] = item["slug"] if item["slug"] in pictures else None
                    item["icon"] = icons.get(item["slug"])
    return sorted((pictures | set(icons)) - used)


def without_media(releases, key):
    """The notes under New in the newest version that have no "icon" / "picture", by their slug."""
    return [item["slug"] or item["line"] for sec in (releases[0]["sections"] if releases else [])
            if (sec["title"] or "").lower() == "new" for item in sec["items"] if not item.get(key)]


def with_pictures(markdown):
    """CHANGELOG.md with every picture below the first line of its note (the newest note with that name)."""
    tocs = sorted(ROOT.glob("*.toc"))
    base = "https://raw.githubusercontent.com/MiauwWare/%s/main/media/whats-new/" % (tocs[0].stem if tocs else ROOT.name)
    left = {p.stem for p in PICTURES.glob("*.jpg")}
    lines, out = markdown.split("\n"), []
    i = 0
    while i < len(lines):
        out.append(lines[i])
        m = NAME_RE.match(lines[i][2:]) if lines[i].startswith("- ") else None
        i += 1
        if not m or slug(m.group("name")) not in left:
            continue
        left.remove(slug(m.group("name")))
        while i < len(lines) and lines[i][:1].isspace() and lines[i].strip() and not BULLET_RE.match(lines[i]):
            out.append(lines[i])  # the rest of a wrapped note
            i += 1
        url = base + slug(m.group("name")) + ".jpg"
        end = next((k for k in range(i, len(lines)) if lines[k][:1] in ("-", "#")), len(lines))
        if not any(url in line for line in lines[i:end]):
            out += ["", "  ![%s](%s)" % (m.group("name"), url)]
            if i < len(lines) and lines[i].strip():
                out.append("")
    return "\n".join(out)


def lua_string(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'


def lua_value(v):
    return str(v) if isinstance(v, int) else lua_string(v)


def render(releases):
    out = [
        "-- GENERATED by tools/make_changelog.py from CHANGELOG.md. Do not edit by hand:",
        "-- edit CHANGELOG.md, then run `python tools/make_changelog.py`.",
        "local _, ns = ...",
        "",
        "-- Wrapped in a function: these tables are only built when the What's new window first opens.",
        "-- Newest first. Items: name (may be missing), line (its one sentence), more (details), icon, picture.",
        "function ns.GetChangelogData()",
        "\treturn {",
    ]
    for r in releases:
        date = lua_string(r["date"]) if r["date"] else "nil"
        out.append("\t\t{ version = %s, date = %s," % (lua_string(r["version"]), date))
        if r["text"]:
            out.append("\t\t\ttext = { %s }," % ", ".join(map(lua_string, r["text"])))
        out.append("\t\t\tsections = {")
        for sec in r["sections"]:
            out.append("\t\t\t\t{ title = %s, items = {" % (lua_string(sec["title"]) if sec["title"] else "nil"))
            for item in sec["items"]:
                fields = ["%s = %s" % (key, lua_value(item[key]))
                          for key in ("name", "line", "icon", "picture") if item.get(key)]
                if not item["more"]:
                    out.append("\t\t\t\t\t{ %s }," % ", ".join(fields))
                    continue
                out.append("\t\t\t\t\t{ %s, more = {" % ", ".join(fields))
                out += ["\t\t\t\t\t\t%s," % lua_string(t) for t in item["more"]]
                out.append("\t\t\t\t\t} },")
            out.append("\t\t\t\t} },")
        out.append("\t\t\t} },")
    out += ["\t}", "end", ""]
    return "\n".join(out)


def check_tag(releases):
    """On a GitHub tag build: the newest heading must be the tag being released (or Unreleased, for a beta)."""
    if os.environ.get("GITHUB_REF_TYPE") != "tag":
        return True
    tag = os.environ.get("GITHUB_REF_NAME", "")
    top = releases[0]["version"] if releases else None
    if BETA_RE.match(tag) and top and top.lower() == "unreleased":
        return True
    if top != tag:
        print("CHANGELOG.md: newest heading is %r but the release tag is %r. Rename the top "
              "heading to '## %s (YYYY-MM-DD)' and regenerate." % (top, tag, tag), file=sys.stderr)
        return False
    return True


def stamp_beta(raw, tag):
    """"## Unreleased" -> "## <beta tag> (today)", so testers see the notes of the build they run."""
    if not BETA_RE.match(tag):
        sys.exit("--stamp-beta: %r is not a beta version like v1.3.0-beta1." % tag)
    heading = "## %s (%s)" % (tag, datetime.date.today().isoformat())
    return UNRELEASED_RE.sub(heading, raw.replace("\r\n", "\n"), count=1)


def main():
    args = sys.argv[1:]
    check = "--check" in args
    raw = SRC.read_bytes().decode("utf-8")
    if args[:1] == ["--stamp-beta"]:
        raw = stamp_beta(raw, args[1] if len(args) > 1 else "")
        SRC.write_bytes(raw.encode("utf-8"))
    markdown = raw.replace("\r\n", "\n")
    pictured = with_pictures(markdown)
    releases = parse(pictured)
    if not releases:
        print("CHANGELOG.md: no '## <version>' headings found.", file=sys.stderr)
        return 1
    unused = add_media(releases)
    text = render(releases)
    no_icon = without_media(releases, "icon")
    if no_icon:
        print("New notes without an icon (add them to tools/whats_new_icons.json): " + ", ".join(no_icon), file=sys.stderr)
    current = OUT.read_text(encoding="utf-8").replace("\r\n", "\n") if OUT.exists() else None

    if check:
        ok = not no_icon
        if pictured != markdown:
            print("CHANGELOG.md misses pictures: run `python tools/make_changelog.py` and commit it.", file=sys.stderr)
            ok = False
        if current != text:
            print("ChangelogData.lua is out of date: run `python tools/make_changelog.py` and commit it.",
                  file=sys.stderr)
            ok = False
        return 0 if (check_tag(releases) and ok) else 1

    no_picture = without_media(releases, "picture")
    if no_picture:
        print("New notes without a picture (is there something to see?): " + ", ".join(no_picture))
    if pictured != markdown:
        SRC.write_bytes((pictured.replace("\n", "\r\n") if "\r\n" in raw else pictured).encode("utf-8"))
        print("Added pictures to CHANGELOG.md.")
    if current != text:
        OUT.write_text(text, encoding="utf-8", newline="\n")
        print("Wrote %s (%d versions)." % (OUT.name, len(releases)))
    else:
        print("%s is up to date (%d versions)." % (OUT.name, len(releases)))
    for name in unused:
        print("Note: there is a picture or icon for %r, but no note with that name." % name)
    return 0


if __name__ == "__main__":
    sys.exit(main())
