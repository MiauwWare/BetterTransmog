-- BetterTransmog: Outfits window
-- A small window, usable anywhere, to switch between your saved transmog outfits (no transmogrifier
-- needed): left-click = wear (again = take it off), drag = reorder the list (the order is saved per
-- character), drag out of the list = put it on an action bar.
--
-- Changing the displayed outfit is protected (ChangeDisplayedOutfit / ChangeToOutfit cast the outfit
-- spell), so each row is a SecureActionButton using Blizzard's own "outfit" action (the one /outfit
-- uses). That action has no lock toggle, so locking stays in Blizzard's transmog window / spellbook.
-- Secure buttons make the window protected in combat: it closes when combat starts (the last moment it
-- still can) and reopens after. It is also disabled while an encounter restriction is active.
-- It never opens Blizzard's transmog window (that is what caused v2's taint errors).
-- The right side is a collapsible outfit preview (OutfitPreview.lua): the arrow in the title bar opens
-- it, the window grows to the right; while open, pointing at a row shows that outfit.
-- Nothing is built until the window first opens; it only listens to events while shown (plus the
-- combat start/end events, once built).

local _, ns = ...
local Compat = ns.Compat
local Preview = ns.OutfitPreview

local LIST_W = 290             -- the list column (= the whole window while the preview is closed)
local MIN_H, MAX_H, DEFAULT_H = 240, 900, 460
local ROW_H = 44
local ICON = 32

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
    GameTooltip:AddLine("|cffffd200Left-click|r  wear", 1, 1, 1)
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
    Preview.Hover(RowPreviewID(row))
end

local function Row_OnLeave()
    GameTooltip_Hide()
    Preview.CancelHover()
end

-- Shift-click links the outfit in chat. The rows' "shift-type1" is Blizzard's no-op value, so the
-- secure click does nothing then; PostClick (not OnClick) runs after it, as our own code.
local function Row_PostClick(row, button)
    if button ~= "LeftButton" or not IsShiftKeyDown() then return end
    local link, reason = Preview.GetLink(RowPreviewID(row))
    if link then
        ns.InsertChatLink(link)
    elseif reason == "transmog" then
        ns.Print("Close the transmog window to link outfits from here.")
    else
        ns.Print("Could not make a link for this outfit.")
    end
end

-- Rows are secure action buttons: the click runs Blizzard's SECURE_ACTIONS.outfit, never our code.
-- Never SetScript("OnClick") on them (that would replace the secure handler). Only touch their
-- attributes, size, anchors and visibility out of combat.
local function CreateRow(parent)
    local row = CreateFrame("Button", nil, parent, "SecureActionButtonTemplate")
    row:SetHeight(ROW_H)
    row:SetAttribute("useOnKeyDown", false)
    row:SetAttribute("shift-type1", ATTRIBUTE_NOOP or "") -- shift-click links instead of wearing
    row:RegisterForClicks("LeftButtonUp")
    row:RegisterForDrag("LeftButton")

    local hover = row:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(1, 1, 1, 0.06)

    row.Selected = row:CreateTexture(nil, "BACKGROUND")
    row.Selected:SetAllPoints()
    row.Selected:SetColorTexture(1, 0.82, 0, 0.10)
    row.Selected:Hide()

    -- The outfit shown in the preview: soft blue wash with an accent bar on the left.
    row.Previewed = row:CreateTexture(nil, "BACKGROUND", nil, 1)
    row.Previewed:SetAllPoints()
    row.Previewed:SetColorTexture(0.35, 0.7, 1, 0.08)
    row.Previewed:Hide()
    row.PreviewedBar = row:CreateTexture(nil, "ARTWORK")
    row.PreviewedBar:SetColorTexture(0.45, 0.75, 1, 0.95)
    row.PreviewedBar:SetWidth(2)
    row.PreviewedBar:SetPoint("TOPLEFT", 0, -3)
    row.PreviewedBar:SetPoint("BOTTOMLEFT", 0, 3)
    row.PreviewedBar:Hide()

    row.Icon = row:CreateTexture(nil, "ARTWORK")
    row.Icon:SetSize(ICON, ICON)
    row.Icon:SetPoint("LEFT", 8, 0)

    row.Border = row:CreateTexture(nil, "OVERLAY")
    row.Border:SetAtlas("transmog-outfit-spellframe", false)
    row.Border:SetSize(ICON + 10, ICON + 10)
    row.Border:SetPoint("CENTER", row.Icon)

    row.Active = row:CreateTexture(nil, "OVERLAY", nil, 1)
    row.Active:SetAtlas("transmog-outfit-spellframe-active", false)
    row.Active:SetSize(ICON + 12, ICON + 12)
    row.Active:SetPoint("CENTER", row.Icon)
    row.Active:Hide()

    row.Cooldown = CreateFrame("Cooldown", nil, row, "CooldownFrameTemplate")
    row.Cooldown:SetAllPoints(row.Icon)
    row.Cooldown:SetHideCountdownNumbers(true)
    if row.Cooldown.SetDrawBling then row.Cooldown:SetDrawBling(false) end

    -- Locked: Blizzard's own sparkle overlay where it exists, else a small lock icon.
    local ok, overlay = pcall(CreateFrame, "Frame", nil, row, "AutoCastOverlayTemplate")
    if ok and overlay and overlay.ShowAutoCastEnabled then
        overlay:SetSize(ICON + 4, ICON + 4)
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

    -- The icon is centered vertically, so its top is (ROW_H - ICON) / 2 below the row's top.
    local textTop = -((ROW_H - ICON) / 2 + 1)
    row.Name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.Name:SetPoint("TOPLEFT", row.Icon, "TOPRIGHT", 10, -1)
    row.Name:SetPoint("TOPRIGHT", row, "TOPRIGHT", -6, textTop)
    row.Name:SetJustifyH("LEFT")
    row.Name:SetWordWrap(false)

    row.Info = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.Info:SetPoint("TOPLEFT", row.Name, "BOTTOMLEFT", 0, -3)
    row.Info:SetPoint("TOPRIGHT", row.Name, "BOTTOMRIGHT", 0, -3)
    row.Info:SetJustifyH("LEFT")
    row.Info:SetWordWrap(false)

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
    row.Selected:SetShown(active)
    row.Name:SetFontObject(active and "GameFontHighlight" or "GameFontNormal")
    SetLocked(row, locked)
    row:SetEnabled(enabled)
    row.Icon:SetDesaturated(not enabled)
    row:SetAlpha(enabled and 1 or 0.55)
