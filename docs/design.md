# Game design

Living document: the decisions so far. Update it when you decide something.

## Theme

Realistic medieval. No magic or fantasy creatures. Placeholder art is drawn in code until sprites exist.

## Construction

- Build menu at the bottom: lumber camp, quarry, mine, food gatherer, storage. **Everything is free for now.**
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

## Economy (logistics chain)

1. **Workers** gather from resource nodes (trees -> wood, rocks -> stone, berry bushes -> food, veins -> metal), carry up to 10 units at a time and drop them **inside** the nearest own camp **for that resource**: lumber camp (wood), quarry (stone), mine (metal), food gatherer (food). Players build them next to the resource clusters. Goods stay in the camp. *Implemented.*
2. **Storage + cart.** *Implemented.* 2 s after a storage is finished, a **cart** appears in its centre. It loops on its own: it picks the own finished camp holding the most, loads up to 40, drives into the storage and unloads. Only then do the goods count as stock (top bar). Right-click a camp with the cart selected for a **priority pickup**, own or enemy (stealing). After delivering it, the cart goes back to its loop. To steal, the cart has to get inside, so the enemy door or a wall must be broken first. Carts have 150 hp, can't fight and can be destroyed. Right-click your storage to send the cart home; a plain move order is followed, then it resumes the loop.
3. From the warehouse, goods go to **production buildings**: crafting, troop production, refining (e.g. metal ore -> iron). *Later.*

Carried goods are lost if a worker is given a different resource type. The HUD only counts what is in storage, never what sits in camps.

## Units

Two kinds: **troops** and **workers**. There are no fixed troop types: a troop is an individual you equip, and what it carries decides how it fights. Each troop is controlled individually (or in a selected group).

| | HP | Speed | Notes |
|--|----|-------|-------|
| Troop | 80 | 145 minus equipment weight | Attacks enemies within its weapon's aggro range when idle, fights back |
| Worker | 40 | 140 | 3 damage. No equipment. Never starts a fight, doesn't fight back |

### Equipment (troops only)

Three slots, no backpack: **weapon**, **armour**, **shield**. Every weapon deals one damage type: **cutting**, **piercing** or **blunt**. Damage per hit = weapon damage - armour protection against that type - shield, at least 1. Fractions carry over to the next hit (6.5 per hit is 6, 7, 6, 7...).

| Weapon | Damage | Type | Every | Reach | Aggro | Notes |
|--------|--------|------|-------|-------|-------|-------|
| Fists | 3 | Blunt | 1.0 s | 36 | 140 | |
| Sword | 10 | Cutting | 0.8 s | 48 | 140 | |
| Spear | 12 | Piercing | 1.1 s | 64 | 150 | |
| Bow | 7 | Piercing | 1.2 s | 170 | 210 | Two-handed (no shield). Ranged |

Armour: protection is damage taken off each hit of that type. **Maneuverability** slows attacks: a troop attacks at that % of its weapon's speed (full plate: a sword every 0.8 / 0.7 = 1.14 s). **Weight** slows walking: 1 px/s per point (troops walk at 145).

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

| Shield | Defence vs melee | vs arrows | Weight |
|--------|------------------|-----------|--------|
| None | 0 | 0 | 0 |
| Round | 1 | 4 | 5 |

Each player starts with 8 workers and 5 troops: 2 sword + hardened leather + shield, 1 spear + hardened leather + shield, 1 bow + hardened leather, 1 bow without armour.Equipping in game (UI, and items coming from production) is still to do: the server API is `Unit.equip()`.

## Movement

- Paths: see `NavGrid` under Buildings (walls and doors).
- A group sent somewhere forms up facing the way it travelled: melee in front, ranged behind, workers at the back. Units keep their left/right order so they don't cross.

## AI

Two separate layers:

- **Strategic AI** (`scripts/ai/strategic_ai.gd`): a computer-controlled enemy *player*. It gives orders to its side like a human would. "Play vs AI" in the lobby (or `-- --ai`) hosts a match against one. Every second: it builds one thing at a time (a camp next to each resource cluster: wood, food, stone, metal; then a storage in its base) with up to 3 idle workers, sends the other idle workers to gather for its finished camps, defends if an enemy comes within 320 px of its base, waits at a rally point for the first 120 s, then hunts the nearest enemy. No troop production or retreating yet.
- **Tactical AI** (`scripts/ai/tactical_ai.gd`): how each *troop* fights. Every troop has it, whether a human or the strategic AI owns it. Troops don't just walk straight at the nearest enemy:
  - **Target choice**: a troop that picks its own target prefers close, wounded enemies that few allies are already hitting; melee troops go for enemy archers first, workers last. It reconsiders every 0.5 s and only switches for a clearly better target. A target the player ordered is never changed.
  - **Surround**: melee troops on the same target spread round it (up to 70° apart) instead of piling up on one side, keeping their order round it.
  - **Keep distance**: ranged troops shoot from where they stand if in range; while reloading they step back from melee enemies closer than 90 px.
  - Not yet: retreating when badly hurt, protecting weaker allies, using terrain.

## Open questions

- Population cap, how new units are produced.
- Map: size, fog of war, terrain types.
