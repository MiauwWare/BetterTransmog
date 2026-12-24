-- BetterTransmog: ColorData
-- The colors of appearances, and the matching behind the color search (ColorSearch.lua is the UI).
--
-- The data is a load-on-demand addon (BetterTransmog_Colors, made by tools/colors/make_colors.py),
-- loaded on the first use of a color feature. It is one packed string per client, sorted by appearance
-- ID: 14 base-64 characters per appearance, 100 appearances per line. Looked up with a binary search,
-- so nothing is unpacked but the appearances that are looked at (kept until the window closes).
--
-- A "palette" is a flat list { L, u, v, share, L, u, v, share, ... }: up to a few colors, shares adding up to 1.
-- L is OKLab lightness; u, v are OKLab a, b divided by lightness. Game textures are painted with a lot
-- of shadow: a dark and a bright part of the same red cloth differ in L but hardly in u, v.

local _, ns = ...

local ColorData = {}
ns.ColorData = ColorData

local ADDON = "BetterTransmog_Colors"
local RECORD, PER_LINE = 14, 100
local BLACK_POINT = 0.15 -- added to the lightness, so nearly black colors do not look vivid

local data, count        -- the packed string of this client, its number of appearances
local palettes = {}      -- [visualID] = palette, or false when unknown

local floor, sqrt, byte = math.floor, math.sqrt, string.byte

---------------------------------------------------------------------------
-- Loading
---------------------------------------------------------------------------

-- Called by the data files, once per client; the other client's data is dropped right away.
function ns.BT.AddColorData(client, records, packed)
    if client ~= ns.Compat.flavor then return end
    -- One line more or less would shift every record: refuse a damaged file.
    if #packed ~= records * RECORD + math.ceil(records / PER_LINE) then return end
    data, count = packed, records
end

-- Loads the data if needed. Returns true, or false + the reason for the player.
function ColorData.Load()
    if data then return true end
    local load = (C_AddOns and C_AddOns.LoadAddOn) or LoadAddOn
    if load then pcall(load, ADDON) end
    if data then return true end
    return false, "The color data is not available. Is the addon \"BetterTransmog (color data)\" installed and enabled?"
end

-- Forget the unpacked appearances (window closed).
function ColorData.Release()
    wipe(palettes)
end

---------------------------------------------------------------------------
-- Color space
---------------------------------------------------------------------------

local function Linear(c)
    return c <= 0.04045 and c / 12.92 or ((c + 0.055) / 1.055) ^ 2.4
end

-- r, g, b (0-1) -> L, u, v. OKLab by Bjorn Ottosson (public domain).
local function FromRGB(r, g, b)
    r, g, b = Linear(r), Linear(g), Linear(b)
    local l = (0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b) ^ (1 / 3)
    local m = (0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b) ^ (1 / 3)
    local s = (0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b) ^ (1 / 3)
    local L = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
    local scale = 1 / (L + BLACK_POINT)
    return L, (1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s) * scale,
        (0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s) * scale
end
ColorData.FromRGB = FromRGB

local function Gamma(c)
    c = c <= 0.0031308 and c * 12.92 or 1.055 * c ^ (1 / 2.4) - 0.055
    return c < 0 and 0 or c > 1 and 1 or c
end

