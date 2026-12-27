# BetterTransmog guide

How everything works in the current version. For what changed when, see [What's new](../CHANGELOG.md).

- [Transmog window](#transmog-window)
- [Finding appearances](#finding-appearances)
- [Collections window](#collections-window)
- [Dressing room](#dressing-room)
- [Icon search](#icon-search)
- [Outfits window](#outfits-window)
- [Copy a transmog](#copy-a-transmog)
- [Commands](#commands)
- [Settings](#settings)
- [Works with](#works-with)

## Transmog window

At a transmogrifier:

- **Move it**: drag the title bar.
- **Resize it**: drag the bottom-right corner. The appearance grid (Items, Sets, Custom Sets) gets as many
  columns and rows as fit.
- **It remembers** its size and position, also while other windows open and close next to it.
- **Preview width**: drag the character preview's right edge. Narrower gives a bigger grid, wider shows more detail.
- **Hide the outfit list**: click the red button in the top-left corner of the character preview.
- **Extended zoom**: zoom the character preview further in and out with the mouse wheel.
- **Link outfit**: the button on the character preview puts a link to the outfit you are working on into chat.
- **Search icons** where you name an outfit and pick its icon: see [Icon search](#icon-search).
- **Settings**: the button in the title bar.

## Finding appearances

### Search by color

The color button next to the filter, on the Items and Sets tabs:

- Pick one of 14 colors, or any shade with **Exact color**.
- **Match my outfit** finds what goes with the outfit in the character preview.
- **Match closeness** sets how close a match has to be.
- Right-click an appearance or a set and choose **Find similar colors**.
- Right-click the color button to show everything again.

### Show missing

Lists the appearances and sets you have not collected yet, dimmed, after your own. Hover over one to see where it
comes from, click it to preview it. It is never added to your outfit.

Tick "Show missing" in the **Sources** menu of the Items tab or the **Filter** menu of the Sets tab. It is off by default.

On WoW Forever, a few items the game itself can't show yet are left out.

### Collected counts

The Items tab shows how much of a slot you have ("Head: 42 / 310 collected"), and every card on the Sets and Custom Sets
tabs shows its own count ("3/8").

### Jump to a page

Click the page number under the grid and type the page you want. The buttons next to the arrows go to the first and
last page.

## Collections window

On the Appearances tab of the game's Collections window:

- **Move it**: drag the title bar. This works on every tab, and all tabs share one position.
- **Resize it**: drag the bottom-right corner. The grid gets as many columns and rows as fit. The other tabs (mounts,
  pets, toys, ...) keep Blizzard's size; the window changes size away from the tab buttons, so those stay put.
- **Reset it**: the round arrow in the title bar puts size and position back to normal. It is there once you changed something.
- **Pages**: scroll with the mouse wheel, click the page number under the grid to type one, or use the first and last page
  buttons.
- **Armor types**: the menu above the grid, for every armor slot. Tick any combination of cloth, leather, mail, plate and
  "Cosmetic and other". It is remembered for each class.
- **Search by color**: the color button next to the search box, for Items and Sets. It works as in the transmog window,
  but **Match my outfit** looks at what you are wearing, or at the dressing room if that is open.
- **Show missing** (WoW Forever): tick it in the **Filter** menu to also list what you have not collected. On Retail the
  game's own "Not Collected" in that menu does this.

It can't be moved or resized during combat. Turn all of this off with "Enhance the Collections window" in the settings.

## Dressing room

- **Move it**: drag the title bar.
- **Resize it**: drag the bottom-right corner. The normal and the minimized dressing room each remember their own size.
- **Reset it**: the round arrow in the title bar. It is there once you changed something.

Turn it off with "Enhance the dressing room" in the settings.

## Icon search

Wherever the game lets you pick an icon (outfits, macros, equipment sets, bank and guild bank tabs, and other addons that
use the same window):

- **Search** by name. Similar words count too: `dagger` also finds knives. Icon names are in English.
- **My spells**, **Equipped** or **This outfit** shows only the icons that belong to what you are editing.
- The **Items** and **Spells** menus have categories, like swords, shoulders, mounts or fire spells.
- Hover over an icon to see its name.

## Outfits window

Open it anywhere: left-click the minimap button, use the addons menu next to the minimap, or type `/btm`.

| Do this | To |
|---|---|
| Click an outfit's icon | Wear it, or take it off if you are wearing it |
| Click an outfit's name | See it on your character |
| Right-click an outfit's icon | Lock or unlock its appearance, so Situations won't replace it |
| Shift-click an outfit | Link it in chat |
| Drag an outfit up or down | Reorder the list; the order is saved for each character |
| Drag an outfit out of the list | Put it on your action bars |

- "Show Currently Equipped Gear" switches back to your own gear.
- It shows which outfit you are wearing, which one is locked, and the swap cooldown.
- The button next to the close button opens and closes the character preview.
- Drag the bottom-right corner to change the height, and with the preview open also its width.
- The preview remembers how far you zoomed in, for each character.
- It closes when combat starts and comes back after.

## Copy a transmog

See another player's look on your own character, in Blizzard's dressing room, and save it there as a custom set.

- **Right-click** a player (portrait, party or raid frame, or a nearby player's name in chat) and choose **Copy transmog**.
- Use the **Copy transmog** button on the inspect window.
- Type `/btm copy` for your target. This also works in macros.

You need to be close enough to inspect the player, and out of combat.

## Commands

| Command | What it does |
|---|---|
| `/btm` or `/bettertransmog` | Open or close the Outfits window |
| `/btm copy` | See your target's transmog on your character |
| `/btm settings` | Open the settings |
| `/btm changelog` | What's new |
| `/btm kofi` | Buy me a coffee: shows the link to my Ko-fi page |
| `/btm reset` | Reset the size and position of the transmog window, Collections window and dressing room |
| `/btm help` | List the commands (and which game client BetterTransmog is running on) |

The minimap button: left-click for the Outfits window, right-click for the settings, Shift-click for what's new, drag to
move it.

## Settings

**Esc > Options > AddOns > BetterTransmog**, or right-click the minimap button. Most features can be turned off
there, and the Options search box finds every setting. Settings are saved for your whole account.

Expand BetterTransmog in the list on the left to see its pages:

- **BetterTransmog** itself: the Outfits window, the minimap button, window positions, and what's new
- **Transmog window**: resizing, the character preview, missing appearances and collected counts
- **Collections window**: resizing, and missing appearances (WoW Forever)
- **Dressing room**: resizing, and the "Copy transmog" buttons
- **Search**: color search and icon search

## Works with

- **BetterWardrobe (Better Wardrobe and Transmog)**: both work together, without overlapping buttons. Its tabs grow with
  the window, and get BetterTransmog's page controls and color search. Turn "Color search" off to get BetterWardrobe's own
  color filter back. In the Collections window it shows its own Appearances tab, which stays as it is.
- **Plumber**: its "Outfit Collection: Quick Access" feature conflicts with the enhanced transmog window, so
  BetterTransmog turns it off and locks it in Plumber's settings. To use it, turn off "Enhance the transmog window".
- **BlizzMove**: BetterTransmog asks BlizzMove once to leave the transmog window, Collections window and dressing room to it. You get a chat
  note, and can change it back in BlizzMove.

Using another addon that doesn't get along with BetterTransmog?
[Please let me know](https://github.com/MiauwWare/BetterTransmog/issues).
