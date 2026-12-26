-- BetterTransmog: Compat
-- The ONLY place that knows which WoW client the addon runs on. Every difference between clients is
-- answered here; the other files ask ns.Compat and never test the client themselves.
--
-- Supported: WoW Forever (## Interface 16xxx) and Retail (## Interface 12xxxx). Both run the modern
-- client with the same outfit-based transmog UI (Blizzard_Transmog, C_TransmogOutfitInfo), so today
-- almost nothing differs. Rule of thumb: detect by capability (does the API exist?), not by version,
-- and make unknown cases harmless (a missing API turns the feature off, it never errors).

local _, ns = ...

local Compat = {}
ns.Compat = Compat

local interface = select(4, GetBuildInfo()) or 0

Compat.interface = interface
Compat.isForever = interface >= 16000 and interface < 20000
Compat.isRetail = not Compat.isForever and WOW_PROJECT_ID == WOW_PROJECT_MAINLINE
-- Short client name, for chat output / bug reports.
Compat.flavor = Compat.isRetail and "Retail" or Compat.isForever and "Forever" or "Classic"

---------------------------------------------------------------------------
-- AddOns
---------------------------------------------------------------------------

local C_AddOns = C_AddOns
Compat.IsAddOnLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
Compat.GetAddOnMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
-- Returns loaded, reason ("DISABLED", "MISSING", ...).
Compat.LoadAddOn = (C_AddOns and C_AddOns.LoadAddOn) or LoadAddOn

-- Blizzard's transmog window lives in this load-on-demand addon (TransmogFrame).
Compat.TRANSMOG_ADDON = "Blizzard_Transmog"
-- And the Collections window in this one (CollectionsJournal, WardrobeCollectionFrame).
Compat.COLLECTIONS_ADDON = "Blizzard_Collections"

---------------------------------------------------------------------------
-- Time
---------------------------------------------------------------------------

-- Seconds, with enough precision to limit the work done in one frame (GetTime only changes per frame).
Compat.Now = GetTimePreciseSec or function() return debugprofilestop() / 1000 end

---------------------------------------------------------------------------
-- Secret values (12.0+)
---------------------------------------------------------------------------

-- Some APIs return "secret" values during combat that addon code must not compare or do maths with.
Compat.IsSecret = issecretvalue or function() return false end

---------------------------------------------------------------------------
-- Outfits
---------------------------------------------------------------------------

local OutfitInfo = C_TransmogOutfitInfo
local outfitConsts = Constants and Constants.TransmogOutfitDataConsts

-- The Outfits window needs these (its rows use the secure "outfit" action, which calls ChangeToOutfit
-- and ClearOutfit); without them it stays off (and says so).
Compat.hasOutfits = type(OutfitInfo) == "table" and OutfitInfo.GetOutfitsInfo ~= nil
    and OutfitInfo.ChangeToOutfit ~= nil and OutfitInfo.ClearOutfit ~= nil

-- The "change outfit" spell: its cooldown is the outfit swap cooldown.
Compat.OUTFIT_SPELL_ID = outfitConsts and outfitConsts.EQUIP_TRANSMOG_OUTFIT_MANUAL_SPELL_ID or 1247613
-- The "show equipped gear" spell (the Outfits window's top row).
Compat.CLEAR_OUTFIT_SPELL_ID = outfitConsts and outfitConsts.CLEAR_TRANSMOG_OUTFIT_MANUAL_SPELL_ID or 1247917
Compat.hasOutfitTooltip = GameTooltip and GameTooltip.SetOutfit ~= nil
-- Is an action slot filled (Outfits.lua borrows an empty one to lock outfits).
Compat.HasAction = (C_ActionBar and C_ActionBar.HasAction) or HasAction
-- Building a tooltip from C_TooltipInfo data with a per-line filter (Outfits.lua drops the lock hint).
Compat.hasTooltipInfo = type(C_TooltipInfo) == "table" and GameTooltip ~= nil and GameTooltip.ProcessInfo ~= nil

-- Outfit preview (OutfitPreview.lua): reads a saved outfit through the "viewed" outfit and dresses a
-- model with it.
Compat.hasOutfitPreview = Compat.hasOutfits and OutfitInfo.ChangeViewedOutfit ~= nil
    and OutfitInfo.GetViewedOutfitSlotInfo ~= nil and OutfitInfo.GetCurrentlyViewedOutfitID ~= nil
    and OutfitInfo.GetTransmogOutfitSlotFromInventorySlot ~= nil
    and type(ItemUtil) == "table" and ItemUtil.CreateItemTransmogInfo ~= nil
    and Enum ~= nil and Enum.TransmogType ~= nil

function Compat.IsAtTransmogNPC()
    return C_Transmog ~= nil and C_Transmog.IsAtTransmogNPC ~= nil and C_Transmog.IsAtTransmogNPC() or false
end

-- Outfit links in chat. DressUpFrameLinkingSupported comes from Blizzard_Transmog, so only ask
-- once the transmog window is loaded.
function Compat.CanLinkOutfits()
    if not (C_TransmogCollection and C_TransmogCollection.GetCustomSetHyperlinkFromItemTransmogInfoList) then
        return false
    end
    if DressUpFrameLinkingSupported then return DressUpFrameLinkingSupported() and true or false end
    return true
end

-- Copying another player's transmog (CopyTransmog.lua): inspect them, then Blizzard's dressing room.
Compat.INSPECT_ADDON = "Blizzard_InspectUI" -- load-on-demand (InspectFrame)
Compat.hasCopyTransmog = NotifyInspect ~= nil and CanInspect ~= nil
    and C_TransmogCollection ~= nil and C_TransmogCollection.GetInspectItemTransmogInfoList ~= nil
    and DressUpItemTransmogInfoList ~= nil
    and Constants ~= nil and Constants.Transmog ~= nil and Constants.Transmog.NoTransmogID ~= nil

---------------------------------------------------------------------------
-- Gamepad interface
---------------------------------------------------------------------------

-- Is Blizzard's gamepad interface on? Retail then draws and places the transmog page controls differently.
function Compat.IsGamepadUI()
    return InputUtil ~= nil and InputUtil.IsGamepadUIEnabled ~= nil and InputUtil.IsGamepadUIEnabled() or false
end

---------------------------------------------------------------------------
-- Collections window
---------------------------------------------------------------------------

-- Its tabs: down the right side (Forever) or along the bottom (Retail)? Only ask once it is loaded.
function Compat.HasCollectionsSideTabs()
    return BLIZZARD_COLLECTIONS_TAB_STYLE ~= nil and BLIZZARD_COLLECTIONS_TAB_STYLE == BLIZZARD_COLLECTIONS_TAB_STYLE_SIDE
end

---------------------------------------------------------------------------
-- Restrictions (combat / boss encounters)
---------------------------------------------------------------------------

local Restricted = C_RestrictedActions
local RESTRICTION_TYPES = {}
if Restricted and Restricted.IsAddOnRestrictionActive and Enum and Enum.AddOnRestrictionType then
    local types = Enum.AddOnRestrictionType
    if types.Combat then RESTRICTION_TYPES[#RESTRICTION_TYPES + 1] = types.Combat end
    if types.Encounter then RESTRICTION_TYPES[#RESTRICTION_TYPES + 1] = types.Encounter end
end

-- ADDON_RESTRICTION_STATE_CHANGED exists where the restriction API does.
Compat.hasRestrictionEvent = #RESTRICTION_TYPES > 0

-- True while addon actions on outfits should wait: in combat, or while a combat / encounter
-- restriction is active.
function Compat.IsRestricted()
    if InCombatLockdown() then return true end
    for i = 1, #RESTRICTION_TYPES do
        if Restricted.IsAddOnRestrictionActive(RESTRICTION_TYPES[i]) then return true end
    end
    return false
end

---------------------------------------------------------------------------
-- Frames
---------------------------------------------------------------------------

function Compat.SetResizeBounds(frame, minW, minH, maxW, maxH)
    if frame.SetResizeBounds then
        frame:SetResizeBounds(minW, minH, maxW, maxH)
    else
        frame:SetMinResize(minW, minH)
        frame:SetMaxResize(maxW, maxH)
    end
end

-- A window frame: Blizzard's modern flat panel (thin border, flat background, modern close button)
-- where the client has it, else the classic gold-framed one. Sets f.TitleText (the title font string)
-- and f.insetTop / f.insetSide / f.insetBottom: the content area's margins inside the border.
function Compat.CreatePanelFrame(name, title)
    local modern = not (C_XMLUtil and C_XMLUtil.GetTemplateInfo)
        or C_XMLUtil.GetTemplateInfo("DefaultPanelFlatTemplate") ~= nil
    local f = CreateFrame("Frame", name, UIParent, modern and "DefaultPanelFlatTemplate" or "BasicFrameTemplateWithInset")
    f.TitleText = (f.TitleContainer and f.TitleContainer.TitleText) or f.TitleText
    if not f.TitleText then
        f.TitleText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        f.TitleText:SetPoint("TOP", 0, -5)
    end
    f.TitleText:SetText(title or "")
    if modern then
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButtonDefaultAnchors")
        close:SetScript("OnClick", function() f:Hide() end)
        f.CloseButton = close -- (the classic template has its own f.CloseButton)
        f.insetTop, f.insetSide, f.insetBottom = 22, 4, 3
    else
        f.insetTop, f.insetSide, f.insetBottom = 24, 6, 5
    end
    return f, modern
end
