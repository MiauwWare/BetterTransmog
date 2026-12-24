-- BetterTransmog: Icon words
-- What players call things and what Blizzard's icon files call them: similar words for the icon search and the
-- categories of its Items and Spells menus (IconPicker.lua). Plain data, checked against the real icon names.

local _, ns = ...

local IconWords = {}
ns.IconWords = IconWords

-- Typed word(s) = whole words of icon names that mean the same. Typed words arrive in lower case and without
-- a plural s ("gloves" = "glove", "knives" = "knive").
local SIMILAR = {
    ["dagger knive"] = "knife shortblade",
    ["knife"] = "dagger shortblade",
    ["blade"] = "sword knife",
    ["hatchet"] = "axe",
    ["hammer"] = "mace",
    ["mace"] = "hammer",
    ["spear halberd lance glaive"] = "polearm",
    ["polearm"] = "spear halberd",
    ["warglaive"] = "glaive",
    ["staff"] = "stave",
    ["stave"] = "staff",
    ["gun"] = "rifle firearm",
    ["rifle"] = "gun firearm",
    ["cloak"] = "cape",
    ["cape"] = "cloak",
    ["pauldron shoulderpad shoulderguard spaulder mantle epaulet"] = "shoulder",
    ["bracelet wrist wristguard vambrace cuff"] = "bracer",
    ["waist girdle waistband sash cinch"] = "belt buckle",
    ["belt"] = "buckle",
    ["tunic vest breastplate chestpiece chestguard hauberk jerkin"] = "chest",
    ["gown dress"] = "robe",
    ["hat hood cap headpiece circlet cowl crown"] = "helm helmet",
    ["helm helmet"] = "hood crown hat mask",
    ["mask"] = "helm helmet",
    ["glove"] = "gauntlet",
    ["gauntlet handguard grip mitt handwrap"] = "glove gauntlet",
    ["shoe sandal slipper sabaton greave feet foot footwear"] = "boot",
    ["leg legging legguard legplate trouser breeche"] = "pant kilt",
    ["pant"] = "kilt",
    ["skirt"] = "kilt",
    ["amulet neck pendant choker"] = "necklace neck amulet pendant",
    ["necklace"] = "neck amulet pendant",
    ["lightning"] = "thunder",
    ["thunder"] = "lightning",
    ["ice"] = "frost",
    ["frost"] = "ice",
    ["fire"] = "flame",
    ["flame"] = "fire",
    ["moon"] = "lunar",
    ["sun"] = "solar",
    ["undead"] = "skull bone forsaken",
    ["skeleton"] = "skull bone",
    ["gold golden"] = "yellow",
    ["yellow"] = "gold",
    ["grey silver"] = "gray grey",
    ["gray"] = "grey",
    ["violet"] = "purple",
    ["purple"] = "violet",
    ["elixir flask"] = "potion",
    ["potion"] = "flask elixir",
    ["plant"] = "herb flower",
    ["jewel"] = "gem jewelcrafting",
    ["backpack pouch sack"] = "bag",
    ["tome"] = "book",
}

