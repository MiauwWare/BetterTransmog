-- BetterTransmog: copy another player's transmog
-- Shows the look another player is wearing on your own character, in Blizzard's dressing room (which can
-- save it as a custom set). Three ways to start it: "Copy transmog" in the right-click menu of players,
-- the "Copy transmog" button on the inspect window, and /btm copy (your target; works in macros).
--
-- How: the game only knows another player's transmog after inspecting them, so we ask once per click
-- (NotifyInspect), wait for INSPECT_READY with that player's GUID, read
-- C_TransmogCollection.GetInspectItemTransmogInfoList right there (it always describes the player
-- inspected last, whoever asked) and open the look with DressUpItemTransmogInfoList, like the inspect
-- window's own "View in Dressing Room" button (which Blizzard hides on Forever). Compared with that
-- button: slots the player has empty are emptied (Blizzard leaves your own gear there), pieces the
-- client still has to load are put on when they arrive, and the look is always the player's you clicked.
--
-- The inspect data is shared with Blizzard's inspect window and other addons, so: never inspect without
-- a click, never call ClearInspectPlayer, and never ask for somebody else while an inspect window is open.
-- Taint: menu entries only through Menu.ModifyMenu; our button is a child of the inspect window that
-- nothing of Blizzard's refers to. ShowUIPanel refuses addon code in combat, so we don't start then.
-- No event is registered while nothing is being copied.

local _, ns = ...
local Compat = ns.Compat

local Copy = {}
ns.CopyTransmog = Copy

local ANSWER_TIMEOUT = 5   -- seconds to wait for the game's answer to an inspect
local ITEMS_TIMEOUT = 15   -- seconds to keep waiting for item data of the look being shown

-- The right-click menus that can belong to another player (UnitPopup menu names). FRIEND is the menu of a
-- player's name in chat: it has no unit, so it only gets the entry when that player can be found nearby.
local MENUS = { "PLAYER", "PARTY", "RAID_PLAYER", "RAID", "ENEMY_PLAYER", "FOCUS", "FRIEND" }

local LABEL = "Copy transmog"

local events                 -- created on first use
local request                -- the inspect being waited for: { guid, name, id }
local loading                -- the look whose item data is still arriving: { actor, frame, slots, id }
local lastID = 0             -- numbers requests and looks, so an old timer never ends a newer one

---------------------------------------------------------------------------
-- Units (GUIDs and names can be secret values: ask Compat.IsSecret first)
---------------------------------------------------------------------------

local function ReadGUID(unit)
    local guid = UnitGUID(unit)
    if Compat.IsSecret(guid) then return nil, true end
    return guid
end

local function ReadName(unit)
    local name = UnitName(unit)
    if Compat.IsSecret(name) or type(name) ~= "string" or name == "" then return "that player" end
    return name
end

local function UnitFromGUID(guid)
    if not UnitTokenFromGUID then return nil end
    local unit = UnitTokenFromGUID(guid)
    if Compat.IsSecret(unit) then return nil end
    return unit
end

-- Is a window showing inspect data of somebody else? (Asking for this player would replace its data.)
local function IsInspectingOther(guid)
    local unit
    if InspectFrame and InspectFrame:IsShown() then
        unit = InspectFrame.unit
    elseif PlayerSpellsFrame and PlayerSpellsFrame:IsShown() and PlayerSpellsFrame.GetInspectUnit then
        unit = PlayerSpellsFrame:GetInspectUnit()
    end
    return unit ~= nil and ReadGUID(unit) ~= guid
end

---------------------------------------------------------------------------
-- Dressing room
---------------------------------------------------------------------------

local function UpdateEvents()
    if request then events:RegisterEvent("INSPECT_READY") else events:UnregisterEvent("INSPECT_READY") end
    if loading then
        events:RegisterEvent("TRANSMOG_COLLECTION_ITEM_UPDATE")
    else
        events:UnregisterEvent("TRANSMOG_COLLECTION_ITEM_UPDATE")
    end
end

local function StopLoading()
    loading = nil
    UpdateEvents()
end

