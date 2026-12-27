-- BetterTransmog: Collections window
-- Makes Blizzard's Collections window (CollectionsJournal) movable, and resizable on its Appearances tab.
--
--   * One position for all tabs. Only Appearances has a size of its own: the other tabs are laid out for
--     Blizzard's size, so they get that back when you switch.
--   * The top-left corner is the fixed point: it stays where it is on every tab, and it is what we remember. The
--     window grows and shrinks to the right and down, the same way the resize grip works.
--   * The grid that fills the bigger window is in CollectionsGrid.lua.
--
-- COMBAT: the window holds protected buttons (toys, heirlooms), so in combat addons may not move or resize it.
-- Everything here waits for combat to end; a drag is stopped when combat starts.
-- TAINT: as in Window.lua: hooksecurefunc / HookScript only, no fields or attributes on Blizzard frames, and
-- the window is never opened, closed or switched to another tab from here.

local _, ns = ...
local Compat = ns.Compat

local Collections = {}
ns.Collections = Collections

local LIST_MARGIN = 42      -- the Sets list ends this far above and below its tab, together (Blizzard's 499 of 541)
local SCREEN_MARGIN = 16

local journal, wardrobe     -- CollectionsJournal, WardrobeCollectionFrame (its Appearances tab)
local baseW, baseH          -- Blizzard's size
local sideTabs              -- tabs on the right side (WoW Forever)? Else at the bottom
local tabsW, tabsH = 0, 0   -- how far the tabs stick out on the right / at the bottom
local managed = false       -- our handles are on and the window is ours to place
local pinned                -- { left, top } in UIParent units, once the player moved it. nil: Blizzard's spot
local blizzard              -- { left, top }: where Blizzard places the window
local before = {}           -- state to restore when turned off
local moving, sizing = false, false
local dragHandle, grip, resetButton

local function IsEnabled()
    return ns.db.enhanceCollections and not Compat.IsGamepadUI()
end

-- Is Blizzard's Appearances tab in view? (Not when another addon shows its own frame there instead.)
local function OnAppearances()
    return wardrobe:IsShown()
end

-- Only there while there is something to reset.
local function UpdateResetButton()
    if resetButton then resetButton:SetShown(managed and next(ns.db.collectionsWindow) ~= nil) end
end

---------------------------------------------------------------------------
-- Size and position
---------------------------------------------------------------------------

local function MaxSize()
    local scale = journal:GetScale()
    return math.max(baseW, math.floor(UIParent:GetWidth() / scale - tabsW - SCREEN_MARGIN)),
        math.max(baseH, math.floor(UIParent:GetHeight() / scale - tabsH - SCREEN_MARGIN))
end

local function WantedSize()
    local saved = ns.db.collectionsWindow
    if not (managed and OnAppearances() and saved.width and saved.height) then return baseW, baseH end
    local maxW, maxH = MaxSize()
    return ns.Clamp(saved.width, baseW, maxW), ns.Clamp(saved.height, baseH, maxH)
end

-- Where the top-left corner is now, in UIParent units.
local function ReadSpot()
    local left, top = journal:GetLeft(), journal:GetTop()
    if not (left and top) then return nil end
    local scale = journal:GetScale()
    return { left = left * scale, top = top * scale }
end

-- (Blizzard's anchor is TOPLEFT to TOPLEFT.)
local function IsOurAnchor()
    local point, relativeTo, relativePoint = journal:GetPoint(1)
    return point == "TOPLEFT" and relativeTo == UIParent and relativePoint == "BOTTOMLEFT"
end

-- Puts the top-left corner at `spot`, moved over as far as needed to keep the window and its tabs on the screen.
-- `spot` itself stays as it is: a smaller tab goes back to it.
local function Place(spot)
    local scale = journal:GetScale()
    local width, height = journal:GetWidth() * scale, journal:GetHeight() * scale
    local left = math.max(0, math.min(spot.left, UIParent:GetWidth() - width - tabsW * scale))
    local top = math.min(UIParent:GetHeight(), math.max(spot.top, height + tabsH * scale))
    journal:ClearAllPoints()
    journal:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left / scale, top / scale)
end

-- Brings size and position to what they should be. Called for every change that may matter; it does nothing in
-- combat (PLAYER_REGEN_ENABLED calls it again).
local function Apply()
    if not managed or moving or sizing or not journal:IsShown() or InCombatLockdown() then return end
    if not IsOurAnchor() then blizzard = ReadSpot() or blizzard end
    local width, height = WantedSize()
    local oldW, oldH = journal:GetSize()
    if math.abs(width - oldW) > 0.5 or math.abs(height - oldH) > 0.5 then journal:SetSize(width, height) end
    -- At Blizzard's size and never moved: Blizzard's own anchor is right.
    local spot = pinned or blizzard
    if spot and (pinned or IsOurAnchor() or width ~= baseW or height ~= baseH) then Place(spot) end
    grip:SetShown(OnAppearances())
end

-- Blizzard places the next window beside this one as if it still had Blizzard's size and spot, and this one is on a
-- higher layer: without this, a bigger Collections window covers the dressing room, macros and so on.
-- Moves the windows Blizzard has placed to the nearest free side, if there is room on the screen.
local PANEL_SLOTS = { "left", "doublewide", "center", "right" }
local PANEL_GAP = 4

function Collections.MakeRoom()
    if not (managed and GetUIPanel and journal:IsShown() and IsOurAnchor()) or moving or sizing then return end
    local left, bottom, width, height = journal:GetRect()
    if not left then return end
    local scale = journal:GetScale()
    -- What is taken so far, in UIParent units. (Windows moved beside this one are added to it.)
    local x1, x2, y1, y2 = left * scale, (left + width + tabsW) * scale, (bottom - tabsH) * scale, (bottom + height) * scale
    for _, slot in ipairs(PANEL_SLOTS) do
        local panel = GetUIPanel(slot)
        if panel and panel ~= journal and panel:IsShown() and not (InCombatLockdown() and panel:IsProtected()) then
            local point, relativeTo, relativePoint, _, y = panel:GetPoint(1)
            local pLeft, pBottom, pWidth, pHeight = panel:GetRect()
            -- Only where Blizzard put it; not one the player or another addon has moved.
            if pLeft and point == "TOPLEFT" and relativePoint == "TOPLEFT" and relativeTo == UIParent then
                local s = panel:GetScale()
                local from, size = pLeft * s, pWidth * s
                if from < x2 - 1 and from + size > x1 + 1 and pBottom * s < y2 and (pBottom + pHeight) * s > y1 then
                    local onLeft, onRight = x1 - PANEL_GAP - size, x2 + PANEL_GAP
                    if onLeft < 0 then onLeft = nil end
                    if onRight + size > UIParent:GetWidth() then onRight = nil end
                    local to = onRight
                    if onLeft and (not onRight or from - onLeft < onRight - from) then to = onLeft end
                    if to then
                        panel:ClearAllPoints()
                        panel:SetPoint("TOPLEFT", UIParent, "TOPLEFT", to / s, y)
                        x1, x2 = math.min(x1, to), math.max(x2, to + size)
                    end
                end
            end
        end
    end
end

-- v3.5.0-beta1 saved the corner next to the tabs (x, y): top right with side tabs, else bottom left. Moves that to the
-- top-left corner the window has on Appearances.
local function ConvertOldPosition(saved)
    if saved.x and saved.y and not (saved.left and saved.top) then
        local scale = journal:GetScale()
        local maxW, maxH = MaxSize()
        if sideTabs then
            saved.left, saved.top = saved.x - ns.Clamp(saved.width or baseW, baseW, maxW) * scale, saved.y
        else
            saved.left, saved.top = saved.x, saved.y + ns.Clamp(saved.height or baseH, baseH, maxH) * scale
        end
    end
    saved.x, saved.y = nil, nil
end

local function LoadPosition()
    local saved = ns.db.collectionsWindow
    ConvertOldPosition(saved)
    pinned = ns.db.rememberPosition and saved.left and saved.top and { left = saved.left, top = saved.top } or nil
end

-- The player let go of the window: keep that spot.
local function SavePosition()
    pinned = ReadSpot()
    if not pinned then return end
    ns.db.collectionsWindow.left, ns.db.collectionsWindow.top = pinned.left, pinned.top
    Place(pinned)
    UpdateResetButton()
end

---------------------------------------------------------------------------
-- Handles
---------------------------------------------------------------------------

local function StopDragging()
    if not (moving or sizing) then return end
    local resized = sizing
    moving, sizing = false, false
    journal:StopMovingOrSizing()
    if journal:IsMovable() then journal:SetUserPlaced(false) end -- (see Window.lua)
    if resized then
        local width, height = journal:GetSize()
        ns.db.collectionsWindow.width, ns.db.collectionsWindow.height = math.floor(width + 0.5), math.floor(height + 0.5)
    end
    SavePosition()
    if resized then Collections.MakeRoom() end
end

local function CreateHandles()
    -- Title bar, right of the round portrait; the close button and what other addons put next to it stay free.
    dragHandle = CreateFrame("Frame", nil, journal)
    dragHandle:SetPoint("TOPLEFT", journal, "TOPLEFT", 60, 0)
    dragHandle:SetPoint("BOTTOMRIGHT", journal, "TOPRIGHT", -86, -21)
    dragHandle:SetFrameLevel(journal:GetFrameLevel() + 20)
    dragHandle:EnableMouse(true)
    dragHandle:RegisterForDrag("LeftButton")
    dragHandle:SetScript("OnDragStart", function()
        if InCombatLockdown() then
            ns.Print("The Collections window can't be moved in combat.")
            return
        end
        moving = true
        journal:StartMoving()
    end)
    dragHandle:SetScript("OnDragStop", StopDragging)

    grip = CreateFrame("Button", nil, journal)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -4, 4)
    grip:SetFrameLevel(journal:GetFrameLevel() + 100)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" then return end
        if InCombatLockdown() then
            ns.Print("The Collections window can't be resized in combat.")
            return
        end
        local maxW, maxH = MaxSize()
        Compat.SetResizeBounds(journal, baseW, baseH, maxW, maxH)
        sizing = true
        journal:StartSizing("BOTTOMRIGHT")
    end)
    grip:SetScript("OnMouseUp", StopDragging)

    resetButton = ns.CreateResetButton(journal, "Collections window", function()
        if InCombatLockdown() then
            ns.Print("The Collections window can't be moved in combat.")
            return
        end
        Collections.Reset()
    end)
    resetButton:SetPoint("TOPRIGHT", journal, "TOPRIGHT", -66, -2)
