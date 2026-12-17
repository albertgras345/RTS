# Game design

Living document: the decisions so far. Update it when you decide something.

## Theme

Realistic medieval. No magic or fantasy creatures. Placeholder art is drawn in code until sprites exist.

## Economy (logistics chain)

1. **Workers** gather from resource nodes (trees -> wood, rocks -> stone, berry bushes -> food, veins -> metal) and carry up to 10 units at a time to the nearest **stockpile** of their owner. *Implemented.*
2. **Carts** (later) haul from stockpiles to a central **warehouse**.
3. From the warehouse, goods go to **production buildings**: crafting, troop production, refining (e.g. metal ore -> iron). *Later.*

Resources are only counted once they reach a stockpile. Carried goods are lost if a worker is given a different resource type.

## Units

| Unit | HP | Damage | Notes |
|------|----|--------|-------|
| Soldier | 100 | 10 / 0.8 s, range 48 | Attacks enemies within 140 px when idle, fights back |
| Worker | 40 | 3 | Never starts a fight, doesn't fight back |
| Archer | 60 | 7 / 1.2 s, range 170 | Speed 125 (others 140). Attacks enemies within 210 px when idle, fights back. Shoots from where it stands |

Each player starts with 3 soldiers, 2 archers and 4 workers.

## Movement

- Units walk round trees, rocks, bushes, veins and stockpiles (grid A* built per order, then smoothed into straight legs). Open ground costs nothing: if the straight line is clear they just walk it.
- A group sent somewhere forms up facing the way it travelled: melee in front, ranged behind, workers at the back. Units keep their left/right order so they don't cross.

## Computer opponent

"Play vs AI" in the lobby (or `-- --ai`) hosts a match with one AI player. It runs only on the server and gives the same orders a player would. Every second: idle workers gather (spread over the resource types), the army defends if an enemy comes within 320 px of its base, waits at a rally point for the first 90 s, then hunts the nearest enemy. No production or retreating yet.

## Open questions

- Who owns which systems (see CLAUDE.md ownership table).
- Population cap, building placement, how new units are produced.
- Map: size, fog of war, terrain types.
