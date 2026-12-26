-- BetterTransmog: Collections grid
-- The Items view of the Collections window's Appearances tab, with as many cards as fit, our page controls,
-- color search, armor types (ArmorTypes.lua) and (WoW Forever) "Show missing".
--
-- Blizzard's grid is 18 fixed cards that its own code fills page by page, with no way to add or filter any. So
-- this draws a grid of its own on top: cards of our own made from Blizzard's card template, with our own page
-- controls. Blizzard's tab stays in charge of everything else. It keeps its slot, weapon type, search, filters
-- and list; we read its list and redraw when it does (post-hooks). Blizzard's cards are moved off the screen and
-- its page controls are hidden while ours are on; both are put back when "Enhance the Collections window" is off.
--
-- One redraw at most per frame (`dirty`), and a card's model is only dressed again when it shows something else.
--
-- WOW FOREVER hides which appearances you are missing (see Missing.lua). Those come from our own list, with
-- info.sources, and must never reach Blizzard's functions that ask for an appearance's items: they raise an error.
-- So for them our cards have their own tooltip and clicks.
--
-- TAINT: post-hooks only, no fields written on Blizzard frames; the card frames are ours.

local _, ns = ...

local CollectionsGrid = {}
ns.CollectionsGrid = CollectionsGrid

local Collection = C_TransmogCollection

-- Blizzard's measures: 6 x 3 cards of 78 x 104 in a tab of 693 x 541.
local CARD_W, CARD_H, GAP_X, GAP_Y = 78, 104, 16, 24
local TOP, BOTTOM, SIDE = 94, 69, 40 -- kept free for the slot buttons, the page controls and the edges
local SLACK = 18                     -- Blizzard's rows leave this much free above the page controls
local PAGING_Y = 29
local OFF_SCREEN = 5000

local items, wardrobe        -- Blizzard's ItemsCollectionFrame, WardrobeCollectionFrame
local holder, area, paging   -- ours: over the whole tab, the block of cards, the page controls
local message
local cards = {}
local active = false
local columns, rows = 0, 0
local list = {}              -- what the pages show
local dirty, listDirty = false, true
local firstPage = false      -- go to the first page with the next redraw
local target                 -- visual ID to turn to (a clicked link, a new appearance)
local modelsStale = false    -- the character changed form: load the models again
local trackingStale = false
local pending = {}           -- [card] = "model" or "tooltip" while the client loads its item
local settingPage = false    -- the page controls are being updated by us, not by the player
local blizzardPoint          -- where Blizzard's first card (all others hang on it) belongs

local Redraw

---------------------------------------------------------------------------
-- When to redraw
---------------------------------------------------------------------------

local function OnUpdate()
    holder:SetScript("OnUpdate", nil)
    dirty = false
    Redraw()
end

-- newList: Blizzard's list or our filters changed. While the tab is hidden this waits until it shows.
local function MarkDirty(newList)
    if newList then listDirty = true end
    if dirty or not active then return end
    dirty = true
    holder:SetScript("OnUpdate", OnUpdate)
end

function CollectionsGrid.Refresh()
    if holder then MarkDirty(true) end
end

---------------------------------------------------------------------------
-- The list
---------------------------------------------------------------------------

local function ShowsMissing()
    return ns.AppearanceList ~= nil and ns.db.showMissingCollections
end