-- Puts one piece on. Returns true while the client is still loading its item: the actor refuses it until
-- then (DataPending) and TRANSMOG_COLLECTION_ITEM_UPDATE fires when the data is there.
local function PutOn(actor, slotID, info)
    local Reason = Enum.ItemTryOnReason
    -- Child items: a paired artifact also fills the off hand (same as Blizzard's DressUpItemTransmogInfoList).
    local result = actor:SetItemTransmogInfo(info, slotID, slotID ~= INVSLOT_MAINHAND)
    return result == (Reason and Reason.DataPending or 3)
end

-- The dressing room Blizzard just used: next to some windows (e.g. the auction house) it is a side panel.
local function GetDressingRoom()
    for _, frame in ipairs({ SideDressUpFrame or false, TransmogAndMountDressupFrame or false, DressUpFrame or false }) do
        if frame and frame:IsVisible() then return frame end
    end
    return nil
end

local function FinishLoading()
    local frame, actor = loading.frame, loading.actor
    -- Closed, or showing something else by now (a pet, a mount, a rebuilt character).
    if not frame:IsVisible() or frame:GetMode() ~= "player" or frame.ModelScene:GetPlayerActor() ~= actor then
        StopLoading()
        return
    end
    local waiting = false
    for slotID, info in pairs(loading.slots) do
        local current = actor:GetItemTransmogInfo(slotID)
        if current and current.appearanceID ~= Constants.Transmog.NoTransmogID then
            loading.slots[slotID] = nil -- the player put something else there meanwhile
        elseif PutOn(actor, slotID, info) then
            waiting = true
        else
            loading.slots[slotID] = nil
        end
    end
    if not waiting then StopLoading() end
end

-- True if the look has at least one piece. Hidden slots count: they are appearances too ("Hidden Helm").
local function HasPieces(list)
    if Compat.IsSecret(list) or type(list) ~= "table" then return false end
    local found = false
    for _, info in ipairs(list) do
        if Compat.IsSecret(info) or Compat.IsSecret(info.appearanceID) then return false end
        if info.appearanceID ~= Constants.Transmog.NoTransmogID then found = true end
    end
    return found
end

local function OpenLook(list, name)
    if loading then StopLoading() end
    -- Without a list, Blizzard's function just opens the dressing room with your character as it is now.
    DressUpItemTransmogInfoList(nil, nil, true)
    local frame = GetDressingRoom()
    local actor = frame and frame.ModelScene:GetPlayerActor()
    if not actor then
        ns.Print("The dressing room can't open right now. Close other windows and try again.")
        return
    end
    -- Take everything off first, so slots that are empty on the other player are empty here too.
    actor:Undress()
    local slots
    for slotID, info in ipairs(list) do
        if info.appearanceID ~= Constants.Transmog.NoTransmogID and PutOn(actor, slotID, info) then
            slots = slots or {}
            slots[slotID] = info
        end
    end
    if not slots then return end
    lastID = lastID + 1
    local id = lastID
    loading = { frame = frame, actor = actor, slots = slots, id = id }
    UpdateEvents()
    C_Timer.After(ITEMS_TIMEOUT, function()
        if not (loading and loading.id == id) then return end
        StopLoading()
        if frame:IsVisible() then
            ns.Print(("Some pieces of %s's transmog did not load. Try again in a moment."):format(name))
        end
    end)
end

---------------------------------------------------------------------------
-- Inspecting
---------------------------------------------------------------------------

-- A reason not to start / finish right now that has nothing to do with the other player.
local function GetBlockedReason()
    if Compat.IsRestricted() then return "You can't copy a transmog during combat." end
    if UnitIsDeadOrGhost("player") then return "You can't copy a transmog while you are dead." end
    return nil
end

local function OnInspectReady(guid)
    if Compat.IsSecret(guid) or guid ~= request.guid then return end
    local name = request.name
    request = nil
    UpdateEvents()
    local blocked = GetBlockedReason()
    if blocked then
        ns.Print(blocked)
        return
    end
    local list = C_TransmogCollection.GetInspectItemTransmogInfoList()
    if HasPieces(list) then
        OpenLook(list, name)
    else
        ns.Print(("The game has no transmog to copy for %s."):format(name))
    end
end

local function CreateEvents()
    events = CreateFrame("Frame")
    events:SetScript("OnEvent", function(_, event, arg)
        if event == "INSPECT_READY" then
            if request then OnInspectReady(arg) end
        elseif loading then
            FinishLoading()
        end
    end)
end

-- Copy the transmog of a unit. wantedGUID: whose menu was clicked (the unit may be somebody else by now).
function Copy.Start(unit, wantedGUID)
    if not Compat.hasCopyTransmog then
        ns.Print("Copying a transmog is not available on this game client.")
        return
    end
    local blocked = GetBlockedReason()
    if blocked then
        ns.Print(blocked)
        return
    end
    if wantedGUID and (not UnitExists(unit) or ReadGUID(unit) ~= wantedGUID) then
        unit = UnitFromGUID(wantedGUID)
        if not unit then
            ns.Print("That player is too far away to copy their transmog.")
            return
        end
    end
    if not UnitExists(unit) then
        ns.Print("Target a player first, then type /btm copy.")
        return
    end
    if not UnitIsPlayer(unit) then
        ns.Print("You can only copy the transmog of players.")
        return
    end
    local guid, secret = ReadGUID(unit)
    if not guid then
        ns.Print(secret and "The game doesn't let addons identify players here. Try again somewhere else."
            or "You can't copy that player's transmog.")
        return
    end
    if guid == ReadGUID("player") then
        ns.Print("That's you! Target another player to copy their transmog.")
        return
    end
    if request and request.guid == guid then return end -- already asked, the answer is on its way

    local name = ReadName(unit)
    if not CanInspect(unit) then
        -- The inspect range is distance index 1.
        if not UnitIsVisible(unit) or not CheckInteractDistance(unit, 1) then
            ns.Print(("%s is too far away to copy their transmog."):format(name))
        else
            ns.Print(("You can't inspect %s, so their transmog can't be copied."):format(name))
        end
        return
    end
    if IsInspectingOther(guid) then
        ns.Print("Close the inspect window first: the game can only inspect one player at a time.")
        return
    end

    if not events then CreateEvents() end
    lastID = lastID + 1
    local id = lastID
    request = { guid = guid, name = name, id = id }
    UpdateEvents()
    C_Timer.After(ANSWER_TIMEOUT, function()
        if not (request and request.id == id) then return end
        request = nil
        UpdateEvents()
        ns.Print(("No answer from the game about %s. Move closer or try again in a moment."):format(name))
    end)
    NotifyInspect(unit)
end

-- /btm copy
function ns.CopyTargetTransmog()
    Copy.Start("target")
end

---------------------------------------------------------------------------
-- Right-click menus
---------------------------------------------------------------------------

-- The unit and GUID a menu is about, or nil if it is not another player who can be inspected.
local function GetMenuPlayer(contextData)
    if type(contextData) ~= "table" then return nil end
    local unit = contextData.unit
    if Compat.IsSecret(unit) then return nil end
    if unit == nil then
        local guid = contextData.guid
        local lineID = contextData.lineID
        if guid == nil and not Compat.IsSecret(lineID) and tonumber(lineID)
            and C_ChatInfo and C_ChatInfo.GetChatLineSenderGUID and C_ChatInfo.IsValidChatLine
            and C_ChatInfo.IsValidChatLine(tonumber(lineID)) then
            guid = C_ChatInfo.GetChatLineSenderGUID(tonumber(lineID))
        end
        if Compat.IsSecret(guid) or type(guid) ~= "string" then return nil end
        unit = UnitFromGUID(guid)
    end
    if not unit or not UnitExists(unit) or not UnitIsPlayer(unit) then return nil end
    -- Enemies can usually not be inspected: only offer it when they can (Blizzard's Inspect never does).
    if UnitCanAttack("player", unit) and not CanInspect(unit) then return nil end
    local guid = ReadGUID(unit)
    if guid ~= nil and guid == ReadGUID("player") then return nil end
    return unit, guid
end

local function AddMenuEntry(_, rootDescription, contextData)
    if not ns.db or not ns.db.copyTransmog then return end
    local unit, guid = GetMenuPlayer(contextData)
    if not unit then return end
    rootDescription:CreateDivider()
    rootDescription:CreateButton(LABEL, function() Copy.Start(unit, guid) end)
end

---------------------------------------------------------------------------
-- Inspect window
---------------------------------------------------------------------------

local inspectButton

function ns.UpdateCopyButton()
    if inspectButton then inspectButton:SetShown(ns.db.copyTransmog) end
end

-- Bottom left, next to the weapon slots: free on both clients (Blizzard's Talents button is on the right,
-- its View in Dressing Room button at the top). 92 px fits left of Forever's three weapon slots.
local function CreateInspectButton()
    local parent = InspectPaperDollFrame
    if inspectButton or not parent then return end
    inspectButton = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    inspectButton:SetSize(92, 20)
    inspectButton:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 8, 11)
    inspectButton:SetFrameLevel(parent:GetFrameLevel() + 10)
    inspectButton:SetNormalFontObject("GameFontNormalSmall")
    inspectButton:SetHighlightFontObject("GameFontHighlightSmall")
    inspectButton:SetText(LABEL)
    inspectButton:SetScript("OnClick", function()
        local unit = InspectFrame and InspectFrame.unit
        if unit then Copy.Start(unit) end
    end)
    inspectButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(LABEL)
        GameTooltip:AddLine("Shows exactly this look on your character in the dressing room, empty slots included. "
            .. "You can save it there as a custom set.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    inspectButton:SetScript("OnLeave", GameTooltip_Hide)
    ns.UpdateCopyButton()
end

---------------------------------------------------------------------------
-- Setup
---------------------------------------------------------------------------

if Compat.hasCopyTransmog then
    if Menu and Menu.ModifyMenu then
        for _, which in ipairs(MENUS) do
            Menu.ModifyMenu("MENU_UNIT_" .. which, AddMenuEntry)
        end
    end
    -- The inspect window is load-on-demand. (Core registered ADDON_LOADED first: ns.db exists after our own.)
    ns.RegisterEvent("ADDON_LOADED", function(_, name)
        if ns.db and InspectPaperDollFrame and not inspectButton
            and (name == Compat.INSPECT_ADDON or Compat.IsAddOnLoaded(Compat.INSPECT_ADDON)) then
            CreateInspectButton()
        end
    end)
end
