-- BetterTransmog: Layout
-- Inside the transmog window during a session (see Window.lua):
--   * every panel follows the window size (Blizzard sizes them for one fixed window size),
--   * the character preview gets the saved width (drag its right edge, or the settings slider),
--   * the outfit list can be collapsed to give the wardrobe more room,
--   * the wardrobe grids (Items, Sets, Custom Sets, and any other addon's tab built on Blizzard's
--     paged grid) get as many columns and rows as fit.
-- Everything is put back exactly as it was when the session ends.
--
-- TAINT: only anchors, sizes and textures of Blizzard's regions are changed, and only through
-- method calls. No fields are written on Blizzard frames; our bookkeeping is in local tables.

local _, ns = ...

local Layout = {}
ns.Layout = Layout

local EDGE = 2                       -- window border on each side
local TITLE_H = 21                   -- title bar height
local OUTFITS_W = 312                -- outfit list (OutfitCollection) width
local WARDROBE_DEFAULT_W = 644       -- Blizzard's wardrobe width
local WARDROBE_MIN_W = 450           -- narrowest wardrobe whose search / filter bar still fits
local WARDROBE_MIN_W_SITUATIONS = 630 -- the Situations tab needs more room

local frame              -- TransmogFrame
local applied = false
local original = {}      -- [region] = { width, height, points = { { point, relTo, relPoint, x, y }, ... } }
local backgroundAtlas    -- the character preview background's atlas (we crop it; restored on revert)
local collapseButton
local widthHandle        -- drag the preview's right edge to change its width
local draggingWidth = false

---------------------------------------------------------------------------
-- Capture / restore Blizzard's anchors
---------------------------------------------------------------------------

local function Capture(region)
    if not region or original[region] then return end
    local entry = { points = {} }
    entry.width, entry.height = region:GetSize()
    for i = 1, region:GetNumPoints() do
        entry.points[i] = { region:GetPoint(i) }
    end
    original[region] = entry
end

local function Restore(region)
    local entry = region and original[region]
    if not entry then return end
    region:ClearAllPoints()
    for i = 1, #entry.points do
        local p = entry.points[i]
        region:SetPoint(p[1], p[2], p[3], p[4], p[5])
    end
    region:SetSize(entry.width, entry.height)
end

-- The regions this file changes. Missing ones (a future client) are skipped.
local function Regions(f)
    local oc, preview, wardrobe = f.OutfitCollection, f.CharacterPreview, f.WardrobeCollection
    local tc = wardrobe and wardrobe.TabContent
    local gradients = preview and preview.Gradients
    return oc, oc and oc.DividerBar, oc and oc.OutfitList,
        preview, preview and preview.Background, gradients and gradients.GradientLeft, gradients and gradients.GradientRight,
        wardrobe, tc, tc and tc.Background, tc and tc.Border
end

local function CaptureAll(...)
    for i = 1, select("#", ...) do Capture((select(i, ...))) end
end

local function RestoreAll(...)
    for i = 1, select("#", ...) do Restore((select(i, ...))) end
end

---------------------------------------------------------------------------
-- Character preview background: cover the preview without stretching the picture
---------------------------------------------------------------------------

local function FitBackground(texture, atlas, width, height)
    local info = atlas and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas)
    if not (info and info.width and info.width > 0 and info.height > 0 and width > 0 and height > 0) then
        return
    end
    -- Scale until both sides are covered, then crop the overflow: evenly left and right, and from the
    -- top only (the floor the character stands on is at the bottom).
    local scale = math.max(width / info.width, height / info.height)
    local visibleU = math.min(1, width / scale / info.width)
    local visibleV = math.min(1, height / scale / info.height)
    local u0 = (1 - visibleU) / 2
    local v0 = 1 - visibleV
    local L, R = info.leftTexCoord, info.rightTexCoord
    local T, B = info.topTexCoord, info.bottomTexCoord
    texture:SetTexCoord(L + (R - L) * u0, L + (R - L) * (u0 + visibleU), T + (B - T) * v0, B)
