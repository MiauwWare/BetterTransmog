-- What's new (changelog) window. The same file in all of Miauwware's addons, except for COMMAND.
-- Content comes from ChangelogData.lua, which is GENERATED from CHANGELOG.md by
-- tools/make_changelog.py: never write release notes here.
--
-- One line per change: icon, name and one sentence. Clicking a line opens its details (and picture);
-- one is open at a time. After an update the window shows everything since the player's last version;
-- "All versions" picks a single version from a list indented by major > minor > patches. Only what is shown is
-- rendered, from small pools of regions. Nothing is built until the window first opens.

local ADDON, ns = ...

local COMMAND = "/btm changelog"

local WIDTH = 640
local MIN_H, MAX_H = 260, 900
local AUTO_MAX_H = 640             -- until the player resizes it, the window is as tall as its content, up to this
local SIDE = 16
local HEADER_H, FOOTER_H = 62, 44
local CONTENT_W = WIDTH - SIDE - 36 -- minus scroll bar
local ICON = 38
local ROW_H = 56                   -- at least, for a line with an icon
local ICON_TEXT_X, TEXT_X = 62, 10 -- where the text starts, with and without an icon
local ARROW_W = 32                 -- kept free at the right for the open/close arrow
local PICTURE_W, PICTURE_H = 492, 246
local PICTURES = "Interface\\AddOns\\" .. ADDON .. "\\media\\whats-new\\"
local MENU_INDENT = 16             -- per level in the version menu
local ARROW_ATLAS = "common-icon-forwardarrow"

local GetAddOnMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata

-- Sections by kind: their place, their color, and what to call one or more of their items.
local KINDS = {
    new = { order = 1, one = "new feature", many = "new features", color = { 0.45, 0.9, 0.45 } },
    improved = { order = 2, one = "improvement", many = "improvements", color = { 0.45, 0.75, 1 } },
    other = { order = 3, color = { 1, 0.82, 0 } },
    fixed = { order = 4, one = "fix", many = "fixes", color = { 1, 0.62, 0.3 } },
    removed = { order = 5, one = "removal", many = "removals", color = { 0.95, 0.4, 0.4 } },
}
local TITLES = { -- section titles in CHANGELOG.md
    new = "new", added = "new", features = "new",
    improved = "improved", changed = "improved", changes = "improved",
    fixed = "fixed", fixes = "fixed", ["bug fixes"] = "fixed",
    removed = "removed",
}

local MONTHS = { "January", "February", "March", "April", "May", "June", "July", "August",
    "September", "October", "November", "December" }

local UPDATE = 0    -- `shown` for "everything since your last version"; else an index in `data`

local frame
local data          -- ns.GetChangelogData(), loaded on first open
local since         -- the version the player had before (false: unknown), nil without an update
local newEntries    -- indices in `data` of the versions after `since`
local shown         -- what is shown: UPDATE or an index in `data`
local view          -- what is shown, ready to render (BuildView)
local open          -- the item whose details are shown
local itemTop, itemBottom = {}, {} -- [item] = its place in the content

---------------------------------------------------------------------------
-- Versions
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

local function InstalledVersion()
    local version = GetAddOnMetadata and GetAddOnMetadata(ADDON, "Version")
    if not version or version:find("@", 1, true) then return nil end -- git checkout: not filled in by the packager
    return version
end

-- The newest version to show ("Unreleased" only in a git checkout).
local function NewestEntry()
    if data[1] and IsDev(data[1]) and data[2] and not ns.isDevBuild then return 2 end
    return 1
end

