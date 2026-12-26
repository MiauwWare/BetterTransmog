-- BetterTransmog: Window
-- Makes Blizzard's transmog window (TransmogFrame) movable and resizable while you are at a
-- transmogrifier, and remembers its size and position.
--
-- A "session" is one visit: it starts when the window opens at an NPC (with "Enhance the transmog
-- window" on) and ends when it closes. Outside a session the window is left exactly as Blizzard (or
-- Plumber's small outfit picker, which opens it without an NPC) has it.
--
-- TAINT RULES (see AGENTS.md > Taint):
--   * Never show, hide or ShowUIPanel the TransmogFrame from addon code.
--   * Only hooksecurefunc / HookScript. Never set attributes or fields on Blizzard frames; our state
--     lives in locals here. (Blizzard's panel manager re-anchors the window; we re-apply our position
--     after it instead of setting centerFrameSkipAnchoring.)

local _, ns = ...
local Compat = ns.Compat

local Window = {}
ns.Window = Window

local MIN_HEIGHT = 750
local DEFAULT_HEIGHT = 883 -- Blizzard's own height
-- TransmogFrame's UIPanelWindows entry adds this much when it checks whether the window fits on the
-- screen (and scales it down if not). Staying inside it means Blizzard never shrinks the window.
local FIT_EXTRA_W, FIT_EXTRA_H = 200, 140

local frame            -- TransmogFrame, once loaded
local active = false   -- a session is running: our layout, size and position are applied
local sizing = false   -- the resize grip is being dragged
local sessionPos       -- { left, top } in UIParent units while the window should stay put, else nil
local before = {}      -- the window's state before the session (restored when it ends)
local dragHandle, grip

function Window.IsActive() return active end
function Window.IsSizing() return sizing end

---------------------------------------------------------------------------
-- Size
---------------------------------------------------------------------------

local function FitExtras()
    local info = UIPanelWindows and UIPanelWindows.TransmogFrame
    return info and info.checkFitExtraWidth or FIT_EXTRA_W, info and info.checkFitExtraHeight or FIT_EXTRA_H
end

local function Bounds()
    local extraW, extraH = FitExtras()
    local minW, minH = ns.Layout.MinWidth(), MIN_HEIGHT
    local maxW = math.floor(UIParent:GetWidth() - extraW)
    local maxH = math.floor(UIParent:GetHeight() - extraH)
    return minW, minH, math.max(minW, maxW), math.max(minH, maxH)
end

-- Re-reads the limits (outfit list shown, preview width, Situations tab, screen size) and keeps the
-- window inside them.
function Window.UpdateBounds()
    if not active then return end
    local minW, minH, maxW, maxH = Bounds()
    Compat.SetResizeBounds(frame, minW, minH, maxW, maxH)
    local w, h = frame:GetSize()
    local newW, newH = ns.Clamp(w, minW, maxW), ns.Clamp(h, minH, maxH)
    if newW ~= w or newH ~= h then frame:SetSize(newW, newH) end
end

local function ApplySize()
    local saved = ns.db.window
    local minW, minH, maxW, maxH = Bounds()
    Compat.SetResizeBounds(frame, minW, minH, maxW, maxH)
    local w = saved.width or ns.Layout.DefaultWidth()
    local h = saved.height or DEFAULT_HEIGHT
    frame:SetSize(ns.Clamp(w, minW, maxW), ns.Clamp(h, minH, maxH))
end

---------------------------------------------------------------------------
-- Position
---------------------------------------------------------------------------

local function ApplyPosition()
    if not (active and sessionPos) then return end
    local scale = frame:GetScale()
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", sessionPos.left / scale, sessionPos.top / scale)
end

-- Pins the window where it is now (TOPLEFT anchor) and remembers that spot.
local function PinPosition()
    local left, top = frame:GetLeft(), frame:GetTop()
    if not (left and top) then return end
    local scale = frame:GetScale()
    sessionPos = sessionPos or {}
    sessionPos.left, sessionPos.top = left * scale, top * scale
    local saved = ns.db.window
    saved.left, saved.top = sessionPos.left, sessionPos.top
    ApplyPosition()
end

-- Blizzard's panel manager anchors the window again whenever panels open, close or move. Put it
-- back where the player had it (only while it is pinned this session).
local function OnPanelsUpdated()
    if active and sessionPos and frame:IsShown() then ApplyPosition() end
end

local function OnShowUIPanel(panel)
    if panel ~= frame or not active then return end
    -- Another addon may have resized the window in its own OnShow hook after ours ran.
    local minW, minH, maxW, maxH = Bounds()
    local w, h = frame:GetSize()
    if w < minW or w > maxW or h < minH or h > maxH then ApplySize() end
    OnPanelsUpdated()
end

---------------------------------------------------------------------------
-- Move / resize handles
---------------------------------------------------------------------------

local function StopMoving()
    frame:StopMovingOrSizing()
    -- StartMoving marks the window "user placed"; the client would then restore it from its layout
    -- cache. We keep the position ourselves.
    if frame:IsMovable() then frame:SetUserPlaced(false) end
end

local function OnDragStop()
    if not active then return end
    StopMoving()
    PinPosition()
end

local function StopSizing()
    if not sizing then return end
    sizing = false
    StopMoving()
    if active then
        PinPosition()
        local w, h = frame:GetSize()
        ns.db.window.width, ns.db.window.height = math.floor(w + 0.5), math.floor(h + 0.5)
        ns.Layout.ScheduleReflow()
    end
end

local function CreateHandles()
    -- Title bar: drag to move. Leaves room for our settings cog (left) and for the close button plus
    -- other addons' buttons next to it (right), so it never covers them.
    dragHandle = CreateFrame("Frame", nil, frame)
    dragHandle:SetPoint("TOPLEFT", frame, "TOPLEFT", 84, 0)
    dragHandle:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", -64, -21)
    dragHandle:EnableMouse(true)
    dragHandle:RegisterForDrag("LeftButton")
    dragHandle:SetScript("OnDragStart", function()
        if active then frame:StartMoving() end
    end)
    dragHandle:SetScript("OnDragStop", OnDragStop)
    dragHandle:Hide()

    -- Bottom-right corner: drag to resize.
    grip = CreateFrame("Button", nil, frame)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -4, 4)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" or not active then return end
        PinPosition() -- grow from the top-left corner, whatever Blizzard anchored it to
        sizing = true
        frame:StartSizing("BOTTOMRIGHT")
    end)
    grip:SetScript("OnMouseUp", StopSizing)
    grip:SetScript("OnHide", StopSizing)
    grip:Hide()
