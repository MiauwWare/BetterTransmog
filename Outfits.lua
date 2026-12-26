-- BetterTransmog: Outfits window
-- A small window, usable anywhere, to switch between your saved transmog outfits (no transmogrifier
-- needed). Like Blizzard's list, each outfit has two parts: its icon wears it (again = take it off), its
-- name selects it and shows it in the preview. Drag = reorder the list (the order is saved per
-- character), drag out of the list = put it on an action bar.
--
-- Changing the displayed outfit is protected (ChangeDisplayedOutfit / ChangeToOutfit cast the outfit
-- spell), so each row is a SecureActionButton using Blizzard's own "outfit" action (the one /outfit
-- uses). That action has no lock toggle, so right-clicking the icon locks through Blizzard's secure
-- "action" type instead, like an outfit on your action bars (see Lock below).
-- Secure buttons make the window protected in combat: it closes when combat starts (the last moment it
-- still can) and reopens after. It is also disabled while an encounter restriction is active.
-- It never opens Blizzard's transmog window (that is what caused v2's taint errors).
-- The right side is a collapsible outfit preview (OutfitPreview.lua), open by default: the expand button
-- in the title bar opens and closes it, the window grows to the right. Clicking a name while it is
-- closed opens it.
-- Nothing is built until the window first opens; it only listens to events while shown (plus the
-- combat start/end events, once built).

local _, ns = ...
local Compat = ns.Compat
local Preview = ns.OutfitPreview

local LIST_W = 300             -- the list column (= the whole window while the preview is closed)
local MIN_H, MAX_H, DEFAULT_H = 260, 900, 480
-- Rows are drawn like Blizzard's TransmogOutfitEntryTemplate: a 36 px icon in a 45 px spell frame,
-- then a 43 px "card" with the name. Its list has 2 px between rows.
local ROW_H = 45
local ROW_GAP = 2
local ROW_PITCH = ROW_H + ROW_GAP
local LIST_PAD = 6             -- above the first row
local ICON = 36
local ICON_BOX = 45
local ICON_X = 2               -- the icon box's left edge inside a row
local CARD_X = ICON_X + ICON_BOX + 3
local TEXT_X = CARD_X + 12
-- List area inside the window: left edge, and right edge (room for the scroll bar).
local LIST_LEFT, LIST_RIGHT = 10, LIST_W - 24
local BOTTOM_H = 36            -- status line under the list

local CLEAR_SPELL_ID = Compat.CLEAR_OUTFIT_SPELL_ID

local DRAG_ALPHA = 0.35        -- the row being dragged
local SCROLL_EDGE = 24         -- dragging this close to the list's top/bottom scrolls it
local SCROLL_SPEED = 360       -- px per second

local frame
local rows = {}
local equippedRow
local reopenAfterCombat = false
local order = {}               -- outfitIDs in the order the rows show them
local drag                     -- { outfitID, slot } while a row is dragged to reorder
local StartReorder, StopReorder, SetPreviewOpen
local NOOP = ATTRIBUTE_NOOP or "" -- Blizzard's "do nothing" attribute value

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------

local function RowPreviewID(row)
    if row.isEquipped then return Preview.EQUIPPED end
    return row.outfitID
end

local function CanLink()
    return Preview.IsSupported() and Compat.CanLinkOutfits()
end

local function LinkRow(row)
    local link, reason = Preview.GetLink(RowPreviewID(row))
    if link then
        ns.InsertChatLink(link)
    elseif reason == "transmog" then
        ns.Print("Close the transmog window to link outfits from here.")
    else
        ns.Print("Could not make a link for this outfit.")
    end
end

-- Each row is two buttons, like Blizzard's outfit entry (OutfitIcon + OutfitButton):
--   row.Action  the icon: a SecureActionButton with Blizzard's "outfit" action. Click = wear.
--   row.Select  the card with the name: a plain button (our code). Click = select and preview.
-- The row itself is a plain frame holding the data (outfitID, isEquipped) and pointers to the art.
-- Both parts: drag = reorder (leaving the list picks the outfit up for the action bars); "show
-- equipped gear" isn't part of the list, dragging it picks it up right away.
local function Part_OnDragStart(part)
    if InCombatLockdown() then return end
    local row = part.row
    if row.isEquipped then
        C_TransmogOutfitInfo.PickupOutfit(0) -- 0 = the "show equipped gear" entry
    elseif row.outfitID then
        StartReorder(row)
    end
end

local function Part_OnDragStop()
    StopReorder(true)
end

-- Blizzard's outfit tooltips (SetOutfit, and SetSpellByID for "show equipped gear") show the outfit
-- spell's description, which ends with how to lock it: "Lock Appearance: … <Right Click to toggle lock
-- appearance>". True on the icon (see Lock below), not on the name card, which is a plain button: there
-- the tooltip is built from the same data with the description cut after its first paragraph (the lock
-- part always follows a blank line, in every language) and our own hint points at the icon.
local DESCRIPTION_LINE = Enum and Enum.TooltipDataLineType and Enum.TooltipDataLineType.SpellDescription
local tipSpellDescription      -- the spell's description, to recognize it if the line type differs
local descriptionSeen = false  -- this pass already kept the description's first part

local function DropLockHint(_, line)
    local text = line.leftText
    if type(text) ~= "string" or Compat.IsSecret(text) or line.rightText then return false end
    if line.type ~= DESCRIPTION_LINE and text ~= tipSpellDescription then return false end
    if descriptionSeen then return true end -- description split into lines: the rest is the lock part
    descriptionSeen = true
    local cut = text:find("\r?\n%s*\r?\n") or text:find("|n|n", 1, true)
    if cut then line.leftText = text:sub(1, cut - 1) end
    return false
end

local function EndTooltipPass()
    descriptionSeen = false
end

-- Like tooltip:SetX(...), via C_TooltipInfo[getterName]; false if this client can't (caller falls back).
-- The info keeps the filter, so Blizzard's rebuilds (TOOLTIP_DATA_UPDATE) drop the hint too.
local function SetTooltipWithoutLockHint(spellID, getterName, ...)
    if not (Compat.hasTooltipInfo and C_TooltipInfo[getterName]) then return false end
    local desc = C_Spell and C_Spell.GetSpellDescription and C_Spell.GetSpellDescription(spellID)
    tipSpellDescription = (type(desc) == "string" and not Compat.IsSecret(desc) and desc ~= "") and desc or nil
    descriptionSeen = false
    local info = CreateBaseTooltipInfo and CreateBaseTooltipInfo(getterName, ...)
        or { getterName = getterName, getterArgs = { ... } }
    info.linePreCall = DropLockHint
    info.tooltipPostCall = EndTooltipPass
    return GameTooltip:ProcessInfo(info) and true or false
