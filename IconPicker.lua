-- BetterTransmog: Icon picker
-- Search box and quick filters in Blizzard's outfit name/icon popup (TransmogFrame.OutfitPopup).
--
-- The popup opens exactly as Blizzard built it (its list starts with the viewed outfit's icons). Only
-- once the player types or picks a filter does its icon grid get our list, through the grid's own
-- public method (SetSelectionsDataProvider); Blizzard puts its list back each time the popup opens.
-- Okay saves the texture of the "current icon" button, never a list position, so all we have to keep
-- right is the grid's selected index (Reselect).
--
-- Icons have no names in game. The names are in the load-on-demand addon BetterTransmog_Icons (about
-- 1 MB), loaded by the first search, category or icon tooltip. They stay one string that is searched directly: no table per icon.
-- Format: see tools/make_iconnames.py. Similar words ("dagger" also finds "knife") and the categories of the
-- Items and Spells menus are in IconWords.lua. Work is spread over frames by a coroutine that runs in an
-- OnUpdate only while a search is going on.

local _, ns = ...
local Compat = ns.Compat
local IconWords = ns.IconWords

local NAMES_ADDON = "BetterTransmog_Icons"
local ID_LETTERS = 5       -- an icon's ID in the names: this many capital letters, base 26
local LOOK_BACK = 105      -- longer than any name + ID (MAX_NAME in tools/make_iconnames.py)
local BUDGET = 0.004       -- seconds of search work per frame
local TYPING_DELAY = 0.1   -- seconds to wait for the next letter

local FILTERS = {
    { key = "all", text = "All", width = 36 },
    { key = "outfit", text = "This outfit", width = 72 },
    { key = "items", text = "Items", all = "All items", width = 92 },   -- all: has a menu of categories
    { key = "spells", text = "Spells", all = "All spells", width = 92 },
}

local find, sub, byte, gsub, match, gmatch = string.find, string.sub, string.byte, string.gsub, string.match, string.gmatch
local strlower, tonumber, type = string.lower, tonumber, type

local popup, row           -- Blizzard's popup; our row of controls (built on first use)
local active = false       -- the popup is open with our controls
local filter = "all"
local category             -- of the Items or Spells menu (see IconWords.lua), or nil
local words, wordsKey = {}, ""
local list                 -- the icons shown while our list is in the grid (nil: Blizzard's list is)

---------------------------------------------------------------------------
-- Icon names
---------------------------------------------------------------------------

local names, namesError

-- Called by BetterTransmog_Icons (a global: it is another addon).
function BetterTransmog_RegisterIconNames(text)
    names = text
end

local function LoadNames()
    if names or namesError then return names ~= nil end
    local reason
    if Compat.LoadAddOn then
        local _, why = Compat.LoadAddOn(NAMES_ADDON)
        reason = why
    end
    if names then return true end
    if reason == "DISABLED" then
        namesError = "Searching needs \"BetterTransmog (icon names)\". Turn it on in the AddOns list, then /reload."
    elseif reason == "MISSING" then
        namesError = "Searching needs the BetterTransmog_Icons folder, which comes with BetterTransmog. Please reinstall BetterTransmog."
    else
        namesError = "The icon names could not be loaded" .. (reason and " (" .. tostring(reason) .. ")." or ".")
    end
    return false
end

---------------------------------------------------------------------------
-- Matching
---------------------------------------------------------------------------

-- What the player typed -> words to look for, longest first (the fewest places to check).
local function ParseWords(text)
    local result, seen = {}, {}
    for word in gmatch(strlower(text), "[%w\128-\255]+") do
        -- "swords" also finds "sword". ("dress" keeps its s.)
        if #word > 3 and match(word, "[^s]s$") then word = sub(word, 1, -2) end
        -- Most icon files start with "inv_": left out of the names, so ignored here.
        if word ~= "inv" and not seen[word] then
            seen[word] = true
            result[#result + 1] = word
        end
    end
    table.sort(result, function(a, b)
        if #a ~= #b then return #a > #b end
        return a < b
    end)
    return result
end

local function IsLetter(code)
    return code ~= nil and code >= 97 and code <= 122
end

-- Does a word of the name start with `word`? whole: and end with it (a plural s is fine). Numbers are often
-- stuck to words ("01bracer"), so a word starts and ends wherever the letters do.
local function HasWord(name, word, whole)
    local from, to = find(name, word, 1, true)
    while from do
        if from == 1 or not IsLetter(byte(name, from - 1)) then
            if not whole then return true end
            local after = byte(name, to + 1)
            if after == 115 then after = byte(name, to + 2) end -- "s"
            if not IsLetter(after) then return true end
        end
        from, to = find(name, word, from + 1, true)
    end
    return false
end

local function HasAnyWord(name, list)
    for i = 1, #list do
        if HasWord(name, list[i], true) then return true end
    end
    return false
end

-- list: a category's want or avoid
local function HasAnyOf(name, list)
    for i = 1, #list do
        local word = list[i]
        if word.inside then
            if find(name, word.text, 1, true) then return true end
        elseif HasWord(name, word.text, true) then
            return true
        end
    end
    return false
end

local function InCategory(name)
    if not HasAnyOf(name, category.want) or HasAnyOf(name, category.avoid) then return false end
    return category.spell == nil or HasAnyWord(name, IconWords.SPELL_NAMES) == category.spell
end

-- How well a name fits, by its worst word. 1: a word of the name starts with it, 2: the name has a similar
-- word, 3: it is somewhere in the name. false: no match, or not in the chosen category.
local function Rank(name)
    local rank = 1
    for i = 1, #words do
        local word = words[i]
        if not HasWord(name, word) then
            local similar = IconWords.GetSimilar(word)
            if similar and HasAnyWord(name, similar) then
                if rank < 2 then rank = 2 end
            elseif find(name, word, 1, true) then
                rank = 3
            else
                return false
            end
        end
    end
    if category and not InCategory(name) then return false end
    return rank
end

local function DecodeID(letters)
    local id = 0
    for i = 1, ID_LETTERS do id = id * 26 + byte(letters, i) - 65 end
    return id
end

local function EncodeID(id)
    local letters = ""
    for _ = 1, ID_LETTERS do
        letters = string.char(65 + id % 26) .. letters
        id = math.floor(id / 26)
    end
    return letters
end

-- Where the name around position `at` starts: after the previous ID or line break.
local function NameStart(at)
    local from = at > LOOK_BACK and at - LOOK_BACK or 1
    local start = match(sub(names, from, at - 1), ".*[%u\n]()")
    return start and from + start - 1 or from
end

-- The name of one icon, or nil. Capital letters only come in IDs, five at a time, so this can't hit half of one.
local function GetName(id)
    local idStart = id > 0 and find(names, EncodeID(id), 1, true)
    return idStart and sub(names, NameStart(idStart), idStart - 1) or nil
end

local deadline = 0
local function Breathe()
    if Compat.Now() > deadline then coroutine.yield() end
end

-- What to scan the names for: every match has at least one of these somewhere.
local function GetSeeds()
    local seeds = {}
    if #words > 0 then
        seeds[1] = words[1]
        for _, word in ipairs(IconWords.GetSimilar(words[1]) or {}) do seeds[#seeds + 1] = word end
    else
        for _, word in ipairs(category.want) do seeds[#seeds + 1] = word.text end
    end
    return seeds
end

-- The rank of every name looked at: { [file ID] = rank, or false for no match }.
local function FindNames()
    local ranks = {}
    if not names then return ranks end
    local n = 0
    for _, seed in ipairs(GetSeeds()) do
        local pos = 1
        while true do
            local hit = find(names, seed, pos, true)
            if not hit then break end
            local idStart = find(names, "%u", hit)
            if not idStart then break end
            pos = idStart + ID_LETTERS
            local id = DecodeID(sub(names, idStart, pos - 1))
            if ranks[id] == nil then ranks[id] = Rank(sub(names, NameStart(hit), idStart - 1)) end
            n = n + 1
            if n % 100 == 0 then Breathe() end
        end
    end
    return ranks
end

---------------------------------------------------------------------------
-- The icon list
---------------------------------------------------------------------------

-- The viewed outfit's icons in slot order; whatever the slot columns don't give us comes after.
local function OutfitIcons()
    local icons = {}
    local preview = TransmogFrame.CharacterPreview
    if preview then
        for _, key in ipairs({ "LeftSlots", "RightSlots", "BottomSlots" }) do
            local column = preview[key]
            local slots = column and column.GetLayoutChildren and column:GetLayoutChildren()
            for _, slot in ipairs(slots or {}) do
                if slot.GetCurrentIcons and slot:IsShown() then
                    for _, icon in ipairs(slot:GetCurrentIcons()) do icons[#icons + 1] = icon end
                end
            end
        end
    end
    if TransmogFrame.GetViewedOutfitIcons then
        for _, icon in ipairs(TransmogFrame:GetViewedOutfitIcons()) do icons[#icons + 1] = icon end
    end
    return icons
end

-- The same icon lists Blizzard's popup uses: the player's own loose files first, then the game's.
local function GameIcons(loose, game)
    local icons = {}
    if loose then loose(icons) end
    if game then game(icons) end
    return icons
end

-- Runs as a coroutine (see Breathe). Returns the icons to show, best matches first, no duplicates.
local function BuildList()
    local searching = #words > 0 or category ~= nil
    local ranks = searching and FindNames()
    local byRank, seen = { {}, {}, {} }, {}

    local function Add(source)
        for i = 1, #source do
            local icon = tonumber(source[i]) or source[i]
            if not seen[icon] then
                seen[icon] = true
                local rank = 1
                if searching then
                    rank = ranks[icon]
                    if not rank and type(icon) == "string" then
                        -- A loose file: its name is all we get, and all we need.
                        local name = gsub(strlower(match(icon, "[^\\/]*$")), "[^a-z0-9]+", "_")
                        rank = Rank((gsub(name, "^inv_", "")))
                    end
                end
                if type(icon) == "string" and not find(icon, "[\\/]") then icon = [[INTERFACE\ICONS\]] .. icon end
                if rank then
                    local icons = byRank[rank]
                    icons[#icons + 1] = icon
                end
            end
            if i % 200 == 0 then Breathe() end
        end
    end

    -- A category goes by name, so it looks through everything (see SPELL_NAMES in IconWords.lua).
    local both = filter == "all" or category ~= nil
    if both or filter ~= "spells" then Add(OutfitIcons()) end
    if both or filter == "spells" then Add(GameIcons(GetLooseMacroIcons, GetMacroIcons)) end
    if both or filter == "items" then Add(GameIcons(GetLooseMacroItemIcons, GetMacroItemIcons)) end
    local result = byRank[1]
    for rank = 2, 3 do
        for i, icon in ipairs(byRank[rank]) do
            result[#result + 1] = icon
            if i % 1000 == 0 then Breathe() end
        end
    end
    return result
end

---------------------------------------------------------------------------
-- The grid
---------------------------------------------------------------------------

-- A texture reads back as its file ID, also when it was set from a path (loose files).
local function IsIcon(icon, texture)
    return icon == texture
        or (type(icon) == "string" and GetFileIDFromPath ~= nil and GetFileIDFromPath(icon) == texture)
end

-- Marks the current icon in our list (or none, if it isn't in it).
local function Reselect()
    if not list then return end
    local texture = popup.BorderBox.SelectedIconArea.SelectedIconButton:GetIconTexture()
    local grid = popup.IconSelector
    local index = grid:GetSelectedIndex()
    if index and list[index] ~= nil and IsIcon(list[index], texture) then return end
    index = nil
    if texture ~= nil then
        for i = 1, #list do
            if IsIcon(list[i], texture) then
                index = i
                break
            end
        end
    end
    grid:SetSelectedIndex(index)
    popup:SetSelectedIconText()
end

local function ShowMessage(text)
    row.Message:SetText(text or "")
end

local function ShowList(icons)
    list = icons
    popup.IconSelector:SetSelectionsDataProvider(
        function(index) return icons[index] end,
        function() return #icons end)
    Reselect()

    if #icons > 0 then
        ShowMessage(nil)
    elseif (#words > 0 or category) and not names then
        ShowMessage(namesError)
    elseif #words > 0 then
        ShowMessage("No icons found for \"" .. strtrim(row.Search:GetText()) .. "\""
            .. (filter == "all" and "." or " with this filter.")
            .. "\n\nIcon names are English. Try one short word, like sword, helm or fire.")
    else
        ShowMessage("There are no icons to show here.")
    end
end

-- No search, no filter: the list the popup opened with.
local function ShowBlizzardList()
    ShowMessage(nil)
    if not list then return end
    list = nil
    popup.IconSelector:SetSelectionsDataProvider(
        function(index) return popup:GetIconByIndex(index) end,
        function() return popup:GetNumIcons() end)
    popup:ReevaluateSelectedIcon()
    popup.IconSelector:ScrollToSelectedIndex()
end

---------------------------------------------------------------------------
-- Searching over several frames
---------------------------------------------------------------------------

local worker, thread
local wait = 0

local function StopSearch()
    thread = nil
    if worker then worker:Hide() end
end

local function OnUpdate(_, elapsed)
    wait = wait - elapsed
    if wait > 0 then return end
    if not thread then
        if #words > 0 or category then LoadNames() end
        thread = coroutine.create(BuildList)
    end
    deadline = Compat.Now() + BUDGET
    local ok, result = coroutine.resume(thread)
    if not ok then
        StopSearch()
        geterrorhandler()(result)
    elseif coroutine.status(thread) == "dead" then
        StopSearch()
        ShowList(result)
    end
end

-- (Re)starts the search with the current words and filter. The old list stays until the new one is ready.
local function Update(delay)
    StopSearch()
    if #words == 0 and filter == "all" then
        ShowBlizzardList()
        return
    end
    if not worker then
        worker = CreateFrame("Frame")
        worker:Hide()
        worker:SetScript("OnUpdate", OnUpdate)
    end
    wait = delay or 0
    worker:Show()
end

---------------------------------------------------------------------------
-- Icon names on hover
---------------------------------------------------------------------------

local hooked = setmetatable({}, { __mode = "k" }) -- the grid's buttons that have our scripts

local function OnIconEnter(button)
    if not active then return end
    local icon = button:GetIconTexture()
    local name = type(icon) == "number" and LoadNames() and GetName(icon)
    if not name then return end
    GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
    GameTooltip:SetText((gsub(name, "_", " ")), 1, 1, 1)
    if #words == 0 then
        GameTooltip:AddLine("Search for a word of this name to find similar icons.", 1, 0.82, 0, true)
    end
    GameTooltip:Show()
end

local function OnIconLeave(button)
    if GameTooltip:IsOwned(button) then GameTooltip:Hide() end
end

-- Blizzard fills (and reuses) a button of the grid.
local function OnButtonSetup(_, button)
    if hooked[button] then return end
    hooked[button] = true
    button:HookScript("OnEnter", OnIconEnter)
    button:HookScript("OnLeave", OnIconLeave)
end

---------------------------------------------------------------------------
-- Controls
---------------------------------------------------------------------------

local function RefreshButtons()
    for _, button in ipairs(row.Buttons) do
        local selected = button.key == filter
        button.Background:SetColorTexture(1, selected and 0.82 or 1, selected and 0 or 1, selected and 0.3 or 0.08)
        button:SetNormalFontObject(selected and GameFontNormalSmall or GameFontHighlightSmall)
        button:SetText(selected and category and category.text or button.label)
    end
end

local function SetFilter(key, newCategory)
    if filter == key and category == newCategory then return end
    filter, category = key, newCategory
    RefreshButtons()
    Update()
end

local function OnSearchChanged(box)
    if not active then return end
    local newWords = ParseWords(box:GetText())
    local key = table.concat(newWords, " ")
    if key == wordsKey then return end
    words, wordsKey = newWords, key
    Update(TYPING_DELAY)
end

-- "Items" and "Spells": everything, or one of the categories in the submenus.
local function SetupCategoryMenu(button, info)
    local function IsSelected(entry) return filter == info.key and category == (entry or nil) end
    local function Select(entry) SetFilter(info.key, entry or nil) end
    button:SetupMenu(function(_, root)
        root:CreateRadio(info.all, IsSelected, Select, false)
        for _, group in ipairs(IconWords.GetCategories(info.key)) do
            local submenu = root:CreateButton(group.text)
            for _, entry in ipairs(group.entries) do
                submenu:CreateRadio(entry.text, IsSelected, Select, entry)
            end
        end
    end)
    local arrow = button:CreateTexture(nil, "ARTWORK")
    arrow:SetAtlas("common-icon-forwardarrow")
    arrow:SetSize(6, 9)
    arrow:SetPoint("RIGHT", -5, 0)
    arrow:SetRotation(-math.pi / 2)
    button:GetFontString():SetPoint("CENTER", -6, 0) -- room for the arrow
end

-- The row under the outfit's name, where Blizzard has "Choose an icon" and its filter menu:
-- the popup is 525 wide, the row 31 high, the grid starts at y = -97.
local function CreateRow()
    row = CreateFrame("Frame", nil, popup.BorderBox)
    row:SetAllPoints()

    local search = CreateFrame("EditBox", nil, row, "SearchBoxTemplate")
    search:SetSize(156, 20)
    search:SetPoint("TOPLEFT", 30, -70)
    search:SetAutoFocus(false)
    search:SetMaxLetters(60)
    if search.Instructions then search.Instructions:SetText("Search icons") end
    search:HookScript("OnTextChanged", OnSearchChanged)
    -- Escape empties the box first; pressed again it leaves the box. It never closes the popup.
    search:SetScript("OnEscapePressed", function(self)
        if self:GetText() ~= "" then self:SetText("") else self:ClearFocus() end
    end)
    search:SetScript("OnTabPressed", function() popup.BorderBox.IconSelectorEditBox:SetFocus() end)
    row.Search = search

    row.Buttons = {}
    local previous
    for i, info in ipairs(FILTERS) do
        local button = CreateFrame(info.all and "DropdownButton" or "Button", nil, row)
        button.key, button.label = info.key, info.text
        button:SetSize(info.width, 20)
        if previous then
            button:SetPoint("LEFT", previous, "RIGHT", 4, 0)
        else
            button:SetPoint("LEFT", search, "RIGHT", 8, 0)
        end
        button.Background = button:CreateTexture(nil, "BACKGROUND")
        button.Background:SetAllPoints()
        local highlight = button:CreateTexture(nil, "HIGHLIGHT")
        highlight:SetAllPoints()
        highlight:SetColorTexture(1, 1, 1, 0.12)
        button:SetNormalFontObject(GameFontHighlightSmall)
        button:SetText(info.text)
        if info.all then
            SetupCategoryMenu(button, info)
        else
            button:SetScript("OnClick", function(self)
                PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
                SetFilter(self.key)
            end)
        end
        row.Buttons[i] = button
        previous = button
    end

    row.Message = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.Message:SetPoint("CENTER", popup.IconSelector, "CENTER", 0, 40)
    row.Message:SetWidth(380)
end

---------------------------------------------------------------------------
-- Hooks
---------------------------------------------------------------------------

-- Blizzard swaps its row for a "drop here" area while the cursor holds an item, spell, ...; so do we.
local function RefreshRow()
    if not active then return end
    local box = popup.BorderBox
    row:SetShown(not box.IconDragArea:IsShown())
    box.IconSelectionText:Hide()
    box.IconTypeDropdown:Hide()
end

local function OnPopupShow()
    -- With a controller, Blizzard's popup is driven by its own bindings and filter menu: leave it alone.
    if not ns.db.iconSearch or (InputUtil and InputUtil.IsGamepadUIEnabled and InputUtil.IsGamepadUIEnabled()) then
        return
    end
    if not row then CreateRow() end
    filter, category, words, wordsKey, list = "all", nil, {}, "", nil
    row.Search:SetText("")
    ShowMessage(nil)
    RefreshButtons()
    active = true
    RefreshRow()
end

local function OnPopupHide()
    if not active then return end
    active = false
    StopSearch()
    list = nil
    for _, button in ipairs(row.Buttons) do
        if button.CloseMenu and button:IsMenuOpen() then button:CloseMenu() end
    end
    row:Hide()
end

ns.OnTransmogLoaded(function(frame)
    local p = frame.OutfitPopup
    local box, grid = p and p.BorderBox, p and p.IconSelector
    -- Everything used later; a client without it keeps Blizzard's popup as it is.
    if not (box and grid and grid.SetSelectionsDataProvider and grid.SetSelectedIndex and grid.GetSelectedIndex
        and grid.ScrollToSelectedIndex and p.UpdateStateFromCursorType and p.SetIconFromMouse
        and p.ReevaluateSelectedIcon and p.SetSelectedIconText and p.GetIconByIndex and p.GetNumIcons
        and box.IconDragArea and box.IconSelectionText and box.IconTypeDropdown and box.IconSelectorEditBox
        and box.SelectedIconArea and box.SelectedIconArea.SelectedIconButton
        and GetMacroIcons and GetMacroItemIcons) then
        return
    end
    popup = p
    if grid.RunSetup then hooksecurefunc(grid, "RunSetup", OnButtonSetup) end
    popup:HookScript("OnShow", OnPopupShow)
    popup:HookScript("OnHide", OnPopupHide)
    hooksecurefunc(popup, "UpdateStateFromCursorType", RefreshRow)
    -- Dropping an item or spell on the popup picks its icon, by its place in Blizzard's list.
    hooksecurefunc(popup, "SetIconFromMouse", Reselect)
end)
