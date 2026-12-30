-- BetterTransmog: Settings (Esc > Options > AddOns > BetterTransmog)
-- Built on Blizzard's vertical settings layout so every option shows up in the Options search box.
-- Rows are created lazily by Blizzard (only when viewed).
-- The main page has what is about the whole addon, the options of a feature are on a page of its own below it.

local _, ns = ...

---------------------------------------------------------------------------
-- Text row (credit)
---------------------------------------------------------------------------

BetterTransmogTextRowMixin = {}
function BetterTransmogTextRowMixin:Init(initializer)
    self.Text:SetText(initializer.data and initializer.data.text or "")
end

---------------------------------------------------------------------------
-- "Copy this link" popup (bug reports / feedback)
---------------------------------------------------------------------------

local function GetPopupEditBox(popup)
    return popup.GetEditBox and popup:GetEditBox() or popup.editBox
end

StaticPopupDialogs["BETTERTRANSMOG_COPY_URL"] = {
    text = "Press Ctrl+C to copy this link, then open it in your browser:",
    button1 = CLOSE or "Close",
    hasEditBox = true,
    editBoxWidth = 320,
    OnShow = function(self, data)
        local editBox = GetPopupEditBox(self)
        editBox:SetText(data or "")
        editBox:HighlightText()
        editBox:SetFocus()
    end,
    EditBoxOnTextChanged = function(editBox, data)
        -- Read-only: typing puts the link back.
        if data and editBox:GetText() ~= data then
            editBox:SetText(data)
            editBox:HighlightText()
        end
    end,
    EditBoxOnEnterPressed = function(editBox) editBox:GetParent():Hide() end,
    EditBoxOnEscapePressed = function(editBox) editBox:GetParent():Hide() end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
}

local function ShowIssuesLink()
    StaticPopup_Show("BETTERTRANSMOG_COPY_URL", nil, nil, ns.ISSUES_URL)
end

---------------------------------------------------------------------------
-- Category
---------------------------------------------------------------------------

local category