end

local function SetPreviewed(row, previewed)
    row.Previewed:SetShown(previewed)
    row.PreviewedBar:SetShown(previewed)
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

-- Textures only: safe in combat too.
local function UpdatePreviewMarks()
    if not equippedRow then return end
    local id = Preview.GetPreviewedID()
    SetPreviewed(equippedRow, id ~= nil and id == Preview.EQUIPPED)
    for _, row in ipairs(rows) do
        SetPreviewed(row, id ~= nil and id ~= Preview.EQUIPPED and row:IsShown() and row.outfitID == id)
    end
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
    equippedRow:SetAttribute("type1", not gearDisplayed and "outfit" or nil)
    SetState(equippedRow, gearDisplayed, OutfitInfo.IsEquippedGearOutfitLocked(),
        not restricted and not inEvent)

    local outfits = SortOutfits(OutfitInfo.GetOutfitsInfo() or {})
    local content = frame.Content
    wipe(order)
    for i, info in ipairs(outfits) do
        order[i] = info.outfitID
        local row = rows[i]
        if not row then
            row = CreateRow(content)
            row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
            row:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, -(i - 1) * ROW_H)
            row:SetAttribute("type1", "outfit")
            row:SetAttribute("action", "toggle") -- wearing it already: takes it off, like Blizzard's icons
            rows[i] = row
        end
        row.outfitID = info.outfitID
        row:SetAttribute("outfit-index", info.playerFacingOutfitIndex)
        row.Icon:SetTexture(info.icon)
        row.Name:SetText(info.name)
        row.Info:SetText(SituationText(info.situationCategories))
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
    content:SetHeight(math.max(1, #outfits * ROW_H))
    frame.Empty:SetShown(#outfits == 0)

    if restricted then
        frame.Status:SetText("|cffff6060Not available right now (encounter).|r")
    else
        frame.Status:SetText("Left-click wear · Drag to reorder")
    end
    UpdateCooldowns()
    UpdatePreviewMarks()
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
    local slot = ns.Clamp(math.floor((content:GetTop() - cy) / ROW_H + 0.5), 0, #order)
    local from = IndexOf(drag.outfitID)
    local line = frame.InsertLine
    if from and slot ~= from and slot ~= from - 1 then
        drag.slot = slot
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -slot * ROW_H + 1)
        line:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, -slot * ROW_H + 1)
        line:Show()
    else
        drag.slot = nil
        line:Hide()
    end
end

function StartReorder(row)
    GameTooltip_Hide()
    Preview.CancelHover()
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
    ghost:SetSize(LIST_W - 56, ROW_H)
    ghost:EnableMouse(false)
    ghost:Hide()
    local bg = ghost:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.75)
    ghost.Icon = ghost:CreateTexture(nil, "ARTWORK")
    ghost.Icon:SetSize(ICON, ICON)
    ghost.Icon:SetPoint("LEFT", 8, 0)
    local border = ghost:CreateTexture(nil, "OVERLAY")
    border:SetAtlas("transmog-outfit-spellframe", false)
    border:SetSize(ICON + 10, ICON + 10)
    border:SetPoint("CENTER", ghost.Icon)
    ghost.Name = ghost:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    ghost.Name:SetPoint("LEFT", ghost.Icon, "RIGHT", 10, 0)
    ghost.Name:SetPoint("RIGHT", -6, 0)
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
    SavePosition()
end

local ARROW_ATLAS = { [true] = "common-icon-backarrow", [false] = "common-icon-forwardarrow" }
local ARROW_FILE = {
    [true] = "Interface\\Buttons\\UI-SpellbookIcon-PrevPage-",
    [false] = "Interface\\Buttons\\UI-SpellbookIcon-NextPage-",
}

local function HasAtlas(atlas)
    return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) ~= nil
