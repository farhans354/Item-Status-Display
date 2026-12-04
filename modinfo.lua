--[[
Item Status Display
Copyright (c) 2026 farhans354. All rights reserved.

Re-uploading, mirroring, or redistributing this mod (including
to Steam Workshop or any other platform), publishing modified
versions, or claiming it as your own work is NOT allowed
without written permission. See the LICENSE file for details.
]]
name = "Item Status Display"
description = [[Shows item statuses directly on item slots, so they can be seen at a glance without clicking or hovering.

󰀅 Tracks item durability, durations, temperatures, cooldowns
     and wetness levels, along with drying rack timers, food
     spoilage, and more!
󰀜 Indicator style, color, size, and position are all adjustable.

󰀏 Bug reports and ideas are welcome.
     github.com/farhans354/Item-Status-Display/issues

Inspired by Coloured Percent and Insight.]]
author = "farhans354"
version = "1.0.1"

api_version = 10
dst_compatible = true
dont_starve_compatible = false
reign_of_giants_compatible = false
hamlet_compatible = false
forge_compatible = false

icon_atlas = "modicon.xml"
icon = "modicon.tex"
server_filter_tags = {}
priority = -10

----------------------------------------
--[[ Default: client-only (work on any server; durability points = best estimate from 1% increments).
Server side: server-sync (exact points numbers on durability points and others, for self hosted servers)
To change to the server side:
1) change the two lines below to  all_clients_require_mod = true  and  client_only_mod = false,
2) then enable this mod under the Server Mods tab in the world settings.]]
all_clients_require_mod = false
client_only_mod = true
----------------------------------------

-- local functions to makes things prettier
-- (modinfo hanya menyediakan fungsi yang sangat terbatas: jangan pakai tostring, math, string.format, dsb.)

local function Header(title)
    return { name = "", label = title, hover = "", options = { {description = "", data = false}, }, default = false, }
end

local function SkipSpace()
    return { name = "", label = "", hover = "", options = { {description = "", data = false}, }, default = false, }
end

-- Pilihan bebas (mis. mode, ya/tidak).
local function ChoiceConfig(name, label, hover, options, default)
    return { name = name, label = label, hover = hover, options = options, default = default }
