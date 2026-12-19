# Game design

Living document: the decisions so far. Update it when you decide something.

## Theme

Realistic medieval. No magic or fantasy creatures. Placeholder art is drawn in code until sprites exist.

## Construction

- Command card (bottom right, 4 x 3 grid, keys Q W E R / A S D F / Z X C V): workers get Economy and Military categories with the buildings; buildings get their production, research and gear choices. Esc goes back one level. **Everything is free for now**: buildings have reference prices (`scripts/economy/prices.gd`, shown in the build button tooltips) that are only charged when the debug menu's "Free buildings" is off. The price comes out of the stock (and the storages). The AI doesn't pay yet and cancelling doesn't refund.

| Building | Wood | Stone | Food | Metal |
|----------|------|-------|------|-------|
| Lumber camp | 50 | | | |
| Quarry | 50 | | | |
| Mine | 60 | 20 | | |
| Food gatherer | 40 | | | |
| Storage | 100 | 50 | | |
| House | 60 | 20 | | |
| Barracks | 120 | 80 | | 20 |
| Stable | 120 | 40 | 50 | |
| Church | 150 | 120 | | |
| Forge | 80 | 60 | | 30 |
| Stone wall | | 40 | | |
| Armoury | 80 | 40 | | |

## Debug menu (F1)

Debug builds only (the editor); the server refuses requests otherwise. Settings are shared by the whole match (`DebugSettings`): free buildings (buildings, carts and units; default off), free upgrades (church research; default off), no population cap, build/production timer scale (block building, houses, barracks, stable, carts), game speed (`Engine.time_scale` on every peer). Buttons: +100 / +1000 of each resource, finish my buildings, spawn 5 workers / 5 troops (sword, mail, shield) at the screen centre, reset settings.
- Buildings are prefabs (a fixed shape of blocks per type) placed pick-and-place on the grid. The ghost is green if it fits: inside the map, one free cell from other buildings, no resource inside.
- Placing creates a **blueprint**. Workers selected when you place it (or sent with right-click) build it **block by block** (0.5 s per block for one worker). Each block fills up and becomes solid when done, and anyone standing in it is moved out. The same order repairs damaged or broken blocks.
- When a camp is finished, the workers who built it start gathering that camp's resource.
- **Forced drop-off:** right-click inside your storage or a camp for that resource with workers selected. They drop what they carry, even a partial load, and then stand idle. (Clicking a wall block of your own building means build/repair.)
- A building only works once every block has stood (camps take goods, storage spawns its cart).
- **Players start with no buildings**, only 8 workers and 5 troops next to their resource clusters.

## Buildings

Buildings are **walled enclosures**, not solid blocks: a rectangle of wall blocks with one **door** (bottom wall, centre). *Implemented for the camp.*

- Your own units walk in and out through your door. Enemies can't pass a standing door.
- Every block has its own hp: wall 300, door 120. Any unit can attack an enemy block (right-click it). A broken block is rubble that anyone can walk through.
- Once inside, enemies can kill whoever is in there and (with a cart, next PR) take whatever is stored.
- Units path around walls on a 24 px grid (`NavGrid`, AStarGrid2D per player because doors are per-owner).
- **Info panel:** click one of your buildings to see, at the bottom of the screen, its hp and blocks standing, whether it works, what it stores, and its timers: each house/barracks slot (unit out, seconds to the next one, or waiting for repair or population cap), the storage's next cart, the stable's next horse and riderless horses. Only your own buildings can be selected.

## Stone walls and keeps

