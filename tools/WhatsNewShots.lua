-- DEVELOPMENT ONLY: takes the pictures for the What's new window. Never in a release: tools/ is not
-- packaged, and the packager drops this file's lines from the TOC (#@do-not-package@).
--
--   /btm shots           every picture; open the transmog window at a transmogrifier first
--   /btm shots <words>   only the pictures with one of these words in their name ("jump copy", ...)
--   /btm since v3.3.0    the What's new window, as after an update from that version
--
-- Each shot sets up its feature, takes a normal game screenshot and remembers which part of the screen
-- to cut out (ns.db.devShots, written to disk by the reload at the end). Then run
-- `python tools/whats_new_pictures.py`, which makes media/whats-new/<name>.jpg.
--
-- This drives Blizzard's transmog window from addon code, which taints it: that is why it ends with a
-- reload. Never copy anything from here into the addon.

local _, ns = ...

local ASPECT = 2 -- pictures are twice as wide as high
local thread, overlay
local shots      -- what this run took: ns.db.devShots

---------------------------------------------------------------------------
-- Running step by step
---------------------------------------------------------------------------

local ShotDone -- called with what went wrong (nil: nothing) when a shot's coroutine ends

local function Resume()
    if not thread then return end
    local ok, result = coroutine.resume(thread)
    if not ok then
        ShotDone("error: " .. tostring(result))
    elseif coroutine.status(thread) == "dead" then
        ShotDone(result)
    end
end

local function Wait(seconds)
    C_Timer.After(seconds, Resume)
    coroutine.yield()
end

local events = CreateFrame("Frame")
local answer -- the event that ended the current screenshot
events:SetScript("OnEvent", function(_, event) answer = event end)

---------------------------------------------------------------------------
-- Places on the screen. All in "screen units": the screen is 768 high, whatever a frame's scale is.
---------------------------------------------------------------------------

local function Rect(region)
    local left, bottom, width, height = region:GetRect()
    local scale = region:GetEffectiveScale()
    return left * scale, bottom * scale, width * scale, height * scale, scale
end

-- Moves a box so that it stays inside a region (as far as it fits).
local function KeepInside(left, bottom, width, height, region)
    local l, b, w, h = Rect(region)
    left = math.max(l, math.min(left, l + w - width))
    bottom = math.max(b, math.min(bottom, b + h - height))
    return left, bottom
end

