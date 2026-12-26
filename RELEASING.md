# Releasing BetterTransmog

How to publish a new version to CurseForge, Wago (and GitHub Releases). Written for both humans and AI
assistants: follow the steps in order.

Publishing is automatic once a version tag is pushed: the GitHub Action in
`.github/workflows/release.yml` checks the changelog, then runs the
[BigWigsMods packager](https://github.com/BigWigsMods/packager), which zips the addon, uploads it to
CurseForge and Wago for **WoW Forever and Retail** (one file, tagged with every client on the TOC's
`## Interface:` line) and creates a GitHub release.

- Repository: https://github.com/MiauwWare/BetterTransmog
- CurseForge project id: `1419088` (in `BetterTransmog.toc` as `## X-Curse-Project-ID`)
- Wago project id: `O67DDgK3` (in `BetterTransmog.toc` as `## X-Wago-ID`)

> **AI assistants:** pushing a tag publishes to every player (a beta tag: to every tester). Never create or push a release tag, and never
> push to `main`, without the user's explicit go-ahead for that specific version. Prepare everything (steps
> 1–4), show the user what will be released, and ask before step 5.

---

## Quick reference

```sh
# on main, everything for the release merged and tested
#  1. CHANGELOG.md: rename "## Unreleased" to "## v3.0.0 (2026-12-24)"
python tools/make_changelog.py            # regenerate ChangelogData.lua
python tools/make_changelog.py --check    # must print nothing and exit 0
git add CHANGELOG.md ChangelogData.lua
git commit -m "Release v3.0.0"
git tag -a v3.0.0 -m "v3.0.0"
git push origin main
git push origin v3.0.0                    # this starts the release
```

---

## 1. Pick the version number

Tags look like `vMAJOR.MINOR.PATCH`, e.g. `v3.0.0`. The tag becomes the version players see in game
(`## Version: @project-version@` is filled in from the tag when the addon is packaged).

| Change | Bump | Example |
|---|---|---|
| Bug fixes only | PATCH | `v3.0.0` → `v3.0.1` |
| New features, nothing removed | MINOR | `v3.0.1` → `v3.1.0` |
| Breaking change (saved data reset, removed feature) | MAJOR | `v3.1.0` → `v4.0.0` |

Never reuse a version that was already published. Existing tags: `git tag` (v2 tags were written
`V2.0.x` with a capital V; from v3 on, tags are lowercase `vX.Y.Z`, which is what the workflow listens to).