- **Stone wall** (build menu): press where it starts and drag; it runs straight along the longer axis, made of **2 x 2 blocks** (1 to 12 blocks long). Walls snap to a 2-cell block grid so the blocks of walls that meet line up. Each block is one piece with 1200 hp (building walls: 300 per cell): its 4 cells rise together when built (so the last block of a ring can be finished from outside), take every hit together and fall together.
- **Selected block by block**: clicking a wall selects the block under the cursor. The info panel shows that block and the command card has its Door button; C (unfinished) or holding Delete removes only that block, and what is left on either side becomes a wall of its own.
- Your stone walls may touch each other (other buildings still need a free cell). A drag that starts or ends on one of your walls is shortened to join it.
- **Keep**: when your finished stone walls close an area (at least 4 cells inside), it becomes a keep, labelled "Keep", with a floor (placeholder: a plain muted colour picked from where the keep is, the same on every peer). Any building can be built inside. It stays a keep while breached; removing a wall or a block opens it.
- **Keep door**: click a block of a keep wall, then "Door" in the menu at the bottom. That whole 2 x 2 block becomes a door, drawn as the regular building door scaled up: your units pass, enemies must break it. A door block has 600 hp. A wall can have several doors.

## Costs

Everything is paid for (`Prices`), out of the player's **stock**: what has reached a storage, plus the **starting stock** every player begins with (wood 400, stone 150, food 200, metal 60). The starting stock sits in no building, so it can't be stolen or lost; spending takes goods out of the storages first.

- **Buildings** are paid when the blueprint is placed (`Game.buy_building`, used by players and the AI). Cancelling gives nothing back. Stone walls cost 20 stone **per block**.
- **Units** are paid when they come out: villager 10 wood + 30 food, troop 15 wood + 40 food + 5 metal (naked: gear is forged), horse 40 food. A slot that can't be paid waits ("waiting: population cap or goods") and tries again every second.
- **Carts**: each storage's first cart is free; extra carts cost 60 wood + 20 food.
- **Research** costs its topic's price when it starts (table under Research).
- The debug menu's "Free buildings" (buildings, carts, units) and "Free upgrades" (research) switch prices off for testing.

Balance intent: the starting stock pays for the four camps and the first storage with a little to spare, so the opening is a choice of order, not a wait. Units cost food, so a food camp (or a tannery) is what keeps an army coming; metal gates troops only lightly and gear heavily.

| Building | Wood | Stone | Food | Metal |
|----------|------|-------|------|-------|
| Lumber camp, quarry | 50 | | | |
| Mine | 60 | 20 | | |
| Food gatherer | 40 | | | |
| Storage | 100 | 50 | | |
| House | 60 | 20 | | |
| Barracks | 120 | 80 | | 20 |
| Stable | 120 | 40 | 50 | |
| Church | 150 | 120 | | |
| Forge | 80 | 60 | | 30 |
| Armoury | 80 | 40 | | |
| Tannery | 70 | 20 | | |
| Stone wall (per block) | | 20 | | |

## Economy (logistics chain)

