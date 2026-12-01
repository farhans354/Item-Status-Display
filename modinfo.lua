--[[
Item Status Display
Copyright (c) 2026 farhans354. All rights reserved.

Re-uploading, mirroring, or redistributing this mod (including
to Steam Workshop or any other platform), publishing modified
versions, or claiming it as your own work is NOT allowed
without written permission. See the LICENSE file for details.
]]
name = "Item Status Display"
description = [[Shows item statuses directly on item slots without clicking or hovering. 󰀅

󰀧 Track durability, lantern and clothing timers, drying racks,
     cooldowns, thermal temperatures, item wetness, food
     spoilage, and more!

󰀒 Every indicator is customizable in style, color, size,
     and position to your preference.

󰀃 Bug reports and ideas are welcome.

󰀏 Inspired by Coloured Percent and Insight.]]
author = "farhans354"
version = "1.0.0"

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
       options[1] = { description = "Auto", data = 0, hover = "Blends the Fresh and Rotten colors." }
    end
    for i = 1, #SPOIL_COLOUR_NAMES do
        options[#options + 1] = { description = i .. ") " .. SPOIL_COLOUR_NAMES[i], data = i }
    end
    local n = 0
    for g = 1, #SPOIL_GROUP_NAMES do
        for r = 1, #SPOIL_ROLE_NAMES do
            n = n + 1
            local opt = options[withauto and (n + 1) or n]
            opt.hover = SPOIL_GROUP_NAMES[g] .. " preset: the " .. SPOIL_ROLE_NAMES[r] .. " color."
        end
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
                       "Cyan", "SkyBlue", "Blue", "Purple", "Magenta", "Pink", "White", "Silver" }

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
            options[#options+1] = { description = "Auto", data = 0, hover = "Picks a bright color between High and Low." }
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
        { description = "Percent", data = 1, hover = "Shows colored percent text." },
        { description = "Bar", data = 2, hover = "Shows colored durability bars." },
        { description = "Points", data = 4, hover = "Shows exact numbers. Timed items show time left." },
    }, 2),
    ChoiceConfig("HideFull", "Display at 100%", "Durability display on items still at 100%.", {
        { description = "Hide", data = 1, hover = "Hides durability at 100%." },
        { description = "Show", data = 0, hover = "Shows durability at 100%." },
    }, 1),
    SizeConfig("TextScale", "Percent Text Size", "Size of the durability percent text.", 5, true),
    ChoiceConfig("ColourMode", "Durability Color", "Colors used for durability. Applies to Percent, Points and Bar modes.", {
        { description = "Classic", data = 1, hover = "Uses green to red." },
        { description = "Custom", data = 2, hover = "Uses the three colors below." },
    }, 1),
    BrightnessConfig("ColourBrightness", "Color Brightness", "Makes the color darker. 100% is the default.", 100),
    ColourConfig("HighColour", "Full 100%", "Color at full durability. Custom color only.", 7),
    MidColourConfig("MidColour", "Half 50%", "Color at half durability. Custom color only."),
    ColourConfig("LowColour", "Low 1%", "Color when almost broken. Custom color only.", 1),
    ChoiceConfig("IconSize", "Icon Size", "Size of the small icons on food slots: summer, winter, Fish Box arrow and Desiccant arrow.", {
        { description = "Small", data = 1 },
        { description = "Medium", data = 2 }, 
        { description = "Large", data = 3 },
    }, 1),
    
    SkipSpace(),

    Header("Bar Mode"),
    ChoiceConfig("BarStyle", "Bar Style", "Shape of the durability bar.", {
        { description = "Rounded", data = 1, hover = "Pill-shaped bar." },
        { description = "Square", data = 2, hover = "Rectangular bar." },
        { description = "Minecraft", data = 3, hover = "Minecraft bar." },
    }, 2),
    ChoiceConfig("BarPosition", "Bar Position", "Where the bar sits on the item slot.", {
        { description = "Bottom", data = 1 },
        { description = "Top", data = 4 },
        { description = "Right Side", data = 2 },
        { description = "Left Side", data = 3 },
    }, 1),
    ChoiceConfig("BarThickness", "Bar Thickness", "How thick the bar is.", {
        { description = "Thin", data = 1 },
        { description = "Normal", data = 2 },
        { description = "Thick", data = 3 },
    }, 2),
    ChoiceConfig("BarDividers", "Bar Lines", "Marks on the bar.", {
        { description = "On", data = 1, hover = "Shows thin marks at 25%, 50% and 75% durability." },
        { description = "Off", data = 0, hover = "Shows no marks." },
    }, 1),
    ChoiceConfig("WidgetLightBar", "Duration Widget", "What the widget shows for lights and duration items. Bar mode only.", {
        { description = "Time", data = 1, hover = "Shows time left." },
        { description = "Percent", data = 2, hover = "Shows durability percent." },
    }, 1),
    ChoiceConfig("WidgetGearBar", "Equipment Widget", "What the widget shows for hand, body and head items. Bar mode only.", {
        { description = "Percent", data = 1, hover = "Shows durability percent." },
        { description = "Points", data = 2, hover = "Shows exact durability numbers." },
    }, 1),

    SkipSpace(),

    Header("Points Mode"),
    ChoiceConfig("PointsPosition", "Points Text Position", "Where the durability points text sits on the item slot.", {
        { description = "Bottom", data = 1 },
        { description = "Top", data = 2 },
    }, 1),
    SizeConfig("PointsScale", "Points Text Size", "Size of the durability text. 5 is the default.", 5),
    ChoiceConfig("PointsTimeFormat", "Duration Format", "How remaining item duration is displayed in the hotbar inventory. Full duration always shows on equipped items", {
        { description = "Simple", data = 1, hover = "Shows short time, rounded down (ex: 23d, 5m)." },
        { description = "Detailed", data = 2, hover = "Shows full time (ex: 23.5d, 5m20s)." },
    }, 1),

    SkipSpace(),

    Header("Equipment Widget"),
    ChoiceConfig("WidgetShow", "Show Widget", "Small tab above equipment slots with the other durability or spoilage format.", {
        { description = "Off", data = 0 },
        { description = "All Equipment", data = 1 },
        { description = "Hand Only", data = 2 },
        { description = "Body & Head Only", data = 3 },
    }, 1),
    ChoiceConfig("WidgetTheme", "Widget Color Theme", "Color of the widget tab.", {
        { description = "Warm Grey", data = 1, hover = "Neutral, blends with the HUD." },
        { description = "Petrol Teal", data = 2, hover = "Cool, matches the blue equipment slots." },
        { description = "Brass", data = 3, hover = "Warm, matches the brown hotbar." },
        { description = "Dusty Plum", data = 4, hover = "Unique purple look." },
    }, 1),
    ChoiceConfig("WidgetColour", "Widget Text Color", "Color of the widget text.", {
        { description = "White", data = 2, hover = "Uses white text." },
        { description = "Match Durability", data = 1, hover = "Uses the durability color." },
    }, 2),
    ChoiceConfig("WidgetSize", "Widget Size", "Height and text size of the widget tab.", {
        { description = "Small", data = 1 },
        { description = "Medium", data = 2 },
        { description = "Large", data = 3 },
    }, 2),
    ChoiceConfig("WidgetOpacity", "Widget Opacity", "How solid the widget tab is.", {
        { description = "Low", data = 1 },
        { description = "Medium", data = 2 },
        { description = "High", data = 3 },
    }, 3),

    SkipSpace(),

    Header("Thermal Items"),
     ChoiceConfig("ThermoItems", "Thermal Items Feature", "Choose which thermal features are active. Off turns both off completely.", {
        { description = "All", data = 1, hover = "Thermal Stone and Thermic Tools features are both on." },
        { description = "Stone Only", data = 2, hover = "Only the Thermal Stone feature is on." },
        { description = "Tools Only", data = 3, hover = "Only the Thermic Tools feature is on." },
        { description = "Off", data = 0, hover = "Turns off both." },
    }, 1),
    ChoiceConfig("ThermoShow", "Thermal Display Style", "Temperature info on thermic tools (Ardent Axe, etc.) and Thermal Stone.", {
        { description = "Text Color", data = 1, hover = "Colors the text by item phases." },
        { description = "Frame", data = 2, hover = "Colors frames on thermal tool slots, white text color." },
        { description = "Background", data = 3, hover = "Colors the item's background slot, white text color." },
    }, 1),
    ChoiceConfig("ThermoToolFormat", "Thermic Tools", "What the thermic tools show.", {
        { description = "Time", data = 1, hover = "Shows time left in every phase." },
        { description = "Temperature", data = 2, hover = "Shows the temperature number." },
    }, 1),
    ChoiceConfig("ThermoStoneFormat", "Thermal Stone", "What Thermal Stones show. Time shows ~ once stones reach world temperature.", {
        { description = "Time", data = 2, hover = "Shows remaining time until neutral." },
        { description = "Temperature", data = 1, hover = "Shows the estimated stone temperature." },
    }, 2),
    ChoiceConfig("ThermoTextSize", "Thermal Text Size", "Size of the text on thermal items.", {
        { description = "Small", data = 1 },
        { description = "Medium", data = 2 },
        { description = "Large", data = 3 },
    }, 2),
    ChoiceConfig("ThermoTextPosition", "Thermal Text Position", "Where the text sits on the slot.", {
        { description = "Bottom", data = 1 },
        { description = "Top", data = 2 },
    }, 1),

    SkipSpace(),

    Header("Spoilage Items"),
        ChoiceConfig("SpoilStyle", "Spoilage Style", "Colors spoilage item slots based on how spoiled they are.", {
        { description = "Off", data = 0, hover = "Turns off all spoilage settings." },
        { description = "Bar Level", data = 2, hover = "Colors bars on item slots that shrink as items spoil." },
        { description = "Full Slot", data = 1, hover = "Colors whole item slots." },
        { description = "Frame", data = 3, hover = "Colors thin frames on item slots." },
    }, 2),
    ChoiceConfig("SpoilText", "Spoilage Text", "Text in the corner of food slots. Select Time to use Time Format and Spoil Time Basis.", {
        { description = "Off", data = 0, hover = "Shows no text." },
        { description = "Percent", data = 1, hover = "Shows freshness percent." },
        { description = "Time", data = 2, hover = "Shows freshness time before spoiling." },
    }, 2),
    ChoiceConfig("SpoilTimeFormat", "Time Format", "How spoil time is written.", {
        { description = "Simple", data = 1, hover = "Rounded: 12d if 10+ days, 9.8d if under 10, 7m if under 1 day." },
        { description = "Detailed", data = 2, hover = "Full time: 23.5d, or 5m20s if under 1 day." },
    }, 2),
    ChoiceConfig("SpoilTimeMode", "Spoil Time Basis", "Which spoil time is shown. All Conditions counts season, weather and storage, including backpacks that affect spoilage.", {
        { description = "All Conditions", data = 1, hover = "Shows spoil time based on all conditions." },
        { description = "Storage Only", data = 3, hover = "Shows items' base spoil time. Only changes in storage." },
        { description = "Base Time", data = 2, hover = "Always shows items' base spoil time. Never changes." },
    }, 1),
    ChoiceConfig("SpoilInfoIcon", "Info Icon", "Shows small icons on food when its spoil rate changes: winter, summer, recovering.", {
        { description = "Off", data = 0, hover = "Shows no icon." },
        { description = "Top Right", data = 1, hover = "Shows the icon in the top right." },
        { description = "Top Left", data = 2, hover = "Shows the icon in the top left." },
    }, 1),
    ChoiceConfig("SpoilTextSize", "Text Size", "Size of the corner text on food slots.", {
        { description = "Small", data = 1 },
        { description = "Medium", data = 2 },
        { description = "Large", data = 3 },
    }, 2),
    Header("Spoilage Colors"),
    ChoiceConfig("SpoilTheme", "Color Theme", "Colors at 100%, 50% and 20% freshness.", {
        { description = "Classic", data = 7, hover = "The game's own green, yellow and red." },
        { description = "Natural", data = 1, hover = "Moss green to brick red." },
        { description = "Vivid", data = 2, hover = "Bright green to red." },
        { description = "Pastel", data = 3, hover = "Lighter tones." },
        { description = "Cool", data = 4, hover = "Teal to magenta." },
        { description = "White", data = 5, hover = "White to grey." },
        { description = "Custom", data = 6, hover = "Uses the custom colors set below." },
    }, 7),
    ChoiceConfig("SpoilFreshColour", "100% Fresh Color", "Color of fully fresh food. Custom theme only.", SpoilColourOptions(false), 1),
    ChoiceConfig("SpoilMidColour", "50% Stale Color", "Color of half-spoiled food. Custom theme only.", SpoilColourOptions(true), 0),
    ChoiceConfig("SpoilRottenColour", "20% Rotten Color", "Color of food about to rot. Custom theme only.", SpoilColourOptions(false), 3),
    ChoiceConfig("SpoilOpacity", "Color Opacity", "How opaque the background color is.", {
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
    ChoiceConfig("SpoilColourGradient", "Color Gradient", "How colors change as food spoils. Applies to every theme, including Custom.", {
        { description = "On", data = 1, hover = "Colors blend smoothly as freshness drops." },
        { description = "Off", data = 0, hover = "Only 3 flat colors, changing at 50% and 20%." },
    }, 1),
    ChoiceConfig("SpoilTextColour", "Text Color", "Text color on food slots.", {
        { description = "White", data = 1, hover = "Uses white text." },
        { description = "Match", data = 2, hover = "Matches with the spoilage colors." },
    }, 2),

    SkipSpace(),

    Header("Desiccant and Wetness"),
    ChoiceConfig("DesiccantDisplay", "Desiccant Info", "Shows how much water Desiccant Pouches and Sacks have absorbed.", {
        { description = "Off", data = 0, hover = "Shows nothing." },
        { description = "With Text", data = 1, hover = "Shows water background and text." },
        { description = "Background Only", data = 2, hover = "Shows water background only." },
    }, 1),
    ChoiceConfig("DesiccantText", "Desiccant Text", "Only when 'Desiccant Info' is With Text.", {
        { description = "Time", data = 2, hover = "Shows time until full, and time left while drying." },
        { description = "Percent", data = 1, hover = "Shows percentage of how full it is." },
    }, 2),
    ChoiceConfig("DesiccantIconPos", "Arrow Icon", "Shows small arrows on Desiccant items while they are drying.", {
        { description = "Off", data = 0, hover = "Shows no arrow." },
        { description = "Top Right", data = 1, hover = "Shows the arrow in the top right." },
        { description = "Top Left", data = 2, hover = "Shows the arrow in the top left." },
    }, 1),
    ChoiceConfig("WetFrame", "Item Wetness", "Shows a blue frame that fills up as an item gains wetness to track how close it is to turning Wet.", {
        { description = "Rising Frame", data = 1, hover = "Fills from the bottom middle up both sides." },
        { description = "Corner Frame", data = 2, hover = "Fills clockwise from the top-left corner." },
        { description = "Off", data = 0, hover = "Nothing is shown." },
    }, 1),

    SkipSpace(),

    Header("Cooldown and Timer"),
    ChoiceConfig("CooldownText", "Cooldown Timer", "Cooldown countdown on items like Wanda's Watches, Bone Armor and Thulecite Crown.", {
        { description = "On", data = 1 },
        { description = "Off", data = 0 },
    }, 1),
    ChoiceConfig("CooldownStyle", "Cooldown Color", "Color of the cooldown meter.", {
        { description = "Blue", data = 2, hover = "Blue sweep, like the original game." },
        { description = "White", data = 1, hover = "White sweep." },
        { description = "Amber", data = 3, hover = "Orange sweep." },
    }, 2),
    ChoiceConfig("CooldownTextSize", "Cooldown Text Size", "Size of cooldown numbers. Also scales long timers under the icon and above the hotbar.", {
        { description = "Small", data = 1 },
        { description = "Medium", data = 2 },
        { description = "Large", data = 3 },
    }, 2),
    ChoiceConfig("CooldownTextPos", "Cooldown Text Position", "Where the cooldown number is drawn on the item icon.", {
        { description = "Below Icon", data = 2 },
        { description = "Center of Icon", data = 1 },
        { description = "Top of Icon", data = 3 },
    }, 2),
    ChoiceConfig("CooldownWorldSize", "Object Timer Size", "Size of timers under the player for the Thulecite shield, and for objects like Shadow Prison, sleep clouds and Wanda's portal.", {
        { description = "Small", data = 1 },
        { description = "Medium", data = 2 },
        { description = "Large", data = 3 },
    }, 2),
    ChoiceConfig("BookstationTimer", "Bookcase Timer", "Shows countdowns on Wickerbottom's books inside a bookcase until fully restored.", {
        { description = "Off", data = 0, hover = "Shows no timer." },
        { description = "Min:Sec", data = 1, hover = "Shows minutes:seconds (m:ss)." },
        { description = "Days", data = 2, hover = "Shows days over one game day (8 minutes), otherwise m and s." },
    }, 1),
     ChoiceConfig("DryingTimer", "Drying Timer", "Drying countdown on every drying rack (Drying Rack, Hermit Crab's rack, Woby's rack). Pick its color, or Off for normal spoilage text.", {
        { description = "Off", data = 0, hover = "No drying countdown. Rack items show normal spoilage text." },
        { description = "White", data = 1, hover = "White text." },
        { description = "Orange", data = 2, hover = "Orange text." },
        { description = "Yellow", data = 3, hover = "Yellow text." },
        { description = "Violet", data = 4, hover = "Violet text." },
    }, 3),
    ChoiceConfig("DryingTimerPause", "Drying Timer: Rain Pause", "Text color while rain pauses the drying (the countdown stops).", {
        { description = "Light Blue", data = 1, hover = "Light blue text while paused." },
        { description = "Aqua", data = 2, hover = "Aqua text while paused." },
        { description = "Grey", data = 3, hover = "Grey text while paused." },
    }, 1),
    ChoiceConfig("DebugLog", "Debug Log", "Ignore this if the mod works fine. Writes detailed mod logs to client_log.txt.", {
        { description = "Off", data = 0, hover = "Keep Off for normal play." },
        { description = "General", data = 1, hover = "General logs and thermal tools logs." },
        { description = "Thermal Stone", data = 2, hover = "General + Thermal Stone details. Writes a lot." },
        { description = "Drying Rack", data = 3, hover = "General + Drying Rack details. Writes a lot." },
    }, 0),
    
}