**Beta versions** (`v3.5.0-beta1`) only go to testers: see [Beta versions for testers](#beta-versions-for-testers).
Any other tag name fails the release, and tags containing `-alpha` are skipped.

## 2. Get the code onto `main`

Releases are made from `main`. Merge any feature branch first:

```sh
git checkout main
git pull
git merge <feature-branch>
```

### After a WoW Forever patch that adds items

"Show missing" on Forever uses a generated list. Refresh it and commit the result:

```sh
python tools/make_appearances.py          # newest Forever build on wago.tools; writes ForeverAppearances.lua
```

## 3. Test in game

Test on **both** clients: `_forever_/Interface/AddOns/BetterTransmog` and `_retail_/Interface/AddOns/BetterTransmog`
(copy the folder, or link it: `mklink /J` from an admin prompt). `/btm help` prints which client the
addon thinks it is on. `BetterTransmog_Icons` must sit next to it as its own folder, like in the release
zip (`mklink /J AddOns\BetterTransmog_Icons AddOns\BetterTransmog\BetterTransmog_Icons`), and so must
`BetterTransmog_Colors` (link it the same way, then restart the game).
`/reload`, and check at least:

- [ ] No Lua errors on login or `/reload` (turn on `/console scriptErrors 1`).
- [ ] At a transmogrifier: drag the title bar to move the window, drag the bottom-right corner to
      resize it. The appearance grid gains/loses columns and rows (Items, Sets, Custom Sets tabs).
- [ ] Close and reopen at the NPC: same size and position. Turn "Remember window position" off: it
      opens in Blizzard's spot. `/btm reset` puts it back to the default size.
- [ ] Open the Character window (or another panel) while the transmog window is open: the transmog
      window stays where you put it.
- [ ] Dragging the preview's right edge (and the settings slider) changes the preview width live; it
      stops where the wardrobe would get too narrow; the background is cropped, not stretched, and the character is not cut off at the widest.
- [ ] Resizing from tall to short: the last row of the grid never overlaps the page buttons.
- [ ] Collapse/expand the outfit list (red button at the top-left of the preview); the Situations tab still fits.
- [ ] Extended zoom: the mouse wheel zooms further in and out. Link outfit puts a link in chat.
- [ ] Outfit name/icon popup (New outfit, and Edit on an existing one): search and the All / This outfit /
      Items / Spells filters work, the picked icon is the one that is saved, Escape in the search box only
      clears it. `dagger` also finds knives; the Items and Spells menus show categories; hovering an icon shows its
      name. `/dump C_AddOns.IsAddOnLoaded("BetterTransmog_Icons")` is false until the first search, category or hover.
- [ ] "Show missing" (Sources menu on the Items tab, Filter menu on the Sets tab), armor and weapons: dimmed cards with
      names and pictures, a click only previews, applying costs nothing extra, search works, the count is right.
- [ ] Color search (Items and Sets tabs): the color button sits between the search box and the filter, also at the
      narrowest window. A swatch filters the grid; "Match my outfit", "Exact color..." and right-click > "Find
      similar colors" work; right-clicking the button shows everything again.
- [ ] Collections window, both clients: drag the title bar on any tab; on Appearances drag the bottom-right corner: more
      columns and rows. Switch to Mounts and back: Blizzard's size there, yours on Appearances, the tab buttons do not
      move. Close and reopen, `/reload`, `/btm reset`. In combat: no move or resize, no ADDON_ACTION_BLOCKED, toys still work.
- [ ] Appearances > Items there: page number, first/last page, mouse wheel, search, slot buttons, weapon types, class filter,
      weapon enchants, tooltips, right-click > favorite, clicking an appearance link in chat goes to its page. The color
      button works on Items and Sets. Forever: "Show missing" in the Filter menu. Turning "Enhance the Collections window"
      off and on while it is open switches between Blizzard's grid and ours.
- [ ] Armor types there: only plate, plate and mail, plate and cosmetic, all; another class; the menu is gone for cloaks and weapons.
      The mouse wheel turns the pages over cards and between them. The reset button in the title bar shows up after a change.
- [ ] Dressing room, both clients: move, resize, minimize and maximize (own sizes), try on several items, close and reopen, reset
      button, custom set list open, background not stretched, the whole character in view when very wide and very narrow. Blizzard's own buttons at the bottom all still work.
- [ ] With a big Collections window: open the dressing room, the macro window and the character window. They go beside it, not
      under it. Close it: they are back in Blizzard's places. The same with the dressing room moved over it: a click brings it on top.
- [ ] Outfits window: the whole character stays in view with the preview at its widest and narrowest.
- [ ] Icon search in the macro window, equipment sets (Character window), bank tab settings, guild bank tabs: the row fits, search
      and filters work, the picked icon is saved. Macros can still be made, changed and dragged to the bars.
- [ ] Settings cog in the title bar opens the settings without closing the transmog window.
- [ ] Turn "Enhance the transmog window" off and on while it is open: it switches between Blizzard's
      layout and ours without errors.
- [ ] Outfits window (`/btm`): left-click wears (again: takes it off), dragging to an action bar
      works, "show equipped gear" works, the cooldown swirl shows, locked outfits sparkle, right-clicking an
      icon locks/unlocks it (nothing left behind on the action bars), the red preview button opens/closes the preview. Entering
      combat closes it and it reopens after; opening it in combat opens it after; no errors (no
      ADDON_ACTION_FORBIDDEN / BLOCKED).
- [ ] Minimap button: left-click outfits, right-click settings, Shift-click what's new, drag works.
      The Addon Compartment entry works the same.
- [ ] `/btm since <last released version>` shows the new notes correctly: short lines, every line opens, pictures show.
      (New pictures only appear after a full restart of the game.)
- [ ] Esc > Options > AddOns > BetterTransmog opens; searching "transmog" / "outfit" / "zoom" finds
      the settings.
- [ ] With **BetterWardrobe**: no overlapping buttons; its tabs reflow when resizing; its UI toggle works; Items, Sets, Extra Sets and Custom Sets show our page controls (centered, no second page box or first/last buttons); its Items Filter menu has "Show missing" and it works; one color button per tab (ours) that also filters its Sets and Extra Sets tabs, and its own button is back with "Color search" off.
- [ ] With **Plumber**: with "Outfit Collection: Quick Access" on, log in: one chat line, it is off and greyed out in `/plumber` with the reason; no help button at the NPC. Turn off "Enhance": it can be turned on again; turn "Enhance" back on: off again, asks for a reload.
- [ ] With **BlizzMove**: one chat note; BlizzMove no longer moves the transmog window (and one note each for the Collections window and the dressing room).
- [ ] Anything specific to the changes in this release.

## 4. Update the changelog

`CHANGELOG.md` is the **only** place release notes are written. It is shown on CurseForge *and* in the
in-game What's new window (through the generated `ChangelogData.lua`).

1. Rename the `## Unreleased` heading to the version and today's date:

   ```markdown
   ## v3.0.0 (2026-12-24)
   ```

   The heading must match the tag **exactly** (including the `v`, and `-beta1` for a beta).
2. **Make it look nice, every release** (also for a beta):
   - Every note under New has a fitting icon in `tools/whats_new_icons.json` (`--check` fails without one).
   - Does `tools/WhatsNewShots.lua` have a shot for everything new that is nice to see, and do its older shots still match how
     things look? Update it first. Then type `/btm shots` in a dev checkout, once with the transmog window open and once with
     the Collections window, reload, and run `python tools/whats_new_pictures.py`.
   - Look at every new picture. `python tools/make_changelog.py` lists the New notes that have none.
3. Read the notes as a player would: short, what changed for *them*. Each note is one line in the window:
   `- **Name.** One short sentence.`, with the details in nested bullets. Group them under `### New`,
   `### Improved`, `### Fixed` or `### Removed` (these get colors in game). Supported formatting:
   `-` bullets (indent 2 spaces to nest), paragraphs, `**bold**`, `` `code` ``.
4. Regenerate and verify:

   ```sh
   python tools/make_changelog.py
   python tools/make_changelog.py --check
   ```

   `--check` exits with an error if `ChangelogData.lua` is out of date. Never edit `ChangelogData.lua`
   by hand.
   It also puts the pictures from `media/whats-new/` below their notes. CurseForge loads them from GitHub's `main`
   branch, so push `main` before the tag.
5. If something works differently now, update `docs/GUIDE.md`. The README only changes for a big new feature.
6. Restart the game (new pictures need that) and look at `/btm since <last released version>`.
7. Commit the notes with their pictures and icons:

   ```sh
   git add CHANGELOG.md ChangelogData.lua media tools
   git commit -m "Release v3.0.0"
   ```

## 5. Tag and push (this publishes)

```sh
git tag -a v3.0.0 -m "v3.0.0"
git push origin main
git push origin v3.0.0
```

Push the tag by name. `git push --follow-tags` only pushes *annotated* tags, so a plain `git tag v3.0.0`
would never reach GitHub, and nothing would be published.

## 6. Check that it went out

1. GitHub → **Actions** → the *Release* run for the tag must be green
   (or `gh run list --workflow release.yml` / `gh run watch`).
2. CurseForge project → **Files**: the new file is there with game versions for **both** WoW Forever
   and Retail, and the changelog is shown. Files can take a few minutes to be approved and appear.
   Same on Wago (https://addons.wago.io).
3. GitHub → **Releases**: a release for the tag with the zip.
4. Optional: install the CurseForge zip in a clean AddOns folder and log in. The version in game (and in
   the What's new window, All versions > "Installed:") must be the tag.

After the release, new work goes under a fresh `## Unreleased` heading at the top of `CHANGELOG.md`.

---

## Beta versions for testers

A beta is a real upload to CurseForge and Wago, but only players who chose beta versions for this addon get it.
Everyone else stays on the last stable version. Use it for anything you want tested before it goes out.

**1. Publish a beta.** Commit the work with its notes, icons and pictures (step 4.2) under `## Unreleased`. Leave that heading as it is: the
workflow puts the beta's name there in the zip. Then:

```sh
python tools/make_changelog.py            # regenerate ChangelogData.lua, commit it if it changed
python tools/make_changelog.py --check    # must print nothing and exit 0
git push origin main
git tag -a v3.5.0-beta1 -m "v3.5.0-beta1"
git push origin v3.5.0-beta1
```

The number is the version it will become, plus `-beta1`. A beta can also be tagged on a feature branch that
is not merged yet (push the branch instead of `main`).

**2. Testers find something.** Fix it, commit, and tag `v3.5.0-beta2`, then `-beta3`, ... Never move or reuse a
beta tag. There is no need for a stable patch version.

**3. All good: release it.** Follow the normal steps from step 4: rename `## Unreleased` to
`## v3.5.0 (date)`, commit, tag `v3.5.0`. The notes cover everything since the last stable version. Testers
get it too, because it is newer than the last beta. Don't change the beta's file type to *Release* on the
website instead: players would then have a version called `-beta2`.

**A stable fix while a beta is running.** `main` then has unreleased work, so start from the last stable tag:

```sh
git checkout -b hotfix v3.4.0
# fix it, add "## v3.4.1 (date)" at the top of CHANGELOG.md, run tools/make_changelog.py, commit
git tag -a v3.4.1 -m "v3.4.1"
git push origin hotfix v3.4.1
git checkout main
git merge hotfix                          # keep "## Unreleased" above "## v3.4.1", run make_changelog.py
```

Then publish a new beta: the fix is now the newest file, so testers may have been moved to it.

**What testers do** (once per addon):

- CurseForge app: My Addons, open the addon's menu, set its release type to **Beta**, then update.
- WowUp: right-click the addon > **Channel** > **Beta**.
- By hand: the zip of the *Pre-release* on the GitHub releases page.

In game, the What's new window (All versions > "Installed:") shows which beta they run. Ask for it in every report.
To go back, set it to Release/Stable and reinstall. A beta can change saved settings, so a tester who wants to
be safe first copies the game's `WTF` folder.

---

## Troubleshooting

**"Check tag name" failed.** The tag is not `vX.Y.Z` or `vX.Y.Z-beta1`. Nothing was published: delete it
(`git tag -d <tag>`, `git push origin :refs/tags/<tag>`) and push the right one.

**"Check in-game changelog" failed.** Its log says why:

- *ChangelogData.lua is out of date*: run `python tools/make_changelog.py`, commit.
- *newest heading is 'Unreleased' / 'v2.0.9' but the release tag is 'v3.0.0'*: fix the heading in
  `CHANGELOG.md`, regenerate, commit.

Then move the tag to the fixed commit (nothing was published, so this is safe):

```sh
git tag -d v3.0.0
git push origin :refs/tags/v3.0.0
git tag -a v3.0.0 -m "v3.0.0"
git push origin main
git push origin v3.0.0
```

**Packager failed uploading to CurseForge or Wago.** Usually an API token: create a new one
(CurseForge: https://legacy.curseforge.com/account/api-tokens, Wago: https://addons.wago.io/account/apikeys)
and update the repository secret `CF_API_KEY` or `WAGO_API_TOKEN` (GitHub → Settings → Secrets and
variables → Actions). Then re-run the failed job in GitHub Actions.

**"Check supported clients in TOC" failed.** The `## Interface:` line in `BetterTransmog.toc` lost its
Forever (16xxx) or Retail (12xxxx) number. Put it back (see Supported clients).

**File shows the wrong game version on CurseForge**, or the packager log says
`No CurseForge game version match for "…"`: the interface number on the TOC line is not one CurseForge
knows yet (the packager then uses the closest older one). Usually fine for a new PTR build; otherwise
correct the number.

---

## Supported clients

One TOC, one zip. `BetterTransmog.toc` lists every client it supports on one line:

```
## Interface: 120107, 16001
```

| Number | Client | CurseForge game version |
|---|---|---|
| `12xxxx` | Retail (Midnight) | WoW Retail |
| `16xxx` | WoW Forever | WoW Forever |

**When a client patches**, its interface number changes and players on that client see the addon as
*out of date* until a release carries the new number. Get the current number in game:

```
/dump select(4, GetBuildInfo())
```

Add it to the line in `BetterTransmog.toc` **and** `BetterTransmog_Icons/BetterTransmog_Icons.toc` (they must
match; the workflow checks it). If the patch added icons, run `python tools/make_iconnames.py`. (Keep the previous one while a patch rolls out, or for a live PTR.) Test on that client
and release a patch version. Remove numbers that are no longer live.

Do the same in `BetterTransmog_Colors/BetterTransmog_Colors.toc`, and rebuild the color data when the patch adds
items (AGENTS.md > Color data).

Client-specific code lives only in `Compat.lua` (see AGENTS.md > Multi-client design).

**A broken version went out.** Don't delete or reuse the version: fix the problem and release the next
patch version (e.g. `v3.0.1`). If needed, mark the bad file as archived on CurseForge.

---

## One-time setup

Only needed once per repository. v2 was packaged by hand, so check these before the first v3 release.

1. `BetterTransmog.toc` has `## X-Curse-Project-ID: 1419088` and `## X-Wago-ID: O67DDgK3`.
2. Create a CurseForge API token: https://legacy.curseforge.com/account/api-tokens
3. Create a Wago Addons API token: https://addons.wago.io/account/apikeys
4. In the GitHub repository: Settings → Secrets and variables → Actions → new secrets `CF_API_KEY`
   (CurseForge token) and `WAGO_API_TOKEN` (Wago token). The GitHub release uses the built-in
   `GITHUB_TOKEN`; nothing to set up. A missing token only skips that site.
5. `.pkgmeta` controls the zip: files in its `ignore` list (docs for developers, `docs/`, `tools/`, `art/`,
   `.github/`) are not shipped. Add new developer-only files there.
