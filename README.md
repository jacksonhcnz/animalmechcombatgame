# Animal Mech Combat Game

An open-source, multiplayer tournament game where players pilot animal-shaped mechs from a cockpit in the animal's head. Low-poly, flat-colour visuals. Built with Godot 4.

**Status:** very early. There is an offline test range where you can drive the three mechs and shoot dummy targets. Multiplayer is not built yet.

## Planned features

- Three starting mechs: Lion (four-legged), Velociraptor (two-legged) and Pterodactyl (flying). Names are working names.
- Cockpit view and third-person view, plus a hardcore mode with no HUD and forced cockpit view.
- A picture HUD: a silhouette of your mech with each area's health (each limb with its joints, the body, the guns, the head, the tail), and a silhouette of each weapon with its ammo over it. Options > Visuals > HUD as plain text switches to text lists.
- A point system for tuning each mech (speed, carry, armaments, flight time) and a loadout system with weapons, equipment and perks.
- Location-based damage: joints can be crippled and weapons or equipment can be knocked offline.
- Timed matches: 1v1, 2v2 and 3v3, with a test range and large open maps.
- Community-hosted dedicated servers, a simple server browser, listen-server and LAN play. The game stays playable without any official server.
- VR and non-VR play, with broad support for controllers, joysticks, HOTAS and flight gear.
- A map editor, either in-game (grid and blocks) or through an external 3D tool.

## Rules for this project

- No AI-generated audio, icons or fonts. AI-generated art is allowed only as a placeholder (for example the current Lion, Velociraptor and Pterodactyl mech shapes) and must be listed in [CREDITS.md](CREDITS.md), so it can be found and replaced with original work later.
- Mechs use plain flat colours. Levels are low-poly blocky shapes in flat colours.
- Third-party assets must be open-licensed, with the licence understood and credit recorded in [CREDITS.md](CREDITS.md).

## Try the test range

Open the project in Godot 4.7 and press Play. Click the window to capture the mouse, and press Esc to open the pause menu (resume or return to the main menu).

| Action | Keyboard and mouse | Gamepad |
| --- | --- | --- |
| Move forward / back (reverse is slower) | W / S | Left stick up / down |
| Steer: the mech turns toward where you aim | Mouse | Right stick |
| Strafe | A / D or Q / E | Left stick left / right or shoulder buttons |
| Boost (hold, moving forward); turns less sharply; ground mechs only | Shift | Left stick click |
| Crouch (hold): lower, about half speed, no boost, shots spread less; ground mechs only | Ctrl | B |
| Flying mech, jet (VTOL at speed): speed up / slow down / boost | Shift / Ctrl / Space | Left stick click / B / A |
| Flying mech, jet (VTOL at speed): nose down / up, bank, rudder | W / S, A / D, Q / E | Left stick |
| Use equipment: drop the Air Bomb (pterodactyl), flares, smoke, Thruster charge | F | X |
| Aim head and weapons | Mouse | Right stick |
| Centre the aim | Z | Right stick click |
| Free look: hold to look around with the mouse without moving the aim, let go to swing back (cockpit and third person) | Left Alt | D-pad up (with the right stick) |
| Voice menu: hold, move toward a call and let go to send it; let go in the middle to cancel | Middle mouse | Back (pick with the right stick) |
| Fire primary / secondary | Left / right mouse button | Left / right trigger |
| Melee | G | D-pad left |
| Switch cockpit / third-person | C | Y |
| Jump (Lion, Velociraptor) | Space | A |

Options > Gameplay has two handling settings. **Ground mech handling**: *Halo* (default) drives like the Ghost: the view stays where you aim and the body swings round to follow it, so you steer with the mouse, W and S drive and A and D strafe. *Tank* is the older style: A and D turn the legs and the mouse turns only the head. **Flying mech handling**: *Halo* (default) flies like the Banshee: the nose turns and pitches toward where you look, W and S fly forward and back along the nose, A and D strafe, Space rises, Ctrl sinks and Shift boosts; it hovers when you let go and never stalls. *VTOL* flies like a Battlefield VTOL jet: in the hover W and S rise and sink, A and D yaw, Q and E strafe, Shift pushes forward and Ctrl brakes; hold Shift until it is fast enough and it becomes a jet (the two "Flying mech, jet" rows below); slow right down and it drops back into a hover instead of stalling. The flying mech starts every round landed and standing still: press Space to take off, and sink it onto the ground slowly to land. The Ghost, Banshee and VTOL numbers are under `ghost`, `banshee` and `vtol` in `data/points.json`.

