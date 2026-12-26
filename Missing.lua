-- BetterTransmog: Missing appearances
--   * "Show missing" in the Filter menu of the Items and Sets tabs: also list what you have not collected,
--     dimmed, after your own. Clicking one only previews it on the character model.
--   * Counts: "Head: 42 / 310 collected" on the Items tab, "3/8" on each set card.
--
-- NEVER PENDING: a missing appearance must not get into the outfit. Two things make sure of that:
--   * Its cards come from our own pool (own template key, Blizzard's card template) with our own click
--     handler, which only dresses the preview's model.
--   * Blizzard also walks the grid's elements (arrow keys, "go to the selected appearance") and selects
--     element.appearanceInfo. On our item elements that is a stand-in: the last collected appearance in
--     the list. The missing one is in element.real, which is what our cards and Grid.lua's filters use.
--
-- The client leaves uncollected appearances out while its "uncollected" filter is off. That filter is
-- shared with the Collections window, so it is only changed while the Items tab shows missing
-- appearances, and put back after.
--
-- WoW FOREVER hides which appearances you are missing: its list has most of them as visual ID 0, or not at
-- all. It does answer for a single one, so there ForeverAppearances.lua brings the IDs ("unlisted" below) and
-- the client says whether you have them. For those Blizzard's card can't be used as it is: it asks for the
-- appearance's items, which the client doesn't give either, and raises an error.
--
-- TAINT: post-hooks only, no fields written on Blizzard frames. Called on Blizzard objects: the grid's
-- SetElementTemplateData (with a copy of its templates plus ours), model methods of the preview's
-- actor, and SetShown on the Sets tab's filter / search / "no sets" text.

local _, ns = ...

local Missing = {}
ns.Missing = Missing

local Collection, Sets = C_TransmogCollection, C_TransmogSets

local ITEMS, SETS = "missingItems", "missingSets" -- ns.Grid feature keys, also our template keys
local DIM_ITEM, DIM_SET = 0.55, 0.35              -- (set cards are already dimmed by Blizzard's incomplete look)
local TOOLTIP_SOURCES = 8                         -- most items listed in a tooltip

local preview, itemsTab, setsTab -- Blizzard's CharacterPreview, ItemsFrame, SetsFrame

local function None()
    return Constants and Constants.Transmog and Constants.Transmog.NoTransmogID or 0
end

---------------------------------------------------------------------------
-- Where an item comes from
---------------------------------------------------------------------------

local function ListText(list)
    return type(list) == "table" and list[1] and table.concat(list, PLAYER_LIST_DELIMITER or ", ") or nil
end

-- "Boss Drop: Onyxia (Onyxia's Lair)", "Quest", "Vendor"... in the client's language.
local function SourceText(source)
    local kind = source.sourceType
    if kind and kind == TRANSMOG_SOURCE_BOSS_DROP and Collection.GetAppearanceSourceDrops then
        local drops = Collection.GetAppearanceSourceDrops(source.sourceID)
        local drop = drops and drops[1]
        if drop and WARDROBE_TOOLTIP_ENCOUNTER_SOURCE and WARDROBE_TOOLTIP_BOSS_DROP_FORMAT then
            local place = WARDROBE_TOOLTIP_ENCOUNTER_SOURCE:format(drop.encounter or "", drop.instance or "")
            if #drops > 1 then return WARDROBE_TOOLTIP_BOSS_DROP_FORMAT:format(place) .. " +" .. (#drops - 1) end
            local difficulties = ListText(drop.difficulties)
            if difficulties and WARDROBE_TOOLTIP_BOSS_DROP_FORMAT_WITH_DIFFICULTIES then
                return WARDROBE_TOOLTIP_BOSS_DROP_FORMAT_WITH_DIFFICULTIES:format(place, difficulties)
            end
            return WARDROBE_TOOLTIP_BOSS_DROP_FORMAT:format(place)
        end
    end
    return kind and _G["TRANSMOG_SOURCE_" .. kind] or "Unknown source"
end

-- Item name in its quality color; the second value is false while the client still loads the item.
local function SourceName(source)
    if not source.name then return RETRIEVING_ITEM_INFO or "...", false end
    local data = source.quality and ColorManager and ColorManager.GetColorDataForItemQuality
        and ColorManager.GetColorDataForItemQuality(source.quality)
    if data and data.color then return data.color:WrapTextInColorCode(source.name), true end
    return source.name, true
end

-- (The client leaves name and quality out until it has loaded the item; asking for the item loads it.)
local function SourceInfo(sourceID)
    local info = Collection.GetSourceInfo(sourceID)
    if info and not info.name and info.itemID and C_Item and C_Item.GetItemInfo then
        local name, _, quality = C_Item.GetItemInfo(info.itemID)
        info.name, info.quality = name, info.quality or quality
    end
    return info
end

-- The items that give an appearance, best first (Blizzard's order).
local function ItemSources(tab, appearance)
    if appearance.sources then
        local sources = {}
        for _, sourceID in ipairs(appearance.sources) do sources[#sources + 1] = SourceInfo(sourceID) end
        return sources
    end
    local location, category = tab:GetTransmogLocation(), tab:GetActiveCategory()
    local sources = location and category
        and Collection.GetAppearanceSources(appearance.visualID, category, location:GetData()) or {}
    if #sources > 1 then CollectionWardrobeUtil.SortSources(sources) end
    return sources
end

---------------------------------------------------------------------------
-- Preview a missing appearance or set on the character
---------------------------------------------------------------------------
-- Only the model is dressed; the outfit does not know about it. What the model wore is remembered and
-- put back when the preview ends: clicked again, another choice made, or Blizzard dressing the model
-- for the outfit (RefreshSlots, which itself puts back the slots the outfit has something in).

local LAST_SLOT = 19
local MAIN_HAND, OFF_HAND, RANGED = 16, 17, 18
local IS_WEAPON = { [MAIN_HAND] = true, [OFF_HAND] = true, [RANGED] = true }

local current -- { key, actor, before = { [slot] = info }, dressed = { [slot] = info or false },
              -- put, describe, waiting, unnamed }
local banner

local function IsEmpty(info)
    return info == nil or (info.appearanceID == None() and info.secondaryAppearanceID == None()
        and info.illusionID == None())
end

local function SameInfo(a, b)
    if IsEmpty(a) or IsEmpty(b) then return IsEmpty(a) and IsEmpty(b) end
    return a.appearanceID == b.appearanceID and a.secondaryAppearanceID == b.secondaryAppearanceID
        and a.illusionID == b.illusionID
end

local function ReadModel(actor)
    local worn = {}
    for slot = 1, LAST_SLOT do worn[slot] = actor:GetItemTransmogInfo(slot) end
    return worn
end

local function WeaponCategory(sourceID)
    local get = C_TransmogOutfitInfo.GetItemModifiedAppearanceEffectiveCategory
    return get and sourceID ~= None() and get(sourceID) or nil
end

-- How the outfit carries the weapon in this slot (back, hip...), as Blizzard sets it after dressing.
local function UpdateSheathe(actor, slot, reset)
    local Category = Enum.TransmogOutfitSlotOptionSheatheCategory
    if not (IS_WEAPON[slot] and actor.SetSheathedCategory and Category) then return end
    local category = Category.Default
    if not reset then
        local outfitSlot = C_TransmogOutfitInfo.GetTransmogOutfitSlotFromInventorySlot(slot - 1)
        local slotFrame = outfitSlot and preview:GetSlotFrame(outfitSlot, Enum.TransmogType.Appearance)
        local info = slotFrame and slotFrame:GetSlotInfo()
        category = info and info.sheatheCategory or category
    end
    actor:SetSheathedCategory(slot, category)
end

local function PutOn(actor, slot, info)
    UpdateSheathe(actor, slot, true)
    local result
    if IsEmpty(info) then
        actor:UndressSlot(slot)
    else
        -- Ranged weapons go on without a slot, like Blizzard does it.
        local category = IS_WEAPON[slot] and WeaponCategory(info.appearanceID)
        local ranged = slot == RANGED or (category and TransmogUtil.IsCategoryRangedWeapon(category))
        result = actor:SetItemTransmogInfo(info, not ranged and slot or nil)
    end
    UpdateSheathe(actor, slot)
    return result
end

-- The actor may have been replaced, or its model reloaded, since.
local function CurrentActor()
    local actor = preview.ModelScene and preview.ModelScene:GetPlayerActor()
    return actor and current and actor == current.actor and actor or nil
end

local function RestoreModel()
    local actor = CurrentActor()
    if not actor then return end
    local before, worn = current.before, ReadModel(actor)
    for slot = 1, LAST_SLOT do
        if not IS_WEAPON[slot] and not SameInfo(before[slot], worn[slot]) then PutOn(actor, slot, before[slot]) end
    end
    -- Weapons affect each other (a two-hander takes both hands): put back all of them, main hand after
    -- off hand like Blizzard.
    if not (SameInfo(before[MAIN_HAND], worn[MAIN_HAND]) and SameInfo(before[OFF_HAND], worn[OFF_HAND])
        and SameInfo(before[RANGED], worn[RANGED])) then
        PutOn(actor, MAIN_HAND, nil)
        PutOn(actor, OFF_HAND, before[OFF_HAND])
        if not IsEmpty(before[MAIN_HAND]) then PutOn(actor, MAIN_HAND, before[MAIN_HAND]) end
        if not IsEmpty(before[RANGED]) then PutOn(actor, RANGED, before[RANGED]) end
    end
end

-- Blizzard has just dressed the model for the outfit. Slots the outfit has nothing in are left alone by
-- it, so they may still show the preview.
local function RestoreLeftovers()
    local actor = CurrentActor()
    if not actor then return end
    for slot = LAST_SLOT, 1, -1 do -- (off hand before main hand)
        local info = current.dressed[slot]
        if info ~= nil and SameInfo(actor:GetItemTransmogInfo(slot), info or nil) then
            PutOn(actor, slot, current.before[slot])
        end
    end
end

local loader -- waits for item data: the preview, its banner and the tooltip in view
local tooltipCard
local undressed = {} -- [card] = true: unlisted cards whose item is still loading

local function UpdateLoader()
    local wanted = tooltipCard ~= nil or next(undressed) ~= nil or (current ~= nil and (current.waiting or current.unnamed))
    if wanted and not loader then
        loader = CreateFrame("Frame")
        loader:SetScript("OnEvent", function() Missing.OnItemData() end)
    end
    if loader then
        if wanted then
            loader:RegisterEvent("TRANSMOG_COLLECTION_ITEM_UPDATE")
            loader:RegisterEvent("GET_ITEM_INFO_RECEIVED")
        else
            loader:UnregisterEvent("TRANSMOG_COLLECTION_ITEM_UPDATE")
            loader:UnregisterEvent("GET_ITEM_INFO_RECEIVED")
        end
    end
end

local dims = setmetatable({}, { __mode = "k" }) -- [card] = { texture, key }

-- The previewed card is not dimmed.
local function UpdateDims()
    for _, dim in pairs(dims) do dim.texture:SetShown(not (current and current.key == dim.key)) end
end

local function UpdateBanner()
    if not current then
        if banner then banner:Hide() end
        return
    end
    if not banner then
        banner = CreateFrame("Button", nil, preview)
        banner:SetFrameLevel(preview:GetFrameLevel() + 50) -- above the model scene, which eats clicks
        if preview.BottomSlots then
            banner:SetPoint("BOTTOM", preview.BottomSlots, "TOP", 0, 14)
        else
            banner:SetPoint("BOTTOM", preview, "BOTTOM", 0, 125)
        end
        local background = banner:CreateTexture(nil, "BACKGROUND")
        background:SetAllPoints()
        background:SetColorTexture(0, 0, 0, 0.7)
        banner.Title = banner:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        banner.Title:SetPoint("TOP", 0, -6)
        banner.Detail = banner:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        banner.Detail:SetPoint("TOP", banner.Title, "BOTTOM", 0, -3)
        banner.Hint = banner:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        banner.Hint:SetPoint("TOP", banner.Detail, "BOTTOM", 0, -3)
        banner.Hint:SetText("Preview only. Click here to go back to your outfit.")
        banner:SetScript("OnClick", function() Missing.EndPreview() end)
    end
    local title, detail, complete = current.describe()
    current.unnamed = not complete
    local width = math.min(preview:GetWidth() - 170, 420) -- between the slot columns
    banner.Title:SetWidth(width - 16)
    banner.Detail:SetWidth(width - 16)
    banner.Hint:SetWidth(width - 16)
    banner.Title:SetText(title)
    banner.Detail:SetText(detail)
    banner:SetSize(width, banner.Title:GetStringHeight() + banner.Detail:GetStringHeight()
        + banner.Hint:GetStringHeight() + 18)
    banner:Show()
end

-- keepModel: Blizzard has just dressed the model itself.
function Missing.EndPreview(keepModel)
    if not current then return end
    if keepModel then RestoreLeftovers() else RestoreModel() end
    current = nil
    UpdateBanner()
    UpdateDims()
    UpdateLoader()
end

local function DressPreview()
    local actor = CurrentActor()
    if not actor then return end
    local reason = Enum.ItemTryOnReason and Enum.ItemTryOnReason.DataPending or 3
    current.waiting = current.put(actor, reason) and true or false
    local worn = ReadModel(actor)
    current.dressed = {}
    for slot = 1, LAST_SLOT do
        if not SameInfo(worn[slot], current.before[slot]) then current.dressed[slot] = worn[slot] or false end
    end
end

-- key: what is previewed (clicking it again ends the preview); put(actor, DATA_PENDING): dresses the
-- actor, returns true while item data is missing; describe(): banner title, detail, all names known.
local function StartPreview(key, put, describe)
    local again = current and current.key == key
    Missing.EndPreview()
    if PlaySound and SOUNDKIT and SOUNDKIT.UI_TRANSMOG_ITEM_CLICK then PlaySound(SOUNDKIT.UI_TRANSMOG_ITEM_CLICK) end
    if again then return end
    local actor = preview.ModelScene and preview.ModelScene:GetPlayerActor()
    if not actor then return end
    current = { key = key, actor = actor, before = ReadModel(actor), dressed = {}, put = put, describe = describe }
    DressPreview()
    UpdateBanner()
    UpdateDims()
    UpdateLoader()
end

-- The appearance for the slot it is listed for, next to what else the model wears there.
local function PreviewItem(card)
    local tab, info = card.elementData.collectionFrame, card.elementData.appearanceInfo
    local location = tab:GetTransmogLocation()
    local slot = location and location:GetSlotID()
    if not slot then return end

    if location:IsIllusion() then
        local fallback = C_TransmogOutfitInfo.GetIllusionDefaultIMAIDForCollectionType
        local category = tab:GetActiveCategory()
        StartPreview("illusion" .. info.sourceID, function(actor, DATA_PENDING)
            local worn = actor:GetItemTransmogInfo(slot)
            local weapon = worn and worn.appearanceID or None()
            if weapon == None() or not TransmogUtil.CanEnchantSource(weapon) then
                weapon = fallback and fallback(category) or None()
            end
            if weapon == None() then return false end
            local look = ItemUtil.CreateItemTransmogInfo(weapon, worn and worn.secondaryAppearanceID or None(), info.sourceID)
            return PutOn(actor, slot, look) == DATA_PENDING
        end, function()
            local name, _, source = Collection.GetIllusionStrings(info.sourceID)
            return name or "", source or "", true
        end)
        return
    end

    local source = ItemSources(tab, info)[1]
    if not source then return end
    local sourceID = source.sourceID
    local secondary = location:IsSecondary()
    local slotData = tab:GetSelectedSlotCallback()
    local option = slotData and slotData.currentOptionInfo and slotData.currentOptionInfo.type
    local split = secondary or (option ~= nil and C_TransmogOutfitInfo.GetSecondarySlotState ~= nil
        and C_TransmogOutfitInfo.GetSecondarySlotState(location:GetSlot(), option))
    StartPreview("item" .. info.visualID .. ":" .. slot .. (secondary and "b" or ""), function(actor, DATA_PENDING)
        local worn = actor:GetItemTransmogInfo(slot)
        local first, second, illusion = sourceID, None(), None()
        if secondary then
            first, second = worn and worn.appearanceID or None(), sourceID
            if first == None() then first = sourceID end
        elseif worn then
            if split then second = worn.secondaryAppearanceID end -- the other shoulder keeps its look
            if IS_WEAPON[slot] then illusion = worn.illusionID end
        end
        local look = ItemUtil.CreateItemTransmogInfo(first, second, illusion)
        if slot == MAIN_HAND then
            local category = WeaponCategory(sourceID)
            look:ConfigureSecondaryForMainHand(category ~= nil and TransmogUtil.IsCategoryLegionArtifact(category))
        end
        return PutOn(actor, slot, look) == DATA_PENDING
    end, function()
        local latest = SourceInfo(sourceID) or source
        local name, known = SourceName(latest)
        return name, SourceText(latest), known
    end)
end

local function PreviewSet(card)
    local set, data = card.elementData.set, card.elementData.sourceData
    StartPreview("set" .. set.setID, function(actor, DATA_PENDING)
        local waiting = false
        for _, piece in ipairs(data.primaryAppearances) do
            if actor:TryOn(piece.appearanceID) == DATA_PENDING then waiting = true end
        end
        return waiting
    end, function()
        return set.name or "", set.label or set.description or "", true
    end)
end

function Missing.OnItemData()
    if current then
        if current.waiting then DressPreview() end
        if current.unnamed then UpdateBanner() end
    end
    if tooltipCard then Missing.ShowTooltip(tooltipCard) end
    if next(undressed) then
        local cards = undressed
        undressed = {}
        for card in pairs(cards) do
            if card.elementData and card:IsShown() then card:UpdateItem() end -- (puts itself back if still loading)
        end
    end
    UpdateLoader()
end

---------------------------------------------------------------------------
-- Tooltips
---------------------------------------------------------------------------
-- (Blizzard's appearance tooltip promises Tab to go through the items, which its transmog window doesn't
-- do, and it shows where only the first item drops.)

local HINT = "Click to preview it on your character."

local function ItemTooltip(tab, info)
    if tab:GetTransmogLocation():IsIllusion() then
        local name, _, source = Collection.GetIllusionStrings(info.sourceID)
        GameTooltip:SetText(name or "")
        GameTooltip:AddLine(NOT_COLLECTED or "Not collected", 0.6, 0.6, 0.6)
        if source and source ~= "" then GameTooltip:AddLine(source, 1, 1, 1, true) end
        return true
    end
    local sources, complete = ItemSources(tab, info), true
    GameTooltip:SetText(sources[1] and SourceName(sources[1]) or NOT_COLLECTED or "Not collected")
    if sources[1] then GameTooltip:AddLine(NOT_COLLECTED or "Not collected", 0.6, 0.6, 0.6) end
    if #sources == 1 then
        GameTooltip:AddLine(SourceText(sources[1]), 1, 1, 1, true)
        complete = sources[1].name ~= nil
    elseif #sources > 1 then
        for i = 1, math.min(#sources, TOOLTIP_SOURCES) do
            local name, known = SourceName(sources[i])
            complete = complete and known
            GameTooltip:AddDoubleLine(name, SourceText(sources[i]), 1, 1, 1, 1, 1, 1)
        end
        if #sources > TOOLTIP_SOURCES then
            GameTooltip:AddLine(("...and %d more"):format(#sources - TOOLTIP_SOURCES), 0.6, 0.6, 0.6)
        end
    end
    return complete
end

Missing.ItemTooltip = ItemTooltip -- fills GameTooltip; false while item names are still loading

local function SetTooltip(set, data)
    GameTooltip:SetText(set.name or "")
    if set.label and set.label ~= "" then GameTooltip:AddLine(set.label, 1, 1, 1) end
    if set.description and set.description ~= "" then GameTooltip:AddLine(set.description, 1, 1, 1) end
    GameTooltip:AddLine(NOT_COLLECTED or "Not collected", 0.6, 0.6, 0.6)
    local complete = true
    for _, piece in ipairs(data.primaryAppearances) do
        local source = Collection.GetSourceInfo(piece.appearanceID)
        if source then
            local name, known = SourceName(source)
            complete = complete and known
            GameTooltip:AddDoubleLine(name, SourceText(source), 1, 1, 1, 1, 1, 1)
        end
    end
    return complete
end

function Missing.ShowTooltip(card)
    local element = card.elementData
    tooltipCard = nil
    if not element then return end
    GameTooltip:SetOwner(card, "ANCHOR_RIGHT")
    local complete
    if element.set then
        complete = SetTooltip(element.set, element.sourceData)
    else
        complete = ItemTooltip(element.collectionFrame, element.appearanceInfo)
    end
    GameTooltip:AddLine(HINT, 0.1, 1, 0.1, true)
    GameTooltip:Show()
    if not complete then tooltipCard = card end
    UpdateLoader()
end

local function HideTooltip()
    tooltipCard = nil
    UpdateLoader()
    GameTooltip:Hide()
end

---------------------------------------------------------------------------
-- Cards (Blizzard's card templates, from a pool of our own)
---------------------------------------------------------------------------

local function Item_OnMouseDown(card, button)
    if not card.elementData then return end
    if IsModifiedClick("CHATLINK") then
        TransmogItemModelMixin.OnMouseDown(card, button) -- links the item, never selects
    elseif button == "LeftButton" then
        PreviewItem(card)
    end
end

local function Set_OnMouseDown(card, button)
    if card.elementData and button == "LeftButton" then PreviewSet(card) end
end

-- First use of a card. These frames are ours: writing on them is fine.
local function SetUpCard(card, onMouseDown, alpha)
    local texture = card:CreateTexture(nil, "OVERLAY", nil, -1) -- under the card's border
    texture:SetAllPoints()
    texture:SetColorTexture(0, 0, 0, alpha)
    dims[card] = { texture = texture }
    card.OnMouseDown = onMouseDown -- (also what a gamepad click would look up)
    card.RefreshTooltip = Missing.ShowTooltip
    card:SetScript("OnMouseDown", onMouseDown)
    card:SetScript("OnEnter", Missing.ShowTooltip)
    card:SetScript("OnLeave", HideTooltip)
end

local function SetCardKey(card, key)
    dims[card].key = key
    dims[card].texture:SetShown(not (current and current.key == key))
end

-- Blizzard's methods of an item card, for appearances the client gives no items for (info.sources is ours).
local UnlistedCard = {}

local function UnlistedInfo(card)
    local info = card.elementData and card.elementData.appearanceInfo
    return info and info.sources and info or nil
end

function UnlistedCard:UpdateCamera()
    local info = UnlistedInfo(self)
    if not info then return TransmogItemModelMixin.UpdateCamera(self) end
    local tab = self.elementData.collectionFrame
    local location = tab:GetTransmogLocation()
    self.cameraID = nil
    if not location then return end
    local secondary = location:GetSlotName() == "SHOULDERSLOT" and tab:HasActiveSecondaryAppearance()
    self.cameraID = Collection.GetAppearanceCameraIDBySource(info.sources[1],
        TransmogUtil.GetCameraVariation(location, secondary))
end

function UnlistedCard:UpdateItemBorder()
    if not UnlistedInfo(self) then return TransmogItemModelMixin.UpdateItemBorder(self) end
    self.StateTexture:Hide() -- never the outfit's
    self.PendingFrame.Anim:Stop()
    self.PendingFrame:Hide()
end

function UnlistedCard:UpdateItem()
    undressed[self] = nil
    local info = UnlistedInfo(self)
    if not info then return TransmogItemModelMixin.UpdateItem(self) end
    local category = self.elementData.collectionFrame:GetActiveCategory()
    if category and category <= Enum.TransmogCollectionType.Feet then
        local reason = Enum.ItemTryOnReason and Enum.ItemTryOnReason.DataPending or 3
        if self:TryOn(info.sources[1]) == reason then
            undressed[self] = true
            UpdateLoader()
        end
    else
        self:SetItemAppearance(info.visualID)
    end
    self:UpdateItemBorder()
    self.FavoriteVisual:Hide()
    self.HideVisual:Hide()
    self.WarnVisual:Hide()
    self.NewVisual:Hide()
end

function UnlistedCard:GetAppearanceLink()
    local info = UnlistedInfo(self)
    if not info then return TransmogItemModelMixin.GetAppearanceLink(self) end
    local source = Collection.GetAppearanceSourceInfo(info.sources[1])
    return source and source.itemLink
end

local function Item_Init(card, element)
    if not dims[card] then
        SetUpCard(card, Item_OnMouseDown, DIM_ITEM)
        if ns.AppearanceList then
            for name, method in pairs(UnlistedCard) do card[name] = method end
        end
    end
    undressed[card] = nil
    local real = element.real
    TransmogItemModelMixin.Init(card, real)
    local location = real.collectionFrame:GetTransmogLocation()
    if not location then return end
    SetCardKey(card, location:IsIllusion() and "illusion" .. real.appearanceInfo.sourceID
        or "item" .. real.appearanceInfo.visualID .. ":" .. (location:GetSlotID() or 0)
        .. (location:IsSecondary() and "b" or ""))
end

local function Set_Init(card, element)
    if not dims[card] then SetUpCard(card, Set_OnMouseDown, DIM_SET) end
    TransmogSetModelMixin.Init(card, element)
    SetCardKey(card, "set" .. element.set.setID)
end

-- Adds our card type to a grid, next to its own.
local function AddTemplate(tab, key, data)
    local pc = tab.PagedContent
    if pc.elementTemplateData and pc.elementTemplateData[key] then return end
    local templates = {}
    for k, v in pairs(pc.elementTemplateData or {}) do templates[k] = v end
    templates[key] = data
    pc:SetElementTemplateData(templates)
end

---------------------------------------------------------------------------
-- Appearances the client does not list (WoW Forever, see the top)
---------------------------------------------------------------------------

local DIGIT = {} -- [character code] = value
do
    local digits = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-_"
    for i = 1, #digits do DIGIT[digits:byte(i)] = i - 1 end
end
local ANY, MAIN_ONLY, OFF_ONLY = 0, 5, 6 -- kinds in the list; 1-4 are the armor types

local unlisted = {}      -- ["category:armor type:slot"] = { appearance info with .sources, ... }
local collectedByID = {} -- [visualID] = bool, until the collection changes
local watchingCollection = false

-- The best armor each class ever gets to wear: warrior, paladin, hunter, rogue, priest, death knight, shaman,
-- mage, warlock, monk, druid, demon hunter, evoker.
local BEST_ARMOR = { 4, 4, 3, 2, 1, 4, 3, 1, 1, 2, 2, 2, 3 }

-- The armor type the tab shows: "Head (Cloth)". nil for weapons, cloaks...
local function ArmorType(tab)
    local Option = Enum.TransmogOutfitSlotOption
    local slotData = tab:GetSelectedSlotCallback()
    local option = slotData and slotData.currentOptionInfo and slotData.currentOptionInfo.type
    if not (Option and option) then return nil end
    return option == Option.ArmorCloth and 1 or option == Option.ArmorLeather and 2
        or option == Option.ArmorMail and 3 or option == Option.ArmorPlate and 4 or nil
end

-- fitsArmor(kind): is this armor type (1-4) wanted?
local function ReadList(category, slot, classID, fitsArmor)
    local list, byID = {}, {}
    local packed = ns.AppearanceList[category]
    if not packed then return list end
    local classBit = 2 ^ ((classID or 1) - 1)
    for a, b, c, d, e, f, g, kind, who in packed:gmatch("(%S)(%S)(%S)(%S)(%S)(%S)(%S)(%S)(%S)") do
        kind, who = DIGIT[kind:byte()], DIGIT[who:byte()]
        local fits
        if kind == MAIN_ONLY then
            fits = slot ~= OFF_HAND
        elseif kind == OFF_ONLY then
            fits = slot ~= MAIN_HAND
        else
            fits = kind == ANY or fitsArmor(kind)
        end
        if fits and (who == 0 or math.floor(ns.AppearanceList.classes[who] / classBit) % 2 == 1) then
            local visualID = (DIGIT[a:byte()] * 64 + DIGIT[b:byte()]) * 64 + DIGIT[c:byte()]
            local sourceID = ((DIGIT[d:byte()] * 64 + DIGIT[e:byte()]) * 64 + DIGIT[f:byte()]) * 64 + DIGIT[g:byte()]
            local info = byID[visualID]
            if not info then
                -- The fields of Blizzard's TransmogCategoryAppearanceInfo.
                info = { visualID = visualID, isCollected = false, isFavorite = false, isHideVisual = false,
                    canDisplayOnPlayer = true, uiOrder = 0, exclusions = 0, isUsable = true, hasRequiredHoliday = false,
                    hasActiveRequiredHoliday = false, minIlvl = 0, isValidForEquippedItem = true, sources = {} }
                byID[visualID] = info
                list[#list + 1] = info
            end
            info.sources[#info.sources + 1] = sourceID
        end
    end
    return list
end

local function IsCollected(info)
    if not watchingCollection then
        watchingCollection = true
        ns.RegisterEvent("TRANSMOG_COLLECTION_UPDATED", function() wipe(collectedByID) end)
    end
    local collected = collectedByID[info.visualID]
    if collected == nil then
        local known = Collection.GetAppearanceInfoBySource(info.sources[1])
        collected = known ~= nil and known.appearanceIsCollected or false
        for i = 1, collected and 0 or #info.sources do
            local source = Collection.GetSourceInfo(info.sources[i])
            if source and source.isCollected then collected = true end
        end
        collectedByID[info.visualID] = collected
    end
    return collected
end

local function PlayerClass()
    local _, _, classID = UnitClass("player")
    return classID or 1
end

local function NotCollected(all)
    local list = {}
    for _, info in ipairs(all) do
        if not IsCollected(info) then list[#list + 1] = info end
    end
    return list
end

local function ListKey(tab)
    return tab:GetActiveCategory() .. ":" .. (ArmorType(tab) or 0) .. ":" .. (tab:GetTransmogLocation():GetSlotID() or 0)
end

-- What is missing for the slot in view, by our list; nil where the client lists everything itself.
local function Unlisted(tab)
    local location, category = tab:GetTransmogLocation(), tab:GetActiveCategory()
    if not (ns.AppearanceList and location and category) or location:IsIllusion() then return nil end
    local key = ListKey(tab)
    if not unlisted[key] then
        local armorType = ArmorType(tab)
        unlisted[key] = ReadList(category, location:GetSlotID(), PlayerClass(), function(kind)
            return armorType == nil or kind == armorType
        end)
    end
    return NotCollected(unlisted[key])
end

-- The client's search and source filter only cover what it lists. Item names it has not loaded yet are asked
-- for, and the list is built again when they arrive.
local nameLoader
local asked, waitingFor = {}, 0 -- [itemID] = true while waiting, false after
local searchedCollections = false -- the Collections window's list was last built with a search text

local function OnItemName(_, _, itemID)
    if not asked[itemID] then return end
    asked[itemID] = false
    waitingFor = waitingFor - 1
    if waitingFor <= 0 then nameLoader:UnregisterEvent("ITEM_DATA_LOAD_RESULT") end
    if nameLoader.queued then return end
    nameLoader.queued = true
    C_Timer.After(0.2, function()
        nameLoader.queued = false
        if itemsTab and itemsTab:IsVisible() and itemsTab.SearchBox and itemsTab.SearchBox:GetText() ~= "" then ns.Grid.Refresh() end
        if searchedCollections then ns.CollectionsGrid.Refresh() end
    end)
end

local function AskForName(itemID)
    if asked[itemID] ~= nil or not (C_Item and C_Item.RequestLoadItemDataByID) then return end
    if not nameLoader then
        nameLoader = CreateFrame("Frame")
        nameLoader:SetScript("OnEvent", OnItemName)
    end
    if waitingFor <= 0 then
        waitingFor = 0
        nameLoader:RegisterEvent("ITEM_DATA_LOAD_RESULT")
    end
    asked[itemID] = true
    waitingFor = waitingFor + 1
    C_Item.RequestLoadItemDataByID(itemID)
end

local function AllSourceTypes()
    return not Collection.AreAllSourceTypeFiltersChecked or Collection.AreAllSourceTypeFiltersChecked()
end

local function FilterUnlisted(searchBox, list)
    local text = searchBox and strtrim(searchBox:GetText() or ""):lower() or ""
    local allTypes = AllSourceTypes()
    if text == "" and allTypes then return list end
    local result = {}
    for _, info in ipairs(list) do
        local keep = false
        for _, sourceID in ipairs(info.sources) do
            local source = Collection.GetSourceInfo(sourceID)
            if source and (allTypes or not source.sourceType or Collection.IsSourceTypeFilterChecked(source.sourceType)) then
                local name = text ~= "" and (source.name or C_Item.GetItemNameByID(source.itemID))
                if text == "" or (name and name:lower():find(text, 1, true)) then
                    keep = true
                elseif not name then
                    AskForName(source.itemID)
                end
            end
        end
        if keep then result[#result + 1] = info end
    end
    return result
end

local function CompareUnlisted(a, b) return a.visualID > b.visualID end

-- For the Collections window (CollectionsGrid.lua), which has no armor types but a choice of class: what is
-- missing in a category for that class, newest first.
function Missing.ForCollections(category, slot, classID, searchBox)
    if not (ns.AppearanceList and category) then return {} end
    if not classID or classID == 0 then classID = PlayerClass() end
    local key = "class" .. classID .. ":" .. category .. ":" .. (slot or 0)
    if not unlisted[key] then
        local best = BEST_ARMOR[classID] or 4
        unlisted[key] = ReadList(category, slot, classID, function(kind) return kind <= best end)
        table.sort(unlisted[key], CompareUnlisted)
    end
    searchedCollections = searchBox ~= nil and searchBox:GetText() ~= ""
    return FilterUnlisted(searchBox, NotCollected(unlisted[key]))
end

---------------------------------------------------------------------------
-- Missing items (and weapon illusions)
---------------------------------------------------------------------------

-- nil: not known yet; false: this client does not list uncollected appearances.
local itemsSupported

local function CompareItems(a, b)
    a, b = a.real.appearanceInfo, b.real.appearanceInfo
    if a.canDisplayOnPlayer ~= b.canDisplayOnPlayer then return a.canDisplayOnPlayer and true or false end
    local orderA, orderB = a.uiOrder or 0, b.uiOrder or 0
    if orderA ~= orderB then return orderA > orderB end
    return a.visualID > b.visualID
end

-- (visualID 0: how Forever lists most of what you are missing.)
local function IsMissingItem(info)
    return not info.isCollected and not info.alwaysShowItem and not info.isHideVisual
        and info.visualID ~= nil and info.visualID ~= 0
end

-- What the outfit has in the slot in view: is there anything, and its visual ID if the client tells.
-- With no collected appearance to stand in, that one is left out (an item you sold back, say): Blizzard's
-- arrow keys only move when they find it in the grid.
local function OutfitVisual(tab)
    local slotData = tab:GetSelectedSlotCallback()
    local location = slotData and slotData.transmogLocation
    if not location then return false, nil end
    local info = C_TransmogOutfitInfo.GetViewedOutfitSlotInfo(location:GetSlot(), location:GetType(),
        slotData.currentOptionInfo.type)
    if not info or info.transmogID == None() then return false, nil end
    if location:IsIllusion() then
        local illusion = Collection.GetIllusionInfo(info.transmogID)
        return true, illusion and illusion.visualID
    end
    local appearance = Collection.GetAppearanceInfoBySource(info.transmogID)
    return true, appearance and appearance.appearanceID
end

-- Unlisted appearances always need a stand-in: Blizzard's walk through the grid raises an error for an
-- appearance the client gives no items for. While a search hides all your own, the last one seen will do.
local standIns = {} -- [key as in `unlisted`] = appearance info

local function RememberedStandIn(tab)
    local info = standIns[ListKey(tab)]
    return info and Collection.GetAppearanceSources(info.visualID, tab:GetActiveCategory(),
        tab:GetTransmogLocation():GetData()) and info or nil
end

-- Every click on an appearance rebuilds the grid; the sorted list is kept while it has the same entries.
local itemCache = {}

local function MissingItems(kind, tab, base)
    if kind ~= "items" then return nil end
    local entries = tab.itemCollectionEntries
    if not (entries and tab:GetTransmogLocation()) or itemsSupported == false then return nil end

    local standIn
    for i = #base, 1, -1 do
        local info = base[i].appearanceInfo
        if info and info.isCollected and info.isUsable then
            standIn = info
            break
        end
    end
    local extra = Unlisted(tab)
    if extra then
        itemsSupported = true
        if standIn then standIns[ListKey(tab)] = standIn else standIn = RememberedStandIn(tab) end
    end
    local worn, skip = false, nil
    if not standIn then worn, skip = OutfitVisual(tab) end
    if worn then extra = nil end -- (the walk only happens while the outfit has something in this slot)

    local missing, listed = {}, {}
    local count, hash = 0, 0
    local function Add(info)
        count = count + 1
        missing[count] = info
        hash = (hash * 31 + info.visualID) % 1000000007
    end
    for i = 1, #entries do
        local info = entries[i]
        listed[info.visualID or 0] = true
        if IsMissingItem(info) and info.visualID ~= skip then Add(info) end
    end
    for _, info in ipairs(extra and FilterUnlisted(tab.SearchBox, extra) or {}) do
        if not listed[info.visualID] then Add(info) end
    end
    if count == 0 then return nil end
    if not tab:GetTransmogLocation():IsIllusion() then itemsSupported = true end

    local list = itemCache.list
    if not (list and itemCache.count == count and itemCache.hash == hash) then
        list = {}
        for i = 1, count do
            list[i] = {
                templateKey = ITEMS,
                collectionFrame = tab,
                real = { templateKey = ITEMS, appearanceInfo = missing[i], collectionFrame = tab },
            }
        end
        table.sort(list, CompareItems)
        itemCache.list, itemCache.count, itemCache.hash = list, count, hash
    end
    for i = 1, #list do list[i].appearanceInfo = standIn or list[i].real.appearanceInfo end
    AddTemplate(tab, ITEMS, { template = "TransmogItemModelTemplate", initFunc = Item_Init,
        resetFunc = TransmogItemModelMixin.Reset })
    return list
end

---------------------------------------------------------------------------
-- The client's "uncollected" filter
---------------------------------------------------------------------------

local userFilter         -- the player's value while ours is set, else nil
local settingFilter = false

local function SetFilter(shown)
    settingFilter = true
    Collection.SetUncollectedShown(shown)
    settingFilter = false
end

local function RestoreFilter()
    if userFilter == nil then return end
    local value = userFilter
    userFilter = nil
    SetFilter(value)
end

local function HasSearchText(tab)
    return tab.SearchBox ~= nil and tab.SearchBox:GetText() ~= ""
end

-- Turned on, nothing else filtered, and the client still lists no missing appearance although it says
-- there are some: it doesn't support this.
local function CheckSupport()
    if itemsSupported ~= nil or not ns.Grid.IsActive(ITEMS) or not itemsTab:IsVisible() then return end
    local location, category = itemsTab:GetTransmogLocation(), itemsTab:GetActiveCategory()
    if not (location and category) or location:IsIllusion() or HasSearchText(itemsTab) then return end
    if not Collection.GetUncollectedShown() then return end
    if Collection.IsSearchInProgress(itemsTab.searchType) then return end
    if Collection.AreAllSourceTypeFiltersChecked and not Collection.AreAllSourceTypeFiltersChecked() then return end
    if Collection.GetCategoryTotal(category) <= Collection.GetCategoryCollectedCount(category) then return end
    itemsSupported = false
    Missing.Update()
    ns.Print("This version of the game does not list missing appearances, so they can't be shown.")
end

-- Changing the filter makes the client fire its search and collection events: never call this from those.
local function UpdateFilter()
    if ns.Grid.IsActive(ITEMS) and itemsTab:IsVisible() then
        if not Collection.GetUncollectedShown() then
            if userFilter == nil then userFilter = false end
            SetFilter(true)
        end
        if itemsSupported == nil then C_Timer.After(2, CheckSupport) end
    else
        RestoreFilter()
    end
end

---------------------------------------------------------------------------
-- Missing sets
---------------------------------------------------------------------------
-- Blizzard's Sets tab lists every set you have a piece of (its own "Not Collected" filter hides the
-- unfinished ones). Missing here: the sets your character can use but has no piece of.

local missingSets -- cached until the collection changes

local function CompareSets(a, b)
    a, b = a.set, b.set
    if (a.favorite or false) ~= (b.favorite or false) then return a.favorite or false end
    if (a.expansionID or 0) ~= (b.expansionID or 0) then return (a.expansionID or 0) > (b.expansionID or 0) end
    if (a.patchID or 0) ~= (b.patchID or 0) then return (a.patchID or 0) > (b.patchID or 0) end
    if (a.uiOrder or 0) ~= (b.uiOrder or 0) then return (a.uiOrder or 0) > (b.uiOrder or 0) end
    return a.setID > b.setID
end

local function GetMissingSets()
    if missingSets then return missingSets end
    missingSets = {}
    local faction, factionName = UnitFactionGroup("player")
    for _, set in ipairs(Sets.GetAllSets() or {}) do
        local wanted = set.requiredFaction
        if set.validForCharacter and not set.collected and not set.hiddenUntilCollected
            and (not wanted or wanted == "" or wanted == faction or wanted == factionName) then
            local pieces = Sets.GetSetPrimaryAppearances(set.setID) or {}
            local collected = 0
            for _, piece in ipairs(pieces) do
                if piece.collected then collected = collected + 1 end
            end
            if #pieces > 0 and collected == 0 then
                missingSets[#missingSets + 1] = {
                    templateKey = SETS,
                    set = set,
                    sourceData = { numCollected = 0, numTotal = #pieces, primaryAppearances = pieces },
                    collectionFrame = setsTab,
                }
            end
        end
    end
    table.sort(missingSets, CompareSets)
    return missingSets
end

local function MatchesText(set, text)
    for _, field in ipairs({ set.name or "", set.label or "", set.description or "" }) do
        if field:lower():find(text, 1, true) then return true end
    end
    return false
end

local function MissingSets(kind, tab, base)
    if kind ~= "sets" then return nil end
    -- Blizzard's own "Not Collected" box also rules ours.
    if LE_TRANSMOG_SET_FILTER_UNCOLLECTED and not Sets.GetSetsFilter(LE_TRANSMOG_SET_FILTER_UNCOLLECTED) then
        return nil
    end
    local listed = {}
    for i = 1, #base do
        if base[i].set then listed[base[i].set.setID] = true end
    end
    -- The client's search only covers the sets Blizzard lists.
    local text = HasSearchText(tab) and strtrim(tab.SearchBox:GetText()):lower() or ""
    local list = {}
    for _, element in ipairs(GetMissingSets()) do
        if not listed[element.set.setID] and (text == "" or MatchesText(element.set, text)) then
            list[#list + 1] = element
        end
    end
    if #list == 0 then return nil end
    AddTemplate(tab, SETS, { template = "TransmogSetModelTemplate", initFunc = Set_Init,
        resetFunc = TransmogSetModelMixin.Reset })
    return list
end

-- Blizzard hides the Sets tab's filter and search while you have no set at all; ours need them.
local function UpdateSetsTab()
    if not setsTab or Sets.HasAvailableSets() or #GetMissingSets() == 0 then return end
    local active = ns.Grid.IsActive(SETS)
    setsTab.FilterButton:Show()
    setsTab.SearchBox:SetShown(active)
    if setsTab.PagedContent.NoEntriesText then setsTab.PagedContent.NoEntriesText:SetShown(not active) end
end

---------------------------------------------------------------------------
-- Counts
---------------------------------------------------------------------------

-- Blizzard's colors for sets in the Collections window: complete, in progress, nothing yet.
local function CountColor(collected, total)
    if collected >= total then return 1, 0.82, 0 end
    if collected > 0 then return 0.251, 0.753, 0.251 end
    return 0.5, 0.5, 0.5
end

local slotCount
local unlistedCounts = {} -- [key as in `unlisted`] = { collected, total }, for while a search or filter hides a part

-- Forever's own totals mix all armor types and count what nobody can see: count what the tab can show.
local function CountUnlisted(missing)
    local key = ListKey(itemsTab)
    if not HasSearchText(itemsTab) and AllSourceTypes() then
        local collected, total, seen = 0, 0, {}
        for _, info in ipairs(itemsTab.itemCollectionEntries or {}) do
            if info.isCollected and info.isUsable and not info.isHideVisual then
                collected, total = collected + 1, total + 1
            elseif IsMissingItem(info) then
                total = total + 1
                seen[info.visualID] = true
            end
        end
        for _, info in ipairs(missing) do
            if not seen[info.visualID] then total = total + 1 end
        end
        unlistedCounts[key] = { collected, total }
    end
    local counts = unlistedCounts[key]
    if not counts then return nil end
    return "", counts[1], counts[2]
end

local function ActiveSlotCount()
    local location, category = itemsTab:GetTransmogLocation(), itemsTab:GetActiveCategory()
    if not (location and category) then return nil end
    if location:IsIllusion() then
        local collected, total = 0, 0
        for _, info in ipairs(itemsTab.itemCollectionEntries or {}) do
            if not info.isHideVisual then
                total = total + 1
                if info.isCollected then collected = collected + 1 end
            end
        end
        return WEAPON_ENCHANTMENT or "", collected, total
    end
    local missing = Unlisted(itemsTab)
    if missing then return CountUnlisted(missing) end
    if not (Collection.GetCategoryTotal and Collection.GetCategoryCollectedCount) then return nil end
    -- The whole category, whatever the search box and the filters say.
    return Collection.GetCategoryInfo(category) or "", Collection.GetCategoryCollectedCount(category),
        Collection.GetCategoryTotal(category)
end

local function UpdateSlotCount()
    if not ns.db.collectedCounts then
        if slotCount then slotCount:Hide() end
        return
    end
    local name, collected, total = ActiveSlotCount()
    -- "42 / 42" may also mean that the client only counts what you have: say nothing then.
    if not name or total == 0 or (collected >= total and not itemsSupported) then
        if slotCount then slotCount:Hide() end
        return
    end
    if not slotCount then
        local holder = CreateFrame("Frame", nil, itemsTab)
        holder:SetSize(1, 1)
        holder:SetPoint("TOPRIGHT", itemsTab, "TOPRIGHT", -31, -63) -- the slot title's line, right side
        slotCount = holder:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        slotCount:SetPoint("TOPRIGHT")
        slotCount:SetJustifyH("RIGHT")
    end
    -- (Forever has no names for the categories; the tab's title says it.)
    slotCount:SetText((name ~= "" and name .. ": " or "") .. ("%d / %d collected"):format(collected, total))
    slotCount:SetTextColor(CountColor(collected, total))
    local title = itemsTab.ActiveSlotTitle
    if title and title:GetStringWidth() + slotCount:GetStringWidth() + 70 > itemsTab:GetWidth() then
        slotCount:SetText(("%d / %d"):format(collected, total)) -- narrow window
    end
    slotCount:Show()
end

local labels = setmetatable({}, { __mode = "k" }) -- [card] = font string

local function CustomSetCount(customSetID)
    local collected, total = 0, 0
    for _, info in ipairs(Collection.GetCustomSetItemTransmogInfoList(customSetID) or {}) do
        local sourceID = info.appearanceID
        if sourceID and sourceID ~= None() and not Collection.IsAppearanceHiddenVisual(sourceID) then
            local appearance = Collection.GetAppearanceInfoBySource(sourceID)
            if appearance then
                total = total + 1
                if appearance.appearanceIsCollected then collected = collected + 1 end
            end
        end
    end
    return collected, total
end

local function LabelCard(card, element)
    local collected, total = 0, 0
    if ns.db.collectedCounts and element then
        if element.sourceData then
            collected, total = element.sourceData.numCollected or 0, element.sourceData.numTotal or 0
        elseif element.customSetID then
            collected, total = CustomSetCount(element.customSetID)
        end
    end
    local label = labels[card]
    if total == 0 then
        if label then label:Hide() end
        return
    end
    if not label then
        local holder = CreateFrame("Frame", nil, card)
        holder:SetAllPoints()
        holder:SetFrameLevel(card:GetFrameLevel() + 5)
        label = holder:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
        label:SetPoint("BOTTOMRIGHT", -8, 8)
        labels[card] = label
    end
    label:SetFormattedText("%d/%d", collected, total)
    label:SetTextColor(CountColor(collected, total))
    label:Show()
end

local function LabelCards(pc)
    if not (ns.db.collectedCounts or next(labels)) then return end
    for _, card in pc:EnumerateFrames() do
        LabelCard(card, card.GetElementData and card:GetElementData())
    end
end

local function WatchCards(tab)
    local pc = tab and tab.PagedContent
    if pc and pc.DisplayViewsForCurrentPage and pc.EnumerateFrames then
        hooksecurefunc(pc, "DisplayViewsForCurrentPage", LabelCards)
    end
end

---------------------------------------------------------------------------
-- Settings / filter menus
---------------------------------------------------------------------------

-- Everything from the settings (also called by the settings page).
function Missing.Update()
    if not itemsTab then return end
    Missing.EndPreview()
    ns.Grid.SetActive(ITEMS, ns.db.showMissingItems and itemsSupported ~= false)
    ns.Grid.SetActive(SETS, setsTab ~= nil and ns.db.showMissingSets)
    UpdateFilter()
    UpdateSetsTab()
end

function Missing.UpdateCounts()
    if not itemsTab then return end
    UpdateSlotCount()
    if setsTab then LabelCards(setsTab.PagedContent) end
    local custom = TransmogFrame.WardrobeCollection.TabContent.CustomSetsFrame
    if custom and custom.PagedContent then LabelCards(custom.PagedContent) end
end

local function AddCheckbox(rootDescription, key, tooltip)
    rootDescription:CreateDivider()
    local box = rootDescription:CreateCheckbox("Show missing", function() return ns.db[key] end, function()
        ns.db[key] = not ns.db[key]
        Missing.Update()
    end)
    box:SetTooltip(function(tip)
        tip:SetText("Show missing")
        tip:AddLine(tooltip, 1, 1, 1, true)
    end)
end

local ITEMS_TOOLTIP = "Also list the appearances you have not collected, dimmed, after your own. Click one to preview it."
local SETS_TOOLTIP = "Also list the sets you have no pieces of yet, dimmed, after your own. Click one to preview it."

-- Better Wardrobe hides the Items tab's Filter button behind its own (created about a second after login).
-- That menu has no tag for Menu.ModifyMenu, so its generator is wrapped; the button is Better Wardrobe's,
-- not Blizzard's. Its Sets tabs need nothing: they list missing sets themselves ("Not Collected").
local wrappedButton
local function AddToBetterWardrobeMenu()
    local button = itemsTab.BW_FilterButton
    if not button or button == wrappedButton then return end
    local generate = button.menuGenerator
    if type(generate) ~= "function" or not button.SetupMenu then return end
    wrappedButton = button
    button:SetupMenu(function(dropdown, rootDescription, ...)
        generate(dropdown, rootDescription, ...)
        if itemsSupported ~= false then AddCheckbox(rootDescription, "showMissingItems", ITEMS_TOOLTIP) end
    end)
end

---------------------------------------------------------------------------
-- Setup
---------------------------------------------------------------------------

local function SetUpPreview()
    hooksecurefunc(preview, "RefreshSlots", function() Missing.EndPreview(true) end)
    preview:HookScript("OnHide", function() Missing.EndPreview() end)
    -- Another choice, even one that changes nothing in the outfit.
    for _, name in ipairs({ "SetPendingTransmog", "SetOutfitToSet", "SetOutfitToCustomSet" }) do
        if C_TransmogOutfitInfo[name] then
            hooksecurefunc(C_TransmogOutfitInfo, name, function() Missing.EndPreview() end)
        end
    end
end

local function SetUpItems()
    ns.Grid.Register(ITEMS, { extra = MissingItems })
    itemsTab:HookScript("OnShow", UpdateFilter)
    itemsTab:HookScript("OnHide", RestoreFilter)
    hooksecurefunc(itemsTab, "UpdateSlot", UpdateFilter)
    -- Someone else (the Collections window, another addon, the filter's reset button) changed the
    -- filter: that is the player's value now. Ours is set again with the next slot.
    hooksecurefunc(Collection, "SetUncollectedShown", function()
        if not settingFilter then userFilter = nil end
    end)
    if Collection.SetDefaultFilters then
        hooksecurefunc(Collection, "SetDefaultFilters", function()
            userFilter = nil
            C_Timer.After(0, UpdateFilter)
        end)
    end
    ns.RegisterEvent("PLAYER_LOGOUT", RestoreFilter) -- also a /reload with the window open
    Menu.ModifyMenu("MENU_TRANSMOG_ITEMS_FILTER", function(_, rootDescription)
        if itemsSupported ~= false then AddCheckbox(rootDescription, "showMissingItems", ITEMS_TOOLTIP) end
    end)
    itemsTab:HookScript("OnShow", AddToBetterWardrobeMenu)
end

local function SetUpSets()
    ns.Grid.Register(SETS, { extra = MissingSets })
    -- Runs before every rebuild of the list that a collection change causes.
    hooksecurefunc(setsTab, "RefreshHasAvailableSets", function()
        missingSets = nil
        UpdateSetsTab()
    end)
    Menu.ModifyMenu("MENU_TRANSMOG_SETS_FILTER", function(_, rootDescription)
        if #GetMissingSets() > 0 then AddCheckbox(rootDescription, "showMissingSets", SETS_TOOLTIP) end
    end)
end

ns.OnTransmogLoaded(function(frame)
    local tc = frame.WardrobeCollection and frame.WardrobeCollection.TabContent
    if not (tc and tc.ItemsFrame and tc.ItemsFrame.SetCollectionEntries and Collection and C_TransmogOutfitInfo) then return end
    preview, itemsTab, setsTab = frame.CharacterPreview, tc.ItemsFrame, tc.SetsFrame

    local canPreview = preview and preview.RefreshSlots and preview.ModelScene and preview.ModelScene.GetPlayerActor
        and ItemUtil and ItemUtil.CreateItemTransmogInfo and Menu and Menu.ModifyMenu
    if not (setsTab and Sets and Sets.GetAllSets and Sets.HasAvailableSets
        and setsTab.RefreshHasAvailableSets and TransmogSetModelMixin) then setsTab = nil end
    if canPreview then
        SetUpPreview()
        if Collection.SetUncollectedShown and Collection.GetUncollectedShown and TransmogItemModelMixin then
            SetUpItems()
        end
        if setsTab then SetUpSets() end
    end

    hooksecurefunc(itemsTab, "SetCollectionEntries", UpdateSlotCount)
    itemsTab:HookScript("OnSizeChanged", UpdateSlotCount)
    WatchCards(tc.SetsFrame)
    WatchCards(tc.CustomSetsFrame)
    Missing.Update()
end)