-- Categories. words: an icon belongs if its name has one of them.
--     word    a whole word of the name (a number may be stuck to it, and a plural s is fine)
--     ~part   anywhere in the name
--     -word, -~part   ... but not if the name has this
-- spell: true = only names of abilities and spells, false = everything but those, nil = both.
local ITEM_GROUPS = {
    { text = "Weapons", spell = false,
        { "Axes", "axe hatchet" },
        { "Bows", "bow crossbow" },
        { "Daggers", "knife dagger shortblade" },
        { "Fist weapons", "hand_1h fistweapon" },
        { "Guns", "gun rifle firearm" },
        { "Maces", "mace hammer" },
        { "Polearms", "polearm spear halberd" },
        { "Staves", "staff stave" },
        { "Swords", "sword" },
        { "Wands", "wand" },
        { "Warglaives", "glaive" },
        { "Shields", "shield" },
        { "Off-hand", "offhand" },
    },
    { text = "Armor", spell = false,
        { "Head", "helm helmet hat hood crown mask goggle glasses circlet" },
        { "Shoulders", "shoulder" },
        { "Back", "cape cloak" },
        { "Chest", "chest robe -belt -buckle -bracer -glove -gauntlet -boot -pant -kilt -shoulder -helm -helmet -cape" },
        { "Shirts", "shirt" },
        { "Tabards", "tabard" },
        { "Wrists", "bracer" },
        { "Hands", "glove gauntlet" },
        { "Waist", "belt buckle" },
        { "Legs", "pant kilt legging" },
        { "Feet", "boot" },
        { "Neck", "necklace neck amulet pendant" },
        { "Rings", "ring" },
        { "Trinkets", "trinket" },
    },
    { text = "Professions", spell = false,
        { "Alchemy", "alchemy potion flask elixir" },
        { "Blacksmithing", "blacksmithing" },
        { "Cooking", "cooking food drink" },
        { "Enchanting", "enchanting enchant" },
        { "Engineering", "engineering gizmo enggizmo" },
        { "Fishing", "fishing fish" },
        { "Herbalism", "herbalism herb flower" },
        { "Inscription", "inscription glyph" },
        { "Jewelcrafting", "jewelcrafting gem" },
        { "Leatherworking", "leatherworking leatherscrap pelt" },
        { "Mining", "mining ore ingot pick" },
        { "Skinning", "skinning" },
        { "Tailoring", "tailoring fabric" },
    },
    { text = "Other",
        { "Achievements", "achievement" },
        { "Bags", "bag" },
        { "Banners", "banner" },
        { "Books", "book scroll letter" },
        { "Holidays", "holiday" },
        { "Mounts", "~mount -~mountain -~mounthyjal -achievement" },
        { "Pets", "pet" },
    },
}

local SPELL_GROUPS = {
    { text = "Magic", spell = true,
        { "Arcane", "~arcane" },
        { "Fire", "~fire ~flame -~rapidfire" },
        { "Frost", "~frost ice ~icy ~glaci ~blizzard" },
        { "Holy", "holy light ~holy ~divine -~unholy" },
        { "Nature", "~nature ~lightning ~thunder" },
        { "Shadow", "~shadow ~void -~shadowland" },
    },
    { text = "Classes", spell = true,
        { "Death Knight", "~deathknight" },
        { "Demon Hunter", "~demonhunter" },
        { "Druid", "~druid" },
        { "Evoker", "~evoker" },
        { "Hunter", "hunter" },
        { "Mage", "mage" },
        { "Monk", "monk" },
        { "Paladin", "~paladin" },
        { "Priest", "~priest" },
        { "Rogue", "~rogue" },
        { "Shaman", "~shaman" },
        { "Warlock", "~warlock" },
        { "Warrior", "~warrior" },
    },
}

-- A name with one of these words is an ability or spell. (By name, not by Blizzard's two icon lists: many
-- newer ability icons are filed like items.)
IconWords.SPELL_NAMES = {
    "ability", "spell", "talent", "apextalent", "artifactability", "racial", "specialization", "classicon",
}

local function Split(text)
    local list = {}
    for word in string.gmatch(text, "%S+") do list[#list + 1] = word end
    return list
end

local similar
-- The similar words of a typed word, or nil. (The table is made at the first search.)
function IconWords.GetSimilar(word)
    if not similar then
        similar = {}
        for typed, words in pairs(SIMILAR) do
            local list = Split(words)
            for _, key in ipairs(Split(typed)) do similar[key] = list end
        end
    end
    return similar[word]
end

-- { { text, { category, ... } }, ... }; a category is
-- { text, spell, want = { { text, inside }, ... }, avoid = { ... } } (inside: anywhere in the name).
local function Build(groups)
    local result = {}
    for _, group in ipairs(groups) do
        local entries = {}
        for _, info in ipairs(group) do
            local category = { text = info[1], spell = group.spell, want = {}, avoid = {} }
            for _, word in ipairs(Split(info[2])) do
                local minus, tilde, text = string.match(word, "^(%-?)(~?)(.+)$")
                local list = minus == "-" and category.avoid or category.want
                list[#list + 1] = { text = text, inside = tilde == "~" }
            end
            entries[#entries + 1] = category
        end
        result[#result + 1] = { text = group.text, entries = entries }
    end
    return result
end

local built = {}
-- key: "items" or "spells" (made when its menu is first opened).
function IconWords.GetCategories(key)
    if not built[key] then built[key] = Build(key == "spells" and SPELL_GROUPS or ITEM_GROUPS) end
    return built[key]
end