end

---------------------------------------------------------------------------
-- On / off
---------------------------------------------------------------------------

-- The Sets list has a fixed height; everything else on the tab follows the window by itself.
local function StretchSetsList()
    local sets = wardrobe.SetsCollectionFrame
    local list = sets and sets.ListContainer
    if managed and list then list:SetHeight(math.max(100, sets:GetHeight() - LIST_MARGIN)) end
end

local function TurnOn()
    if managed or InCombatLockdown() then return end
    if not dragHandle then CreateHandles() end
    managed = true
    before.movable, before.resizable, before.clamped = journal:IsMovable(), journal:IsResizable(), journal:IsClampedToScreen()
    before.insets = { journal:GetClampRectInsets() }
    journal:SetMovable(true)
    journal:SetResizable(true)
    journal:SetClampedToScreen(true)
    journal:SetClampRectInsets(0, tabsW, 0, -tabsH) -- the tabs stay on the screen too
    dragHandle:Show()
    LoadPosition()
end

local function TurnOff()
    if not managed or InCombatLockdown() then return end
    StopDragging()
    managed = false
    dragHandle:Hide()
    grip:Hide()
    journal:SetMovable(before.movable)
    journal:SetResizable(before.resizable)
    journal:SetClampedToScreen(before.clamped)
    journal:SetClampRectInsets(unpack(before.insets))
    journal:SetSize(baseW, baseH)
    if blizzard and IsOurAnchor() then Place(blizzard) end
    local list = wardrobe.SetsCollectionFrame and wardrobe.SetsCollectionFrame.ListContainer
    if list and before.listHeight then list:SetHeight(before.listHeight) end