end

local function Part_OnEnter(part)
    if drag then return end -- no tooltips while reordering
    local row = part.row
    local onIcon = part == row.Action
    -- With the preview open the tooltip goes on the list's left, so it doesn't cover the preview.
    if Preview.IsOpen() then
        GameTooltip:SetOwner(part, "ANCHOR_NONE")
        GameTooltip:SetPoint("RIGHT", row, "LEFT", -14, 0)
    else
        GameTooltip:SetOwner(part, "ANCHOR_RIGHT")
    end
    if row.isEquipped then
        if onIcon or not SetTooltipWithoutLockHint(CLEAR_SPELL_ID, "GetSpellByID", CLEAR_SPELL_ID) then
            GameTooltip:SetSpellByID(CLEAR_SPELL_ID)
        end
    elseif row.outfitID and Compat.hasOutfitTooltip then
        if onIcon or not SetTooltipWithoutLockHint(Compat.OUTFIT_SPELL_ID, "GetOutfit", row.outfitID) then
            GameTooltip:SetOutfit(row.outfitID)
        end
    else
        GameTooltip:SetText(row.Name:GetText() or "")
    end
    GameTooltip:AddLine(" ")
    local wear = row.isEquipped and "show your equipped gear" or "wear"
    if onIcon then
        GameTooltip:AddLine("|cffffd200Click|r  " .. wear, 1, 1, 1)
        if Preview.IsSupported() then GameTooltip:AddLine("|cffffd200Click the name|r  preview", 1, 1, 1) end
    else
        GameTooltip:AddLine("|cffffd200Click|r  preview", 1, 1, 1)
        GameTooltip:AddLine("|cffffd200Click the icon|r  " .. wear, 1, 1, 1)
        GameTooltip:AddLine("|cffffd200Right-click the icon|r  lock appearance", 1, 1, 1)
    end
    if row.isEquipped then
        GameTooltip:AddLine("|cffffd200Drag|r  put on an action bar", 1, 1, 1)
    else
        GameTooltip:AddLine("|cffffd200Drag|r  reorder", 1, 1, 1)
        GameTooltip:AddLine("|cffffd200Drag out of the list|r  put on an action bar", 1, 1, 1)
    end
    if CanLink() then
        GameTooltip:AddLine("|cffffd200Shift-click|r  link in chat", 1, 1, 1)
    end
    GameTooltip:Show()
end

local function Part_OnLeave()
    GameTooltip_Hide()
end

-- Lock (right-click the icon). Toggling the lock is protected (ChangeDisplayedOutfit's toggleLock) and
-- the secure "outfit" action can't do it, but action bars can: right-clicking an outfit action runs
-- UseAction(slot, nil, "RightButton") and the game toggles the lock. So the icon's right-click is
-- Blizzard's secure "action" type on an action slot that holds the outfit: the one it already has on
-- your bars, else an empty slot it is placed in for this click only (PreClick places it, PostClick
-- empties the slot again; no frame is drawn in between, so the bars never show it).
local MAX_ACTION_SLOT = 180
local borrowedSlot -- the empty slot this click put the outfit in

local function IsRowAction(slot, row)
    if row.isEquipped then
        return C_ActionBar ~= nil and C_ActionBar.IsEquippedGearOutfitAction ~= nil
            and C_ActionBar.IsEquippedGearOutfitAction(slot) or false
    end
    local actionType, id = GetActionInfo(slot)
    return actionType == "outfit" and id == row.outfitID
end

-- Slots 121-144 are the override/possess and temporary bars the game fills itself: never borrowed.
local function FindLockSlot(row)
    for slot = 1, MAX_ACTION_SLOT do
        if IsRowAction(slot, row) then return slot end
    end
    for slot = MAX_ACTION_SLOT, 1, -1 do
        if (slot < 121 or slot > 144) and not Compat.HasAction(slot) then return slot, true end
    end
end

local function LockSlot(row)
    if not (Compat.HasAction and GetActionInfo and PlaceAction and PickupAction) then return nil end
    local slot, empty = FindLockSlot(row)
    if not slot then return nil, "No free action slot to lock with: put the outfit on an action bar and right-click it there." end
    if not empty then return slot end
    if GetCursorInfo() then return nil, "Put down what's on your cursor first, then right-click to lock." end
    C_TransmogOutfitInfo.PickupOutfit(row.isEquipped and 0 or row.outfitID)
    PlaceAction(slot)
    ClearCursor()
    borrowedSlot = slot -- PostClick empties it, whatever happens next
    if not IsRowAction(slot, row) then
        return nil, "Could not lock from here: put the outfit on an action bar and right-click it there."
    end
    return slot
end

-- PreClick/PostClick (never OnClick: that would replace the secure handler) run just before and after
-- the secure click, as our own code; out of combat only (the window is closed in combat anyway).
local function Action_PreClick(action, button)
    if button ~= "RightButton" or InCombatLockdown() then return end
    local row = action.row
    local slot, err
    if row.isEquipped or row.outfitID then slot, err = LockSlot(row) end
    action:SetAttribute("type2", slot and "action" or NOOP)
    action:SetAttribute("action2", slot)
    if err then ns.Print(err) end
end

-- Shift-click links: "shift-type1" is Blizzard's no-op, so nothing was worn.
local function Action_PostClick(action, button)
    if borrowedSlot then
        if not InCombatLockdown() and not GetCursorInfo() then
            PickupAction(borrowedSlot)
            ClearCursor()
        end
        borrowedSlot = nil
    end
    if button == "RightButton" and not InCombatLockdown() then
        action:SetAttribute("type2", NOOP)
        action:SetAttribute("action2", nil)
    end
    if button == "LeftButton" and IsShiftKeyDown() then LinkRow(action.row) end
end

-- The card: select the outfit and show it in the preview (opening the preview if it is closed).
local function Select_OnClick(card, button)
    if button ~= "LeftButton" then return end
    local row = card.row
    if IsShiftKeyDown() then
        LinkRow(row)
        return
    end
    local id = RowPreviewID(row)
    if id == nil or not Preview.IsSupported() then return end
    if Preview.IsOpen() then
        Preview.Select(id)
    else
        SetPreviewOpen(true, id)
    end
end

local function HasAtlas(atlas)
    return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) ~= nil
end

