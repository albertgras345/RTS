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
- **Players start with no buildings**, only 8 workers and 3 soldiers next to their resource clusters.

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

| Unit | HP | Damage | Notes |
|------|----|--------|-------|
| Soldier | 100 | 10 / 0.8 s, range 48 | Attacks enemies within 140 px when idle, fights back |
| Worker | 40 | 3 | Never starts a fight, doesn't fight back |

## Open questions

- Who owns which systems (see CLAUDE.md ownership table).
- Building construction (placement, cost, who builds), and wall shapes per building type.
- Population cap, how new units are produced.
- Map: size, fog of war, terrain types.