end

Layout.FitBackground = FitBackground -- also used by the Outfits window's preview

-- Keeps a whole character in view in a model scene of any shape (Outfits window's preview, dressing room).
-- The game spreads the camera's field of view over the diagonal (vertical half angle = fov / 2 / sqrt(aspect^2 + 1), see
-- CalculateProjectionHalfTan in Blizzard's ModelSceneMixin.lua): a wider scene sees less of the height, and cuts off
-- the head. Widen it, so the character always fills as much of the scene as in Blizzard's shape.
-- baseFov: the field of view Blizzard gave the scene. baseAspect: width / height of Blizzard's scene.
local MAX_FOV = 3 -- radians

function Layout.FitCamera(scene, baseFov, baseAspect)
    local width, height = scene:GetSize()
    if width <= 0 or height <= 0 then return end
    local aspect = width / height
    local half = baseFov / 2 / math.sqrt(baseAspect ^ 2 + 1)
    -- Narrower than Blizzard's: keep the width in view instead of the height.
    if aspect < baseAspect then half = math.atan(math.tan(half) * baseAspect / aspect) end
    scene:SetCameraFieldOfView(math.min(MAX_FOV, 2 * half * math.sqrt(aspect ^ 2 + 1)))
end

-- Blizzard's transmog preview. Only when it is wider than Blizzard's: our normal width is narrower, and shows the whole
-- character as it is.
Layout.PREVIEW_ASPECT = 658 / 860 -- Blizzard's width / height
local previewScene, previewFov    -- the preview's ModelScene and Blizzard's field of view for it

local function FitPreviewCamera()
    if not (applied and previewFov) then return end
    local width, height = previewScene:GetSize()
    if height > 0 and width / height > Layout.PREVIEW_ASPECT then
        Layout.FitCamera(previewScene, previewFov, Layout.PREVIEW_ASPECT)
    else
        previewScene:SetCameraFieldOfView(previewFov)
    end
end

local function OnPreviewSizeChanged(preview, width, height)
    if not applied then return end
    FitBackground(preview.Background, backgroundAtlas, width, height)
end

---------------------------------------------------------------------------
-- Widths
---------------------------------------------------------------------------

local function OutfitListShown()
    return not ns.db.outfitListCollapsed
end

local function PreviewWidth()
    return ns.Clamp(ns.db.previewWidth or ns.DEFAULTS.previewWidth, ns.PREVIEW_MIN, ns.PREVIEW_MAX)
end

local function WardrobeMinWidth()
    local wardrobe = frame and frame.WardrobeCollection
    local situations = wardrobe and wardrobe.TabContent and wardrobe.TabContent.SituationsFrame
    if situations and situations:IsShown() then return WARDROBE_MIN_W_SITUATIONS end
    return WARDROBE_MIN_W
end

function Layout.MinWidth()
    return EDGE * 2 + (OutfitListShown() and OUTFITS_W or 0) + PreviewWidth() + WardrobeMinWidth()
end

-- First open (nothing saved yet): Blizzard's wardrobe width next to our preview.
function Layout.DefaultWidth()
    return EDGE * 2 + (OutfitListShown() and OUTFITS_W or 0) + PreviewWidth() + WARDROBE_DEFAULT_W
end

---------------------------------------------------------------------------
-- Grid reflow
---------------------------------------------------------------------------

-- Blizzard's paged grids work out how many items fit on a page only when their data changes. When
-- the window is resized, ask them again (UpdateLayouts), but only when the result would differ:
-- re-laying out reloads every model on the page.
local splitWidth = setmetatable({}, { __mode = "k" })  -- [pagedContent] = view width at its last split
local splitHeight = setmetatable({}, { __mode = "k" })
local splitCells = setmetatable({}, { __mode = "k" })  -- [pagedContent] = columns * 1000 + rows at its last split
local hooked = setmetatable({}, { __mode = "k" })

-- Columns x rows that fit, from the smallest element template used so far (headers are full-width;
-- spacers are thin and skipped).
local MIN_CELL = 32
local function CellSignature(pc, width, height)
    local cellW, cellH
    local infos = pc.cachedTemplateInfos
    if type(infos) ~= "table" then return nil end
    for _, info in pairs(infos) do
        if type(info) == "table" and (info.width or 0) >= MIN_CELL and (info.height or 0) >= MIN_CELL
            and (not cellW or info.width < cellW) then
            cellW, cellH = info.width, info.height
        end
    end
    if not cellW then return nil end
    local layout = pc.viewLayout
    local xPad = (layout and layout.primarySizePadding) or pc.xPadding or 0
    local yPad = (layout and layout.secondarySizePadding) or pc.yPadding or 0
    -- Same maths as Blizzard's split (BasePagedGridContentFrameMixin): padding sits between columns,
    -- but every row takes height + padding, the last one included. Counting rows like columns would
    -- think one more row fits near the edge, and the last row would overlap the page buttons.
    local cols = math.floor((width + xPad) / (cellW + xPad))
    local rows = math.floor(height / ((cellH or 1) + yPad))
    return cols * 1000 + rows
end

local function ViewSize(pc)
    local view = pc.ViewFrames and pc.ViewFrames[1]
    if not view then return nil end
    local w, h = view:GetSize()
    return math.floor(w + 0.5), math.floor(h + 0.5)
end

local function OnSplit(pc)
    local w, h = ViewSize(pc)
    if not w then return end
    splitWidth[pc], splitHeight[pc] = w, h
    splitCells[pc] = CellSignature(pc, w, h)
end

local function IsPagedGrid(pc)
    return type(pc) == "table" and pc.UpdateLayouts and pc.SplitElementsIntoViewData and pc.ViewFrames ~= nil
end

-- Blizzard's grids fill their whole frame with the view (setAllPoints) and put the page buttons on top
-- of its bottom edge: at Blizzard's one window height the space left under the last row happens to
-- hold them; at other heights the last row runs into them. During a session the view ends above the
-- buttons instead. Its bottom may reach yPadding into them: the last row's padding is empty space.
-- Only for grids laid out like that (one view filling the grid, page buttons inside it).
local function FillsGrid(pc, view)
    if view:GetNumPoints() == 0 then return false end
    for i = 1, view:GetNumPoints() do
        local _, relTo = view:GetPoint(i)
        if relTo ~= pc then return false end
    end
    return true
end

local function FitViewAbovePaging(pc)
    local view, paging = pc.ViewFrames[1], pc.PagingControls
    if not (view and paging and #pc.ViewFrames == 1) then return end
    if not original[view] and not FillsGrid(pc, view) then return end
    if not original[view] then
        -- The view now also follows the page buttons' height: reflow when it changes.
        view:HookScript("OnSizeChanged", function() if applied then Layout.ScheduleReflow() end end)
    end
    Capture(view)
    view:ClearAllPoints()
    view:SetPoint("TOPLEFT", pc, "TOPLEFT", 0, 0)
    view:SetPoint("RIGHT", pc, "RIGHT", 0, 0)
    view:SetPoint("BOTTOM", paging, "TOP", 0, -(pc.yPadding or 0))
end

local function RestoreViews()
    for pc in pairs(hooked) do
        local view = pc.ViewFrames and pc.ViewFrames[1]
        if view and original[view] then Restore(view) end
    end
end

local function Track(pc)
    if hooked[pc] then return end
    hooked[pc] = true
    hooksecurefunc(pc, "SplitElementsIntoViewData", OnSplit)
    pc:HookScript("OnShow", Layout.ScheduleReflow)
    if applied then FitViewAbovePaging(pc) end
end

-- exact: re-lay out on any size change (resize finished, setting changed). Otherwise (while the grip
-- is being dragged) only when the number of columns or rows changes.
local function ReflowGrid(pc, exact)
    -- No data yet: Blizzard lays it out when the data arrives (UpdateLayouts would fail without it).
    if not splitWidth[pc] or not pc.dataProvider or not pc:IsVisible() then return end
    local w, h = ViewSize(pc)
    if not w then return end
    local changed
    if exact then
        changed = w ~= splitWidth[pc] or h ~= splitHeight[pc]
    else
        local cells = CellSignature(pc, w, h)
        changed = cells ~= nil and cells ~= splitCells[pc]
    end
    if changed then pc:UpdateLayouts() end
end

local function ReflowChildren(exact, ...)
    for i = 1, select("#", ...) do
        local child = select(i, ...)
        local pc = child.PagedContent
        if IsPagedGrid(pc) then
            Track(pc)
            ReflowGrid(pc, exact)
        end
    end
end

local reflowQueued = false
local function RunReflow()
    reflowQueued = false
    if not frame then return end
    local tc = frame.WardrobeCollection and frame.WardrobeCollection.TabContent
    if tc then ReflowChildren(not (ns.Window.IsSizing() or draggingWidth), tc:GetChildren()) end
end

-- Coalesced: any number of size changes in one frame cause one reflow on the next frame.
function Layout.ScheduleReflow()
    if reflowQueued then return end
    reflowQueued = true
    C_Timer.After(0, RunReflow)
end

---------------------------------------------------------------------------
-- Collapse / expand the outfit list
---------------------------------------------------------------------------

-- The button sits at the top of the preview, drawn like the window's close button: Blizzard's red
-- maximize/minimize button, like the Outfits window's preview button. Condense arrows while the list
-- is shown (click to hide it), expand arrows while it is hidden. List shown: flush against the
-- outfit list's divider line (it ends ~1 px left of the preview). List hidden: the preview starts at
-- the window's edge, under the window's round portrait (62 px at (-5, 7), its ring ~3 px wider), so
-- the button moves just right of it. Blizzard's checkboxes start at (25, -25) in the preview, so the
-- click area is inset a little. Where the RedButton atlases are missing: the spellbook page arrows
-- at the preview's left edge, vertically centered.
local RED_EXPAND, RED_CONDENSE = "RedButton-Expand", "RedButton-Condense"
local RED_X_LIST, RED_X_NO_LIST, RED_Y = -1, 62, -3 -- from the preview's TOPLEFT
local useRed -- set when the button is built

local function HasAtlas(atlas)
    return C_Texture ~= nil and C_Texture.GetAtlasInfo ~= nil and C_Texture.GetAtlasInfo(atlas) ~= nil
end

local function UpdateCollapseButton()
    if not collapseButton then return end
    local collapsed = ns.db.outfitListCollapsed
    if useRed then
        local atlas = collapsed and RED_EXPAND or RED_CONDENSE
        collapseButton:SetNormalAtlas(atlas)
        collapseButton:SetPushedAtlas(atlas .. "-Pressed")
        collapseButton:ClearAllPoints()
        collapseButton:SetPoint("TOPLEFT", collapseButton:GetParent(), "TOPLEFT",
            collapsed and RED_X_NO_LIST or RED_X_LIST, RED_Y)
        return
    end
    -- Points the way the list will move: left to hide it, right to bring it back.
    local base = collapsed and "Interface\\Buttons\\UI-SpellbookIcon-NextPage-" or "Interface\\Buttons\\UI-SpellbookIcon-PrevPage-"
    collapseButton:SetNormalTexture(base .. "Up")
    collapseButton:SetPushedTexture(base .. "Down")
    collapseButton:SetDisabledTexture(base .. "Disabled")
end

local function CreateCollapseButton(preview)
    useRed = HasAtlas(RED_EXPAND) and HasAtlas(RED_CONDENSE)
    collapseButton = CreateFrame("Button", nil, preview)
    if useRed then
        collapseButton:SetSize(24, 24) -- = the close button; anchored by UpdateCollapseButton
        collapseButton:SetHitRectInsets(2, 2, 2, 2)
        collapseButton:SetHighlightAtlas("RedButton-Highlight", "ADD")
    else
        collapseButton:SetSize(26, 26)
        collapseButton:SetPoint("LEFT", preview, "LEFT", 0, 0)
        collapseButton:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    end
    collapseButton:SetFrameLevel(preview:GetFrameLevel() + 50) -- above the model scene, which eats clicks
    collapseButton:SetScript("OnClick", function()
        ns.db.outfitListCollapsed = not ns.db.outfitListCollapsed
        Layout.Refresh()
    end)
    collapseButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(ns.db.outfitListCollapsed and "Show outfit list" or "Hide outfit list")
        GameTooltip:Show()
    end)
    collapseButton:SetScript("OnLeave", GameTooltip_Hide)
    collapseButton:Hide()
end

---------------------------------------------------------------------------
-- Preview width handle: drag the preview's right edge (a splitter between it and the wardrobe)
---------------------------------------------------------------------------

local HANDLE_W = 8
local dragStartX, dragStartW

-- Widest the preview can get without squeezing the wardrobe below its minimum.
local function MaxPreviewWidth()
    local room = frame:GetWidth() - EDGE * 2 - (OutfitListShown() and OUTFITS_W or 0) - WardrobeMinWidth()
    return math.max(ns.PREVIEW_MIN, math.min(ns.PREVIEW_MAX, math.floor(room)))
end

local function CursorX(region)
    return GetCursorPosition() / region:GetEffectiveScale()
end

-- OnUpdate only while the handle is held.
local function WidthHandle_OnUpdate(handle)
    local preview = frame.CharacterPreview
    local w = ns.Clamp(dragStartW + CursorX(handle) - dragStartX, ns.PREVIEW_MIN, MaxPreviewWidth())
    w = math.floor(w + 0.5)
    if w ~= math.floor(preview:GetWidth() + 0.5) then preview:SetWidth(w) end
end

local function StopWidthDrag(handle)
    if not draggingWidth then return end
    draggingWidth = false
    handle:SetScript("OnUpdate", nil)
    handle.Line:SetAlpha(handle:IsMouseOver() and 1 or 0)
    if not applied then return end
    ns.db.previewWidth = math.floor(frame.CharacterPreview:GetWidth() + 0.5)
    Layout.Refresh() -- new minimum window width; exact grid reflow now that the drag is over
end

local function CreateWidthHandle(preview)
    widthHandle = CreateFrame("Frame", nil, preview)
    widthHandle:SetPoint("TOPRIGHT", preview, "TOPRIGHT", 0, 0)
    widthHandle:SetPoint("BOTTOMRIGHT", preview, "BOTTOMRIGHT", 0, 0)
    widthHandle:SetWidth(HANDLE_W)
    widthHandle:SetFrameLevel(preview:GetFrameLevel() + 50) -- above the model scene, which eats clicks
    widthHandle:EnableMouse(true)

    local line = widthHandle:CreateTexture(nil, "OVERLAY")
    line:SetColorTexture(1, 0.82, 0, 0.6)
    line:SetWidth(2)
    line:SetPoint("TOPRIGHT")
    line:SetPoint("BOTTOMRIGHT")
    line:SetAlpha(0)
    widthHandle.Line = line

    widthHandle:SetScript("OnEnter", function(self)
        line:SetAlpha(1)
        GameTooltip:SetOwner(self, "ANCHOR_CURSOR_RIGHT")
        GameTooltip:SetText("Drag to resize the character preview")
        GameTooltip:Show()
    end)
    widthHandle:SetScript("OnLeave", function()
        if not draggingWidth then line:SetAlpha(0) end
        GameTooltip_Hide()
    end)
    widthHandle:SetScript("OnMouseDown", function(self, button)
        if button ~= "LeftButton" or not applied then return end
        GameTooltip_Hide()
        draggingWidth = true
        dragStartX, dragStartW = CursorX(self), preview:GetWidth()
        self:SetScript("OnUpdate", WidthHandle_OnUpdate)
    end)
    widthHandle:SetScript("OnMouseUp", StopWidthDrag)
    widthHandle:SetScript("OnHide", StopWidthDrag)
    widthHandle:Hide()
end

---------------------------------------------------------------------------
-- Apply / revert
---------------------------------------------------------------------------

-- Anchors that depend on settings (outfit list shown, preview width).
local function AnchorPreview()
    local oc, preview = frame.OutfitCollection, frame.CharacterPreview
    local listShown = OutfitListShown()
    oc:SetShown(listShown)
    preview:ClearAllPoints()
    if listShown then
        preview:SetPoint("TOPLEFT", oc, "TOPRIGHT", 0, 0)
        preview:SetPoint("BOTTOMLEFT", oc, "BOTTOMRIGHT", 0, 0)
    else
        preview:SetPoint("TOPLEFT", frame, "TOPLEFT", EDGE, -TITLE_H)
        preview:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", EDGE, EDGE)
    end
    preview:SetWidth(PreviewWidth())
    UpdateCollapseButton()
end

local function ApplyAnchors()
    local oc, divider, list, preview, background, gradLeft, gradRight, wardrobe, tc, tcBackground, border = Regions(frame)

    oc:ClearAllPoints()
    oc:SetPoint("TOPLEFT", frame, "TOPLEFT", EDGE, -TITLE_H)
    oc:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", EDGE, EDGE)
    if divider then
        divider:ClearAllPoints()
        divider:SetPoint("TOPRIGHT", oc, "TOPRIGHT", 2, 0)
        divider:SetPoint("BOTTOMRIGHT", oc, "BOTTOMRIGHT", 2, 0)
    end
    if list then
        -- Blizzard: 650 high from y=-102, leaving 108 at the bottom for the buttons.
        list:ClearAllPoints()
        list:SetPoint("TOPLEFT", oc, "TOPLEFT", 5, -102)
        list:SetPoint("BOTTOMLEFT", oc, "BOTTOMLEFT", 5, 108)
    end

    AnchorPreview()
    if background then
        background:ClearAllPoints()
        background:SetAllPoints(preview)
        FitBackground(background, backgroundAtlas, preview:GetSize())
    end
    if gradLeft then
        gradLeft:ClearAllPoints()
        gradLeft:SetPoint("TOPLEFT")
        gradLeft:SetPoint("BOTTOMLEFT")
    end
    if gradRight then
        gradRight:ClearAllPoints()
        gradRight:SetPoint("TOPRIGHT")
        gradRight:SetPoint("BOTTOMRIGHT")
    end

    wardrobe:ClearAllPoints()
    wardrobe:SetPoint("TOPLEFT", preview, "TOPRIGHT", 0, 0)
    wardrobe:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -EDGE, EDGE)
    if tc then
        tc:ClearAllPoints()
        tc:SetPoint("TOPLEFT", wardrobe, "TOPLEFT", 0, -35)
        tc:SetPoint("BOTTOMRIGHT", wardrobe, "BOTTOMRIGHT", 0, 2)
        if tcBackground then
            tcBackground:ClearAllPoints()
            tcBackground:SetPoint("TOPLEFT", tc, "TOPLEFT", 4, -4)
            tcBackground:SetPoint("BOTTOMRIGHT", tc, "BOTTOMRIGHT", -4, 4)
        end
        if border then
            -- Blizzard: 661 x 841 from (-11, 12), i.e. 6 past the bottom-right corner.
            border:ClearAllPoints()
            border:SetPoint("TOPLEFT", tc, "TOPLEFT", -11, 12)
            border:SetPoint("BOTTOMRIGHT", tc, "BOTTOMRIGHT", 6, -6)
        end
    end
