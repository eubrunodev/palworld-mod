<div align="center">

<h1>Encosted Menu</h1>

<p><b>An in-game menu for Palworld with an autopilot that takes you to the merchants who buy and sell Pals.</b><br>
On foot or on a flying mount, with a card on screen showing who you are heading to.<br>
Plus a matchup card that tells you which of your Pals to send out against the one in front of you.</p>

<p>
  <img alt="Palworld 1.0" src="https://img.shields.io/badge/Palworld-1.0-2f86ff?style=for-the-badge">
  <img alt="UE4SS Lua mod" src="https://img.shields.io/badge/UE4SS-Lua%205.4-6db6ff?style=for-the-badge">
  <img alt="Single player" src="https://img.shields.io/badge/single%20player-your%20own%20world-2bc477?style=for-the-badge">
  <img alt="Status" src="https://img.shields.io/badge/status-not%20yet%20run%20in%20game-f6a723?style=for-the-badge">
</p>

<img alt="The Autopilot page of the menu" src="docs/menu.png" width="920">

<sub>Design preview from <code>preview/menu.html</code>, not a screenshot of the game.</sub>

</div>

> [!WARNING]
> Version 0.1.0 has not been run inside Palworld yet. The mod code passes its automated tests, which drive it
> against a simulated game, but the first run in the real game is still to be done. Expect rough edges.

## What it does

<table>
  <tr>
    <td width="50%">
      <img alt="Travel card" src="docs/travel-card.png" width="100%">
    </td>
    <td>
      <b>Autopilot with a target card.</b><br>
      Pick a merchant, press <kbd>F8</kbd> and the character turns and goes there. The card shows the portrait
      of who you are heading to, the distance, the time left and your progress.
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img alt="Matchup card" src="docs/matchup-card.png" width="62%">
    </td>
    <td>
      <b>Matchup card for your party.</b><br>
      Look at a wild Pal, or get into a fight, and the card shows up on its own, with the menu closed. It ranks
      the Pals you carry against the enemy by element: which one hits it hardest, which one takes the least,
      what the enemy is weak to. It names the slot to send out and marks the Pal that is already out.
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img alt="Fast travel trip in three steps" src="docs/trip-strip.png" width="100%">
    </td>
    <td>
      <b>Trips that use fast travel.</b><br>
      On a long trip the autopilot walks to the nearest statue or to one of your bases, tells you which
      unlocked statue or base to pick, and carries on by itself from there to the destination. You do the fast
      travel in the game's own map; the mod never teleports you. Statues and bases are also a destination list
      of their own, and so are Pals: pick a species and the autopilot goes to the nearest place it appears.
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img alt="Minimap" src="docs/minimap.png" width="46%">
    </td>
    <td>
      <b>A minimap you put where you want.</b><br>
      A cut of the game's own map around you, with your heading, the merchants and fast travel statues nearby
      and a line to your destination. <b>Map &amp; Radar &gt; Move minimap</b> makes it follow the mouse to any
      spot on screen, and it stays there. Three sizes and four zoom levels.
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img alt="Auto hunt card" src="docs/hunt-card.png" width="100%">
    </td>
    <td>
      <b>Auto hunt, with your own partner and spheres.</b><br>
      Press <kbd>F9</kbd> and the character walks to the wild Pals around the spot where you stood, tells your
      partner to attack and waits for the fight to end before going for the next one. With <b>Capture
      weakened</b> on, it throws one of your Pal Spheres once the target is low on health. Nothing is spawned
      and nothing is free: the fight, the throw and the catch odds are the game's own.
    </td>
  </tr>
  <tr>
    <td width="50%">
      <img alt="Dungeons at your level" src="docs/dungeons.png" width="100%">
    </td>
    <td>
      <b>Dungeons at your level, and a trip to them.</b><br>
      Set <b>Show</b> to <b>Dungeon</b> and the autopilot lists the dungeons open right now, with their level,
      nearest first. Only the ones at or below your level are listed unless you raise <b>Dungeon level</b>.
      Press <kbd>F8</kbd> to go to one. They also show on the minimap as triangles, green at your level and
      orange or red above it, and <b>Map &amp; Radar &gt; Pin on the game map</b> pins them on the game's own map.
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img alt="Alert notices" src="docs/alert-cards.png" width="62%">
    </td>
    <td>
      <b>Alerts for what you would otherwise miss.</b><br>
      A Lucky, Alpha or Predator Pal close to you, a raid or enemies at any of your bases, a worker that is
      sick, hurt, hungry or stressed, an egg that finished hatching. A notice shows on the right of the screen
      with who, where and how far. <b>Alerts &gt; Test notices</b> shows a sample of each.
    </td>
  </tr>