end

-- Match the settings. In combat this has to wait (PLAYER_REGEN_ENABLED).
function Collections.Refresh()
    if not journal then return end
    if IsEnabled() then TurnOn() else TurnOff() end
    ns.CollectionsGrid.SetActive(IsEnabled())
    StretchSetsList()
    Apply()
    UpdateResetButton()
end

-- Forget the saved size and position (part of /btm reset).
function Collections.Reset()
    wipe(ns.db.collectionsWindow)
    pinned = nil
    Apply()
    UpdateResetButton()
end

local function OnHide()
    StopDragging()
    if not managed then return end
    -- The next visit starts at the remembered spot, or Blizzard's.
    LoadPosition()
    if not InCombatLockdown() then journal:SetSize(baseW, baseH) end
end

---------------------------------------------------------------------------
-- Setup
---------------------------------------------------------------------------

ns.OnAddOnLoaded(Compat.COLLECTIONS_ADDON, function()
    if not (CollectionsJournal and WardrobeCollectionFrame) then return end
    journal, wardrobe = CollectionsJournal, WardrobeCollectionFrame
    baseW, baseH = journal:GetSize()
    sideTabs = Compat.HasCollectionsSideTabs()
    local tabs = journal.TabContainer
    if sideTabs then tabsW = tabs and tabs:GetWidth() or 55 else tabsH = tabs and tabs:GetHeight() or 34 end

    journal:HookScript("OnShow", Collections.Refresh)
    journal:HookScript("OnHide", OnHide)
    -- Another tab of the window. (Hidden together with the window: OnHide above.)
    wardrobe:HookScript("OnShow", Apply)
    wardrobe:HookScript("OnHide", Apply)
    -- Blizzard's panel manager places the window again whenever panels open, close or move.
    local function OnPanelsUpdated()
        Apply()
        Collections.MakeRoom()
    end
    hooksecurefunc("ShowUIPanel", OnPanelsUpdated)
    hooksecurefunc("HideUIPanel", OnPanelsUpdated)
    hooksecurefunc("UpdateUIPanelPositions", OnPanelsUpdated)

    local sets = wardrobe.SetsCollectionFrame
    if sets and sets.ListContainer then
        before.listHeight = sets.ListContainer:GetHeight()
        sets:HookScript("OnSizeChanged", StretchSetsList)
    end

    ns.RegisterEvent("PLAYER_REGEN_DISABLED", StopDragging) -- (the last moment addons may still touch it)
    ns.RegisterEvent("PLAYER_REGEN_ENABLED", function()
        if journal:IsShown() then
            Collections.Refresh()
        elseif managed then
            journal:SetSize(baseW, baseH)
        end
    end)
    ns.RegisterEvent("UI_SCALE_CHANGED", Apply)
    ns.RegisterEvent("DISPLAY_SIZE_CHANGED", Apply)
    -- Once every file has set up its part. (The window may be open already.)
    C_Timer.After(0, Collections.Refresh)
end)
