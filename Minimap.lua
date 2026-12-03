-- BetterTransmog: Minimap button and Addon Compartment entry
-- Left-click: Outfits window. Right-click: settings. Shift-click: what's new. Drag: move around the minimap.
-- No libraries; same look and placement maths as the common minimap button library (so a v2 position
-- carries over). OnUpdate exists only while dragging.

local _, ns = ...

local ICON = "Interface\\AddOns\\BetterTransmog\\media\\logo"
local RADIUS_PAD = 5

local rad, deg, cos, sin, sqrt, max, min = math.rad, math.deg, math.cos, math.sin, math.sqrt, math.max, math.min
local atan2 = math.atan2 or atan2

-- Per quadrant: true = round edge there, false = square corner.
local SHAPES = {
    ROUND = { true, true, true, true },
    SQUARE = { false, false, false, false },
    ["CORNER-TOPLEFT"] = { false, false, false, true },
    ["CORNER-TOPRIGHT"] = { false, false, true, false },
    ["CORNER-BOTTOMLEFT"] = { false, true, false, false },
    ["CORNER-BOTTOMRIGHT"] = { true, false, false, false },
    ["SIDE-LEFT"] = { false, true, false, true },
    ["SIDE-RIGHT"] = { true, false, true, false },
    ["SIDE-TOP"] = { false, false, true, true },
    ["SIDE-BOTTOM"] = { true, true, false, false },
    ["TRICORNER-TOPLEFT"] = { false, true, true, true },
    ["TRICORNER-TOPRIGHT"] = { true, false, true, true },
    ["TRICORNER-BOTTOMLEFT"] = { true, true, false, true },
    ["TRICORNER-BOTTOMRIGHT"] = { true, true, true, false },
}

local button

---------------------------------------------------------------------------
-- Shared click / tooltip (minimap button and compartment)
---------------------------------------------------------------------------

local function HandleClick(mouseButton)
    GameTooltip:Hide()
    if mouseButton == "RightButton" then
        if ns.OpenSettings then ns.OpenSettings() end
    elseif IsShiftKeyDown() then
        if ns.ToggleChangelog then ns.ToggleChangelog() end
    elseif ns.ToggleOutfits then
        ns.ToggleOutfits()
    end
end

local function FillTooltip(tooltip)
    tooltip:AddLine("BetterTransmog")
    tooltip:AddLine("|cffffd200Left-click|r  outfits", 1, 1, 1)
    tooltip:AddLine("|cffffd200Right-click|r  settings", 1, 1, 1)
    tooltip:AddLine("|cffffd200Shift-click|r  what's new", 1, 1, 1)
end

---------------------------------------------------------------------------
-- Minimap button
---------------------------------------------------------------------------

local function UpdatePosition()
    local angle = rad(ns.db.minimapAngle or 225)
    local x, y, q = cos(angle), sin(angle), 1
    if x < 0 then q = q + 1 end
    if y > 0 then q = q + 2 end
    local shape = SHAPES[GetMinimapShape and GetMinimapShape() or "ROUND"] or SHAPES.ROUND
    local w = Minimap:GetWidth() / 2 + RADIUS_PAD
    local h = Minimap:GetHeight() / 2 + RADIUS_PAD
    if shape[q] then
        x, y = x * w, y * h
    else
        x = max(-w, min(x * (sqrt(2 * w * w) - 10), w))
        y = max(-h, min(y * (sqrt(2 * h * h) - 10), h))
    end
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

local function OnDragUpdate()
    local mx, my = Minimap:GetCenter()
    local scale = Minimap:GetEffectiveScale()
    local px, py = GetCursorPosition()
    ns.db.minimapAngle = deg(atan2(py / scale - my, px / scale - mx)) % 360
    UpdatePosition()
end

local function OnEnter(self)
    if self.dragging then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    FillTooltip(GameTooltip)
    GameTooltip:AddLine("|cffffd200Drag|r  move button", 1, 1, 1)
    GameTooltip:Show()
end

local function Create()
    button = CreateFrame("Button", "BetterTransmogMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local bg = button:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetSize(20, 20)
    bg:SetPoint("TOPLEFT", 7, -5)

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(ICON)
    icon:SetSize(17, 17)
    icon:SetPoint("TOPLEFT", 7, -6)
    icon:SetTexCoord(0.06, 0.94, 0.06, 0.94)
    button.icon = icon

    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")

    button:SetScript("OnClick", function(_, mouseButton) HandleClick(mouseButton) end)
    button:SetScript("OnMouseDown", function() icon:SetPoint("TOPLEFT", 8, -7) end)
    button:SetScript("OnMouseUp", function() icon:SetPoint("TOPLEFT", 7, -6) end)
    button:SetScript("OnEnter", OnEnter)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    button:SetScript("OnDragStart", function(self)
        self.dragging = true
        self:LockHighlight()
        GameTooltip:Hide()
        self:SetScript("OnUpdate", OnDragUpdate)
    end)
    button:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
        self.dragging = false
        self:UnlockHighlight()
        icon:SetPoint("TOPLEFT", 7, -6)
    end)

    UpdatePosition()
end

-- Shows/hides the button per the "showMinimap" setting (created the first time it is needed).
function ns.UpdateMinimapButton()
    if not ns.db then return end
    if ns.db.showMinimap then
        if not button then Create() end
        button:Show()
    elseif button then
        button:Hide()
    end
end

ns.RegisterEvent("PLAYER_LOGIN", ns.UpdateMinimapButton)

---------------------------------------------------------------------------
-- Addon Compartment (the addons button by the minimap). Named in the TOC; always there, even with
-- the minimap button hidden.
---------------------------------------------------------------------------

function BetterTransmog_OnAddonCompartmentClick(_, mouseButton)
    if not ns.db then return end
    HandleClick(mouseButton)
end

function BetterTransmog_OnAddonCompartmentEnter(_, menuButton)
    GameTooltip:SetOwner(menuButton, "ANCHOR_LEFT")
    FillTooltip(GameTooltip)
    GameTooltip:Show()
end

function BetterTransmog_OnAddonCompartmentLeave()
    GameTooltip:Hide()
end