-- Blizzard's atlas where the client has it, else a flat color.
local function SetAtlasOr(texture, atlas, useAtlasSize, r, g, b, a)
    if HasAtlas(atlas) then
        texture:SetAtlas(atlas, useAtlasSize)
        return true
    end
    texture:SetColorTexture(r or 0, g or 0, b or 0, a or 0)
    return false
end

local function AtlasHeight(atlas, fallback)
    local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas)
    return info and info.height and info.height > 0 and info.height or fallback
end

-- Blizzard's spell frame around an icon centered x px from owner's left edge (rows and drag ghost).
local function CreateIconArt(owner, x)
    owner.Icon = owner:CreateTexture(nil, "BACKGROUND")
    owner.Icon:SetSize(ICON, ICON)
    owner.Icon:SetPoint("CENTER", owner, "LEFT", x, 0)
    owner.Border = owner:CreateTexture(nil, "BACKGROUND", nil, 1)
    if not SetAtlasOr(owner.Border, "transmog-outfit-spellframe", true) then
        owner.Border:SetSize(ICON_BOX, ICON_BOX)
    end
    owner.Border:SetPoint("CENTER", owner.Icon)
end

-- The card behind the name, from x px to owner's right edge, inset px from top and bottom.
local function CreateCardArt(owner, x, inset)
    owner.Card = owner:CreateTexture(nil, "BORDER")
    SetAtlasOr(owner.Card, "transmog-outfit-card", false, 0, 0, 0, 0.45)
    owner.Card:SetPoint("TOPLEFT", owner, "TOPLEFT", x, -inset)
    owner.Card:SetPoint("BOTTOMRIGHT", owner, "BOTTOMRIGHT", 0, inset)
end

-- Name, and the situations line under it when there is one (centered alone otherwise).
local function SetRowText(row, name, info)
    row.Name:SetText(name or "")
    row.Info:SetText(info or "")
    local hasInfo = info ~= nil and info ~= ""
    local card = row.Select
    row.Name:ClearAllPoints()
    row.Name:SetPoint("LEFT", card, "LEFT", row.textX, hasInfo and 7 or 0)
    row.Name:SetPoint("RIGHT", card, "RIGHT", -10, hasInfo and 7 or 0)
    row.Info:SetShown(hasInfo)
end

local function CreatePart(row, template)
    local part = CreateFrame("Button", nil, row, template)
    part.row = row
    part:RegisterForClicks("LeftButtonUp")
    part:RegisterForDrag("LeftButton")
    part:SetScript("OnDragStart", Part_OnDragStart)
    part:SetScript("OnDragStop", Part_OnDragStop)
    part:SetScript("OnEnter", Part_OnEnter)
    part:SetScript("OnLeave", Part_OnLeave)
    return part
end

-- The icon button is secure: the click runs Blizzard's SECURE_ACTIONS.outfit, never our code. Only touch
-- its attributes, anchors and visibility (and the row's) out of combat.
-- withCard: outfit rows have a card behind the name; "show equipped gear" is icon + label, like Blizzard's.
local function CreateRow(parent, withCard)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(ROW_H)

    local action = CreatePart(row, "SecureActionButtonTemplate")
    action:SetSize(ICON_BOX, ICON_BOX)
    action:SetPoint("LEFT", ICON_X, 0)
    action:SetAttribute("useOnKeyDown", false)
    action:SetAttribute("type1", "outfit")
    action:SetAttribute("shift-type1", NOOP) -- shift-click links instead of wearing
    action:SetAttribute("type2", NOOP)        -- right-click locks: set up by PreClick
    action:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    action:SetScript("PreClick", Action_PreClick)
    action:SetScript("PostClick", Action_PostClick)
    row.Action = action

    CreateIconArt(action, ICON_BOX / 2)
    row.Icon = action.Icon
    local iconHighlight = action:CreateTexture(nil, "HIGHLIGHT")
    if SetAtlasOr(iconHighlight, "transmog-outfit-spellframe", true, 1, 1, 1, 0.15) then
        iconHighlight:SetBlendMode("ADD")
    else
        iconHighlight:SetSize(ICON, ICON)
    end
    iconHighlight:SetPoint("CENTER", row.Icon)

    -- Worn: Blizzard's active spell frame.
    row.Active = action:CreateTexture(nil, "OVERLAY")
    if not SetAtlasOr(row.Active, "transmog-outfit-spellframe-active", true, 1, 0.82, 0, 0.25) then
        row.Active:SetSize(ICON, ICON)
    end
    row.Active:SetPoint("CENTER", row.Icon)
    row.Active:Hide()

    row.Cooldown = CreateFrame("Cooldown", nil, action, "CooldownFrameTemplate")
    row.Cooldown:SetAllPoints(row.Icon)
    row.Cooldown:SetHideCountdownNumbers(true)
    if row.Cooldown.SetDrawBling then row.Cooldown:SetDrawBling(false) end

    -- Locked: Blizzard's own sparkle overlay where it exists, else a small lock icon.
    local ok, overlay = pcall(CreateFrame, "Frame", nil, action, "AutoCastOverlayTemplate")
    if ok and overlay and overlay.ShowAutoCastEnabled then
        overlay:SetSize(ICON, ICON)
        overlay:SetPoint("CENTER", row.Icon)
        overlay:SetFrameLevel(row.Cooldown:GetFrameLevel() + 1)
        overlay:Hide()
        row.LockOverlay = overlay
    else
        row.LockIcon = action:CreateTexture(nil, "OVERLAY", nil, 2)
        row.LockIcon:SetTexture("Interface\\PetBattles\\PetBattle-LockIcon")
        row.LockIcon:SetSize(14, 14)
        row.LockIcon:SetPoint("BOTTOMRIGHT", row.Icon, "BOTTOMRIGHT", 3, -3)
        row.LockIcon:Hide()
    end

    local card = CreatePart(row, nil)
    card:SetPoint("TOPLEFT", row, "TOPLEFT", CARD_X, -1)
    card:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 1)
    card:SetScript("OnClick", Select_OnClick)
    row.Select = card

    if withCard then CreateCardArt(card, 0, 0) end
    -- Hover: the card lights up (also the equipped gear label: it is clickable too).
    local cardHighlight = card:CreateTexture(nil, "HIGHLIGHT")
    if SetAtlasOr(cardHighlight, "transmog-outfit-card", false, 1, 1, 1, 0.06) then
        cardHighlight:SetBlendMode("ADD")
        if not withCard then cardHighlight:SetAlpha(0.5) end
    end
    cardHighlight:SetAllPoints()

    -- Selected (the outfit the preview shows): Blizzard's gold card.
    row.Selected = card:CreateTexture(nil, "ARTWORK")
    SetAtlasOr(row.Selected, "transmog-outfit-card-selected", false, 1, 0.82, 0, 0.14)
    row.Selected:SetAllPoints()
    row.Selected:Hide()

    row.textX = withCard and (TEXT_X - CARD_X) or 6
    row.Name = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.Name:SetJustifyH("LEFT")
    row.Name:SetWordWrap(false)

    row.Info = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.Info:SetPoint("TOPLEFT", row.Name, "BOTTOMLEFT", 0, -3)
    row.Info:SetPoint("TOPRIGHT", row.Name, "BOTTOMRIGHT", 0, -3)
    row.Info:SetJustifyH("LEFT")
    row.Info:SetWordWrap(false)
    local gray = GRAY_FONT_COLOR
    if gray then row.Info:SetTextColor(gray.r, gray.g, gray.b) else row.Info:SetTextColor(0.5, 0.5, 0.5) end
    SetRowText(row, nil, nil)
    return row
