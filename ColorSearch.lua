-- BetterTransmog: ColorSearch
-- Search appearances by color in the transmog window's Items and Sets tabs. Four ways to pick the color:
--   * swatches, * "Match my outfit" (the previewed outfit's other slots), * an exact color
--     (Blizzard's color picker), * right-click an appearance or set > "Find similar colors".
-- One choice for both tabs; it stays while you switch slots and tabs and ends when the window closes.
-- ColorData.lua holds the colors and the maths, Grid.lua filters Blizzard's lists.
--
-- PERFORMANCE: the color data loads on the first search. With no color chosen nothing is filtered, no
-- event is registered and nothing is remembered. Outcomes are cached per choice.
-- BETTER WARDROBE: its own color filters in this window are hidden while this one is on, and its Sets and
-- Extra Sets tabs get our button instead.
-- TAINT: post-hooks and Menu.ModifyMenu only, no fields written on Blizzard frames; the one Blizzard region changed is the search box
-- (moved over to make room for the button), with SetPoint.

local _, ns = ...

local ColorSearch = {}
ns.ColorSearch = ColorSearch

local ColorData = ns.ColorData
local KEY = "colorSearch"
local BUTTON_SIZE, GAP = 20, 8          -- color button left of the Filter button
local SEARCH_SHIFT = BUTTON_SIZE + GAP  -- how far the search box moves over for it
local SEARCH_GAP = 10                   -- Blizzard's gap between the search box and the Filter button
local SHADE_SHARE = 0.3    -- exact color: how much of an appearance must have it
local SIMILAR_SHARE = 0.65 -- similar: how much of both appearances' colors must agree
local OUTFIT_SHARE = 0.7   -- match my outfit: how much of an appearance must be in the outfit's colors
local OUTFIT_COLORS, SET_COLORS = 8, 6

local frame                -- TransmogFrame
local tabs = {}            -- { kind, tab, button, message, roomy = no need to move the search box }
local palettePopup
local query                -- the active choice, or nil: { type, key / palette, name }
local verdicts = {}        -- { items = { [visualID] = bool }, sets = { [setID] = bool }, ... } for the active choice
local setPalettes = {}     -- { [kind] = { [setID] = palette, or false } } (Better Wardrobe's extra sets have IDs of their own)
local outfits = {}         -- "match my outfit", per kind: { slot = skipped slot, key, palette (false: no colors) }

---------------------------------------------------------------------------
-- What is wanted
---------------------------------------------------------------------------

-- "Match closeness" 1 (loose) - 10 (exact) -> how far apart colors may be (ColorData.Distance).
local function Radius()
    return 0.16 - 0.013 * ns.Clamp(ns.db.colorCloseness or ns.DEFAULTS.colorCloseness, 1, 10)
end

local function VisualFromSource(sourceID)
    if not sourceID or sourceID == 0 then return nil end
    local info = C_TransmogCollection.GetSourceInfo(sourceID)
    return info and info.visualID
end

local function SetPalette(kind, setID, sourceData)
    local known = setPalettes[kind]
    if not known then
        known = {}
        setPalettes[kind] = known
    end
    local palette = known[setID]
    if palette == nil then
        local list = {}
        local pieces = sourceData and sourceData.primaryAppearances
            or C_TransmogSets.GetSetPrimaryAppearances(setID) or {}
        for i = 1, #pieces do
            list[#list + 1] = ColorData.Get(VisualFromSource(pieces[i].appearanceID)) -- (a source ID, despite its name)
        end
        palette = ColorData.Combine(list, SET_COLORS) or false
        known[setID] = palette
    end
    return palette or nil
end

-- The inventory slot whose appearances the Items tab lists (nil on the Sets tab: every slot counts).
local function PickedSlot(kind, tab)
    if kind ~= "items" then return nil end
    local location = tab.GetTransmogLocation and tab:GetTransmogLocation()
    return location and location:GetSlotID() or nil
end

-- What the character in the preview wears, per inventory slot. Returns the list and a text that
-- changes with it, leaving out one slot.
local function ReadOutfit(skipSlot)
    local preview = frame.CharacterPreview
    local infos = preview and preview.GetItemTransmogInfoList and preview:GetItemTransmogInfoList()
    local sources, key = {}, tostring(skipSlot)
    if infos then
        for slot, info in pairs(infos) do
            if slot ~= skipSlot and type(info) == "table" then
                for _, sourceID in ipairs({ info.appearanceID or 0, info.secondaryAppearanceID or 0 }) do
                    if sourceID > 0 then sources[#sources + 1] = sourceID end
                end
            end
        end
        table.sort(sources) -- pairs() order must not matter
        key = key .. ":" .. table.concat(sources, ",")
    end
    return sources, key
end

local function ReadOutfitPalette(kind, skipSlot)
    local sources, key = ReadOutfit(skipSlot)
    local list = {}
    for i = 1, #sources do
        local hidden = C_TransmogCollection.IsAppearanceHiddenVisual
            and C_TransmogCollection.IsAppearanceHiddenVisual(sources[i])
        if not hidden then list[#list + 1] = ColorData.Get(VisualFromSource(sources[i])) end
    end
    outfits[kind] = { slot = skipSlot, key = key, palette = ColorData.Combine(list, OUTFIT_COLORS) or false }
    verdicts[kind] = nil
end

local function Matches(palette, kind)
    if query.type == "swatch" then
        return ColorData.NamedShare(palette, query.key) >= query.share
    elseif query.type == "shade" then
        return ColorData.Covered(palette, query.palette, Radius()) >= SHADE_SHARE
    elseif query.type == "similar" then
        local radius = Radius() * 0.65
        return ColorData.Covered(palette, query.palette, radius) >= SIMILAR_SHARE
            and ColorData.Covered(query.palette, palette, radius) >= SIMILAR_SHARE
    end
    local wanted = outfits[kind].palette
    return wanted and ColorData.Covered(palette, wanted, Radius() * 0.65) >= OUTFIT_SHARE or false
end

-- Grid.lua filter: keep this element? Appearances without color data are left out.
local function Filter(element, kind, tab)
    -- A tab in the background is filtered when it is shown: Blizzard refills its list then.
    if not query or not tab:IsVisible() then return true end
    local id, info
    if kind == "items" then
        info = element.appearanceInfo
        -- The "hide this slot" card stays; weapon enchants have no colors of their own.
        if not info or info.isHideVisual then return true end
        local location = tab.GetTransmogLocation and tab:GetTransmogLocation()
        if location and location:IsIllusion() then return true end
        id = info.visualID
    else
        id = element.set and element.set.setID
        if not id then return true end
    end
    if query.type == "outfit" then
        local slot = PickedSlot(kind, tab)
        if not outfits[kind] or outfits[kind].slot ~= slot then ReadOutfitPalette(kind, slot) end
    end
    local known = verdicts[kind]
    if not known then
        known = {}
        verdicts[kind] = known
    end
    local keep = known[id]
    if keep == nil then
        local palette
        if kind == "items" then palette = ColorData.Get(id) else palette = SetPalette(kind, id, element.sourceData) end
        keep = palette ~= nil and Matches(palette, kind)
        known[id] = keep
    end
    return keep
end

---------------------------------------------------------------------------
-- Color button: a small swatch showing the active color(s)
---------------------------------------------------------------------------

local IDLE = { { 0.80, 0.20, 0.18 }, { 0.92, 0.76, 0.22 }, { 0.25, 0.62, 0.28 }, { 0.22, 0.40, 0.82 } }

-- Fills `holder` with 1-4 colored stripes.
local function Paint(holder, colors)
    holder.stripes = holder.stripes or {}
    local n = math.min(#colors, 4)
    local width = holder:GetWidth() - 4
    for i = 1, math.max(n, #holder.stripes) do
        local stripe = holder.stripes[i]
        if not stripe then
            stripe = holder:CreateTexture(nil, "ARTWORK")
            holder.stripes[i] = stripe
        end
        stripe:SetShown(i <= n)
        if i <= n then
            stripe:ClearAllPoints()
            stripe:SetPoint("TOPLEFT", holder, "TOPLEFT", 2 + width * (i - 1) / n, -2)
            stripe:SetPoint("BOTTOMRIGHT", holder, "BOTTOMLEFT", 2 + width * i / n, 2)
            stripe:SetColorTexture(colors[i][1], colors[i][2], colors[i][3])
        end
    end
end

local function QueryColors(kind)
    if not query then return IDLE end
    if query.rgb then return { query.rgb } end
    local palette = query.palette
    if query.type == "outfit" then palette = outfits[kind] and outfits[kind].palette end
    if not palette then return IDLE end
    local colors = {}
    for i = 1, #palette, 4 do colors[#colors + 1] = { ColorData.ToRGB(palette[i], palette[i + 1], palette[i + 2]) } end
    return colors
end

local function Bordered(button, r, g, b)
    if not button.Border then
        button.Border = button:CreateTexture(nil, "BACKGROUND")
        button.Border:SetAllPoints()
        local inner = button:CreateTexture(nil, "BORDER")
        inner:SetPoint("TOPLEFT", 1, -1)
        inner:SetPoint("BOTTOMRIGHT", -1, 1)
        inner:SetColorTexture(0.05, 0.05, 0.05)
        local highlight = button:CreateTexture(nil, "HIGHLIGHT")
        highlight:SetAllPoints()
        highlight:SetColorTexture(1, 1, 1, 0.25)
    end
    button.Border:SetColorTexture(r, g, b)
end

local function InGamepadMode()
    return InputUtil ~= nil and InputUtil.IsGamepadUIEnabled ~= nil and InputUtil.IsGamepadUIEnabled() or false
end

-- Better Wardrobe's color buttons in this window: moved to a hidden parent while ours are in use, back when
-- they are not. (Not Hide: it shows the Items tab's one again itself, and resets its filter on every hide.)
local hiddenParent
local moved = {} -- [its button] = the parent it came from

local function MoveAway(button, parent, away)
    if not button or (moved[button] ~= nil) == away then return end
    if away then
        if not hiddenParent then
            hiddenParent = CreateFrame("Frame")
            hiddenParent:Hide()
        end
        moved[button] = parent
        button:SetParent(hiddenParent)
    else
        moved[button] = nil
        button:SetParent(parent)
    end
end

local function UpdateBetterWardrobe(usable)
    local ace = LibStub and LibStub("AceAddon-3.0", true)
    local addon = ace and ace:GetAddon("BetterWardrobe", true)
    if not addon then return end
    local content = frame.WardrobeCollection.TabContent
    MoveAway(addon.VendorColorFilterFrame, content.ItemsFrame, usable) -- (resets its filter itself)
    local filtering = false
    for _, tab in pairs({ content.BW_SetsFrame2 or false, content.BW_ExtraSetsFrame or false }) do
        local button = tab and tab.ColorFilterButton
        if button then
            if usable and not moved[button] and button.colorSwatch and button.colorSwatch:IsShown() then filtering = true end
            MoveAway(button, tab, usable)
        end
    end
    if filtering and addon.ResetVendorSetsColorFilter then addon:ResetVendorSetsColorFilter() end
end

-- Shown with the tab's search box: Blizzard hides that for weapon enchants and when you have no sets.
local function UpdateButtons()
    local usable = ns.db.colorSearch and not InGamepadMode() or false -- (the gamepad layout has no room for it)
    UpdateBetterWardrobe(usable)
    for _, entry in ipairs(tabs) do
        local button, tab = entry.button, entry.tab
        if button then
            button:SetShown(usable and tab.SearchBox:IsShown())
            if not entry.roomy and usable ~= (entry.shifted or false) and not InGamepadMode() then
                entry.shifted = usable
                tab.SearchBox:ClearAllPoints()
                tab.SearchBox:SetPoint("TOPRIGHT", tab.FilterButton, "TOPLEFT",
                    -SEARCH_GAP - (usable and SEARCH_SHIFT or 0), 1)
            end
            Paint(button, QueryColors(entry.kind))
            Bordered(button, query and 1 or 0.45, query and 0.82 or 0.42, query and 0 or 0.36)
            button.Clear:SetShown(query ~= nil)
        end
    end
end

---------------------------------------------------------------------------
-- "Nothing found" message
---------------------------------------------------------------------------

local EMPTY = {
    items = "No appearances you can use here have this color.",
    sets = "No sets you can use have this color.",
}

local function MessageText(kind)
    if query.type == "outfit" and not (outfits[kind] and outfits[kind].palette) then
        return "The outfit in the preview has no colors to match yet. Pick something for another slot first."
    end
    local text = EMPTY[kind] or "No sets listed here have this color."
    if query.type ~= "swatch" then text = text .. "\nA lower match closeness shows more (click the color button)." end
    return text
end

local function HasResults(provider)
    for _, group in provider:Enumerate() do
        for _, element in ipairs(group.elements or {}) do
            if not (element.appearanceInfo and element.appearanceInfo.isHideVisual) then return true end
        end
    end
    return false
end

local function UpdateMessages()
    for _, entry in ipairs(tabs) do
        local pc = entry.tab.PagedContent
        local empty = false
        if query and pc.dataProvider and entry.tab.SearchBox:IsVisible() then empty = not HasResults(pc.dataProvider) end
        if empty and not entry.message then
            local text = pc:CreateFontString(nil, "OVERLAY", "GameFontNormalMed2")
            text:SetPoint("LEFT", pc, "LEFT", 20, 30)
            text:SetPoint("RIGHT", pc, "RIGHT", -20, 30)
            entry.message = text
        end
        if empty then entry.message:SetText(MessageText(entry.kind)) end
        if entry.message then entry.message:SetShown(empty) end
    end
end

-- After the grids got new lists (coalesced: Blizzard refreshes them several times in a row).
local updateQueued = false
local function QueueUpdate()
    if updateQueued then return end
    updateQueued = true
    C_Timer.After(0, function()
        updateQueued = false
        UpdateMessages()
        if query and query.type == "outfit" then UpdateButtons() end -- its colors follow the slot
    end)
end

---------------------------------------------------------------------------
-- Choosing
---------------------------------------------------------------------------

-- In the Items tab "Match my outfit" follows the outfit: look again (next frame, when the preview is
-- dressed) after a change. Picking an appearance for the slot you are browsing changes nothing: that
-- slot is left out. The Sets tab keeps the colors it started with while it is open, else trying on a
-- set would reshuffle the list under the mouse.
local outfitQueued = false
local function CheckOutfit()
    outfitQueued = false
    if not (query and query.type == "outfit") then return end
    for _, entry in ipairs(tabs) do
        local kind, known = entry.kind, outfits[entry.kind]
        if known and not entry.tab:IsVisible() then
            outfits[kind], verdicts[kind] = nil, nil -- read again when the tab opens
        elseif known and kind == "items" then
            local _, key = ReadOutfit(known.slot)
            if key ~= known.key then
                ReadOutfitPalette(kind, known.slot)
                ns.Grid.Refresh()
            end
        end
    end
end

local watcher = CreateFrame("Frame")
watcher:SetScript("OnEvent", function()
    if outfitQueued then return end
    outfitQueued = true
    C_Timer.After(0, CheckOutfit)
end)
local OUTFIT_EVENTS = { "VIEWED_TRANSMOG_OUTFIT_CHANGED", "VIEWED_TRANSMOG_OUTFIT_SLOT_REFRESH", "PLAYER_EQUIPMENT_CHANGED" }

local UpdatePopup

local function SetQuery(new)
    if new and not query then
        local ok, reason = ColorData.Load()
        if not ok then
            ns.Print(reason)
            return
        end
    end
    query = new
    wipe(verdicts)
    wipe(outfits)
    watcher:UnregisterAllEvents()
    if new and new.type == "outfit" then
        for _, event in ipairs(OUTFIT_EVENTS) do pcall(watcher.RegisterEvent, watcher, event) end
    end
    if new and ns.Grid.IsActive(KEY) then ns.Grid.Refresh() else ns.Grid.SetActive(KEY, new ~= nil) end
    UpdateButtons()
    UpdateMessages()
    if UpdatePopup then UpdatePopup() end
end

local function Clear()
    if query then SetQuery(nil) end
end

local function SearchSwatch(swatch)
    SetQuery({ type = "swatch", key = swatch.key, share = swatch.share, name = swatch.name,
        rgb = { swatch.r, swatch.g, swatch.b } })
end

local function SearchShade(r, g, b)
    local L, u, v = ColorData.FromRGB(r, g, b)
    SetQuery({ type = "shade", palette = { L, u, v, 1 }, name = "Exact color", rgb = { r, g, b } })
end

local function SearchOutfit()
    SetQuery({ type = "outfit", name = "Match my outfit" })
end

-- get: returns the palette (called once the data is loaded).
local function SearchSimilar(get)
    local ok, reason = ColorData.Load()
    local palette = ok and get()
    if palette then
        SetQuery({ type = "similar", palette = palette, name = "Similar colors" })
    else
        ns.Print(reason or "No color data for this one yet. It may be too new.")
    end
end

---------------------------------------------------------------------------
-- Exact color: Blizzard's color picker
---------------------------------------------------------------------------

local function OpenColorPicker()
    if not (ColorPickerFrame and ColorPickerFrame.SetupColorPickerAndShow) then return end
    local ok, reason = ColorData.Load()
    if not ok then
        ns.Print(reason)
        return
    end
    local before = query
    local start = query and query.rgb or { 0.2, 0.4, 0.8 }
    local ready, queued, closed = false, false, false
    -- The picker reports every mouse move: search at most ten times a second.
    local function Changed()
        if not ready or queued then return end
        queued = true
        C_Timer.After(0.1, function()
            queued = false
            if not closed and frame:IsShown() then SearchShade(ColorPickerFrame:GetColorRGB()) end
        end)
    end
    ColorPickerFrame:SetupColorPickerAndShow({
        r = start[1], g = start[2], b = start[3],
        hasOpacity = false,
        swatchFunc = Changed,
        cancelFunc = function()
            closed = true
            if frame:IsShown() and query ~= before then SetQuery(before) end
        end,
    })
    ready = true
end

---------------------------------------------------------------------------
-- Popup: swatches and the other ways to search
---------------------------------------------------------------------------

local SWATCH, SWATCH_GAP, PER_ROW, PAD = 24, 4, 7, 12
local POPUP_W = PAD * 2 + PER_ROW * SWATCH + (PER_ROW - 1) * SWATCH_GAP

local function PopupButton(parent, text, onClick, tooltip)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(POPUP_W - PAD * 2, 22)
    button:SetText(text)
    button:SetScript("OnClick", onClick)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(text)
        GameTooltip:AddLine(tooltip, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)
    return button
end

local function OnCloseness(value)
    value = math.floor(value + 0.5)
    if value == ns.db.colorCloseness then return end
    ns.db.colorCloseness = value
    palettePopup.Closeness:SetText("Match closeness: " .. value)
    if query and query.type ~= "swatch" then
        wipe(verdicts)
        ns.Grid.Refresh()
    end
end

local function CreatePopup()
    local popup = CreateFrame("Frame", nil, frame, BackdropTemplateMixin and "BackdropTemplate" or nil)
    palettePopup = popup
    popup:Hide()
    popup:SetFrameStrata("DIALOG")
    popup:SetClampedToScreen(true)
    popup:EnableMouse(true)
    if popup.SetBackdrop then
        popup:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        popup:SetBackdropColor(0.06, 0.05, 0.05, 0.96)
        popup:SetBackdropBorderColor(0.6, 0.55, 0.45)
    end

    local title = popup:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", PAD, -10)
    title:SetText("Search by color")
    local y = -30

    popup.swatches = {}
    for i, swatch in ipairs(ColorData.SWATCHES) do
        local button = CreateFrame("Button", nil, popup)
        button:SetSize(SWATCH, SWATCH)
        local column, row = (i - 1) % PER_ROW, math.floor((i - 1) / PER_ROW)
        button:SetPoint("TOPLEFT", PAD + column * (SWATCH + SWATCH_GAP), y - row * (SWATCH + SWATCH_GAP))
        Bordered(button, 0.3, 0.28, 0.25)
        Paint(button, { { swatch.r, swatch.g, swatch.b } })
        button:SetScript("OnClick", function()
            if query and query.key == swatch.key then Clear() else SearchSwatch(swatch) end
        end)
        button:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(swatch.name)
            GameTooltip:Show()
        end)
        button:SetScript("OnLeave", GameTooltip_Hide)
        button.key = swatch.key
        popup.swatches[i] = button
    end
    y = y - math.ceil(#ColorData.SWATCHES / PER_ROW) * (SWATCH + SWATCH_GAP) - 6

    local function Add(region, height, x)
        region:SetPoint("TOPLEFT", PAD + (x or 0), y)
        y = y - height
    end
    Add(PopupButton(popup, "Match my outfit", SearchOutfit,
        "Show what goes with the colors of the outfit in the character preview. In the Items tab the slot you are picking for is left out."), 26)
    if ColorPickerFrame and ColorPickerFrame.SetupColorPickerAndShow then
        Add(PopupButton(popup, "Exact color...", OpenColorPicker, "Pick any shade with the color wheel."), 30)
    end

    popup.Closeness = popup:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    popup.Closeness:SetText("Match closeness: " .. ns.db.colorCloseness)
    Add(popup.Closeness, 14)
    local slider = CreateFrame("Slider", nil, popup, "MinimalSliderTemplate")
    slider:SetSize(POPUP_W - PAD * 2, 18)
    slider:SetMinMaxValues(1, 10)
    slider:SetValueStep(1)
    if slider.SetObeyStepOnDrag then slider:SetObeyStepOnDrag(true) end
    slider:SetValue(ns.db.colorCloseness)
    slider:SetScript("OnValueChanged", function(_, value) OnCloseness(value) end)
    slider:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Match closeness")
        GameTooltip:AddLine("Left: more results. Right: only close matches. For Match my outfit, Exact color and Find similar colors.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    slider:SetScript("OnLeave", GameTooltip_Hide)
    Add(slider, 26)

    popup.ClearButton = PopupButton(popup, "Clear color", Clear, "Show everything again. You can also right-click the color button.")
    Add(popup.ClearButton, 22)
    popup.Hint = popup:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    popup.Hint:SetWidth(POPUP_W - PAD * 2)
    popup.Hint:SetJustifyH("LEFT")
    popup.Hint:SetText("Tip: right-click an appearance or set to find similar colors.")
    y = y - 6
    Add(popup.Hint, 26)
    popup:SetSize(POPUP_W, -y + PAD - 2)

    -- Closes when you click anywhere else, except in the color picker it opened. Clicks on the color
    -- button are its own business (it toggles).
    popup:SetScript("OnShow", function(self) self:RegisterEvent("GLOBAL_MOUSE_DOWN") end)
    popup:SetScript("OnHide", function(self)
        self:UnregisterEvent("GLOBAL_MOUSE_DOWN")
        self:Hide() -- the window closed: do not come back with it
    end)
    popup:SetScript("OnEvent", function(self)
        if self:IsMouseOver() or (self.owner and self.owner:IsMouseOver()) then return end
        if ColorPickerFrame and ColorPickerFrame:IsShown() then return end
        self:Hide()
    end)
end

function UpdatePopup()
    if not palettePopup then return end
    for _, button in ipairs(palettePopup.swatches) do
        if query and query.key == button.key then
            Bordered(button, 1, 0.82, 0)
        else
            Bordered(button, 0.3, 0.28, 0.25)
        end
    end
    palettePopup.ClearButton:SetEnabled(query ~= nil)
end

local function TogglePopup(button)
    if palettePopup and palettePopup:IsShown() and palettePopup.owner == button then
        palettePopup:Hide()
        return
    end
    if not palettePopup then CreatePopup() end
    palettePopup.owner = button
    palettePopup:ClearAllPoints()
    palettePopup:SetPoint("TOPRIGHT", button, "BOTTOMRIGHT", 0, -4)
    UpdatePopup()
    palettePopup:Show()
end

---------------------------------------------------------------------------
-- Setup
---------------------------------------------------------------------------

local function CreateButton(entry)
    local tab = entry.tab
    local button = CreateFrame("Button", nil, tab)
    entry.button = button
    button:SetSize(BUTTON_SIZE, BUTTON_SIZE)
    button:SetPoint("RIGHT", tab.FilterButton, "LEFT", -GAP, 0)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    -- The small x Blizzard's Filter button also gets while a filter is on.
    local hasReset = C_XMLUtil and C_XMLUtil.GetTemplateInfo and C_XMLUtil.GetTemplateInfo("UIResetButtonTemplate")
    local clear = CreateFrame("Button", nil, button, hasReset and "UIResetButtonTemplate" or "UIPanelCloseButton")
    if not hasReset then clear:SetSize(18, 18) end
    clear:SetPoint("CENTER", button, "TOPRIGHT", -1, -1)
    clear:SetScript("OnClick", Clear)
    clear:Hide()
    button.Clear = clear

    button:SetScript("OnClick", function(self, mouseButton)
        GameTooltip_Hide()
        if mouseButton == "RightButton" then Clear() else TogglePopup(self) end
    end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Search by color")
        if query then
            GameTooltip:AddLine(query.name, 1, 1, 1)
            GameTooltip:AddLine("Right-click to clear", 0.5, 0.5, 0.5)
        end
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)
    tab.SearchBox:HookScript("OnShow", UpdateButtons)
    tab.SearchBox:HookScript("OnHide", UpdateButtons)
end

-- "Find similar colors" in Blizzard's own right-click menus. The items menu is shared with the
-- Collections window, so only add it to cards of the transmog window.
local function AddMenuEntries(itemsTab)
    if not (Menu and Menu.ModifyMenu) then return end
    Menu.ModifyMenu("MENU_WARDROBE_ITEMS_MODEL_FILTER", function(owner, root)
        if not ns.db.colorSearch or InGamepadMode() then return end
        if not (owner and owner.GetCollectionFrame and owner:GetCollectionFrame() == itemsTab) then return end
        local info = owner:GetAppearanceInfo()
        local visualID = info and info.visualID
        if not visualID then return end
        root:QueueSpacer()
        root:CreateButton("Find similar colors", function()
            SearchSimilar(function() return ColorData.Get(visualID) end)
        end)
    end)
    local function AddToSetMenu(owner, root)
        local element = owner and owner.elementData
        if not ns.db.colorSearch or InGamepadMode() or not (element and element.set) then return end
        local setID, sourceData, kind = element.set.setID, element.sourceData, "sets"
        for _, entry in ipairs(tabs) do
            if entry.tab == element.collectionFrame then kind = entry.kind end
        end
        root:CreateButton("Find similar colors", function()
            SearchSimilar(function() return SetPalette(kind, setID, sourceData) end)
        end)
    end
    Menu.ModifyMenu("MENU_TRANSMOG_SETS_MODEL_FILTER", AddToSetMenu)
    Menu.ModifyMenu("BW_MENU_TRANSMOG_SETS_MODEL_FILTER", AddToSetMenu) -- Better Wardrobe's set cards
end

local function AddTab(kind, tab, roomy)
    if not (tab and tab.PagedContent and tab.SearchBox and tab.FilterButton) then return end
    for _, entry in ipairs(tabs) do
        if entry.tab == tab then return end
    end
    local entry = { kind = kind, tab = tab, roomy = roomy }
    tabs[#tabs + 1] = entry
    CreateButton(entry)
    hooksecurefunc(tab.PagedContent, "SetDataProvider", function()
        if query then QueueUpdate() end
    end)
    return true
end

-- Its tabs are created about a second after login. They have room for a color button: for its own.
local function AddBetterWardrobeTabs()
    local tc = frame.WardrobeCollection.TabContent
    if AddTab("bwSets", tc.BW_SetsFrame2, true) then ns.Grid.Watch("bwSets", tc.BW_SetsFrame2) end
    if AddTab("bwExtraSets", tc.BW_ExtraSetsFrame, true) then ns.Grid.Watch("bwExtraSets", tc.BW_ExtraSetsFrame) end
end

-- The "Color search" setting changed.
function ns.UpdateColorSearch()
    if #tabs == 0 then return end
    if not ns.db.colorSearch then
        if palettePopup then palettePopup:Hide() end
        Clear()
    end
    UpdateButtons()
end

ns.OnTransmogLoaded(function(f)
    local tc = f.WardrobeCollection and f.WardrobeCollection.TabContent
    if not (tc and C_TransmogCollection and C_TransmogCollection.GetSourceInfo) then return end
    frame = f
    AddTab("items", tc.ItemsFrame)
    AddTab("sets", tc.SetsFrame)
    if #tabs == 0 then return end
    ns.Grid.Register(KEY, { filter = Filter })
    AddMenuEntries(tc.ItemsFrame)
    -- A new visit starts without a color.
    f:HookScript("OnHide", function()
        if palettePopup then palettePopup:Hide() end
        Clear()
        wipe(setPalettes)
        ColorData.Release()
    end)
    f:HookScript("OnShow", function()
        AddBetterWardrobeTabs()
        UpdateButtons()
    end)
    UpdateButtons()
end)
