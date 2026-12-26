# BetterTransmog — project spec for AI assistants

World of Warcraft addon for **Forever** and **Retail**, one TOC and one zip
(`## Interface: 120107, 16001`). Forever runs the modern client with the same outfit-based transmog UI
as Retail (`Blizzard_Transmog`, `C_TransmogOutfitInfo`, `TransmogFrame`); the frame tree and APIs are the
same on both. No external libraries; plain Lua/XML + Blizzard API.
Optional integrations: **BetterWardrobe**, **BlizzMove**, **Plumber** (see `Integrations.lua`).

Version 3 is a rebuild from scratch of v2 (which used LibRu, LibDBIcon and a module system). v3 keeps
v2's features except the "outfit swap mode" that repurposed Blizzard's transmog window (replaced by the
Outfits window). Repository: https://github.com/MiauwWare/BetterTransmog — CurseForge `1419088`, Wago `O67DDgK3`.

Author / credit: **Miauwware (pookie)** — "Made with love by Miauwware (pookie)" must stay in the TOC
(`## Author`, `## Notes`) and the settings page (last row). Write the name exactly like that.

## What it does (user requirements — do not regress)

1. **Transmog window, at a transmogrifier** (setting "Enhance the transmog window", default on):
   drag the title bar to move it, drag the bottom-right corner to resize it. Size and position are
   remembered ("Remember window position" can turn the position part off).
2. Every panel follows the window size; the **appearance grids** (Items, Sets, Custom Sets, and other
   addons' tabs built on Blizzard's paged grid) get as many columns and rows as fit.
3. **Character preview width** (450–900): drag the preview's right edge (splitter; the wardrobe keeps
   its minimum width) or use the setting slider, both applied live and saved to `previewWidth`.
   **Outfit list collapse** button (remembered).
   **Page select**: `|<  <  Page 3 / 27  >  >|` under every grid; click the number to type a page.
4. **Extended zoom** on the character preview; **Link outfit** button (chat link of the previewed outfit).
   **Icon search** in **every** icon popup of the game (setting "Icon search", default on): outfits, macros,
   equipment sets, bank and guild bank tabs, other addons' popups built on Blizzard's template. Search box (also finds
   similar words) + All / the popup's own icons ("This outfit", "Equipped", "My spells"; hidden if it has none) /
   Items / Spells (menus of categories), and the icon's name on hover. In the popup itself, never a separate window.
5. **Outfits window** usable anywhere. Each row is two parts, like Blizzard's outfit list: click the
   **icon** = wear (again = take it off), click the **name** = select it and show it in the preview
   (opens the preview if closed). Drag a row to reorder the list (order saved per character), drag it
   out of the list to put it on action bars, "show equipped gear" row, active/locked/cooldown shown.
   **Preview** as its collapsible right side: expand/collapse button in the title bar next to the close button, drawn like it (`RedButton-Expand`/`-Condense`; gray square + eye fallback)
   (**open by default**, closing it is remembered). No hover preview.
   Shift-click a row: link the outfit in chat. **Right-click the icon: toggle the lock** (like an
   outfit on the action bars, see Taint). Closes at combat start, reopens after; disabled during encounter restrictions.
6. Minimap button (left: Outfits, right: settings, Shift: what's new, drag: move) + Addon Compartment entry.
7. **All settings are findable via the Options search box.**
   **Show missing** ("Show missing" in Blizzard's Filter menus of the Items and Sets tabs, two settings, off by
   default): uncollected appearances / sets with no pieces in the same grid, dimmed, after the collected ones.
   Click = preview on the character only: **never pending, never costs money, never blocks applying**.
   **Counts** (one setting, on): "Head: 42 / 310 collected" on the Items tab, "3/8" on Sets/Custom Sets cards.
8. Works **together with BetterWardrobe** (no overlapping buttons, its tabs reflow too), Plumber and BlizzMove.
   Plumber's "Outfit Collection: Quick Access" is **locked off while "Enhance" is on** (it undoes our layout
   on every open): turned off with a chat line, greyed out in Plumber's settings with the reason.
9. **Copy another player's transmog**: "Copy transmog" in players' right-click menus, a button on the inspect
   window (setting "Copy transmog buttons", default on) and `/btm copy` (target). Opens the look on your own
   character in **Blizzard's dressing room**; no own window, nothing saved automatically.
