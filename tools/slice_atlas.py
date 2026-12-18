# Slices assets/sprites/source/atlas.png into assets/sprites/<folder>/<name>.png.
# Run: python3 tools/slice_atlas.py assets/sprites/source/atlas.png assets/sprites
# Needs numpy, pillow and scipy. Sprites with a blue team band also get a
# <name>_team.png (the band in grey, tinted in game) and lose the band in the body.
import sys, os
import numpy as np
from PIL import Image
from scipy import ndimage
src, out = sys.argv[1], sys.argv[2]
im = np.array(Image.open(src).convert('RGBA'))
a = im[:, :, 3]
lab, n = ndimage.label(a > 100)
objs = ndimage.find_objects(lab)
comps = []
for i, s in enumerate(objs):
    h = s[0].stop - s[0].start; w = s[1].stop - s[1].start
    if h * w < 200: continue
    comps.append((i + 1, s))
spec = [
 ('units', 'worker', 30, 54, True), ('units', 'swordsman', 158, 59, True), ('units', 'spearman', 272, 24, True),
 ('units', 'archer', 389, 59, True), ('units', 'troop', 504, 59, True), ('units', 'horse', 616, 44, False),
 ('units', 'rider', 726, 25, True), ('units', 'cart', 821, 82, False),
 ('resources', 'tree', 934, 44, False), ('resources', 'stone', 1082, 81, False), ('resources', 'ore', 1208, 85, False),
 ('resources', 'berry_bush', 1316, 82, False), ('resources', 'goods_pile', 1426, 82, False),
 ('tiles', 'wood_wall', 19, 265, False), ('tiles', 'wood_door', 151, 265, False), ('tiles', 'stone_wall', 266, 265, False),
 ('tiles', 'stone_wall_corner', 394, 264, False), ('tiles', 'stone_door', 525, 264, False), ('tiles', 'wood_floor', 661, 264, False),
 ('emblems', 'storage', 842, 239, False), ('emblems', 'lumber_camp', 980, 239, False), ('emblems', 'quarry', 1118, 239, False),
 ('emblems', 'mine', 1254, 238, False), ('emblems', 'food_gatherer', 1393, 239, False),
 ('emblems', 'house', 842, 356, False), ('emblems', 'barracks', 980, 357, False), ('emblems', 'stable', 1118, 356, False),
 ('emblems', 'church', 1254, 356, False), ('emblems', 'forge', 1393, 355, False),
 ('icons', 'wood', 57, 456, False), ('icons', 'stone', 176, 454, False), ('icons', 'food', 294, 455, False),
 ('icons', 'metal', 409, 466, False), ('icons', 'population', 521, 453, False),
 ('icons', 'sword', 51, 552, False), ('icons', 'spear', 167, 549, False), ('icons', 'bow', 293, 552, False),
 ('icons', 'shield', 415, 551, True), ('icons', 'armour', 530, 554, False),
 ('icons', 'horse', 39, 659, False), ('icons', 'build', 176, 658, False), ('icons', 'demolish', 300, 672, False),
 ('icons', 'door', 424, 665, False), ('icons', 'rally', 534, 658, True),
 ('terrain', 'grass', 832, 529, False), ('terrain', 'dirt', 1059, 529, False), ('terrain', 'dark_grass', 1287, 529, False),
 ('portraits', 'worker', 57, 820, True), ('portraits', 'swordsman', 221, 819, True), ('portraits', 'spearman', 386, 819, True),
 ('portraits', 'archer', 546, 823, True), ('portraits', 'cavalry', 752, 813, True),
]
assert len(spec) == len(comps), (len(spec), len(comps))
def find(x, y):
    for lid, s in comps:
        if abs(s[1].start - x) <= 2 and abs(s[0].start - y) <= 2: return lid, s
    raise SystemExit('no comp at %d,%d' % (x, y))
rgb = im[:, :, :3].astype(int)
r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
blue = (b > r + 25) & (b > g + 10) & (a > 0)
MAX = {'units': 96, 'resources': 96, 'tiles': 48, 'emblems': 64, 'icons': 64, 'terrain': 96, 'portraits': 128}
def save(arr, path, folder):
    img = Image.fromarray(arr)
    m = MAX[folder]
    k = 0.5 if folder in ('units', 'resources') else m / max(img.size)
    if k < 1:
        img = img.resize((max(1, round(img.size[0] * k)), max(1, round(img.size[1] * k))), Image.LANCZOS)
    img.save(path)

for folder, name, x, y, team in spec:
    lid, s = find(x, y)
    pad = 4
    y0, y1 = max(0, s[0].start - pad), min(im.shape[0], s[0].stop + pad)
    x0, x1 = max(0, s[1].start - pad), min(im.shape[1], s[1].stop + pad)
    crop = im[y0:y1, x0:x1].copy()
    # Keep only this sprite (its component, grown by the pad, drops the glow and neighbours).
    own = ndimage.binary_dilation(lab[y0:y1, x0:x1] == lid, iterations=3)
    alpha = crop[:, :, 3].astype(int)
    alpha[~own] = 0
    alpha[alpha < 60] = 0
    crop[:, :, 3] = alpha
    if folder == 'terrain':
        crop = im[s[0].start + 14:s[0].stop - 14, s[1].start + 14:s[1].stop - 14].copy()
        crop[:, :, 3] = 255
    os.makedirs(os.path.join(out, folder), exist_ok=True)
    if team:
        bm = blue[y0:y1, x0:x1] & (alpha > 0)
        lum = (0.3 * crop[..., 0] + 0.59 * crop[..., 1] + 0.11 * crop[..., 2])
        # Grey-scale the band, brightened so a modulate gives the team colour.
        v = np.clip(lum / max(lum[bm].max(), 1) * 255, 0, 255).astype(np.uint8) if bm.any() else None
        mask = np.zeros_like(crop)
        if bm.any():
            mask[bm, 0] = v[bm]; mask[bm, 1] = v[bm]; mask[bm, 2] = v[bm]; mask[bm, 3] = crop[bm, 3]
            body = crop.copy()
            body[bm, 3] = 0
            save(body, os.path.join(out, folder, name + '.png'), folder)
            save(mask, os.path.join(out, folder, name + '_team.png'), folder)
            print(folder, name, crop.shape[1], crop.shape[0], 'team px', int(bm.sum()))
            continue
    save(crop, os.path.join(out, folder, name + '.png'), folder)
    print(folder, name, crop.shape[1], crop.shape[0])
