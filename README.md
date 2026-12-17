# RTS Game

Top-down 2D multiplayer RTS made with Godot 4.8.

The current build is a networked prototype. Each player starts with a stockpile, 4 workers, 3 soldiers and some trees, rocks, berry bushes and metal veins nearby. Workers gather wood, stone, food and metal and carry it to the stockpile; soldiers fight. The resource count is shown top left. The host's server decides everything, and the clients see the positions it sends.

## Setup (each PC, Windows)

1. **Godot 4.8 stable, standard build** (not .NET) from https://godotengine.org/download/windows/. Both players must use exactly the same version.
2. **Git for Windows** from https://git-scm.com/download/win (includes Git LFS). Then, once, in a terminal:
   ```
   git lfs install
   git config --global core.autocrlf false
   ```
3. **VS Code** with the **godot-tools** extension. In Godot: *Editor > Editor Settings > Text Editor > External*, turn on *Use External Editor* and set the path to `Code.exe`.
4. Clone the repo and open it in Godot (*Import*, pick `project.godot`):
   ```
   git clone https://github.com/albertgras345/RTS.git
   ```
5. **Claude**: connect your own GitHub account to Claude and make sure the Claude GitHub App can access this repo. `CLAUDE.md` holds the shared rules for both Claudes.
6. Optional art tools: Aseprite (paid) or LibreSprite (free) for sprites. Maps use Godot's TileMapLayer.

## Playing together

- **Same PC:** *Debug > Customize Run Instances*, 2 instances, arguments `-- --host` and `-- --join`.
- **Same network:** the host clicks *Host*, the other player types the host's local IP (`ipconfig`) and clicks *Join*.
- **Over the internet:** easiest is **Tailscale** (free): both install it, sign in to the same tailnet (or share the host's machine), and join using the host's `100.x.x.x` address. Alternative: forward UDP port **7777** on the host's router.
- Windows Firewall will ask to allow Godot the first time you host: allow it on private networks.
- **Alone:** click *Play vs AI* (or run with `-- --ai`) to play against the computer.

## Controls

| Input | Action |
|-------|--------|
| Left click / drag | Select your units (Shift adds to the selection) |
| Right click (ground) | Move selected units |
| Right click (enemy) | Attack that unit |
| Right click (tree, rock, bush, metal vein) | Workers gather it; others walk there |
| Right click (your stockpile) | Workers drop what they carry |
| WASD / arrows | Pan camera |
| Mouse wheel | Zoom |