end

local function SetLocked(row, locked)
    if row.LockOverlay then
        row.LockOverlay:SetShown(locked)
        row.LockOverlay:ShowAutoCastEnabled(locked)
    else
        row.LockIcon:SetShown(locked)
    end
end

-- enabled: whether the icon can wear the outfit now (the name can always be previewed).
local function SetState(row, active, locked, enabled)
    row.Active:SetShown(active)
    SetLocked(row, locked)
    row.Action:SetEnabled(enabled)
    row.Icon:SetDesaturated(not enabled)
    row.Action:SetAlpha(enabled and 1 or 0.55)
end

-- Blizzard's look for the outfit it shows: gold card, white name.
local function SetSelected(row, selected)
    row.Selected:SetShown(selected)
    row.Name:SetFontObject(selected and "GameFontHighlight" or "GameFontNormal")
end

---------------------------------------------------------------------------
-- Refresh
---------------------------------------------------------------------------

-- Saved order, per character (outfits belong to a character; the saved data is account-wide).
-- Outfits not in it yet (new ones) come after, in Blizzard's order.
local function OrderKey()
    return UnitGUID("player")
end

local function SortOutfits(outfits)
    local saved = ns.db.outfitOrder[OrderKey()]
    if type(saved) ~= "table" or #saved == 0 then return outfits end
    local rank = {}
    for i, id in ipairs(saved) do rank[id] = i end
    local apiPos = {}
    for i, info in ipairs(outfits) do apiPos[info] = i end
    local after = #saved
    table.sort(outfits, function(a, b)
        return (rank[a.outfitID] or after + apiPos[a]) < (rank[b.outfitID] or after + apiPos[b])
    end)
    return outfits
end

local function SituationText(categories)
    if type(categories) ~= "table" or #categories == 0 then return "" end
    return table.concat(categories, TRANSMOG_SITUATION_CATEGORY_LIST_SEPARATOR or ", ")
end

-- The selected row: the outfit the preview shows, or (preview closed) the one you wear, like
-- Blizzard's list selects the outfit it views. Textures only: safe in combat too.
local function SelectedID()
    if Preview.IsOpen() then return Preview.GetPreviewedID() end
    local O = C_TransmogOutfitInfo
    if O.IsEquippedGearOutfitDisplayed() then return Preview.EQUIPPED end
    return O.GetActiveOutfitID()
end

local function UpdateStatus()
    if Compat.IsRestricted() then
        frame.Status:SetText("|cffff6060Not available right now (encounter).|r")
    elseif Preview.IsSupported() then
        frame.Status:SetText("Icon wear · Name preview · Drag reorder")
    else
        frame.Status:SetText("Click wear · Drag reorder")
    end
end

-- Selection marks and the status line. Called on every refresh and whenever the
-- preview changes outfit or opens/closes.
local function UpdateSelection()
    if not equippedRow then return end
    local id = SelectedID()
    SetSelected(equippedRow, id ~= nil and id == Preview.EQUIPPED)
    for _, row in ipairs(rows) do
        SetSelected(row, id ~= nil and id ~= Preview.EQUIPPED and row:IsShown() and row.outfitID == id)
    end
    UpdateStatus()
end

local function UpdateCooldowns()
    local info = C_Spell and C_Spell.GetSpellCooldown and C_Spell.GetSpellCooldown(Compat.OUTFIT_SPELL_ID)
    -- Cooldowns can be secret (combat): check before testing or comparing them in any way.
    local usable, start, duration = false, nil, nil
    if type(info) == "table" and not Compat.IsSecret(info.startTime) and not Compat.IsSecret(info.duration) then
        start, duration = info.startTime or 0, info.duration or 0
        usable = start > 0 and duration > 0
    end
    for _, row in ipairs(rows) do
        if usable then row.Cooldown:SetCooldown(start, duration) else row.Cooldown:Clear() end
    end
    if usable then equippedRow.Cooldown:SetCooldown(start, duration) else equippedRow.Cooldown:Clear() end
end