end

---------------------------------------------------------------------------
-- Session
---------------------------------------------------------------------------

local function BeginSession()
    if active or not ns.db.enhanceWindow or not frame:IsShown() or not Compat.IsAtTransmogNPC() then return end
    active = true

    before.width, before.height = frame:GetSize()
    before.movable, before.resizable, before.clamped = frame:IsMovable(), frame:IsResizable(), frame:IsClampedToScreen()
    frame:SetMovable(true)
    frame:SetResizable(true)
    frame:SetClampedToScreen(true)

    ns.Layout.Apply(frame)
    ApplySize()

    local saved = ns.db.window
    if ns.db.rememberPosition and saved.left and saved.top then
        sessionPos = sessionPos or {}
        sessionPos.left, sessionPos.top = saved.left, saved.top
        ApplyPosition()
    else
        sessionPos = nil
    end

    grip:SetFrameLevel(frame:GetFrameLevel() + 100) -- above the wardrobe's own frames
    dragHandle:Show()
    grip:Show()
end

local function EndSession()
    if not active then return end
    StopSizing()
    StopMoving()
    active = false
    sessionPos = nil
    dragHandle:Hide()
    grip:Hide()

    ns.Layout.Revert(frame)
    frame:SetSize(before.width, before.height)
    frame:SetMovable(before.movable)
    frame:SetResizable(before.resizable)
    frame:SetClampedToScreen(before.clamped)
end

-- Settings changed: start or end the session to match.
function Window.Refresh()
    if not frame then return end
    if ns.db.enhanceWindow then BeginSession() else EndSession() end
end

-- A small "put it back" button for a title bar (Collections window, dressing room). what: the window's name.
function ns.CreateResetButton(parent, what, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(18, 18)
    -- Blizzard draws the window's border (frame level 500) and title bar (510) far above the window itself.
    button:SetFrameLevel((parent.TitleContainer or parent):GetFrameLevel() + 10)
    button:SetNormalTexture("Interface\\Buttons\\UI-RefreshButton")
    button:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    button:SetScript("OnClick", function()
        GameTooltip_Hide()
        onClick()
    end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Reset size and position")
        GameTooltip:AddLine("Puts the " .. what .. " back to its normal size and place.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)
    return button
end

-- Forget the saved size and position; an open window goes back to the default size, centered.
function Window.Reset()
    wipe(ns.db.window)
    if active then
        sessionPos = nil
        ApplySize()
        frame:ClearAllPoints()
        frame:SetPoint("CENTER", UIParent, "CENTER")
    end
    ns.Collections.Reset()
    ns.DressingRoom.Reset()
    ns.Print("Size and position of the transmog window, Collections window and dressing room reset.")
end
ns.ResetWindow = Window.Reset

---------------------------------------------------------------------------
-- Setup
---------------------------------------------------------------------------

ns.OnTransmogLoaded(function(transmogFrame)
    frame = transmogFrame
    CreateHandles()
    frame:HookScript("OnShow", BeginSession)
    frame:HookScript("OnHide", EndSession)
    hooksecurefunc("ShowUIPanel", OnShowUIPanel)
    hooksecurefunc("HideUIPanel", OnPanelsUpdated)
    hooksecurefunc("UpdateUIPanelPositions", OnPanelsUpdated)
    -- Already open (another addon loaded the window early): start once every file has set up its part.
    C_Timer.After(0, function() if frame:IsShown() then BeginSession() end end)
end)

-- The window can open a moment before the NPC interaction counts as started.
ns.RegisterEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(_, interactionType)
    if frame and interactionType == Enum.PlayerInteractionType.Transmogrifier then BeginSession() end
end)

local function OnScreenChanged()
    if active then Window.UpdateBounds() end
end
ns.RegisterEvent("UI_SCALE_CHANGED", OnScreenChanged)
ns.RegisterEvent("DISPLAY_SIZE_CHANGED", OnScreenChanged)
