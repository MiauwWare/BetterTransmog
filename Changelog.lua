-- BetterTransmog: What's new (changelog) window
-- Content comes from ChangelogData.lua, which is GENERATED from CHANGELOG.md by
-- tools/make_changelog.py: never write release notes here.
--
-- Left: every version (newest first, "NEW" on versions since the one you last ran).
-- Right: the selected version's notes. Only the selected version is rendered, from a
-- small pool of font strings. Nothing is built until the window first opens.

local ADDON, ns = ...

local WIDTH = 640
local MIN_H, MAX_H, DEFAULT_H = 320, 900, 480
local SIDEBAR_W = 150
local VERSION_BTN_H = 38
local CONTENT_X = SIDEBAR_W + 22
local CONTENT_W = WIDTH - CONTENT_X - 36 -- minus scroll bar

local GetAddOnMetadata = ns.Compat.GetAddOnMetadata

local SECTION_COLORS = {
    new = { 0.45, 0.9, 0.45 }, added = { 0.45, 0.9, 0.45 }, features = { 0.45, 0.9, 0.45 },
    improved = { 0.45, 0.75, 1 }, changed = { 0.45, 0.75, 1 }, changes = { 0.45, 0.75, 1 },
    fixed = { 1, 0.62, 0.3 }, fixes = { 1, 0.62, 0.3 }, ["bug fixes"] = { 1, 0.62, 0.3 },
    removed = { 0.95, 0.4, 0.4 },
}
local DEFAULT_SECTION_COLOR = { 1, 0.82, 0 }

local MONTHS = { "January", "February", "March", "April", "May", "June", "July", "August",
    "September", "October", "November", "December" }

local frame
local data          -- ns.GetChangelogData(), loaded on first open
local newVersions   -- [index] = true for versions newer than the one the player had before
local selected
local versionButtons = {}

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------

local function Norm(version)
    return version and (version:lower():gsub("^v", "")) or nil
end

local function IsDev(entry) return entry.version:lower() == "unreleased" end

local function VersionLabel(entry)
    return IsDev(entry) and "In development" or entry.version
end

local function DateLabel(entry)
    if IsDev(entry) then return "not released yet" end
    local y, m, d = (entry.date or ""):match("^(%d+)-(%d+)-(%d+)$")
    if not y then return entry.date or "" end
    return ("%d %s %s"):format(tonumber(d), MONTHS[tonumber(m)] or m, y)
end

-- Versions released after the one the player last ran (only known right after an update).
local function ComputeNew()
    newVersions = {}
    if ns.updatedFrom == nil then return end
    local from = Norm(ns.updatedFrom or "")
    local newest
    for i, entry in ipairs(data) do
        if not IsDev(entry) then
            newest = newest or i
            if Norm(entry.version) == from then return end
            newVersions[i] = true
        end
    end
    -- The previous version is not in the changelog (older than this window, or unknown): just the newest.
    newVersions = {}
    if newest then newVersions[newest] = true end
end

---------------------------------------------------------------------------
-- Content pane (pooled regions)
---------------------------------------------------------------------------

local pools = {} -- [key] = { list = {}, used = 0, make = fn }

local function Pool(key, make) pools[key] = { list = {}, used = 0, make = make } end

local function Acquire(key)
    local pool = pools[key]
    pool.used = pool.used + 1
    local region = pool.list[pool.used]
    if not region then
        region = pool.make()
        pool.list[pool.used] = region
    end
    region:ClearAllPoints()
    region:Show()
    return region
end

local function ReleaseAll()
    for _, pool in pairs(pools) do
        for i = 1, #pool.list do pool.list[i]:Hide() end
        pool.used = 0
    end
end

