-- BetterTransmog: Outfits window
-- A small window, usable anywhere, to switch between your saved transmog outfits (no transmogrifier
-- needed). With the preview open: click = preview, click again = wear. Preview closed: click = wear
-- (again = take it off). Drag = reorder the list (the order is saved per character), drag out of the
-- list = put it on an action bar.
--
-- Changing the displayed outfit is protected (ChangeDisplayedOutfit / ChangeToOutfit cast the outfit
-- spell), so each row is a SecureActionButton using Blizzard's own "outfit" action (the one /outfit
-- uses). That action has no lock toggle, so locking stays in Blizzard's transmog window / spellbook.
-- Secure buttons make the window protected in combat: it closes when combat starts (the last moment it
-- still can) and reopens after. It is also disabled while an encounter restriction is active.
-- It never opens Blizzard's transmog window (that is what caused v2's taint errors).
-- The right side is a collapsible outfit preview (OutfitPreview.lua), open by default: the tab on the
-- list's right edge opens and closes it, the window grows to the right; while open, clicking a row
-- shows that outfit.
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
-- List area inside the window: left edge, and right edge (room for the scroll bar and the preview tab).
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
local StartReorder, StopReorder

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------

local function RowPreviewID(row)
    if row.isEquipped then return Preview.EQUIPPED end
    return row.outfitID
end

-- Outfit rows: dragging reorders them; leaving the list picks the outfit up for the action bars.
-- "Show equipped gear" isn't part of the list: dragging it picks it up right away.
local function Row_OnDragStart(row)
    if InCombatLockdown() then return end
    if row.isEquipped then
        C_TransmogOutfitInfo.PickupOutfit(0) -- 0 = the "show equipped gear" entry
    elseif row.outfitID then
        StartReorder(row)
    end
end

local function Row_OnDragStop()
    StopReorder(true)
end

local function CanLink()
    return Preview.IsSupported() and Compat.CanLinkOutfits()
end

local function Row_OnEnter(row)
    if drag then return end -- no tooltips or preview while reordering
    -- With the preview open the tooltip goes on the list's left, so it doesn't cover the preview.
    if Preview.IsOpen() then
        GameTooltip:SetOwner(row, "ANCHOR_NONE")
        GameTooltip:SetPoint("RIGHT", row, "LEFT", -14, 0)
    else
        GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    end
    if row.isEquipped then
        GameTooltip:SetSpellByID(CLEAR_SPELL_ID)
    elseif row.outfitID and Compat.hasOutfitTooltip then
        GameTooltip:SetOutfit(row.outfitID)
    else
        GameTooltip:SetText(row.Name:GetText() or "")
    end
    GameTooltip:AddLine(" ")
    if Preview.IsOpen() then
        GameTooltip:AddLine("|cffffd200Click|r  preview", 1, 1, 1)
        GameTooltip:AddLine("|cffffd200Click again|r  wear", 1, 1, 1)
    else
        GameTooltip:AddLine("|cffffd200Click|r  wear", 1, 1, 1)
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

local function Row_OnLeave()
    GameTooltip_Hide()
end

-- PostClick (not OnClick) runs after the secure click, as our own code.
-- Shift-click links the outfit in chat: the rows' "shift-type1" is Blizzard's no-op value, so the
-- secure click did nothing.
-- Plain click with the preview open, on an outfit it doesn't show yet: show it. That row's "type1" was
-- the no-op (see UpdateClickActions), so the secure click did nothing either; showing it arms the row,
-- so the next click wears it.
local function Row_PostClick(row, button)
    if button ~= "LeftButton" then return end
    local id = RowPreviewID(row)
    if IsShiftKeyDown() then
        local link, reason = Preview.GetLink(id)
        if link then
            ns.InsertChatLink(link)
        elseif reason == "transmog" then
            ns.Print("Close the transmog window to link outfits from here.")
        else
            ns.Print("Could not make a link for this outfit.")
        end
        return
    end
    if Preview.IsOpen() and id ~= nil and Preview.GetPreviewedID() ~= id then
        Preview.Select(id)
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