Test range keys: `1` Lion, `2` Velociraptor, `3` Pterodactyl. `F1` Practice, `F2` Standard, `F4` Hardcore, `F5` Arcade rules. `F3` developer overlay. `R` restart. `[` and `]` lower and raise the cockpit head bob (saved between sessions).

The rulesets show how modes switch systems on and off: Hardcore removes the HUD and crosshair, forces cockpit view, lowers durability and allows friendly fire. Arcade turns off per-part damage, joint criticals, equipment knockout and ammo limits.

All gameplay numbers (mech parts and stats, weapons, rulesets) are JSON files in `data/`. Change them, restart, and the game picks them up. `tools/check.sh` validates them.

## Multiplayer

The game opens on a menu: **Test range** (offline), **Host a match**, **Join by address** and **Scan local network**.

**Host** opens the host screen, which remembers your last settings and can save them as named **presets**:

- **Server name** (your pilot's name + "'s Game" unless you type one), **password** (none by default; joiners type it in the box next to Join, and locked games show [LOCKED] on the LAN list) and **max players** (6; computer pilots count).
- **Mode**: **Teams** (rounds, the default) or **Free-for-all** (one timed match per map); **rules**: Standard, Hardcore or Arcade.
- **Rounds per map** (best of 5), **time per round** (5 min), **lives** (one per round, or respawn: then the round goes to the team with more kills when time runs out) and **teams** (auto-balanced when each map's match starts, never between rounds; or players choose a team between rounds).
- **Map rotation**: tick the maps to play (all of them by default, your editor maps included if you tick them), then **in order** (arrows set the order), **shuffle**, or **pilots vote** for the next map at the end of each match (between 3 others; click or press 1-3; a tie goes to the first). The result screen says which map is next, and everyone moves to it together.
- **Guns**: **Loot** (the default: pilots bring guns from their lockers and find more after each match) or **Standard** (everyone picks from the same guns).
- **Fill with bots** (on, normal skill): computer pilots take the empty seats while at least one person plays, so you can start alone, and leave as people join (in team rounds, at the next round). **Friendly fire**, **show on LAN** (off: join by address only) and **idle kick** (5 min; never you).

A dedicated server takes all the same settings from `server.cfg` (see `server/README.md`).

In team rounds, two teams (up to 4 a side) play best-of matches on each map. Each team starts in one of the map's start zones. Everyone has one life per round: when your mech is destroyed you are out until the next round, and a round ends when one team has no mech left standing. When the 5 minute round clock runs out, the team with more mechs standing wins the round, then the team with more health left; a dead level round scores nothing. Pilots who join mid-round wait for the next round. The other rulesets (Standard, Practice, Hardcore, Arcade) are timed free-for-all matches (most kills when the time runs out wins). There are three maps, **Mesa Basin**, **Crater Town** and **Cliff Falls**, plus any you make in the **Map editor**; the map picked on the menu is used for practice. Esc opens a pause menu with a Main menu button (`F10` also leaves a match). **Loadouts** on the menu opens four named loadout boxes per mech: Use picks the one taken into matches, Edit renames it and sets primary, secondary, equipment and perk. They are saved in the game's user folder.

**Computer pilots** know only what they have seen, heard, been hit by or been told. Each has attributes and one of six styles: charger, anchor, flanker, marksman, scout or wingman. They call out what they see over the team radio; your team's calls show on screen and blip yellow on your radar. **Chat logs** (main menu, garage and pause menu; a temporary tool) shows what both teams said in past matches.

**Paint:** the loadout screen (and story mode's garage, which shows a turning preview) paints each mech in three colours of your choice: body, trim and detail, from swatches or any custom colour. **Factory colours** puts the mech's own colours back. Every mech keeps its own scheme, and other players see it in every match. Teams aren't painted red and blue any more. Instead, each living teammate has a small lime chevron with their name over their mech, seen through walls, so a mech without one is an enemy.

For a Linux server, build the dedicated server package with `tools/build_linux_server.sh` (it needs the Linux export templates): `build/AnimalMechCombat-server-<version>-linux-x86_64.tar.gz`, with a run script, settings, a systemd service and a web page for watching and running the server. See `server/README.md`.

Or run a dedicated server (no player, no window needed) on any machine with Godot:

```
godot --headless --path . -- --server --port=7777 --ruleset=standard --max-players=2 --server-name="My server"
```

Other options: `--host` (listen server, you play too), `--join=ADDRESS[:PORT]`, `--name=`, `--mech=`. Open UDP ports 7777 (game) and 7778 (LAN discovery) on the server. A client with a different balance version or network protocol is turned away with a message, so everyone in a match has the same numbers.

The server decides movement, shooting and damage. There is no client-side prediction or lag compensation yet, so expect the local mech to feel a little delayed on high latency; those come in a later milestone. The game never needs an official server: LAN and direct connect always work.

## Building the Windows game

`tools/build_windows.sh` exports `build/AnimalMechCombat-<version>.exe` (a single file, no install needed) and, if NSIS is installed, `build/AnimalMechCombat-<version>-Setup.exe` (a per-user installer with Start menu and desktop shortcuts and an uninstaller). It needs Godot's export templates for your Godot version (Editor > Manage Export Templates). The version comes from `config/version` in `project.godot`. The exe is not code-signed, so Windows SmartScreen may warn the first time it runs.

## Project layout

- `assets/`: art and audio (CC BY-SA 4.0)
- `data/`: gameplay values such as mech stats, weapons, rulesets and balance
- `maps/`: map files
- `scenes/`: Godot scenes
- `scripts/`: game code
- `tests/`: automated tests
- `tools/`: development scripts

Open the folder with Godot 4.7. To run the headless check: `GODOT=/path/to/godot tools/check.sh`.

## Licences

Copyright (C) 2026 jacksonhcnz and contributors.

- Code: [GNU AGPL-3.0](LICENSE).
- Art and audio in `assets/`: [CC BY-SA 4.0](assets/LICENSE).

See [CONTRIBUTING.md](CONTRIBUTING.md) before sending changes.

This project is an original work. It is not affiliated with or based on any existing game, show or toy franchise.

## Menus

The main menu and loadout screen share one look (`scripts/ui/ui_kit.gd`): a dark console with lime accents, condensed upper-case headings and small monospaced captions. Panels and buttons stand up from the page (`UiKit.raised`), and fields and slots are set into it (`UiKit.sunken`). Fonts are looked up on the player's system (Barlow Condensed if installed, otherwise Bahnschrift, Arial Narrow or the default), so no font files ship with the game and headings shrink to fit when the fallback font is wider.

### Player stats

Your stats are yours: they are kept on your own PC (`stats.json` in the game's user folder), and no server stores them. **Player stats** on the main menu shows your K/D, accuracy, win rate and games, and your games, wins and win rate in 1v1, 2v2 and 3v3 (free-for-all and uneven teams go under Other). **Reset my stats** there clears them (it asks twice).

The match server still decides what counts, and sends your game the changes as you play (when your own PC runs the match, for offline practice or hosting, they go straight in). Kills of enemies and your deaths count while a match is on. A shot is one trigger pull of a ranged weapon however many pellets it fires, and it counts as one hit if it hurts any enemy; melee isn't counted. A game, and a win if your team or you won, counts when you're still there at the end of the match. Computer pilots have no stats.

**Sharing:** when you join a server your game sends your stats along, and the server shows everyone's to everyone playing there: in a match, open the pause menu (**Esc**) and pick **Pilot stats** for a table of the pilots on the server, ranked by K/D, accuracy, kills, win rate or games, with your row picked out. The server only holds them in memory while you're connected (plus what happens in this session) and never saves them. Because each pilot's game reports its own stats, they're for fun rather than proof. K/D, accuracy and win rate only rank pilots with at least 3 games (accuracy also needs 20 shots).

### Online loot

In a match hosted with **Guns: Loot**, everyone who was there for at least half the fighting finds loot at the end: 2 finds for a win and 1 for a loss with people on the other side, or 1 and 0 against bots alone, plus 5 scrap. A find is a gun (60%), equipment (25%) or a perk (15%). The rarity odds are the same as story mode's: common 60%, uncommon 30%, rare 8.5%, epic 1.3% and legendary 0.2%. Found equipment and perks (`data/gear.json`, `scripts/core/gear.gd`) are standard items with tweaks rolled in, smaller online (`online_strength`). Epic and legendary guns carry their own paint (`paint` in `data/guns.json`). Unlike story mode's, online guns get no damage for rarity or level, and none has more than 10% more firepower than a plain gun of its type, maker and barrel (`power_cap`). All the numbers are under `online` in `data/guns.json`.

The **Inventory** (Manage mechs, between rounds, and the pause menu) holds 60 guns, fits them to a loadout, scraps them, swaps a part at random for scrap, and has a shop with four guns a day. A locker belongs to whoever runs the match: a server keeps everyone's in `data/locker.json`, filed under a hash of each player's key, and a game that hosts keeps its own in `user://locker.json`. The server rolls every gun and checks every request. Away from a server you can see and fit its guns, but not change them. A locker gun rides on the standard gun of its type. Scrap also buys more mechs for the hangar and **mech upgrades** for each of them (story mode's part upgrades at half strength; a server turns them off with `--mech-upgrades=off`). `tests/loot_test.gd` covers it.

### Story mode

**Story mode** on the main menu starts a single-player career. Pick a starter mech (a stripped-down Mk I with two cheap guns) and sign the rookie contract with Cinder Valley Mechworks, a struggling Scrap League team. The contract runs 3 seasons of 10 matches, and the team keeps 40% of every prize. Each match is a 3v3, best of 5, with your two teammates (Rook Hale and Pip Navarro) against one of the league's seven other teams, each with its own pilots and mechs. A win pays 1,000 CR and a loss 250 CR, before the team's cut. Leaving a match early forfeits it: a loss with no prize.

The team garage (the hub) shows your credits, season record, league place and contract, the next match and what it pays, the league table (the other teams play each other too), your mech's loadout and your teammates.

**The shop** (Open shop in the garage) sells the Side Blades, the Energy Shield, equipment and perks for credits, and its gun market sells generated guns. Gear unlocks league by league: the Scrap League sells the basics, and each higher league's gear shows as locked until your team gets there. Anything you buy sells back for half its price, unless it's on your mech. **Change loadout** in the garage opens the loadout page (`scripts/ui/story_loadout.gd`): drag cards from the inventory carousel onto the four slots, or double-click one. It only has gear you own, and everything must fit what your mech can carry. At the end of a season the top two teams go up a league and the bottom two go down: Scrap League (easy pilots, 1,000 CR a win), Regional Circuit (normal, 3,000 CR), Pro Division (hard, 8,000 CR) and the Championship (hard pilots with the best gear, 20,000 CR, six teams). After the 10 league matches, the top four play off for the league title (1st against 4th and 2nd against 3rd, then the final): playoff matches pay double, and the title adds a bonus worth five league wins. Every team moves, not just yours: the other leagues play their seasons too (worked out, not played), their top two go up and bottom two go down, and the garage shows who's new in your league. Your teammates' skill and gear go up with the league, and computer teams fly at least their league's skill level. When the contract runs out you re-sign.

**Damage carries over.** Whatever your mech takes in a match stays on it: worn parts start the next match at that health, and a destroyed part has to be rebuilt or replaced before you can play again. **Repairs** in the garage puts any part back to 100%. The bill grows faster than the damage (a part at half health costs under a third of a full rebuild), and parts cost more in higher leagues. The rookie contract has the team pay half of every repair. A destroyed part can be rebuilt on credit (your balance can go negative, and you can't shop until it's paid off), or replaced with a new part for less, paid all by you. The garage shows your mech's condition. Computer pilots in story mode look after their mechs too: they keep their distance when hurt, back off when a part is close to breaking and don't charge into melee when worn.

**Part upgrades** (in the garage) improve your mech for good, on five tracks: Armour (+8% armour per level, so hits do less damage; up to 5 levels), Actuators (+4% speed, jump and flight per level), Servos (+8% turning), Reactor (a bigger boost tank, faster jump and boost recharge) and Fire control (-8% spread, -10% lock-on time). The first levels are sold in the Scrap League (from 1,000 CR), and higher levels unlock league by league. Upgrades show on the mech: armour plates on its body (then on top, the legs and the head), hydraulic rams on its legs or wings, caps on its joints, exhaust stacks on its back and an antenna, dish and sensor on its head, more with each level. Every other mech in a league has its parts upgraded too: none in the Scrap League, level 1 in the Regional Circuit, 2 in the Pro Division and 3 in the Championship, your teammates included.

**Contracts and teams.** Every team has a theme, a mech requirement (Velociraptors only, ground mechs only, must carry a sniper, or any mech), the role it needs and its own services. Your build reads as a role from your mech and gear (Tank, Striker, Marksman, Support or Air), shown in the garage, and your results earn **pilot rank** points: Rookie, then Veteran at 60, Ace at 180 and Legend at 400. When your contract runs out, your team and three others make **offers**: teams from your league, and from the league above once you're a Veteran. Each offer has a length (1 to 3 seasons), a team cut and a signing bonus. The cut starts at the team's base and drops for a perfect fit (right mech and right role: 15 points off), for your rank and for re-signing; with no fit it's 10 points more. Signing with another team moves you to its league, with two of its pilots as your teammates. Team services can include:
- a share of every repair (none up to all of it);
- discounts on part upgrades;
- a win bonus;
- salvage rights (credits per kill);
- insurance on destroyed parts;
- better teammates;
- scouting (the opponent's guns and gear on the next-match card);
- mechanic tuning (a free stat boost for the whole team);
- a media team (rank points come faster).

The garage shows your contract's services and how you fit your team.

**Trust, clauses and poaching.** Each team you play for has a trust in you, starting at 50 of 100 and shown in the garage.
- **What moves trust.** Winning seasons, promotion, titles, re-signing and turning down other teams raise it. Losing seasons, missed clauses and refused asks lower it.
- **Asking for a lower cut.** Once between seasons, you can ask your team to take 5 points less. It agrees after a season of 60% wins or better, if trust is at least 60.
- **Performance clauses.** Some offers carry a clause (a top-4 or top-2 finish, or a 50% or 60% win rate) for a cut 5 points lower. The clause is checked every season. Missing it costs trust and raises the cut 5 points; if trust falls below 30, the team releases you and you're back to offers from other teams.
- **Poaching.** Once you're a Veteran, a stronger team, or one from the league above, may try to buy out your contract at the start of a season. Taking it means paying your team a buyout of two of your league's win prizes for each season left, or three times your signing bonus if that's more. Your old team becomes a rival, and beating a rival pays half a win's prize more. Turning the offer down raises your team's trust, and it lapses once you play a match.

**Clause surprises, loyalty and going independent.**
- **Extra clauses.** About a quarter of offers from other teams carry one, each with a lower cut:
  - **Sponsor:** a gun maker hands you a gun and pays a bonus every match you carry it (a fifth of a win's prize). Leaving it at home costs a little trust.
  - **Image:** never lose to a named team. A loss to them costs 10 trust, a win earns 5.
  - **No-trade:** nobody tries to poach you while it runs.
- **Loyalty perks.** Each time you re-sign with the same team you unlock one, for as long as you stay: first +10% on the repair share, then 10% off part upgrades, then naming your mech (shown in the garage).
- **Going independent.** Once you're a Veteran, the offers include going independent: your own outfit in the league you're in, with no team cut and no services, a season at a time. You hire two pilots for each match (Easy, Normal or Hard, at a fee per match that rises with the league), picked on the next-match card.

**Teammates.** Your two teammates are pilots with a personality, shown in the garage under the next match with what they have to say before and after matches.
- **Personalities:**
  - A **cocky ace** flies boldly, without holding back to save their mech.
  - A **steady veteran** covers you, and retires after six seasons.
  - A **nervous rookie** starts a level below the team.
- **Growth.** After a season with at least half the league matches won, each teammate grows a level (up to one above the team's), and the rookie always does.
- **Chemistry.** Playing together builds chemistry: 6 for a win, 2 for a loss, up to 100. At 50 a teammate aims 5% quicker in matches, and at 80 they aim 10% quicker with 5% tighter spread.
- **Leaving.** At the end of a season a teammate may leave for another team, where you may meet them, or retire. A new pilot takes the seat. Joining a new team brings its pilots, and chemistry starts over.
- **Orders.** Teams with a **tactics coach** let you give each teammate an order before a match: attack, defend the start, support me (the default) or follow me. With any team, the voice menu and the number keys give orders over the radio during the match: **1** follow me, **2** flank the enemy you're aiming at, **3** attack it (with nobody in your sights, weapons free) and **4** hold where you are. Each teammate answers in their own words, and may refuse an order their personality doesn't like: less often the better your chemistry, and half as often with a tactics coach. The keys can be changed in Options.

**Events and goals.** After about a third of league matches, something comes up before the next one, shown in the garage:
- **Injury:** a teammate is out for one to three matches, and a stand-in flies instead.
- **Sponsor challenge:** win the next match without a part destroyed for half a win's prize; failing costs a little trust.
- **Owner short of money:** let the team take 20% more of the next prize (+10 trust), do without team repairs until the next match (+5), or say no (-10).
- **Black market:** a dealer offers a gun from a league or two up at 60% of the shop price. You can't sell it, and the team loses 10 trust.
- **Weather:** night or thick fog for the next match.
- **Press day:** humble earns trust, confident earns rank points, quiet changes nothing.

An event you don't answer lapses at the next match.

The first three seasons have **season goals**: promotion (a bonus of one and a half wins' prizes), then beating your league's strongest team (a sponsor's bonus of a win's prize), then a bigger team's offer to buy you out. The garage also lists the **career goals**: win the Championship, max every part upgrade, and reach Legend.

**Generated guns.** After every match you finish you find guns: two for a win, one for a loss, three for the league title. The shop's gun market also sells six, with their exact stats, and restocks after each match. Each gun is made of a type, a maker (with its own trick), a rarity, a level, parts and perhaps an element, and is named from them. Fit them in either gun slot on the loadout page. Your locker holds 30. They're for story mode only.

**Pilots have careers too.** Every computer pilot in every league has six attributes (aim, reactions, combat smarts, awareness, teamwork and nerve), a fighting style, form and a record. Winning and playing well sharpens them, and losing runs wear them down. Every team has a manager, yours included: after 4 losses in a row the manager may drop the pilot costing them games and sign a free agent. **All pilots** in the garage lists everyone in your league, with the news and the free agents.

The career is saved on your PC (`career.json` in the game's user folder, so it works in the browser version too) and kept apart from online play: story matches don't count in your player stats, and don't use your online loadouts, inventory or upgrades. **Retire** in the garage deletes the career (it asks twice). Still to come: more mechs (hangar bays and second-hand mechs) (see the Story Mode design doc).

### Map editor

**Map editor** at the foot of the main menu builds maps from blocks on a grid, like a racing game's track editor (`scripts/ui/map_editor.gd`, `scripts/world/block_map.gd`). Pick a block from the palette at the bottom (Cover, Structure, Industrial, Decor, Spawns) and it follows the mouse as a ghost, green where it fits and red where it does not.

- Left click places it; hold and drag to paint a row. **R** turns it a quarter turn (Shift+R the other way), **Q** / **E** (or Page Down / Page Up) move down or up a layer of 4 m, **X** is the eraser and **F** picks up the kind, turn and layer of the block under the mouse.
- **Mirror** (**M**, on by default) places every block again at the other end of the map, turned to match, so both teams get the same ground. Spawn pads swap ends: put down a north pad and the south one appears opposite.
- Right drag orbits the camera, middle drag or **WASD** pans (Shift for faster), the wheel zooms. **Ctrl+Z** / **Ctrl+Y** undo and redo, **Ctrl+S** saves.
- **New** makes a square walled map or a round one under a glass dome, 32 to 80 cells of 8 m across. **Open** lists your maps (and deletes them). **Test** saves the map and plays it at once against a computer pilot; leaving the match comes back to the editor.

A map needs a north and a south spawn pad with nothing standing on them before it can be played. Maps are saved as JSON in the `maps` folder of the game's user folder (on Windows `%APPDATA%\Godot\app_userdata\Animal Mech Combat Game\maps`; the editor shows the full path when it saves), with ids starting `custom_`, and show up in the main menu's map list for practice and hosting. A server playing one of your maps sends it to everyone who joins, so they do not need it themselves. Computer pilots walk the floor and go round anything in the way; they do not climb ramps onto decks yet.

### HOTAS

Flight sticks, throttles and rudder pedals work alongside the keyboard, mouse and gamepad (`scripts/core/hotas.gd`), including a stick and throttle that are separate devices. A device whose name sounds like one (Thrustmaster, Logitech/Saitek X52/X56, VKB, Virpil, WinWing...) or that SDL doesn't know as a gamepad counts as HOTAS; **Options > HOTAS** lists every plugged-in controller and lets you mark each as HOTAS or gamepad. While a HOTAS is plugged in, gamepad bindings only listen to gamepads, so the stick doesn't also drive as a gamepad would.

- **Throttle** sets the speed and stays where you leave it. *Forward only* (the default): lever back stops, forward is full speed, and reversing is a button. *Centre stop*: the middle stops and pulling back reverses. Flying as a jet it sets the speed from idle (back) to full (forward).
- **Stick** aims the guns (pull back to aim up); **twist** or rudder pedals turn the legs (with Halo handling they strafe, as A and D do). Flying as a jet the stick banks and pitches instead. In VR the headset aims, so the stick turns.
- Optional axes: strafe, climb, and a second aim axis (a mini-stick on the throttle, which also aims while flying as a jet).
- **Buttons** default to: 1 trigger, primary; 2 secondary; 3 melee; 4 equipment; 5 jump/climb; 6 descend; 7 sprint; 8 Air Bomb; 9 toggle view; 10 centre aim. Reverse, free look and the voice menu have no default.
- To rebind, select an axis or button on the HOTAS tab and move or press it. The way the prompt asks you to move an axis reads as positive, so inversion is set for you. Live bars show where each axis sits. The tab also has a dead zone (5% by default) and aim speed.

### VR

The game can be played in a PC VR headset through OpenXR (`scripts/vr/`): SteamVR, Oculus/Meta Link, Windows Mixed Reality or any other OpenXR runtime. Flat play is unchanged; VR only starts when asked for.

- **Starting it:** use the **(VR)** Start-menu or desktop shortcut the installer makes, or **Options > VR > Restart in VR**, or run the exe with `--xr-mode on --rendering-driver vulkan`. Have the headset's runtime (e.g. SteamVR) running first. **Leave VR** on the same tab restarts flat.
- **In the menus** you stand in a dim room facing a big screen showing the game. Point at it with a controller and pull the trigger to click; the thumbstick scrolls.
- **Piloting** you sit in the mech's cockpit at life size, with the HUD floating in front below eye level and a ring where your shots will land. The menu button on the left controller pauses (and brings the screen up close to point at); **Y** re-centres the view.
- **Controls** (Options > VR > Controls):
  - *Motion controllers*: left stick drives and strafes, right stick turns and climbs/dives. Left trigger fires the primary, right trigger the secondary, right grip melee, left grip sprint, **A** jumps, **B** uses equipment, **X** drops a bomb.
  - *Usual controls*: the controllers only point and aim; drive with the keyboard and mouse or a gamepad as normal.
  - *Cockpit levers*: grab the throttle by your left hand with the grip and push it forward or pull it back (it stays where you leave it, with a stop notch in the middle); grab the joystick by your right hand to turn and climb/dive (it springs back when let go). The left stick strafes; the triggers and buttons are as for motion controllers.
- **Aim** (Options > VR > Aim): where you look, or where your right hand points.
- **Comfort vignette** (on by default) darkens the edges of the view while the mech turns or speeds up fast.

### Options

**Options** on the main menu opens Visuals, Controls, HOTAS, Audio, Gameplay and VR tabs (`scripts/ui/options_menu.gd`). Changes wait in a draft until **Apply settings** (Cancel throws them away, **Reset tab to defaults** restores one tab). Display changes ask you to keep them and go back on their own after 10 seconds. Settings are saved to `settings.json` in the game's user folder (`scripts/core/settings.gd`). Working today: display mode, resolution, V-sync, frame rate limit, FPS counter, graphics quality (Low: no shadows, Medium: two shadow cascades, High: four, plus 2x anti-aliasing), mouse sensitivity, invert Y, key and mouse rebinding, volume buses, output device, mute when unfocused, HUD scale, HUD as plain text (health and weapons as text lists instead of pictures), sprint hold/toggle, ground and flying mech handling. Saved but not used yet: motion blur, subtitles, camera shake, damage numbers and colour vision.