</table>

| | Feature | State |
| :-: | --- | --- |
| 🧭 | Autopilot on foot: turn, walk, jump when blocked, stop when stuck, arrive | Simulated |
| 🪶 | Autopilot on a flying mount: climb to cruise height, climb more when blocked | Simulated, experimental in game |
| 🎯 | Target card and direction arrow on the game HUD | Simulated |
| 🗺️ | Minimap: the game's own map around you, your heading and the destinations nearby, placed anywhere on screen | Simulated, map texture untested in game |
| 🛡️ | Matchup card: your party ranked against the Pal in front of you, by element and equipped skills, shown without opening the menu | Simulated, game calls untested in game |
| 🗿 | Fast travel routing: nearest statue or base, which unlocked statue or base to pick, then on to the destination | Simulated, game calls untested in game |
| 🐾 | Pals as destinations: 270 species, 5,586 spawn areas and 72 Alpha bosses, picked by letter and name | Tested |
| ⛰️ | Walks planned around sea and steep ground on a coarse map of the world, instead of a straight line | Tested, accuracy untested in game |
| 📍 | 27 destinations: Black Marketeers, Pal Merchants, Wandering Merchants, plus 174 fast travel points and your bases | Tested |
| ⌨️ | Keyboard-driven menu with saved options | Simulated |
| 🎮 | Controller-driven menu, opened by holding D-pad up, with an on-screen plate showing the button | Controller reads work in a world; holding the game's input untested |
| 🖼️ | Portraits drawn from the game's own icon textures, loaded one at a time between frames when the game has not loaded them yet | Drawn at the title screen, loading between frames untested in a world |
| 🏹 | Auto hunt: walks to nearby wild Pals along the game's own paths, around walls, water and ledges, orders your partner to attack, skips Alphas and much stronger Pals, stops on low health | Simulated, game calls untested in game |
| 🔮 | Capture weakened: throws your own spheres at a weakened wild Pal through the game's throw button | Simulated, throw button untested in game |
| 🥾 | Step over ledges: you and the Pal you ride walk over small steps instead of stopping at them, up to a height you pick | Simulated, untested in game |
| 🕳️ | Dungeons: the ones open now with their level, filtered by yours, as autopilot destinations, on the minimap and as pins on the game map | Simulated, game calls untested in game |
| 🔔 | Alerts: rare Pal nearby, base under attack, worker needs care, egg ready, as notices on screen | Simulated, game calls untested in game |
| 🕓 | Pickup, auto run, map markers, base tools | Planned, shown as SOON in the menu |

"Simulated" means the real mod code ran against a fake game in the test suite. "Tested" means plain unit tests.

<table>
  <tr>
    <td width="50%"><img alt="Automation page" src="docs/automation.png"></td>
    <td width="50%"><img alt="Map and Radar page" src="docs/map.png"></td>
  </tr>
  <tr>
    <td align="center"><sub>Automation, with auto hunt and capture</sub></td>
    <td align="center"><sub>Map &amp; Radar, with the on-screen options</sub></td>
  </tr>
</table>

### Limits of 0.1.0

- On foot the autopilot plans its walk on a coarse map of the world, in cells of about 113 meters, built from
  where the game places things. That map knows sea from land and how high each cell is, so the walk goes
  around bays and mountains. It does not know single cliffs, walls, rivers or buildings: between two
  waypoints the character still walks straight, jumps when blocked and stops when stuck. Water the map does
  not know about is swum through. **Autopilot > Avoid sea and mountains** switches the planning off. Flying
  always goes straight.
- The world map behind the planning covers the main islands. Trips that start or end outside it, such as the
  World Tree, fall back to a straight line.
- Flying mode needs you already riding a flying Pal. It does not summon the mount or land for you.
- The in-game menu is drawn with rectangles, lines and diamonds on the game's HUD and driven by the keyboard.
  It follows the preview's layout and colors, not its fonts, icons, blur or mouse support. If the game refuses
  to draw diamonds, they fall back to small squares.
- The matchup card compares elements only. Level, stats and passive skills are not part of the ranking, so a
  much higher level Pal can still be the better choice.
