-- BetterTransmog: other addons
--
-- BlizzMove: it can also move the transmog window, Collections window and dressing room, and the two would fight
--   over their position. The first time both are installed, BetterTransmog asks BlizzMove (through its public API)
--   to leave each of them alone and says so in chat. If the player turns one back on in BlizzMove, that choice
--   is kept (and "Enhance the ..." can be turned off here instead).
--
-- BetterWardrobe (Better Wardrobe and Transmog): no code needed here.
--   * Its buttons sit next to the close button and on the character preview's top-left; ours are on the
--     left of the title bar and the preview's bottom-left, so nothing overlaps.
--   * The grid reflow (Layout.lua) works on any wardrobe tab built on Blizzard's paged grid, so its
--     tabs grow with the window too; tabs built differently are left alone.
--   * Its page controls in the transmog window are replaced by ours (TakeOver in PageSelect.lua).
--   * On the Collections window's Appearances tab it shows its own frame instead of Blizzard's: that keeps its
--     size, grid and tools (we only act while Blizzard's WardrobeCollectionFrame is shown). Its button to switch
--     between the two sits next to the close button, which our drag handle leaves free.
--   * It sets the dressing room's size again after every item you try on; DressingRoom.lua puts the player's back.
--
-- Plumber: its "Outfit Collection: Quick Access" module hooks the transmog window's OnShow after us and
--   puts Blizzard's full window back on every open: fixed size, every panel shown, and the help button
--   on top of our outfit list button. So while "Enhance the transmog window" is on, that module is
--   locked off: its saved setting is turned off (with a chat line) and its row in Plumber's settings is
--   greyed out with the reason. With "Enhance" off, the player can turn it on again. See below.

local _, ns = ...

-- flag: the saved "BlizzMove was told once" flag. addon: the one the window comes from (nil: always loaded).
-- what: the window's name for the player.
local function TakeFromBlizzMove(flag, addon, frameName, what)
    local api = _G.BlizzMoveAPI
    if ns.db[flag] or type(api) ~= "table" or not api.SetFrameDisabled then return end
    ns.db[flag] = true
    local ok, disabled = pcall(api.IsFrameDisabled, api, addon, frameName)
    if ok and disabled then return end
    if pcall(api.SetFrameDisabled, api, addon, frameName, true) then
        ns.Print(("BlizzMove will no longer move the %s; BetterTransmog moves and resizes it now. "
            .. "(You can turn this back on in BlizzMove's settings.)"):format(what))
    end
end

local function HandleBlizzMove()
    if ns.db.enhanceWindow then
        TakeFromBlizzMove("blizzMoveHandled", ns.Compat.TRANSMOG_ADDON, "TransmogFrame", "transmog window")
    end
    if ns.db.enhanceCollections then
        TakeFromBlizzMove("blizzMoveCollections", ns.Compat.COLLECTIONS_ADDON, "CollectionsJournal", "Collections window")
    end
    if ns.db.enhanceDressingRoom then
        TakeFromBlizzMove("blizzMoveDressingRoom", nil, "DressUpFrame", "dressing room")
    end
end

---------------------------------------------------------------------------
-- Plumber: lock its "Outfit Collection: Quick Access" module off
---------------------------------------------------------------------------
-- Plumber has no API for this. What we rely on (checked with 1.9.7 h; anything missing is skipped):
--   * PlumberDB.TransmogOutfitSelect: the module's setting. Plumber is in OptionalDeps, so its saved data
--     is ready before ours, and it starts its modules at PLAYER_ENTERING_WORLD: turned off at
--     PLAYER_LOGIN, the module never starts. Once it has hooked the transmog window only a reload undoes it.
--   * Its settings panel, an unnamed frame. Each row holds its module's data table, where Plumber
--     supports getOverrideState (false = always off: greyed out, not clickable) and descriptionFunc
--     (text added to the description). We set those two on this one module.
-- If the panel ever changes and the row can't be greyed out, the setting is still turned off each login.

local PLUMBER_KEY = "TransmogOutfitSelect"
local PLUMBER_NAME = "\"Outfit Collection: Quick Access\""
local PLUMBER_LOCK_TEXT = "|cffd4641cLocked by BetterTransmog: this feature conflicts with its transmog window. To use it, "
    .. "turn off \"Enhance the transmog window\" in BetterTransmog's settings (/btm settings).|r"

local plumberPanel  -- Plumber's settings panel
local plumberModule -- the module's data table, once its row has been listed

local function IsPlumberLocked()
    return ns.db.enhanceWindow and true or false
end

local function RefreshPlumberPanel()
    if not plumberModule then return end
    if plumberPanel.UpdateSettingsEntries then plumberPanel:UpdateSettingsEntries() end
    if plumberPanel.previewedModuleData == plumberModule and plumberPanel.RefreshPreview then
        plumberPanel:RefreshPreview()
    end
end

local function LockPlumberModule(data)
    plumberModule = data
    local getState, getText = data.getOverrideState, data.descriptionFunc
    data.getOverrideState = function()
        if IsPlumberLocked() then return false end
        if getState then return getState() end
    end
    data.descriptionFunc = function()
        local text = getText and getText()
        if not IsPlumberLocked() then return text end
        return text and (text .. "\n\n" .. PLUMBER_LOCK_TEXT) or PLUMBER_LOCK_TEXT
    end
end

-- Plumber's module list was built. Its rows are only filled when scrolled into view, by a function that
-- hands the module's data to the row: hand it a stand-in row to find ours.
local function OnPlumberListBuilt(panel)
    if plumberModule then return end
    local view = panel.ModuleTab and panel.ModuleTab.ScrollView
    local content = view and view.content
    if type(content) ~= "table" then return end
    local found
    local row = { SetData = function(_, data)
        if type(data) == "table" and data.dbKey == PLUMBER_KEY then found = data end
    end }
    for _, info in ipairs(content) do
        if info.templateKey == "Entry" and info.setupFunc then
            if not pcall(info.setupFunc, row) then return end -- not the list we know
            if found then
                LockPlumberModule(found)
                RefreshPlumberPanel()
                return
            end
        end
    end
end

local function HookPlumberPanel()
    for _, child in ipairs({ UIParent:GetChildren() }) do
        if not child:IsForbidden() and child.ModuleTab and child.RefreshFeatureList and child.ShowFeaturePreview then
            plumberPanel = child
            hooksecurefunc(child, "RefreshFeatureList", OnPlumberListBuilt)
            return
        end
    end
end

-- Turns the module off if it is on. Returns true if it was.
local function DisablePlumberModule()
    local db = _G.PlumberDB
    if type(db) ~= "table" or not db[PLUMBER_KEY] then return false end
    db[PLUMBER_KEY] = false
    return true
end

local function HandlePlumber()
    if not ns.Compat.IsAddOnLoaded("Plumber") then return end
    HookPlumberPanel()
    if IsPlumberLocked() and DisablePlumberModule() then
        ns.Print("Turned off Plumber's " .. PLUMBER_NAME .. " because it conflicts with the enhanced transmog window. "
            .. "It stays off while \"Enhance the transmog window\" is on (/btm settings).")
    end
end

-- "Enhance the transmog window" was switched.
function ns.UpdatePlumberLock()
    if not ns.Compat.IsAddOnLoaded("Plumber") then return end
    if IsPlumberLocked() and DisablePlumberModule() then
        ns.Print("Turned off Plumber's " .. PLUMBER_NAME .. " because it conflicts with the enhanced transmog window. "
            .. "|cffffd100Type /reload to finish.|r")
    end
    RefreshPlumberPanel()
end

ns.RegisterEvent("PLAYER_LOGIN", HandleBlizzMove)
ns.RegisterEvent("PLAYER_LOGIN", HandlePlumber)
