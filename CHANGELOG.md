# BetterTransmog

## Unreleased

### New

- **Jump to a page.** In the transmog window, click the page number under the grid, type a page and press Enter. New buttons next to the arrows take you to the first and last page. Works on the Items, Sets and Custom Sets tabs. If you use BetterWardrobe, its tabs get the same page controls instead of its own page box and buttons.
- **Copy another player's transmog.** Right-click a player and choose **Copy transmog**, use the new button on the inspect window, or target someone and type `/btm copy` (works in macros). Their look opens on your own character in the dressing room, where you can save it as a custom set. You need to be close enough to inspect them, and out of combat. The menu entry and the button can be turned off in the settings.
- **Search for outfit icons.** The window where you name an outfit and pick its icon now has a search box: type a word like `sword` or `helm fire` and only matching icons are left. It knows similar words too: `dagger` also finds knives, `cloak` finds capes. Icon names are in English.
- **Icon categories** next to it: "This outfit" shows just the icons of the outfit you are looking at, and the "Items" and "Spells" menus let you browse swords, shoulders, mounts, fire spells, classes and more.
- **Icon names:** hover over an icon to see its name, so you know what to search for to find similar ones.
- You can turn all of this off with "Search outfit icons" in the settings.
- **Show missing appearances and sets.** Tick "Show missing" in the Filter menu (called Sources on WoW Forever's Items tab) of the Items or Sets tab to also see what you have not collected yet, dimmed, after your own. Hover one to see where it comes from, click it to preview it on your character. It is never added to your outfit. Off by default. WoW Forever hides most missing appearances from addons, so there BetterTransmog brings its own list. A few items the game itself can't show yet are left out.
- **Collected counts.** The Items tab shows how much you have of the current slot ("Head: 42 / 310 collected"; on WoW Forever for the armor type you are looking at), and every card in the Sets and Custom Sets tabs shows its own count ("3/8"). Can be turned off in the settings.
- **Search by color** in the Items and Sets tabs. The new color button next to the filter shows only appearances of the color you pick:
  - **Swatches**: 14 colors, one click each.
  - **Match my outfit**: finds what goes with the colors of the outfit in the character preview.
  - **Exact color**: pick any shade with the color wheel, and choose how close the match has to be.
  - **Find similar colors**: right-click an appearance or a set. The color stays active when you switch to another slot.
- Right-click the color button to show everything again. You can turn the feature off in the settings ("Color search").
- With BetterWardrobe, this replaces its color filter in the transmog window and also works on its Sets and Extra Sets tabs. Turn "Color search" off to get BetterWardrobe's back.

## v3.3.4 (2026-12-24)

### Fixed

- **Plumber no longer brings the help button back.** Plumber's "Outfit Collection: Quick Access" feature undid parts of the enhanced transmog window each time it opened, so the help button covered the button that shows the outfit list again. BetterTransmog now turns that feature off, tells you in chat, and locks it in Plumber's settings while "Enhance the transmog window" is on. The Outfits window (`/btm`) does the same job: switch outfits anywhere. Reported by Velouria7, thank you!

## v3.3.3 (2026-12-22)

### Fixed

- **No more help button in the way.** While the transmog window is enhanced, Blizzard's help button (top left) is hidden. It covered the button that shows the outfit list again, and its help overlay pointed at the wrong places once the window was resized. It's back when you turn off "Enhance the transmog window". Reported by Velouria7, thank you!

## v3.3.2 (2026-12-19)

### Fixed

- **Outfit preview shows the right outfit the first time, for real this time.** v3.3.1 didn't fully fix it: the game sends an outfit's pieces a moment after you pick it, and the preview now updates when they arrive. Reported by Kamil, thank you!

## v3.3.1 (2026-12-19)

### Fixed

- **Outfit preview shows the right outfit the first time.** Previewing an outfit whose pieces the game hadn't loaded yet could show a mix of it and the outfit you looked at before. Those pieces now appear as soon as they load. Reported by Kamil, thank you!

## v3.3.0 (2026-12-19)

### Improved

- **Icon to wear, name to preview.** In the Outfits window, click an outfit's **name** to see it on your character, and click its **icon** to put it on, just like in Blizzard's transmog window. Pointing at an outfit no longer changes the preview.
- The Outfits window looks like the outfit list in Blizzard's transmog window: the same outfit cards, icons, dividers and **Show Currently Equipped Gear** row.
- The Outfits window's scroll bar is slimmer and only shows up when your outfits don't all fit.
- **Hide and show the outfit list** in the transmog window with the red button in the top-left corner of the character preview, styled like the close button.
- **Open and close the preview** with the expand/collapse button next to the close button. The preview is now open the first time you use the Outfits window, and clicking an outfit's name opens it too.

### Fixed

- **Lock outfits from the Outfits window**: right-click an outfit's icon to lock or unlock its appearance, so Situations won't replace it, just like on your action bars. Works anywhere, no transmogrifier needed. Reported by BlueDragon515, thank you!

## v3.2.1 (2026-12-15)

### Fixed

- With **Extended zoom** on, the character preview no longer starts zoomed far out: the transmog window and the Outfits window's preview start at Blizzard's usual distance again.
- The preview's **reset** button keeps the extended zoom range, in the transmog window and in the Outfits window's preview.

## v3.2.0 (2026-12-13)

### New

- **Shift-click an outfit** in the Outfits window to link it in chat.
- **Reorder your outfits** in the Outfits window: drag an outfit up or down the list. The order is saved for each character.

### Improved

- The What's new window has the same modern look as the Outfits window.
- To put an outfit on your action bars, drag it **out of** the Outfits window's list (dragging inside the list now reorders it).

## v3.1.0 (2026-12-04)

### New

- **Preview outfits on your character** in the Outfits window, without wearing them. Open the preview with the arrow in the title bar, then point at an outfit to see it, with the same view as the transmog window: drag to turn, scroll to zoom. The window remembers whether the preview is open.

### Improved

- The Outfits window has a fresh, modern look.

## v3.0.1 (2026-12-03)

### Improved

- **The command is now `/btm`** instead of `/bt`, which Bartender also uses. `/bettertransmog` still works.
- `/btm` on its own now opens the Outfits window. Use `/btm settings` for the settings.

## v3.0.0 (2026-12-03)

Version 3 is a complete rebuild: same idea, cleaner and lighter, and now on WoW Forever too.

### New

- **WoW Forever and Retail** from the same download.
- **Outfits window**: switch between your saved outfits anywhere, no transmogrifier needed. Open it with a left-click on the minimap button or `/bt outfits`.
  - Left-click an outfit to wear it, drag it onto your action bars. It closes during combat and comes back after.
  - Shows which outfit you are wearing, which one is locked, and the outfit swap cooldown.
  - Replaces the old "outfit swap mode", which opened Blizzard's transmog window and could cause errors in combat.
- **Drag the character preview's right edge** to make it wider or narrower; the appearance grid takes the rest. Remembered (the slider in the settings still works too).
- **Hide the outfit list** in the transmog window with the arrow on the left of the character preview, for a wider appearance grid. Remembered.
- **Addon menu**: BetterTransmog is in the addons menu next to the minimap, also when the minimap button is hidden.

### Improved

- **Rebuilt from scratch, without libraries.** BetterTransmog does nothing until you open the transmog window or the Outfits window.
- Resizing is smoother: the appearance grid only reloads when the number of columns or rows changes.
- The character preview background keeps its shape when you make the preview narrower.
- Your window size and position are kept while other windows open and close next to it.
- **BetterWardrobe**: no overlapping buttons, and its wardrobe tabs grow with the window too.
- **Plumber**: its outfit picker now works alongside BetterTransmog, which only changes the transmog window at a transmogrifier. v2 turned the picker off: turn it back on in Plumber's settings if you want it.
- **BlizzMove**: asked once to leave the transmog window to BetterTransmog, with a note in chat. You can turn it back on in BlizzMove.
- The settings button moved to the left of the title bar, away from other addons' buttons.
- Every setting can be found with the Options search box (Esc > Options > AddOns > BetterTransmog).
- **What's new window** (`/bt changelog`, Shift-click the minimap button, or the settings): after an update you get one chat line instead of a window. Turn on "Show what's new after an update" to have the window open by itself.
- `/rl` is only added when no other addon already has it.

### Removed

- The outfit swap mode inside Blizzard's transmog window: use the new Outfits window instead.
- Separate sizes for the two window modes. Your transmog window size and position are reset once by this update; your other settings carry over.

## v2.0.6

### New

- **Link outfit button**: puts a link to the outfit in the character preview into chat. Requested by Helgrymm.
- **Restore position setting**: choose whether the transmog window reopens where you left it. Requested by Helgrymm.

### Fixed

- The discount text no longer overlaps the outfit preview in outfit swap mode.
- Fixed an error when swapping outfits during combat or a boss encounter. Reported by zyera-k.

## v2.0.5 (2026-01-29)

### New

- Setting to hide the minimap button.
- **BlizzMove**: BlizzMove no longer moves the transmog window; BetterTransmog does it.
- **Plumber**: Plumber's outfit picker is turned off while BetterTransmog is enabled.

### Fixed

- Fixed an error together with the addon Kibs Item Level.
- The collapse and expand buttons point the right way. Thanks to BornabeWylde and jeriku.

## v2.0.4 (2026-01-27)

### New

- **Outfit swap mode**: an outfit preview you can open anywhere, any time, to switch between your saved outfits. Open it with the minimap button or `/bt outfits`. Thanks to Smashbru, No-Geologist3092 and Bodehn for asking for it.
- **Minimap button**: left-click for outfit swap mode, right-click for the settings.
- **Slash commands**: `/bt` or `/bettertransmog`, with `settings`, `outfits`, `changelog` and `help`.
- Bug report and feedback buttons in the settings.

### Improved

- The window remembers its size and position separately for outfit swap mode and the full window.
- The changelog window is easier to read.

## v2.0.3

### Fixed

- Fixed an error when resizing the window.

## v2.0.2

### New

- Changelog window that shows what's new after an update.
- `/rl` to reload the interface. Requested by F0ki and Jimbo.