local function BuildList(location)
    local result = {}
    local illusion = location:IsIllusion()
    local byArmor = not illusion and ns.ArmorTypes.IsFiltering(location:GetSlotID())
    local function Add(info)
        if illusion or (not byArmor or ns.ArmorTypes.Keeps(info)) and ns.ColorSearch.KeepsJournalItem(info.visualID) then
            result[#result + 1] = info
        end
    end
    for _, info in ipairs(items:GetFilteredVisualsList() or {}) do
        -- (visual ID 0, and missing ones it can't tell the items of: how Forever lists what you don't have.)
        local usable = illusion or (info.visualID and info.visualID ~= 0 and (info.isCollected or not ns.AppearanceList))
        if usable then Add(info) end
    end
    if not illusion and ShowsMissing() then
        for _, info in ipairs(ns.Missing.ForCollections(items:GetActiveCategory(), location:GetSlotID(),
            Collection.GetClassFilter and Collection.GetClassFilter(), wardrobe.SearchBox)) do
            Add(info)
        end
    end
    return result
end

local function IndexOf(visuals, visualID)
    for i = 1, #visuals do
        if visuals[i].visualID == visualID then return i end
    end
end

---------------------------------------------------------------------------
-- Cards
---------------------------------------------------------------------------

local loader -- waits for item data, only while a card needs it
local function UpdateLoader()
    if not loader then
        if not next(pending) then return end
        loader = CreateFrame("Frame")
        loader:SetScript("OnEvent", function()
            for card, what in pairs(pending) do
                if what == "model" then card.dressed = nil end
            end
            wipe(pending)
            MarkDirty()
        end)
    end
    for _, event in ipairs({ "GET_ITEM_INFO_RECEIVED", "TRANSMOG_COLLECTION_ITEM_UPDATE" }) do
        if next(pending) then loader:RegisterEvent(event) else loader:UnregisterEvent(event) end
    end
end

local function GetItems() return items end

local function UnlistedTooltip(card)
    GameTooltip:SetOwner(card, "ANCHOR_RIGHT")
    local complete = ns.Missing.ItemTooltip(items, card.visualInfo)
    GameTooltip:Show()
    if not complete and not pending[card] then
        pending[card] = "tooltip"
        UpdateLoader()
    end
end

local function OnEnter(card)
    if not card.visualInfo then return end
    if card.visualInfo.sources then UnlistedTooltip(card) else card:OnEnter() end
end

local function OnMouseDown(card, button)
    local info = card.visualInfo
    if not info then return end
    if not info.sources then return card:OnMouseDown(button) end
    if IsModifiedClick("CHATLINK") then
        local source = Collection.GetAppearanceSourceInfo(info.sources[1])
        if source and source.itemLink then HandleModifiedItemClick(source.itemLink) end
    elseif IsModifiedClick("DRESSUP") and DressUpCollectionAppearance then
        DressUpCollectionAppearance(info.sources[1], items:GetTransmogLocation(), items:GetActiveCategory())
    end
end

-- Blizzard's right-click menu is only for collected appearances ("Find similar colors" is added to it in
-- ColorSearch.lua); the others get a small one of ours.
local function OnMouseUp(card, button)
    local info = card.visualInfo
    if not info then return end
    if info.isCollected then return card:OnMouseUp(button) end
    if button ~= "RightButton" or items:GetTransmogLocation():IsIllusion() or not ns.db.colorSearch then return end
    MenuUtil.CreateContextMenu(card, function(_, root) ns.ColorSearch.AddSimilarEntry(root, info.visualID) end)
end

-- Blizzard's tab under our grid also takes the wheel, to turn its own hidden pages, and is at the same level. So
-- everything of ours takes it too; of all these, only the one under the mouse gets each turn.
local function OnMouseWheel(_, delta)
    if active then paging:OnMouseWheel(delta) end
end

local function CatchWheel(frame)
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", OnMouseWheel)
end