end

---------------------------------------------------------------------------
-- Help button: hidden during a session
---------------------------------------------------------------------------
-- Blizzard's help overlay (HelpPlateButton, top left over the portrait) highlights fixed boxes for
-- the stock 1618 x 861 layout, so it points at the wrong panels once the window is resized, the
-- preview width changes or the outfit list is collapsed. Its button also overlaps the collapse
-- button. Hidden for the session (closing the overlay if open); shown again on revert.

local helpButtonWasShown = false

local function HideHelp(f)
    local button = f.HelpPlateButton
    if not button then return end
    local info = f.HELP_PLATE_INFO
    if info and HelpPlate and HelpPlate.IsShowingHelpInfo and HelpPlate.IsShowingHelpInfo(info) then
        HelpPlate.Hide()
    end
    helpButtonWasShown = button:IsShown()
    button:Hide()
end

local function RestoreHelp(f)
    local button = f.HelpPlateButton
    if button and helpButtonWasShown then button:Show() end
    helpButtonWasShown = false
end

function Layout.Apply(f)
    frame = f
    if not (f.OutfitCollection and f.CharacterPreview and f.WardrobeCollection) then return end
    CaptureAll(Regions(f))
    HideHelp(f)
    local background = f.CharacterPreview.Background
    if background and backgroundAtlas == nil then backgroundAtlas = background.GetAtlas and background:GetAtlas() or false end
    applied = true
    FitPreviewCamera()
    ApplyAnchors()
    for pc in pairs(hooked) do FitViewAbovePaging(pc) end
    if collapseButton then collapseButton:Show() end
    if widthHandle then widthHandle:Show() end
    Layout.ScheduleReflow()