-- The icon part of a row (also used by the drag ghost): Blizzard's spell frame around the icon.
local function CreateIconArt(owner)
    owner.Icon = owner:CreateTexture(nil, "BACKGROUND")
    owner.Icon:SetSize(ICON, ICON)
    owner.Icon:SetPoint("CENTER", owner, "LEFT", ICON_X + ICON_BOX / 2, 0)
    owner.Border = owner:CreateTexture(nil, "BACKGROUND", nil, 1)
    if not SetAtlasOr(owner.Border, "transmog-outfit-spellframe", true) then
        owner.Border:SetSize(ICON_BOX, ICON_BOX)
    end
    owner.Border:SetPoint("CENTER", owner.Icon)
end

-- The card behind the name (also used by the drag ghost).
local function CreateCardArt(owner)
    owner.Card = owner:CreateTexture(nil, "BORDER")
    SetAtlasOr(owner.Card, "transmog-outfit-card", false, 0, 0, 0, 0.45)
    owner.Card:SetPoint("TOPLEFT", owner, "TOPLEFT", CARD_X, -1)
    owner.Card:SetPoint("BOTTOMRIGHT", owner, "BOTTOMRIGHT", 0, 1)
end

-- Name, and the situations line under it when there is one (centered alone otherwise).
local function SetRowText(row, name, info)
    row.Name:SetText(name or "")
    row.Info:SetText(info or "")
    local hasInfo = info ~= nil and info ~= ""
    row.Name:ClearAllPoints()
    row.Name:SetPoint("LEFT", row, "LEFT", row.textX, hasInfo and 7 or 0)
    row.Name:SetPoint("RIGHT", row, "RIGHT", -10, hasInfo and 7 or 0)
    row.Info:SetShown(hasInfo)
end

