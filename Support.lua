-- Support on Ko-fi: a popup with the link. The same file in all of Miauwware's addons.
-- An addon can't open a website, so the player copies the address. It only opens when the player asks for it: with the
-- small link in the What's new window, the button on the settings page, or the command "kofi".

local ADDON, ns = ...

local LINK = "https://ko-fi.com/miauwware"
local POPUP = ADDON:upper() .. "_KOFI"

local function ShowLink(box)
    box:SetText(LINK)
    box:HighlightText()
end

local function Close(box) box:GetParent():Hide() end

StaticPopupDialogs[POPUP] = {
    text = "Thank you for supporting my addons! |cffff80c0<3|r\n\nPress Ctrl+C to copy the link, then open it in your browser:",
    button1 = CLOSE or "Close",
    hasEditBox = true,
    editBoxWidth = 260,
    maxLetters = 255, -- popups are reused: without this, the limit of an earlier one (a name) would cut the link off
    OnShow = function(popup)
        local box = popup.GetEditBox and popup:GetEditBox() or popup.editBox
        ShowLink(box)
        box:SetFocus()
    end,
    EditBoxOnTextChanged = function(box)
        if box:GetText() ~= LINK then ShowLink(box) end -- read-only: typing puts the link back
    end,
    EditBoxOnEnterPressed = Close,
    EditBoxOnEscapePressed = Close,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
}

function ns.ShowSupport()
    StaticPopup_Show(POPUP)
end

-- What the player clicks: Ko-fi's own logo (more.ko-fi.com/brand-assets, only made smaller) and the text.
local TEXT = "Buy me a coffee!"
ns.SUPPORT_LABEL = "|TInterface\\AddOns\\" .. ADDON .. "\\media\\kofi:20:20|t " .. TEXT

-- A row with a button on the settings page. searchWords: more words the Options search finds it by.
-- Never CreateSettingsButtonInitializer(..., true): that writes the search words from our code, and then every search in
-- the Options is tainted: "ADDON_ACTION_FORBIDDEN ... IsUserOAuthed()" as soon as Blizzard's Discord button is found.
-- Blizzard adds the name of a setting to the search words itself, without taint. So the row gets a setting that does
-- nothing, named after those words, only while it is made.
local function Always() return true end
local function Nothing() end

function ns.CreateSettingsButton(category, name, buttonText, onClick, tooltip, searchWords)
    local words = name .. " " .. (searchWords or buttonText)
    local data = { name = name, buttonText = buttonText, buttonClick = onClick, tooltip = tooltip }
    data.setting = Settings.RegisterProxySetting(category, ADDON .. "_Button_" .. name, Settings.VarType.Boolean, words,
        true, Always, Nothing)
    local row = Settings.CreateSettingInitializer("SettingButtonControlTemplate", data)
    data.setting = nil -- else the row shows the search words as its name
    return row
end

-- The Ko-fi button on the settings page. command: like "/abc kofi"
function ns.CreateSupportButton(category, command)
    return ns.CreateSettingsButton(category, "Enjoying " .. ADDON .. "?", ns.SUPPORT_LABEL, function() ns.ShowSupport() end,
        "Shows the link to my Ko-fi page, to open in your browser. Also: " .. command .. ".",
        TEXT .. " Ko-fi") -- (not the label: the search would also find the path of the picture)
end