1. **Workers** gather from resource nodes (trees -> wood, rocks -> stone, berry bushes -> food, veins -> metal), carry up to 10 units at a time and drop them **inside** the nearest own camp **for that resource**: lumber camp (wood), quarry (stone), mine (metal), food gatherer (food). Players build them next to the resource clusters. Goods stay in the camp. *Implemented.*
2. **Storage + cart.** *Implemented.* 2 s after a storage is finished, a **cart** appears in its centre. It loops on its own: it picks the own finished camp holding the most, loads up to 40, drives into the storage and unloads. Only then do the goods count as stock (top bar). Right-click a camp with the cart selected for a **priority pickup**, own or enemy (stealing). After delivering it, the cart goes back to its loop. To steal, the cart has to get inside, so the enemy door or a wall must be broken first. Carts have 150 hp, can't fight and can be destroyed. Right-click your storage to send the cart home; a plain move order is followed, then it resumes the loop.
3. **Tannery** (carcasses). *Implemented.* With an own tannery, the cart takes turns between camps and the nearest carcass within 900 px of the tannery that no other cart is fetching; it loads the whole carcass and drops it in the tannery's queue (5 carcasses). Right-click a carcass with the cart selected to haul that one. The tannery drains the front carcass by 2 every second: a deer or boar gives 2 food, a wolf 1 food + 1 metal. The output sits in the tannery like in a camp until a cart takes it to the storage. Butchering a carcass with workers stays the quick option (all food, no metal); the tannery is slow but hands-off. A removed or destroyed tannery drops its queued carcasses on the ground.
4. From the warehouse, goods go to **production buildings**. The first one is the forge (below); refining (metal ore -> iron) is still to come.
5. **Forge and armoury.** *Implemented.* The forge makes **gear**: every weapon, armour and shield in Equipment is an item (`Gear`). Carts keep the forge stocked from their storage, up to 40 wood, 30 food and 80 metal (more if the chosen item needs twice that); what they take leaves the stock. It makes one item at a time out of those inputs and keeps up to 10 finished items until a cart takes them to the nearest **armoury** (new building, the size of the forge). The info panel shows what it is making, its inputs and its finished gear, and has a **Make** list: Auto, or one item. Auto makes, of the items it may and can afford, the one the barracks loadouts lack most (one per troop slot, minus what is in stock in the forge and armouries); if none lacks anything, the one with the fewest in stock. Only tier 1 can be made until research (church) unlocks more. A broken forge pauses.
   - Idle carts take turns between four jobs: camps -> storage, storage -> forge, forge -> armoury, and carcasses -> tannery (when there is one). Gear has its own room in a cart (10 items) and always goes to an armoury.
   - Gear can be stolen like goods: right-click an enemy armoury (or any forge) with a cart once you are inside. A removed or destroyed forge or armoury drops its gear (and the forge its inputs) as a pile any cart can take.

| Item | Tier | Wood | Food | Metal | Time |
|------|------|------|------|-------|------|
| Axe | 1 | 10 | | 10 | 8 s |
| Spear | 1 | 15 | | 5 | 8 s |
| Bow | 1 | 20 | | | 8 s |
| Gambeson | 1 | | 15 | | 8 s |
| Hardened leather | 1 | | 20 | | 8 s |
| Sword | 2 | 5 | | 20 | 14 s |
| Mace | 2 | 5 | | 20 | 14 s |
| Crossbow | 2 | 20 | | 15 | 14 s |
| Mail | 2 | | | 30 | 14 s |
| Scale | 2 | | 5 | 35 | 14 s |
| Lamellar | 2 | 5 | 5 | 30 | 14 s |
| Round shield | 2 | 15 | | 5 | 14 s |
| Halberd | 3 | 10 | | 35 | 22 s |
| Brigandine | 3 | | 10 | 40 | 22 s |
| Half plate | 3 | | | 50 | 22 s |
| Full plate | 3 | | | 70 | 22 s |

Food stands in for cloth and leather for now. Times follow the debug timer scale.

