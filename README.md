# BetterTransmog

A better transmog window for World of Warcraft: **move it, resize it, and see more appearances at once**.
Plus a compact **Outfits window** to switch between your saved outfits anywhere.

Works on **Retail** and **WoW Forever**, from the same download. No libraries, and it does nothing until
you open the transmog window or the Outfits window.

Made with love by Miauwware (pookie).

## Features

### Transmog window (at a transmogrifier)

- **Move it**: drag the title bar.
- **Resize it**: drag the bottom-right corner. The appearance grid (Items, Sets, Custom Sets) gets as
  many columns and rows as fit. BetterWardrobe's tabs grow with it too.
- **Remembers** its size and position, also while other windows open and close next to it.
- **Character preview width**: drag the preview's right edge to make the model narrower for a bigger
  grid, or wider to see more detail (or use the slider in the settings).
- **Hide the outfit list** with the arrow on the left of the character preview.
- **Jump to a page**: click the page number under the grid and type one, or use the first and last page
  buttons.
- **Extended zoom**: zoom the character preview further in and out.
- **Show missing**: also list the appearances and sets you have not collected, dimmed, with where they
  come from. Click one to preview it (Filter menu of the Items and Sets tabs, off by default).
- **Collected counts**: "Head: 42 / 310 collected" on the Items tab, "3/8" on set cards.
- **Link outfit**: put a link to the outfit you are working on into chat.
- **Search outfit icons**: find an outfit's icon by name instead of scrolling through thousands, browse
  categories like swords, shoulders or fire spells, or show only the icons of the outfit itself.
- **Search by color**: the color button next to the filter finds appearances and sets by color, by an exact
  shade, or matching the outfit you are wearing in the preview. Right-click an appearance to find similar colors.
- **Settings** button in the title bar.

### Outfits window (anywhere)

Open it with a left-click on the minimap button, from the addons menu next to the minimap, or with
`/btm`.

- **Left-click** an outfit to wear it (click it again to take it off).
- **Drag** an outfit up or down to reorder the list; the order is saved for each character.
- **Drag** an outfit out of the list to put it on your action bars.
- "Show equipped gear" to switch back to your own gear.
- Shows which outfit you are wearing, which one is locked, and the swap cooldown. Lock outfits in
  Blizzard's transmog window.
- Closes when combat starts and comes back after.

### Copy a transmog

See another player's look on your own character, in Blizzard's dressing room, and save it there as a custom set.

- **Right-click** a player (portrait, party or raid frame, or a nearby player's name in chat) and choose **Copy transmog**.
- **Copy transmog** button on the inspect window.
- `/btm copy` for your target, also in macros.

You need to be close enough to inspect the player, and out of combat.

## Commands

| Command | What it does |
|---|---|
| `/btm` or `/bettertransmog` | Open or close the Outfits window |
| `/btm copy` | See your target's transmog on your character |
| `/btm settings` | Open the settings |
| `/btm changelog` | What's new |
| `/btm reset` | Reset the transmog window's size and position |
| `/btm help` | List the commands (and which game client BetterTransmog is running on) |

## Settings

**Esc > Options > AddOns > BetterTransmog**, or right-click the minimap button. Every setting can be
found with the Options search box. Settings are saved for your whole account.

## Works with

- **BetterWardrobe (Better Wardrobe and Transmog)**: both can be used together, without overlapping buttons.
- **Plumber**: its "Outfit Collection: Quick Access" feature conflicts with the enhanced transmog window, so BetterTransmog turns it off and locks it in Plumber's settings. To use it, turn off "Enhance the transmog window".
- **BlizzMove**: BetterTransmog asks BlizzMove once to leave the transmog window to it (you get a chat
  note, and can change it back in BlizzMove).

Using another addon that doesn't get along with BetterTransmog? Please let me know.