function ColorData.ToRGB(L, u, v)
    local a, b = u * (L + BLACK_POINT), v * (L + BLACK_POINT)
    local l = (L + 0.3963377774 * a + 0.2158037573 * b) ^ 3
    local m = (L - 0.1055613458 * a - 0.0638541728 * b) ^ 3
    local s = (L - 0.0894841775 * a - 1.2914855480 * b) ^ 3
    return Gamma(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
        Gamma(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
        Gamma(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)
end

-- How different two colors look: 0 = same, 0.05 = close, 0.2 = clearly another color.
local LIGHTNESS_WEIGHT = 0.4
local function Distance(L1, u1, v1, L2, u2, v2)
    local dL, du, dv = (L1 - L2) * LIGHTNESS_WEIGHT, u1 - u2, v1 - v2
    return sqrt(dL * dL + du * du + dv * dv)
end
ColorData.Distance = Distance

---------------------------------------------------------------------------
-- Palettes
---------------------------------------------------------------------------

local DIGIT = {} -- [character code] = value
do
    local digits = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-_"
    for i = 1, #digits do DIGIT[byte(digits, i)] = i - 1 end
end

-- Position of the i-th record (0-based) minus 1.
local function Offset(i)
    return i * RECORD + floor(i / PER_LINE)
end

local function Find(visualID)
    local low, high = 0, count - 1
    while low <= high do
        local mid = floor((low + high) / 2)
        local at = Offset(mid)
        local a, b, c = byte(data, at + 1, at + 3)
        local id = DIGIT[a] * 4096 + DIGIT[b] * 64 + DIGIT[c]
        if id == visualID then return at end
        if id < visualID then low = mid + 1 else high = mid - 1 end
    end
    return nil
end

-- The palette of an appearance, or nil when unknown (new item, no data loaded).
function ColorData.Get(visualID)
    local palette = palettes[visualID]
    if palette ~= nil then return palette or nil end
    if not data or not visualID then return nil end
    local at = Find(visualID)
    if not at then
        palettes[visualID] = false
        return nil
    end
    palette = {}
    local w1, w2 = byte(data, at + 13, at + 14)
    w1, w2 = DIGIT[w1], DIGIT[w2]
    local n = 0
    for i = 0, 2 do
        local share = i == 0 and w1 or i == 1 and w2 or 63 - w1 - w2
        if share > 0 then
            local r, g, b = byte(data, at + 4 + i * 3, at + 6 + i * 3)
            palette[n + 1], palette[n + 2], palette[n + 3] = FromRGB(DIGIT[r] / 63, DIGIT[g] / 63, DIGIT[b] / 63)
            palette[n + 4] = share / 63
            n = n + 4
        end
    end
    palettes[visualID] = palette
    return palette
end

-- One palette out of several (a set's or an outfit's pieces, each counting the same): look-alikes
-- merged, biggest share first, tiny shares dropped. nil when there is nothing to combine.
local MERGE_DISTANCE, MIN_SHARE = 0.06, 0.04
function ColorData.Combine(list, maxColors)
    local colors, total = {}, 0
    for p = 1, #list do
        local palette = list[p]
        for i = 1, #palette, 4 do
            local L, u, v, share = palette[i], palette[i + 1], palette[i + 2], palette[i + 3]
            local best, bestDistance
            for c = 1, #colors do
                local d = Distance(L, u, v, colors[c][1], colors[c][2], colors[c][3])
                if d < MERGE_DISTANCE and (not best or d < bestDistance) then best, bestDistance = colors[c], d end
            end
            if best then
                local sum = best[4] + share
                best[1] = (best[1] * best[4] + L * share) / sum
                best[2] = (best[2] * best[4] + u * share) / sum
                best[3] = (best[3] * best[4] + v * share) / sum
                best[4] = sum
            else
                colors[#colors + 1] = { L, u, v, share }
            end
            total = total + share
        end
    end
    if total == 0 then return nil end
    table.sort(colors, function(a, b) return a[4] > b[4] end)
    local result, kept = {}, 0
    for c = 1, math.min(#colors, maxColors or #colors) do
        local color = colors[c]
        if c == 1 or color[4] >= MIN_SHARE * total then
            for i = 1, 4 do result[#result + 1] = color[i] end
            kept = kept + color[4]
        end
    end
    for i = 4, #result, 4 do result[i] = result[i] / kept end
    return result
end

---------------------------------------------------------------------------
-- Color names (the swatches)
---------------------------------------------------------------------------

-- Shown in this order; share = how much of an appearance must have the color. The common neutrals ask
-- for more: nearly everything has some gray, black or brown in it.
ColorData.SWATCHES = {
    { key = "red",    name = "Red",        r = 0.78, g = 0.12, b = 0.12, share = 0.30 },
    { key = "orange", name = "Orange",     r = 0.93, g = 0.47, b = 0.10, share = 0.25 },
    { key = "gold",   name = "Yellow, gold", r = 0.95, g = 0.78, b = 0.20, share = 0.28 },
    { key = "green",  name = "Green",      r = 0.22, g = 0.62, b = 0.20, share = 0.30 },
    { key = "teal",   name = "Teal",       r = 0.10, g = 0.62, b = 0.60, share = 0.30 },
    { key = "sky",    name = "Light blue", r = 0.45, g = 0.76, b = 0.95, share = 0.25 },
    { key = "blue",   name = "Blue",       r = 0.14, g = 0.30, b = 0.80, share = 0.30 },
    { key = "purple", name = "Purple",     r = 0.50, g = 0.20, b = 0.72, share = 0.30 },
    { key = "pink",   name = "Pink",       r = 0.94, g = 0.45, b = 0.72, share = 0.25 },
    { key = "brown",  name = "Brown",      r = 0.42, g = 0.26, b = 0.13, share = 0.50 },
    { key = "tan",    name = "Tan",        r = 0.80, g = 0.68, b = 0.50, share = 0.40 },
    { key = "white",  name = "White",      r = 0.95, g = 0.95, b = 0.95, share = 0.35 },
    { key = "gray",   name = "Gray, silver", r = 0.55, g = 0.56, b = 0.58, share = 0.50 },
    { key = "black",  name = "Black",      r = 0.09, g = 0.09, b = 0.10, share = 0.50 },
}

-- The swatch a color belongs to. Hues in OKLab degrees: red 29, orange 60, yellow 105, green 142,
-- teal 190, blue 262, purple 305, pink 350.
function ColorData.Name(L, u, v)
    local vivid = sqrt(u * u + v * v)
    if L < 0.17 or (L < 0.29 and vivid < 0.06) then return "black" end
    local hue = math.deg(math.atan2(v, u)) % 360
    if vivid < 0.045 then
        return L > 0.80 and "white" or "gray"
    end
    if vivid < 0.075 and L > 0.85 then return "white" end
    if hue < 12 or hue >= 340 then
        if vivid < 0.06 then return L < 0.62 and "brown" or "gray" end
        return L > 0.45 and "pink" or hue < 12 and vivid > 0.1 and "red" or "purple"
    elseif hue < 45 then
        if vivid > 0.17 then return "red" end
        return L > 0.62 and "tan" or "brown"
    elseif hue < 76 then
        if vivid > 0.155 and L > 0.46 then return "orange" end
        return L > 0.62 and "tan" or "brown"
    elseif hue < 113 then
        if vivid > 0.12 and L > 0.45 then return "gold" end
        if vivid < 0.075 and L < 0.62 then return "gray" end
        return L > 0.62 and "tan" or "brown"
    elseif hue < 168 then
        return vivid < 0.06 and "gray" or "green"
    elseif hue < 222 then
        return vivid < 0.06 and "gray" or "teal"
    elseif hue < 285 then
        if vivid < 0.06 then return "gray" end
        return L > 0.58 and "sky" or "blue"
    end
    if vivid < 0.085 then return L < 0.33 and "black" or "gray" end
    return "purple"
end

---------------------------------------------------------------------------
-- Matching
---------------------------------------------------------------------------

function ColorData.NamedShare(palette, key)
    local share = 0
    for i = 1, #palette, 4 do
        if ColorData.Name(palette[i], palette[i + 1], palette[i + 2]) == key then share = share + palette[i + 3] end
    end
    return share
end

-- How much (0-1) of `palette` has a color of `wanted` within `radius`.
local function Covered(palette, wanted, radius)
    local share = 0
    for i = 1, #palette, 4 do
        for j = 1, #wanted, 4 do
            if Distance(palette[i], palette[i + 1], palette[i + 2], wanted[j], wanted[j + 1], wanted[j + 2]) <= radius then
                share = share + palette[i + 3]
                break
            end
        end
    end
    return share
end
ColorData.Covered = Covered