end

function Layout.Revert(f)
    if not applied then return end
    if widthHandle then widthHandle:Hide() end -- before applied = false: saves a drag in progress
    applied = false
    if previewFov then previewScene:SetCameraFieldOfView(previewFov) end
    if collapseButton then collapseButton:Hide() end
    f.OutfitCollection:Show()
    local background = f.CharacterPreview.Background
    if background then
        if backgroundAtlas then background:SetAtlas(backgroundAtlas, true) else background:SetTexCoord(0, 1, 0, 1) end
    end
    RestoreAll(Regions(f))
    RestoreViews()
    RestoreHelp(f)
end

-- A setting changed (outfit list collapsed, preview width).
function Layout.Refresh()
    if not applied then return end
    AnchorPreview()
    ns.Window.UpdateBounds()
    Layout.ScheduleReflow()
end

---------------------------------------------------------------------------
-- Setup
---------------------------------------------------------------------------

ns.OnTransmogLoaded(function(f)
    frame = f
    local preview = f.CharacterPreview
    local tc = f.WardrobeCollection and f.WardrobeCollection.TabContent
    if not (preview and tc) then return end
    CreateCollapseButton(preview)
    CreateWidthHandle(preview)
    preview:HookScript("OnSizeChanged", OnPreviewSizeChanged)
    local scene = preview.ModelScene
    if scene and scene.GetCameraFieldOfView and scene.SetCameraFieldOfView then
        previewScene, previewFov = scene, scene:GetCameraFieldOfView()
        scene:HookScript("OnSizeChanged", FitPreviewCamera)
    end
    tc:HookScript("OnSizeChanged", Layout.ScheduleReflow)
    -- Tab switches (Blizzard's and other addons' tabs): the new tab may have been laid out for another size.
    if f.WardrobeCollection.SetTab then hooksecurefunc(f.WardrobeCollection, "SetTab", Layout.ScheduleReflow) end
    -- The Situations tab needs a wider wardrobe.
    local situations = tc.SituationsFrame
    if situations then
        situations:HookScript("OnShow", function() ns.Window.UpdateBounds() end)
        situations:HookScript("OnHide", function() ns.Window.UpdateBounds() end)
    end
    -- Start tracking the grids now, so their first layout is recorded.
    ReflowChildren(true, tc:GetChildren())
end)
