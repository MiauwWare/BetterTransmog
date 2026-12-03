-- BetterTransmog: other addons
--
-- BlizzMove: it can also move the transmog window, and the two would fight over its position. The
--   first time both are installed, BetterTransmog asks BlizzMove (through its public API) to leave the
--   transmog window alone and says so in chat. If the player turns it back on in BlizzMove, that choice
--   is kept (and "Enhance the transmog window" can be turned off here instead).
--
-- BetterWardrobe (Better Wardrobe and Transmog): no code needed, by design.
--   * Its buttons sit next to the close button and on the character preview's top-left; ours are on the
--     left of the title bar and the preview's bottom-left, so nothing overlaps.
--   * The grid reflow (Layout.lua) works on any wardrobe tab built on Blizzard's paged grid, so its
--     tabs grow with the window too; tabs built differently are left alone.
--
-- Plumber: its outfit picker opens the transmog window without a transmogrifier and shrinks it. Our
--   changes only apply at a transmogrifier (Window.lua), so the two never touch the window at the same
--   time. PlumberDB is never written. v2 did turn the picker off in PlumberDB; on the update from v2 a
--   one-time chat line says it can be turned back on.

local _, ns = ...

local function HandleBlizzMove()
    local api = _G.BlizzMoveAPI
    if ns.db.blizzMoveHandled or not ns.db.enhanceWindow then return end
    if type(api) ~= "table" or not api.SetFrameDisabled then return end
    ns.db.blizzMoveHandled = true
    local addon, frameName = ns.Compat.TRANSMOG_ADDON, "TransmogFrame"
    local ok, disabled = pcall(api.IsFrameDisabled, api, addon, frameName)
    if ok and disabled then return end
    if pcall(api.SetFrameDisabled, api, addon, frameName, true) then
        ns.Print("BlizzMove will no longer move the transmog window; BetterTransmog moves and resizes it now. "
            .. "(You can turn this back on in BlizzMove's settings.)")
    end
end

local function PlumberNote()
    if not ns.migratedFromV2 then return end
    local plumber = _G.PlumberDB
    if type(plumber) == "table" and plumber.TransmogOutfitSelect == false then
        ns.Print("BetterTransmog 2 turned off Plumber's outfit picker. Version 3 works alongside it, so you can "
            .. "turn it back on in Plumber's settings if you like.")
    end
end

ns.RegisterEvent("PLAYER_LOGIN", HandleBlizzMove)
ns.RegisterEvent("PLAYER_LOGIN", PlumberNote)