- The card reads your party, the enemy and the element chart through game functions whose names come from
  the game's reflection data. None of that has run in the real game yet. To keep the card from depending on
  any single read, it looks for the enemy three ways, in this order: the Pal under your crosshair, the Pal
  fighting you, and the wild Pal closest to the center of the screen. If none of them can be read, a notice
  appears on screen after 20 seconds and `UE4SS.log` says which reads failed. **Battle > Enemy** can pin one
  method, or let you pick the enemy elements yourself.
- The automatic card shows for any wild Pal near the center of the screen, within about 60 meters. Set
  **Battle > Enemy** to "Pal I aim at" if that is too often.
- The minimap is a cut of the game's own world map texture, `T_WorldMap`, placed with the world bounds from
  the game data. UE4SS's `LoadAsset` is synchronous, and calling it while the HUD draws inside a world froze
  the game, so the mod never loads while drawing. An icon the game has not loaded is loaded through
  `ExecuteInGameThread`, which UE4SS runs at the engine tick outside the draw, one icon at a time with a pause
  after each. The first five loads are named in `UE4SS.log` before they start, so a load that hangs is named there.
  The map texture is not loaded by the mod: it is drawn once the game has loaded it for its own UI, and looked
  up again every 15 seconds. Until then the minimap shows a plain grid with the same markers, portraits show
  their fallback, and `UE4SS.log` says so. The texture is the whole map, so
  places you have not explored yet show without the fog the game's own map puts over them.
- **Map & Radar > Move minimap** closes the menu and makes the minimap follow your mouse. It reads how far the
  camera turned, so the view turns while you place it. It cannot be moved while autopilot steers the camera.
- Fast travel routing compares the planned walks, or straight lines when flying or when the planning is off.
  It looks at the three points nearest to you, statues unlocked or not and your bases, and at the three
  unlocked points nearest to the destination, and uses fast travel only when that saves at least 300 meters
  and a quarter of the walk.
- Your bases are read from the game's map locations, or from its base list when that fails. The world options
  that switch fast travel off, or limit it to bases, are respected when they can be read. None of these reads
  has run in the real game yet.
- Pal destinations are spawn areas taken from the game files, merged into areas of 400 meters. A Pal listed
  for an area can still be rare there, appear only at night, or be absent when you arrive.
- Which statues you have unlocked is read from the game: first your player record, then the map locations.
  Neither read has run in the real game yet. If both fail, trips stay direct and **Autopilot > Route** says
  "statue list not readable".
- Auto hunt goes for wild Pals within **Automation > Hunt range** of the spot where you turned it on, stops
  about 8 meters away and leaves the fighting to your partner. It skips Alpha Pals, Pals standing within 12
  meters of one and Pals more than 5 levels above your partner, gives up on a Pal that takes no damage for 40
  seconds, and stops by itself when your health drops under 35%, no partner is out, you mount a Pal or you
  are stuck in deep water. It does not dodge, heal, eat or attack with your own weapon.
- To get there it asks the game's own navigation for a path, the one wild Pals use, and follows it corner by
  corner. Of the three closest Pals it takes the one with the shortest walk, not the nearest in a straight
  line, and leaves alone a Pal the path cannot bring within fighting distance, such as one on an island. If
  the game gives no path, it walks straight and feels the ground ahead: a wall, a hole or a ledge makes it
  turn on the spot and go along the edge, and it never jumps next to one. If it still ends up in deep water it
  walks back the way it came and drops that target. When it makes no progress for 2 seconds it sidesteps, up
  to three times, before giving up on that Pal for 45 seconds.
- The terrain grid that autopilot uses has cells of about 113 meters, too coarse to steer a hunt. Auto hunt
  only uses it to rank targets: a Pal across water or up a steep slope counts as farther away.
- The path, the water state and the ground probes come from game functions that have not run in the real
  game yet. Each one is checked before it is trusted: a navigation that returns nothing three times, or a
  ground probe that does not find the floor under your own feet, is switched off and `UE4SS.log` says so.
  With all three unreadable, auto hunt falls back to straight lines with sidesteps.
- The partner is sent in with the game's own "attack this target" order. If the game does not confirm it, the
  mod switches the partner to "Attack aggressively" for the hunt and puts your previous choice back when the
  hunt stops.
