-- BetterTransmog: armor types
-- The dropdown above the Collections window's Items grid: which armor types to list. Any combination of cloth,
-- leather, mail, plate and "cosmetic and other", remembered per class (the one in Blizzard's class dropdown).
-- CollectionsGrid.lua owns the grid and asks Keeps() for each appearance.
--
-- An appearance has the types of all items that give it, so one that comes from a plate and a cosmetic item is
-- listed for both. Types are looked up once and only while a choice is active.

local _, ns = ...

local ArmorTypes = {}
ns.ArmorTypes = ArmorTypes

local Collection = C_TransmogCollection

local TYPES = {
    { key = "cloth", text = "Cloth", bit = 1 },
    { key = "leather", text = "Leather", bit = 2 },
    { key = "mail", text = "Mail", bit = 4 },
    { key = "plate", text = "Plate", bit = 8 },
    { key = "other", text = "Cosmetic and other", short = "Cosmetic", bit = 16 }, -- (hats and such without an armor type)
}
local OTHER = 16
local BIT_OF_SUBCLASS = { 1, 2, 4, 8 } -- Enum.ItemArmorSubclass: Cloth, Leather, Mail, Plate
local ARMOR = 4                        -- Enum.ItemClass.Armor
-- Head, shoulder, chest, waist, legs, feet, wrist, hands. (Cloaks, shirts and tabards have no armor type.)
local SLOTS = { [1] = true, [3] = true, [5] = true, [6] = true, [7] = true, [8] = true, [9] = true, [10] = true }

local known = {}   -- [visualID] = the bits of its armor types
local dropdown

---------------------------------------------------------------------------
-- The choice: ns.db.armorTypes[class ID] = { plate = true, ... }, nothing = all
---------------------------------------------------------------------------

local function CurrentClass()
    local classID = Collection.GetClassFilter and Collection.GetClassFilter()
    if classID and classID ~= 0 then return classID end
    return select(3, UnitClass("player")) or 1
end

local function Chosen() return ns.db.armorTypes[CurrentClass()] end

local function SetChosen(chosen)
    if chosen then
        local count = 0
        for _ in pairs(chosen) do count = count + 1 end
        if count == 0 or count == #TYPES then chosen = nil end
    end
    ns.db.armorTypes[CurrentClass()] = chosen
end

local function Toggle(key)
    local chosen = CopyTable(Chosen() or {})
    chosen[key] = not chosen[key] or nil
    SetChosen(chosen)
end

-- Is a choice active for this slot?
function ArmorTypes.IsFiltering(slotID)
    return SLOTS[slotID] == true and Chosen() ~= nil
end

-- Returns true if there was a choice to clear.
function ArmorTypes.Clear()
    if not Chosen() then return false end
    SetChosen(nil)
    return true
end

---------------------------------------------------------------------------
-- What an appearance is
---------------------------------------------------------------------------

local function Has(bits, bit) return math.floor(bits / bit) % 2 == 1 end

-- nil: the client doesn't say.
local function TypesOf(info)
    local bits = known[info.visualID]
    if bits then return bits end
    bits = 0
    for _, sourceID in ipairs(info.sources or Collection.GetAllAppearanceSources(info.visualID) or {}) do
        local itemID = Collection.GetSourceItemID(sourceID)
        if itemID then
            local _, _, _, _, _, classID, subclassID = C_Item.GetItemInfoInstant(itemID)
            if classID == ARMOR then
                local bit = BIT_OF_SUBCLASS[subclassID] or OTHER
                if not Has(bits, bit) then bits = bits + bit end
            end
        end
    end
    if bits == 0 then return nil end
    known[info.visualID] = bits
    return bits
end

-- Only call while IsFiltering. An appearance whose type is unknown stays in the list.
function ArmorTypes.Keeps(info)
    local chosen, bits = Chosen(), TypesOf(info)
    if not (chosen and bits) then return true end
    for _, entry in ipairs(TYPES) do
        if chosen[entry.key] and Has(bits, entry.bit) then return true end
    end
    return false
end

---------------------------------------------------------------------------
-- Dropdown
---------------------------------------------------------------------------

local function Label()
    local chosen = Chosen()
    if not chosen then return "All armor types" end
    local names = {}
    for _, entry in ipairs(TYPES) do
        if chosen[entry.key] then names[#names + 1] = entry.short or entry.text end
    end
    return table.concat(names, ", ")
end

local function IsSupported()
    return Collection and Collection.GetAllAppearanceSources and Collection.GetSourceItemID
        and C_Item and C_Item.GetItemInfoInstant and true or false
end

-- parent: our grid's frame. onChange: the choice changed.
function ArmorTypes.Attach(parent, onChange)
    if dropdown or not IsSupported() then return end
    dropdown = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
    dropdown:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -25, -58) -- where Blizzard has the weapon type dropdown, for weapons
    dropdown:SetWidth(157)
    dropdown:SetFrameLevel(parent:GetFrameLevel() + 10)
    dropdown:Hide()
    local function Changed()
        dropdown:OverrideText(Label())
        onChange()
    end
    dropdown:SetupMenu(function(_, root)
        root:CreateCheckbox("All armor types", function() return Chosen() == nil end, function()
            SetChosen(nil)
            Changed()
        end)
        root:CreateDivider()
        for _, entry in ipairs(TYPES) do
            root:CreateCheckbox(entry.text, function()
                local chosen = Chosen()
                return chosen ~= nil and chosen[entry.key] == true
            end, function()
                Toggle(entry.key)
                Changed()
            end)
        end
    end)
end

-- The grid was drawn: another slot or class may be in view. slotID: nil for weapon enchants.
function ArmorTypes.Update(slotID)
    if not dropdown then return end
    dropdown:SetShown(SLOTS[slotID] == true)
    dropdown:OverrideText(Label())
end