local function SetupPools(content)
    local function Font(template)
        return function()
            local fs = content:CreateFontString(nil, "OVERLAY", template)
            fs:SetJustifyH("LEFT")
            fs:SetJustifyV("TOP")
            fs:SetWordWrap(true)
            fs:SetNonSpaceWrap(true)
            return fs
        end
    end
    Pool("title", Font("GameFontNormalHuge"))
    Pool("date", Font("GameFontDisable"))
    Pool("badge", Font("GameFontNormalSmall"))
    Pool("section", Font("GameFontNormalLarge"))
    Pool("bullet", Font("GameFontNormal"))
    Pool("text", Font("GameFontHighlight"))
    Pool("line", function() return content:CreateTexture(nil, "ARTWORK") end)
end

local function Place(region, x, y)
    region:SetPoint("TOPLEFT", x, -y)
end

local function Line(y, r, g, b, a, x, width)
    local line = Acquire("line")
    line:SetColorTexture(r, g, b, a)
    line:SetHeight(1)
    line:SetWidth(width or CONTENT_W)
    Place(line, x or 0, y)
end

local function Text(key, text, x, y, width)
    local fs = Acquire(key)
    fs:SetWidth(width)
    fs:SetText(text)
    Place(fs, x, y)
    return fs, fs:GetStringHeight()
end

local function RenderVersion(index)
    local entry = data[index]
    local content = frame.Content
    ReleaseAll()
    if not entry then return end

    local y = 4
    local title = Text("title", VersionLabel(entry), 0, y, CONTENT_W)
    title:SetTextColor(1, 0.82, 0)
    local badgeText = (index == 1 and not IsDev(entry) and "LATEST") or (IsDev(entry) and "DEV BUILD") or nil
    if newVersions[index] then badgeText = "NEW" end
    if badgeText then
        local badge = Acquire("badge")
        badge:SetWidth(0)
        badge:SetText(badgeText)
        badge:SetTextColor(newVersions[index] and 0.45 or 0.7, newVersions[index] and 0.9 or 0.7, newVersions[index] and 0.45 or 0.7)
        local titleW = title.GetUnboundedStringWidth and title:GetUnboundedStringWidth() or title:GetStringWidth()
        badge:SetPoint("BOTTOMLEFT", title, "BOTTOMLEFT", titleW + 10, 3)
    end
    y = y + title:GetStringHeight() + 4
    local _, h = Text("date", DateLabel(entry), 0, y, CONTENT_W)
    y = y + h + 10
    Line(y, 1, 0.82, 0, 0.4)
    y = y + 12

    local first = true
    for _, block in ipairs(entry.blocks) do
        local kind = block[1]
        if kind == "h" then
            if not first then y = y + 10 end
            local fs
            fs, h = Text("section", block[2], 0, y, CONTENT_W)
            local c = SECTION_COLORS[block[2]:lower()] or DEFAULT_SECTION_COLOR
            fs:SetTextColor(c[1], c[2], c[3])
            y = y + h + 4
            Line(y, c[1], c[2], c[3], 0.3)
            y = y + 8
        elseif kind == "li" then
            local level = block[2]
            local indent = 4 + (level - 1) * 18
            local bullet = Acquire("bullet")
            bullet:SetWidth(12)
            bullet:SetText(level == 1 and "•" or "-")
            if level == 1 then bullet:SetTextColor(1, 0.82, 0) else bullet:SetTextColor(0.6, 0.6, 0.6) end
            Place(bullet, indent, y)
            local fs
            fs, h = Text("text", block[3], indent + 14, y, CONTENT_W - indent - 14)
            if level == 1 then fs:SetTextColor(0.95, 0.95, 0.95) else fs:SetTextColor(0.78, 0.78, 0.78) end
            y = y + h + (level == 1 and 7 or 5)
        elseif kind == "p" then
            if not first then y = y + 4 end
            local fs
            fs, h = Text("text", block[2], 0, y, CONTENT_W)
            fs:SetTextColor(0.75, 0.75, 0.75)
            y = y + h + 8
        end
        first = false
    end

    content:SetHeight(y + 8)
    frame.Scroll:SetVerticalScroll(0)
end

---------------------------------------------------------------------------
-- Version list (left)
---------------------------------------------------------------------------