**Troops fetch their gear.** Barracks troops still come out with nothing. Each barracks has a **Gear** setting in its info panel: weapon, armour, shield (a two-handed weapon and a shield can't go together). With one set, each new troop first walks into the nearest own armoury that has some of it, takes every piece it lacks that is there, hands back what that replaces, and then goes to the rally point. Troops that didn't get everything go back by themselves once an armoury has the rest, as long as their player hasn't given them an order. Right-clicking your armoury with barracks troops selected sends them for their barracks' gear too.

**Research (church).** *Implemented.* Gear tiers come in two tracks: weapons, and armour (shields go with armour). Tier 1 (axe, spear, bow, gambeson, hardened leather) can be forged from the start; the church unlocks the rest, one topic at a time, from its info panel. Only the next tier of a track is offered. A topic is paid when it starts (unless "Free upgrades" is on in the debug menu), pauses while the church is broken and is lost with the church. Two churches can research the two tracks at once.

| Topic | Unlocks | Wood | Food | Metal | Time |
|-------|---------|------|------|-------|------|
| Iron weapons | weapons tier 2 (sword, mace, crossbow) | 50 | 100 | 60 | 40 s |
| Steel weapons | weapons tier 3 (halberd) | 100 | 200 | 150 | 70 s |
| Mail and shields | armour tier 2 (mail, scale, lamellar, round shield) | 50 | 100 | 80 | 40 s |
| Plate armour | armour tier 3 (brigandine, half plate, full plate) | 100 | 200 | 200 | 70 s |

Carried goods are lost if a worker is given a different resource type. The HUD only counts what is in storage, never what sits in camps.

## Units

Two kinds: **troops** and **workers**. There are no fixed troop types: a troop is an individual you equip, and what it carries decides how it fights. Each troop is controlled individually (or in a selected group).

| | HP | Speed | Notes |
|--|----|-------|-------|
| Troop | 80 | 145 minus equipment weight | Attacks enemies within its weapon's aggro range when idle, fights back |
| Worker | 40 | 140 | 3 damage. No equipment. Never starts a fight, doesn't fight back |

### Equipment (troops only)

Three slots, no backpack: **weapon**, **armour**, **shield**. Damage types: **cutting**, **piercing**, **blunt**. A weapon has a damage value for each type it can deal; each hit uses the type that does the most against the target's armour: damage = max over the weapon's types of (weapon damage - armour protection), at least 1. Fractions carry over to the next hit (6.5 per hit is 6, 7, 6, 7...). Everything carried (armour + weapon + shield) slows walking: 1 px/s per point of weight (troops walk at 145).

| Tier | Weapon | Hands | Cutting | Piercing | Blunt | Reach | Every | Weight | Notes |
|------|--------|-------|---------|----------|-------|-------|-------|--------|-------|
| | Fists | 1 | - | - | 3 | 36 | 1.0 s | 0 | Recruits, workers |
| 1 | Axe | 2 | 12 | - | 10 | 52 | 1.3 s | 5 | |
| 1 | Spear | 2 | - | 13 | - | 70 | 1.1 s | 5 | |
| 1 | Bow | 2 | - | 9 | - | 170 | 1.0 s | 2 | Ranged |
| 2 | Sword | 1 | 12 | 7 | - | 46 | 0.8 s | 3 | |
| 2 | Mace | 1 | - | 6 | 15 | 40 | 1.1 s | 5 | |
| 2 | Crossbow | 2 | - | 16 | - | 220 | 1.5 s | 5 | Ranged |
| 3 | Halberd | 2 | 15 | 15 | - | 68 | 1.2 s | 8 | |

Damage per hit against some armours (no shield):

| Weapon | None | Gambeson | Mail | Full plate |
|--------|------|----------|------|------------|
| Axe | 12 | 8.5 | 6 | 2 |
| Spear | 13 | 11.5 | 9.5 | 3.5 |
| Bow | 9 | 7.5 | 5.5 | 1 |
| Sword | 12 | 8.5 | 5 | 2 |
| Mace | 15 | 11.5 | 11 | 6.5 |
| Crossbow | 16 | 14.5 | 12.5 | 6.5 |
| Halberd | 15 | 13.5 | 11.5 | 5.5 |

On horseback only one-handed weapons (shield allowed); a troop with a two-handed weapon can't mount. Provisional. No bonuses (e.g. spears against horses) yet.
Armour: protection is damage taken off each hit of that type. **Maneuverability** slows attacks, reloading included: a troop attacks at that % of its weapon's speed (full plate: a sword every 0.8 / 0.7 = 1.14 s). The cooldown keeps running while the troop moves, so moving never resets a reload.

| Tier | Armour | Cutting | Piercing | Blunt | Maneuverability | Weight |
|------|--------|---------|----------|-------|-----------------|--------|
| | None | 0 | 0 | 0 | 100 | 0 |
| 1 | Gambeson | 3.5 | 1.5 | 3.5 | 85 | 8 |
| 1 | Hardened leather | 2 | 3 | 1.5 | 100 | 5 |
| 2 | Mail | 7 | 3.5 | 4 | 85 | 14 |
| 2 | Scale | 6 | 5.5 | 5.5 | 65 | 19 |
| 2 | Lamellar | 5 | 7 | 7 | 75 | 16 |
| 3 | Brigandine | 8 | 7 | 6.5 | 90 | 21 |
| 3 | Half plate | 9 | 8 | 8 | 80 | 25 |
| 3 | Full plate | 10 | 9.5 | 8.5 | 70 | 32 |

**Shield** (needs a one-handed weapon, weight 5, more types and tiers to come): blocks 30% of the hits that come from the front (120 deg ahead of where the troop faces: what it fights, else where it walks), arrows included. A blocked cut or thrust does nothing; a blocked blunt hit still does 20%. Each block has a 10% chance of breaking the shield: the troop remembers it (`Unit.lost_shield`) and can get the same one back paying only for it (`Unit.restore_shield()`, to be offered as "recover shield" by production).

Each player starts with 8 workers and 5 troops (provisional, to try the weapons): sword + shield + mail, mace + shield + gambeson, spear + hardened leather, axe + gambeson, bow + hardened leather. Equipping in game (UI, and items coming from production) is still to do: the server API is `Unit.equip()`, `Unit.restore_shield()` and `Unit.can_mount()`.

### Unit designs

A **unit design** (`UnitPreset`) says what a troop carries in each slot: **main hand** (weapon), **off hand** (shield; a two-handed weapon takes both hands) and **armour**. Each has a name (up to 32 letters) and short notes (up to 200). No mount slot: horses come from a stable, and any troop with a one-handed weapon can mount one in the match (right click on the horse).

- Made in the **Unit designer** (main menu), before a match. Name and notes on top, then the troop drawn exactly as a match draws it (`Unit.draw_troop`, it changes as you equip it), then the slots as icons. Clicking a slot opens a bar with every item for it, with its tier. On the right: what the design needs (the highest tier among its items), its stats (damage, reach, attack speed, protection, weight, speed, whether it can ride) and its damage per hit against every armour.
- Saved on the player's own computer (`user://unit_presets.json`), items by name, so new items don't break old designs.
- Built-in designs (can be copied, not changed or deleted): Sword and shield, Spearman, Archer.
- Your **king** sits fixed above the designs: clicking him shows his looks (crown, metal, cape) instead of gear slots, and his name instead of a design name. See Winning and losing.
- Still to do (production): sending a player's designs to the server and equipping recruits from them, paying for the items.

## Movement

- Paths: see `NavGrid` under Buildings (walls and doors).
- A group sent somewhere forms up facing the way it travelled: melee in front, ranged behind, workers at the back. Units keep their left/right order so they don't cross.
- **Who pushes whom** (`Unit._separate`), loosely after RimWorld:
  - A walking unit passes through its allies, and nobody is shoved by an ally walking past. Allies that are standing push each other gently apart, so a group spreads out once it stops. A unit fighting (melee or shooting) is not pushed by allies.
  - Enemies block: a unit walking into an enemy stops at its edge or slides round it; the enemy it walks into doesn't move. So troops can hold a line or a gap.
  - Melee troops already close to their target stay at that distance instead of stepping back to their spot round it.
- Nearby checks (pushing apart, picking a target, spotting threats) use `UnitGrid`, units bucketed in 48 px squares and rebuilt once per physics frame, so they only look at units close by.

## Fauna (wild animals)

Realistic European wildlife, no fantasy beasts. Animals belong to nobody (`Animal.NEUTRAL`, owner 0), live round a home spot and are run by the server like any unit (`scripts/units/animal.gd`). *First version implemented.*

| Animal | HP | Walk / run | Bite | Group | Temper | Carcass food |
|--------|----|-----------|------|-------|--------|--------------|
| Deer | 35 | 60 / 185 | - | herd of 3-5 | Shy: runs from anyone within 130 px, and from whoever hits it, for at most 4 s at a time; then it stands still, tired, for 5 s | 100 |
| Boar | 70 | 55 / 150 | 10 piercing, every 1.2 s | 1-2 | Defensive: charges whoever hurts it | 150 |
| Wolf | 50 | 70 / 165 | 9 cutting, every 1.0 s | pack of 2-3 | Predator: attacks people within 150 px while in its territory (260 px round its den); the pack joins in; under 30% hp it runs | 60 (in a tannery: 30 food + 30 metal) |

- **Hunting**: right-click an animal to attack it, like an enemy unit. Bows suit deer, which outrun everything on foot. Troops never chase deer or boars on their own, but they do fight wolves (and any animal that is attacking) on sight. Workers can be ordered to attack too (3 damage).
- **Giving up**: a boar or wolf drops a chase once it or its target is more than 300 px from home, or after 6 s without reaching its target. It walks back and leaves people alone for 10 s (it still bites anyone right next to it).
- **Herds**: every member of a herd or pack grazes within 60 px of one shared home (the group's centre), so groups stay tight.
- **Carcass**: a dead animal leaves a carcass where it fell: a food resource workers gather like berries and take to a food gatherer, or that a cart hauls to a tannery (see Economy). It doesn't rot: it stays until gathered.
- **Where they live** (`scripts/game/fauna.gd`): placed once by the server at match start, point-symmetric like the map. Every animal starts on open ground, with no tree, bush or rock within 2 tiles, so never inside a forest or on a bush. Deer herds in clearings near woods and berries, boars at the edge of the woods, both at least 16 tiles from any base; wolf packs at least 22 tiles out, so towards the middle. A group starts packed round its centre tile. Per half map on 128 x 72: 3 deer herds, 2 boar groups, 1 wolf pack; bigger maps get more. None on the plain test map.
- Animals don't block building placement; one standing where a building goes is moved out. They can't pass anyone's doors.
- Debug menu (F1): spawn a deer herd, two boars or a wolf pack at the screen centre.
- Sprites seen from above, head up, turned to where the animal faces: `assets/sprites/units/deer|boar|wolf.png`; carcasses `assets/sprites/resources/<animal>_carcass.png`. Cut from `assets/sprites/source/fauna.png`. Minimap: small tan dots.
- Later: animals that don't come back once hunted out vs. slow respawn; horses or hunting dogs; wolves preying on deer and on undefended sheep/livestock; pelts or hides as a resource; a "hunter" worker job that kills and gathers by itself.

## AI

Two separate layers:

- **Strategic AI** (`scripts/ai/strategic_ai.gd`): a computer-controlled enemy *player*. It gives orders to its side like a human would and pays the same prices (`Game.buy_building`, `buy_cart`, `start_research`). "Play vs AI" in the lobby (or `-- --ai`) hosts a match against one. Every second:
  - **Build plan**: lumber camp, food gatherer, storage, quarry, mine, house, barracks, forge, armoury, house, tannery (only with game on the map), church, then more houses and barracks. One building at a time; it saves up for the next one. Up to 3 workers build it (taken from gatherers if none are idle). A camp whose resource has run out gets a new camp by the next cluster, away from wolves and enemies.
  - **Gatherers** are spread over the finished camps by weight (wood 4, stone 2, food 4, metal 2), boosted for what the next building lacks or what is low in stock and cut for what piles up. One gatherer a second moves towards those shares.
  - **Carts**: 2, plus one per 150 goods waiting in its camps (up to 6). Every second cart hauls only food and the fourth only metal, so the biggest heap doesn't starve the rest.
  - **Gear**: each barracks gets a loadout (even ones melee: spear, then sword, then halberd; odd ones bow, then crossbow; gambeson, then mail, then half plate; a round shield with one-handed weapons). The forge on Auto makes it. Its church researches iron weapons, mail, steel, plate in that order, keeping a small reserve.
  - **King**: stays at home with the 2 nearest troops as guards and walks away from enemies within 240 px. Enemies near the base or the king, and animals attacking its units, are attacked by the rest of the army.
  - **Attack**: after 120 s with at least 8 troops it marches on the enemy king (the win condition), fighting whatever is within 260 px on the way. Below half that it falls back to its rally point, 18 cells in front of its base. While food is short, up to 3 idle troops hunt game for the tannery.
- **Tactical AI** (`scripts/ai/tactical_ai.gd`): how each *troop* fights. Every troop has it, whether a human or the strategic AI owns it. Troops don't just walk straight at the nearest enemy:
  - **Target choice**: a troop that picks its own target prefers close, wounded enemies that few allies are already hitting; melee troops go for enemy archers first, workers last. It reconsiders every 0.5 s and only switches for a clearly better target. A target the player ordered is never changed.
  - **Surround**: melee troops on the same target spread round it (up to 70° apart) instead of piling up on one side, keeping their order round it. They never back off to do it: one already closer than its spot keeps that distance. Each keeps its spot until the fight changes (another target, or an attacker joins or leaves), so big fights don't jitter.
  - **Keep distance**: ranged troops shoot from where they stand if in range; while reloading they step back from melee enemies closer than 90 px.
  - Not yet: retreating when badly hurt, protecting weaker allies, using terrain.

## Winning and losing

- Each player starts with a **king** (sword, shield, mail, 200 hp, drawn with a crown) next to their troops. He doesn't count towards the troop cap and the strategic AI keeps him at home.
- **The king's look** (`KingLook`) is each player's choice, made at the top of the unit designer: crown (spiked, jewelled, circlet, helm), its metal (gold, silver, bronze, iron), a cape (none or six colours) and an optional name, shown in the unit panel instead of "King". Saved in `user://king.json`. When a match starts each client sends it to the server (`Game.request_king_look`, cleaned by `KingLook.from_dict`, only ever for the sender's own king), the host uses its own, and it replicates to everyone. Purely cosmetic: every king has the same gear and hp. The AI's king keeps the default look.
- A player **loses** when their king dies, when they surrender (Esc menu) or when they leave. Nothing of theirs is removed: their units stop where they stand and can't be ordered, and their buildings stop producing.
- When only one player is left, they **win** and the match **freezes** for everyone: units, buildings, piles and resources stay exactly as they were. Each player gets a "You won" / "You lost" window with **Return** (main menu) and **View map**, which closes the window so they can look round with the camera (WASD, wheel), with a small "Return to menu" button in the top-right corner. If the host returns to the menu, the others keep their frozen map.
- With 3 or more players, a defeated player sees "You lost" while the others play on.
- **Match stats** (`MatchStats`, server side): the result window shows the match time and a table with a column per player (yours first): units made (from houses, barracks, stables and carts), units lost, buildings built and lost (to damage), research done, wood/stone/food/metal gathered (what reached a storage) and goods spent. The server sends it with each player's result.
- **The AI plays for the king**: it guards its own king and, when it attacks, marches on the enemy king (see AI).

## Open questions

- Population cap, how new units are produced.
- Map: size, fog of war, terrain types.

## Maps

- **Grid**: nav cells are 12 px (`NavGrid.CELL`). Buildings are made of wall blocks of 2 x 2 cells (`Building.WALL_BLOCK`, so they look as before on a finer placement grid), stone wall blocks are 4 x 4 cells, and maps are drawn in tiles of 2 x 2 cells (`GameMap.TILE_CELLS`, 24 px).
- **Sizes** (all square): small 96 x 96 tiles (2304 x 2304 px), medium 192 x 192 (4 times the area, the default) and large 288 x 288 (9 times). The host picks map and size in the lobby ("Map: Random / Riverlands / Highlands", "Size: Small / Medium / Large"); quick testing: `-- --host --map=highlands --size=large --seed=123`. Bigger sizes scale the same template: bases keep their place relative to the map, and there are more forests, ridges, lakes, fords and resource spots. `NavGrid.map_size` holds the current size in cells. The map, size and seed are printed when a match starts, so a map can be replayed exactly.
- **Minimap**: square, flush in the bottom-right corner; buildings are squares, units are dots.
- **Method** (`scripts/game/game_map.gd`): one hand-made template per map, like Age of Empires random map scripts, with seeded randomness for the details. Each map is **point-symmetric** (the bottom half is the top half turned 180 degrees), so facing bases get the same ground and resources. A flood fill checks every base reaches the others; a map that fails is drawn again. Considered and not used: pure noise terrain (hard to keep fair and readable), wave function collapse and search-based generation (more work than two maps need).
- **Sync**: only the server picks the map id and seed. Each client gets the map id, size and seed when it joins and builds the same terrain itself (integer-only randomness). Resource nodes come through the usual spawner.
- **Terrain**: water and rock block units and buildings (NavGrid walls with owner 0); fords, dirt and dark grass are walkable. Bases (12 tiles around each start) are always clear of water and rock.
- **Riverlands**: west against east, a 4-cell river winds down the middle with 2 to 5 fords; thick woods on both banks (about 20% of the open ground), berry patches by the river, stone and metal rocks out in the open away from the bases.
- **Highlands**: rocky ridges with passes, small lakes, and a ring of rock around the centre (open north/south or east/west, sometimes both) holding a big metal rock and a big stone rock; stone outcrops lean against the ridges; fewer woods (about 12%).
- **Resource placement** (`scripts/game/map_resources.gd`, `MapResources`): templates only say what they want, how much and roughly where (an area, a preference such as near water or far from bases, a forest cover in percent); the placer finds the spots and grows the shapes, so a new map gets good resources from a few lines.
  - *Base kit*, the same for every base: a berry patch (6 to 7 bushes, 6-8 tiles out), a grove (16-22 trees), a stone rock (9-11 blocks) and a metal rock (8-10 blocks) at 9-11 tiles, each in its own direction, never within 5 tiles of the centre.
  - *Sites*: a few random candidates (in the area, or on a ring around a base); a candidate needs 70% free ground for its shape and must keep away from bases, other clusters (a free lane of 2-3 tiles) and the mirrors of both. The best score wins: free ground + a little randomness + the template's preference.
  - *Shapes*: a field of 1-3 random stretched, turned ellipses (lobes) plus coarse value noise; the shape grows from the lowest cell, always taking the lowest neighbouring cell, so it is connected, has the asked size and bends around water and rock; big shapes get one smoothing pass (fill notches, cut spurs). Forests: big lumpy blobs (45-110 trees on a small map, more on bigger maps) on dark grass, every inner tile a tree, 80% of the rim; groves 10-18; rocks rough boulders of 9-14 blocks; berries tight patches of 6-7.
  - Rocks stay a tile away from water, cliffs and fords, nothing goes on a ford, and the map check routes around rocks, so a rock never closes a pass or cuts a base off.
- **Resources on the map**: trees come packed in groves and forests. Stone and metal are **rocks**: several square blocks on touching cells (stone 60, metal 50 each). Blocks are solid, so units walk around a rock; a block breaks when mined out, opening its cell. Workers mine a rock from the outside in: one sent to an inner block takes the nearest exposed one. Each base gets the base kit above.
- Up to 4 bases per map: 0 vs 1 is the 2-player match (opposite corners), 2 and 3 are for more players. With fewer players, the empty bases' resources are free to take.
- Headless tests that start a match use a plain "Open" map (the old fixed bases, no obstacles), which `Game.map_choice` defaults to.
