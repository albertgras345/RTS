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

Two kinds: **troops** and **workers**. There are no fixed troop types: a troop is an individual you equip, and what it carries decides how it fights. Each troop is controlled individually (or in a selected group).

| | HP | Speed | Notes |
|--|----|-------|-------|
| Troop | 80 | 145 minus equipment weight | Attacks enemies within its weapon's aggro range when idle, fights back |
| Worker | 40 | 140 | 3 damage. No equipment. Never starts a fight, doesn't fight back |

### Equipment (troops only)

Three slots, no backpack: **weapon**, **armour**, **shield**. Damage per hit = weapon damage - defence, at least 1.

| Weapon | Damage | Every | Reach | Aggro | Notes |
|--------|--------|-------|-------|-------|-------|
| Fists | 3 | 1.0 s | 36 | 140 | |
| Sword | 10 | 0.8 s | 48 | 140 | |
| Spear | 12 | 1.1 s | 64 | 150 | |
| Bow | 7 | 1.2 s | 170 | 210 | Two-handed (no shield). Ranged |

| Armour | Defence | Weight |
|--------|---------|--------|
| None | 0 | 0 |
| Leather | 2 | 5 |
| Mail | 4 | 20 |

| Shield | Defence vs melee | vs arrows | Weight |
|--------|------------------|-----------|--------|
| None | 0 | 0 | 0 |
| Round | 1 | 4 | 5 |

Each player starts with 4 workers and 5 troops: 2 sword + leather + shield, 1 spear + leather + shield, 1 bow + leather, 1 bow without armour. Equipping in game (UI, and items coming from production) is still to do: the server API is `Unit.equip()`.

## Movement

- Units walk round trees, rocks, bushes, veins and stockpiles (grid A* built per order, then smoothed into straight legs). Open ground costs nothing: if the straight line is clear they just walk it.
- A group sent somewhere forms up facing the way it travelled: melee in front, ranged behind, workers at the back. Units keep their left/right order so they don't cross.

## AI

Two separate layers:

- **Strategic AI** (`scripts/ai/strategic_ai.gd`): a computer-controlled enemy *player*. It gives orders to its side like a human would. "Play vs AI" in the lobby (or `-- --ai`) hosts a match against one. Every second: idle workers gather (spread over the resource types), the army defends if an enemy comes within 320 px of its base, waits at a rally point for the first 90 s, then hunts the nearest enemy. No production or retreating yet.
- **Tactical AI** (`scripts/ai/tactical_ai.gd`): how each *troop* fights. Every troop has it, whether a human or the strategic AI owns it. Troops don't just walk straight at the nearest enemy:
  - **Target choice**: a troop that picks its own target prefers close, wounded enemies that few allies are already hitting; melee troops go for enemy archers first, workers last. It reconsiders every 0.5 s and only switches for a clearly better target. A target the player ordered is never changed.
  - **Surround**: melee troops on the same target spread round it (up to 70° apart) instead of piling up on one side, keeping their order round it.
  - **Keep distance**: ranged troops shoot from where they stand if in range; while reloading they step back from melee enemies closer than 90 px.
  - Not yet: retreating when badly hurt, protecting weaker allies, using terrain.

## Open questions

- Who owns which systems (see CLAUDE.md ownership table).
- Population cap, building placement, how new units are produced.
- Map: size, fog of war, terrain types.
