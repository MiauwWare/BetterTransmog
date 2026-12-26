-- BetterTransmog: outfit preview (the collapsible right side of the Outfits window)
-- Shows a saved outfit on your character without wearing it: clicking an outfit's name in the list
-- shows it here (its icon wears it: Outfits.lua). The expand/collapse button in the window's title bar opens and
-- closes the preview (open by default, remembered).
--
-- How: an outfit's appearances can only be read for the "viewed" outfit (the one Blizzard's transmog
-- window is editing), so a preview calls C_TransmogOutfitInfo.ChangeViewedOutfit (not protected) and
-- reads each slot with GetViewedOutfitSlotInfo, then dresses the player actor of our own model scene
-- (Blizzard's transmog scene 290: same camera, drag to turn, scroll to zoom, hover buttons).
-- Taint: Blizzard's transmog window only listens to the VIEWED_TRANSMOG_OUTFIT_* events while it is
-- shown, so we never preview while it is shown (it owns the viewed outfit then, with pending changes).
-- When it opens, it views the active outfit again by itself, so we don't restore anything.
-- Nothing is built until the preview first opens. No OnUpdate, no timers.

local _, ns = ...
local Compat = ns.Compat

local Preview = {}
ns.OutfitPreview = Preview

Preview.WIDTH = 330           -- added to the Outfits window while open: default and minimum
Preview.MIN_HEIGHT = 440      -- the window's minimum height while open
-- The width follows the window's height within these limits, so the preview never gets long and thin or
-- wider than it is tall.
Preview.MIN_RATIO, Preview.MAX_RATIO = 0.5, 0.9
local EQUIPPED = 0            -- "show equipped gear" (same id PickupOutfit uses for it)
Preview.EQUIPPED = EQUIPPED

local MODEL_SCENE_ID = 290    -- Blizzard's transmog character preview scene
local BACKGROUND = "transmog-locationbg"

-- Inventory slots an outfit covers. Ranged (18) is left out: the model shows main/off hand.
local SLOTS = { 1, 3, 15, 5, 4, 19, 9, 10, 6, 7, 8, 16, 17 }
local MAIN_HAND, OFF_HAND = 16, 17

local area, scene, owner
local previewID   -- outfit shown (EQUIPPED for your gear), nil = nothing yet
local onChanged   -- called when previewID changes or the preview opens/closes

function Preview.IsSupported()
    return Compat.hasOutfitPreview
end

---------------------------------------------------------------------------
-- Reading an outfit
---------------------------------------------------------------------------

local function NoTransmogID()
    return Constants and Constants.Transmog and Constants.Transmog.NoTransmogID or 0
end

-- The appearance (item modified appearance id) of what is equipped in a slot, ignoring transmog.
local function BaseSourceID(invSlot)
    local link = GetInventoryItemLink("player", invSlot)
    if not (link and C_TransmogCollection and C_TransmogCollection.GetItemInfo) then return nil end
    local _, sourceID = C_TransmogCollection.GetItemInfo(link)
    return sourceID
end

local function SlotInfo(slot, transmogType, option)
    local ok, info = pcall(C_TransmogOutfitInfo.GetViewedOutfitSlotInfo, slot, transmogType, option)
    if ok and type(info) == "table" then return info end
    return nil
end

local function IsRangedCategory(categoryID)
    local T = Enum.TransmogCollectionType
    return T ~= nil and (categoryID == T.Bow or categoryID == T.Gun or categoryID == T.Crossbow)
end

-- What to put in each inventory slot for the viewed outfit: { [invSlot] = { info = ItemTransmogInfo,
-- noSlot = true for ranged main hands } }, missing = undress. outfitID EQUIPPED = plain gear.
local function BuildLook(outfitID)
    local O = C_TransmogOutfitInfo
    local NONE = NoTransmogID()
    local DisplayType = Enum.TransmogOutfitDisplayType
    local OptionNone = Enum.TransmogOutfitSlotOption and Enum.TransmogOutfitSlotOption.None or 0
    local look = {}
    for _, invSlot in ipairs(SLOTS) do
        local appearanceID, secondaryID, illusionID = NONE, NONE, NONE
        local hidden = false
        local slot = outfitID ~= EQUIPPED and O.GetTransmogOutfitSlotFromInventorySlot(invSlot - 1) or nil
        if slot then
            local option = O.GetEquippedSlotOptionFromTransmogSlot and O.GetEquippedSlotOptionFromTransmogSlot(slot)
                or OptionNone
            local info = SlotInfo(slot, Enum.TransmogType.Appearance, option)
            local shown = info and info.displayType ~= (DisplayType and DisplayType.Unassigned)
                and info.displayType ~= (DisplayType and DisplayType.Equipped)
            if shown and info.transmogID and info.transmogID ~= NONE then
                appearanceID = info.transmogID
            end
            hidden = info ~= nil and DisplayType ~= nil and info.displayType == DisplayType.Hidden
            local linked = O.GetLinkedSlotInfo and O.GetLinkedSlotInfo(slot)
            if linked and linked.primarySlotInfo and linked.primarySlotInfo.slot == slot and linked.secondarySlotInfo then
                local second = SlotInfo(linked.secondarySlotInfo.slot, linked.secondarySlotInfo.type, option)
                if second and second.transmogID then secondaryID = second.transmogID end
            end
            if invSlot == MAIN_HAND or invSlot == OFF_HAND then
                local illusion = SlotInfo(slot, Enum.TransmogType.Illusion, option)
                if illusion and illusion.transmogID then illusionID = illusion.transmogID end
            end
        end
        -- Unassigned / "equipped" slots show the item you wear there.
        if appearanceID == NONE and not hidden then appearanceID = BaseSourceID(invSlot) or NONE end
        if appearanceID ~= NONE then
            local entry = { info = ItemUtil.CreateItemTransmogInfo(appearanceID, secondaryID, illusionID) }
            if invSlot == MAIN_HAND and O.GetItemModifiedAppearanceEffectiveCategory then
                local category = O.GetItemModifiedAppearanceEffectiveCategory(appearanceID)
                local T = Enum.TransmogCollectionType
                if entry.info.ConfigureSecondaryForMainHand then
                    entry.info:ConfigureSecondaryForMainHand(T ~= nil and category == T.Paired)
                end
                entry.noSlot = IsRangedCategory(category)
            end
            look[invSlot] = entry
        end
    end
    return look
end

---------------------------------------------------------------------------
-- Model
---------------------------------------------------------------------------

local function GetActor()
    return scene and scene.GetPlayerActor and scene:GetPlayerActor() or nil
end

-- (Re)build the character: on open, and when your gear or form changes.
local function LoadCharacter()
    local actor = GetActor()
    if not actor then return end
    local nativeForm = PlayerUtil and PlayerUtil.ShouldUseNativeFormInModelScene
        and PlayerUtil.ShouldUseNativeFormInModelScene() or nil
    actor:SetModelByUnit("player", false, true, false, nativeForm)
end

-- The zoom is remembered per character (races differ in size), as the camera's distance: its percentage
-- depends on the zoom range, which "Extended zoom" changes. Read when the preview hides or you log out,
-- so every way of zooming counts (wheel, buttons, gamepad, reset).
local function ZoomCamera()
    local camera = scene and scene.GetActiveCamera and scene:GetActiveCamera()
    return camera and camera.GetZoomDistance and camera.SetZoomDistance and camera or nil
end

local function SaveZoom()
    local camera, guid = ZoomCamera(), UnitGUID("player")
    local distance = camera and camera:GetZoomDistance()
    if guid and type(distance) == "number" then ns.db.outfitPreviewZoom[guid] = distance end
end

-- After the scene's camera is set up (which starts at Blizzard's distance). The camera keeps it within
-- its zoom range.
local function RestoreZoom()
    local camera, guid = ZoomCamera(), UnitGUID("player")
    local distance = guid and ns.db.outfitPreviewZoom[guid]
    if not (camera and type(distance) == "number") then return end
    camera:SetZoomDistance(distance)
    if camera.SnapToTargetInterpolationZoom then camera:SnapToTargetInterpolationZoom() end -- no zoom animation