local function CreateCard(index)
    local card = CreateFrame("DressUpModel", nil, holder, "WardrobeItemsModelTemplate")
    card.GetCollectionFrame = GetItems -- (Blizzard's asks its parent)
    card:SetScript("OnEnter", OnEnter)
    card:SetScript("OnMouseDown", OnMouseDown)
    card:SetScript("OnMouseUp", OnMouseUp)
    CatchWheel(card)
    cards[index] = card
    return card
end

local function HideCard(card)
    card:Hide()
    card.visualInfo, card.trackedVisual = nil, nil
    pending[card] = nil
end

local function PlaceCards()
    for i = 1, columns * rows do
        local card = cards[i] or CreateCard(i)
        local column, row = (i - 1) % columns, math.floor((i - 1) / columns)
        card:ClearAllPoints()
        card:SetPoint("TOPLEFT", area, "TOPLEFT", column * (CARD_W + GAP_X), -row * (CARD_H + GAP_Y))
    end
    for i = columns * rows + 1, #cards do HideCard(cards[i]) end
    area:SetSize(columns * (CARD_W + GAP_X) - GAP_X, rows * (CARD_H + GAP_Y) - GAP_Y)
end

-- How many cards fit, and where the block of them goes.
local function CountCards()
    local width, height = holder:GetSize()
    return math.max(1, math.floor((width - 2 * SIDE + GAP_X) / (CARD_W + GAP_X))),
        math.max(1, math.floor((height - TOP - BOTTOM + GAP_Y) / (CARD_H + GAP_Y)))
end

local function PlaceArea()
    local rest = holder:GetHeight() - TOP - BOTTOM - (rows * (CARD_H + GAP_Y) - GAP_Y)
    area:SetPoint("TOP", holder, "TOP", 0, -TOP - math.max(0, rest - SLACK) / 2)
end

-- Returns true when the number of cards changed.
local function Measure()
    local newColumns, newRows = CountCards()
    local changed = newColumns ~= columns or newRows ~= rows
    columns, rows = newColumns, newRows
    PlaceArea()
    return changed
end

-- Blizzard only swaps the clothes that differ when both slots are armor with the same setup; so do we.
local function SwapSetup(card, oldSlot, newSlot, old, new)
    local changedOldSlot = false
    for slot, equip in pairs(new.slots) do
        if equip ~= old.slots[slot] then
            if equip then
                card:TryOn(TransmogUtil.GetWardrobeModelSetupGearData(slot))
            else
                card:UndressSlot(C_PaperDollInfo.GetInventorySlotInfo(slot))
            end
            if slot == oldSlot then changedOldSlot = true end
        end
    end
    if not changedOldSlot then card:UndressSlot(C_PaperDollInfo.GetInventorySlotInfo(oldSlot)) end
    card.modelSetupData = new
end

-- Gets the card's model ready for a slot: the right body, dressed in what Blizzard wants around that slot.
-- false: the character can't be drawn yet (Blizzard redraws when it can).
local function PrepareModel(card, slot)
    if card.preparedSlot == slot then return true end
    local oldSlot = card.preparedSlot
    local old = oldSlot and TransmogUtil.GetWardrobeModelSetupData(oldSlot)
    local new = TransmogUtil.GetWardrobeModelSetupData(slot)
    card.dressed = nil
    if old and new and old.useTransmogChoices == new.useTransmogChoices
        and old.obeyHideInTransmogFlag == new.obeyHideInTransmogFlag
        and TransmogUtil.GetUseTransmogSkin(oldSlot) == TransmogUtil.GetUseTransmogSkin(slot) then
        SwapSetup(card, oldSlot, slot, old, new)
    else
        card.shouldUseNativeForm, card.modelSetupData = nil, nil -- never "still the same" (see its Reload)
        card:Reload(slot)
        if card.needsReload then
            card.preparedSlot = nil
            return false
        end
    end
    card.preparedSlot = slot
    return true
end

local function DropModel(card)
    card:SetKeepModelOnHide(false)
    card:ClearModel()
    card.preparedSlot, card.dressed, card.cameraID = nil, nil, nil
end

-- What all cards of this redraw have in common.
local function ReadView(location)
    local view = { location = location, slot = location:GetSlotName(), slotID = location:GetSlotID(),
        category = items:GetActiveCategory(), illusion = location:IsIllusion() }
    if view.illusion then
        view.weaponSource, view.weapon, view.weaponSubclass = items:GetWeaponInfoForEnchant()
        view.camera = view.weaponSource and Collection.GetAppearanceCameraIDBySource(view.weaponSource)
    else
        local _, isWeapon = Collection.GetCategoryInfo(view.category)
        view.armor = not isWeapon
        view.cameraVariation = TransmogUtil.GetCameraVariation(location)
    end
    return view
end

local function CameraFor(view, info)
    if view.illusion then return view.camera end
    if info.sources then return Collection.GetAppearanceCameraIDBySource(info.sources[1], view.cameraVariation) end
    return Collection.GetAppearanceCameraID(info.visualID, view.cameraVariation)
end

local function Dress(card, view, info, shown)
    local chosen = not info.sources and items:GetChosenVisualSource(info.visualID) or 0
    local key = ("%s:%s:%s:%s:%s"):format(tostring(view.category), info.visualID, chosen, tostring(view.weapon), tostring(shown))
    if card.dressed == key then return end
    card.dressed = key
    pending[card] = nil
    if not shown then
        if view.armor then card:UndressSlot(view.slotID) else card:ClearModel() end
    elseif view.armor then
        local sourceID = info.sources and info.sources[1] or items:GetAnAppearanceSourceFromVisual(info.visualID, nil)
        local waiting = Enum.ItemTryOnReason and Enum.ItemTryOnReason.DataPending or 3
        if card:TryOn(sourceID) == waiting then pending[card] = "model" end
    elseif view.illusion then
        if view.weapon then card:SetItemAppearance(view.weapon, info.visualID, view.weaponSubclass) end
    else
        card:SetItemAppearance(info.visualID)
    end
end

local function UpdateTracking(card, info)
    if card.trackedVisual ~= info.visualID or trackingStale then
        card.trackedVisual = info.visualID
        if info.sources then
            card:ClearTrackables()
            card:UpdateTrackingCheckmark()
        else
            card:UpdateContentTracking()
        end
    end
    card:UpdateTrackingDisabledOverlay()
end

local function FillCard(card, view, info)
    card:Show()
    if not PrepareModel(card, view.slot) then return HideCard(card) end
    card.visualInfo = info

    local camera = CameraFor(view, info)
    if camera and camera ~= card.cameraID then
        Model_ApplyUICamera(card, camera)
        card.cameraID = camera
    end
    local shown = view.illusion or info.canDisplayOnPlayer or false
    Dress(card, view, info, shown)
    if card.UpdateContentTracking then UpdateTracking(card, info) end

    card.Border:SetAtlas(not info.isCollected and "transmog-wardrobe-border-uncollected"
        or not info.isUsable and "transmog-wardrobe-border-unusable" or "transmog-wardrobe-border-collected")
    local isNew = Collection.IsNewAppearance(info.visualID)
    card.NewString:SetShown(isNew)
    card.NewGlow:SetShown(isNew)
    card.Favorite.Icon:SetShown(info.isFavorite)
    local invalid = not shown or items.slotAllowed == false
    card.SlotInvalidTexture:SetShown(invalid)
    card:SetDesaturated(invalid)
    if GameTooltip:GetOwner() == card then OnEnter(card) end
end

---------------------------------------------------------------------------
-- Redraw
---------------------------------------------------------------------------

-- The first card in view stays in view when the number of cards changes.
local function PageAfterMeasuring()
    local page, oldSize = paging:GetCurrentPage(), columns * rows
    if not Measure() then return page end
    PlaceCards()
    if oldSize == 0 then return page end
    return math.floor((page - 1) * oldSize / (columns * rows)) + 1
end

local function UpdateMessage(view)
    local text = #list == 0 and (ns.ColorSearch.GetEmptyText("journalItems")
        or not view.illusion and ns.ArmorTypes.IsFiltering(view.slotID) and "No appearances of the chosen armor types here.")
    if text and not message then
        message = holder:CreateFontString(nil, "OVERLAY", "GameFontNormalMed2")
        message:SetPoint("CENTER", holder, "CENTER", 0, 20)
        message:SetWidth(420)
    end
    if message then
        message:SetText(text or "")
        message:SetShown(text and true or false)
    end