local function UpdateVersionButtons()
    for i, button in ipairs(versionButtons) do
        button.Selected:SetShown(i == selected)
        button.Accent:SetShown(i == selected)
        if i == selected then button.Version:SetTextColor(1, 1, 1) else button.Version:SetTextColor(1, 0.82, 0) end
    end
end

local function Select(index)
    selected = index
    UpdateVersionButtons()
    RenderVersion(index)
end

local function VersionButtonOnClick(button) Select(button.index) end

local function BuildVersionList()
    local list = frame.ListContent
    for i, entry in ipairs(data) do
        local button = CreateFrame("Button", nil, list)
        button:SetSize(SIDEBAR_W - 4, VERSION_BTN_H)
        button:SetPoint("TOPLEFT", 0, -(i - 1) * (VERSION_BTN_H + 2))
        button.index = i

        button.Selected = button:CreateTexture(nil, "BACKGROUND")
        button.Selected:SetAllPoints()
        button.Selected:SetColorTexture(1, 0.82, 0, 0.12)
        button.Accent = button:CreateTexture(nil, "ARTWORK")
        button.Accent:SetPoint("TOPLEFT")
        button.Accent:SetPoint("BOTTOMLEFT")
        button.Accent:SetWidth(3)
        button.Accent:SetColorTexture(1, 0.82, 0, 0.9)
        local hover = button:CreateTexture(nil, "HIGHLIGHT")
        hover:SetAllPoints()
        hover:SetColorTexture(1, 1, 1, 0.06)

        button.Version = button:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        button.Version:SetPoint("TOPLEFT", 10, -6)
        button.Version:SetText(VersionLabel(entry))
        local date = button:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        date:SetPoint("BOTTOMLEFT", 10, 6)
        date:SetText(DateLabel(entry))

        if newVersions[i] then
            local badge = button:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            badge:SetPoint("TOPRIGHT", -6, -7)
            badge:SetText("NEW")
            badge:SetTextColor(0.45, 0.9, 0.45)
        end

        button:SetScript("OnClick", VersionButtonOnClick)
        versionButtons[i] = button
    end
    list:SetHeight(#data * (VERSION_BTN_H + 2))
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------

local function SavePosition()
    local saved = ns.db.changelogWindow
    local point, _, relPoint, x, y = frame:GetPoint(1)
    saved.point, saved.relPoint, saved.x, saved.y = point, relPoint, x, y
    saved.height = math.floor(frame:GetHeight() + 0.5)
end

local function RestorePosition()
    local saved = ns.db.changelogWindow
    frame:ClearAllPoints()
    if saved.point then
        frame:SetPoint(saved.point, UIParent, saved.relPoint or saved.point, saved.x or 0, saved.y or 0)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    end
    frame:SetSize(WIDTH, math.max(MIN_H, math.min(MAX_H, saved.height or DEFAULT_H)))
end

local function CreateWindow()
    data = ns.GetChangelogData and ns.GetChangelogData() or {}
    ComputeNew()

    frame = ns.Compat.CreatePanelFrame("BetterTransmogChangelogFrame", "BetterTransmog - What's New")
    local top = frame.insetTop + 10 -- content starts this far below the frame's top
    frame:Hide()
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:SetResizable(true)
    if frame.SetResizeBounds then
        frame:SetResizeBounds(WIDTH, MIN_H, WIDTH, MAX_H)
    else
        frame:SetMinResize(WIDTH, MIN_H)
        frame:SetMaxResize(WIDTH, MAX_H)
    end
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(f)
        f:StopMovingOrSizing()
        SavePosition()
    end)

    -- Sidebar: version list, on a slightly darker column
    local sidebarBg = frame:CreateTexture(nil, "BACKGROUND", nil, 2)
    sidebarBg:SetPoint("TOPLEFT", frame.insetSide + 2, -frame.insetTop)
    sidebarBg:SetPoint("BOTTOMRIGHT", frame, "BOTTOMLEFT", SIDEBAR_W + 14, frame.insetBottom)
    sidebarBg:SetColorTexture(0, 0, 0, 0.25)
    local listScroll = CreateFrame("ScrollFrame", nil, frame)
    listScroll:SetPoint("TOPLEFT", 10, -top)
    listScroll:SetPoint("BOTTOMLEFT", 10, 34)
    listScroll:SetWidth(SIDEBAR_W)
    listScroll:EnableMouseWheel(true)
    listScroll:SetScript("OnMouseWheel", function(s, delta)
        local maxScroll = math.max(0, frame.ListContent:GetHeight() - s:GetHeight())
        s:SetVerticalScroll(math.max(0, math.min(maxScroll, s:GetVerticalScroll() - delta * VERSION_BTN_H)))
    end)
    local listContent = CreateFrame("Frame", nil, listScroll)
    listContent:SetSize(SIDEBAR_W, 1)
    listScroll:SetScrollChild(listContent)
    frame.ListContent = listContent

    local installed = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    installed:SetPoint("BOTTOMLEFT", 14, 14)
    local version = GetAddOnMetadata and GetAddOnMetadata(ADDON, "Version")
    if not version or version:find("@", 1, true) then version = "dev checkout" end
    installed:SetText("Installed: " .. version)

    local divider = frame:CreateTexture(nil, "ARTWORK")
    divider:SetColorTexture(1, 1, 1, 0.08)
    divider:SetWidth(1)
    divider:SetPoint("TOPLEFT", SIDEBAR_W + 14, -frame.insetTop)
    divider:SetPoint("BOTTOMLEFT", SIDEBAR_W + 14, frame.insetBottom)

    -- Notes for the selected version
    local scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", CONTENT_X, -top)
    scroll:SetPoint("BOTTOMRIGHT", -32, 12)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(CONTENT_W, 1)
    scroll:SetScrollChild(content)
    frame.Scroll, frame.Content = scroll, content
    SetupPools(content)

    -- Vertical resize grip
    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -5, 5)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function() frame:StartSizing("BOTTOM") end)
    grip:SetScript("OnMouseUp", function()
        frame:StopMovingOrSizing()
        SavePosition()
    end)

    tinsert(UISpecialFrames, "BetterTransmogChangelogFrame") -- Escape closes it
    RestorePosition()
    BuildVersionList()

    -- Open on the newest released version (a dev checkout's "Unreleased" entry comes first otherwise).
    local start = 1
    if data[1] and IsDev(data[1]) and data[2] and not ns.isDevBuild then start = 2 end
    Select(start)
end

function ns.ShowChangelog()
    if not ns.db then return end
    if not frame then CreateWindow() end
    frame:Show()
    frame:Raise()
end

function ns.ToggleChangelog()
    if frame and frame:IsShown() then frame:Hide() else ns.ShowChangelog() end
end

---------------------------------------------------------------------------
-- After an update: open once (or a chat line if that is turned off)
---------------------------------------------------------------------------

ns.RegisterEvent("PLAYER_LOGIN", function()
    local db = ns.db
    if not db then return end
    local version = GetAddOnMetadata and GetAddOnMetadata(ADDON, "Version")
    if not version or version:find("@", 1, true) then
        ns.isDevBuild = true -- git checkout: the packager has not filled in the version
        return
    end
    local seen = db.lastSeenVersion
    db.lastSeenVersion = version
    if seen == version then return end
    if seen == nil and ns.isNewInstall then return end -- fresh install: nothing is "new" yet
    ns.updatedFrom = seen or false -- false: updated from a version older than this changelog window

    C_Timer.After(3, function()
        if db.showWhatsNew then
            ns.Print(("Updated to %s. Here's what's new (reopen any time with /btm changelog)."):format(version))
            ns.ShowChangelog()
        else
            ns.Print(("Updated to %s. Type /btm changelog to see what's new."):format(version))
        end
    end)
end)