10. **As lightweight as possible** (see Performance rules).
11. **Search by color** (setting "Color search", default on) in the Items and Sets tabs: a color button left of the
   Filter button opens a popup with 14 swatches, "Match my outfit" (colors of the previewed outfit without the slot
   being picked), "Exact color..." (Blizzard's color picker) and a match closeness slider (not for swatches);
   right-click an appearance/set > "Find similar colors". One choice for both tabs, kept while switching slots and
   tabs, cleared when the window closes. Appearances without color data are hidden, the "hide slot" card stays,
   weapon enchants are never filtered, an empty result says so.
12. **Collections window** (setting "Enhance the Collections window", default on): movable on all tabs with one remembered
   position; **only the Appearances tab is resizable**, with its own remembered size, the other tabs get Blizzard's
   size back; the tab buttons never move under the mouse. Appearances > Items gets more columns and rows, our page
   controls and color search (Sets: color search in its list). "Show missing" there on Forever only: Retail's own
   filter menu has "Not Collected". **Armor types**: any combination of cloth, leather, mail, plate and "cosmetic and other"
   on the armor slots, saved per class; no choice = all. The mouse wheel turns the pages.
13. **Dressing room** (setting "Enhance the dressing room", default on): movable, resizable, both remembered; its normal and
   minimized forms have their own size. Both this window and the Collections window have a reset button in the title bar,
   visible only while there is something to reset.

## Taint (read before touching Window.lua / Layout.lua / Extras.lua)

v2's worst bug was a taint error from opening Blizzard's transmog window from addon code. Rules:

- **Never show, hide, ShowUIPanel/HideUIPanel or toggle `TransmogFrame` from addon code**, and never call
  `UpdateUIPanelPositions` or other panel-manager functions. Only Blizzard opens and closes it.
- Only `hooksecurefunc` and `HookScript` on Blizzard objects. **Never write fields or attributes on
  Blizzard frames** (no `TransmogFrame.myThing = …`, no `SetAttribute`). Our state lives in file locals,
  weak-keyed where keyed by Blizzard frames. In particular never set `centerFrameSkipAnchoring`: it is
  read by the secure panel manager. Instead, Window.lua re-applies the position after `ShowUIPanel`,
  `HideUIPanel` and `UpdateUIPanelPositions` (post-hooks).
- Method calls that change layout (`SetPoint`, `SetSize`, `SetMovable`, `SetResizable`, `StartMoving`,
  `SetTexCoord`) on these non-protected frames are fine and are what v2 did too.
- `UpdateLayouts()` on Blizzard's paged grids is the one Blizzard method we call; only when the
  column/row count or (after a resize ends) the view size changed.
- Outfit name/icon popup (IconPicker.lua, `TransmogFrame.OutfitPopup`): `C_TransmogOutfitInfo.AddNewOutfit` is
  marked `HasRestrictions` in the API docs, so assume it fails when tainted and keep the Okay path clean. Okay reads only `popup.mode`,
  `popup.outfitData`, the name box's text and `SelectedIconButton:GetIconTexture()` (widget state, carries no
  taint). We never write or call anything that writes the first two, never call `Show`/`Hide`/`OkayButton_OnClick`
  on the popup, and never call its `SetIconFilter*` or `iconDataProvider:SetIconTypes` (they write
  `iconFilter`/`requestedIconTypes`). What our calls do taint: the `IconSelector` grid (`getSelectionByIndex`,
  `selectedIndex`, its scroll box) and the "current icon" text's layout; nothing Okay reads. Nothing is touched
  until the player searches or filters; Blizzard's `OnShow` installs its own list again each time.
  The same goes for every other icon popup (macros, equipment sets, bank and guild bank tabs): their Okay handlers were
  checked to read only the name box, that icon texture and fields we never write. Check again when Blizzard changes one.
