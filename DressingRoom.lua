-- BetterTransmog: dressing room
-- Makes Blizzard's dressing room (DressUpFrame) movable and resizable, and remembers both. It has a normal and a
-- minimized form (the button next to its close button); each keeps its own size.
--
-- Without a saved size or position Blizzard's are left alone. While the window is closed it has Blizzard's size:
-- Blizzard minimizes it by itself when its width would not fit next to other windows.
--
-- BetterWardrobe sets the window's size again after every item you try on, so a changed size is checked (one
-- frame later, once).
-- TAINT: as in Window.lua: hooksecurefunc / HookScript only, no fields or scripts set on Blizzard's frame, and
-- it is never opened, closed or minimized from here.

local _, ns = ...
local Compat = ns.Compat

local DressingRoom = {}
ns.DressingRoom = DressingRoom

-- Blizzard's sizes (DressUpModelFrameMixin:ConfigureSize). The small one is also the smallest you can make it.
local SIZES = { full = { width = 450, height = 545 }, small = { width = 334, height = 423 } }
local SCREEN_MARGIN = 16

local frame, scene, toggle  -- DressUpFrame, its ModelScene, its MaximizeMinimizeFrame
local managed = false       -- our handles are on
local moving, sizing = false, false
local pinned                -- { left, top } in UIParent units once the player moved it. nil: Blizzard's spot
local blizzardPoint         -- Blizzard's anchor
local before = {}           -- state to restore when turned off
local dragHandle, grip, resetButton

-- (Not a protected window today; if an addon or a patch makes it one, it can't be moved in combat.)
local function IsLocked() return InCombatLockdown() and frame:IsProtected() end

local function Form() return toggle:IsMinimized() and "small" or "full" end

---------------------------------------------------------------------------
-- Background
---------------------------------------------------------------------------
-- Blizzard stretches the picture over the model's area. Keep its shape and crop instead: left and right evenly, and
-- from the top only (the floor is at the bottom).

local SCENE_W, SCENE_H = 434, 454   -- the area at Blizzard's normal size
-- WoW Forever: four textures, split here. Only this part of the bottom two is used.
local SPLIT_U, SPLIT_V, BOTTOM_V = 349 / SCENE_W, 364 / SCENE_H, 0.588

local function FitAtlas(texture, u0, u1, v0)
    local atlas = texture.GetAtlas and texture:GetAtlas()
    local info = atlas and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas)
    if not (info and info.leftTexCoord) then return end
    local left, width = info.leftTexCoord, info.rightTexCoord - info.leftTexCoord
    local top, height = info.topTexCoord, info.bottomTexCoord - info.topTexCoord
    texture:SetTexCoord(left + width * u0, left + width * u1, top + height * v0, top + height)
end

local function FitBackground()
    if not managed then return end
    local width, height = scene:GetSize()
    if width <= 0 or height <= 0 then return end
    local ratio = (width / height) / (SCENE_W / SCENE_H)
    local u0, u1 = 0.5 - math.min(1, ratio) / 2, 0.5 + math.min(1, ratio) / 2
    local v0 = 1 - math.min(1, 1 / ratio)

    if frame.ModelBackground then FitAtlas(frame.ModelBackground, u0, u1, v0) end

    local topLeft, topRight, bottomLeft, bottomRight = scene.BGTopLeft, scene.BGTopRight, scene.BGBottomLeft, scene.BGBottomRight
    if not (topLeft and topRight and bottomLeft and bottomRight) then return end
    v0 = math.min(v0, SPLIT_V - 0.01)
    local rightShare = math.max(0, u1 - SPLIT_U) / (u1 - u0)
    local rightWidth = math.max(0.001, width * rightShare)
    local leftEnd, rightEnd = math.min(u1, SPLIT_U) / SPLIT_U, math.max(0.001, (u1 - SPLIT_U) / (1 - SPLIT_U))
    local bottomHeight = height * (1 - SPLIT_V) / (1 - v0)
    bottomRight:SetSize(rightWidth, bottomHeight)
    bottomLeft:SetHeight(bottomHeight)
    bottomLeft:SetPoint("BOTTOMRIGHT", scene, "BOTTOMRIGHT", -rightWidth, 0)
    topLeft:SetTexCoord(u0 / SPLIT_U, leftEnd, v0 / SPLIT_V, 1)
    topRight:SetTexCoord(0, rightEnd, v0 / SPLIT_V, 1)
    bottomLeft:SetTexCoord(u0 / SPLIT_U, leftEnd, 0, BOTTOM_V)
    bottomRight:SetTexCoord(0, rightEnd, 0, BOTTOM_V)
end

-- Blizzard's camera, before Layout.FitCamera changes it for the window's shape.
local baseFov

