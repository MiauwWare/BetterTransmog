-- BetterTransmog: Extras on the transmog window
--   * Extended zoom: zoom the character preview further in and out.
--   * Link outfit: put a link to the outfit you are looking at into chat.
--   * Settings cog in the title bar (left side: the right side, next to the close button, is where
--     other addons such as BetterWardrobe put their buttons).
-- These work with or without "Enhance the transmog window" (Window.lua).

local _, ns = ...
local Compat = ns.Compat

local ZOOM_MIN, ZOOM_MAX = 2.5, 7.5

local linkButton

---------------------------------------------------------------------------
-- Extended zoom
---------------------------------------------------------------------------

-- Blizzard sets up the preview camera each time the window opens (TransitionToModelSceneID) or the
-- view is reset (Reset, which calls TransitionToModelSceneID again); widen its zoom range right
-- after. Never narrows it.
-- The orbit camera stores its zoom as a percentage of the range, and SetMin/MaxZoomDistance keep that
-- percentage, not the distance. Blizzard's transmog camera starts fully zoomed out (distance = max),
-- so raising the max would push the camera out to our max. Put Blizzard's distance back afterwards
-- so the starting view (and the view after Reset) stays Blizzard's.
local function ApplyZoom(scene)
    if not ns.db.extendedZoom then return end
    local camera = scene.GetActiveCamera and scene:GetActiveCamera()
    if not (camera and camera.GetMinZoomDistance and camera.SetMinZoomDistance) then return end
    local minZoom, maxZoom = camera:GetMinZoomDistance(), camera:GetMaxZoomDistance()
    if type(minZoom) ~= "number" or type(maxZoom) ~= "number" then return end
    if minZoom <= ZOOM_MIN and maxZoom >= ZOOM_MAX then return end
    local distance = camera.GetZoomDistance and camera:GetZoomDistance()
    if minZoom > ZOOM_MIN then camera:SetMinZoomDistance(ZOOM_MIN) end
    if maxZoom < ZOOM_MAX then camera:SetMaxZoomDistance(ZOOM_MAX) end
    if type(distance) == "number" and camera.SetZoomDistance then camera:SetZoomDistance(distance) end
end

-- Keeps the extended range on a scene whenever its camera is set up again, including its reset
-- button (ModelSceneControlFrame → scene:Reset()). Used for Blizzard's transmog preview and the
-- Outfits window's preview.
function ns.HookExtendedZoom(scene)
    if scene.TransitionToModelSceneID then hooksecurefunc(scene, "TransitionToModelSceneID", ApplyZoom) end
    if scene.Reset then hooksecurefunc(scene, "Reset", ApplyZoom) end
end

-- Setting turned on while the window is open. (Turning it off takes effect the next time the window
-- opens: Blizzard then sets the camera up from scratch.)
function ns.RefreshZoom()
    local scene = TransmogFrame and TransmogFrame.CharacterPreview and TransmogFrame.CharacterPreview.ModelScene
    if scene and scene:IsVisible() then ApplyZoom(scene) end
end

---------------------------------------------------------------------------
-- Link outfit
---------------------------------------------------------------------------

local function GetOutfitLink()
    local preview = TransmogFrame and TransmogFrame.CharacterPreview
    if not (preview and preview.GetItemTransmogInfoList) then return nil end
    local ok, link = pcall(function()
        local list = preview:GetItemTransmogInfoList()
        return list and C_TransmogCollection.GetCustomSetHyperlinkFromItemTransmogInfoList(list)
    end)
    if ok and type(link) == "string" and link ~= "" then return link end
    return nil
end

local function InsertIntoChat(link)
    local insert = (ChatFrameUtil and ChatFrameUtil.InsertLink) or ChatEdit_InsertLink
    if insert and insert(link) then return end
    -- No chat box open yet: open one with the link in it.
    local open = (ChatFrameUtil and ChatFrameUtil.OpenChat) or ChatFrame_OpenChat
    if open then open(link) end
end
ns.InsertChatLink = InsertIntoChat -- also used by the Outfits window (shift-click)

local function LinkOutfit()
    local link = GetOutfitLink()
    if link then
        InsertIntoChat(link)
    else
        ns.Print("Could not make a link for this outfit.")
    end
end

function ns.UpdateLinkButton()
    if not linkButton then return end
    linkButton:SetShown(ns.db.linkButton and Compat.CanLinkOutfits())
end

local function CreateLinkButton(preview)
    linkButton = CreateFrame("Button", nil, preview, "UIPanelButtonTemplate")
    linkButton:SetSize(110, 22)
    linkButton:SetPoint("BOTTOMLEFT", preview, "BOTTOMLEFT", 10, 10)
    linkButton:SetFrameLevel(preview:GetFrameLevel() + 50) -- above the model scene, which eats clicks
    linkButton:SetText("Link outfit")
    linkButton:SetScript("OnClick", LinkOutfit)
    linkButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Link outfit")
        GameTooltip:AddLine("Puts a link to the outfit shown in the preview into chat, including changes you have not applied yet.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    linkButton:SetScript("OnLeave", GameTooltip_Hide)
    ns.UpdateLinkButton()
end

---------------------------------------------------------------------------
-- Settings cog
---------------------------------------------------------------------------

local function CreateSettingsButton(frame)
    local button = CreateFrame("Button", nil, frame)
    button:SetSize(18, 18)
    button:SetPoint("TOPLEFT", frame, "TOPLEFT", 62, -2)
    button:SetFrameLevel(frame:GetFrameLevel() + 10)
    button:SetNormalTexture("Interface\\Buttons\\UI-OptionsButton")
    button:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    button:SetScript("OnClick", function()
        if ns.OpenSettings then ns.OpenSettings() end
    end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("BetterTransmog settings")
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)
end

---------------------------------------------------------------------------
-- Setup
---------------------------------------------------------------------------

ns.OnTransmogLoaded(function(frame)
    local preview = frame.CharacterPreview
    if preview then
        local scene = preview.ModelScene
        if scene then ns.HookExtendedZoom(scene) end
        CreateLinkButton(preview)
    end
    CreateSettingsButton(frame)
end)
