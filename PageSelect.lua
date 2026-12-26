-- BetterTransmog: page select
-- The page controls under the transmog grids (Items, Sets, Custom Sets, and other addons' tabs that use
-- Blizzard's stock ones) become  |<  <  Page 3 / 27  >  >|
--   * click the page number to type a page: Enter goes there, Escape or a click elsewhere cancels,
--   * first page / last page buttons.
-- The Collections window's Appearances tab has the same ones (CollectionsGrid.lua).
-- Works with "Enhance the transmog window" on or off. Built the first time a grid is shown.
-- Better Wardrobe's page controls are taken over too: its own page box and buttons are hidden, ours used.
--
-- Our buttons are children of Blizzard's PagingControls without a layoutIndex, so its layout code skips
-- them and its size (which the grid's view is anchored to, see Layout.lua) stays the same. Blizzard puts
-- the page number left of both arrows; after each of its layouts we move the three around in the same
-- space. TAINT: anchors and the text's alpha only, no fields written; our bookkeeping is in locals.

local _, ns = ...

local BUTTON = 32       -- Blizzard's arrow buttons (their picture is ~3 px smaller on each side)
local SPACING = 5       -- Blizzard's spacing between the arrows and the page number
local EDGE_ROOM = 24    -- how far the controls may stick out of the grid's right side (its margin is ~30)
local MIN_BOX_WIDTH = 40

local ART = "Interface\\Buttons\\UI-SpellbookIcon-%sPage-%s"

local states = setmetatable({}, { __mode = "k" })  -- [PagingControls] = our state, or false: not stock, leave it alone
local watched = setmetatable({}, { __mode = "k" }) -- [paged grid] = true once its OnShow is hooked

---------------------------------------------------------------------------
-- Position
---------------------------------------------------------------------------

-- How far to move the controls to the right to clear what the Items tab shows bottom left (the
-- sheathe dropdown for weapons, the second shoulder checkbox). 0 when there is room.
local function Shift(state)
    local right
    for i = 1, #state.neighbors do
        local region = state.neighbors[i]
        local edge = region:IsVisible() and region:GetRight()
        if edge and (not right or edge > right) then right = edge end
    end
    local gridLeft, gridRight = state.grid:GetLeft(), state.grid:GetRight()
    if not (right and gridLeft and gridRight) then return 0 end
    local center, half = (gridLeft + gridRight) / 2, state.paging:GetWidth() / 2 + BUTTON
    local wanted = right - (center - half)
    local room = gridRight + EDGE_ROOM - (center + half)
    return math.max(0, math.min(wanted, room))
end

local function Arrange(state)
    if ns.Compat.IsGamepadUI() then return end
    local paging = state.paging
    local prev, text, nextButton = paging.PrevPageButton, paging.PageText, paging.NextPageButton
    prev:ClearAllPoints()
    prev:SetPoint("TOPLEFT", paging, "TOPLEFT", Shift(state), 0)
    text:ClearAllPoints()
    text:SetPoint("LEFT", prev, "RIGHT", SPACING, 0)
    nextButton:ClearAllPoints()
    nextButton:SetPoint("LEFT", text, "RIGHT", SPACING, 0)
end

---------------------------------------------------------------------------
-- Going to a page
---------------------------------------------------------------------------

local function GoToPage(paging, page)
    local forward = page > paging:GetCurrentPage()
    -- Blizzard limits it to the pages there are, and says if the page changed.
    if not paging:SetCurrentPage(page) then return end
    local sound = forward and paging.nextPageSound or not forward and paging.prevPageSound
    if sound then PlaySound(sound) end
end

local function StopEditing(state)
    if not state.editing then return end
    state.editing = false -- first: hiding the box and clearing its focus call this again
    state.box:UnregisterEvent("GLOBAL_MOUSE_DOWN")
    state.box:ClearFocus()
    state.box:Hide()
    state.paging.PageText:SetAlpha(1)
    state.number:SetShown(state.canPick)
end

local function CreateBox(state)
    local paging = state.paging
    local box = CreateFrame("EditBox", nil, paging, "InputBoxTemplate")
    box:Hide()
    box:SetAutoFocus(false)
    box:SetNumeric(true)
    box:SetMaxLetters(4)
    box:SetJustifyH("CENTER")
    box:SetHeight(20)
    box:SetPoint("CENTER", paging.PageText, "CENTER", 2, 0) -- (the template's border sticks out 5 px on the left)
    box:SetScript("OnEnterPressed", function(self)
        local page = tonumber(self:GetText())
        StopEditing(state)
        if page then GoToPage(paging, page) end
    end)
    local function Cancel() StopEditing(state) end
    box:SetScript("OnEscapePressed", Cancel)
    box:SetScript("OnEditFocusLost", Cancel)
    box:SetScript("OnHide", Cancel)
    -- Clicking somewhere else does not take the focus away by itself. Only registered while typing.
    box:SetScript("OnEvent", function(self)
        if not self:IsMouseOver() then StopEditing(state) end
    end)
    state.box = box
end

local function StartEditing(state)
    if not state.canPick or state.editing then return end
    if not state.box then CreateBox(state) end
    local box, text = state.box, state.paging.PageText
    state.editing = true
    state.editPage, state.editMax = state.paging:GetCurrentPage(), state.paging:GetMaxPages()
    state.number:Hide()
    text:SetAlpha(0) -- not hidden: Blizzard's layout skips hidden regions
    box:SetWidth(math.max(MIN_BOX_WIDTH, text:GetWidth() - 4))
    box:SetText(state.editPage)
    box:Show()
    box:SetFocus()
    box:HighlightText()
    box:RegisterEvent("GLOBAL_MOUSE_DOWN")
end

---------------------------------------------------------------------------
-- Keep up with Blizzard's controls
---------------------------------------------------------------------------

-- Runs after PagingControls:Layout(), the last thing its UpdateControls does.
local function Sync(state)
    local paging = state.paging
    local page, maxPages = paging:GetCurrentPage(), paging:GetMaxPages()
    if state.editing and (page ~= state.editPage or maxPages ~= state.editMax) then StopEditing(state) end

    -- Blizzard hides single-page controls with alpha only, which would leave ours clickable. The
    -- gamepad interface (Retail) has its own look and place for the controls: leave those alone.
    local usable = not ns.Compat.IsGamepadUI() and not (paging.hideWhenSinglePage and maxPages <= 1)
    state.canPick = usable and maxPages > 1
    if not state.canPick then StopEditing(state) end
    state.number:SetShown(state.canPick and not state.editing)
    state.first:SetShown(usable)
    state.last:SetShown(usable)
    state.first:SetEnabled(page > 1)
    state.last:SetEnabled(page < maxPages)
    Arrange(state)
end

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------

local function ShowTooltip(owner, title, line)
    GameTooltip:SetOwner(owner, "ANCHOR_TOP")
    GameTooltip:SetText(title)
    if line then GameTooltip:AddLine(line, 1, 1, 1) end
    GameTooltip:Show()
end

-- Blizzard's own arrow button plus a bar at the arrow's tip. art: "Prev" or "Next"; barX: the bar's
-- left edge in the 32 px picture (the arrow is 13 px high, 10 px from the top; pressed, the picture
-- moves 1 px left and 2 px down).
local function CreateEndButton(paging, art, barX, title, onClick)
    local button = CreateFrame("Button", nil, paging)
    button:SetSize(BUTTON, BUTTON)
    button:SetNormalTexture(ART:format(art, "Up"))
    button:SetPushedTexture(ART:format(art, "Down"))
    button:SetDisabledTexture(ART:format(art, "Disabled"))
    button:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")

    local bar = button:CreateTexture(nil, "OVERLAY")
    bar:SetSize(2, 13)
    local function DrawBar(pressed)
        bar:SetPoint("TOPLEFT", barX - (pressed and 1 or 0), pressed and -12 or -10)
        if not button:IsEnabled() then
            bar:SetColorTexture(0.44, 0.44, 0.44)
        elseif pressed then
            bar:SetColorTexture(0.55, 0.47, 0.03)
        else
            bar:SetColorTexture(0.82, 0.69, 0.08)
        end
    end
    DrawBar(false)
    button:SetScript("OnMouseDown", function(self, mouse)
        if mouse == "LeftButton" and self:IsEnabled() then DrawBar(true) end
    end)
    button:SetScript("OnMouseUp", function() DrawBar(false) end)
    button:SetScript("OnEnable", function() DrawBar(false) end)
    button:SetScript("OnDisable", function() DrawBar(false) end)
    button:SetScript("OnEnter", function(self) ShowTooltip(self, title) end)
    button:SetScript("OnLeave", GameTooltip_Hide)
    button:SetScript("OnClick", function()
        GameTooltip_Hide() -- the button is about to be disabled
        onClick()
    end)
    return button
end

-- The page number's click area, with a faint box and a gold line under the number on hover.
local function CreateNumberButton(state)
    local paging = state.paging
    local button = CreateFrame("Button", nil, paging)
    button:SetPoint("TOPLEFT", paging.PageText, "TOPLEFT", -2, -5)
    button:SetPoint("BOTTOMRIGHT", paging.PageText, "BOTTOMRIGHT", 2, 5)
    local glow = button:CreateTexture(nil, "HIGHLIGHT")
    glow:SetAllPoints()
    glow:SetColorTexture(1, 1, 1, 0.1)
    local line = button:CreateTexture(nil, "HIGHLIGHT")
    line:SetHeight(1)
    line:SetPoint("BOTTOMLEFT")
    line:SetPoint("BOTTOMRIGHT")
    line:SetColorTexture(1, 0.82, 0, 0.8)
    button:SetScript("OnEnter", function(self)
        ShowTooltip(self, "Go to page", ("Click to type a page number (1-%d)."):format(paging:GetMaxPages()))
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)
    button:SetScript("OnClick", function()
        GameTooltip_Hide()
        StartEditing(state)
    end)
    return button
end

-- Better Wardrobe's controls (BW_PagingControlsHorizontalTemplate, on its own tabs and in place of
-- Blizzard's on the Items tab) are Blizzard's plus these three.
local BW_EXTRAS = { "PageInput", "FirstPageButton", "LastPageButton" }

-- Those three widgets, an empty list if there are none, or nil if only some are there (not controls we know).
local function GetExtras(paging)
    local extras = {}
    for i = 1, #BW_EXTRAS do extras[#extras + 1] = paging[BW_EXTRAS[i]] end
    if #extras == 0 or #extras == #BW_EXTRAS then return extras end
end

-- Blizzard's stock controls: the page number and the two arrows, nothing else but the extras above.
local function IsStock(paging, extras)
    if not (paging.PageText and paging.PrevPageButton and paging.NextPageButton and paging.Layout
        and paging.SetCurrentPage and paging.GetCurrentPage and paging.GetMaxPages and paging.GetLayoutChildren) then
        return false
    end
    return #paging:GetLayoutChildren() == 3 + #extras
end

-- Turns Better Wardrobe's controls into stock ones. The layout skips hidden widgets, so the controls
-- shrink to Blizzard's size. These are Better Wardrobe's frames, not Blizzard's.
local function TakeOver(paging, grid, extras)
    for i = 1, #extras do extras[i]:Hide() end
    -- On the Items tab they are placed by their left edge, for their old width: center them like
    -- Blizzard's, at the same height (top edge 40 above the grid's bottom, 32 high).
    if paging:GetPoint(1) == "TOPLEFT" then
        paging:ClearAllPoints()
        paging:SetPoint("BOTTOM", grid, "BOTTOM", 0, 8)
    end
    paging:Layout()
end

local function Build(grid)
    local paging = grid.PagingControls
    if type(paging) ~= "table" or states[paging] ~= nil or ns.Compat.IsGamepadUI() then return end
    local extras = GetExtras(paging)
    if not (extras and IsStock(paging, extras)) then
        states[paging] = false
        return
    end
    if #extras > 0 then TakeOver(paging, grid, extras) end
    local state = { paging = paging, grid = grid, neighbors = {}, editing = false, canPick = false }
    states[paging] = state

    state.first = CreateEndButton(paging, "Prev", 8, "First page", function() GoToPage(paging, 1) end)
    state.first:SetPoint("RIGHT", paging.PrevPageButton, "LEFT", 0, 0)
    state.last = CreateEndButton(paging, "Next", 20, "Last page", function() GoToPage(paging, paging:GetMaxPages()) end)
    state.last:SetPoint("LEFT", paging.NextPageButton, "RIGHT", 0, 0)
    state.number = CreateNumberButton(state)

    local function Rearrange() Arrange(state) end
    local tab = grid:GetParent()
    local dropdown, toggle = tab.WeaponSheatheDropdown, tab.SecondaryAppearanceToggle
    for _, neighbor in pairs({ dropdown or false, toggle or false }) do
        if neighbor then
            state.neighbors[#state.neighbors + 1] = neighbor.Checkbox and neighbor.Text or neighbor
            neighbor:HookScript("OnShow", Rearrange)
            neighbor:HookScript("OnHide", Rearrange)
        end
    end
    if #state.neighbors > 0 then grid:HookScript("OnSizeChanged", Rearrange) end

    hooksecurefunc(paging, "Layout", function() Sync(state) end)
    Sync(state)
end

-- For our own grid in the Collections window (CollectionsGrid.lua): grid.PagingControls is made with Blizzard's
-- PagingControlsHorizontalTemplate.
ns.PageSelect = { Build = Build }

---------------------------------------------------------------------------
-- Finding the grids
---------------------------------------------------------------------------

local function WatchGrids(...)
    for i = 1, select("#", ...) do
        local grid = select(i, ...).PagedContent
        if type(grid) == "table" and grid.PagingControls and grid.HookScript and not watched[grid] then
            watched[grid] = true
            grid:HookScript("OnShow", Build)
            if grid:IsVisible() then Build(grid) end
        end
    end
end

ns.OnTransmogLoaded(function(f)
    local wardrobe = f.WardrobeCollection
    local content = wardrobe and wardrobe.TabContent
    if not content then return end
    local function Scan() WatchGrids(content:GetChildren()) end
    Scan()
    -- Other addons add their tabs later.
    wardrobe:HookScript("OnShow", Scan)
    if wardrobe.AddNamedTab then hooksecurefunc(wardrobe, "AddNamedTab", Scan) end
end)
