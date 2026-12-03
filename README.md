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
- **Extended zoom**: zoom the character preview further in and out.
- **Link outfit**: put a link to the outfit you are working on into chat.
- **Settings** button in the title bar.

### Outfits window (anywhere)

Open it with a left-click on the minimap button, from the addons menu next to the minimap, or with
`/bt outfits`.

- **Left-click** an outfit to wear it (click it again to take it off), **drag** it onto your action bars.
- "Show equipped gear" to switch back to your own gear.
- Shows which outfit you are wearing, which one is locked, and the swap cooldown. Lock outfits in
  Blizzard's transmog window.
- Closes when combat starts and comes back after.

## Commands

| Command | What it does |
|---|---|
| `/bt` or `/bettertransmog` | Open the settings |
| `/bt outfits` | Open or close the Outfits window |
| `/bt changelog` | What's new |
| `/bt reset` | Reset the transmog window's size and position |
| `/bt help` | List the commands (and which game client BetterTransmog is running on) |

## Settings

**Esc > Options > AddOns > BetterTransmog**, or right-click the minimap button. Every setting can be
found with the Options search box. Settings are saved for your whole account.

## Works with

- **BetterWardrobe (Better Wardrobe and Transmog)**: both can be used together, without overlapping buttons.
- **Plumber**: its outfit picker keeps working; BetterTransmog only changes the transmog window at a transmogrifier.
- **BlizzMove**: BetterTransmog asks BlizzMove once to leave the transmog window to it (you get a chat
  note, and can change it back in BlizzMove).

Using another addon that doesn't get along with BetterTransmog? Please let me know.

## Feedback and bugs

Please use the [GitHub issues page](https://github.com/MiauwWare/BetterTransmog/issues) (there is also a
link in the settings). For a bug, include the Lua error if there is one (`/console scriptErrors 1`) and
your other addons.

## For developers

See [CLAUDE.md](CLAUDE.md) for how the addon is built and the rules it follows, and
[RELEASING.md](RELEASING.md) for how a release is made.
