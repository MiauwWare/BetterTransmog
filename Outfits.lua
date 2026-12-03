-- BetterTransmog: Outfits window
-- A small window, usable anywhere, to switch between your saved transmog outfits (no transmogrifier
-- needed): left-click = wear (again = take it off), drag = put it on an action bar.
--
-- Changing the displayed outfit is protected (ChangeDisplayedOutfit / ChangeToOutfit cast the outfit
-- spell), so each row is a SecureActionButton using Blizzard's own "outfit" action (the one /outfit
-- uses). That action has no lock toggle, so locking stays in Blizzard's transmog window / spellbook.
-- Secure buttons make the window protected in combat: it closes when combat starts (the last moment it
-- still can) and reopens after. It is also disabled while an encounter restriction is active.
-- It never opens Blizzard's transmog window (that is what caused v2's taint errors).
-- Nothing is built until the window first opens; it only listens to events while shown (plus the
-- combat start/end events, once built).

local _, ns = ...
local Compat = ns.Compat

local WIDTH = 290
local MIN_H, MAX_H, DEFAULT_H = 240, 900, 460
local ROW_H = 44
local ICON = 32

local CLEAR_SPELL_ID = (Constants and Constants.TransmogOutfitDataConsts
    and Constants.TransmogOutfitDataConsts.CLEAR_TRANSMOG_OUTFIT_MANUAL_SPELL_ID) or 1247917

local frame
local rows = {}
local equippedRow
local reopenAfterCombat = false

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------

local function Row_OnDragStart(row)
    if InCombatLockdown() then return end
    if row.isEquipped then
        C_TransmogOutfitInfo.PickupOutfit(0) -- 0 = the "show equipped gear" entry
    elseif row.outfitID then
        C_TransmogOutfitInfo.PickupOutfit(row.outfitID)
    end
end

local function Row_OnEnter(row)
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    if row.isEquipped then
        GameTooltip:SetSpellByID(CLEAR_SPELL_ID)
    elseif row.outfitID and Compat.hasOutfitTooltip then
        GameTooltip:SetOutfit(row.outfitID)
    else
        GameTooltip:SetText(row.Name:GetText() or "")
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("|cffffd200Left-click|r  wear", 1, 1, 1)
    GameTooltip:AddLine("|cffffd200Drag|r  put on an action bar", 1, 1, 1)
    GameTooltip:Show()
end

-- Rows are secure action buttons: the click runs Blizzard's SECURE_ACTIONS.outfit, never our code.
-- Never SetScript("OnClick") on them (that would replace the secure handler). Only touch their
-- attributes, size, anchors and visibility out of combat.
local function CreateRow(parent)
    local row = CreateFrame("Button", nil, parent, "SecureActionButtonTemplate")
    row:SetHeight(ROW_H)
    row:SetAttribute("useOnKeyDown", false)
    row:RegisterForClicks("LeftButtonUp")
    row:RegisterForDrag("LeftButton")

    local hover = row:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(1, 1, 1, 0.06)

    row.Selected = row:CreateTexture(nil, "BACKGROUND")
    row.Selected:SetAllPoints()
    row.Selected:SetColorTexture(1, 0.82, 0, 0.10)
    row.Selected:Hide()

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
    row:SetScript("OnEnter", Row_OnEnter)
    row:SetScript("OnLeave", GameTooltip_Hide)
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

---------------------------------------------------------------------------
-- Refresh
---------------------------------------------------------------------------

local function SituationText(categories)
    if type(categories) ~= "table" or #categories == 0 then return "" end
    return table.concat(categories, TRANSMOG_SITUATION_CATEGORY_LIST_SEPARATOR or ", ")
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

    local outfits = OutfitInfo.GetOutfitsInfo() or {}
    local content = frame.Content
    for i, info in ipairs(outfits) do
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
        frame.Status:SetText("Left-click wear · Drag to action bar")
    end
    UpdateCooldowns()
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
    frame:SetSize(WIDTH, ns.Clamp(saved.height or DEFAULT_H, MIN_H, MAX_H))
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
    frame = CreateFrame("Frame", "BetterTransmogOutfitsFrame", UIParent, "BasicFrameTemplateWithInset")
    frame:Hide()
    frame:SetFrameStrata("MEDIUM")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:SetResizable(true)
    Compat.SetResizeBounds(frame, WIDTH, MIN_H, WIDTH, MAX_H)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(f)
        f:StopMovingOrSizing()
        SavePosition()
    end)
    if not frame.TitleText then
        frame.TitleText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        frame.TitleText:SetPoint("TOP", 0, -5)
    end
    frame.TitleText:SetText("Outfits")

    -- "Show equipped gear" sits above the list, like in Blizzard's window.
    equippedRow = CreateRow(frame)
    equippedRow.isEquipped = true
    equippedRow:SetAttribute("action", "clear")
    equippedRow:SetPoint("TOPLEFT", 12, -30)
    equippedRow:SetPoint("TOPRIGHT", -12, -30)
    equippedRow.Icon:SetTexture(C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(CLEAR_SPELL_ID) or 134400)
    equippedRow.Name:SetText(C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(CLEAR_SPELL_ID) or "Show equipped gear")
    equippedRow.Info:SetText("Your gear without an outfit")

    local divider = frame:CreateTexture(nil, "ARTWORK")
    divider:SetColorTexture(1, 0.82, 0, 0.25)
    divider:SetHeight(1)
    divider:SetPoint("TOPLEFT", equippedRow, "BOTTOMLEFT", 0, -4)
    divider:SetPoint("TOPRIGHT", equippedRow, "BOTTOMRIGHT", 0, -4)

    local scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    -- Anchor to the row, not the divider: the secure rows inside can't depend on a texture's position
    -- ("Cannot anchor protected frames to regions"). 4 gap + 1 divider + 6 gap.
    scroll:SetPoint("TOPLEFT", equippedRow, "BOTTOMLEFT", 0, -11)
    scroll:SetPoint("BOTTOMRIGHT", -32, 34)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(WIDTH - 56, 1)
    scroll:SetScrollChild(content)
    frame.Content = content

    frame.Empty = frame:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    frame.Empty:SetPoint("TOPLEFT", scroll, "TOPLEFT", 4, -8)
    frame.Empty:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", -4, -8)
    frame.Empty:SetJustifyH("LEFT")
    frame.Empty:SetText("No saved outfits yet. Save outfits at a transmogrifier, then switch between them here.")
    frame.Empty:Hide()

    frame.Status = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    frame.Status:SetPoint("BOTTOMLEFT", 14, 14)
    frame.Status:SetPoint("BOTTOMRIGHT", -26, 14)
    frame.Status:SetJustifyH("LEFT")
    frame.Status:SetWordWrap(false)

    -- Vertical resize grip
    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -5, 5)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function() frame:StartSizing("BOTTOM") end)
    grip:SetScript("OnMouseUp", function()
        frame:StopMovingOrSizing()
        SavePosition()
    end)

    frame:SetScript("OnEvent", OnEvent)
    frame:SetScript("OnShow", function(f)
        for _, event in ipairs(EVENTS) do f:RegisterEvent(event) end
        if Compat.hasRestrictionEvent then f:RegisterEvent("ADDON_RESTRICTION_STATE_CHANGED") end
        Refresh()
    end)
    frame:SetScript("OnHide", function(f) f:UnregisterAllEvents() end)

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
    if not frame then CreateWindow() end
    frame:Show()
    frame:Raise()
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
