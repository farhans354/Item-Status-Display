# Item Status Display

<p align="center"><img src="modicon.png" width="120" alt="Item Status Display icon"></p>

A client-side mod that shows item statuses directly on item slots, so they can be seen at a glance without clicking or hovering.

Item durability gets a whole new look. Instead of only showing the default percent, it offers colored percent, durability bars, and exact durability points.

<p align="center"><img src="points.gif" width="500" alt="Durability points preview"></p>

Shows what the game doesn't, such as Thermal Stone and Thermic Tools temperature or phase timer, item wetness progress, food spoilage as time or percent in custom colors, and drying rack timers.

Also adds cooldown text on items, effect timers, Wickerbottom's bookcase timers, and more. Styles, colors, sizes and positions are adjustable to your preference.

> Not an item stats mod with detailed information, like Insight and Item Info. $\color{orange}{\text{This mod focuses on revamping and}}$ $\color{orange}{\text{displaying item status and condition}}$ $\color{orange}{\text{right on the item slot.}}$

---

[Jump to Download](#installation)

---

## Features

### Item Durability

<p align="center"><img src="durability.png" width="400" alt="Durability styles: percent, bar and points"></p>

- 3 durability modes: durability percent, durability bar, exact durability points
- Color changes as durability drops, 16 custom colors
- Show or hide durability at 100%, adjustable text size and position
- Widget tab: small tab above equipment slots showing other durability info, based on active mode
- Item durations, like lantern and clothing, show remaining time

### Food Spoilage

<p align="center"><img src="spoilage.png" width="400" alt="Food spoilage in summer and winter"></p>

- 3 display styles: Meter, Full Slot and Frame
- Spoilage time follows current conditions: season, weather, storage and backpacks that affect spoil rate
- 6 color themes with smooth gradient or 3 flat colors, plus 18 custom colors
- Small icons show when spoil rate changes (winter, summer, fish box)

### Thermal Items

<p align="center"><img src="thermal_items.png" width="300" alt="Thermal items"></p>

- Thermal Stone and Thermic Tools show timer until next phase or temperature
- 3 display styles: text color, frame color and background color, with colors that change by phase

### Item Wetness and Desiccant

<p align="center"><img src="desiccant.gif" width="400" alt="Item cooldown preview"></p>

- Blue frame fills up as item starts to get wet, showing how close it is to reaching Wet status
- Desiccant Pouch and Desiccant Sack show how much water they've absorbed, as time or percent

### Container Timers

<p align="center"><img src="drying.png" width="400" alt="Item cooldown preview"></p>

- Drying Rack, Hermit Crab's rack and Woby's rack: time until items are dry
- Fish Box (Tin Fishin' Bin): time until fish recover
- Wickerbottom's bookcase: time until books fully restore durability

### Cooldowns and Timers

<p align="center"><img src="items_cooldown.gif" width="400" alt="Item cooldown preview"></p>

- Every item with cooldown or recharge shows countdown numbers
- Adds game's cooldown background meter to Thulecite Crown, Bone Armor, Winona's Inspectacles and Rose-Colored Glasses
- Effect timers for what items create, showing time until they disappear: Thulecite's shield, Wanda's Portal, Maxwell's Shadow Prison, Winona's bridge, and sleep clouds from Napsack and Wormwood
- Adjustable meter colors (blue, white or orange), text size and position

<p align="center"><img src="thulecite-portal.gif" width="400" alt="Thulecite Crown cooldown and Wanda's Portal timer"></p>

---

## Installation

1. Download [item-status-display.zip](https://github.com/farhans354/Item-Status-Display/releases/latest/download/item-status-display.zip) from latest release.
2. Extract it, then copy `item-status-display` folder into game's `assets/databundles/scripts.zip/scripts/mods` folder.
3. *(On Mobile)* Inside `mods` folder, open `mods.lua` and add `"item-status-display",` on new line right below `local bundled_mods = {` (or below any other listed mod names).
4. Open Mods menu in game and enable **Item Status Display**.

---

## Other Details

### Duration Format

- Item durations are shown in in-game days (`1 day = 8 minutes`). Once remaining time drops below 1 day, it switches to minutes and seconds.
- Items with duration, whether equipped or stored in inventory slot, show decimal days above 1 day (e.g., `5.7d`) and minutes and seconds under 1 day (e.g., `5m 30s`). With *Duration Format* set to *Simple*, items stored in inventory show whole days only (e.g., `5.7d` shows as `5d`) and minutes only (e.g., `5m`) to keep slots clean.
- Short-duration items and certain lamps that last slightly over 1 day intentionally stay in minutes and seconds instead of days, making exact remaining time easier to track.

### Spoilage Display

- **Spoilage Slot Shadow:** game's own spoilage meter with dark shadow on food slots is hidden. Only spoilage color background is shown.
- **Ice items in winter** (temperature below 0°C) show strikethrough duration text on blue background, indicating spoil rate is currently affected.
- **Seasons:** spoil time shown follows current season. Autumn and spring show no icon and no spoil rate change. In summer and winter, spoilage items show sun or snowflake icon, meaning displayed duration includes that season's spoil rate change.
- **Containers and storage:** spoilage items in container or storage with spoil rate change (e.g., Ice Box, Salt Box, Mushlight) show duration that changes with spoil rate currently in place.
- **Spoil Time Basis setting:** all spoil rate changes above apply to *All Conditions*. With *Storage Only*, shown spoil time is adjusted only while item is inside container, storage, or backpack with spoil rate change. In inventory it shows only item's base spoil time, without seasonal changes. *Base Time* always shows item's base spoil time, never adjusted.
- **Mushroom Hat:** while wearing it, food duration shown follows its spoil rate change (food spoils 50% faster).
- **Enlightened Crown and Enlightened Shard:** light items placed inside show strikethrough text on teal background, meaning spoilage is paused while they are inside.
- **Enlightened Shard in Mushlight:** when Enlightened Shard is placed in Mushlight that contains items, it shows strikethrough text on teal background, meaning spoilage is paused while inside.
- **Mushroom spores:** if Enlightened Shard containing mushroom spores is placed in Mushlight, spoilage text background changes to match color of spores inside.
- **Colors:** *Spoilage Colors* settings choose theme, text color and opacity. *Color Gradient* On blends colors smoothly as food spoils. Off shows only 3 flat colors that change at 50% and 20%. Custom theme uses your own colors for 100% fresh, 50% stale and 20% rotten.

### Lamps and Torches

- Lamps only burn while equipped, so their countdown pauses in your inventory.
- **Torch and Willow's Lighter** burn faster in rain, unless you're sheltered or protected. Time shown follows current rain level, smoothed so number doesn't jump around. Torch also counts Wilson's torch skill.

### Cooldowns and Timers

- Books inside bookcase alternate between two text colors: **yellow** for faster 2x recovery while Wickerbottom is nearby, and **white** for normal recovery when she isn't nearby.
- Displayed parry duration for Wigfrid's Shield is 2.5 seconds instead of 3 seconds. 2.5 seconds is actual active block duration, while 3 seconds is cooldown before you can parry again.

---

## Limitations

Everything runs client-side, so some things can't be displayed perfectly because client can't access server data. Most noticeable cases:

- **Thermal Stone:** temperature and duration shown come from mod mimicking how Thermal Stone reacts to ambient temperature and nearby heat or cold sources. Right after joining world, timer text isn't accurate yet and stabilizes after about 1 minute. Phase timer can also run faster or slower than shown, because ambient temperature changes in ways client-side mod can't access.
- **Wickerbottom's bookcase:** right after joining world, books inside bookcase display frozen countdown text for first 30 seconds. After that, book durability increases and countdown text appears and runs as usual.
- **Durability Points mode:** game only sends durability to clients as whole percent (1% steps). So on servers that don't run this mod, points are an estimate: percent times item's max durability.
  - Items with 100 durability or less are accurate to within about 1 point.
  - Items with more than 100 durability change in steps instead of one point at a time. For example, 200-durability item drops 2 points per step.
  - Large armor can be off by a few points. For example, armor with 840 durability can be off by about 4 points, higher or lower than real value.
  - At 1%, game never reports less than 1% for unbroken item, so armor close to breaking shows middle of its possible range.
  - On world you host from game itself, or on server that runs this mod (see Server Mode), numbers are exact.
- **Items from other mods:** items added by other mods won't show exact durability points in Durability Points mode; they show durability percent instead. Colored percent and durability bar might still work.
- **Lamps and torches:** time shown is estimate built from game's percent. For long-lasting lamps like Lantern, last few seconds can be off by about 2 seconds. In rain, Torch and Lighter times follow changing rain intensity, so number can drift by a few seconds.
- **Drying racks:** drying time is mostly estimate, because drying data comes entirely from server side. Time shown may not always be accurate in some cases.
  - Timer only tracks food you place on rack yourself while this mod is running. If rack already had food before, its timer may not show or may be inaccurate.
- **Spoilage time (Detailed format):** food may not turn into rot right when timer reaches 1s. It can take a few more seconds.

---

## Server Mode (optional)

Mod is **client-only by default** and works on any server. Server Mode makes two features exact instead of estimated:

| Feature | Client-only (default) | With Server Mode |
|---|---|---|
| Durability Points mode | Estimated from game's whole-percent value (see Limitations) | Exact numbers |
| Maxwell's Shadow Prison effect timer | Estimated by client, can be a few seconds off | Exact timer that follows real remaining time, including when target is hit |

1. In `modinfo.lua`, set `all_clients_require_mod =` $\color{#848d97}{\texttt{false}}$ to `all_clients_require_mod =` $\color{#848d97}{\texttt{true}}$ and set `client_only_mod =` $\color{#848d97}{\texttt{true}}$ to `client_only_mod =` $\color{#848d97}{\texttt{false}}$
2. Enable the mod under the **Server Mods** tab in the world settings.

---

## Bug Reports

Bug reports and ideas are welcome: [open an issue](https://github.com/farhans354/Item-Status-Display/issues)

---

## License

Copyright (c) 2026 farhans354. All rights reserved.

You may download and use this mod for personal use and read the source code to learn. Re-uploading or redistributing it (including to Steam Workshop or any other platform), publishing modified versions, or claiming it as your own is not allowed without written permission. See the [LICENSE](LICENSE.txt) file for details.

Tested on Don't Starve Together Mobile (Android).

## Credits

Idea, design and testing by farhans354. Inspired by Coloured Percent by Atobá Azul and Insight (Show Me+) by penguin0616.
