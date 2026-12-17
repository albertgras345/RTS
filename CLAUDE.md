# CLAUDE.md

Rules for every Claude (and human) working in this repo. Two people work on it, each with their own Claude, so these conventions keep the work from colliding.

## Project

- Top-down 2D multiplayer RTS with sprites.
- Engine: **Godot 4.8 stable, standard build (GDScript)**. Not .NET/C#. Don't change `config/features` or upgrade the engine without both players agreeing.
- Renderer: GL Compatibility (runs on any PC, fine for 2D).

## Layout

```
scenes/            .tscn files, one folder per system (units/, ui/, maps/...)
scripts/           .gd files, mirroring scenes/
  network/         Network autoload (ENet connect/host/leave)
  game/            match logic, camera, selection, NavGrid pathfinding
  units/           unit behaviour (Unit base class, Worker, Cart)
  economy/         resources and stock
  buildings/       Building (walled enclosure) base class, Camp, Storage, BuildingTypes
  ui/              menus and HUD
assets/            sprites/, audio/, maps/, fonts/ (binary files go through Git LFS)
tests/             headless test scripts (see Testing)
docs/              design notes and decisions (read docs/design.md first)
```

## Networking model (don't break this)

- **Server-authoritative.** Peer 1 is the host and owns every unit. Only the server changes game state.
- Clients send *requests* via `@rpc("any_peer", ...)` functions that run on the server (`rpc_id(1, ...)`). The server **validates** each request (e.g. does the sender own this unit?) before acting.
- State reaches clients through `MultiplayerSynchronizer` (per-entity properties) and `MultiplayerSpawner` (creating/removing entities). Spawn entities only on the server, with `add_child(node, true)`.
- Any new gameplay code that mutates state must start with `if not multiplayer.is_server(): return`.
- Input, selection, camera and UI are local to each peer.

## Code style

- GDScript with static types everywhere (`var speed: float`, `-> void`). Tabs for indentation.
- `snake_case` for files, functions and variables; `PascalCase` for `class_name` and node names; `UPPER_SNAKE` for constants.
- One script per scene root; prefer signals over reaching up the tree with `get_parent()`.
- Keep `.tscn` edits minimal and tidy: they're text and both Claudes edit them, so merge conflicts there hurt. Prefer adding a new scene over growing `main.tscn`.
- Commit the `*.gd.uid` and `*.import` files that Godot generates. Never commit `.godot/`.
- Comments and UI text in English.

## Git workflow

- `main` is always playable. Never push directly to `main`.
- Branch per task: `albert/<topic>` or `<friend>/<topic>`, then open a PR and let the other person review it.
- Pull `main` before starting work, keep PRs small, and rebase or merge `main` in before asking for review.
- Sprites, audio and fonts are tracked by Git LFS (see `.gitattributes`). Check with `git lfs ls-files` if unsure.
- Never put secrets, tokens or personal IPs in the repo.

## Ownership (to avoid two Claudes editing the same files)

| Area | Owner |
|------|-------|
| Units, pathfinding, combat, AI | jag |
| Networking, lobby, UI/HUD, maps | albert |
| Economy, resources, buildings, construction, carts | albert |

One pathfinder only: `scripts/game/nav_grid.gd` (it knows walls and doors). Touching the other person's area is fine, but say so in the PR.

## Testing a change

1. Open the project in Godot 4.8 and run it (F5) to confirm it starts.
2. Multiplayer: **Debug > Customize Run Instances**, enable 2 instances; set the first one's arguments to `-- --host` and the second's to `-- --join` (or use the lobby buttons). Check both windows.
3. Headless check, for Claude without a GPU: `godot --headless --path . --import` must finish with no `SCRIPT ERROR`.
4. Tests live in `tests/`, one `SceneTree` script per system. Run each with `godot --headless --path . -s tests/<file>.gd`; it exits with code 1 on failure. Add a test when you add gameplay rules.