local function FitScene()
    FitBackground()
    if managed and baseFov then ns.Layout.FitCamera(scene, baseFov, SCENE_W / SCENE_H) end
end

---------------------------------------------------------------------------
-- Size and position
---------------------------------------------------------------------------

local function MaxSize()
    local scale = frame:GetScale()
    return math.max(SIZES.full.width, math.floor(UIParent:GetWidth() / scale - SCREEN_MARGIN)),
        math.max(SIZES.full.height, math.floor(UIParent:GetHeight() / scale - SCREEN_MARGIN))
end

local function SetSize(size)
    local maxW, maxH = MaxSize()
    local width = ns.Clamp(size.width, SIZES.small.width, maxW)
    local height = ns.Clamp(size.height, SIZES.small.height, maxH)
    local oldW, oldH = frame:GetSize()
    if math.abs(width - oldW) > 0.5 or math.abs(height - oldH) > 0.5 then frame:SetSize(width, height) end
end

local function UpdateResetButton()
    if resetButton then resetButton:SetShown(managed and next(ns.db.dressingRoom) ~= nil) end
end

-- Remembers where Blizzard has put the window (as long as it isn't where we put it).
local function NoteBlizzardPoint()
    local point, relativeTo, relativePoint, x, y = frame:GetPoint(1)
    if point and not (point == "TOPLEFT" and relativePoint == "BOTTOMLEFT") then
        blizzardPoint = { point, relativeTo, relativePoint, x, y }
    end
end

-- The Collections window is on a higher layer than other windows. Join it there while it is open, so whichever of the
-- two you open or click last is on top.
local function UpdateLayer()
    local layer = CollectionsJournal and CollectionsJournal:IsShown() and "HIGH" or before.layer
    if frame:GetFrameStrata() == layer then return end
    frame:SetFrameStrata(layer)
    frame:Raise()
end

local function Place()
    if not pinned then return end
    local scale = frame:GetScale()
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", pinned.left / scale, pinned.top / scale)
end

-- Brings size and position to what the player chose. Called whenever Blizzard or an addon may have changed them.
local function Apply()
    if not managed or moving or sizing or not frame:IsShown() or IsLocked() then return end
    local size = ns.db.dressingRoom[Form()]
    if size then SetSize(size) end
    UpdateLayer()
    NoteBlizzardPoint()
    Place()
    if not pinned then ns.Collections.MakeRoom() end
    FitScene()
end

-- Blizzard's panel manager has placed the window again. Position only: this also runs in the middle of a switch
-- between the two forms, when toggle:IsMinimized() still gives the old one.
local function OnPanelsUpdated()
    if not managed or moving or sizing or not frame:IsShown() or IsLocked() then return end
    UpdateLayer()
    NoteBlizzardPoint()
    Place()
end

local queued = false
local function QueueApply()
    if queued or not managed or moving or sizing then return end
    queued = true
    C_Timer.After(0, function()
        queued = false
        Apply()
    end)
end

local function LoadPosition()
    local saved = ns.db.dressingRoom
    pinned = ns.db.rememberPosition and saved.left and saved.top and { left = saved.left, top = saved.top } or nil
end

local function StopDragging()
    if not (moving or sizing) then return end
    local resized = sizing
    moving, sizing = false, false
    frame:StopMovingOrSizing()
    if frame:IsMovable() then frame:SetUserPlaced(false) end -- (see Window.lua)
    local saved = ns.db.dressingRoom
    if resized then
        local width, height = frame:GetSize()
        saved[Form()] = { width = math.floor(width + 0.5), height = math.floor(height + 0.5) }
    end
    local left, top = frame:GetLeft(), frame:GetTop()
    if left and top then
        local scale = frame:GetScale()
        pinned = { left = left * scale, top = top * scale }
        saved.left, saved.top = pinned.left, pinned.top
        Place()
    end
    UpdateResetButton()
end

---------------------------------------------------------------------------
-- Handles
---------------------------------------------------------------------------

-- Returns false (and says so) when the window can't be changed now.
local function CanChange()
    if not IsLocked() then return true end
    ns.Print("The dressing room can't be moved in combat.")
    return false
end

local function CreateHandles()
    -- Title bar, between the portrait and the buttons on the right.
    dragHandle = CreateFrame("Frame", nil, frame)
    dragHandle:SetPoint("TOPLEFT", frame, "TOPLEFT", 60, 0)
    dragHandle:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", -76, -21)
    dragHandle:SetFrameLevel(frame:GetFrameLevel() + 20)
    dragHandle:EnableMouse(true)
    dragHandle:RegisterForDrag("LeftButton")
    dragHandle:SetScript("OnDragStart", function()
        if not CanChange() then return end
        NoteBlizzardPoint()
        moving = true
        frame:StartMoving()
    end)
    dragHandle:SetScript("OnDragStop", StopDragging)

    grip = CreateFrame("Button", nil, frame)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -3, 4)
    grip:SetFrameLevel(frame:GetFrameLevel() + 100)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" or not CanChange() then return end
        NoteBlizzardPoint()
        local maxW, maxH = MaxSize()
        Compat.SetResizeBounds(frame, SIZES.small.width, SIZES.small.height, maxW, maxH)
        sizing = true
        frame:StartSizing("BOTTOMRIGHT")
    end)
    grip:SetScript("OnMouseUp", StopDragging)

    resetButton = ns.CreateResetButton(frame, "dressing room", function()
        if CanChange() then DressingRoom.Reset() end
    end)
    resetButton:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -54, -2)