-- Rows are secure action buttons: the click runs Blizzard's SECURE_ACTIONS.outfit, never our code.
-- Never SetScript("OnClick") on them (that would replace the secure handler). Only touch their
-- attributes, size, anchors and visibility out of combat.
-- withCard: outfit rows have a card behind the name; "show equipped gear" is icon + label, like Blizzard's.
local function CreateRow(parent, withCard)
    local row = CreateFrame("Button", nil, parent, "SecureActionButtonTemplate")
    row:SetHeight(ROW_H)
    row:SetAttribute("useOnKeyDown", false)
    row:SetAttribute("shift-type1", ATTRIBUTE_NOOP or "") -- shift-click links instead of wearing
    row:RegisterForClicks("LeftButtonUp")
    row:RegisterForDrag("LeftButton")

    CreateIconArt(row)
    local iconHighlight = row:CreateTexture(nil, "HIGHLIGHT")
    if SetAtlasOr(iconHighlight, "transmog-outfit-spellframe", true, 1, 1, 1, 0.15) then
        iconHighlight:SetBlendMode("ADD")
    else
        iconHighlight:SetSize(ICON, ICON)
    end
    iconHighlight:SetPoint("CENTER", row.Icon)

    if withCard then
        CreateCardArt(row)
        local cardHighlight = row:CreateTexture(nil, "HIGHLIGHT")
        if SetAtlasOr(cardHighlight, "transmog-outfit-card", false, 1, 1, 1, 0.06) then
            cardHighlight:SetBlendMode("ADD")
        end
        cardHighlight:SetAllPoints(row.Card)
    end

    -- Selected (the outfit the preview shows): Blizzard's gold card.
    row.Selected = row:CreateTexture(nil, "ARTWORK")
    SetAtlasOr(row.Selected, "transmog-outfit-card-selected", false, 1, 0.82, 0, 0.14)
    row.Selected:SetPoint("TOPLEFT", row, "TOPLEFT", CARD_X, -1)
    row.Selected:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 1)
    row.Selected:Hide()

    -- Worn: Blizzard's active spell frame.
    row.Active = row:CreateTexture(nil, "OVERLAY")
    if not SetAtlasOr(row.Active, "transmog-outfit-spellframe-active", true, 1, 0.82, 0, 0.25) then
        row.Active:SetSize(ICON, ICON)
    end
    row.Active:SetPoint("CENTER", row.Icon)
    row.Active:Hide()

    row.Cooldown = CreateFrame("Cooldown", nil, row, "CooldownFrameTemplate")
    row.Cooldown:SetAllPoints(row.Icon)
    row.Cooldown:SetHideCountdownNumbers(true)
    if row.Cooldown.SetDrawBling then row.Cooldown:SetDrawBling(false) end

    -- Locked: Blizzard's own sparkle overlay where it exists, else a small lock icon.
    local ok, overlay = pcall(CreateFrame, "Frame", nil, row, "AutoCastOverlayTemplate")
    if ok and overlay and overlay.ShowAutoCastEnabled then
        overlay:SetSize(ICON, ICON)
        overlay:SetPoint("CENTER", row.Icon)
        overlay:SetFrameLevel(row.Cooldown:GetFrameLevel() + 1)
        overlay:Hide()
        row.LockOverlay = overlay
    else
        row.LockIcon = row:CreateTexture(nil, "OVERLAY", nil, 2)
        row.LockIcon:SetTexture("Interface\\PetBattles\\PetBattle-LockIcon")
        row.LockIcon:SetSize(14, 14)
        row.LockIcon:SetPoint("BOTTOMRIGHT", row.Icon, "BOTTOMRIGHT", 3, -3)
        row.LockIcon:Hide()
    end

    row.textX = withCard and TEXT_X or (CARD_X + 6)
    row.Name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.Name:SetJustifyH("LEFT")
    row.Name:SetWordWrap(false)

    row.Info = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.Info:SetPoint("TOPLEFT", row.Name, "BOTTOMLEFT", 0, -3)
    row.Info:SetPoint("TOPRIGHT", row.Name, "BOTTOMRIGHT", 0, -3)
    row.Info:SetJustifyH("LEFT")
    row.Info:SetWordWrap(false)
    local gray = GRAY_FONT_COLOR
    if gray then row.Info:SetTextColor(gray.r, gray.g, gray.b) else row.Info:SetTextColor(0.5, 0.5, 0.5) end
    SetRowText(row, nil, nil)

    row:SetScript("OnDragStart", Row_OnDragStart)
    row:SetScript("OnDragStop", Row_OnDragStop)
    row:SetScript("OnEnter", Row_OnEnter)
    row:SetScript("OnLeave", Row_OnLeave)
    row:SetScript("PostClick", Row_PostClick)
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

local function SetState(row, active, locked, enabled)
    row.Active:SetShown(active)
    SetLocked(row, locked)
    row:SetEnabled(enabled)
    row.Icon:SetDesaturated(not enabled)
    row:SetAlpha(enabled and 1 or 0.55)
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

local NOOP = ATTRIBUTE_NOOP or ""

