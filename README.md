# Item Status Display

<p align="center"><img src="modicon.png" width="160" alt="Item Status Display icon"></p>

A client-side mod that shows item statuses directly on item slots, so they can be seen at a glance without clicking or hovering.

Item durability gets a whole new look. Instead of only the default percent, you can choose between a colored percent, a durability bar, and exact durability points. Items that run on time or fuel show their remaining time.

<p align="center"><img src="points.gif" width="400" alt="Durability points preview"></p>

Also shows what the game doesn't, such as thermal item temperature or phase timer, wetness progress via blue frames, food spoilage as time or percent in custom colors, and drying rack timers.

Adds cooldown text on items, effect timers, Wickerbottom's bookcase timers, and more. Styles, colors, sizes and positions are adjustable to your preference, and most parts can be turned off in the mod options.

Not an item stats mod with detailed information, like Insight. $\color{orange}{\text{This mod focuses on revamping and}}$ $\color{orange}{\text{displaying item status and condition}}$ $\color{orange}{\text{right on the item slot.}}$

---

[Jump to Download](#installation)

---

## Features

### Item Durability

<img src="durability.png" width="450" alt="Durability styles: percent, bar and points">

- 3 durability modes: percent like the game's own, durability bar, and exact durability points
- Show or hide durability at 100%, with adjustable text size, position, colors and appearance
- Widget tab: a small tab above equipment slots showing other durability info, based on the active mode
- Lamps and torches show their remaining time, including rain and Wilson's torch skill

### Food Spoilage

<img src="spoilage.png" width="400" alt="Food spoilage in summer and winter">

- 3 display styles: Bar Level, Full Slot and Frame
- Spoilage time shows based on current conditions: season, weather, storage, and backpacks that affect the spoil rate
- Color themes with a smooth gradient or 3 flat colors, plus spoilage text as time or percent
- Small icons show when the spoil rate changes (winter, summer, Fish Box)

### Thermal Items

<img src="thermal_items.png" width="300" alt="Thermal items">

- 3 display styles: text color, frame color and background color, with colors that change by phase
- Thermic tools and Thermal Stone show their temperature or a timer until the next phase

### Item Wetness and Desiccant

- Blue frames fill up as items get wet, rising from the bottom or filling from the corner, showing how close they are to turning Wet
- Desiccant Pouch and Desiccant Sack show how much water they've absorbed, as time or percent, with arrows while they dry

### Container Timers

- Fish Box: time until the fish recover
- Drying Rack, Hermit Crab's rack and Woby's rack: time until items are dry
- Wickerbottom's bookcase: time until the books fully restore their durability

### Cooldowns and Timers

<p align="center"><img src="items_cooldown.gif" width="400" alt="Item cooldown preview"></p>

- Every item with a cooldown or recharge shows countdown numbers
- Adds the game's cooldown background meter to Thulecite Crown, Bone Armor, Winona's Inspectacles and Rose-Colored Glasses
- Effect timers for what items create, showing how long until they disappear: Thulecite's shield, Wanda's Portal, Maxwell's Shadow Prison, Winona's bridge, and the sleep clouds from Napsack and Wormwood
- Adjustable meter colors, text size and position

<p align="center"><img src="thulecite-portal.gif" width="400" alt="Thulecite Crown cooldown and Wanda's Portal timer"></p>

---

## Installation

1. Download [item-status-display.zip](https://github.com/farhans354/Item-Status-Display/releases/latest/download/item-status-display.zip) from the latest release.
2. Extract it, then copy the `item-status-display` folder into your game's `assets/databundles/scripts.zip/scripts/mods` folder.
3. *(On Mobile)* Inside the `mods` folder, open `mods.lua` and add `"item-status-display",` on a new line right below `local bundled_mods = {` (or below any other listed mod names).
4. Open the Mods menu in the game and enable **Item Status Display**.

---

## Details

### Duration Format
- Item durations are shown in in-game days (`1 day = 8 minutes`). Once the remaining time drops below 1 day, it switches to minutes and seconds.
- Items with a duration, whether equipped or stored in the inventory slot, show decimal days when above 1 day (`e.g., 5.7d`), and both minutes and seconds when under 1 day (`e.g., 5m 30s`). With *Duration Format* set to *Simple*, those stored in the inventory show whole days only (`e.g., 5.7d` shows as `5d`) and display minutes only (`e.g., 5m`) to keep slots clean.
- Short-duration items and certain lamps that last slightly over 1 day intentionally stay in minutes and seconds instead of days, making it easier to track their exact remaining time.

### Spoilage display
- **Spoilage Slot Shadow:** the game's own spoilage meter with dark shadow on food slots is hidden. Only the spoilage color background is shown.
- **Ice items in winter** (temperature below 0°C) show strikethrough duration text on a blue background, indicating that the spoil rate is currently affected.
- **Seasons:** the spoil time shown follows the current season. Autumn and spring show no icon and no spoil rate change. In summer and winter, spoilage items show a sun or snowflake icon, meaning the displayed duration includes that season's spoil rate change.
- **Containers and storage:** spoilage items placed in a container or storage with a spoil rate change (e.g., Ice Box, Salt Box, Mushlight) show a duration that changes with the spoil rate currently in place.
- **Spoil Time Basis setting:** all of the spoil rate changes above apply to *All Conditions*. With *Storage Only*, the shown spoil time is adjusted only while the item is inside a container, storage, or a backpack with a spoil rate change. In the inventory it shows only the item's base spoil time, without seasonal changes. *Base Time* always shows the item's base spoil time, never adjusted.
- **Mushroom Hat:** while wearing it, the food duration shown follows its spoil rate change (food spoils 50% faster).
- **Enlightened Crown and Enlightened Shard:** light items placed inside show strikethrough text on a teal background, meaning spoilage is paused while they are inside.
- **Enlightened Shard in a Mushlight:** when an Enlightened Shard is placed in a Mushlight that contains items, it shows strikethrough text on a teal background, meaning spoilage is paused while inside.
- **Mushroom spores:** if an Enlightened Shard containing mushroom spores is placed in a Mushlight, the spoilage text background changes to match the color of the spores inside.
- **Colors:** the *Spoilage Colors* settings choose the theme, text color and opacity. *Color Gradient* On blends colors smoothly as food spoils. Off shows only 3 flat colors that change at 50% and 20%. The Custom theme uses your own colors for 100% fresh, 50% stale and 20% rotten.

### Lamps and torches
- Lamps only burn while equipped, so their countdown pauses in your inventory.
- **Torch and Willow's Lighter** burn faster in the rain, unless you're sheltered or protected. The time shown follows the current rain level, smoothed so the number doesn't jump around. The torch also counts Wilson's torch skill.

### Cooldowns and Timers
- Books inside the bookcase alternate between two text colors: **yellow** for the faster 2x recovery while Wickerbottom is nearby, and **white** for normal recovery when she isn't nearby.
- The displayed parry duration for Wigfrid's Shield is 2.5 seconds instead of 3 seconds. 2.5 seconds is the actual active block duration, while 3 seconds is the cooldown before you can do a parry again.

---

## Limitations

Everything runs on the client side, so some things can't be displayed perfectly because the client can't access server data. The most noticeable cases:

- **Thermal Stone:** the temperature and duration shown come from the mod mimicking how the Thermal Stone reacts to ambient temperature and nearby heat or cold sources. Right after joining a world, the timer text isn't accurate yet and stabilizes after about 1 minute. The phase timer can also run faster or slower than shown, because the ambient temperature changes in ways a client-side mod can't access.
- **Wickerbottom's bookcase:** right after joining a world, books inside the bookcase display a frozen countdown text for the first 30 seconds. After that, the book durability increases and the countdown text appears and runs as usual.
- **Durability Points mode:** the game only sends durability to clients as a whole percent (1% steps). So on servers that don't run this mod, the points are an estimate: the percent times the item's max durability.
  - Items with 100 durability or less are accurate to within about 1 point.
  - Items with more than 100 durability change in steps instead of one point at a time. For example, a 200-durability item drops 2 points per step.
  - Large armor can be off by a few points. For example, armor with 840 durability can be off by about 4 points, either higher or lower than the real value.
  - At 1%, the game never reports less than 1% for an unbroken item, so armor close to breaking shows the middle of its possible range.
  - On a world you host from the game itself, or on a server that runs this mod (see Server Mode), the numbers are exact.
- **Items from other mods:** Additional game items added by other mods won't show exact durability points in Durability Points mode; they will show durability percentage instead. However, the colored percentage and durability bar might still work.
- **Lamps and torches:** the time shown is an estimate built from the game's percent. For long-lasting lamps like the Lantern, the last few seconds can be off by about 2 seconds. In rain, Torch and Lighter times follow the changing rain intensity, so the number can drift by a few seconds.
- **Drying racks:** the drying time is mostly an estimate, because the drying data comes entirely from the server side. The time shown may not always be accurate in some cases.
  - The timer only tracks food that you place on the rack yourself while this mod is running. If a rack already had food on it before, its timer may not be shown or may be inaccurate.
- **Spoilage time (Detailed format):** food may not turn into rot right when the timer reaches 1s. It can take a few more seconds.

---

## Server Mode (optional)

The mod is **client-only by default** and works on any server. Server Mode makes two features exact instead of estimated:

| Feature | Client-only (default) | With Server Mode |
|---|---|---|
| Durability Points mode | Estimated from the game's whole-percent value (see Limitations) | Exact numbers |
| Maxwell's Shadow Prison effect timer | Estimated by the client, can be a few seconds off | Exact timer that follows the real remaining time, including when the target is hit |

1. In `modinfo.lua`, set `all_clients_require_mod = false` to `all_clients_require_mod = true` and set `client_only_mod = true` to `client_only_mod = false`
2. Enable the mod under the **Server Mods** tab in the world settings.

---

## Bug Reports

Bug reports and ideas are welcome: [open an issue](https://github.com/farhans354/Item-Status-Display/issues)

---

## License

Copyright (c) 2026 farhans354. All rights reserved.

You may download and use this mod for personal use and read the source code to learn. Re-uploading or redistributing it (including to Steam Workshop or any other platform), publishing modified versions, or claiming it as your own is not allowed without written permission. See the [LICENSE](LICENSE.txt) file for details.

Tested on Don't Starve Together Mobile (Android). iOS: not tested.

## Credits

Idea, design and testing by farhans354. Inspired by Coloured Percent by Atobá Azul and Insight (Show Me+) by penguin0616.