- Capture weakened sends the game's own throw button event, so a throw costs one of your spheres and uses the
  normal catch odds. Without auto hunt it throws at the wild Pal under your crosshair, within 15 meters, and
  never turns the camera. Sending that event needs a UE4SS build that can broadcast delegates. None of this
  has run in the real game yet: if the event cannot be sent, or three throws in a row leave your sphere count
  unchanged, a notice says so and capture pauses.
- **Automation > Step over ledges** is on by default. It raises `MaxStepHeight`, the engine setting for the
  tallest ledge a character walks over without a jump, on your own character and on the Pal you are riding.
  **Step height** goes from 50 to 100 cm and starts at 70. A value the game already has above your choice is
  never lowered. The Pal gets its own value back when you get off, and your character does when you switch
  the option off. Other Pals, including the ones working at your base, are not touched. Slopes, climbing and
  jump height stay the same, so a ledge above the chosen height still needs a jump, and with a tall setting
  the character may also walk onto low furniture. What the game's own value is, and whether it accepts the
  change, has not been checked in the real game yet: if it does not, a notice says so and `UE4SS.log` has the
  reason. In a world hosted by someone else the host decides how you move, so switch it off there if the
  character snaps back at ledges.
- Dungeons are read from the game's own dungeon list: name, level, whether the boss is defeated, how long until
  it closes and where its entrance is. Your level is your character's level, not your Pals'. **Dungeon level**
  lists the ones up to your level, up to 3 or 5 above it, or all of them. Dungeons whose boss is defeated are
  left out. None of these reads has run in the real game yet. If the list cannot be read, the menu shows the
  157 entrance spots and 18 Sealed Realms known from the game files, without levels, and an entrance spot may
  have no dungeon open at that moment.
- **Pin on the game map** is off by default. It adds pins through the game's own custom marker call, the same
  pins you place by hand, and remembers their places in `pins.txt` next to the mod so it can take them off
  when a dungeon closes, falls out of your level filter or the option is switched off. Pins you placed
  yourself are never touched. The pin uses the first custom marker icon; which icon that is has not been
  checked in the real game.
- Alerts only read the game. Rare Pals are the wild Pals the game has loaded around you, within
  **Alerts > Rare Pal range**: Lucky Pals by the game's own rare flag, Alphas and Predators by their character
  code. Bases, workers and eggs are read from all your bases wherever you are, as up to date as the game keeps
  them while you are away. A base is under attack when a raid is heading for it or enemies are inside it;
  merchants and other visitors do not count. A worker needs care when it has fainted, is hurt, sick, hungry or
  starving, or has less than half its sanity. Each problem is announced once, and again only after it has been
  gone for a while. Up to three notices show at a time, and they wait while the menu is open. None of these
  reads has run in the real game yet: `UE4SS.log` says which ones work, and **Alerts > Right now** shows "Not
  readable" for the ones that do not.

## Install

Close Palworld and double-click **`install.bat`**. It works through what the mod needs and fetches what is
missing:

1. **Palworld.** It looks in your Steam libraries. If the game is not there, it lets you type the folder or
   opens Steam on the Palworld install window. The game itself has to come from Steam.
