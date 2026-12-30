# BetterTransmog

## v3.5.1 (2026-12-30)

### Fixed

- **Searching in the game's options.** No more error that blames BetterTransmog for a blocked action.
  - It showed up when the search in Esc > Options also found the game's Discord setting.

## v3.5.0 (2026-12-28)

### New

- **A bigger Collections window.** Move it anywhere, and resize the Appearances tab to see many more appearances at once.

  ![A bigger Collections window](https://raw.githubusercontent.com/MiauwWare/BetterTransmog/main/media/whats-new/a-bigger-collections-window.jpg)

  - The grid gets more columns and rows as the window grows. Scroll to turn the pages, click the page number to jump to one, or use the new first and last page buttons.
  - The size only counts for Appearances. Mounts, pets, toys and the other tabs keep their own size, and the window's top-left corner stays in place when you switch.
  - Size and position are remembered. The round arrow in the title bar puts everything back to normal.
  - During combat the window can't be moved or resized.
  - You can turn this off with "Enhance the Collections window" in the settings.
  - Where: drag the title bar to move the Collections window, and its bottom-right corner on the Appearances tab to resize it.
- **Search by color in your collection.** The color search now also works in the Collections window.

  ![Search by color in your collection](https://raw.githubusercontent.com/MiauwWare/BetterTransmog/main/media/whats-new/search-by-color-in-your-collection.jpg)

  - **Match my outfit** finds what goes with what you are wearing, or with the look in the dressing room if that is open.
  - A set is also shown when just one of its other versions has the color.
  - Where: the color button next to the search box on the Appearances tab, for Items and Sets.
- **Choose which armor types you see.** Only plate? Plate and mail? Plate and cosmetic? Pick any combination.

  ![Choose which armor types you see](https://raw.githubusercontent.com/MiauwWare/BetterTransmog/main/media/whats-new/choose-which-armor-types-you-see.jpg)

  - Works in the Collections window, for every armor slot. "All armor types" shows everything again.
  - Your choice is remembered for each class.
  - Where: the "All armor types" menu above the appearances, on the Appearances tab.
- **A bigger dressing room.** Move the dressing room where you like, and make it as big as you want.

  ![A bigger dressing room](https://raw.githubusercontent.com/MiauwWare/BetterTransmog/main/media/whats-new/a-bigger-dressing-room.jpg)

  - The background is cropped to fit, so it doesn't get stretched.
  - The normal and the minimized dressing room each remember their own size. The round arrow in the title bar puts everything back to normal.
  - You can turn this off with "Enhance the dressing room" in the settings.
  - Where: drag the title bar to move it, and the bottom-right corner to resize it.
- **Show missing in your collection.** On WoW Forever, the Collections window can now list what you haven't collected yet.

  ![Show missing in your collection](https://raw.githubusercontent.com/MiauwWare/BetterTransmog/main/media/whats-new/show-missing-in-your-collection.jpg)

  - Hover over a missing appearance to see where it comes from.
  - On Retail the game can already do this: tick "Not Collected" in the same menu.
  - Where: tick "Show missing" in the Filter menu of the Appearances tab. It is off until you do.
- **Icon search everywhere.** Search icons by name wherever you pick one, not just for outfits.

  ![Icon search everywhere](https://raw.githubusercontent.com/MiauwWare/BetterTransmog/main/media/whats-new/icon-search-everywhere.jpg)

  - It works for macros, equipment sets, bank tabs and guild bank tabs, and in other addons that use the game's icon window.
  - The first button shows the icons that belong there: **My spells** for a macro, **Equipped** for an equipment set, **This outfit** for an outfit.
  - The setting is now called "Icon search".
  - Where: any window where you choose a name and an icon.

### Improved

- **Settings on separate pages.** Options are now sorted into pages, so you find them faster.
  - Everything you had set stays as it was.
  - The search box of the game's Options still finds every setting.
  - Where: Esc > Options > AddOns, then expand BetterTransmog in the list on the left.
- **A simpler version list.** "All versions" in the What's new window is now one plain list.
- **Wider outfit preview.** You can now change the width of the preview in the Outfits window.
  - It also gets wider by itself when you make the window tall, so it no longer turns long and thin.
  - Your whole character stays in view at any width.
  - Where: drag the bottom-right corner of the Outfits window while the preview is open.
- **Whole character in a wide transmog preview.** A very wide character preview no longer makes your character too big to fit.
- **The outfit preview remembers your zoom.** The Outfits window keeps the last zoom level for each of your characters.

## v3.4.0 (2026-12-25)

### New

- **Search by color.** Pick a color and see only the appearances and sets that match.

  ![Search by color](https://raw.githubusercontent.com/MiauwWare/BetterTransmog/main/media/whats-new/search-by-color.jpg)

  - Choose one of 14 colors, or any shade with the color wheel (**Exact color**). You decide how close the match has to be.
  - **Match my outfit** finds what goes with the outfit in the character preview.
  - Right-click an appearance or a set and choose **Find similar colors**. The color stays active when you switch to another slot.
  - Right-click the color button to show everything again. You can turn the feature off in the settings ("Color search").
  - With BetterWardrobe, this replaces its color filter in the transmog window and also works on its Sets and Extra Sets tabs. Turn "Color search" off to get BetterWardrobe's back.
  - Where: the color button next to the filter, on the Items and Sets tabs.
- **Show missing appearances and sets.** See what you haven't collected yet, and where it comes from.

  ![Show missing appearances and sets](https://raw.githubusercontent.com/MiauwWare/BetterTransmog/main/media/whats-new/show-missing-appearances-and-sets.jpg)

  - Missing ones are dimmed and come after your own. Hover over one to see its source, click it to preview it on your character. It is never added to your outfit.
  - WoW Forever hides most missing appearances from addons, so there BetterTransmog brings its own list. A few items the game itself can't show yet are left out.
  - Where: tick "Show missing" in the Sources menu of the Items tab or the Filter menu of the Sets tab. It is off until you do.
- **Copy another player's transmog.** Right-click a player to see their look on your own character.

  ![Copy another player's transmog](https://raw.githubusercontent.com/MiauwWare/BetterTransmog/main/media/whats-new/copy-another-players-transmog.jpg)

  - It opens in the dressing room, where you can save it as a custom set.
  - You need to be close enough to inspect them, and out of combat.
  - The menu entry and the inspect window's button can be turned off in the settings.
  - Where: **Copy transmog** in a player's right-click menu, on the inspect window, or `/btm copy` for your target (works in macros).
- **Search for outfit icons.** Type `sword` instead of scrolling through thousands of icons.

  ![Search for outfit icons](https://raw.githubusercontent.com/MiauwWare/BetterTransmog/main/media/whats-new/search-for-outfit-icons.jpg)

  - It knows similar words too: `dagger` also finds knives, `cloak` finds capes. Icon names are in English.
  - **This outfit** shows just the icons of the outfit you are looking at. The **Items** and **Spells** menus let you browse swords, shoulders, mounts, fire spells, classes and more.
  - Hover over an icon to see its name, so you know what to search for to find similar ones.
  - You can turn this off with "Search outfit icons" in the settings.
  - Where: the window where you name an outfit and pick its icon.
- **Jump to a page.** Click the page number under the grid and type the one you want.

  ![Jump to a page](https://raw.githubusercontent.com/MiauwWare/BetterTransmog/main/media/whats-new/jump-to-a-page.jpg)

  - New buttons next to the arrows take you to the first and last page.
  - If you use BetterWardrobe, its tabs get the same page controls instead of its own page box and buttons.
  - Where: under the grid on the Items, Sets and Custom Sets tabs.
- **Collected counts.** See how much of a slot or set you already have, like 42 / 310.

  ![Collected counts](https://raw.githubusercontent.com/MiauwWare/BetterTransmog/main/media/whats-new/collected-counts.jpg)

  - The Items tab counts the slot you are looking at (on WoW Forever: for the armor type you are looking at). Every card on the Sets and Custom Sets tabs shows its own count, like 3/8.
  - Can be turned off in the settings.
  - Where: the Items, Sets and Custom Sets tabs.

### Improved

- **A new What's new window.** It shows the changes at a glance and opens by itself after an update.
  - Click a line to read more about it.
  - The "All versions" button takes you to the notes of any earlier version.
  - It is now on for everyone. To turn it off, untick "Show this after an update" at the bottom of the window. It then stays off.

## v3.3.4 (2026-12-24)

### Fixed

- **Plumber no longer brings the help button back.** BetterTransmog now turns off the Plumber feature that did this.
  - Plumber's "Outfit Collection: Quick Access" undid parts of the enhanced transmog window each time it opened, so the help button covered the button that shows the outfit list again.
  - BetterTransmog tells you in chat, and locks the feature in Plumber's settings while "Enhance the transmog window" is on.
  - The Outfits window (`/btm`) does the same job: switch outfits anywhere.
  - Reported by Velouria7, thank you!

## v3.3.3 (2026-12-22)

### Fixed

- **No more help button in the way.** Blizzard's help button (top left) is hidden while the transmog window is enhanced.
  - It covered the button that shows the outfit list again, and its help overlay pointed at the wrong places once the window was resized.
  - It's back when you turn off "Enhance the transmog window".
  - Reported by Velouria7, thank you!

## v3.3.2 (2026-12-19)

### Fixed

- **Outfit preview, fixed for real this time.** It now shows the right outfit the first time.
  - v3.3.1 didn't fully fix it: the game sends an outfit's pieces a moment after you pick it, and the preview now updates when they arrive.
  - Reported by Kamil, thank you!

## v3.3.1 (2026-12-19)

### Fixed

- **Outfit preview shows the right outfit the first time.** It could show a mix with the outfit you looked at before.
  - This happened with outfits whose pieces the game hadn't loaded yet. Those pieces now appear as soon as they load.
  - Reported by Kamil, thank you!

## v3.3.0 (2026-12-19)

### Improved

- **Icon to wear, name to preview.** Click an outfit's icon to put it on, or its name to see it on your character.
  - This is in the Outfits window, and works just like in Blizzard's transmog window.
  - Pointing at an outfit no longer changes the preview.
- **Same look as Blizzard's outfit list.** The Outfits window has the same outfit cards, icons and dividers.
  - It also has the same **Show Currently Equipped Gear** row.
- **Slimmer scroll bar.** The Outfits window only shows it when your outfits don't all fit.
- **Hide and show the outfit list.** Use the red button in the top-left corner of the character preview.
  - This is in the transmog window. The button is styled like the close button.
- **Open and close the preview.** Use the expand/collapse button next to the Outfits window's close button.
  - The preview is now open the first time you use the Outfits window.
  - Clicking an outfit's name opens it too.

### Fixed

- **Lock outfits from the Outfits window.** Right-click an outfit's icon to lock or unlock its appearance.
  - Situations won't replace a locked outfit, just like on your action bars.
  - Works anywhere, no transmogrifier needed.
  - Reported by BlueDragon515, thank you!

## v3.2.1 (2026-12-15)

### Fixed

- **Extended zoom no longer starts far away.** The character preview starts at Blizzard's usual distance again.
  - With **Extended zoom** on, it started zoomed far out, in the transmog window and in the Outfits window's preview.
- **Reset keeps the extended zoom range.** This goes for the **reset** button of both previews.
  - The one in the transmog window and the one in the Outfits window.

## v3.2.0 (2026-12-13)

### New

- **Link outfits in chat.** Shift-click an outfit in the Outfits window.
- **Reorder your outfits.** Drag an outfit up or down the list in the Outfits window.
  - The order is saved for each character.

### Improved

- **What's new window.** It has the same modern look as the Outfits window.
- **Outfits on your action bars.** Drag an outfit out of the Outfits window's list to put it there.
  - Dragging inside the list now reorders it.

## v3.1.0 (2026-12-04)

### New

- **Preview outfits on your character.** See an outfit in the Outfits window without wearing it.
  - Open the preview with the arrow in the title bar, then point at an outfit to see it.
  - It has the same view as the transmog window: drag to turn, scroll to zoom.
  - The window remembers whether the preview is open.

### Improved

- **A fresh, modern look.** The Outfits window has been restyled.

## v3.0.1 (2026-12-03)

### Improved

- **The command is now `/btm`.** It was `/bt`, which Bartender also uses.
  - `/bettertransmog` still works.
- **`/btm` opens the Outfits window.** Use `/btm settings` for the settings.

## v3.0.0 (2026-12-03)

Version 3 is a complete rebuild: same idea, cleaner and lighter, and now on WoW Forever too.

### New

- **WoW Forever and Retail.** One download works on both.
- **Outfits window.** Switch between your saved outfits anywhere, no transmogrifier needed.
  - Left-click an outfit to wear it, or drag it onto your action bars.
  - It closes during combat and comes back after.
  - It shows which outfit you are wearing, which one is locked, and the outfit swap cooldown.
  - It replaces the old "outfit swap mode", which opened Blizzard's transmog window and could cause errors in combat.
  - Where: left-click the minimap button, or `/bt outfits`.
- **Make the preview wider or narrower.** Drag the character preview's right edge; the appearance grid takes the rest.
  - The width is remembered. The slider in the settings still works too.
- **Hide the outfit list.** Get a wider appearance grid in the transmog window.
  - Your choice is remembered.
  - Where: the arrow on the left of the character preview.
- **Addon menu.** BetterTransmog is in the addons menu next to the minimap.
  - Also when the minimap button is hidden.

### Improved

- **Rebuilt from scratch, without libraries.** It does nothing until you open the transmog window or the Outfits window.
- **Smoother resizing.** The appearance grid only reloads when the number of columns or rows changes.
- **Preview background.** It keeps its shape when you make the character preview narrower.
- **Window size and position.** Both are kept while other windows open and close next to it.
- **BetterWardrobe.** No overlapping buttons, and its wardrobe tabs grow with the window too.
- **Plumber.** Its outfit picker now works alongside BetterTransmog.
  - BetterTransmog only changes the transmog window at a transmogrifier.
  - v2 turned the picker off: turn it back on in Plumber's settings if you want it.
- **BlizzMove.** It is asked once to leave the transmog window to BetterTransmog.
  - You get a note in chat, and you can turn it back on in BlizzMove.
- **Settings button.** It moved to the left of the title bar, away from other addons' buttons.
- **Search the settings.** Every setting can be found with the Options search box.
  - Where: Esc > Options > AddOns > BetterTransmog.
- **What's new window.** After an update you get one chat line instead of a window.
  - Turn on "Show what's new after an update" to have the window open by itself.
  - Where: `/bt changelog`, Shift-click the minimap button, or the settings.
- **The `/rl` command.** It is only added when no other addon already has it.

### Removed

- **The old outfit swap mode.** Use the new Outfits window instead of this mode in Blizzard's transmog window.
- **Separate sizes for the two window modes.** Your transmog window size and position are reset once by this update.
  - Your other settings carry over.

## v2.0.6 (2026-02-09)

### New

- **Link outfit button.** It puts a link to the outfit in the character preview into chat.
  - Requested by Helgrymm.
- **Restore position setting.** Choose whether the transmog window reopens where you left it.
  - Requested by Helgrymm.

### Fixed

- **Discount text.** It no longer overlaps the outfit preview in outfit swap mode.
- **Swapping outfits in combat.** Fixed an error during combat or a boss encounter.
  - Reported by zyera-k.

## v2.0.5 (2026-01-29)

### New

- **Hide the minimap button.** There is now a setting for it.
- **BlizzMove support.** BlizzMove no longer moves the transmog window; BetterTransmog does it.
- **Plumber support.** Plumber's outfit picker is turned off while BetterTransmog is enabled.

### Fixed

- **Kibs Item Level.** Fixed an error when you use this addon together with BetterTransmog.
- **Collapse and expand buttons.** They point the right way now.
  - Thanks to BornabeWylde and jeriku.

## v2.0.4 (2026-01-27)

### New

- **Outfit swap mode.** Open an outfit preview anywhere, any time, to switch between your saved outfits.
  - Thanks to Smashbru, No-Geologist3092 and Bodehn for asking for it.
  - Where: the minimap button, or `/bt outfits`.
- **Minimap button.** Left-click for outfit swap mode, right-click for the settings.
- **Slash commands.** Type `/bt` or `/bettertransmog`, with `settings`, `outfits`, `changelog` or `help`.
- **Bug report and feedback buttons.** You find them in the settings.

### Improved

- **Window size and position.** They are remembered separately for outfit swap mode and the full window.
- **A clearer changelog window.** It is easier to read.

## v2.0.3 (2026-01-23)

### Fixed

- **Resizing the window.** It no longer causes an error.

## v2.0.2 (2026-01-23)

### New

- **Changelog window.** It shows what's new after an update.
- **Reload command.** Type `/rl` to reload the interface.
  - Requested by F0ki and Jimbo.
