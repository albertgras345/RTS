# RTS Game

Top-down 2D multiplayer RTS made with Godot 4.8.

The current build is a networked prototype. Each player starts with 8 workers and 5 troops, next to trees, rocks, berry bushes and metal veins, and no buildings. Select workers to see their command card at the bottom right (everything is free for now) to place a lumber camp, quarry, mine, food gatherer, storage, house, barracks or stable; selected workers build it block by block. Buildings are walled enclosures (wall blocks and a door): your units go in and out through your door, enemies have to break the door or a wall first. Workers gather and carry the goods into the matching camp; soldiers fight. The top bar shows what is in your storage; goods in camps don't count until a cart brings them there. A cart appears in each storage 2 s after it is finished and hauls from your camps on its own. A finished house gives 2 villagers 4 s later; when one of them dies, the house replaces it 15 s later (the 8 starting villagers are not replaced). A finished barracks trains 5 troops 4 s later, with no equipment yet; each one that dies is replaced 10 s later. A finished stable breeds a horse every 8 s, up to 5 riderless ones; select a troop and right-click a horse to mount it (it then moves 1.5x faster). Buildings stop working with half their blocks down and are destroyed with 80% down; unfinished ones can be attacked too. Goods in a removed or destroyed storage or camp drop on the ground, and any cart can fetch them (right-click the pile). A storage replaces its dead cart after 5 s. Workers and troops have separate caps: workers 8 plus 2 per house, troops 5 plus 5 per barracks (carts and horses don't count); houses and barracks only make units below their cap, so a barracks can't use up room a dead villager left. You can't build on enemy units or resources; your own units step aside. The map is 1920 x 1080 and the camera starts on your units.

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
| Right click (enemy wall or door) | Attack that block (doors are weaker) |
| Right click (camp, own or enemy) with a cart | Priority pickup (stealing needs a breach), then back to its loop |
| Right click (inside your storage, or a camp for that resource) | Workers drop what they carry now, then stay idle |
| Right click (a wall block of your unfinished or damaged building) | Workers build or repair it |
| Command card (bottom right): Q W E R / A S D F / Z X C V | Press what the selection can do. Workers: Q Economy, W Military (opens a category, then pick a building with the same keys), X Stop. Buildings: production, research, gear, carts, doors. Esc goes back one level |
| Pick a building on the card, then left click | Place it (Shift+click to place more, right click or Esc to cancel) |
| Q / E while placing | Turn the building (moves the door to another wall) |
| Esc (not placing) | Menu: Resume, Surrender (you lose, back to the main menu), Exit game |
| Left click one of your buildings | Select it |
| Left click a resource, animal, goods pile or enemy | Show what it is in the info panel (resources: amount left of their total) |
| C (building selected, unfinished) | Cancel it, even half built |
| Hold Delete for 1 s (building selected, finished) | Demolish it (goods inside drop on the ground; units it made stay) |
| Ctrl+1-9 | Save the selected units as a control group |
| 1-9 (Shift+1-9 adds) | Select that control group; press twice quickly to centre the camera on it |
| WASD / arrows | Pan camera (W A S D don't pan while the command card has a button on that key; arrows always do) |
| Mouse wheel | Zoom |