end
-- Daftar warna Custom spoilage. Urutan HARUS sama dengan SPOIL_BASE di modmain.lua.
local SPOIL_COLOUR_NAMES = {
    "Natural Moss", "Natural Turmeric", "Natural Brick",
    "Vivid Green", "Vivid Gold", "Vivid Red",
    "Pastel Green", "Pastel Sand", "Pastel Rose",
    "Cool Teal", "Cool Indigo", "Cool Magenta",
    "White", "Light Grey", "Charcoal",
    "Classic Green", "Classic Amber", "Classic Red",
}
-- Keterangan tiap warna: 18 warna = 6 preset x 3 (Fresh, Stale, Rotten), urutan sama dengan daftar di atas.
local SPOIL_GROUP_NAMES = { "Natural", "Vivid", "Pastel", "Cool", "White", "Classic" }
local SPOIL_ROLE_NAMES = { "Fresh", "Stale", "Rotten" }
local function SpoilColourOptions(withauto)
    local options = {}
    if withauto then
       options[1] = { description = "Auto", data = 0, hover = "Blends Fresh and Rotten colors." }
    end
    for i = 1, #SPOIL_COLOUR_NAMES do
        options[#options + 1] = { description = i .. ") " .. SPOIL_COLOUR_NAMES[i], data = i }
    end
    return options
end
-- Ukuran teks: skala level 1-8 (bukan persen). Pemetaan ke ukuran ada di modmain.lua:
-- 1 = 60%, 2 = 70%, 3 = 80%, 4 = 90%, 5 = 100% (default game), 6 = 110%, 7 = 120%, 8 = 130%
local function SizeConfig(name, label, hover, default, showdefault)
    local options = {}

    for i = 1, 8 do
        options[#options+1] = { description = (showdefault and i == 5) and "5 (Default)" or (""..i), data = i }
    end

    return { name = name, label = label, hover = hover, options = options, default = default }
end

-- 16 warna cerah untuk mode Custom. Urutan HARUS sama dengan COLOUR_PRESETS di modmain.lua.
local COLOUR_NAMES = { "Red", "Vermilion", "Orange", "Amber", "Yellow", "Lime", "Green", "Mint",
                       "Cyan", "Lightblue", "Blue", "Purple", "Magenta", "Pink", "White", "Silver" }

local function ColourConfig(name, label, hover, default)
    local options = {}

    for i = 1, #COLOUR_NAMES do
        options[#options+1] = { description = "(" .. i .. ") " .. COLOUR_NAMES[i], data = i }
    end

    return { name = name, label = label, hover = hover, options = options, default = default }
end

-- Warna tengah: sama seperti ColourConfig, ditambah "Auto" (data 0) yang diletakkan di tengah daftar
-- supaya jarak ke warna paling ujung (1 dan 16) paling dekat dari posisi awal.
local function MidColourConfig(name, label, hover)
    local options = {}
    local half = #COLOUR_NAMES / 2

    for i = 1, #COLOUR_NAMES do
        if i == half + 1 then
            options[#options+1] = { description = "Auto", data = 0, hover = "Automatically picks a color between Full and Low." }
        end
        options[#options+1] = { description = "(" .. i .. ") " .. COLOUR_NAMES[i], data = i }
    end

    return { name = name, label = label, hover = hover, options = options, default = 0 }
end
-- Kecerahan warna: 100% = warna asli (paling cerah), makin kecil makin gelap. Hanya menggelapkan,
-- hue warna tidak berubah. data = angka persen (dibaca modmain.lua).
local function BrightnessConfig(name, label, hover, default)
    local options = {}

    for i = 10, 3, -1 do
        local pct = i * 10
        options[#options+1] = { description = pct .. "%", data = pct }
    end

    return { name = name, label = label, hover = hover, options = options, default = default }
end
------------------------------
configuration_options = {
    Header("Display"),
    ChoiceConfig("DisplayMode", "Durability Mode", "How durability shows on item slots.", {
        { description = "Percent", data = 1, hover = "Durability percent." },
        { description = "Bar", data = 2, hover = "Durability bars." },
        { description = "Points", data = 4, hover = "Exact numbers and item durations." },
    }, 2),
    ChoiceConfig("HideFull", "Show at 100%", "Durability text on items at 100%.", {
        { description = "Hide", data = 1, hover = "Hides durability at 100%." },
        { description = "Show", data = 0, hover = "Shows durability at 100%." },
    }, 1),
    SizeConfig("TextScale", "Percent Text Size", "", 5, true),
    ChoiceConfig("ColourMode", "Durability Color", "Colors used for all durability modes.", {
        { description = "Classic", data = 1, hover = "Uses green to red." },
        { description = "Custom", data = 2, hover = "Uses three colors below." },
    }, 1),
    BrightnessConfig("ColourBrightness", "Color Brightness", "Makes color darker. 100% is default.", 100),
    ColourConfig("HighColour", "Full 100%", "Color at full durability. Custom color only.", 7),
    MidColourConfig("MidColour", "Half 50%", "Color at half durability. Custom color only."),
    ColourConfig("LowColour", "Low 1%", "Color when almost broken. Custom color only.", 1),
    ChoiceConfig("IconSize", "Icon Size", "Size of small icons on food slots: summer, winter, Fish Box arrow and Desiccant arrow.", {
        { description = "Small", data = 1 },
        { description = "Medium", data = 2 }, 
        { description = "Large", data = 3 },
    }, 1),
    
    SkipSpace(),

    Header("Bar Mode"),
    ChoiceConfig("BarStyle", "Bar Style", "Shape of durability bar.", {
        { description = "Rounded", data = 1 },
        { description = "Square", data = 2 },
        { description = "Minecraft", data = 3 },
    }, 2),
    ChoiceConfig("BarPosition", "Bar Position", "Bar position on item slot.", {
        { description = "Bottom", data = 1 },
        { description = "Top", data = 4 },
        { description = "Right Side", data = 2 },
        { description = "Left Side", data = 3 },
    }, 1),
    ChoiceConfig("BarThickness", "Bar Thickness", "", {
        { description = "Thin", data = 1 },
        { description = "Normal", data = 2 },
        { description = "Thick", data = 3 },
    }, 2),
    ChoiceConfig("BarDividers", "Bar Lines", "", {
        { description = "On", data = 1, hover = "Shows thin marks at 25%, 50% and 75% durability." },
        { description = "Off", data = 0 },
    }, 1),
    ChoiceConfig("WidgetLightBar", "Duration Widget", "Widget text for 'Duration' items. Bar mode only.", {
        { description = "Time", data = 1 },
        { description = "Percent", data = 2 },
    }, 1),
    ChoiceConfig("WidgetGearBar", "Equipment Widget", "Widget text for 'Durability' items. Bar mode only.", {
        { description = "Percent", data = 1 },
        { description = "Points", data = 2 },
    }, 1),

    SkipSpace(),

    Header("Points Mode"),
    ChoiceConfig("PointsPosition", "Points Text Position", "", {
        { description = "Bottom", data = 1 },
        { description = "Top", data = 2 },
    }, 1),
    SizeConfig("PointsScale", "Points Text Size", "Size of durability text. 5 is default.", 5),
    ChoiceConfig("PointsTimeFormat", "Duration Format", "How remaining item duration is displayed when stored in inventory. When an item is equipped, its full duration always shows.", {
        { description = "Simple", data = 1, hover = "Rounded-down time (e.g., 10d, 5m)." },
        { description = "Detailed", data = 2, hover = "Exact time with decimals and seconds (e.g., 10.5d, 5m20s)." },
    }, 1),

    SkipSpace(),

    Header("Widget Tab"),
    ChoiceConfig("WidgetShow", "Show Widget", "Small tab above equipment slots showing other durability info, based on the active mode.", {
        { description = "Off", data = 0 },
        { description = "All Equipment", data = 1 },
        { description = "Hand Only", data = 2 },
        { description = "Body & Head Only", data = 3 },
    }, 1),
    ChoiceConfig("WidgetTheme", "Tab Color", "", {
        { description = "Teal", data = 2, },
        { description = "Grey", data = 1, },
        { description = "Brown", data = 3, },
        { description = "Purple", data = 4 },
    }, 2),
    ChoiceConfig("WidgetColour", "Widget Text Color", "", {
        { description = "White", data = 2, hover = "Uses white text." },
        { description = "Match Durability", data = 1, hover = "Uses durability color." },
    }, 2),
    ChoiceConfig("WidgetSize", "Widget Size", "Height and text size of widget tab.", {
        { description = "Small", data = 1 },
        { description = "Medium", data = 2 },
        { description = "Large", data = 3 },
    }, 2),
    ChoiceConfig("WidgetOpacity", "Widget Opacity", "", {
        { description = "60%", data = 1 },
        { description = "80%", data = 2 },
        { description = "100%", data = 3 },
    }, 3),

    SkipSpace(),

    Header("Thermal Items"),
     ChoiceConfig("ThermoItems", "Thermal Info Feature", "Choose which thermal info features are active: Thermic Tools (Ardent Axe, etc.) and Thermal Stone.", {
        { description = "All", data = 1 },
        { description = "Stone Only", data = 2, hover = "Thermal Stone." },
        { description = "Tools Only", data = 3, hover = "Thermic Tools." },
        { description = "Off", data = 0 },
    }, 1),
    ChoiceConfig("ThermoShow", "Thermal Style", "How thermal items show their temperature phase.", {
        { description = "Text Color", data = 1 },
        { description = "Frame Color", data = 2 },
        { description = "Background Color", data = 3 },
    }, 1),
    ChoiceConfig("ThermoToolFormat", "Thermic Tools", "What info thermic tools show.", {
        { description = "Time", data = 1, hover = "Time left in every phase." },
        { description = "Temperature", data = 2, hover = "Temperature value." },
    }, 1),
    ChoiceConfig("ThermoStoneFormat", "Thermal Stone", "What info Thermal Stones show. Timer text shows '~' once stones reach world temperature.", {
        { description = "Time", data = 2, hover = "Remaining time until neutral phase." },
        { description = "Temperature", data = 1, hover = "Estimated stone temperature." },
    }, 2),
    ChoiceConfig("ThermoTextSize", "Thermal Text Size", "", {
        { description = "Small", data = 1 },
        { description = "Medium", data = 2 },
        { description = "Large", data = 3 },
    }, 2),
    ChoiceConfig("ThermoTextPosition", "Thermal Text Position", "", {
        { description = "Bottom", data = 1 },
        { description = "Top", data = 2 },
    }, 1),

    SkipSpace(),

    Header("Spoilage Items"),
        ChoiceConfig("SpoilStyle", "Spoilage Style Display", "", {
        { description = "Off", data = 0, hover = "Turns off all spoilage settings." },
        { description = "Meter", data = 2, hover = "Colored background meter that drains as food spoils." },
        { description = "Full Slot", data = 1, hover = "Colors whole item slots." },
        { description = "Frame", data = 3, hover = "Colors frames on item slots." },
    }, 2),
    ChoiceConfig("SpoilText", "Spoil Text", "", {
        { description = "Off", data = 0 },
        { description = "Percent", data = 1, hover = "Shows freshness percentage." },
        { description = "Time", data = 2, hover = "Shows freshness time." },
    }, 2),
    ChoiceConfig("SpoilTimeFormat", "Time Format", "How spoil time is written.", {
        { description = "Simple", data = 1, hover = "Rounded: 12d (10d+), 9.8d (<10d), 7m (<1d)." },
        { description = "Detailed", data = 2, hover = "Exact time with decimals and seconds: 12.5d and 5m20s under 1 day." },
    }, 2),
    ChoiceConfig("SpoilTimeMode", "Spoil Time Basis", "How the shown spoil time is adjusted. All Conditions counts season, weather and storage, including backpacks that affect spoilage.", {
        { description = "All Conditions", data = 1 },
        { description = "Storage Only", data = 3, hover = "Shows spoil time adjusted only while in storage or backpacks." },
        { description = "Base Time", data = 2, hover = "Shows only items' base spoil time." },
    }, 1),
    ChoiceConfig("SpoilInfoIcon", "Spoil Icon", "Shows icons on food when its spoil rate changes (winter, summer, Fish Box).", {
        { description = "Off", data = 0 },
        { description = "Top Right", data = 1 },
        { description = "Top Left", data = 2 },
    }, 1),
    ChoiceConfig("SpoilTextSize", "Spoil Text Size", "", {
        { description = "Small", data = 1 },
        { description = "Medium", data = 2 },
        { description = "Large", data = 3 },
    }, 2),
    
    SkipSpace(),
    
    Header("Spoilage Colors"),
    ChoiceConfig("SpoilTheme", "Color Theme", "Colors at 100%, 50% and 20% freshness.", {
        { description = "Classic", data = 7, hover = "Base game green, yellow and red." },
        { description = "Natural", data = 1, hover = "Moss green to brick red." },
        { description = "Vivid", data = 2, hover = "Bright green to red." },
        { description = "Pastel", data = 3, hover = "Lighter tones." },
        { description = "Cool", data = 4, hover = "Teal to magenta." },
        { description = "White", data = 5, hover = "White to grey." },
        { description = "Custom", data = 6, hover = "Uses custom colors set below." },
    }, 7),
    ChoiceConfig("SpoilFreshColour", "100% Fresh Color", "Color of fully fresh food. Custom theme only.", SpoilColourOptions(false), 1),
    ChoiceConfig("SpoilMidColour", "50% Stale Color", "Color of half-spoiled food. Custom theme only.", SpoilColourOptions(true), 0),
    ChoiceConfig("SpoilRottenColour", "20% Rotten Color", "Color of food about to rot. Custom theme only.", SpoilColourOptions(false), 3),
    ChoiceConfig("SpoilOpacity", "Color Opacity", "", {
        { description = "20%", data = 20 },
        { description = "30%", data = 30 },
        { description = "40%", data = 40 },
        { description = "50%", data = 50 },
        { description = "60%", data = 60 },
        { description = "70%", data = 70 },
        { description = "80%", data = 80 },
        { description = "90%", data = 90 },
        { description = "100%", data = 100 },
    }, 70),
    ChoiceConfig("SpoilColourGradient", "Color Gradient", "Blends colors smoothly as freshness drops.", {
        { description = "On", data = 1 },
        { description = "Off", data = 0, hover = "Only 3 flat colors, at 100%, 50% and 20%." },
    }, 1),
    ChoiceConfig("SpoilTextColour", "Spoil Text Color", "", {
        { description = "White", data = 1 },
        { description = "Match Spoilage", data = 2 },
    }, 2),

    SkipSpace(),

    Header("Desiccant and Wetness"),
    ChoiceConfig("DesiccantDisplay", "Desiccant Info", "Shows how much water Desiccant Pouches and Sacks have absorbed.", {
        { description = "Off", data = 0 },
        { description = "With Text", data = 1, hover = "Water background and text." },
        { description = "Background Only", data = 2 },
    }, 1),
    ChoiceConfig("DesiccantText", "Desiccant Text", "Only when 'Desiccant Info' is With Text.", {
        { description = "Time", data = 2, hover = "Time until full, and time left while drying." },
        { description = "Percent", data = 1, hover = "Fill percentage." },
    }, 2),
    ChoiceConfig("DesiccantIconPos", "Arrow Icon", "Arrows on Desiccant items while they are drying.", {
        { description = "Off", data = 0 },
        { description = "Top Right", data = 1 },
        { description = "Top Left", data = 2 },
    }, 1),
    ChoiceConfig("WetFrame", "Item Wetness", "Blue frame that fills up as an item starts to get wet.", {
        { description = "Rising Frame", data = 1, hover = "Fills from bottom center." },
        { description = "Corner Frame", data = 2, hover = "Fills from top-left corner." },
        { description = "Off", data = 0 },
    }, 1),

    SkipSpace(),

    Header("Cooldown and Timer"),
    ChoiceConfig("CooldownText", "Cooldown Timer", "Countdown text on cooldown items like Wanda's Watches, Bone Armor and Thulecite Crown.", {
        { description = "On", data = 1 },
        { description = "Off", data = 0 },
    }, 1),
    ChoiceConfig("CooldownStyle", "Meter Color", "", {
        { description = "Blue", data = 2, hover = "Original game color." },
        { description = "White", data = 1 },
        { description = "Orange", data = 3, },
    }, 2),
    ChoiceConfig("CooldownTextSize", "Cooldown Text Size", "", {
        { description = "Small", data = 1 },
        { description = "Medium", data = 2 },
        { description = "Large", data = 3 },
    }, 2),
    ChoiceConfig("CooldownTextPos", "Cooldown Text Position", "", {
        { description = "Below", data = 2 },
        { description = "Center", data = 1 },
        { description = "Top", data = 3 },
    }, 2),
    ChoiceConfig("CooldownWorldSize", "Effect Size", "Countdown text for active effects like Thulecite shields, Shadow Prisons, sleep clouds, and portals.", {
        { description = "Small", data = 1 },
        { description = "Medium", data = 2 },
        { description = "Large", data = 3 },
    }, 2),
    ChoiceConfig("BookstationTimer", "Bookcase Timer", "Countdowns on Wickerbottom's books inside a bookcase until fully restored.", {
        { description = "Off", data = 0 },
        { description = "Min:Sec", data = 1 },
        { description = "Days", data = 2, hover = "Shows days when over one game day (8 min)." },
    }, 1),
     ChoiceConfig("DryingTimer", "Drying Timer", "Sets text color for timers on drying racks.", {
        { description = "Off", data = 0 },
        { description = "White", data = 1 },
        { description = "Orange", data = 2 },
        { description = "Yellow", data = 3 },
        { description = "Violet", data = 4 },
    }, 3),
    ChoiceConfig("DryingTimerPause", "Rain Pause", "Text color while drying is paused by rain.", {
        { description = "Light Blue", data = 1 },
        { description = "Aqua", data = 2 },
        { description = "Grey", data = 3 },
    }, 1),
    ChoiceConfig("DebugLog", "Debug Log", "Ignore this if the mod works fine. Writes detailed mod logs to client_log.txt.", {
        { description = "Off", data = 0 },
        { description = "General", data = 1, hover = "General logs and thermic tools logs." },
        { description = "Thermal Stone", data = 2, hover = "General and Thermal Stone details." },
        { description = "Drying Rack", data = 3, hover = "General and Drying Rack details." },
    }, 0),
    
}