-- Which rows wear their outfit on a click ("type1" = Blizzard's outfit action; else the no-op, and
-- Row_PostClick previews instead).
-- Preview closed: every row, one click wears (again on the worn one takes it off, like Blizzard's icons).
-- Preview open: only the previewed row, so the first click previews and the second wears; not when you
-- wear it already (the preview opens on what you wear: a click there must not take it off by surprise).
-- Attributes of secure buttons: out of combat only (the window is closed in combat anyway).
local function UpdateClickActions(selectedID)
    if InCombatLockdown() then return end
    local O = C_TransmogOutfitInfo
    local open = Preview.IsOpen()
    local gearDisplayed = O.IsEquippedGearOutfitDisplayed()
    local wornID = not gearDisplayed and O.GetActiveOutfitID() or nil
    -- Already showing your gear: clicking it again would do nothing.
    local gearArmed = not gearDisplayed and (not open or selectedID == Preview.EQUIPPED)
    equippedRow:SetAttribute("type1", gearArmed and "outfit" or NOOP)
    for _, row in ipairs(rows) do
        local id = row.outfitID
        local armed = id ~= nil and (not open or (id == selectedID and id ~= wornID))
        row:SetAttribute("type1", armed and "outfit" or NOOP)
    end
end

local function UpdateStatus()
    if Compat.IsRestricted() then
        frame.Status:SetText("|cffff6060Not available right now (encounter).|r")
    elseif Preview.IsOpen() then
        frame.Status:SetText("Click preview · Again wear · Drag reorder")
    else
        frame.Status:SetText("Click wear · Drag reorder")
    end
end

-- Selection marks, click actions and the status line. Called on every refresh and whenever the
-- preview changes outfit or opens/closes.
local function UpdateSelection()
    if not equippedRow then return end
    local id = SelectedID()
    SetSelected(equippedRow, id ~= nil and id == Preview.EQUIPPED)
    for _, row in ipairs(rows) do
        SetSelected(row, id ~= nil and id ~= Preview.EQUIPPED and row:IsShown() and row.outfitID == id)
    end
    UpdateClickActions(id)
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
            -- "type1" is set by UpdateClickActions.
            row:SetAttribute("action", "toggle") -- wearing it already: takes it off, like Blizzard's icons
            rows[i] = row
        end
        row.outfitID = info.outfitID
        row:SetAttribute("outfit-index", info.playerFacingOutfitIndex)
        row.Icon:SetTexture(info.icon)
        SetRowText(row, info.name, SituationText(info.situationCategories))
        SetState(row, info.outfitID == activeID, OutfitInfo.IsLockedOutfit(info.outfitID),
            not restricted and (not inEvent or info.isEventOutfit))
        if drag and drag.outfitID == info.outfitID then row:SetAlpha(DRAG_ALPHA) end
        row:Show()
    end
    for i = #outfits + 1, #rows do
        rows[i]:Hide()
        rows[i].outfitID = nil
        rows[i]:SetAttribute("outfit-index", nil)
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
    CreateIconArt(ghost)
    CreateCardArt(ghost)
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

-- Width (and minimum height) for the preview's state. The window keeps its left edge, so the list
-- stays put and the preview opens to the right (or the window shifts left if the screen ends there).
local function ApplyPreviewSize()
    local open = Preview.IsOpen()
    local width = LIST_W + (open and Preview.WIDTH or 0)
    local minH = open and Preview.MIN_HEIGHT or MIN_H
    local left, top = frame:GetLeft(), frame:GetTop()
    local screenW = UIParent:GetWidth() * UIParent:GetEffectiveScale() / frame:GetEffectiveScale()
    if left and top then
        left = math.max(0, math.min(left, screenW - width))
        frame:ClearAllPoints()
        frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
    end
    Compat.SetResizeBounds(frame, width, minH, width, MAX_H)
    frame:SetSize(width, ns.Clamp(frame:GetHeight(), minH, MAX_H))
    frame.CornerLine:SetShown(open)
    SavePosition()
end

local ARROW_ATLAS = { [true] = "common-icon-backarrow", [false] = "common-icon-forwardarrow" }
local ARROW_FILE = {
    [true] = "Interface\\Buttons\\UI-SpellbookIcon-PrevPage-",
    [false] = "Interface\\Buttons\\UI-SpellbookIcon-NextPage-",
}

-- The preview tab: a drawer handle on the list column's right edge, vertically centered. That edge is
-- the window's right border while the preview is closed (the tab sticks out of it, arrow pointing out)
-- and the seam between list and preview while it is open (arrow pointing back), so it never moves.
local TAB_W, TAB_H = 16, 76
local TAB_BORDER = { 0.85, 0.68, 0.25, 0.55 }
local TAB_BORDER_HOVER = { 1, 0.82, 0, 1 }

local function SetTabHighlight(tab, on)
    local c = on and TAB_BORDER_HOVER or TAB_BORDER
    for _, edge in ipairs(tab.Edges) do edge:SetColorTexture(c[1], c[2], c[3], c[4]) end
    tab.Bg:SetColorTexture(on and 0.12 or 0.04, on and 0.10 or 0.04, on and 0.06 or 0.04, 0.95)
    if on then tab.Arrow:SetVertexColor(1, 1, 1) else tab.Arrow:SetVertexColor(1, 0.82, 0) end
end

local function UpdatePreviewToggle()
    local tab = frame.PreviewToggle
    if not tab then return end
    -- Closed: points out (open it); open: points back at the list (close it).
    local open = Preview.IsOpen()
    if HasAtlas(ARROW_ATLAS[open]) then
        tab.Arrow:SetAtlas(ARROW_ATLAS[open], false)
    else
        tab.Arrow:SetTexture(ARROW_FILE[open] .. "Up")
    end
end

local function SetPreviewOpen(open)
    if InCombatLockdown() then return end -- resizing moves the secure rows
    ns.db.outfitsWindow.preview = open and true or false
    Preview.SetShown(open)
    ApplyPreviewSize()
    UpdatePreviewToggle()
end

local function PreviewTab_OnEnter(tab)
    SetTabHighlight(tab, true)
    GameTooltip:SetOwner(tab, "ANCHOR_RIGHT")
    GameTooltip:SetText(Preview.IsOpen() and "Hide preview" or "Show preview")
    GameTooltip:AddLine("See an outfit on your character before you wear it: click it in the list to preview it, click it again to wear it.", 1, 1, 1, true)
    GameTooltip:Show()
end

local function PreviewTab_OnLeave(tab)
    SetTabHighlight(tab, false)
    GameTooltip_Hide()
end

local function CreatePreviewToggle()
    local tab = CreateFrame("Button", nil, frame)
    tab:SetSize(TAB_W, TAB_H)
    tab:SetPoint("CENTER", frame, "LEFT", LIST_W, 0)
    tab:SetFrameLevel(frame:GetFrameLevel() + 30) -- above the preview's model, which eats clicks

    tab.Bg = tab:CreateTexture(nil, "BACKGROUND")
    tab.Bg:SetAllPoints()
    tab.Edges = {}
    local function Edge(p1, p2, w, h)
        local t = tab:CreateTexture(nil, "BORDER")
        t:SetPoint(p1)
        t:SetPoint(p2)
        if w then t:SetWidth(w) else t:SetHeight(h) end
        tab.Edges[#tab.Edges + 1] = t
    end
    Edge("TOPLEFT", "TOPRIGHT", nil, 1)
    Edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 1)
    Edge("TOPLEFT", "BOTTOMLEFT", 1, nil)
    Edge("TOPRIGHT", "BOTTOMRIGHT", 1, nil)

    -- Grip dots above and below the arrow: reads as a handle you can pull.
    for _, y in ipairs({ 22, -22 }) do
        for i = -1, 1 do
            local dot = tab:CreateTexture(nil, "ARTWORK")
            dot:SetSize(2, 2)
            dot:SetPoint("CENTER", 0, y + i * 5)
            dot:SetColorTexture(1, 0.82, 0, 0.45)
        end
    end

    tab.Arrow = tab:CreateTexture(nil, "ARTWORK")
    tab.Arrow:SetSize(12, 12)
    tab.Arrow:SetPoint("CENTER")

    tab:SetScript("OnClick", function(self)
        SetPreviewOpen(not Preview.IsOpen())
        if self:IsMouseOver() then PreviewTab_OnEnter(self) end -- new tooltip title
    end)
    tab:SetScript("OnEnter", PreviewTab_OnEnter)
    tab:SetScript("OnLeave", PreviewTab_OnLeave)
    frame.PreviewToggle = tab
    SetTabHighlight(tab, false)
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
    frame:SetResizable(true)
    Compat.SetResizeBounds(frame, LIST_W, MIN_H, LIST_W, MAX_H)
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
    equippedRow:SetAttribute("action", "clear")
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

    -- Vertical resize grip
    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -5, 5)
    grip:SetFrameLevel(frame:GetFrameLevel() + 20) -- above the preview's model
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function() frame:StartSizing("BOTTOM") end)
    grip:SetScript("OnMouseUp", function()
        frame:StopMovingOrSizing()
        SavePosition()
    end)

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
