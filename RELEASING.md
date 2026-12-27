# Releasing BetterTransmog

The steps are the same for all of Miauwware's addons: the `wow-addon-release` skill. This file has what is special about
BetterTransmog.

| | |
|---|---|
| Repository | https://github.com/MiauwWare/BetterTransmog |
| CurseForge project | 1419088 |
| Wago project | O67DDgK3 |
| Games | WoW Forever and Retail, one zip with three addons in it: `BetterTransmog`, `BetterTransmog_Icons` and `BetterTransmog_Colors` |

## Test in the game

On top of the checks for every addon, which are in the skill:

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
      columns and rows. Switch to Mounts and back: Blizzard's size there, yours on Appearances, the top-left corner does
      not move. Close and reopen, `/reload`, `/btm reset`. In combat: no move or resize, no ADDON_ACTION_BLOCKED, toys still work.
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
- [ ] Esc > Options > AddOns > BetterTransmog opens, with the pages Transmog window, Collections
      window, Dressing room and Search below it; searching "transmog" / "outfit" / "zoom" / "color" finds settings on every page.
- [ ] With **BetterWardrobe**: no overlapping buttons; its tabs reflow when resizing; its UI toggle works; Items, Sets, Extra Sets and Custom Sets show our page controls (centered, no second page box or first/last buttons); its Items Filter menu has "Show missing" and it works; one color button per tab (ours) that also filters its Sets and Extra Sets tabs, and its own button is back with "Color search" off.
- [ ] With **Plumber**: with "Outfit Collection: Quick Access" on, log in: one chat line, it is off and greyed out in `/plumber` with the reason; no help button at the NPC. Turn off "Enhance": it can be turned on again; turn "Enhance" back on: off again, asks for a reload.
- [ ] With **BlizzMove**: one chat note; BlizzMove no longer moves the transmog window (and one note each for the Collections window and the dressing room).

## Game data

After a patch that adds items or icons, when the launcher has finished updating. Commit what changed.

| Command | What it makes | When |
|---|---|---|
| `python tools/make_appearances.py` | `ForeverAppearances.lua`: what "Show missing" knows on Forever | Forever got new items |
| `python tools/make_iconnames.py` | `BetterTransmog_Icons/IconNames.lua`: the icon search, for both games | Either game got new icons |
| `python tools/colors/make_colors.py --install "d:/World of Warcraft" --product wow` | `BetterTransmog_Colors/Colors_Retail.lua`: the color search | Retail got new items |
| The same with `--product wowf` | `BetterTransmog_Colors/Colors_Forever.lua` | Forever got new items |

The colors need numpy and a minute or two per game. The top of every file says which build it was made from and how many
entries it has: a few more than before is good, clearly fewer is not.

If the release stops at "Check icon names", make them again and commit.

## Versions

Tags of version 2 look like `V2.0.x`. From version 3 on they are `vX.Y.Z`.

## Pictures

How each picture in the What's new window was made, so that the next one is quick:

Nearly all of them take themselves: `tools/WhatsNewShots.lua`, only in the dev folder. BetterWardrobe has to be off.

| Pictures | How they are made |
|---|---|
| `a-bigger-collections-window`, `search-by-color-in-your-collection`, `choose-which-armor-types-you-see`, `a-bigger-dressing-room`, `icon-search-everywhere` | `/btm shots`, with the Collections window open on Appearances |
| `show-missing-in-your-collection` | The same, on Forever |
| `search-by-color`, `show-missing-appearances-and-sets`, `jump-to-a-page`, `collected-counts`, `search-for-outfit-icons` | `/btm shots`, at a transmogrifier |
| `copy-another-players-transmog` | At a transmogrifier, with another player as target: `/btm shots copy` |

`/btm since v3.4.0` shows the What's new window as after an update from that version.