- Changing the displayed outfit is **protected** (`ChangeDisplayedOutfit`, `ClearDisplayedOutfit`,
  `ChangeToOutfit` → ADDON_ACTION_FORBIDDEN from addon code; the API docs don't say so). The Outfits
  window's rows are plain frames with two buttons: `row.Action` (the icon) is a
  `SecureActionButtonTemplate` button with `type1 = "outfit"`, `action` = `toggle`/`clear`,
  `outfit-index` = `playerFacingOutfitIndex` (Blizzard's `SECURE_ACTIONS.outfit`); `row.Select` (the
  name card) is a plain button whose `OnClick` selects/previews (our code, nothing protected).
  Never `SetScript("OnClick")` on the secure icon; set its attributes and the rows' anchors/visibility
  only out of combat. Their whole anchor chain (row, scroll frame, content, …) must be frames only,
  never a texture/font string.
  The window hides on `PLAYER_REGEN_DISABLED` (last moment it can) and reopens on
  `PLAYER_REGEN_ENABLED`. It never opens TransmogFrame.
- Outfit preview (OutfitPreview.lua) calls `C_TransmogOutfitInfo.ChangeViewedOutfit` (not protected)
  to read an outfit with `GetViewedOutfitSlotInfo`. Its `VIEWED_TRANSMOG_OUTFIT_*` events are synchronous,
  but Blizzard's transmog window only registers them while shown, so **never call it while
  `TransmogFrame` is shown** (it owns the viewed outfit and its pending changes then). No restore
  needed: the window views the active outfit again when it opens. The preview is driven by the
  non-secure name cards (`Preview.Select`, or `SetPreviewOpen(true, id)` when closed). Shift-click
  linking: on the secure icon `shift-type1` = `ATTRIBUTE_NOOP` and a `PostClick` script builds the link
  (never `OnClick`); the name card links from its own `OnClick`. Opening/closing the preview resizes
  the window (moves the secure rows), so it is refused in combat.
- Outfits window lock: `ChangeDisplayedOutfit(…, toggleLock)` is protected and the secure "outfit" action
  (and `/outfit`; both call `ChangeToOutfit`) has no lock. Action bars lock through the game:
  `UseAction(slot, nil, "RightButton")` on an outfit action. So the icon's `type2` is Blizzard's secure
  `action` type with `action2` = a slot holding that outfit (the icon has no ID, so `CalculateAction`
  reads `action2`; `action` stays the outfit action's `toggle`/`clear`). `PreClick` (out of combat)
  finds the outfit on the bars (`GetActionInfo` / `C_ActionBar.IsEquippedGearOutfitAction`), else
  borrows the highest empty slot (never 121–144: override/possess/temp bars) with `PickupOutfit` +
  `PlaceAction` + `ClearCursor`, checks it took, and sets the attributes; `PostClick` empties a
  borrowed slot (`PickupAction` + `ClearCursor`) and resets `type2` to `ATTRIBUTE_NOOP`. Nothing is
  drawn between the two, so the bars never show it. Lock changes fire `TRANSMOG_DISPLAYED_OUTFIT_CHANGED`.
  Tooltips: the icon shows Blizzard's tooltip (its "Right Click to toggle lock" is true there); the
  name card's is built with `GameTooltip:ProcessInfo` and a `linePreCall` that cuts the outfit spell's
  description after its first paragraph (the lock part, spells 1247613/1247917), plus our hint.
- Outfits window reordering: `OnDragStart`/`OnDragStop` on both parts of a row; the list is sorted before rows are
  filled (rows keep fixed anchors, only their contents/attributes change); the drag ghost and insertion
  line are non-secure frames nothing secure anchors to. Leaving the list column mid-drag calls
  `PickupOutfit` (drag to action bars). The window's OnHide (also at combat start) cancels the drag.
- Copy transmog (CopyTransmog.lua): menu entries only through `Menu.ModifyMenu` (Blizzard runs it in a
  `securecallfunction`, the unit menu's own entries stay clean). `DressUpItemTransmogInfoList` opens
  `DressUpFrame` with `ShowUIPanel`, which refuses addon code in combat (`CheckProtectedFunctionsAllowed`)
  and while dead: check first, never in combat. Inspect data is one shared client buffer
  (`GetInspectItemTransmogInfoList` = whoever was inspected last): read it inside `INSPECT_READY` with the
  matching GUID, inspect only on a click, never call `ClearInspectPlayer`, never inspect somebody else while
  `InspectFrame`/`PlayerSpellsFrame` shows inspect data. `UnitGUID`/`UnitName` can be secret there.
  Blizzard's own "View in Dressing Room" button exists on both clients but is hidden on Forever.
- Missing appearances (Missing.lua): Blizzard's item card selects on click, and its arrow keys / "page to the
  selected appearance" walk every grid element and may select `element.appearanceInfo` with any usable source,
  **collected or not**. So our cards have their own template key (own pool, own click handler), and our item
  elements put a stand-in (the last collected appearance) in `appearanceInfo` and the missing one in
  `element.real`, which `ns.Grid` hands to filters. Keep both. The preview only calls methods of the character
  preview's actor and restores it on `RefreshSlots`, on another choice, or when clicked again.
- `C_TransmogCollection.SetUncollectedShown` is shared with the Collections window (Forever's turns it off):
  set only while the Items tab shows missing ones, restored on hide/logout, never set from the collection or
  search events it fires itself.
- BetterWardrobe replaces the Items tab's Filter button with its own (`ItemsFrame.BW_FilterButton`, menu without a
  tag): "Show missing" is added by wrapping its `menuGenerator` on the tab's OnShow. Its Sets tabs list missing sets.
- **Forever hides which appearances are missing** (on purpose, see the "Camelot" comments in Blizzard's UI):
  `GetCategoryAppearances` gives most of them `visualID` 0 or leaves them out, `GetAppearanceSources` is nil for
  them, and `GetCategoryTotal` mixes all armor types (measured, cloth heads: 107 zero, 38 own, 4 missing; total
  307). `GetSourceInfo(sourceID)` and dressing a model do work. So `ForeverAppearances.lua` brings the IDs, our
  cards override the Blizzard card methods that ask for an appearance's items (`UnlistedCard`), and such a visual
  ID must **never** reach `element.appearanceInfo`: Blizzard's `GetAnAppearanceSourceFromVisual` raises an error
  for it. Never show `visualID` 0. `GetAllSets()` returned one set only.
- Collections window (Collections.lua, CollectionsGrid.lua): it holds secure toy/heirloom buttons, so it is implicitly
  **protected: never move, resize or re-anchor it in combat** (`InCombatLockdown()` first, redo on `PLAYER_REGEN_ENABLED`, stop
  drags on `PLAYER_REGEN_DISABLED`). Never open, close or switch it from addon code. While Forever's missing appearances are
  listed, they are only on our own cards: never pass them to Blizzard's functions that ask for an appearance's items.
- Secret values (12.0+): `C_Spell.GetSpellCooldown` can return secrets in combat. Check
  `Compat.IsSecret(v)` **before** testing, comparing or doing maths with such values.
- Color search: "Find similar colors" is added with `Menu.ModifyMenu` to Blizzard's own card menus
  (`MENU_WARDROBE_ITEMS_MODEL_FILTER`, shared with the Collections window, so check the card's collection frame;
  `MENU_TRANSMOG_SETS_MODEL_FILTER`). The search boxes are moved 28 px left with `SetPoint` to fit the button
  (not in Retail's gamepad layout, where the button is hidden).
- BetterWardrobe's color buttons (Items: `VendorColorFilterFrame` in its AceAddon table; its Sets tabs:
  `ColorFilterButton`) go to a hidden parent while "Color search" is usable (`UpdateBetterWardrobe`), never `Hide`: it
  re-shows the Items one and its OnHide resets the filter and closes the color picker. Its two Sets tabs are watched by
  `ns.Grid` as kinds `bwSets`/`bwExtraSets`, so features for `sets` (missing sets) skip them. Its Collections tab is untouched.
- Settings rows: custom row templates inherit no Blizzard row template/mixin and declare no XML scripts.

## Window sessions (Window.lua)

- A session = one visit at a transmogrifier with "Enhance" on: starts in `TransmogFrame` OnShow (or
  `PLAYER_INTERACTION_MANAGER_FRAME_SHOW` for `Transmogrifier`) **only if `C_Transmog.IsAtTransmogNPC()`**,
  ends in OnHide. Outside a session the window is untouched — this is what keeps Plumber's no-NPC
  mini outfit picker working.
- On start: remember size/movable/resizable/clamped, `Layout.Apply`, apply saved size (clamped to bounds),
  apply saved position if "Remember window position". On end: `Layout.Revert`, restore everything.
- Position is stored as left/top in UIParent units (`frame:GetLeft() * frame:GetScale()`), applied as
  `TOPLEFT` to UIParent `BOTTOMLEFT` divided by the scale. `SetUserPlaced(false)` after every move/size
  (otherwise the client's layout cache restores it).
- Resize bounds: min width = 4 + (outfit list ? 312 : 0) + preview width + wardrobe min (450, or 630
  while the Situations tab is shown); min height 750; max = UIParent size minus the panel's
  `checkFitExtraWidth/Height` (200/140), so Blizzard's scale-to-fit never shrinks the window.
- Our buttons: drag handle over the title bar from x=84 to 64 px before the right edge (leaves the
  close button and BetterWardrobe's toggle next to it free); settings cog at the title bar's left;
  resize grip bottom-right; preview width handle (8 px, full height) inside the preview's right edge;
  Link button bottom-left of the preview; outfit list collapse button at the preview's top, 24 px red
  `RedButton-Condense`/`-Expand` like the close button, hit rect inset 2 px: (-1, -3) from the
  preview's TOPLEFT while the list is shown (flush against its divider line), (62, -3) while it is
  hidden (just right of the window's round portrait: 62 px at (-5, 7), ring ~3 px wider). Blizzard's
  ToggleOptions checkboxes start at (25, -25); BetterWardrobe's buttons go under them.
  Fallback without those atlases: spellbook page arrows at the preview's left edge, vertically centered.

## Layout (Layout.lua)

- Captures every changed region's points and size once, before the first change; `Revert` restores them.
- Anchors (Blizzard values in parentheses): OutfitCollection TOPLEFT (2,-21) + BOTTOMLEFT (2,2);
  DividerBar TOPRIGHT/BOTTOMRIGHT (2,0); OutfitList TOPLEFT (5,-102) + BOTTOMLEFT (5,108);
  CharacterPreview to OutfitCollection's right edge (or the window's left edge when collapsed), width
  from the setting; WardrobeCollection from the preview's TOPRIGHT to the window's BOTTOMRIGHT (-2,2);
  TabContent TOPLEFT (0,-35) + BOTTOMRIGHT (0,2); its Background (±4) and Border (-11,12)/(6,-6).
- Blizzard's `HelpPlateButton` (TOPLEFT (38,19), over the portrait) is hidden during a session and
  its overlay closed if open (`HelpPlate.Hide()`); shown again on revert only if it was shown. Its
  `HELP_PLATE_INFO` boxes are fixed to the stock 1618×861 layout (wrong once resized) and the button
  overlaps the collapse button at (62,-3). Don't rebuild the overlay: that means writing Blizzard's table.
- The preview background atlas is cropped with `SetTexCoord` (cover, keep the bottom) instead of stretched.
- Grid reflow: `SplitElementsIntoViewData` is post-hooked per paged grid to record the view size and a
  columns×rows signature at each split. On TabContent size change / tab switch / grid OnShow (coalesced
  to one `C_Timer.After(0)`): while the grip is dragged, `UpdateLayouts()` only if columns×rows changed;
  otherwise if the view size changed at all. Rows = ⌊viewH / (cellH + yPad)⌋ (Blizzard's split: every
  row includes its padding); columns = ⌊(viewW + xPad) / (cellW + xPad)⌋. Cell size comes from the
  grid's `cachedTemplateInfos` (smallest ≥32 px template; headers are full-width, spacers thin).
- Blizzard's grid `View` is `setAllPoints` on the grid with the `PagingControls` drawn over its bottom
  (fits only at Blizzard's fixed height). During a session the view (only when it fills the grid,
  one view, paging controls present) ends at the paging controls' TOP minus `yPadding`; captured and
  restored like the other regions.

## Page select (PageSelect.lua)

- Built per `PagingControls` at its grid's first OnShow. Grids are found by scanning TabContent's children at
  load, on the wardrobe's OnShow and after `AddNamedTab` (post-hook; other addons' tabs). A `SetTab`
  post-hook misses tab clicks: `SetTabSystem` captured the original function in a closure.
- Only for stock controls (exactly 3 layout children) and BetterWardrobe's: those plus `PageInput`,
  `FirstPageButton` and `LastPageButton`. `TakeOver` hides its three (hidden = skipped by the layout, so the size
  becomes Blizzard's) and ours are built as usual. BetterWardrobe swaps the Items tab's `PagingControls` for its own ~1 s
  after login, anchored by TOPLEFT for its wider row: re-centered once at the same top edge, so the view does not move.
- Our buttons are children **without a `layoutIndex`**: `AddLayoutChildren` skips them, so the controls'
  size, which the grid's view is anchored to, does not change. No `ignoreInLayout` needed.
- Post-hook on `Layout` (the last call in `UpdateControls`; also runs on show): syncs our buttons and
  re-anchors Blizzard's arrows and page number inside the same width (Blizzard's order is number, <, >). The
  whole row moves right when the Items tab's `WeaponSheatheDropdown` or `SecondaryAppearanceToggle`
  would touch it: by offsetting those children, never by moving `PagingControls` (the view hangs on it).
- Pages change only through `PagingControls:SetCurrentPage`; like `UpdateLayouts` this runs Blizzard's grid
  code from ours, nothing protected. While typing, `PageText` is hidden by alpha, not `Hide` (layout skips
  hidden regions). `GLOBAL_MOUSE_DOWN` is registered only while typing.
- Off with Blizzard's gamepad interface (`Compat.IsGamepadUI`): Retail's `SetUpPagingArt` restyles and moves
  the controls there. First/last art = the arrow's own textures plus a 2 px bar.

## Collections window (Collections.lua, CollectionsGrid.lua)

- What is remembered is the corner next to the tab buttons (`BOTTOMLEFT` on Retail, tabs below; `TOPRIGHT` on Forever, tabs
  on the right: `Compat.HasCollectionsSideTabs`), so the size changes away from them. Never moved and at Blizzard's size:
  Blizzard's own anchor is left alone. Re-applied after `ShowUIPanel`/`HideUIPanel`/`UpdateUIPanelPositions`.
- "On Appearances" = Blizzard's `WardrobeCollectionFrame` is shown. BetterWardrobe hides it and shows its own frame: Blizzard's
  size and none of our tools there.
- Blizzard's grid is 18 fixed models filled page by page, so the grid is **ours**: cards from `WardrobeItemsModelTemplate`
  and `PagingControlsHorizontalTemplate` in a holder over `ItemsCollectionFrame`. Blizzard's first card (all others hang
  on it) is moved off the screen, not hidden, because its code shows and reads its cards; its pager is hidden. We only
  read `GetFilteredVisualsList` after its own refreshes (post-hooks).
- Mouse wheel: Blizzard's `ItemsCollectionFrame` also takes it and has the same frame level as our holder, so which one gets it
  is not defined. Holder, card block and every card have our handler, and Blizzard's frame has it as a post-hook.
- Armor types (ArmorTypes.lua): `GetAllAppearanceSources` → `GetSourceItemID` → `GetItemInfoInstant` subclass, cached per
  visual and only asked while a choice is active. An unknown type stays in the list. The dropdown sits where Blizzard has the
  weapon type dropdown (never shown for the same slot). Going to a linked appearance that is filtered out clears the choice.
- A card is dressed again only when what it shows changes (`card.dressed`); models are dropped when the tab hides.

- Windows beside it: Blizzard's panel manager counts it as 733 wide at the left edge (`UIPanelWindows`; changing that would
  taint) and it is in strata HIGH, so a bigger one covered them. `Collections.MakeRoom` moves what Blizzard placed (anchor
  `TOPLEFT` of `UIParent`, via the read-only `GetUIPanel(slot)`) to the nearest free side; without room it stays where it is.

## Dressing room (DressingRoom.lua)

- While the Collections window is open it joins that window's strata, so the last one opened or clicked is on top.
- `DressUpFrame` is an ordinary UI panel (area "left"), not protected; still ask `IsProtected()` before touching it in combat.
- `DressUpFrame_Show` minimizes the window by itself when its **current width** doesn't fit: so it gets Blizzard's size back on hide.
- Blizzard's `ConfigureSize` sets the size on every open and form switch, and calls `UpdateUIPanelPositions` before
  `IsMinimized()` changes: panel hooks may only place, the `Maximize`/`Minimize` post-hooks set the size. BetterWardrobe
  replaces those callbacks and sets the size after every try-on: checked a frame after each `OnSizeChanged`.
- Camera: a wider scene sees less of the height (the field of view is spread over the diagonal), which cut off the head:
  `Layout.FitCamera` widens it (also for the Outfits window's preview, and the transmog
  window's when it is wider than Blizzard's). Blizzard's Lua never sets the field of view, so the one at login is the one to go back to.
- Background: one class atlas on Retail, four race textures on Forever (`FitBackground` crops both to Blizzard's proportions).

- Anything of ours in a title bar must be above `TitleContainer` (frame level 510; the border is 500), or it is hidden behind it.

## Icon picker (IconPicker.lua)

- Every popup built on `IconSelectorPopupFrameTemplate` calls `IconSelectorPopupFrameTemplateMixin.OnShow/OnHide` at run time:
  one `hooksecurefunc` on each finds them all. State is per popup (`popups`), one search runs at a time. The hook runs
  at the *start* of the popup's own OnShow; its `iconDataProvider` is only there at `Update` (also called when another
  bank tab is picked while it is open). A popup that lacks something we need keeps Blizzard's row.
- Our row (search box 156 px, four filter buttons, 31 px high) hangs on the icon grid's top edge, because bank tabs have
  more settings above it. It replaces Blizzard's "Choose an icon" text and filter dropdown. Those are hidden again after each
  `UpdateStateFromCursorType` (it shows them); the row hides while Blizzard's drop area shows. Off in gamepad mode.
- All + no search = Blizzard's own list (`popup:GetIconByIndex`), untouched when the popup opens. Else our list: the
  popup's own icons (`iconDataProvider.extraIcons`; an outfit's in slot order), then `GetLooseMacroIcons` + `GetMacroIcons`, then
  `GetLooseMacroItemIcons` + `GetMacroItemIcons` (they fill a table with file IDs, or names for loose files),
  without duplicates. Kept only while the popup is open. Order: every typed word starts a word of the name, then
  similar words, then anywhere in the name.
- Similar words and categories: data in `IconWords.lua`. A word starts/ends where the letters do (`01bracer`).
  Categories go by **name**, over both of Blizzard's icon lists: many ability icons are filed like items. After
  changing them, check which names a category really gets (e.g. `belt_robe_…` is no chest).
- Items/Spells are bare `DropdownButton` intrinsics (`SetupMenu`). Icon tooltips: `HookScript` on the grid's buttons
  after its `RunSetup`; the first hover loads the names.
- Names: `BetterTransmog_Icons/IconNames.lua`, **GENERATED** by `tools/make_iconnames.py` from the client's
  `ManifestInterfaceData` table (via wago.tools; the community listfile has no licence, don't use it). One 1 MB string
  for both clients, searched in place with plain `find`; "inv_" is left out of the names and ignored in searches.

## Performance rules

- Zero work while idle: no OnUpdate, no tickers. (Exceptions only while the user interacts: minimap
  button, preview width handle and Outfits row-reorder ghost OnUpdate while dragging, and the icon search while it runs (4 ms per frame) (the grid reflows
  only on column/row changes during the drag, exactly on release); the Outfits window listens to its
  events only while shown.)
- Nothing is built at load except the event frame and the settings category. Transmog hooks are
  installed when `Blizzard_Transmog` loads (`ns.OnTransmogLoaded`); the minimap button at
  `PLAYER_LOGIN` (if enabled); the Outfits and What's new windows on first open.
- Grid reflow is coalesced to once per frame and only re-lays out when the result would change
  (re-laying out reloads every model on the page).
- Changelog data is wrapped in `ns.GetChangelogData()` (built on first open); the window renders only
  what it shows, from pooled regions.

## Color data (`BetterTransmog_Colors`, tools/colors)

- **Our own data**, computed from the game's models and textures by `tools/colors/make_colors.py`; never use another
  addon's color data. Load-on-demand companion addon in this repo; `.pkgmeta` `move-folders` makes it a top-level
  folder in the zip. In dev, `AddOns/BetterTransmog_Colors` must be a junction to `BetterTransmog/BetterTransmog_Colors`
  (`mklink /J`). Its `## Interface:` line must match the main TOC's.
- One file per client: Retail and Forever share almost no appearance IDs (ItemAppearance.ID = `visualID`).
  Regenerate both after a game patch with new items (needs both clients installed; numpy; a few minutes):
  `python tools/colors/make_colors.py --install "d:/World of Warcraft" --product wow` (and `wowf`).
- Pipeline: ItemAppearance → ItemDisplayInfo → body textures (ItemDisplayInfoMaterialRes, weighted by body area and
  alpha) + model textures (ItemDisplayInfoModelMatRes; the M2's own triangles say which texture parts show and how
  much; set models are cut down to the slot's geosets) → clustered in OKLab, at most 3 colors with shares. The tables
  are CSV exports from wago.tools (cached), textures come read-only from the local install. Forever's root file lists
  most textures twice; the entry with content flag 0x1 is not installed, the other one is used.
- `ColorData.lua` finds an appearance by binary search in the packed string (format: make_colors.py docstring) and
  compares colors with lightness divided out, because textures are painted with a lot of shadow.

## Multi-client design

- **`Compat.lua` is the only file that knows which client it runs on** (`flavor`/`isRetail`/`isForever`/
  `interface`, addon API, secret values, outfit API availability, restrictions, `CanLinkOutfits`,
  `SetResizeBounds`). Other files ask it; they never test `WOW_PROJECT_ID` or the build.
- Detect by **capability**, not version. A missing API turns its feature off silently.
- `DressUpFrameLinkingSupported` is defined by Blizzard_Transmog per client family; only ask after it loads.
- Adding a client: its interface number on the TOC line, Compat branch if needed, the CI check in
  `release.yml`, and RELEASING.md > Supported clients.

## Files

| File | Responsibility |
|---|---|
| `BetterTransmog.toc` | Metadata, SavedVariables, supported clients, compartment functions, load order (Compat → Core → Window → Layout → PageSelect → Grid → ForeverAppearances (Forever only, `[AllowLoadGameType camelot]`) → Missing → ColorData → ColorSearch → Collections → ArmorTypes → CollectionsGrid → DressingRoom → Extras → IconWords → IconPicker → Integrations → OutfitPreview → Outfits → CopyTransmog → Minimap → ChangelogData → Changelog → Settings.xml → Settings.lua). |
| `Compat.lua` | Per-client differences (see Multi-client design), incl. `CreatePanelFrame` (modern `DefaultPanelFlatTemplate` window or classic fallback, used by every window; sets `TitleText`, `CloseButton` and the `inset*` margins). Loaded first; no events, no frames at load. |
| `Core.lua` | DB defaults + v2 migration, event bus (`ns.RegisterEvent`), `ns.OnAddOnLoaded`/`ns.OnTransmogLoaded`, `ns.Print`, `ns.Clamp`, slash commands (`ns.RunCommand`), conditional `/rl`. |
| `Window.lua` | Sessions, move/resize handles, bounds, position re-apply hooks, `ns.Window.Refresh/UpdateBounds/IsActive/IsSizing`, `ns.ResetWindow`, `ns.CreateResetButton`. |
| `Layout.lua` | Fluid anchors (apply/revert), preview width, background crop, outfit list collapse, grid reflow (`ns.Layout.Apply/Revert/Refresh/ScheduleReflow/MinWidth/DefaultWidth`). |
| `PageSelect.lua` | Page select (works with "Enhance" on or off; no setting). See Page select. |
| `Grid.lua` | Shared by features that change what the Items/Sets grids list (`ns.Grid.Register/SetActive/IsActive/Refresh`): post-hooks each grid's `SetDataProvider`, filters Blizzard's elements and/or appends new ones (filters get `element.real` if an extra element has it), keeps the page. Leaves the grid alone while no feature is active. |
| `Missing.lua` | "Show missing" on the Items/Sets tabs (`ns.Missing.Update`), preview on the character + its banner, tooltips with sources, collected counts (`ns.Missing.UpdateCounts`). With `ns.AppearanceList`: adds what Forever leaves out, does its search and source filter itself, and counts what the tab can show (own + missing of that armor type). |
| `ForeverAppearances.lua` | **GENERATED** by `tools/make_appearances.py` from the client's tables (wago.tools): `ns.AppearanceList`, the appearance and source IDs per category (format in the script's docstring). Items without client data are not in it. Never edit by hand. |
| `ColorData.lua` | Loads and reads the packed color data (`ns.BT.AddColorData`), color space, named swatches, palettes and matching (`ns.ColorData`). No UI. |
| `ColorSearch.lua` | Color search UI and Grid filter: color button, popup, color picker, menu entries, "nothing found" message (`ns.UpdateColorSearch`). |
| `BetterTransmog_Colors/` | Load-on-demand color data addon; `Colors_*.lua` are **GENERATED** by `tools/colors/make_colors.py`. |
| `Collections.lua` | Collections window: move (all tabs), resize (Appearances), position and size (`ns.Collections.Refresh/Reset`). |
| `CollectionsGrid.lua` | Its Items grid: our cards, page controls, color filter, Forever's "Show missing" (`ns.CollectionsGrid.Refresh/IsActive/SetActive`). |
| `ArmorTypes.lua` | Its armor type dropdown and filter (`ns.ArmorTypes`). |
| `DressingRoom.lua` | Dressing room: move, resize, background (`ns.DressingRoom.Refresh/Reset`). |
| `Extras.lua` | Extended zoom (`ns.HookExtendedZoom`, `ns.RefreshZoom`; keeps Blizzard's starting zoom distance, re-applied after the scene's reset button), Link outfit button (`ns.UpdateLinkButton`), title-bar settings cog. |
| `IconPicker.lua` | Search box, quick filters, category menus and icon tooltips in every icon popup of the game (see Icon picker). |
| `IconWords.lua` | Its data: similar words, categories, which names are spells (`ns.IconWords`). |
| `BetterTransmog_Icons/` | Load-on-demand addon with the icon names, loaded by the first search, category or icon hover (`.pkgmeta` `move-folders` makes it a top-level folder in the zip; in dev, junction `AddOns/BetterTransmog_Icons` to it). Same `## Interface` line as the main TOC. |
| `Integrations.lua` | BlizzMove hand-off (once per window: `db.blizzMoveHandled`, `db.blizzMoveCollections`, `db.blizzMoveDressingRoom`); Plumber lock (`ns.UpdatePlumberLock`): while "Enhance" is on, its `TransmogOutfitSelect` module is turned off in `PlumberDB` at `PLAYER_LOGIN` (chat line) and greyed out in its settings panel via the module's own `getOverrideState`/`descriptionFunc`; why BetterWardrobe needs no code. |
| `OutfitPreview.lua` | Outfits window's collapsible preview (`ns.OutfitPreview`: `Attach/SetShown/IsOpen/Select/GetPreviewedID/GetLink`); a `PanningModelSceneMixinTemplate` scene with Blizzard's transmog scene 290, built on first open. Uses `ns.Layout.FitBackground` and `ns.HookExtendedZoom`. |
| `Outfits.lua` | Outfits window (`ns.ShowOutfits/ToggleOutfits`): `DefaultPanelFlatTemplate` (classic template fallback), list column 300 px drawn like Blizzard's outfit list (`transmog-outfit-*` atlases: spell-frame icon + card rows, dark column, divider lines; color fallbacks when an atlas is missing), Blizzard's `MinimalScrollBar` via `ScrollUtil.InitScrollFrameWithScrollBar` shown only while the list overflows (wheel-only fallback), grows by the preview's width while it is open. Resize grip: own `OnUpdate` while dragged (not `StartSizing`), height only with the preview closed; with it open also the preview's width, kept at 0.5–0.9 × the window height and at least 330 (`Preview.FitWidth`). |
| `CopyTransmog.lua` | Copy another player's transmog (`ns.CopyTransmog.Start(unit, guid)`, `ns.CopyTargetTransmog`, `ns.UpdateCopyButton`): unit menu entries, inspect window button (created when `Blizzard_InspectUI` loads), inspect request (one at a time, 5 s timeout), dressing room (undress, put on, retry pieces that return `DataPending`). |
| `Minimap.lua` | Minimap button (`ns.UpdateMinimapButton`) + `BetterTransmog_OnAddonCompartment*` globals. |
| `ChangelogData.lua` | **GENERATED** from `CHANGELOG.md` by `tools/make_changelog.py`. Never edit by hand. |
| `Changelog.lua` | What's new window (`ns.ShowChangelog/ToggleChangelog`): one line per change, details (and picture) on click, everything since the player's last version merged after an update; "All versions" is one flat list, newest first; the same file in all of Miauwware's addons except `COMMAND`; after an update the window opens once, or one chat line if `showWhatsNew` is off (default **on**; turned on once for existing players by `TurnOnWhatsNew` in Core.lua, never again after that). |
| `Settings.xml` / `Settings.lua` | Credit row template, settings category, copy-link popup, `ns.OpenSettings`. |
| `media/logo.blp` | In-game icon (`## IconTexture`, minimap button). Shipped. |
| `README.md` | Short on purpose: what it is, one line per main feature, links. Only changes for a big new feature. Not the place for details. |
| `docs/GUIDE.md` | How every feature, command and setting works **now**. Update it when behavior changes. Not shipped. |
| `art/` | Screenshots for the CurseForge page. Not shipped. |
| `.pkgmeta`, `.github/workflows/release.yml`, `CHANGELOG.md`, `RELEASING.md` | Packaging/release (how-to: `RELEASING.md`). |

Shared state lives on the addon namespace `ns`; `_G.BetterTransmog` is a public handle (`AddColorData`, for the data addon).

## Saved data

`BetterTransmogAccountDB` (account-wide):
- Settings: `enhanceWindow`, `rememberPosition`, `previewWidth`, `extendedZoom`, `linkButton`, `copyTransmog`, `iconSearch`, `showMissingItems`, `showMissingSets`, `collectedCounts`, `colorSearch`, `enhanceCollections`, `showMissingCollections`, `enhanceDressingRoom`, `showMinimap`, `showWhatsNew`.
- UI state (no settings row): `colorCloseness` (slider in the color popup), `outfitListCollapsed`, `minimapAngle`, `window` (`left`, `top`, `width`,
  `height`), `collectionsWindow` (`x`, `y` = the corner next to its tabs, `width`, `height` = Appearances only), `armorTypes` (`[class ID]` = chosen types, no entry = all), `dressingRoom` (`left`, `top`, `full`/`small` = size per form), `outfitsWindow` (incl. `previewWidth` = last dragged width, fitted to the height on use; `preview` = panel open; `nil` counts as open, only `false` keeps it closed), `outfitOrder` (`[UnitGUID("player")]` =
  list of outfitIDs; outfits not in it follow in Blizzard's order), `outfitPreviewZoom` (`[UnitGUID("player")]` = camera distance of the Outfits window's preview, saved on hide/logout), `changelogWindow`, `lastSeenVersion`, `blizzMoveHandled`, `blizzMoveCollections`, `blizzMoveDressingRoom`, `whatsNewTurnedOn`.
- v2 migration (`MigrateV2` in Core.lua, runs while v2 keys exist, then deletes them):
  `TransmogFrame.CharacterPreviewFrameWidth` → `previewWidth`, `TransmogFrame.RestoreFramePosition` →
  `rememberPosition`, `MinimapButton.Hidden` → `showMinimap`, `MinimapButton.minimapPos` → `minimapAngle`,
  `LastChangeLogVersion` → `lastSeenVersion`. v2 sizes/positions are dropped on purpose.
- New settings: add to `ns.DEFAULTS` (Core.lua) and a `Proxy(...)` row in Settings.lua.

## Slash commands

`/btm` or `/bettertransmog` → Outfits window (also `outfits`) · `copy` (target's transmog) · `settings` · `changelog` · `reset` (size/position
of the transmog window, Collections window and dressing room) · `help`. `/bt` was dropped after v3.0.0 (Bartender uses it).
`/rl` reloads the UI, only registered when no other addon owns `/rl` at login.

## Releasing (CurseForge + Wago)

**Follow [RELEASING.md](RELEASING.md)**. Pushing a release tag publishes to all players: never tag or
push a release, and never push to `main`, without the user's explicit go-ahead for that version. Beta tags (`vX.Y.Z-beta1`)
go to testers only (RELEASING.md > Beta versions for testers) and need the same go-ahead.

### Changelog (single source: `CHANGELOG.md`)

Feeds CurseForge/Wago (`.pkgmeta` manual-changelog) and the in-game What's new window via the generated
`ChangelogData.lua`. Write notes for players, in the supported Markdown subset (see the script's
docstring): `## vX.Y.Z (date)`, `### New/Improved/Fixed/Removed`, `-` bullets (2-space nesting),
paragraphs, `**bold**`, `` `code` ``. The script adds the picture links below the notes itself; never write them by hand, and never
move or rename a released picture in `media/whats-new/` (CurseForge loads them from the main branch). New work goes under `## Unreleased`. Always regenerate
after editing (`python tools/make_changelog.py`).

**Make it look as nice as it can (user requirement, for every note and every release):**

1. Every note under New has a fitting icon in `tools/whats_new_icons.json`, not the same one as its neighbors (`--check` fails without
   one). Icon IDs and names: `BetterTransmog_Icons/IconNames.lua`.
2. **Before a release or a beta**, go through all its notes: wherever a player would like to see it, the note gets a picture.
   First update the screenshot process for what changed (`tools/WhatsNewShots.lua`: a shot per new feature, and fix the shots
   of anything that looks different now), then take the pictures in game and look at every one of them.
3. `python tools/make_changelog.py` lists the New notes that still have no picture. Only leave one out if there is nothing to see.

Each note is one line in the window: `- **Name.** One short sentence.` Everything after that sentence, and nested
bullets, show when the player opens the line; end them with `Where: ...`. Pictures are optional:
`media/whats-new/<name-in-lower-case-with-dashes>.jpg`, 512x256 or 1024x512; icons for new features: `tools/whats_new_icons.json`.
`/btm shots` (dev checkouts only: `tools/WhatsNewShots.lua`, between `#@do-not-package@` markers in the TOC) sets up each
feature and takes its screenshot (once with the transmog window open, once with the Collections window);
`tools/whats_new_pictures.py` cuts the pictures out. `/btm since v3.3.0` shows the window as after an update from that version.

## Conventions

- Guard APIs that might not exist on this client. Language-server warnings on guarded fallbacks and on
  Blizzard globals (`CreateSettingsButtonInitializer`, `TransmogFrame`, …) are expected.
- Chat output via `ns.Print`. Only edit inside `BetterTransmog/` (the AddOns folder holds third-party addons).
- Blizzard UI source for both clients: https://github.com/Gethe/wow-ui-source (branch `live` for Retail,
  `forever` for WoW Forever). Check frame keys/anchors there before relying on them.
- Testing is manual in game (`/reload`), on **both** clients before a release (RELEASING.md step 3).