local function Take(name, left, bottom, width)
    local height = width / ASPECT
    local pixelsWide, pixelsHigh = GetPhysicalScreenSize()
    local screenW, screenH = 768 * pixelsWide / pixelsHigh, 768
    GameTooltip:Hide()
    Wait(0.1)
    local shot = {
        name = name, time = date("%m%d%y_%H%M%S"), -- the screenshot's file name has the same time
        left = left / screenW, right = (left + width) / screenW,
        top = 1 - (bottom + height) / screenH, bottom = 1 - bottom / screenH,
    }
    answer = nil
    Screenshot()
    for _ = 1, 50 do
        if answer then break end
        Wait(0.1)
    end
    if answer ~= "SCREENSHOT_SUCCEEDED" then error("the game could not save the screenshot", 0) end
    shots[#shots + 1] = shot
    ns.Print("Picture: " .. name)
    Wait(1.2) -- file names have whole seconds: never two in the same one
end

---------------------------------------------------------------------------
-- Finding our own widgets (they are locals in the addon's files)
---------------------------------------------------------------------------

local function FindChild(parent, test)
    for _, child in ipairs({ parent:GetChildren() }) do
        if test(child) then return child end
    end
end

local function Click(button, mouseButton) button:GetScript("OnClick")(button, mouseButton or "LeftButton") end

local function Tabs() return TransmogFrame.WardrobeCollection.TabContent end

local function ShowTab(id)
    local wardrobe = TransmogFrame.WardrobeCollection
    if wardrobe:GetTab() ~= id then wardrobe:SetTab(id) end
end

-- The cards on the page: top row first, left to right.
local function Cards(pc)
    local cards = {}
    for _, card in pc:EnumerateFrames() do
        if card:IsVisible() and card:GetRect() then cards[#cards + 1] = card end
    end
    table.sort(cards, function(a, b)
        local aLeft, aBottom = a:GetRect()
        local bLeft, bBottom = b:GetRect()
        if math.abs(aBottom - bBottom) > 5 then return aBottom > bBottom end
        return aLeft < bLeft
    end)
    return cards
end

local function IsMissing(card)
    local element = card.GetElementData and card:GetElementData()
    return element ~= nil and element.real ~= nil
end

---------------------------------------------------------------------------
-- The pictures. Names: the note's name in CHANGELOG.md, in lower case with dashes.
---------------------------------------------------------------------------

local function ColorButton(tab)
    return FindChild(tab, function(child)
        return child.Clear ~= nil and select(2, child:GetPoint(1)) == tab.FilterButton
    end)
end

local SHOTS = {
    { name = "search-by-color", run = function(name)
        ShowTab(TransmogFrame.WardrobeCollection.itemsTabID)
        Wait(0.5)
        local tab = Tabs().ItemsFrame
        local button = ColorButton(tab)
        if not button then return "no color button" end
        Click(button)
        local popup = FindChild(TransmogFrame, function(child) return child.swatches ~= nil end)
        -- A color that this slot has plenty of.
        for _, key in ipairs({ "blue", "red", "purple", "gold", "green", "brown" }) do
            for _, swatch in ipairs(popup.swatches) do
                if swatch.key == key then Click(swatch) end
            end
            Wait(0.3)
            if #Cards(tab.PagedContent) >= 12 then break end
        end
        Wait(3) -- the models
        local left, bottom, width, _, scale = Rect(popup)
        local _, buttonBottom, _, buttonHeight = Rect(button)
        local right, top = left + width + 14 * scale, buttonBottom + buttonHeight + 12 * scale
        bottom = bottom - 12 * scale
        width = (top - bottom) * ASPECT
        Take(name, right - width, bottom, width)
        popup:Hide()
        Click(button, "RightButton")
    end },

    { name = "show-missing-appearances-and-sets", run = function(name)
        ShowTab(TransmogFrame.WardrobeCollection.itemsTabID)
        ns.db.showMissingItems = true
        ns.Missing.Update()
        Wait(1)
        local pc = Tabs().ItemsFrame.PagedContent
        local paging = pc.PagingControls
        local function HasMissing(page)
            paging:SetCurrentPage(page)
            Wait(0.05)
            for _, card in ipairs(Cards(pc)) do
                if IsMissing(card) then return true end
            end
            return false
        end
        -- Your own come first: find the first page with a missing one.
        local low, high = 1, paging:GetMaxPages()
        while low < high do
            local middle = math.floor((low + high) / 2)
            if HasMissing(middle) then high = middle else low = middle + 1 end
        end
        if not HasMissing(low) then return "nothing is missing in this slot, pick another one" end
        Wait(3)
        -- The tab's whole width, from the slot's title and count down: about two rows of cards.
        local tab = Tabs().ItemsFrame
        local left, _, _, _, scale = Rect(Cards(pc)[1])
        local tabLeft, _, tabWidth = Rect(tab)
        local _, titleBottom, _, titleHeight = Rect(tab.ActiveSlotTitle)
        left = left - 14 * scale
        local boxW = tabLeft + tabWidth - 22 * scale - left
        Take(name, left, titleBottom + titleHeight + 12 * scale - boxW / ASPECT, boxW)
    end, after = function(before)
        ns.db.showMissingItems = before.showMissingItems
        ns.Missing.Update()
    end },

    { name = "jump-to-a-page", run = function(name)
        ShowTab(TransmogFrame.WardrobeCollection.itemsTabID)
        Wait(0.5)
        local paging = Tabs().ItemsFrame.PagedContent.PagingControls
        local maxPages = paging:GetMaxPages()
        if maxPages < 2 then return "only one page in this slot, pick another one" end
        paging:SetCurrentPage(math.min(2, maxPages))
        Wait(2.5)
        local number = FindChild(paging, function(child)
            return child:GetObjectType() == "Button" and select(2, child:GetPoint(1)) == paging.PageText
                and child ~= paging.NextPageButton and child ~= paging.PrevPageButton -- (Next hangs on it too)
        end)
        if not number then return "no page number button" end
        Click(number)
        local box = FindChild(paging, function(child) return child:GetObjectType() == "EditBox" and child:IsShown() end)
        if not box then return "the number box did not open" end
        box:SetText(tostring(math.min(12, maxPages)))
        Wait(0.3)
        local left, bottom, width, _, scale = Rect(paging)
        local boxW = 380 * scale
        Take(name, left + width / 2 - boxW / 2, bottom - 14 * scale, boxW)
        box:ClearFocus()
    end },

    { name = "collected-counts", run = function(name)
        local wardrobe = TransmogFrame.WardrobeCollection
        ShowTab(wardrobe.setsTabID)
        Wait(3.5)
        local pc = Tabs().SetsFrame.PagedContent
        local paging = pc.PagingControls
        local bestPage, best = 1, -1
        for page = 1, math.min(20, paging:GetMaxPages()) do
            paging:SetCurrentPage(page)
            Wait(0.05)
            local partial = 0
            for i, card in ipairs(Cards(pc)) do
                local data = i <= 2 and card.GetElementData and (card:GetElementData() or {}).sourceData
                if data and (data.numCollected or 0) > 0 and data.numCollected < (data.numTotal or 0) then partial = partial + 1 end
            end
            if partial > best then bestPage, best = page, partial end
            if best == 2 then break end
        end
        paging:SetCurrentPage(bestPage)
        Wait(3)
        local card = Cards(pc)[1]
        if not card then return "no sets to show" end
        local left, bottom, _, height, scale = Rect(card)
        local boxW = (height + 16 * scale) * ASPECT
        local boxL = KeepInside(left - 8 * scale, bottom, boxW, height, pc)
        Take(name, boxL, bottom - 8 * scale, boxW)
        ShowTab(wardrobe.itemsTabID)
    end },

    { name = "search-for-outfit-icons", run = function(name)
        local popup = TransmogFrame.OutfitPopup
        popup.mode = IconSelectorPopupFrameModes.New
        popup:Show()
        Wait(0.5)
        local row = FindChild(popup.BorderBox, function(child) return child.Search ~= nil and child.Buttons ~= nil end)
        if not row then
            popup:Hide()
            return "no search box (is \"Search outfit icons\" on?)"
        end
        row.Search:SetText("sword")
        Wait(4) -- the icon names load, then the search runs
        local left, bottom, width, height = Rect(popup)
        Take(name, left, bottom + height - width / ASPECT, width)
        popup:Hide()
    end },

    { name = "copy-another-players-transmog", run = function(name)
        if not UnitIsPlayer("target") or UnitIsUnit("target", "player") then
            return "target another player, then type /btm shots copy"
        end
        -- A dark background: no world, and nobody's name, behind the menu.
        overlay = overlay or CreateFrame("Frame", nil, UIParent)
        overlay:SetAllPoints()
        overlay:SetFrameStrata("FULLSCREEN")
        overlay.Background = overlay.Background or overlay:CreateTexture(nil, "BACKGROUND")
        overlay.Background:SetAllPoints()
        overlay.Background:SetColorTexture(0.07, 0.065, 0.06, 1)
        overlay:Show()
        UnitPopup_OpenMenu("PLAYER", { unit = "target" })
        Wait(0.5)
        local entry
        local frame = EnumerateFrames()
        while frame and not entry do
            pcall(function() -- (other frames may be forbidden or have secret texts)
                if frame:IsVisible() and frame:GetFrameStrata() ~= "FULLSCREEN" then
                    for _, region in ipairs({ frame:GetRegions() }) do
                        if region:GetObjectType() == "FontString" and region:GetText() == "Copy transmog"
                            and frame ~= InspectFrame and frame:GetParent() ~= InspectPaperDollFrame then
                            entry = frame
                        end
                    end
                end
            end)
            frame = EnumerateFrames(frame)
        end
        if not entry then
            overlay:Hide()
            return "the menu has no Copy transmog entry for this player"
        end
        local menu = entry
        while menu:GetParent() and menu:GetParent() ~= UIParent do menu = menu:GetParent() end
        local marker = CreateFrame("Frame", nil, UIParent)
        marker:SetFrameStrata("TOOLTIP")
        for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT", 0, 2 }, { "BOTTOMLEFT", "BOTTOMRIGHT", 0, 2 },
            { "TOPLEFT", "BOTTOMLEFT", 2, 0 }, { "TOPRIGHT", "BOTTOMRIGHT", 2, 0 } }) do
            local line = marker:CreateTexture(nil, "OVERLAY")
            line:SetColorTexture(1, 0.82, 0, 1)
            line:SetPoint(side[1])
            line:SetPoint(side[2])
            if side[3] > 0 then line:SetWidth(side[3]) else line:SetHeight(side[4]) end
        end
        marker:SetPoint("TOPLEFT", entry, "TOPLEFT", -4, 3)
        marker:SetPoint("BOTTOMRIGHT", entry, "BOTTOMRIGHT", 4, -3)
        Wait(0.2)
        -- The bottom of the menu, where the entry is. (Its title, the player's name, is far above that.)
        local left, _, width, _, scale = Rect(entry)
        local _, menuBottom = Rect(menu)
        local boxW = 280 * scale
        Take(name, math.max(0, left + width / 2 - boxW / 2), math.max(0, menuBottom - 14 * scale), boxW)
        marker:Hide()
        pcall(function() Menu.GetManager():CloseMenus() end)
        overlay:Hide()
    end },
}

---------------------------------------------------------------------------
-- The run
---------------------------------------------------------------------------

StaticPopupDialogs["BETTERTRANSMOG_SHOTS_DONE"] = {
    text = "BetterTransmog: %s\n\nReload now, so the pictures' places are saved.",
    button1 = "Reload",
    button2 = CANCEL,
    OnAccept = function() ReloadUI() end,
    timeout = 0,
    whileDead = true,
}

local running
local before -- settings to put back

local function Finish(message)
    running = false
    events:UnregisterAllEvents()
    SetCVar("screenshotQuality", before.quality)
    ns.Print(message)
    if shots and #shots > 0 then StaticPopup_Show("BETTERTRANSMOG_SHOTS_DONE", ("%d picture(s) taken."):format(#shots)) end
end

local function Run(words)
    if running then return ns.Print("Already taking pictures.") end
    if InCombatLockdown() then return ns.Print("Not in combat.") end
    if not (TransmogFrame and TransmogFrame:IsShown()) then
        return ns.Print("Open the transmog window at a transmogrifier first, then type this again.")
    end
    if ns.Compat.IsAddOnLoaded("BetterWardrobe") then
        ns.Print("BetterWardrobe is on, so the pictures will show its window. Turn it off for clean ones.")
    end
    running = true
    shots = {}
    ns.db.devShots = shots
    before = { showMissingItems = ns.db.showMissingItems, quality = GetCVar("screenshotQuality") }
    SetCVar("screenshotQuality", "10")
    events:RegisterEvent("SCREENSHOT_SUCCEEDED")
    events:RegisterEvent("SCREENSHOT_FAILED")
    ns.Print("Taking pictures. Keep the mouse still, outside the transmog window.")
    -- One coroutine per shot, so that one that fails does not stop the others.
    local index, skipped = 0, {}
    local function Next()
        index = index + 1
        local shot = SHOTS[index]
        if not shot then
            for _, text in ipairs(skipped) do ns.Print("|cffff9e4dSkipped|r " .. text) end
            Finish("Done.")
            return
        end
        local wanted = words == ""
        for word in words:gmatch("%S+") do wanted = wanted or shot.name:find(word, 1, true) ~= nil end
        if not wanted then return Next() end
        ShotDone = function(problem)
            thread = nil
            if overlay then overlay:Hide() end
            if shot.after then shot.after(before) end
            if problem then skipped[#skipped + 1] = shot.name .. ": " .. problem end
            C_Timer.After(0.5, Next)
        end
        thread = coroutine.create(function()
            Wait(1)
            return shot.run(shot.name)
        end)
        Resume()
    end
    Next()
end

SlashCmdList.BETTERTRANSMOG = function(msg)
    local command, rest = strtrim(msg or ""):match("^(%S*)%s*(.-)$")
    command = strlower(command)
    if command == "shots" then
        Run(strlower(rest))
    elseif command == "since" then
        ns.ShowChangelog(rest)
    else
        ns.RunCommand(msg)
    end
end