end

-- The Close button fills the corner: make it a little narrower, so the grip fits next to it.
local function MakeRoomForGrip(on)
    local close = DressUpFrameCancelButton
    if not close then return end
    close:SetWidth(on and 67 or 80)
    close:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", on and -20 or -7, 4)
end

---------------------------------------------------------------------------
-- On / off
---------------------------------------------------------------------------

local function BlizzardSpot()
    if not (blizzardPoint and pinned) then return end
    frame:ClearAllPoints()
    frame:SetPoint(unpack(blizzardPoint, 1, 5))
end

local function TurnOn()
    if managed or IsLocked() then return end
    if not dragHandle then CreateHandles() end
    managed = true
    before.layer = frame:GetFrameStrata()
    before.movable, before.resizable, before.clamped = frame:IsMovable(), frame:IsResizable(), frame:IsClampedToScreen()
    frame:SetMovable(true)
    frame:SetResizable(true)
    frame:SetClampedToScreen(true)
    dragHandle:Show()
    grip:Show()
    MakeRoomForGrip(true)
    LoadPosition()
end

local function TurnOff()
    if not managed or IsLocked() then return end
    StopDragging()
    SetSize(SIZES[Form()])
    BlizzardSpot()
    FitBackground()
    if baseFov then scene:SetCameraFieldOfView(baseFov) end
    managed, pinned = false, nil
    dragHandle:Hide()
    grip:Hide()
    MakeRoomForGrip(false)
    frame:SetFrameStrata(before.layer)
    frame:SetMovable(before.movable)
    frame:SetResizable(before.resizable)
    frame:SetClampedToScreen(before.clamped)
end

-- Match the setting.
function DressingRoom.Refresh()
    if not frame then return end
    if ns.db.enhanceDressingRoom and not Compat.IsGamepadUI() then TurnOn() else TurnOff() end
    Apply()
    UpdateResetButton()
end

-- Forget the saved sizes and position (the button in the title bar, and part of /btm reset).
function DressingRoom.Reset()
    wipe(ns.db.dressingRoom)
    if not frame then return end
    if managed and not IsLocked() then
        SetSize(SIZES[Form()])
        BlizzardSpot()
        FitScene()
    end
    pinned = nil
    UpdateResetButton()
end

local function OnHide()
    StopDragging()
    if not managed then return end
    LoadPosition()
    if not IsLocked() then SetSize(SIZES[Form()]) end
end

---------------------------------------------------------------------------
-- Setup
---------------------------------------------------------------------------

ns.RegisterEvent("PLAYER_LOGIN", function()
    local room = DressUpFrame
    if not (room and room.ModelScene and room.MaximizeMinimizeFrame and room.MaximizeMinimizeFrame.IsMinimized
        and room.MaximizeMinimizeFrame.Maximize and room.MaximizeMinimizeFrame.Minimize) then
        return
    end
    frame, scene, toggle = room, room.ModelScene, room.MaximizeMinimizeFrame
    if scene.GetCameraFieldOfView and scene.SetCameraFieldOfView then baseFov = scene:GetCameraFieldOfView() end

    frame:HookScript("OnShow", DressingRoom.Refresh)
    frame:HookScript("OnHide", OnHide)
    frame:HookScript("OnSizeChanged", QueueApply)
    scene:HookScript("OnSizeChanged", FitScene)
    if frame.ModelBackground then hooksecurefunc(frame.ModelBackground, "SetAtlas", FitBackground) end
    hooksecurefunc(toggle, "Maximize", Apply)
    hooksecurefunc(toggle, "Minimize", Apply)
    hooksecurefunc("ShowUIPanel", OnPanelsUpdated)
    hooksecurefunc("HideUIPanel", OnPanelsUpdated)
    hooksecurefunc("UpdateUIPanelPositions", OnPanelsUpdated)
    ns.RegisterEvent("UI_SCALE_CHANGED", Apply)
    ns.RegisterEvent("DISPLAY_SIZE_CHANGED", Apply)
    ns.RegisterEvent("PLAYER_REGEN_DISABLED", function()
        if frame:IsProtected() then StopDragging() end
    end)
end)
