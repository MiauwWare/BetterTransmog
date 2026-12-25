-- BetterTransmog: Grid
-- Lets features change what Blizzard's appearance grids (Items and Sets tabs) list, without replacing
-- them: a feature can hide elements (filter) and/or add elements after Blizzard's own (source).
-- Several features can be active at once. With none active Blizzard's grid is left alone.
--
--   ns.Grid.Register("key", {
--       filter = function(element, kind, tab) return keep end,       -- optional
--       extra  = function(kind, tab, elements) return { element, ... } end, -- optional; elements = Blizzard's
--   })
--   ns.Grid.SetActive("key", true)   -- re-lays out the visible grids
--   ns.Grid.Refresh()                -- an active feature's outcome changed (e.g. another color)
--
--   ns.Grid.Watch(kind, tab)         -- also run the features on another addon's tab; use a kind of its own
--
-- kind is "items" or "sets"; tab is Blizzard's ItemsFrame / SetsFrame. An element is what Blizzard
-- puts in the grid: items { templateKey, appearanceInfo, collectionFrame }, sets { templateKey, set,
-- sourceData, collectionFrame }. Never change Blizzard's elements; make new tables. Filters also
-- run on the extra elements of other features. An extra element may carry element.real: what filters get
-- to see instead, when the element itself must hold something else for Blizzard's own code.
--
-- TAINT: post-hooks only, and no fields written on Blizzard frames. The one Blizzard method called is
-- the grid's own SetDataProvider (plus SetCurrentPage to keep the page), only while a feature is active.

local _, ns = ...

local Grid = {}
ns.Grid = Grid

local features = {}  -- [key] = { filter, extra, active }
local order = {}     -- keys in registration order, so the outcome never depends on pairs()
local grids = {}     -- { kind, tab, pc, base, ours, page }
local applying = false

local function AnyActive()
    for i = 1, #order do
        if features[order[i]].active then return true end
    end
    return false
end

local function BaseElements(provider)
    local list = {}
    for _, group in provider:Enumerate() do
        for _, element in ipairs(group.elements or {}) do list[#list + 1] = element end
    end
    return list
end

local function Keep(element, grid)
    element = element.real or element
    for i = 1, #order do
        local f = features[order[i]]
        if f.active and f.filter and not f.filter(element, grid.kind, grid.tab) then return false end
    end
    return true
end

local function Build(grid)
    local base = BaseElements(grid.base)
    local result = {}
    for i = 1, #base do
        if Keep(base[i], grid) then result[#result + 1] = base[i] end
    end
    for i = 1, #order do
        local f = features[order[i]]
        local extra = f.active and f.extra and f.extra(grid.kind, grid.tab, base)
        for j = 1, extra and #extra or 0 do
            if Keep(extra[j], grid) then result[#result + 1] = extra[j] end
        end
    end
    return CreateDataProvider({ { elements = result } })
end

local function Show(grid, provider, page)
    applying = true
    -- Never leave `applying` stuck: an error in a feature must not disable the grid until a reload.
    local ok, err = pcall(function()
        grid.pc:SetDataProvider(provider, page ~= nil)
        if page and grid.pc.PagingControls then grid.pc.PagingControls:SetCurrentPage(page) end
    end)
    applying = false
    if not ok then geterrorhandler()(err) end
end

-- page: the page to stay on (nil: back to the first page).
local function Apply(grid, page)
    if not grid.base then return end
    if AnyActive() then
        local ok, provider = pcall(Build, grid)
        if not ok then
            geterrorhandler()(provider)
            provider = grid.base
        end
        grid.ours = provider
        Show(grid, provider, page)
        grid.page = grid.pc.PagingControls and grid.pc.PagingControls:GetCurrentPage()
    elseif grid.ours then
        grid.ours = nil
        Show(grid, grid.base, page)
    end
end

local function Watch(kind, tab)
    local pc = tab and tab.PagedContent
    if not (pc and pc.SetDataProvider) then return end
    local grid = { kind = kind, tab = tab, pc = pc }
    grids[#grids + 1] = grid
    hooksecurefunc(pc, "SetDataProvider", function(_, provider, retainCurrentPage)
        if applying then return end
        grid.base = provider
        -- Blizzard's shorter list may just have pushed us back a few pages: return to ours.
        Apply(grid, retainCurrentPage and (grid.ours and grid.page or pc.PagingControls:GetCurrentPage()) or nil)
    end)
    if pc.OnPageChanged then
        hooksecurefunc(pc, "OnPageChanged", function()
            if grid.ours and pc.dataProvider == grid.ours then grid.page = pc.PagingControls:GetCurrentPage() end
        end)
    end
end

Grid.Watch = Watch

function Grid.Register(key, feature)
    if not features[key] then order[#order + 1] = key end
    features[key] = feature
end

function Grid.IsActive(key)
    return features[key] ~= nil and features[key].active == true
end

function Grid.Refresh()
    for i = 1, #grids do Apply(grids[i], nil) end
end

function Grid.SetActive(key, active)
    local feature = features[key]
    active = active and true or false
    if not feature or (feature.active or false) == active then return end
    feature.active = active
    Grid.Refresh()
end

ns.OnTransmogLoaded(function(frame)
    local tc = frame.WardrobeCollection and frame.WardrobeCollection.TabContent
    if not tc then return end
    Watch("items", tc.ItemsFrame)
    Watch("sets", tc.SetsFrame)
end)