local function Refresh()
    if not (frame and frame:IsShown()) then return end
    -- The rows are secure: their attributes, anchors and visibility are frozen in combat (the window is
    -- closed by then anyway).
    if InCombatLockdown() then return end
    local OutfitInfo = C_TransmogOutfitInfo
    local restricted = Compat.IsRestricted()
    local inEvent = OutfitInfo.InTransmogEvent and OutfitInfo.InTransmogEvent() or false
    local activeID = OutfitInfo.GetActiveOutfitID()

    local gearDisplayed = OutfitInfo.IsEquippedGearOutfitDisplayed()
    -- Already showing your gear: clicking it again would do nothing.
    equippedRow.Action:SetAttribute("type1", not gearDisplayed and "outfit" or NOOP)
    SetState(equippedRow, gearDisplayed, OutfitInfo.IsEquippedGearOutfitLocked(),
        not restricted and not inEvent)

    local outfits = SortOutfits(OutfitInfo.GetOutfitsInfo() or {})
    local content = frame.Content
    wipe(order)
    for i, info in ipairs(outfits) do
        order[i] = info.outfitID
        local row = rows[i]
        if not row then
            local y = -(LIST_PAD + (i - 1) * ROW_PITCH)
            row = CreateRow(content, true)
            row:SetPoint("TOPLEFT", 0, y)
            row:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, y)
            row.Action:SetAttribute("action", "toggle") -- wearing it already: takes it off, like Blizzard's icons
            rows[i] = row
        end
        row.outfitID = info.outfitID
        row.Action:SetAttribute("outfit-index", info.playerFacingOutfitIndex)
        row.Icon:SetTexture(info.icon)
        SetRowText(row, info.name, SituationText(info.situationCategories))
        SetState(row, info.outfitID == activeID, OutfitInfo.IsLockedOutfit(info.outfitID),
            not restricted and (not inEvent or info.isEventOutfit))
        row:SetAlpha(drag and drag.outfitID == info.outfitID and DRAG_ALPHA or 1)
        row:Show()
    end
    for i = #outfits + 1, #rows do
        rows[i]:Hide()
        rows[i].outfitID = nil
        rows[i].Action:SetAttribute("outfit-index", nil)
    end
    content:SetHeight(#outfits > 0 and LIST_PAD + #outfits * ROW_PITCH or 1)
    frame.Empty:SetShown(#outfits == 0)

    UpdateCooldowns()
    UpdateSelection()
end

---------------------------------------------------------------------------
-- Reorder (drag a row up or down the list)
---------------------------------------------------------------------------

-- slot = the gap the row is dropped into: 0 = above the first row, #order = below the last.
local function MoveOutfit(outfitID, slot)
    local from
    for i, id in ipairs(order) do
        if id == outfitID then from = i break end
    end
    if not from then return end -- deleted while dragged
    local to = slot >= from and slot or slot + 1
    if to == from then return end
    local ids = {}
    for i, id in ipairs(order) do ids[i] = id end
    table.remove(ids, from)
    table.insert(ids, to, outfitID)
    ns.db.outfitOrder[OrderKey()] = ids
end

local function IndexOf(outfitID)
    for i, id in ipairs(order) do
        if id == outfitID then return i end
    end
end

-- OnUpdate of the drag ghost: runs only while a row is dragged.
local function Reorder_OnUpdate(ghost, elapsed)
    if not drag then
        ghost:Hide()
        return
    end
    local scale = frame:GetEffectiveScale()
    local x, y = GetCursorPosition()
    x, y = x / scale, y / scale

    -- Out of the list column: hand the outfit to the cursor, to drop it on an action bar.
    local left, top, bottom = frame:GetLeft(), frame:GetTop(), frame:GetBottom()
    if not (left and top and bottom) or x < left or x > left + LIST_W or y > top or y < bottom then
        local id = drag.outfitID
        StopReorder(false)
        if not InCombatLockdown() then C_TransmogOutfitInfo.PickupOutfit(id) end
        return
    end

    ghost:ClearAllPoints()
    ghost:SetPoint("LEFT", UIParent, "BOTTOMLEFT", x * scale / ghost:GetEffectiveScale() - 20,
        y * scale / ghost:GetEffectiveScale())

    -- Near the list's top or bottom edge: scroll.
    local scroll, content = frame.Scroll, frame.Content
    local sTop, sBottom = scroll:GetTop(), scroll:GetBottom()
    local range = scroll:GetVerticalScrollRange()
    if range > 0 then
        local step = (y > sTop - SCROLL_EDGE and -1) or (y < sBottom + SCROLL_EDGE and 1) or 0
        if step ~= 0 then
            scroll:SetVerticalScroll(ns.Clamp(scroll:GetVerticalScroll() + step * SCROLL_SPEED * elapsed, 0, range))
        end
    end

    -- The gap under the cursor. Dropping right above or below the row itself changes nothing.
    local cy = ns.Clamp(y, sBottom, sTop)
    local slot = ns.Clamp(math.floor((content:GetTop() - LIST_PAD - cy) / ROW_PITCH + 0.5), 0, #order)
    local from = IndexOf(drag.outfitID)
    local line = frame.InsertLine
    if from and slot ~= from and slot ~= from - 1 then
        drag.slot = slot
        -- In the gap above row slot + 1 (the 2 px line straddles it).
        local lineY = -(LIST_PAD + slot * ROW_PITCH) + ROW_GAP / 2 + 1
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", content, "TOPLEFT", CARD_X, lineY)
        line:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, lineY)
        line:Show()
    else
        drag.slot = nil
        line:Hide()
    end
end

function StartReorder(row)
    GameTooltip_Hide()
    drag = { outfitID = row.outfitID }
    row:SetAlpha(DRAG_ALPHA)
    local ghost = frame.DragGhost
    ghost.Icon:SetTexture(row.Icon:GetTexture())
    ghost.Name:SetText(row.Name:GetText())
    ghost:Show()
end

-- drop: put the row where the line shows (false: cancel, or it left the list).
function StopReorder(drop)
    if not drag then return end
    local d = drag
    drag = nil
    frame.DragGhost:Hide()
    frame.InsertLine:Hide()
    if drop and d.slot then MoveOutfit(d.outfitID, d.slot) end
    Refresh() -- new order, and the dragged row's normal look
end

-- Not secure, never anchored to by the secure rows.
local function CreateReorderWidgets(content)
    local ghost = CreateFrame("Frame", nil, frame)
    ghost:SetFrameStrata("TOOLTIP")
    ghost:SetSize(LIST_RIGHT - LIST_LEFT, ROW_H)
    ghost:SetAlpha(0.9)
    ghost:EnableMouse(false)
    ghost:Hide()
    CreateIconArt(ghost, ICON_X + ICON_BOX / 2)
    CreateCardArt(ghost, CARD_X, 1)
    local selected = ghost:CreateTexture(nil, "ARTWORK")
    SetAtlasOr(selected, "transmog-outfit-card-selected", false, 1, 0.82, 0, 0.14)
    selected:SetAllPoints(ghost.Card)
    ghost.Name = ghost:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    ghost.Name:SetPoint("LEFT", TEXT_X, 0)
    ghost.Name:SetPoint("RIGHT", -10, 0)
    ghost.Name:SetJustifyH("LEFT")
    ghost.Name:SetWordWrap(false)
    ghost:SetScript("OnUpdate", Reorder_OnUpdate)
    frame.DragGhost = ghost

    -- A frame (not a texture on content) so it draws above the rows.
    local line = CreateFrame("Frame", nil, content)
    line:SetHeight(2)
    line:SetFrameLevel(content:GetFrameLevel() + 50)
    line:Hide()
    local tex = line:CreateTexture(nil, "OVERLAY")
    tex:SetAllPoints()
    tex:SetColorTexture(1, 0.82, 0, 0.9)
    frame.InsertLine = line
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------

local function SavePosition()
    local saved = ns.db.outfitsWindow
    local point, _, relPoint, x, y = frame:GetPoint(1)
    saved.point, saved.relPoint, saved.x, saved.y = point, relPoint, x, y
    saved.height = math.floor(frame:GetHeight() + 0.5)
end

local function RestorePosition()
    local saved = ns.db.outfitsWindow
    frame:ClearAllPoints()
    if saved.point then
        frame:SetPoint(saved.point, UIParent, saved.relPoint or saved.point, saved.x or 0, saved.y or 0)
    else
        frame:SetPoint("RIGHT", UIParent, "RIGHT", -220, 0)
    end
    frame:SetSize(LIST_W, ns.Clamp(saved.height or DEFAULT_H, MIN_H, MAX_H))
end

-- The screen's width in the window's own units.
local function ScreenWidth()
    return UIParent:GetWidth() * UIParent:GetEffectiveScale() / frame:GetEffectiveScale()
end

local function AnchorTopLeft(left, top)
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
end

-- Size for the preview's state. The window keeps its left edge, so the list stays put and the preview
-- opens to the right (or the window shifts left if the screen ends there).
local function ApplyPreviewSize()
    local open = Preview.IsOpen()
    local height = ns.Clamp(frame:GetHeight(), open and Preview.MIN_HEIGHT or MIN_H, MAX_H)
    local width = LIST_W + (open and Preview.FitWidth(ns.db.outfitsWindow.previewWidth, height) or 0)
    local left, top = frame:GetLeft(), frame:GetTop()
    if left and top then
        AnchorTopLeft(math.max(0, math.min(left, ScreenWidth() - width)), top)
    end
    frame:SetSize(width, height)
    frame.CornerLine:SetShown(open)
    SavePosition()
end

-- Resize grip: height only while the preview is closed, also the preview's width while it is open. Not
-- StartSizing: its bounds are fixed, but the widths allowed here depend on the height. The OnUpdate only
-- runs while the grip is dragged.
local function CursorPosition()
    local scale = frame:GetEffectiveScale()
    local x, y = GetCursorPosition()
    return x / scale, y / scale
end

local function Grip_OnUpdate(grip)
    local x, y = CursorPosition()
    local left, top = grip.left, grip.top
    local open = Preview.IsOpen()
    local minH, maxH = open and Preview.MIN_HEIGHT or MIN_H, math.min(MAX_H, top)
    local room = ScreenWidth() - left - LIST_W -- for the preview, up to the screen's right edge
    if open then maxH = math.min(maxH, room / Preview.MIN_RATIO) end -- a taller one would need more width
    local height = math.floor(ns.Clamp(top - y + grip.offsetY, minH, math.max(minH, maxH)) + 0.5)
    local width = LIST_W
    if open then
        width = LIST_W + Preview.FitWidth(math.min(x + grip.offsetX - left - LIST_W, room), height)
    end
    if width ~= grip.width or height ~= grip.height then
        grip.width, grip.height = width, height
        frame:SetSize(width, height)
    end
end

local function Grip_OnMouseDown(grip, button)
    if button ~= "LeftButton" or InCombatLockdown() then return end
    local left, top, right, bottom = frame:GetLeft(), frame:GetTop(), frame:GetRight(), frame:GetBottom()
    if not (left and top and right and bottom) then return end
    local x, y = CursorPosition()
    grip.left, grip.top = left, top
    grip.offsetX, grip.offsetY = right - x, y - bottom -- the corner keeps its distance to the cursor
    grip.width, grip.height = nil, nil
    AnchorTopLeft(left, top)
    grip:SetScript("OnUpdate", Grip_OnUpdate)
end

-- Released, or the window closed during the drag.
local function Grip_Stop(grip)
    if not grip:GetScript("OnUpdate") then return end
    grip:SetScript("OnUpdate", nil)
    -- Only a drag saves the width: opening the preview in a shorter window doesn't forget it.
    if grip.width and Preview.IsOpen() then ns.db.outfitsWindow.previewWidth = grip.width - LIST_W end
    SavePosition()
end

-- The preview button: in the title bar, right next to the close button and drawn like it: Blizzard's
-- red maximize/minimize button (world map, professions). Expand arrows while the preview is closed (the
-- window grows), condense arrows while it is open. Where those atlases are missing: Blizzard's gray
-- square button with an eye (the quest tracker's), pressed and lit while open.
local RED_SIZE = 24                 -- = the close button
local RED_EXPAND, RED_CONDENSE = "RedButton-Expand", "RedButton-Condense"
local TOGGLE_SIZE = 26              -- the square art has a soft margin: its visible part matches the close button
local EYE_ATLAS = "socialqueuing-icon-eye"
local BUTTON_UP, BUTTON_DOWN = "common-button-square-gray-up", "common-button-square-gray-down"
local FILE_UP, FILE_DOWN = "Interface\\Buttons\\UI-SquareButton-Up", "Interface\\Buttons\\UI-SquareButton-Down"

local function SetButtonArt(texture, atlas, file)
    if HasAtlas(atlas) then texture:SetAtlas(atlas, false) else texture:SetTexture(file) end
end

local function UpdatePreviewToggle()
    local toggle = frame.PreviewToggle
    if not toggle then return end
    local open = Preview.IsOpen()
    if toggle.red then
        local atlas = open and RED_CONDENSE or RED_EXPAND
        toggle:SetNormalAtlas(atlas)
        toggle:SetPushedAtlas(atlas .. "-Pressed")
        return
    end
    SetButtonArt(toggle.Art, open and BUTTON_DOWN or BUTTON_UP, open and FILE_DOWN or FILE_UP)
    toggle.Icon:ClearAllPoints()
    toggle.Icon:SetPoint("CENTER", open and 1 or 0, open and -1 or 0) -- pressed: art and eye shift down-right
    if open then toggle.Icon:SetVertexColor(1, 0.86, 0.3) else toggle.Icon:SetVertexColor(0.85, 0.85, 0.85) end
end

-- open: true/false. outfitID (optional): what to show when opening (else the last outfit, or what you wear).
function SetPreviewOpen(open, outfitID)
    if InCombatLockdown() then return end -- resizing moves the secure rows
    ns.db.outfitsWindow.preview = open and true or false
    Preview.SetShown(open, outfitID)
    ApplyPreviewSize()
    UpdatePreviewToggle()
end

local function PreviewToggle_OnEnter(toggle)
    GameTooltip:SetOwner(toggle, "ANCHOR_RIGHT")
    GameTooltip:SetText(Preview.IsOpen() and "Hide preview" or "Show preview")
    GameTooltip:AddLine("Click an outfit's name to see it on your character, click its icon to wear it.", 1, 1, 1, true)
    GameTooltip:Show()
end

-- Fallback art: gray square button + eye.
local function CreateSquareArt(toggle)
    toggle.Art = toggle:CreateTexture(nil, "BACKGROUND")
    toggle.Art:SetAllPoints()

    toggle.Icon = toggle:CreateTexture(nil, "ARTWORK")
    toggle.Icon:SetSize(13, 13)
    if HasAtlas(EYE_ATLAS) then
        toggle.Icon:SetAtlas(EYE_ATLAS, false)
    else
        toggle.Icon:SetTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up")
    end

    local highlight = toggle:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints(toggle.Icon)
    if HasAtlas(EYE_ATLAS) then highlight:SetAtlas(EYE_ATLAS, false) else highlight:SetColorTexture(1, 1, 1, 0.2) end
    highlight:SetBlendMode("ADD")
    highlight:SetAlpha(0.5)
end

local function CreatePreviewToggle()
    local toggle = CreateFrame("Button", nil, frame)
    toggle.red = HasAtlas(RED_EXPAND) and HasAtlas(RED_CONDENSE)
    local size = toggle.red and RED_SIZE or TOGGLE_SIZE
    toggle:SetSize(size, size)
    local close = frame.CloseButton
    if close then
        -- Blizzard puts its maximize/minimize button flush against the close button (professions).
        toggle:SetPoint("RIGHT", close, "LEFT", toggle.red and 0 or 2, 0)
        toggle:SetFrameLevel(close:GetFrameLevel())
    else
        toggle:SetPoint("TOPRIGHT", -22, 1)
        toggle:SetFrameLevel(frame:GetFrameLevel() + 510)
    end

    if toggle.red then
        toggle:SetHighlightAtlas("RedButton-Highlight", "ADD")
    else
        CreateSquareArt(toggle)
    end

    toggle:SetScript("OnClick", function(self)
        if PlaySound and SOUNDKIT then
            PlaySound(Preview.IsOpen() and SOUNDKIT.IG_MAINMENU_CLOSE or SOUNDKIT.IG_MAINMENU_OPEN)
        end
        SetPreviewOpen(not Preview.IsOpen())
        if self:IsMouseOver() then PreviewToggle_OnEnter(self) end -- new tooltip title
    end)
    toggle:SetScript("OnEnter", PreviewToggle_OnEnter)
    toggle:SetScript("OnLeave", GameTooltip_Hide)
    frame.PreviewToggle = toggle
    UpdatePreviewToggle()
end

local function OnEvent(_, event)
    if event == "SPELL_UPDATE_COOLDOWN" then
        UpdateCooldowns()
    elseif event == "ADDON_RESTRICTION_STATE_CHANGED" then
        -- The restriction state reads as inactive while this event is being dispatched: look next frame.
        C_Timer.After(0, Refresh)
    else
        Refresh()
    end
end

local EVENTS = {
    "TRANSMOG_OUTFITS_CHANGED", "TRANSMOG_DISPLAYED_OUTFIT_CHANGED", "SPELL_UPDATE_COOLDOWN",
}

-- PLAYER_REGEN_DISABLED runs just before combat lockdown starts: the last moment the window (protected
-- by its secure rows) can still be hidden. Escape could not close it in combat otherwise.
local function OnCombatStart()
    if frame and frame:IsShown() then
        frame:Hide()
        reopenAfterCombat = true
    end
end

local function OnCombatEnd()
    if reopenAfterCombat then
        reopenAfterCombat = false
        ns.ShowOutfits()
    end
end

local combatHooked = false
local function HookCombat()
    if combatHooked then return end
    combatHooked = true
    ns.RegisterEvent("PLAYER_REGEN_DISABLED", OnCombatStart)
    ns.RegisterEvent("PLAYER_REGEN_ENABLED", OnCombatEnd)
end

-- The list column, drawn like Blizzard's OutfitCollection: dark background, soft gradients at the top
-- and bottom, and its corner line on the right edge (shown while the preview is open next to it).
local function CreateListColumn(top, inset)
    local left = frame.insetSide
    local bg = frame:CreateTexture(nil, "BACKGROUND", nil, 2)
    bg:SetPoint("TOPLEFT", left, -top)
    bg:SetPoint("BOTTOMRIGHT", frame, "BOTTOMLEFT", LIST_W, inset)
    SetAtlasOr(bg, "transmog-outfit-darkbg", false, 0, 0, 0, 0.35)

    local gradientTop = frame:CreateTexture(nil, "BACKGROUND", nil, 3)
    if SetAtlasOr(gradientTop, "transmog-outfit-toptexture", false) then
        gradientTop:SetPoint("TOPLEFT", left, -top)
        gradientTop:SetPoint("TOPRIGHT", frame, "TOPLEFT", LIST_W, -top)
        gradientTop:SetHeight(AtlasHeight("transmog-outfit-toptexture", 120))
    end
    local gradientBottom = frame:CreateTexture(nil, "BACKGROUND", nil, 3)
    if SetAtlasOr(gradientBottom, "transmog-outfit-bottomtexture", false) then
        gradientBottom:SetPoint("BOTTOMLEFT", left, inset)
        gradientBottom:SetPoint("BOTTOMRIGHT", frame, "BOTTOMLEFT", LIST_W, inset)
        gradientBottom:SetHeight(AtlasHeight("transmog-outfit-bottomtexture", 120))
    end

    local corner = frame:CreateTexture(nil, "BACKGROUND", nil, 4)
    SetAtlasOr(corner, "transmog-outfit-darkbg-cornerline", false, 1, 1, 1, 0.08)
    corner:SetPoint("TOPRIGHT", frame, "TOPLEFT", LIST_W, -top)
    corner:SetPoint("BOTTOMRIGHT", frame, "BOTTOMLEFT", LIST_W, inset)
    corner:SetWidth(HasAtlas("transmog-outfit-darkbg-cornerline") and 6 or 1)
    corner:Hide()
    frame.CornerLine = corner
end

-- Blizzard's gold divider line across the list column. point: TOPLEFT (y from the top) or BOTTOMLEFT.
local function CreateDivider(point, y)
    local line = frame:CreateTexture(nil, "ARTWORK")
    if SetAtlasOr(line, "transmog-outfit-dividerline", false, 1, 0.82, 0, 0.25) then
        line:SetHeight(AtlasHeight("transmog-outfit-dividerline", 2))
    else
        line:SetHeight(1)
    end
    -- Both ends are measured from the window's left edge (its width changes with the preview).
    line:SetPoint(point, frame, point, frame.insetSide + 4, y)
    line:SetPoint(point == "TOPLEFT" and "TOPRIGHT" or "BOTTOMRIGHT", frame, point, LIST_W - 4, y)
end

-- Blizzard's thin scroll bar (the one its outfit list uses), only while the list doesn't fit. Without
-- it (older clients), the mouse wheel still scrolls.
local function SetUpScrolling(scroll)
    local canUseBar = ScrollUtil and ScrollUtil.InitScrollFrameWithScrollBar
        and C_XMLUtil and C_XMLUtil.GetTemplateInfo and C_XMLUtil.GetTemplateInfo("MinimalScrollBar")
    local ok, bar = false, nil
    if canUseBar then ok, bar = pcall(CreateFrame, "EventFrame", nil, frame, "MinimalScrollBar") end
    if ok and bar then
        bar:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 6, -4)
        bar:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", 6, 4)
        ScrollUtil.InitScrollFrameWithScrollBar(scroll, bar)
        scroll:EnableMouseWheel(true)
        if scroll.SetPanExtent then scroll:SetPanExtent(ROW_PITCH) end -- one row per wheel step
        bar:Hide()
        scroll:HookScript("OnScrollRangeChanged", function(_, _, yRange)
            bar:SetShown((yRange or 0) > 0.5)
        end)
        frame.ScrollBar = bar
        return
    end
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(s, delta)
        s:SetVerticalScroll(ns.Clamp(s:GetVerticalScroll() - delta * ROW_PITCH, 0, s:GetVerticalScrollRange()))
    end)
end

local function CreateWindow()
    frame = Compat.CreatePanelFrame("BetterTransmogOutfitsFrame", "Outfits")
    local CONTENT_TOP, CONTENT_INSET = frame.insetTop, frame.insetBottom
    frame:Hide()
    frame:SetFrameStrata("MEDIUM")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(f)
        f:StopMovingOrSizing()
        SavePosition()
    end)

    -- For OutfitPreview: where its area starts and the frame's inner margins.
    frame.listWidth, frame.contentTop, frame.contentInset = LIST_W, CONTENT_TOP, CONTENT_INSET

    CreateListColumn(CONTENT_TOP, CONTENT_INSET)

    -- "Show equipped gear" sits above the list, like in Blizzard's window: icon and gold label.
    local headerTop = CONTENT_TOP + 10
    equippedRow = CreateRow(frame, false)
    equippedRow.isEquipped = true
    equippedRow.Action:SetAttribute("action", "clear")
    equippedRow:SetPoint("TOPLEFT", LIST_LEFT, -headerTop)
    equippedRow:SetPoint("TOPRIGHT", frame, "TOPLEFT", LIST_RIGHT, -headerTop)
    equippedRow.Icon:SetTexture(C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(CLEAR_SPELL_ID) or 134400)
    SetRowText(equippedRow, TRANSMOG_SHOW_EQUIPPED_GEAR
        or C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(CLEAR_SPELL_ID) or "Show equipped gear")

    -- Blizzard's divider lines above and below the list. The scroll frame anchors to the window, not to
    -- them: the secure rows inside can't depend on a texture's position ("Cannot anchor protected
    -- frames to regions").
    local listTop = headerTop + ROW_H + 12
    CreateDivider("TOPLEFT", -(listTop - 2))
    CreateDivider("BOTTOMLEFT", BOTTOM_H - 2)

    local scroll = CreateFrame("ScrollFrame", nil, frame)
    scroll:SetPoint("TOPLEFT", LIST_LEFT, -listTop)
    scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMLEFT", LIST_RIGHT, BOTTOM_H + 2)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(LIST_RIGHT - LIST_LEFT, 1)
    scroll:SetScrollChild(content)
    frame.Scroll, frame.Content = scroll, content
    SetUpScrolling(scroll)
    CreateReorderWidgets(content)

    frame.Empty = frame:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    frame.Empty:SetPoint("TOPLEFT", scroll, "TOPLEFT", 6, -10)
    frame.Empty:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", -6, -10)
    frame.Empty:SetJustifyH("LEFT")
    frame.Empty:SetText("No saved outfits yet. Save outfits at a transmogrifier, then switch between them here.")
    frame.Empty:Hide()

    frame.Status = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    frame.Status:SetPoint("BOTTOMLEFT", 14, CONTENT_INSET + 11)
    frame.Status:SetPoint("BOTTOMRIGHT", frame, "BOTTOMLEFT", LIST_W - 20, CONTENT_INSET + 11)
    frame.Status:SetJustifyH("LEFT")
    frame.Status:SetWordWrap(false)

    -- Resize grip
    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -5, 5)
    grip:SetFrameLevel(frame:GetFrameLevel() + 20) -- above the preview's model
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", Grip_OnMouseDown)
    grip:SetScript("OnMouseUp", Grip_Stop)
    grip:SetScript("OnHide", Grip_Stop)

    Preview.Attach(frame, UpdateSelection)
    if Preview.IsSupported() then CreatePreviewToggle() end

    frame:SetScript("OnEvent", OnEvent)
    frame:SetScript("OnShow", function(f)
        for _, event in ipairs(EVENTS) do f:RegisterEvent(event) end
        if Compat.hasRestrictionEvent then f:RegisterEvent("ADDON_RESTRICTION_STATE_CHANGED") end
        Refresh()
    end)
    frame:SetScript("OnHide", function(f)
        f:UnregisterAllEvents()
        StopReorder(false)
    end)

    tinsert(UISpecialFrames, "BetterTransmogOutfitsFrame") -- Escape closes it
    RestorePosition()
end

function ns.ShowOutfits()
    if not ns.db then return end
    if not Compat.hasOutfits then
        ns.Print("Outfits are not available on this client.")
        return
    end
    HookCombat()
    if InCombatLockdown() then
        -- Secure buttons can't be set up or shown now: open it once combat ends.
        reopenAfterCombat = true
        ns.Print("The Outfits window opens after combat.")
        return
    end
    local created = not frame
    if created then CreateWindow() end
    frame:Show()
    frame:Raise()
    -- The preview starts open (nil = never toggled); only closing it with the tab saves false.
    if created and ns.db.outfitsWindow.preview ~= false and Preview.IsSupported() then SetPreviewOpen(true) end
end

function ns.ToggleOutfits()
    if InCombatLockdown() and reopenAfterCombat then
        reopenAfterCombat = false -- toggled again in combat: don't reopen after all
        ns.Print("The Outfits window stays closed.")
    elseif frame and frame:IsShown() then
        frame:Hide()
    else
        ns.ShowOutfits()
    end
end