end

local function UpdatePreviewToggle()
    local toggle = frame.PreviewToggle
    if not toggle then return end
    local open = Preview.IsOpen()
    if HasAtlas(ARROW_ATLAS[open]) then
        toggle.Icon:SetAtlas(ARROW_ATLAS[open], false)
    else
        toggle.Icon:SetTexture(ARROW_FILE[open] .. "Up")
    end
end

local function SetPreviewOpen(open)
    if InCombatLockdown() then return end -- resizing moves the secure rows
    ns.db.outfitsWindow.preview = open and true or false
    Preview.SetShown(open)
    ApplyPreviewSize()
    UpdatePreviewToggle()
end

local function CreatePreviewToggle()
    local toggle = CreateFrame("Button", nil, frame)
    toggle:SetSize(22, 22)
    toggle:SetPoint("TOPRIGHT", -26, -1)
    toggle:SetFrameLevel(frame:GetFrameLevel() + 520) -- above the panel's title container
    toggle.Icon = toggle:CreateTexture(nil, "ARTWORK")
    toggle.Icon:SetSize(14, 14)
    toggle.Icon:SetPoint("CENTER")
    toggle.Icon:SetVertexColor(0.9, 0.9, 0.9)
    toggle:SetScript("OnClick", function() SetPreviewOpen(not Preview.IsOpen()) end)
    toggle:SetScript("OnEnter", function(self)
        self.Icon:SetVertexColor(1, 1, 1)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(Preview.IsOpen() and "Hide preview" or "Show preview")
        GameTooltip:AddLine("See your outfits on your character without wearing them: point at an outfit in the list.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    toggle:SetScript("OnLeave", function(self)
        self.Icon:SetVertexColor(0.9, 0.9, 0.9)
        GameTooltip_Hide()
    end)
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

    -- Darker list column, like the outfit list in Blizzard's transmog window.
    local listBg = frame:CreateTexture(nil, "BACKGROUND", nil, 2)
    listBg:SetPoint("TOPLEFT", frame.insetSide + 2, -CONTENT_TOP)
    listBg:SetPoint("BOTTOMRIGHT", frame, "BOTTOMLEFT", LIST_W, CONTENT_INSET)
    if HasAtlas("transmog-outfit-darkbg") then
        listBg:SetAtlas("transmog-outfit-darkbg", false)
        listBg:SetAlpha(0.6)
    else
        listBg:SetColorTexture(0, 0, 0, 0.25)
    end

    -- "Show equipped gear" sits above the list, like in Blizzard's window.
    equippedRow = CreateRow(frame)
    equippedRow.isEquipped = true
    equippedRow:SetAttribute("action", "clear")
    equippedRow:SetPoint("TOPLEFT", 12, -(CONTENT_TOP + 8))
    equippedRow:SetPoint("TOPRIGHT", frame, "TOPLEFT", LIST_W - 12, -(CONTENT_TOP + 8))
    equippedRow.Icon:SetTexture(C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(CLEAR_SPELL_ID) or 134400)
    equippedRow.Name:SetText(C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(CLEAR_SPELL_ID) or "Show equipped gear")
    equippedRow.Info:SetText("Your gear without an outfit")

    local divider = frame:CreateTexture(nil, "ARTWORK")
    if HasAtlas("transmog-outfit-dividerline") then
        divider:SetAtlas("transmog-outfit-dividerline", false)
        divider:SetHeight(2)
    else
        divider:SetColorTexture(1, 0.82, 0, 0.25)
        divider:SetHeight(1)
    end
    divider:SetPoint("TOPLEFT", equippedRow, "BOTTOMLEFT", 0, -4)
    divider:SetPoint("TOPRIGHT", equippedRow, "BOTTOMRIGHT", 0, -4)

    local scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    -- Anchor to the row, not the divider: the secure rows inside can't depend on a texture's position
    -- ("Cannot anchor protected frames to regions"). 4 gap + 1 divider + 6 gap.
    scroll:SetPoint("TOPLEFT", equippedRow, "BOTTOMLEFT", 0, -11)
    scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMLEFT", LIST_W - 32, 34)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(LIST_W - 56, 1)
    scroll:SetScrollChild(content)
    frame.Scroll, frame.Content = scroll, content
    CreateReorderWidgets(content)

    frame.Empty = frame:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    frame.Empty:SetPoint("TOPLEFT", scroll, "TOPLEFT", 4, -8)
    frame.Empty:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", -4, -8)
    frame.Empty:SetJustifyH("LEFT")
    frame.Empty:SetText("No saved outfits yet. Save outfits at a transmogrifier, then switch between them here.")
    frame.Empty:Hide()

    frame.Status = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    frame.Status:SetPoint("BOTTOMLEFT", 14, 14)
    frame.Status:SetPoint("BOTTOMRIGHT", frame, "BOTTOMLEFT", LIST_W - 26, 14)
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

    Preview.Attach(frame, UpdatePreviewMarks)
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
    if created and ns.db.outfitsWindow.preview and Preview.IsSupported() then SetPreviewOpen(true) end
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