end

-- The look still waiting for item data (see Dress), re-applied on TRANSMOG_COLLECTION_ITEM_UPDATE.
local pendingLook
-- The look last read for previewID (compared when the viewed outfit's slots refresh).
local dressedLook

-- SetItemTransmogInfo refuses an appearance whose item isn't in the client's cache yet: it returns
-- Enum.ItemTryOnReason.DataPending, starts loading it and leaves the slot as it was (i.e. showing the
-- previous outfit's piece). So such a slot is undressed for now and the whole look is put on again
-- when the data arrives (Blizzard's DressUp custom set panel does the same).
local function Dress(look)
    local actor = GetActor()
    if not actor then return end
    local Reason = Enum.ItemTryOnReason
    local DATA_PENDING = Reason and Reason.DataPending or 3
    local waiting = false
    for _, invSlot in ipairs(SLOTS) do
        local entry = look[invSlot]
        if entry then
            local ok, result = pcall(actor.SetItemTransmogInfo, actor, entry.info, not entry.noSlot and invSlot or nil)
            if ok and result == DATA_PENDING then
                waiting = true
                actor:UndressSlot(invSlot)
            end
        else
            actor:UndressSlot(invSlot)
        end
    end
    pendingLook = waiting and look or nil
end

local function SameLook(a, b)
    if not (a and b) then return false end
    for _, invSlot in ipairs(SLOTS) do
        local x, y = a[invSlot], b[invSlot]
        if (x == nil) ~= (y == nil) then return false end
        if x and not (x.noSlot == y.noSlot and x.info:IsEqual(y.info)) then return false end
    end
    return true
end

local function SetMessage(text)
    area.Message:SetText(text or "")
    area.Message:SetShown(text ~= nil)
    scene:SetShown(text == nil)
end

-- hint: a third line telling how to wear what the preview shows (nil when you wear it already).
local function SetHeader(title, subtitle, hint)
    area.Title:SetText(title or "")
    area.Subtitle:SetText(subtitle or "")
    area.Hint:SetText(hint or "")
    -- No subtitle: the hint moves up under the title.
    local above = (subtitle and subtitle ~= "") and area.Subtitle or area.Title
    area.Hint:ClearAllPoints()
    area.Hint:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -4)
    area.Hint:SetPoint("TOPRIGHT", above, "BOTTOMRIGHT", 0, -4)
end

local function SituationText(categories)
    if type(categories) ~= "table" or #categories == 0 then return nil end
    return table.concat(categories, TRANSMOG_SITUATION_CATEGORY_LIST_SEPARATOR or ", ")
end

local function TransmogWindowShown()
    return TransmogFrame ~= nil and TransmogFrame:IsShown()
end

-- An outfit's look (see BuildLook), or nil and a reason: "transmog" (Blizzard's transmog window is
-- open and owns the viewed outfit) or "unavailable" (the client wouldn't switch to it).
local function ReadLook(outfitID)
    if outfitID ~= EQUIPPED then
        if TransmogWindowShown() then return nil, "transmog" end
        pcall(C_TransmogOutfitInfo.ChangeViewedOutfit, outfitID)
        if C_TransmogOutfitInfo.GetCurrentlyViewedOutfitID() ~= outfitID then return nil, "unavailable" end
    end
    return BuildLook(outfitID)
end

local WEARING = "|cff7fd17fWearing now|r"
local HINT_WEAR = "Click its icon in the list to wear it."
local HINT_GEAR = "Click its icon in the list to show your gear."

local function Show(outfitID)
    if not (area and scene) then return end
    previewID = outfitID
    pendingLook, dressedLook = nil, nil -- a look still loading for the previous outfit must not come back
    if onChanged then onChanged() end
    local O = C_TransmogOutfitInfo
    if outfitID == nil then
        SetHeader("Preview", nil, nil)
        SetMessage("Click an outfit's name in the list to see it here.")
        return
    end
    if outfitID == EQUIPPED then
        local name = TRANSMOG_SHOW_EQUIPPED_GEAR
            or C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(Compat.CLEAR_OUTFIT_SPELL_ID)
        local wearing = O.IsEquippedGearOutfitDisplayed()
        SetHeader(name or "Show equipped gear", wearing and WEARING or "Your gear without an outfit",
            not wearing and HINT_GEAR or nil)
    else
        local info = O.GetOutfitInfo and O.GetOutfitInfo(outfitID)
        local wearing = O.GetActiveOutfitID() == outfitID and not O.IsEquippedGearOutfitDisplayed()
        local sub = SituationText(info and info.situationCategories)
        if wearing then sub = sub and (WEARING .. "  ·  " .. sub) or WEARING end
        SetHeader(info and info.name or "", sub, not wearing and HINT_WEAR or nil)
    end
    local look, reason = ReadLook(outfitID)
    if not look then
        SetMessage(reason == "transmog" and "Close the transmog window to preview outfits here."
            or "This outfit can't be previewed right now.")
        return
    end
    SetMessage(nil)
    dressedLook = look
    Dress(look)
end

---------------------------------------------------------------------------
-- Area (built on first open)
---------------------------------------------------------------------------

local function Reread()
    if Preview.IsOpen() then Show(previewID) end
end

-- ChangeViewedOutfit switches the viewed outfit at once, but the client may fill in that outfit's
-- slots later (from the server, the first time an outfit is viewed this session): until then
-- GetViewedOutfitSlotInfo still answers with the previously viewed outfit's appearances for those
-- slots. Each arrival fires VIEWED_TRANSMOG_OUTFIT_SLOT_REFRESH; Blizzard's transmog window re-reads
-- its slots on it, and so do we (coalesced to once per frame, reading only: no ChangeViewedOutfit).
local refreshQueued = false

local function RefreshFromViewed()
    refreshQueued = false
    if not Preview.IsOpen() or previewID == nil or previewID == EQUIPPED then return end
    if TransmogWindowShown() then return end -- it owns the viewed outfit
    if C_TransmogOutfitInfo.GetCurrentlyViewedOutfitID() ~= previewID then return end
    local look = BuildLook(previewID)
    if SameLook(look, dressedLook) then return end
    dressedLook = look
    Dress(look)
end

local VIEWED_EVENTS = {
    VIEWED_TRANSMOG_OUTFIT_CHANGED = true,
    VIEWED_TRANSMOG_OUTFIT_SLOT_REFRESH = true,
    VIEWED_TRANSMOG_OUTFIT_SECONDARY_SLOTS_CHANGED = true,
}

local function OnEvent(_, event, arg)
    if event == "PLAYER_LOGOUT" then -- also /reload: OnHide doesn't run then
        SaveZoom()
        return
    end
    if event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
        -- The transmog window closed: it no longer owns the viewed outfit. Look once it is hidden.
        local types = Enum.PlayerInteractionType
        if types and arg == types.Transmogrifier then C_Timer.After(0, Reread) end
        return
    end
    if VIEWED_EVENTS[event] then
        if not refreshQueued then
            refreshQueued = true
            C_Timer.After(0, RefreshFromViewed)
        end
        return
    end
    if event == "TRANSMOG_COLLECTION_ITEM_UPDATE" then
        -- Item data arrived: finish dressing the shown look (no need to read the outfit again).
        if pendingLook then Dress(pendingLook) end
        return
    end
    if event == "PLAYER_EQUIPMENT_CHANGED" or event == "UNIT_MODEL_CHANGED" then LoadCharacter() end
    Reread() -- saved outfits, the worn outfit or your gear changed
end

local function OnSizeChanged(self, width, height)
    if ns.Layout and ns.Layout.FitBackground then
        ns.Layout.FitBackground(self.Background, BACKGROUND, width, height)
    end
end

local function CreateArea()
    area = CreateFrame("Frame", nil, owner)
    area:Hide()
    area:SetPoint("TOPLEFT", owner, "TOPLEFT", owner.listWidth, -owner.contentTop)
    area:SetPoint("BOTTOMRIGHT", owner, "BOTTOMRIGHT", -owner.contentInset, owner.contentInset)
    area:SetClipsChildren(true)

    -- Same backdrop as the character preview in Blizzard's transmog window.
    area.Background = area:CreateTexture(nil, "BACKGROUND")
    area.Background:SetAllPoints()
    if not (C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(BACKGROUND)) then
        area.Background:SetColorTexture(0.05, 0.05, 0.07, 1)
    else
        area.Background:SetAtlas(BACKGROUND, false)
    end
    area:SetScript("OnSizeChanged", OnSizeChanged)

    -- Shade under the header so the name reads on any background.
    local shade = area:CreateTexture(nil, "BORDER")
    shade:SetPoint("TOPLEFT")
    shade:SetPoint("TOPRIGHT")
    shade:SetHeight(84)
    shade:SetColorTexture(1, 1, 1, 1)
    if shade.SetGradient and CreateColor then
        shade:SetGradient("VERTICAL", CreateColor(0, 0, 0, 0), CreateColor(0, 0, 0, 0.75))
    else
        shade:SetColorTexture(0, 0, 0, 0.35)
    end

    local ok, s = pcall(CreateFrame, "ModelScene", nil, area, "PanningModelSceneMixinTemplate")
    scene = ok and s or nil
    if scene then
        scene:SetAllPoints()
        if scene.GetCameraFieldOfView and scene.SetCameraFieldOfView then
            local fov = scene:GetCameraFieldOfView()
            local function FitCamera() ns.Layout.FitCamera(scene, fov, ns.Layout.PREVIEW_ASPECT) end
            scene:HookScript("OnSizeChanged", FitCamera)
            FitCamera()
        end
        if ns.HookExtendedZoom then ns.HookExtendedZoom(scene) end -- also after its reset button
        local okControls, controls = pcall(CreateFrame, "Frame", nil, scene, "ModelSceneControlFrameTemplate")
        if okControls and controls and controls.SetModelScene then
            controls:SetPoint("BOTTOM", 0, 14)
            controls:SetModelScene(scene)
            scene.ControlFrame = controls -- our own frame: the mixin shows it while the mouse is over the scene
        end
    end

    -- Header above the scene (the scene eats the mouse, the text doesn't need it).
    local header = CreateFrame("Frame", nil, area)
    header:SetAllPoints()
    header:SetFrameLevel((scene or area):GetFrameLevel() + 5)

    area.Title = header:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    area.Title:SetPoint("TOPLEFT", 14, -12)
    area.Title:SetPoint("TOPRIGHT", -14, -12)
    area.Title:SetJustifyH("LEFT")
    area.Title:SetWordWrap(false)

    area.Subtitle = header:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    area.Subtitle:SetPoint("TOPLEFT", area.Title, "BOTTOMLEFT", 0, -4)
    area.Subtitle:SetPoint("TOPRIGHT", area.Title, "BOTTOMRIGHT", 0, -4)
    area.Subtitle:SetJustifyH("LEFT")
    area.Subtitle:SetWordWrap(false)
    area.Subtitle:SetTextColor(0.82, 0.82, 0.82)

    area.Hint = header:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    area.Hint:SetPoint("TOPLEFT", area.Subtitle, "BOTTOMLEFT", 0, -4)
    area.Hint:SetPoint("TOPRIGHT", area.Subtitle, "BOTTOMRIGHT", 0, -4)
    area.Hint:SetJustifyH("LEFT")
    area.Hint:SetWordWrap(false)

    area.Message = header:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    area.Message:SetPoint("LEFT", 24, 0)
    area.Message:SetPoint("RIGHT", -24, 0)
    area.Message:Hide()

    if not scene then
        area.Message:SetText("The preview is not available on this client.")
        area.Message:Show()
        return
    end

    area:SetScript("OnEvent", OnEvent)
    area:SetScript("OnShow", function(a)
        a:RegisterEvent("TRANSMOG_OUTFITS_CHANGED")
        a:RegisterEvent("TRANSMOG_DISPLAYED_OUTFIT_CHANGED")
        a:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
        a:RegisterUnitEvent("UNIT_MODEL_CHANGED", "player")
        a:RegisterEvent("PLAYER_INTERACTION_MANAGER_FRAME_HIDE")
        a:RegisterEvent("TRANSMOG_COLLECTION_ITEM_UPDATE")
        a:RegisterEvent("PLAYER_LOGOUT")
        for event in pairs(VIEWED_EVENTS) do pcall(a.RegisterEvent, a, event) end
        scene:TransitionToModelSceneID(MODEL_SCENE_ID, CAMERA_TRANSITION_TYPE_IMMEDIATE,
            CAMERA_MODIFICATION_TYPE_DISCARD, true)
        RestoreZoom()
        LoadCharacter()
        Reread() -- the outfit may have changed while the window was closed
    end)
    area:SetScript("OnHide", function(a)
        a:UnregisterAllEvents()
        SaveZoom()
        pendingLook, dressedLook = nil, nil -- OnShow reads and dresses again
    end)
end

---------------------------------------------------------------------------
-- API for the Outfits window
---------------------------------------------------------------------------

-- window: the Outfits window. It sets window.listWidth (where the preview starts), contentTop and
-- contentInset (its inner margins). changed: called when the previewed outfit changes or the
-- preview opens/closes.
function Preview.Attach(window, changed)
    owner, onChanged = window, changed
end

-- The preview's width in a window this tall: the wanted one (nil = default), kept within the limits.
function Preview.FitWidth(wanted, height)
    local min = math.max(Preview.WIDTH, height * Preview.MIN_RATIO)
    return math.floor(ns.Clamp(wanted or Preview.WIDTH, min, math.max(min, height * Preview.MAX_RATIO)) + 0.5)
end

function Preview.IsOpen()
    return area ~= nil and area:IsShown()
end

function Preview.GetPreviewedID()
    return Preview.IsOpen() and previewID or nil
end

-- Shows or hides the preview area. The Outfits window sizes itself around it and saves the state.
-- outfitID (optional, when showing): the outfit to show. Else the last one, or (nothing chosen yet)
-- what you wear now.
function Preview.SetShown(shown, outfitID)
    if not (owner and Preview.IsSupported()) then return end
    if shown then
        if not area then CreateArea() end
        if outfitID ~= nil then
            previewID = outfitID
            if area:IsShown() then Show(outfitID) end -- already open: OnShow won't run
        elseif previewID == nil then
            local O = C_TransmogOutfitInfo
            local id = O.IsEquippedGearOutfitDisplayed() and EQUIPPED or O.GetActiveOutfitID()
            if id ~= EQUIPPED and (not id or id == 0) then id = nil end
            previewID = id
        end
        area:Show() -- OnShow reads the outfit
    elseif area then
        area:Hide()
    end
    if onChanged then onChanged() end
end

-- A row was clicked (EQUIPPED = your gear): show that outfit right away.
function Preview.Select(outfitID)
    if not Preview.IsOpen() or outfitID == nil or outfitID == previewID then return end
    Show(outfitID)
end

-- A chat link for an outfit (EQUIPPED = your gear), or nil and a reason ("transmog", "unavailable",
-- "unsupported"). Shift-click on a row in the Outfits window. Works with the preview closed too.
function Preview.GetLink(outfitID)
    if not (Preview.IsSupported() and Compat.CanLinkOutfits()) then return nil, "unsupported" end
    local look, reason = ReadLook(outfitID)
    if not look then return nil, reason end
    local list = {}
    for invSlot = 1, INVSLOT_LAST_EQUIPPED or 19 do
        local entry = look[invSlot]
        list[invSlot] = entry and entry.info or ItemUtil.CreateItemTransmogInfo(0, 0, 0)
    end
    local ok, link = pcall(C_TransmogCollection.GetCustomSetHyperlinkFromItemTransmogInfoList, list)
    if ok and type(link) == "string" and link ~= "" then return link end
    return nil, "unavailable"
end