2. **UE4SS**, the script loader used by most Palworld mods. If no copy is found, it downloads the Palworld
   build from [Okaetsu/RE-UE4SS](https://github.com/Okaetsu/RE-UE4SS/releases/latest), checks the file against
   the checksum GitHub publishes for it, and unpacks it into `Pal\Binaries\Win64`. An existing copy, including
   the Steam Workshop one, is left alone, because two copies of UE4SS crash the game.
3. **The mod.** It copies `src\EncostedMenu` into the UE4SS `Mods` folder and enables it. Your saved options
   survive a reinstall.

| Command | What it does |
| --- | --- |
| `install.bat` | Install or update |
| `install.bat -Uninstall` | Remove the mod, leave UE4SS in place |
| `install.bat -GamePath "D:\Games\Palworld"` | Skip the search for the game |

After starting a world, `UE4SS.log` should contain `[EncostedMenu] loaded v0.1.0` and
`[EncostedMenu] HUD hook registered`. Lines starting with `[EncostedMenu] frame error` are worth reporting.
Lines starting with `[EncostedMenu] battle:` say what the matchup card could read from the game, such as
`party readable` or `aim target not readable`. Lines starting with `[EncostedMenu] travel:` do the same for
the list of unlocked fast travel statues. A line starting with `[EncostedMenu] minimap:` says whether the
game's map texture could be drawn. Lines starting with `[EncostedMenu] hunt:` say what auto hunt and capture
could reach, such as `partner attack order accepted`, `game navigation readable, walking around obstacles`
or `sphere throw not available`. Lines starting with
`[EncostedMenu] steps:` say what step height the game had and what it became, such as
`player step height raised from 45 to 70 cm`. Lines starting with `[EncostedMenu] dungeons:` say whether the
dungeon list, your level and the map pins could be reached, such as `dungeon list readable` or
`player level not readable`.

> [!IMPORTANT]
> Use it in your own world or in a world you share with friends. Pocketpair prohibits mods on official
> servers, so do not use this there.

## Controls

| Key | Action |
| :-: | --- |
| <kbd>Insert</kbd> | Open and close the menu |
| <kbd>↑</kbd> <kbd>↓</kbd> | Select a row |
| <kbd>←</kbd> <kbd>→</kbd> | Change the selected row, pick a destination, run an action |
| <kbd>PgUp</kbd> <kbd>PgDn</kbd> | Switch page |
| <kbd>F8</kbd> | Start and stop autopilot |
| <kbd>F9</kbd> | Start and stop auto hunt |
| <kbd>F10</kbd> | Stop everything |

With a controller, including the touch controller of Steam Link:

| Button | Action |
| :-: | --- |
| Hold D-pad up | Open and close the menu |
| D-pad up and down | Select a row |
| D-pad left and right, or A | Change the selected row, pick a destination, run an action |
| D-pad up from the first row, then left and right | Switch page |
| B | Close the menu |

The shoulder buttons are not used: LB also calls your Pal in the game. While the menu is closed, a small
**MENU** plate in the top left corner shows which button opens it: the Insert key, or a D-pad with its up arm
lit once you use a controller. **Settings > Menu button on screen** hides it. While the menu is open the
game ignores the character's input and the player controller's own, so the buttons that drive the menu do
not also jump or attack; autopilot keeps running. Switching off the character's input alone did not stop LB
from calling the Pal in the game. The controller buttons are read through the game's player controller,
which worked in a world; if they cannot be read, `UE4SS.log` says so and the keyboard keys still work.

To put the minimap somewhere else, open **Map & Radar > Move minimap**. The menu closes and the minimap
follows the mouse. The arrow keys nudge it, <kbd>Insert</kbd> places it and <kbd>F10</kbd> puts it back where
it was. The spot is saved with your other options.

## How it is built

```mermaid
flowchart LR
    main["main.lua<br>wires everything"] --> game["game<br>UE4SS and Unreal calls"]
    main --> ui["ui<br>menu, travel card, matchup card"]
    main --> application["application<br>settings, menu model, session, advice"]
    ui --> application
    application --> domain["domain<br>geometry, catalog, autopilot,<br>elements, matchup"]
```

`domain` and `application` do not know the game exists. `ui` draws through a small canvas interface. Only
`game` calls UE4SS and Unreal functions, so a game update should only ever touch that folder.

Call game functions with `Unreal.call(object, "Name", ...)` or `Unreal.try(...)`, never `object:Name(...)`.
UE4SS 3.0.x copies a function's parameters and return value into a fixed 512 byte buffer, and a larger
function closes the game with no Lua error (`0xc0000409` in `UE4SS.dll`). `PalUtility:GetOptionWorldSettings`
returns 534 bytes and did exactly that on entering a world. The guarded calls measure each function once by
reflection and skip the ones that do not fit, with a line in `UE4SS.log`. Reading a property, even a large
struct, does not use that buffer, so the world settings are read from `PalOptionSubsystem.OptionWorldSettings`.

```
src/EncostedMenu/            the mod, copied as is into the game
  Scripts/main.lua
  Scripts/encosted/
    domain/                  geometry, destination catalog, autopilot state machine,
                             element chart, party ranking, target picking, Pal names,
                             fast travel points and route planning, hunt and capture logic,
                             Pal spawn areas, terrain grid and path search
    application/             settings, menu model, per-frame session, matchup advice, hunting, alerts
    ui/                      menu, travel card, trip strip, matchup card, hunt card, alert notices,
                             menu button and minimap drawing, theme
    game/                    the only code that talks to the game
    data/destinations.lua    generated from data/destinations.json
    data/pal_names.lua       generated from data/pal_names.json
    data/fast_travel.lua     generated from data/fast_travel.json
    data/pal_spawns.lua      generated from data/pal_spawns.json
    data/terrain.lua         generated from data/terrain.json
    data/dungeons.lua        generated from data/dungeons.json
data/destinations.json       merchants and their map coordinates
data/pal_names.json          internal Pal codes and their English names
data/fast_travel.json        fast travel points, their names and world positions
data/pal_spawns.json         where each Pal appears, as spawn areas and Alpha bosses
data/terrain.json            128 by 128 grid of land, sea and height for the main islands
data/dungeons.json           dungeon entrance spots and Sealed Realms, used when the game's list is not readable
tests/                       Lua tests and the fake game they run against
tools/                       installer, data generator, test runner, screenshot capture
preview/menu.html            interactive design preview of the menu
```

## Working on it

Run the tests with Lua 5.4:

```
lua tests/run.lua
```

or without Lua installed:

```
python -m pip install lupa
python tools/run_tests.py
```

After editing a file in `data/`, regenerate its Lua table:

```
python tools/build_pal_spawns.py
python tools/build_terrain.py
python tools/build_fast_travel.py
python tools/build_destinations.py
python tools/build_pal_names.py
python tools/build_dungeons.py
```

### Screenshots stay current on their own

Every picture in this README is captured from `preview/menu.html` by `tools/capture_preview.ps1`, using
headless Edge or Chrome. A pre-commit hook runs it whenever a commit changes the preview and adds the new
pictures to that same commit. Turn the hook on once per clone:

```
git config core.hooksPath tools/hooks
```

To refresh the pictures by hand:

```powershell
powershell -ExecutionPolicy Bypass -File tools\capture_preview.ps1
```

## Data and credits

- Pal Merchant and Wandering Merchant positions come from the game files, as published by
  [Pal Atlas](https://github.com/Nifrendil/pal-atlas) (MIT).
- Black Marketeer positions come from a
  [community guide](https://allthings.how/palworld-1-0-every-black-marketeer-location-and-coordinates/).
  Guides disagree on several of them, so they are flagged `"verified": false` and the menu shows
  "unverified spot". Fix the coordinates and set the flag to `true` once you have checked one in game.
- The 174 fast travel points, with their names and positions, come from the game files as published by
  [Pal Atlas](https://github.com/Nifrendil/pal-atlas) (MIT).
- Pal spawn areas, Alpha boss positions and the land, sea and height grid are derived from the same Pal Atlas
  data, and so are the dungeon entrance spots and Sealed Realms.
  `python tools/import_atlas.py <path to a Pal Atlas checkout>` rebuilds `data/pal_names.json`,
  `data/fast_travel.json`, `data/pal_spawns.json`, `data/terrain.json` and `data/dungeons.json` from it. The height of a cell is the
  median height of the things the game places there, so it is an estimate.
- English Pal names for the matchup card come from [Pal Atlas](https://github.com/Nifrendil/pal-atlas) (MIT).
  They are a fallback: in game the card asks the game for names, elements, equipped skills and the element
  multiplier first.
- The built-in element chart, used when the game's own multiplier cannot be read, follows the
  [Palworld Wiki](https://palworld.wiki.gg/wiki/Elements).
- The world bounds that place the minimap on the map texture come from the game's `DT_WorldMapUIData`, as
  documented by [PalCenter](https://github.com/shanebionic/palcenter). The texture path follows the
  [Palworld Wiki game files guide](https://palworld.wiki.gg/wiki/Game_Files/Guide).
- Step over ledges changes the same engine setting, `MaxStepHeight`, that movement mods such as
  [Ultimate Mount Mod](https://www.nexusmods.com/palworld/mods/2258) and
  [MovementSpeedSettings](https://www.nexusmods.com/palworld/mods/227) expose for mounts. No code or files
  from those mods are used.
- Game class and function names were checked against the headers in
  [PalworldModdingKit](https://github.com/localcc/PalworldModdingKit).
- UE4SS is by the [UE4SS team](https://github.com/UE4SS-RE/RE-UE4SS), with the Palworld build maintained at
  [Okaetsu/RE-UE4SS](https://github.com/Okaetsu/RE-UE4SS).

## Game art

The mod ships no game art. In game it draws portraits from the game's own icon textures and the minimap from
the game's own map texture. The pictures above
use placeholders for the same reason. The preview shows the real portraits if you place the images in
`preview/assets/`, which is ignored by Git.

<div align="center">
<sub>Palworld is a trademark of Pocketpair. This project is not affiliated with or endorsed by Pocketpair.</sub>
</div>