-- Versions released after the one the player last ran.
local function FindNewEntries()
    local list, from = {}, Norm(since or "")
    for i = NewestEntry(), #data do
        if Norm(data[i].version) == from then return list end
        list[#list + 1] = i
    end
    -- That version is not in the changelog (older than this window, or unknown): just the newest.
    return { NewestEntry() }
end

---------------------------------------------------------------------------
-- What to show
---------------------------------------------------------------------------

local function CountLabel(kind, count)
    local info = KINDS[kind]
    return ("%d %s"):format(count, count == 1 and info.one or info.many)
end

-- Merges versions (a list of indices, newest first) into one list of sections.
local function BuildView(indices)
    local sections, byKey, text = {}, {}, {}
    for _, index in ipairs(indices) do
        local entry = data[index]
        for _, paragraph in ipairs(entry.text or {}) do text[#text + 1] = paragraph end
        for _, source in ipairs(entry.sections) do
            local title = source.title or "Changes"
            local kind = TITLES[title:lower()] or "other"
            local key = kind == "other" and title or kind
            local section = byKey[key]
            if not section then
                section = { kind = kind, title = title, items = {}, place = KINDS[kind].order * 100 + #sections }
                byKey[key] = section
                sections[#sections + 1] = section
            end
            for _, item in ipairs(source.items) do section.items[#section.items + 1] = item end
        end
    end
    table.sort(sections, function(a, b) return a.place < b.place end)

    local newest = data[indices[1]]
    local result = { sections = sections, text = text }
    local first, count = sections[1], 0
    for _, section in ipairs(sections) do
        section.label = section.title
        if KINDS[section.kind].one then
            local allNamed = true
            for _, item in ipairs(section.items) do allNamed = allNamed and item.name ~= nil end
            -- Plain lines are not always one change each: do not count them.
            if allNamed then section.label = CountLabel(section.kind, #section.items) end
        end
        count = count + #section.items
    end
    -- The first section's count is the title, when it says something ("6 new features").
    if first and first.label ~= first.title then
        result.title, first.label = first.label, nil
    else
        result.title = "What's new in " .. (IsDev(newest) and "development" or newest.version)
    end
    result.subtitle = VersionLabel(newest)
    if #indices > 1 then
        result.subtitle = ("%s, and everything since your last version (%s)"):format(result.subtitle, since)
    elseif DateLabel(newest) ~= "" then
        result.subtitle = result.subtitle .. ", " .. DateLabel(newest)
    end
    -- Small lines show only their name next to big ones; without big ones there is room for the sentence too.
    result.roomy = not (first and first.kind == "new")
    -- Lines start closed, so that everything new is in view. A single change has all the room.
    if count == 1 then result.open = first.items[1] end
    return result
end

---------------------------------------------------------------------------
-- Content (pooled regions)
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

local function Place(region, x, y)
    region:ClearAllPoints()
    region:SetPoint("TOPLEFT", x, -y)
end

local function Text(key, text, x, y, width, r, g, b)
    local fs = Acquire(key)
    fs:SetWidth(width)
    fs:SetText(text)
    fs:SetTextColor(r, g, b)
    Place(fs, x, y)
    return fs, fs:GetStringHeight()
end

local Render

local function ScrollTo(offset)
    local scroll = frame.Scroll
    local limit = math.max(0, frame.Content:GetHeight() - scroll:GetHeight())
    scroll:SetVerticalScroll(math.max(0, math.min(limit, offset)))
end

-- Opens or closes a line. It stays where it is on the screen, unless its details would not fit below it.
local function ToggleRow(row)
    local item = row.item
    local offset = frame.Scroll:GetVerticalScroll() - itemTop[item]
    open = open ~= item and item or nil
    GameTooltip:Hide()
    Render()
    offset = offset + itemTop[item]
    local bottom = itemBottom[item] - frame.Scroll:GetHeight()
    offset = math.min(math.max(offset, bottom), itemTop[item])
    frame.Scroll:UpdateScrollChildRect()
    ScrollTo(offset)
    -- The scroll bar only learns the new height with the next layout, and may have cut the offset short.
    local current = view
    C_Timer.After(0, function()
        if view == current and frame:IsShown() then ScrollTo(offset) end
    end)
end

local function SetupPools(content)
    local function Font(template)
        return function()
            local fs = content:CreateFontString(nil, "ARTWORK", template)
            fs:SetJustifyH("LEFT")
            fs:SetJustifyV("TOP")
            fs:SetWordWrap(true)
            fs:SetNonSpaceWrap(true)
            return fs
        end
    end
    local function Texture(layer)
        return function() return content:CreateTexture(nil, layer) end
    end
    Pool("section", Font("GameFontNormal"))
    Pool("name", Font("GameFontNormalLarge"))
    Pool("text", Font("GameFontHighlight"))
    Pool("box", Texture("BACKGROUND"))
    Pool("iconBorder", Texture("BORDER"))
    Pool("icon", Texture("ARTWORK"))
    Pool("picture", Texture("ARTWORK"))

    local hasAtlas = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(ARROW_ATLAS) ~= nil
    Pool("row", function()
        local row = CreateFrame("Button", nil, content)
        local hover = row:CreateTexture(nil, "HIGHLIGHT")
        hover:SetAllPoints()
        hover:SetColorTexture(1, 1, 1, 0.06)
        local arrow = row:CreateTexture(nil, "ARTWORK")
        arrow:SetPoint("RIGHT", -11, 0)
        if hasAtlas then
            arrow:SetAtlas(ARROW_ATLAS)
            arrow:SetSize(8, 12)
        else
            arrow:SetSize(14, 14)
        end
        function row:SetOpen(isOpen)
            if hasAtlas then
                arrow:SetRotation(isOpen and math.pi / 2 or -math.pi / 2)
            else
                arrow:SetTexture(isOpen and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")
            end
        end
        row:SetScript("OnClick", ToggleRow)
        return row
    end)
end

local function DefaultIcon()
    return GetAddOnMetadata and GetAddOnMetadata(ADDON, "IconTexture") or "Interface\\Icons\\INV_Misc_Note_01"
end

-- One change, from y down. Returns where the next one starts.
local function RenderItem(item, section, y)
    local isOpen = open == item
    local big = section.kind == "new" and item.name ~= nil
    local showLine = item.line ~= nil and (big or view.roomy or isOpen or not item.name)
    local canOpen = (item.more or item.picture or (item.line and not (big or view.roomy or not item.name))) and true or false
    local x = big and ICON_TEXT_X or TEXT_X
    local width = CONTENT_W - x - ARROW_W
    local top, pad = y, big and 8 or 5

    y = y + pad
    local nameText, lineText, nameH, lineH
    if item.name then
        nameText, nameH = Text(big and "name" or "text", item.name, x, y, width, 1, 1, 1)
        y = y + nameH
    end
    if showLine then
        if nameText then y = y + 3 end
        lineText, lineH = Text("text", item.line, x, y, width, 0.8, 0.78, 0.74)
        y = y + lineH
    end
    y = y + pad

    if big then
        local extra = math.max(0, ROW_H - (y - top)) -- center the text next to the icon
        if extra > 0 then
            Place(nameText, x, top + pad + extra / 2)
            if lineText then Place(lineText, x, top + pad + extra / 2 + nameH + 3) end
            y = top + ROW_H
        end
        local iconY = top + (y - top - ICON) / 2
        local border = Acquire("iconBorder")
        border:SetColorTexture(0.42, 0.4, 0.36, 1)
        border:SetSize(ICON + 2, ICON + 2)
        Place(border, 10, iconY - 1)
        local icon = Acquire("icon")
        icon:SetSize(ICON, ICON)
        icon:SetTexture(item.icon or DefaultIcon())
        if item.icon then icon:SetTexCoord(0.07, 0.93, 0.07, 0.93) else icon:SetTexCoord(0, 1, 0, 1) end
        Place(icon, 11, iconY)
    end
    if canOpen then
        local row = Acquire("row")
        row.item = item
        row:SetSize(CONTENT_W, y - top)
        row:SetOpen(isOpen)
        Place(row, 0, top)
    end

    if isOpen then
        y = y + 2
        if item.picture then
            local picture = Acquire("picture")
            picture:SetSize(PICTURE_W, PICTURE_H)
            picture:SetTexture(PICTURES .. item.picture .. ".jpg")
            Place(picture, x, y)
            y = y + PICTURE_H + 10
        end
        for _, text in ipairs(item.more or {}) do
            local h
            if text:find("^Where:") then
                _, h = Text("text", text, x, y, width, 0.56, 0.83, 1)
            else
                _, h = Text("text", text, x, y, width, 0.87, 0.85, 0.81)
            end
            y = y + h + 7
        end
        y = y + 5
    end
    if big or isOpen then
        local box = Acquire("box")
        if isOpen then box:SetColorTexture(1, 0.82, 0, 0.07) else box:SetColorTexture(1, 1, 1, 0.035) end
        box:SetSize(CONTENT_W, y - top)
        Place(box, 0, top)
    end
    itemTop[item], itemBottom[item] = top, y
    return y + (big and 4 or 0)
end

function Render()
    ReleaseAll()
    wipe(itemTop)
    wipe(itemBottom)
    local y = 0
    for _, text in ipairs(view.text) do
        local _, h = Text("text", text, TEXT_X, y, CONTENT_W - TEXT_X * 2, 0.8, 0.78, 0.74)
        y = y + h + 10
    end
    for i, section in ipairs(view.sections) do
        if section.label then
            if i > 1 then y = y + 12 end
            local c = KINDS[section.kind].color
            local _, h = Text("section", section.label, TEXT_X, y, CONTENT_W - TEXT_X * 2, c[1], c[2], c[3])
            y = y + h + 4
        end
        for _, item in ipairs(section.items) do y = RenderItem(item, section, y) end
    end
    frame.Content:SetHeight(math.max(1, y))
end

local function Show(which)
    shown = which
    view = BuildView(which == UPDATE and newEntries or { which })
    open = view.open
    frame.Title:SetText(view.title)
    frame.Subtitle:SetText(view.subtitle)
    Render()
    if not ns.db.changelogWindow.tall then
        local needed = frame.top + HEADER_H + frame.Content:GetHeight() + 12 + FOOTER_H + frame.insetBottom
        frame:SetHeight(math.max(MIN_H, math.min(AUTO_MAX_H, math.ceil(needed))))
    end
    frame.Scroll:SetVerticalScroll(0)
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------

local function IsShown(which) return shown == which end

-- Moves a menu row's text (and radio button) to the right, for the levels in the version menu.
local function Indent(row, level)
    if level == 0 then return end
    row:AddInitializer(function(button)
        local region = button.leftTexture1 or button.fontString -- the text is anchored to the radio button
        local _, _, _, x, y = region:GetPoint(1)
        region:SetPoint("LEFT", (x or 0) + level * MENU_INDENT, y or 0)
    end)
end

local function AddVersion(menu, index, level)
    local date = DateLabel(data[index])
    local text = VersionLabel(data[index]) .. (date ~= "" and "  |cff999999" .. date .. "|r" or "")
    Indent(menu:CreateRadio(text, IsShown, Show, index), level)
end

-- All versions in one list, indented by major > minor > patches. A minor version without patches gets no
-- heading of its own.
local function OpenVersionMenu(button)
    MenuUtil.CreateContextMenu(button, function(_, root)
        root:SetScrollMode(600)
        root:SetMinimumWidth(250)
        root:CreateTitle("Installed: " .. (InstalledVersion() or "dev checkout"))
        if newEntries and #newEntries > 1 then
            root:CreateRadio("Since your last version", IsShown, Show, UPDATE)
        end

        local function MinorOf(index) return data[index] and data[index].version:match("^v?%d+%.%d+") end
        local lastMajor, lastMinor
        for i, entry in ipairs(data) do
            local major, minor = Norm(entry.version):match("^%d+"), MinorOf(i)
            if not (major and minor) then
                AddVersion(root, i, 0) -- in development
            else
                if major ~= lastMajor then
                    root:CreateDivider()
                    root:CreateTitle("Version " .. major)
                end
                local hasHeading = minor == lastMinor or minor == MinorOf(i + 1)
                if hasHeading and minor ~= lastMinor then
                    Indent(root:CreateTitle("|cffffffff" .. minor .. "|r"), 1)
                end
                AddVersion(root, i, hasHeading and 2 or 1)
                lastMajor, lastMinor = major, minor
            end
        end
    end)
end

local function SavePosition()
    local saved = ns.db.changelogWindow
    local point, _, relPoint, x, y = frame:GetPoint(1)
    saved.point, saved.relPoint, saved.x, saved.y = point, relPoint, x, y
end

local function RestorePosition()
    local saved = ns.db.changelogWindow
    saved.height = nil -- of the old two-column window; `tall` is only set by resizing this one
    frame:ClearAllPoints()
    if saved.point then
        frame:SetPoint(saved.point, UIParent, saved.relPoint or saved.point, saved.x or 0, saved.y or 0)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    end
    frame:SetSize(WIDTH, math.max(MIN_H, math.min(MAX_H, saved.tall or AUTO_MAX_H)))
end

local function CreateFooter()
    local footer = CreateFrame("Frame", nil, frame)
    footer:SetPoint("BOTTOMLEFT", frame.insetSide, frame.insetBottom)
    footer:SetPoint("BOTTOMRIGHT", -frame.insetSide, frame.insetBottom)
    footer:SetHeight(FOOTER_H)
    local line = footer:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(1, 1, 1, 0.1)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT")
    line:SetPoint("TOPRIGHT")

    local check = CreateFrame("CheckButton", nil, footer, "UICheckButtonTemplate")
    check:SetSize(26, 26)
    check:SetPoint("LEFT", 8, 0)
    local label = check:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    label:SetPoint("LEFT", check, "RIGHT", 2, 0)
    label:SetText("Show this after an update")
    check:SetHitRectInsets(0, -label:GetStringWidth() - 6, 0, 0)
    check:SetScript("OnShow", function(self) self:SetChecked(ns.db.showWhatsNew) end)
    check:SetScript("OnClick", function(self) ns.db.showWhatsNew = self:GetChecked() and true or false end)
    check:SetChecked(ns.db.showWhatsNew)

    local done = CreateFrame("Button", nil, footer, "UIPanelButtonTemplate")
    done:SetSize(110, 24)
    done:SetPoint("RIGHT", -24, 0) -- (the resize grip is in the corner)
    done:SetText("Got it")
    done:SetScript("OnClick", function() frame:Hide() end)
end

local function CreateWindow()
    data = ns.GetChangelogData and ns.GetChangelogData() or {}

    local name = ADDON .. "ChangelogFrame"
    frame = ns.Compat.CreatePanelFrame(name, ADDON .. " - What's New")
    frame.top = frame.insetTop + 12 -- the title starts this far below the frame's top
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

    frame.Title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    frame.Title:SetPoint("TOPLEFT", SIDE + TEXT_X, -frame.top)
    frame.Title:SetTextColor(1, 0.82, 0)
    frame.Subtitle = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    frame.Subtitle:SetPoint("TOPLEFT", frame.Title, "BOTTOMLEFT", 0, -6)
    frame.Subtitle:SetTextColor(0.7, 0.68, 0.64)

    if MenuUtil and MenuUtil.CreateContextMenu then
        local versions = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
        versions:SetSize(110, 24)
        versions:SetPoint("TOPRIGHT", -36, -frame.top)
        versions:SetText("All versions")
        versions:SetScript("OnClick", OpenVersionMenu)
    end

    local scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    scroll.scrollBarHideable = true -- no scroll bar while everything fits
    scroll:SetPoint("TOPLEFT", SIDE, -frame.top - HEADER_H)
    scroll:SetPoint("BOTTOMRIGHT", -36, frame.insetBottom + FOOTER_H + 6)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(CONTENT_W, 1)
    scroll:SetScrollChild(content)
    frame.Scroll, frame.Content = scroll, content
    SetupPools(content)
    CreateFooter()

    -- Vertical resize grip
    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -5, 5)
    grip:SetFrameLevel(frame:GetFrameLevel() + 10)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function() frame:StartSizing("BOTTOM") end)
    grip:SetScript("OnMouseUp", function()
        frame:StopMovingOrSizing()
        ns.db.changelogWindow.tall = math.floor(frame:GetHeight() + 0.5)
        SavePosition()
    end)

    tinsert(UISpecialFrames, name) -- Escape closes it
    RestorePosition()
end

-- from (only used for testing): show it as after an update from that version.
function ns.ShowChangelog(from)
    if not ns.db then return end
    if not frame then CreateWindow() end
    if #data == 0 then return end
    if from ~= nil then ns.updatedFrom, shown = from, nil end
    if shown == nil then
        since = ns.updatedFrom
        newEntries = since ~= nil and FindNewEntries() or nil
        if newEntries and #newEntries == 0 then newEntries = nil end
        Show(newEntries and UPDATE or NewestEntry())
    end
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
    local version = InstalledVersion()
    if not version then
        ns.isDevBuild = true
        return
    end
    local seen = db.lastSeenVersion
    db.lastSeenVersion = version
    if seen == version then return end
    if seen == nil and ns.isNewInstall then return end -- fresh install: nothing is "new" yet
    ns.updatedFrom = seen or false -- false: updated from a version older than this changelog window

    C_Timer.After(3, function()
        if db.showWhatsNew then
            ns.Print(("Updated to %s. Here's what's new (reopen any time with %s)."):format(version, COMMAND))
            ns.ShowChangelog()
        else
            ns.Print(("Updated to %s. Type %s to see what's new."):format(version, COMMAND))
        end
    end)
end)
