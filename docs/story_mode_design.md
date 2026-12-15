# Story Mode — Ideas

> A copy of the "Story Mode — Ideas" Claude Doc (in the Animal Mech Combat Game project on claude.ai), exported 11 December 2026. Edit either, then copy across so the two agree.

Dec 8, 2026 · @Jackson

## The pitch and the core loop

You are a rookie pilot who signs with a three-pilot mech team, fights 3v3 matches against other teams, and works up from the bottom league to the championship. Your mech starts as a basic starter and grows match by match through credits you earn and the team's support. Your contract runs for a set number of seasons (the in-game "years", 10 matches each), and when it ends you choose whether to re-sign, move to a better team, or go independent.

Story mode is single-player, with AI teammates, and its progress is kept separate from online play: nothing earned in it carries over, so online stays fair. Co-op with friends as teammates may come later.

The loop between matches:

1. **Hub (team garage):** check the schedule, read messages, repair and refit the mech, buy unlocks.
2. **Pre-match:** see the opponent team, the map and the prize; pick the loadout; give your two teammates their roles.
3. **Match:** a 3v3 best-of-N on the existing maps and rules, against AI teams.
4. **Payout:** prize money, then the team's cut per the contract, then repair bills. Your rank, the team's standing and your reputation change.
5. **Between matches:** events, offers, sponsor deals, rivalries; then the next fixture.

**Currency:** Credits (CR). One currency keeps it readable; reputation and team trust (below) are separate meters that gate things money can't buy.

## Leagues, ranks and prize money

There are four leagues. A season (one contract year) is 10 matches, plus playoffs for the top four. The top two teams go up a league and the bottom two drop down. Prize money and AI skill rise with each league, so early wins pay little and later ones pay a lot.

| League | AI skill (existing bot levels) | Prize per win | Prize per loss | Teams |
| --- | --- | --- | --- | --- |
| Scrap League | easy | 1,000 CR | 250 CR | 8 |
| Regional Circuit | normal | 3,000 CR | 600 CR | 8 |
| Pro Division | hard | 8,000 CR | 1,500 CR | 8 |
| Championship | hard + upgraded enemy mechs | 20,000 CR | 4,000 CR | 6 |

The figures are starting points for tuning.

Ideas to make the leagues feel alive:

- **Named AI teams** with a colour scheme, a favourite mech and a play style: brawlers that rush, snipers that hold high ground, a Pterodactyl air wing.
- **Pilot rank** (Rookie → Veteran → Ace → Legend) from your own results, separate from the team's league. A high rank brings better contract offers even from a low-league team.
- **Rivals:** a team or pilot that beats you twice becomes a rival, and beating them later pays a bonus.
- **Match types** beyond standard: exhibition matches (low prize, no ranking risk, good for testing builds), cup knockouts (one loss and you're out, big prize) and sponsor challenges ("win using only the machine gun").
- **Bonuses on top of the prize:** most kills, best accuracy, flawless round and comeback win, each a small bonus that rewards good play even in a loss.

## The contract

The contract is the core trade-off: a bigger team cut buys more support, and a smaller cut means more money but more of your own costs. Each contract runs 1 to 3 seasons. When it ends you can re-sign on new terms, move to another team that wants you, or go independent.

**Terms every contract has:**

| Term | What it does | Example range |
| --- | --- | --- |
| Length | Seasons until it expires | 1–3 seasons |
| Team cut | % of every prize that goes to the team | 10–50% |
| Signing bonus | One-off credits when you sign | 0–10,000 CR |
| Services included | Which team perks you get free, discounted or not at all (next sections) | e.g. free repairs, 25% off unlocks |
| Performance clause | A target such as top-4 finish or 60% wins; missing it lets the team cut you early or lower your terms | optional |
| Buyout fee | What it costs you to leave early | 2–5× the signing bonus |

**How offers vary:** a top-league team takes a high cut but gives full repairs, the best mechanics and Championship prize money. A scrappy low-league team takes a small cut and gives little support, but you keep most of the money. A team on a losing run might offer a big signing bonus to land a rising pilot.

On top of that, the better you fit a team's mech requirement and role need, the lower its cut (see Team themes and roles).

**Contract ideas that make it a story:**

- **Rookie contract:** your first deal is fixed, 3 seasons at a 40% cut with free basic repairs. It's a fair start, but you'll want out of it by the end.
- **Renegotiation:** after a strong season you can ask for a lower cut mid-contract; it succeeds if team trust is high, and lowers trust if it fails.
- **Poaching:** better teams send offers when your pilot rank rises. Accepting one means paying the buyout, and your old team becomes a rival.
- **Loyalty bonus:** re-signing with the same team raises trust and unlocks loyalty-only perks such as a custom paint shop or a named mech.
- **Free agency:** going independent means a 0% cut, but you pay full price for everything, have no teammates of your own and hire pilots per match. It's a late-game option for confident players.
- **Clause surprises:** a sponsor clause (you must use their weapon), an image clause (no losses to the rival team) or a no-trade clause.

**Safety net:** you can't lose your career. If a repair bill is bigger than your credits, the team fronts basic repairs and takes it back from later prizes. Standard ammo and your Mk I starter loadout are always free. If a team releases you, a Scrap League team always offers a contract. Losing costs money and time, never the save.

## Starter mech and upgrades

You pick one of the three existing mechs at the start, in a stripped-down "Mk I" version. Everything else is bought with credits: guns, equipment, perks and part upgrades. Purchases are gated by league, so the shop grows as you climb.

**Starter picks (Mk I):**

| Starter | Starts with | Plays like |
| --- | --- | --- |
| Lion | Machine Gun and Shotgun, Claw Strike built in, no equipment | Tough brawler, forgiving for new players |
| Velociraptor | Shotgun and Machine Gun, Jaw Bite built in, no equipment | Fast flanker, high risk and high reward |
| Pterodactyl | Two Machine Guns, Talon Strike built in, no equipment | Flyer, hard to master and great once mastered |

**Part upgrades:** each mech has five upgrade tracks with three to five levels, and every level is visible on the mech (heavier plates, bigger thrusters).

- **Armour:** more health per part, so parts break later.
- **Actuators:** walk and sprint speed (lift and top speed for the Pterodactyl).
- **Servos:** turn rate and aim speed.
- **Reactor:** more boost or jump energy, faster recharge.
- **Fire control:** less spread and faster lock-on.

**Unlocking guns and gear:** the existing weapons, equipment and perks become a shop catalogue, released in waves by league.

| League | Unlocks for sale |
| --- | --- |
| Scrap League | Autocannon, Rocket Pod, Grenade Launcher; Armour Plating, Smoke Screen; Sprinter perk |
| Regional Circuit | Sniper Cannon, Lock-on Rockets, AA Gun; Flares, Booster, Ammo Crate; Hardened perk |
| Pro Division | Ion Cannon, Laser Rockets, Side Blades; Targeting Computer, Sniper Rifle; Sharpshooter perk |
| Championship | Energy Shield, Air Bomb; Silent Stride perk; Mk II chassis for each mech |

**Buying more mechs:** how many mechs you can own depends on the hangar bays your team has, and every extra mech has to be bought. A low-rank team has little space, so a second mech usually comes with promotion or a move to a bigger team.

| Team rank | Hangar bays for your mechs |
| --- | --- |
| Scrap League | 1 |
| Regional Circuit | 2 |
| Pro Division | 3 |
| Championship | 4 |

Mechs can only be kept in the team's hangar bays. If you move to a team with fewer bays, you have to sell the extra mechs first.

|  | Second-hand | New |
| --- | --- | --- |
| Price | 12,000–30,000 CR, depending on condition | About 60,000 CR |
| Condition | 40–90%: some parts damaged and need repairs before it's fit to fight | 100% |
| Comes with | Whatever its last pilot fitted: one or two weapons, sometimes equipment | Bare chassis, no weapons |
| Upgrades | May have some part upgrades already, or worn-out parts | None, but every upgrade track open |
| Extras | A history: old kill marks, a former team's paint, now and then an ex-champion's mech | Factory warranty: free repairs for its first season, and a choice of factory paint |

**Ideas for the mech market:**

- **Weekly listings:** the second-hand market refreshes every week with a few mechs, so a good deal won't wait.
- **Listed faults:** every second-hand listing shows the mech's faults before you buy, such as a weak leg actuator or a cracked torso plate, and the price reflects them. A faulty mech is a cheap project if you can afford the repairs.
- **Trade-ins:** trade an old mech against a new one for part of its value.
- **Team auctions:** when a team folds or upgrades, its mechs go up for auction.
- **Mk II and Mk III:** new mechs can be bought at a higher mark later on, for a higher price.

**Other upgrade ideas:**

- **Weapon mastery:** the existing weapon XP becomes mastery levels per gun (I to V), each giving a small bonus such as faster reload or a cosmetic barrel. Credits buy the gun; using it masters it.
- **Second and third mechs:** once you have the hangar space and a second mech (see Buying more mechs), choose which one to field each match, for example the Pterodactyl on open maps and the Lion on Crater Town.
- **Mk II and Mk III chassis:** a big late purchase that raises base stats and adds a slot.
- **Selling and trade-ins:** sell guns back at 50% so a bad purchase isn't permanent.

## Mech customisation

You can paint each part of the mech separately: head, torso, each leg, tail, wings and each gun. Each part has three paint slots (main, accent and trim), matching the three tones every mech is already built from. Today the game has a single paint colour, so this extends it rather than starting over.

**What you can change:**

| Option | What it does | How you get it |
| --- | --- | --- |
| Part paint | A colour per part and per slot (main, accent, trim) | Basic colours free; rarer colours bought or earned |
| Paint finishes | Matte, gloss, metallic, worn or scorched | Bought in the shop |
| Patterns | Stripes, camo, hazard bands, tiger stripes, applied per part | Bought, or rewards for season goals |
| Decals | Team logo, sponsor logos, pilot number, kill marks | Team and sponsor deals; kill marks earned in matches |
| Cosmetic parts | Alternative heads, manes, crests, tail tips, armour shapes with no stat change | Bought, or league rewards |
| Battle damage | Keep scorch marks and dents between matches for a veteran look, or repair them clean | Free toggle |
| Presets | Save several paint jobs and swap per match | Free |

**Ideas that tie it into story mode:**

- **Team colours:** some teams require their colours on certain parts, for example the torso in Crimson Circus red. Your own colours go on the rest.
- **Sponsor decals:** a sponsor deal puts their logo on a chosen part, and removing it breaks the deal.
- **Earned looks:** kill marks, a league trophy decal or a gold trim for winning the Championship show your history on the mech.
- **Paint shop perk:** teams with the paint shop perk give rare colours and finishes free or at a discount.
- **Garage view:** a turntable in the hub where you pick a part, see it highlighted and paint it live.

Custom paint stays in story mode like the rest of story progress; online mechs keep today's paint options.

## Team services and perks

Teams compete for you on what they offer, not just on the cut. Each team has a handful of services, each at a level (basic, good or elite), and your contract says which you get free, discounted or not at all. Damage carries over between matches, so repairs matter every week.

**Garage and mechanics**

| Perk | What it does |
| --- | --- |
| Repairs | Fixes damaged parts between matches. Basic fixes most damage; elite fixes everything and repairs mid-cup between rounds. |
| Rush repair | Fixes a destroyed part before the next match instead of making you sit one out. |
| Mechanic tuning | Small free stat tweaks such as +3% speed or a tighter spread, retuned each season. |
| Parts discount | 10–30% off part upgrades. |
| Prototype access | Try a gun one tier above your league for one match before buying it. |
| Salvage rights | Keep a share of parts from enemy mechs you destroy, sold as extra credits. |

**Ammo supply**

Teams supply your ammo every match, but which types they can get depends on the team's rank. Better teams have better suppliers, which is a reason to climb or to sign with a higher-ranked team. Ammo types the team doesn't supply can be bought per match from the shop at your own cost.

| Team rank | Ammo types supplied free |
| --- | --- |
| Scrap League | Standard |
| Regional Circuit | Standard, Tracer, High-explosive |
| Pro Division | Standard, Tracer, High-explosive, Armour-piercing, Incendiary, Flak |
| Championship | All of the above, plus EMP and Smart |

| Ammo type | Effect | Fits |
| --- | --- | --- |
| Standard | Normal damage | Every gun |
| Tracer | Shows the shot's path, slightly tighter spread | Machine gun, autocannon, AA gun |
| High-explosive | Small blast on impact, less damage to a single part | Autocannon, grenade launcher, rockets |
| Armour-piercing | More damage to armoured parts, less splash | Machine gun, autocannon, sniper cannon |
| Incendiary | Sets parts burning for a few seconds | Machine gun, shotgun, grenade launcher |
| Flak | Bursts near flyers, made for hitting Pterodactyls | AA gun, autocannon |
| EMP | Briefly drains the target's boost and jams lock-ons | Grenade launcher, ion cannon |
| Smart | Rockets steer harder toward the target | Rocket pod, lock-on rockets, laser rockets |

Special ammo is story-mode only; online play keeps standard ammo. Built in version 0.40.2 (0.40.1: paint picker crash fixed, shots share one mesh with no shadows, sounds capped; 0.40.2: no mech-choice prompt between story rounds, F3 frame-time breakdown; 0.40.3: game data files read once and cached, fixing the flyer-fight slowdown; 0.41.0: the user's map-editor Dome ships as a built-in map in the story-mode season rotation, and online play requires the exact same game version; 0.42.0: main menu in three equal sections (Story with a pilot drop-down and their mech shown still, side on, in its paint (0.42.1); 0.42.2: computer pilots route level by level on map-editor maps (ramps, decks, block tops; per-mech headroom), fire the Ion Cannon, and the editor offers Crater Town-size 228-cell maps, each pilot a separate career save; Test Range; Multiplayer, now holding Manage Mechs)) (all eight types; teams supply by league, the rest bought per match; computer teams load their league's best). Guns already have magazines and reserve ammo, so the change is the ammo type loaded. Teams may also cap how many loads of special ammo they supply each match.

**Money and business**

| Perk | What it does |
| --- | --- |
| Sponsor network | Sponsor deals pay a bonus per match in exchange for a challenge or showing their logo. |
| Win bonus pool | The team pays an extra bonus on every win on top of your share. |
| Insurance | Pays most of a big repair bill after a heavy loss. |
| Loans | An advance on future winnings for a big purchase, repaid from prizes. |
| Merch share | A small passive income that grows with your fame. |

**Combat support**

| Perk | What it does |
| --- | --- |
| Better teammates | Higher-skill AI pilots, which is the biggest single perk. |
| Scouting reports | See the opponent's mechs and loadouts before the match, so you can counter-build. |
| Map practice | Free practice on next week's map. |
| Tactics coach | Unlocks team orders for your teammates (next section). |
| Spare mech | A loaner if your own is too damaged to field. |

**Training and growth**

| Perk | What it does |
| --- | --- |
| Simulator | Training missions that pay a little XP and teach mechanics (aim, jump, flight). |
| Mastery boost | Faster weapon mastery. |
| Mentor | A veteran teammate who gives tips and story missions. |

**Lifestyle and image**

| Perk | What it does |
| --- | --- |
| Paint shop | Custom colours and decals (the existing paint system). |
| Media team | Fame grows faster, which brings better offers. |
| Fan base | A home map where you get a small advantage, such as an aim-assist crowd bonus. |

**Example teams in the Scrap League:**

- **Rustbucket Raiders:** 15% cut, no repairs, salvage rights. You keep the money but fix your own mech.
- **Ironhide Works:** 40% cut, good repairs and an armour discount. The safe choice, if you'll play Tank.
- **Skyline Cartel:** 30% cut, a sponsor network and scouting, but a performance clause and Pterodactyls only.

## Team themes and roles

Every team has a theme and an open roster spot with a need, so who wants you depends on what you pilot and how you build it. Any team can make you an offer, but the better you match what it wants, the bigger the share of the prize money you keep.

**Roles:** your mech and loadout give you a role, shown in the garage ("Your build reads as: Tank"). Each weapon, equipment item and perk carries a role tag, so the role comes from the build rather than a menu choice.

| Role | Job in a 3v3 | Builds that fit today |
| --- | --- | --- |
| Tank | Holds the front, draws fire, protects teammates | Lion with Armour Plating, Energy Shield, Hardened perk |
| Striker (DPS) | Deals most of the damage up close or mid range | Velociraptor with Shotgun or Autocannon, Sprinter perk |
| Marksman | Picks targets off from range and holds high ground | Any mech with Sniper Cannon or Sniper Rifle, Targeting Computer, Sharpshooter perk |
| Support | Shields, resupplies and blinds the enemy so teammates win fights | Smoke Screen, Ammo Crate, Flares, Lock-on Rockets |
| Air | Fights from above, spots targets and bombs | Pterodactyl with Air Bomb, Laser Rockets, Talon Strike |

**Fit sets the split:** a pilot who matches both the team's mech requirement and its need gets the best terms.

| Your fit | Team cut | Example on Ironhide Works (base cut 40%) |
| --- | --- | --- |
| Perfect fit: right mech and right role | Base cut − 15 points | 25% to the team, you keep 75% |
| Partial fit: right mech or right role | Base cut | 40% to the team, you keep 60% |
| No fit | Base cut + 10 points, and a trial match first | 50% to the team, you keep 50% |

Your fit is checked again when the contract is renewed. A pilot who re-specs into what the team wants can renegotiate a better split, and one who drifts away from it gets worse terms at renewal.

**Themed teams:**

| Team | Theme | Requirement | Current need | Signature perk |
| --- | --- | --- | --- | --- |
| Ironhide Works | Heavy-armour foundry | Ground mechs only | Tank | 30% off armour upgrades |
| Talon Pack | Raptor hunting pack | Velociraptors only | Striker | Pack speed: +5% speed near teammates |
| Skyline Cartel | Air racing outfit | Pterodactyls only | Air | Sponsor network |
| Longshot Collective | Long-range specialists | Must carry a sniper weapon | Marksman | Scouting reports |
| Mesa Wardens | Defensive militia, home map Mesa Basin | Any mech | Support | Elite repairs |
| Rustbucket Raiders | Scrapyard brawlers | Must carry a melee weapon | Striker | Salvage rights |
| Crimson Circus | Showmen chasing fame | Team paint and arcade rules in exhibitions | Any role | Media team |

**How needs drive the story:**

- **Needs change:** when a teammate leaves or retires, the team posts a new need. Mid-contract, the owner might ask you to switch from Striker to Tank and pay for the refit.
- **Role clause:** a contract can lock your role, and fielding a different one lowers team trust.
- **Trials:** a team whose need you don't quite fit can offer a one-match trial in a loaner mech of the right type.
- **Composition bonus:** a balanced team (Tank, Striker and Support) earns a small team-wide bonus, and themed teams get their own (an all-Raptor pack is faster together).
- **Role rank:** playing a role levels it up and unlocks role perks, such as damage reduction for a Tank guarding a teammate, or a resupply pulse for Support.
- **Opponents have themes too:** scouting shows an enemy team's roles, so you can counter-build, for example adding an AA Gun against Skyline Cartel.

## Teammates

Your two teammates are named AI pilots with their own mech, skill, personality and contract, and they're what makes a team feel like a team. They use the existing bot AI, with skill and style set per pilot.

- **Personalities:** a cocky ace who takes risky shots, a steady veteran who covers you, a nervous rookie who improves with you. Each has short lines before and after matches.
- **Chemistry:** playing well together raises chemistry, which gives small in-match bonuses such as quicker assists, shared targeting or covering fire. Losing a teammate to another team resets it.
- **Simple orders:** with the tactics coach perk, give each teammate a role before the match (attack, defend, support, follow me) and a few quick commands during it (focus my target, regroup).
- **Teammates grow too:** they gain skill over the seasons, and their mechs get upgraded with the team's money. A good season means better teammates next year.
- **Teammates move:** when their contracts end they can leave, retire or be replaced, and sometimes they turn up later on a rival team.
- **Captaincy:** later you can become team captain, who chooses the third pilot from a shortlist and sets the team's match roles.

## Events and season goals

There are no written story scenes. The story comes from the seasons themselves: results, standings, offers, rivals and events, shown as hub messages and short flavour text, like a sports-management game.

**Season goals across a first contract:**

1. **Season 1 — The rookie:** you join a struggling Scrap League team that needs a third pilot. The goal is promotion before the team runs out of money.
2. **Season 2 — The rival:** a rival team's ace pilot targets you. A sponsor offers money if you beat them, and the team owner wants a bigger cut.
3. **Season 3 — The offer:** a Pro Division team tries to buy out your contract. Do you stay loyal, or leave and turn your old team into a rival?

**Random events between matches:**

- A teammate is injured and a stand-in pilot takes their place.
- A sponsor offers a bonus for a challenge such as "win without taking a part loss".
- The team owner is short on money: take a lower prize share this week, or let repairs slip.
- A black-market dealer offers a prototype gun early, with a catch.
- Weather or map changes for the week, such as night or fog on Mesa Basin.
- A press day: pick a stance (humble, confident or quiet), which changes your fame or team trust.

**Long-term goals:**

- Win the Championship.
- Max every upgrade on one mech.
- Reach Legend pilot rank.
- Start your own team in New Game+, where you're the owner signing pilots. Only a pilot who has been on a Championship-winning team can do it.

## How it fits the current game

Most of the match side already exists. Story mode is mainly a new layer of menus, save data and data files around the practice match with bots.

| Already in the game | Used for |
| --- | --- |
| Practice matches with bots, 3v3 teams, best-of rounds | Every story match is a practice match against an AI team |
| Bot levels (easy, normal, hard) | League difficulty and teammate skill |
| The 3 mechs, 16 weapons, 8 equipment items, 4 perks | The starter picks and the shop catalogue |
| Weapon XP and levels | Weapon mastery |
| Paint and loadouts | Team colours and the garage |
| The local stats file | The model for a local career save (`user://career.json`), which also works in the browser version |
| Data-driven JSON for mechs and weapons | New data files for leagues, teams, contracts, perks and events, easy to tune |

**New pieces needed:** a career save, a hub or garage screen, a shop, part damage that carries between matches, part upgrade levels applied to mech stats, AI team definitions, contract and payout logic, an event system, and per-part paint in the garage.

**Suggested build order:**

1. **Career save and hub:** pick a starter, sign the rookie contract, play a league match, get paid. This alone is playable. Built in version 0.27.0.
2. **Shop and unlocks:** credits buy guns, equipment and perks, gated by league. Built in version 0.28.0.
3. **Leagues:** the season schedule, standings, promotion and relegation. Built in version 0.29.0; playoffs and every team moving between leagues in 0.30.0.
4. **Damage and repairs:** part damage carries over, and repairs cost money or come from team services. Built in version 0.31.0.
5. **Part upgrades:** the five upgrade tracks. Built in version 0.32.0 (stats and garage screen); the upgrades show on the mech since 0.39.0.
6. **Contracts and offers:** expiring contracts, rival offers, buyouts and team perks. Part 1 built in version 0.33.0: offers when a contract runs out, team profiles, fit-based cuts, pilot rank, roles and the first team services. Part 2 built in version 0.34.0: team trust, asking for a lower cut, performance clauses, poaching with buyouts and rivals. Clause surprises (sponsor, image, no-trade), loyalty perks and going independent followed in version 0.36.0, which finishes this step. Mech painting (body, trim and detail colours) and ally markers in place of red vs blue came in 0.35.0.
7. **Teammates and events (built in 0.37.0 and 0.38.0: personalities, growth, chemistry, moves, team orders; events between matches, season and career goals):** named pilots, chemistry, orders, random events and season goals. Per-part paint can slot in at any point, since it only touches how mechs are coloured.

## Decisions

**Decided:**

- Single-player only for now, with AI teammates; co-op may come later.
- One contract year is 10 matches.
- Story progress is separate from online play.
- Every league has the same rarity odds as the Scrap League (60/30/8.5/1.3/0.2); higher leagues give higher-level finds. Equipment and perks drop like guns (Gear), and epic and legendary guns have their own paint.
- No written story scenes; the story comes from seasons, offers and events.
- Mech customisation includes painting each part separately, and custom paint stays in story mode.
- Losing has a safety net: you can't go broke out of your career.
- Teams supply ammo, with the types limited by the team's rank. Special ammo is story-mode only.
- Teams let pilots who match what they want keep a larger share of the prize money, starting at −15 points of team cut for a perfect fit and +10 for no fit.
- How many mechs you can own depends on your team's hangar bays, which grow with team rank. Extra mechs are bought second-hand (cheaper, needs repairs, comes with some weapons) or new (very expensive). Mechs are only kept in team hangars, and second-hand faults show before you buy.
- Build in the suggested order, starting with the career save and hub.
- In the match: team orders on number keys (follow me, flank, attack my target, hold or defend), story mode only, with radio voice lines and teammates answering in their own voices. Speaking orders into the mic comes later. Teammates call out what they see unasked, and an announcer covers playoffs, cup finals and the Championship.
- Each team has a home arena where it plays half its matches, and maps made in the editor can be set to night, fog or storm.
- Pilots get an origin at creation (a small perk and a small flaw). Your other pilots turn up in each other's careers as AI rivals. The hub gets a career timeline, and retired pilots go into a hall of fame shared by all your careers.
- Not doing: pilot condition, the Dome as a finals venue, your own arenas in story mode, big-map events, ironman mode, a transfer window, tournament weekends, the all-star match, bounties, and charity or grudge matches.
- Next to build: team orders with voice lines, then teammate callouts.
- Forming your own team is a New Game+ feature, open only to a pilot who has been on a team that won the Championship. That pilot becomes the owner and signs the pilots.

**Still open:**

Nothing open right now.

## More story mode ideas

New ideas added on 11 December 2026, after the Dome, the pilot drop-down and the editor's Crater Town size went in. Decided the same day:

- **Kept:** team orders on keys with radio voice lines; speaking orders into the mic (later); teammate callouts; a cup announcer; home arenas; weather in the editor; your pilots meeting as rivals; pilot origins; the career timeline; the hall of fame.
- **Dropped:** pilot condition; the Dome as the big stage (it stays in the season rotation); your own arenas in story mode; big-map events; ironman pilots; the transfer window; tournament weekends; the all-star match; bounties; charity and grudge matches.
- **Build order:** team orders and voice lines first, then teammate callouts.

**In the match**

- **Team orders on keys, with radio voice lines (next to build).** Number keys give orders mid-match: follow me, flank, attack my target, and hold or defend. Your pilot calls the order over the radio and each teammate answers in their own voice, so a nervous rookie sounds different from a steady veteran. A teammate who disagrees can say so ("Too hot, holding here"), with chemistry deciding how often.
- **Speaking orders into the mic (later).** Say "flank left" and the order goes out. It's Windows-only through the system's speech recognition, so it would be an option alongside the keys.
- **Callouts from teammates.** Teammates report what they see without being asked: "Flyer high!", "Their tank's down a leg", "I'm hit, falling back". It gives the radio life even when you give no orders.
- **An announcer for cup finals.** A commentator voice for big matches only (playoffs, cup finals, the Championship), so they feel different from a league week.
- **Pilot condition.** Long fights and heavy hits tire your pilot. A tired pilot aims a little worse late in a match, and rest days between fixtures bring them back. A tight schedule makes that a real choice.

**Venues and maps**

- **The Dome as the big stage.** The Dome now joins the season rotation. It could also host every cup final and Championship playoff, with crowd noise, lights and a pre-match walk-out.
- **Home arenas.** Each team gets a home map where it plays half its matches. A team based at the Dome plays differently from one based at Crater Town, and scouting a new team's home map before you sign matters.
- **Your own arenas.** Maps you build in the map editor can host exhibition matches in story mode. In New Game+, as a team owner, one of them becomes your team's home ground.
- **Big-map events.** Crater Town-size editor maps suit special events: 6v6 all-star matches, or a capture-the-relay mode on a map too big to fight across head-on.
- **Night, fog and storm weeks** (already an event idea) could change the map's look in the editor too, so custom maps get weather.

**Pilots and careers**

- **Several pilots, one world.** Each pilot is their own career now. Your other pilots could turn up in each other's careers as AI rivals, flying their real mech and paint at their real league. Beating your own old pilot would be a story of its own.
- **Pilot origins.** A new pilot picks a background with a small perk and a small flaw: an ex-mechanic (cheaper repairs, slower to earn fame), a military washout (better aim, lower trust at first), a rich kid (a bigger start, teams take a higher cut).
- **Ironman pilots.** An optional hard mode: one save, no reloads, and a mech destroyed in a cup final is gone for good.
- **Career timeline.** A page in the hub showing every season at a glance: teams, finishes, trophies, rivals beaten and best matches. It's the story the game has told so far, in one place.
- **Hall of fame.** Retired pilots go into a hall of fame across all your careers, with their mech, paint and records.

**The season**

- **Transfer window.** Mid-season, a short window when teams can swap pilots. Offers and poaching happen here instead of at any time, so they feel like an event.
- **Tournament weekends.** A few times a season, a weekend cup away from the league: a knockout bracket at one venue, with a prize pot and no league points at stake.
- **All-star match.** Top pilots across the leagues are picked for a one-off exhibition. Being picked raises your fame, and you might fight beside a rival.
- **Bounties.** A sponsor or rival team puts a price on an enemy pilot. Taking them down in a match pays the bounty, and someone may put one on you too.
- **Charity and grudge matches.** Off-the-books matches with no prize, played for fame or team trust, or to settle a rivalry.