local function BuildSettings()
    if not (Settings and Settings.RegisterVerticalLayoutCategory and Settings.RegisterProxySetting) then
        return
    end
    local layout
    category, layout = Settings.RegisterVerticalLayoutCategory("BetterTransmog")

    -- page: the category the setting is shown on
    local function Proxy(page, key, varType, label, onSet)
        return Settings.RegisterProxySetting(page, "BetterTransmog_" .. key, varType, label, ns.DEFAULTS[key],
            function() return ns.db[key] end,
            function(value)
                ns.db[key] = value
                if onSet then onSet(value) end
            end)
    end

    local function Button(name, buttonText, onClick, tooltip)
        layout:AddInitializer(ns.CreateSettingsButton(category, name, buttonText, onClick, tooltip))
    end

    -- Main page: General -----------------------------------------------------
    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("General"))

    layout:AddInitializer(Settings.CreateElementInitializer("BetterTransmogTextRowTemplate",
        { text = "More options are on their own pages: expand BetterTransmog in the list on the left "
            .. "(Transmog window, Collections window, Dressing room, Search)." }))

    Button("Outfits window", "Open outfits", function() ns.ShowOutfits() end,
        "A small window to switch between your saved outfits anywhere, no transmogrifier needed. "
        .. "Left-click wears an outfit, drag puts it on your action bars. It closes during combat.\n\n"
        .. "Also: left-click the minimap button or type /btm.")

    Settings.CreateCheckbox(category,
        Proxy(category, "showMinimap", Settings.VarType.Boolean, "Show minimap button", ns.UpdateMinimapButton),
        "Left-click the minimap button for the Outfits window, right-click for these settings, drag to move it. "
        .. "BetterTransmog is also in the addons menu next to the minimap.")

    Settings.CreateCheckbox(category,
        Proxy(category, "rememberPosition", Settings.VarType.Boolean, "Remember window position"),
        "Reopen the transmog window, Collections window and dressing room where you last moved them. When off, they open in "
        .. "Blizzard's spot each time (their size is still remembered).")

    Button("Reset window size and position", "Reset", function() ns.ResetWindow() end,
        "Forget the saved size and position of the transmog window, Collections window and dressing room. Also: /btm reset\n\n"
        .. "The Collections window and the dressing room also have a reset button of their own in the title bar.")

    -- Transmog window page ---------------------------------------------------
    local transmog = Settings.RegisterVerticalLayoutSubcategory(category, "Transmog window")

    Settings.CreateCheckbox(transmog,
        Proxy(transmog, "enhanceWindow", Settings.VarType.Boolean, "Enhance the transmog window",
            function()
                if ns.Window then ns.Window.Refresh() end
                if ns.UpdatePlumberLock then ns.UpdatePlumberLock() end
            end),
        "At a transmogrifier: drag the title bar to move the window, drag the bottom-right corner to resize "
        .. "it, and the appearance grid grows with it (more columns and rows). Size and position are remembered.\n\n"
        .. "Turn off to keep Blizzard's fixed-size window.")

    local widthSetting = Proxy(transmog, "previewWidth", Settings.VarType.Number, "Character preview width",
        function() if ns.Layout then ns.Layout.Refresh() end end)
    local sliderOptions = Settings.CreateSliderOptions(ns.PREVIEW_MIN, ns.PREVIEW_MAX, 10)
    if sliderOptions.SetLabelFormatter and MinimalSliderWithSteppersMixin and MinimalSliderWithSteppersMixin.Label then
        sliderOptions:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right)
    end
    Settings.CreateSlider(transmog, widthSetting, sliderOptions,
        "Width of the character model in the transmog window. Narrower leaves more room for the appearance grid.\n\n"
        .. "You can also drag the right edge of the character preview.")

    Settings.CreateCheckbox(transmog,
        Proxy(transmog, "extendedZoom", Settings.VarType.Boolean, "Extended zoom", ns.RefreshZoom),
        "Zoom the character preview further in and out than Blizzard allows.")

    Settings.CreateCheckbox(transmog,
        Proxy(transmog, "linkButton", Settings.VarType.Boolean, "Link outfit button", ns.UpdateLinkButton),
        "A button on the character preview that puts a link to the outfit you are looking at into chat.")

    local function UpdateMissing() if ns.Missing then ns.Missing.Update() end end
    Settings.CreateCheckbox(transmog,
        Proxy(transmog, "showMissingItems", Settings.VarType.Boolean, "Show missing appearances", UpdateMissing),
        "Items tab: also list the appearances you have not collected, dimmed, after your own. Click one to preview "
        .. "it on your character; it is never added to your outfit.\n\nAlso in the tab's Sources menu.")

    Settings.CreateCheckbox(transmog,
        Proxy(transmog, "showMissingSets", Settings.VarType.Boolean, "Show missing sets", UpdateMissing),
        "Sets tab: also list the sets you have no pieces of yet, dimmed, after your own. Click one to preview "
        .. "it on your character; it is never added to your outfit.\n\nAlso in the tab's Filter menu.")

    Settings.CreateCheckbox(transmog,
        Proxy(transmog, "collectedCounts", Settings.VarType.Boolean, "Show collected counts",
            function() if ns.Missing then ns.Missing.UpdateCounts() end end),
        "Show how much you have collected: \"Head: 42 / 310 collected\" on the Items tab, and \"3/8\" on each "
        .. "card of the Sets and Custom Sets tabs.")

    -- Collections window page ------------------------------------------------
    local collections = Settings.RegisterVerticalLayoutSubcategory(category, "Collections window")

    Settings.CreateCheckbox(collections,
        Proxy(collections, "enhanceCollections", Settings.VarType.Boolean, "Enhance the Collections window", ns.Collections.Refresh),
        "Drag the title bar to move the Collections window. On the Appearances tab, drag the bottom-right corner to "
        .. "resize it: the grid grows with it (more columns and rows). You can also jump to any page, search by color and choose armor types. "
        .. "The other tabs keep Blizzard's size.\n\nTurn off to keep Blizzard's window.")

    if ns.AppearanceList then -- (elsewhere Blizzard's own filter menu can already show them)
        Settings.CreateCheckbox(collections,
            Proxy(collections, "showMissingCollections", Settings.VarType.Boolean, "Show missing in Collections", ns.CollectionsGrid.Refresh),
            "Appearances tab: also list the appearances you have not collected, after your own.\n\n"
            .. "Also in the tab's Filter menu.")
    end

    -- Dressing room page -----------------------------------------------------
    local dressingRoom = Settings.RegisterVerticalLayoutSubcategory(category, "Dressing room")

    Settings.CreateCheckbox(dressingRoom,
        Proxy(dressingRoom, "enhanceDressingRoom", Settings.VarType.Boolean, "Enhance the dressing room", ns.DressingRoom.Refresh),
        "Drag the title bar to move the dressing room, drag the bottom-right corner to resize it. Its normal and its "
        .. "minimized form each remember their own size.\n\nTurn off to keep Blizzard's window.")

    Settings.CreateCheckbox(dressingRoom,
        Proxy(dressingRoom, "copyTransmog", Settings.VarType.Boolean, "Copy transmog buttons", ns.UpdateCopyButton),
        "Adds \"Copy transmog\" to the right-click menu of other players and to the inspect window. It shows their "
        .. "look on your character in the dressing room, where you can save it as a custom set.\n\n"
        .. "/btm copy does the same for your target, also when this is off.")

    -- Search page: works in more than one window -----------------------------
    local search = Settings.RegisterVerticalLayoutSubcategory(category, "Search")

    Settings.CreateCheckbox(search,
        Proxy(search, "colorSearch", Settings.VarType.Boolean, "Color search", ns.UpdateColorSearch),
        "A color button next to the filter of the Items and Sets tabs: show only appearances of a color, or ones "
        .. "that match your outfit. Also adds \"Find similar colors\" to the right-click menu of appearances and sets.\n\n"
        .. "Works in the transmog window and in the Collections window.")

    Settings.CreateCheckbox(search,
        Proxy(search, "iconSearch", Settings.VarType.Boolean, "Icon search"),
        "Adds a search box, quick filters and categories wherever you pick an icon: outfits, macros, equipment sets, "
        .. "bank and guild bank tabs. Hover over an icon to see its name. Used the next time you open one.")

    -- Main page: Updates -----------------------------------------------------
    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("Updates"))

    Settings.CreateCheckbox(category,
        Proxy(category, "showWhatsNew", Settings.VarType.Boolean, "Show what's new after an update"),
        "Open the What's new window once after BetterTransmog is updated.\n\nWhen off, you get a single chat "
        .. "line instead, and /btm changelog opens the window.")

    Button("What's new / changelog", "Open changelog", function() ns.ShowChangelog() end,
        "Show the changes of the latest version and of every earlier version. Also: /btm changelog, "
        .. "or Shift-click the minimap button.")

    -- Feedback ---------------------------------------------------------------
    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("Feedback"))

    Button("Bug report / feedback", "Get link", ShowIssuesLink,
        "Found a bug or have an idea? Opens a box with the link to BetterTransmog's GitHub issues page to copy.")

    -- About ------------------------------------------------------------------
    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("About"))

    layout:AddInitializer(ns.CreateSupportButton(category, "/btm kofi"))

    -- Credit -----------------------------------------------------------------
    layout:AddInitializer(Settings.CreateElementInitializer("BetterTransmogTextRowTemplate",
        { text = "|cffff80c0<3|r " .. ns.CREDIT }))

    Settings.RegisterAddOnCategory(category) -- the pages come with it
end

function ns.OnLoaded()
    local ok, err = pcall(BuildSettings)
    if not ok then ns.Print("Settings panel unavailable: " .. tostring(err)) end
end

function ns.OpenSettings()
    if category and Settings.OpenToCategory then
        Settings.OpenToCategory(category:GetID())
    else
        ns.RunCommand("help")
    end
end
