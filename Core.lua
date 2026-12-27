-- BetterTransmog: Core
-- Saved data (defaults + v2 migration), the event bus, chat output and slash commands.
-- See AGENTS.md for the design rules every file must keep.

local ADDON, ns = ...

local BT = {}
ns.BT = BT
_G.BetterTransmog = BT -- public handle (debugging / other addons)

ns.CREDIT = "Made with love by Miauwware (pookie)"
ns.ISSUES_URL = "https://github.com/MiauwWare/BetterTransmog/issues"

-- Character preview width limits (the slider in the settings).
ns.PREVIEW_MIN, ns.PREVIEW_MAX = 450, 900

ns.DEFAULTS = {
    enhanceWindow = true,     -- movable + resizable transmog window, fluid layout, grid that grows with it
    rememberPosition = true,  -- reopen the transmog window where it was (off: Blizzard's spot each time)
    previewWidth = 450,       -- character preview width (ns.PREVIEW_MIN .. ns.PREVIEW_MAX)
    outfitListCollapsed = false,
    extendedZoom = true,      -- zoom the character preview further in and out
    linkButton = true,        -- "Link outfit" button on the character preview
    copyTransmog = true,      -- "Copy transmog" in players' right-click menus and on the inspect window
    iconSearch = true,        -- search box and quick filters wherever you pick an icon
    showMissingItems = false, -- Items tab: also list appearances you have not collected
    showMissingSets = false,  -- Sets tab: also list sets you have no piece of
    enhanceCollections = true, -- Collections window: movable, Appearances resizable with our own grid and page controls
    showMissingCollections = false, -- Collections window, WoW Forever: also list appearances you have not collected
    enhanceDressingRoom = true, -- dressing room: movable and resizable
    collectedCounts = true,   -- "42 / 310 collected" on the Items tab, "3/8" on set cards
    colorSearch = true,       -- color button in the Items and Sets tabs, "Find similar colors" in their menus
    colorCloseness = 5,       -- how close colors must match, 1 (loose) - 10 (slider in the color popup)
    showMinimap = true,       -- minimap button (left-click: Outfits, right-click: settings)
    minimapAngle = 225,       -- degrees around the minimap
    showWhatsNew = true,      -- open the What's new window once after an update (off: a chat line)
    window = {},              -- transmog window: left, top (UIParent coordinates), width, height
    collectionsWindow = {},   -- Collections window: x, y (UIParent coordinates of the corner next to its tabs), width, height (Appearances only)
    dressingRoom = {},        -- dressing room: left, top (UIParent coordinates), full / small = { width, height } (its two forms)
    armorTypes = {},          -- Collections window: [class ID] = { cloth, leather, mail, plate, other = true }; no entry = all
    outfitsWindow = {},       -- Outfits window: point, relPoint, x, y, height, previewWidth, preview (panel open; nil = open)
    outfitOrder = {},         -- Outfits window list order: [player GUID] = { outfitID, ... }
    outfitPreviewZoom = {},   -- Outfits window preview: [player GUID] = camera distance
    changelogWindow = {},     -- What's new window: point, relPoint, x, y, tall (height, once resized)
    -- lastSeenVersion (no default): the addon version the player last logged in with
    -- blizzMoveHandled (no default): BlizzMove was told once to leave the transmog window alone
    -- blizzMoveCollections, blizzMoveDressingRoom (no default): the same for the Collections window and the dressing room
    -- whatsNewTurnedOn (no default): showWhatsNew was turned on once (see TurnOnWhatsNew)
}

---------------------------------------------------------------------------
-- Utilities
---------------------------------------------------------------------------

function ns.Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cffff80c0BetterTransmog|r: " .. tostring(msg))
end

local function ApplyDefaults(target, defaults)
    for k, v in pairs(defaults) do
        if target[k] == nil then
            target[k] = type(v) == "table" and CopyTable(v) or v
        end
    end
    return target
end

function ns.Clamp(value, low, high)
    if value < low then return low end
    if value > high then return high end
    return value
end

---------------------------------------------------------------------------
-- Saved data: v2 -> v3
---------------------------------------------------------------------------

-- v2 kept its settings in nested tables (LibRu database + LibDBIcon). Keep what still means the same
-- thing; window sizes and positions are reset (v3 measures them differently).
local function MigrateV2(db)
    if db.TransmogFrame == nil and db.MinimapButton == nil and db.LastChangeLogVersion == nil then return end
    local old = db.TransmogFrame
    if type(old) == "table" then
        if type(old.CharacterPreviewFrameWidth) == "number" then
            db.previewWidth = ns.Clamp(math.floor(old.CharacterPreviewFrameWidth + 0.5), ns.PREVIEW_MIN, ns.PREVIEW_MAX)
        end
        if old.RestoreFramePosition ~= nil then db.rememberPosition = old.RestoreFramePosition and true or false end
    end
    local minimap = db.MinimapButton
    if type(minimap) == "table" then
        if minimap.Hidden ~= nil then db.showMinimap = not minimap.Hidden end
        if type(minimap.minimapPos) == "number" then db.minimapAngle = minimap.minimapPos % 360 end
    end
    if type(db.LastChangeLogVersion) == "string" and db.LastChangeLogVersion ~= "" and db.lastSeenVersion == nil then
        db.lastSeenVersion = db.LastChangeLogVersion
    end
    db.TransmogFrame, db.MinimapButton, db.LastChangeLogVersion = nil, nil, nil
end

-- showWhatsNew was off by default up to v3.3.4, and that "off" is saved for everyone who has the addon.
-- Turn it on once; a player who turns it off after this keeps it off.
local function TurnOnWhatsNew(db)
    if db.whatsNewTurnedOn then return end
    db.whatsNewTurnedOn = true
    db.showWhatsNew = true
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local events = CreateFrame("Frame")
local handlers = {}

function ns.RegisterEvent(event, fn)
    local list = handlers[event]
    if not list then
        list = {}
        handlers[event] = list
        events:RegisterEvent(event)
    end
    list[#list + 1] = fn
end

events:SetScript("OnEvent", function(_, event, ...)
    local list = handlers[event]
    for i = 1, #list do list[i](event, ...) end
end)

-- Runs fn once a load-on-demand Blizzard addon is loaded; right away if it already is.
local waiting = {} -- [addon name] = { fn, ... }, or false once it is loaded
function ns.OnAddOnLoaded(addon, fn)
    if waiting[addon] == false then
        fn()
    else
        waiting[addon] = waiting[addon] or {}
        waiting[addon][#waiting[addon] + 1] = fn
    end
end

local function AddOnLoaded(addon)
    local list = waiting[addon]
    if not list then return end
    waiting[addon] = false
    for i = 1, #list do list[i]() end
end

-- Blizzard's transmog window usually loads on the first visit to a transmogrifier.
function ns.OnTransmogLoaded(fn)
    ns.OnAddOnLoaded(ns.Compat.TRANSMOG_ADDON, function()
        if TransmogFrame then fn(TransmogFrame) end
    end)
end

ns.RegisterEvent("ADDON_LOADED", function(_, name)
    if name == ADDON then
        ns.isNewInstall = BetterTransmogAccountDB == nil -- no "what's new" on a first install
        local db = BetterTransmogAccountDB or {}
        MigrateV2(db)
        TurnOnWhatsNew(db)
        ns.db = ApplyDefaults(db, ns.DEFAULTS)
        BetterTransmogAccountDB = ns.db
        if ns.OnLoaded then ns.OnLoaded() end
        for addon in pairs(waiting) do
            if ns.Compat.IsAddOnLoaded(addon) then AddOnLoaded(addon) end
        end
    elseif ns.db then
        AddOnLoaded(name)
    end
end)

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------

local function Help()
    ns.Print("Commands: /btm [outfits] | copy | settings | changelog | reset | kofi | help")
    ns.Print("/btm copy: see your target's transmog on your character, in the dressing room.")
    ns.Print(("Running on WoW %s (interface %d)."):format(ns.Compat.flavor, ns.Compat.interface))
end

function ns.RunCommand(msg)
    local cmd = strlower(strtrim(msg or ""))
    if cmd == "" or cmd == "outfits" or cmd == "outfit" or cmd == "fits" then
        if ns.ToggleOutfits then ns.ToggleOutfits() end
    elseif cmd == "copy" then
        if ns.CopyTargetTransmog then ns.CopyTargetTransmog() end
    elseif cmd == "settings" or cmd == "options" or cmd == "config" then
        if ns.OpenSettings then ns.OpenSettings() end
    elseif cmd == "changelog" or cmd == "changes" or cmd == "whatsnew" or cmd == "news" then
        if ns.ToggleChangelog then ns.ToggleChangelog() end
    elseif cmd == "kofi" or cmd == "ko-fi" then
        ns.ShowSupport()
    elseif cmd == "reset" then
        ns.ResetWindow()
    else
        Help()
    end
end

SLASH_BETTERTRANSMOG1 = "/btm"
SLASH_BETTERTRANSMOG2 = "/bettertransmog"
SlashCmdList.BETTERTRANSMOG = ns.RunCommand

-- /rl (reload) was a v2 extra. Many addons provide it, so only add it when nobody else has.
local function IsSlashTaken(command)
    for key in pairs(SlashCmdList) do
        local i = 1
        local alias = _G["SLASH_" .. key .. i]
        while alias do
            if strlower(alias) == command then return true end
            i = i + 1
            alias = _G["SLASH_" .. key .. i]
        end
    end
    return false
end

ns.RegisterEvent("PLAYER_LOGIN", function()
    if not IsSlashTaken("/rl") then
        SLASH_BETTERTRANSMOG_RELOAD1 = "/rl"
        SlashCmdList.BETTERTRANSMOG_RELOAD = function() ReloadUI() end
    end
end)