end

function Redraw()
    local location = items:GetTransmogLocation()
    if not (location and items:GetFilteredVisualsList()) then return end
    if not location:IsIllusion() and not items:GetActiveCategory() then
        list, listDirty = {}, true
        for i = 1, #cards do HideCard(cards[i]) end
        return
    end
    local page = PageAfterMeasuring()
    if modelsStale then
        modelsStale = false
        for i = 1, #cards do cards[i].preparedSlot, cards[i].dressed = nil, nil end
    end
    if listDirty then
        list = BuildList(location)
        listDirty = false
    end

    if target then
        local index = IndexOf(list, target)
        if not index and IndexOf(items:GetFilteredVisualsList(), target) then
            -- It has another color or armor type than the one asked for: show everything again.
            local cleared = ns.ArmorTypes.Clear()
            if ns.ColorSearch.Clear() or cleared then return MarkDirty(true) end
        end
        if index then
            page = math.ceil(index / (columns * rows))
            target = nil
        elseif firstPage then
            page = 1
        end
    elseif firstPage then
        page = 1
    end
    firstPage = false
    settingPage = true
    paging:SetMaxPages(math.ceil(#list / (columns * rows)))
    paging:SetCurrentPage(page)
    settingPage = false

    local view = ReadView(location)
    local offset = (paging:GetCurrentPage() - 1) * columns * rows
    for i = 1, columns * rows do
        local info = list[offset + i]
        if info then FillCard(cards[i], view, info) else HideCard(cards[i]) end
    end
    trackingStale = false
    UpdateMessage(view)
    ns.ArmorTypes.Update(not view.illusion and view.slotID or nil)
    UpdateLoader()
    ns.ColorSearch.OnJournalRedrawn()
end

---------------------------------------------------------------------------
-- Following Blizzard
---------------------------------------------------------------------------

-- Blizzard went to the first page, or to the page of an appearance to show.
local function OnResetPage()
    firstPage = true
    local page, size = items.PagingFrame:GetCurrentPage(), items.PAGE_SIZE
    local visuals = items:GetFilteredVisualsList()
    if page > 1 and size and visuals then
        local first = visuals[(page - 1) * size + 1]
        target = first and first.visualID
        local latest = Collection.GetLatestAppearance and Collection.GetLatestAppearance()
        for i = (page - 1) * size + 1, math.min(page * size, #visuals) do
            if visuals[i].visualID == latest then target = latest end
        end
    end
    MarkDirty()
end

-- A link was clicked, or "show this appearance" somewhere else in the game.
local function OnGoToSource(_, sourceID, location)
    if not (sourceID and location) then return end
    if location:IsIllusion() then
        local info = Collection.GetIllusionInfo(sourceID)
        target = info and info.visualID
    else
        local info = Collection.GetAppearanceSourceInfo(sourceID)
        target = info and info.itemAppearanceID
    end
    MarkDirty()
end

local function RefreshCameras()
    if not (active and holder:IsVisible()) then return end
    for i = 1, #cards do
        local card = cards[i]
        if card:IsShown() then
            card:RefreshCamera()
            if card.cameraID then Model_ApplyUICamera(card, card.cameraID) end
        end
    end
end

local function HookBlizzard()
    hooksecurefunc(items, "UpdateItems", function() MarkDirty() end)
    hooksecurefunc(items, "RefreshVisualsList", function() MarkDirty(true) end)
    hooksecurefunc(items, "ResetPage", OnResetPage)
    hooksecurefunc(items, "GoToSourceID", OnGoToSource)
    hooksecurefunc(items, "RefreshCameras", RefreshCameras)
    hooksecurefunc(items, "ChangeModelsSlot", function(_, _, oldLocation)
        if not oldLocation then modelsStale = true end -- (not another slot: the character itself changed)
        MarkDirty()
    end)
    if ns.AppearanceList and wardrobe.InitItemsFilterButtonSetupMenu then
        hooksecurefunc(wardrobe, "InitItemsFilterButtonSetupMenu", function(_, _, root)
            if not active then return end
            root:CreateDivider()
            local box = root:CreateCheckbox("Show missing", function() return ns.db.showMissingCollections end, function()
                ns.db.showMissingCollections = not ns.db.showMissingCollections
                CollectionsGrid.Refresh()
            end)
            box:SetTooltip(function(tip)
                tip:SetText("Show missing")
                tip:AddLine("Also list the appearances you have not collected, after your own.", 1, 1, 1, true)
            end)
        end)
    end
end

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------

local function OnHolderEvent(_, event)
    if event == "MODIFIER_STATE_CHANGED" then
        for i = 1, #cards do
            if cards[i]:IsShown() and cards[i].UpdateTrackingDisabledOverlay then cards[i]:UpdateTrackingDisabledOverlay() end
        end
    else -- item data or tracking changed
        trackingStale = true
        MarkDirty()
    end
end

local HOLDER_EVENTS = { "MODIFIER_STATE_CHANGED", "TRANSMOG_COLLECTION_ITEM_UPDATE", "CONTENT_TRACKING_UPDATE" }

local function Build()
    holder = CreateFrame("Frame", nil, items)
    holder:Hide()
    holder:SetAllPoints()
    holder:SetFrameLevel(items:GetFrameLevel()) -- not above Blizzard's dropdown and slot buttons
    CatchWheel(holder)
    area = CreateFrame("Frame", nil, holder)
    area:SetSize(1, 1)
    CatchWheel(area)
    items:HookScript("OnMouseWheel", OnMouseWheel)

    paging = CreateFrame("Frame", nil, holder, "PagingControlsHorizontalTemplate")
    holder.PagingControls = paging
    paging:SetPoint("BOTTOM", holder, "BOTTOM", 0, PAGING_Y)
    paging:SetFrameLevel(items:GetFrameLevel() + 5)
    local sound = SOUNDKIT and SOUNDKIT.UI_TRANSMOG_PAGE_TURN
    paging.nextPageSound, paging.prevPageSound = sound, sound
    holder.OnPageChanged = function() -- (called by the page controls)
        if settingPage then return end
        target = nil
        MarkDirty()
    end
    ns.PageSelect.Build(holder)
    ns.ArmorTypes.Attach(holder, function()
        firstPage, target = true, nil
        MarkDirty(true)
    end)

    holder:SetScript("OnSizeChanged", function()
        local width, height = holder:GetSize()
        if columns == 0 or width <= 0 or height <= 0 then return end
        local newColumns, newRows = CountCards()
        if newColumns ~= columns or newRows ~= rows then MarkDirty() else PlaceArea() end
    end)
    holder:SetScript("OnShow", function()
        for _, event in ipairs(HOLDER_EVENTS) do pcall(holder.RegisterEvent, holder, event) end
        listDirty, trackingStale = true, true
        MarkDirty()
    end)
    holder:SetScript("OnHide", function()
        holder:UnregisterAllEvents()
        for i = 1, #cards do
            HideCard(cards[i])
            DropModel(cards[i]) -- like Blizzard: no character models in memory while the window is closed
        end
        list, target = {}, nil
        UpdateLoader()
    end)
    holder:SetScript("OnEvent", OnHolderEvent)
    HookBlizzard()
end

-- Everything we use; a client without it keeps Blizzard's grid.
local function IsSupported()
    if not (items and items.Models and items.Models[1] and items.PagingFrame and Collection) then return false end
    for _, method in ipairs({ "UpdateItems", "RefreshVisualsList", "GetFilteredVisualsList", "ResetPage", "GoToSourceID",
        "RefreshCameras", "ChangeModelsSlot", "GetTransmogLocation", "GetActiveCategory", "GetWeaponInfoForEnchant",
        "GetChosenVisualSource", "GetAnAppearanceSourceFromVisual" }) do
        if not items[method] then return false end
    end
    local info = C_XMLUtil and C_XMLUtil.GetTemplateInfo
    return Model_ApplyUICamera ~= nil and TransmogUtil ~= nil and TransmogUtil.GetWardrobeModelSetupData ~= nil
        and (not info or (info("WardrobeItemsModelTemplate") ~= nil and info("PagingControlsHorizontalTemplate") ~= nil))
end

function CollectionsGrid.IsActive() return active end

function CollectionsGrid.SetActive(on)
    on = on and true or false
    if on == active or not items then return end
    if on and not holder then
        if not IsSupported() then
            items = nil
            return
        end
        Build()
    end
    active = on
    local first = items.Models[1]
    if on then
        blizzardPoint = { first:GetPoint(1) }
        first:ClearAllPoints()
        first:SetPoint("TOP", items, "TOP", blizzardPoint[4], OFF_SCREEN)
        items.PagingFrame:Hide()
        holder:Show()
        if holder:IsVisible() then MarkDirty(true) end
    else
        holder:SetScript("OnUpdate", nil)
        dirty = false
        holder:Hide()
        first:ClearAllPoints()
        first:SetPoint(unpack(blizzardPoint, 1, 5))
        items.PagingFrame:Show()
    end
    ns.UpdateColorSearch()
end

ns.OnAddOnLoaded(ns.Compat.COLLECTIONS_ADDON, function()
    wardrobe = WardrobeCollectionFrame
    items = wardrobe and wardrobe.ItemsCollectionFrame
end)
