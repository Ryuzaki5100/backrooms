"""l0_wall_doorway_a: one-cell wall with a doorless opening, Level 0 kit.

Kit row: level-0-kit.md section 3 `wall.doorway` (10 x 9 opening, matches
config/levels/level-0.json generate.openings width 10 / height 9).
Run: GUI Blender via MCP execute_blender_code (exec this file), or
     blender --background --python assets/blender/l0/l0_wall_doorway_a.py
Axes (Blender): X = width, Y = thickness, Z = height. Pivot at floor centre.
"""

import os
import sys

_here = os.path.dirname(os.path.abspath(__file__)) if "__file__" in globals() else None
if _here is None:
    _here = os.path.join(os.getcwd(), "assets", "blender", "l0")
sys.path.insert(0, os.path.join(_here, "..", "lib"))

import importlib

import bmesh
import kit

importlib.reload(kit)

MODULE_ID = "l0_wall_doorway_a"
SURFACE = "l0.wall"
OPENING_W = 10  # studs, generate.openings.width
OPENING_H = 9  # studs, generate.openings.height


def build(export=True, save=True):
    studs = kit.load_scale()
    width = studs["cell"]
    height = studs["ceilingHeights"][1]
    thick = studs["wallThickness"]
    side = (width - OPENING_W) / 2

    kit.new_scene()
    bm = bmesh.new()
    for sign in (-1, 1):  # flanking panels, full height
        kit.bm_box(bm, (side, thick, height), (sign * (OPENING_W + side) / 2, 0, height / 2))
    kit.bm_box(  # lintel over the opening
        bm, (OPENING_W, thick, height - OPENING_H), (0, 0, OPENING_H + (height - OPENING_H) / 2)
    )
    wall = kit.finish_mesh(MODULE_ID, bm, [SURFACE])
    parts = [wall]
    sockets = [
        kit.add_socket("end_neg", (-width / 2, 0, 0), "-x"),
        kit.add_socket("end_pos", (width / 2, 0, 0), "+x"),
        kit.add_socket("opening", (0, 0, 0), "+y"),
    ]
    result = kit.report(parts)
    if export:
        kit.export_fbx(MODULE_ID, parts + sockets)
    if save:
        kit.save_blend(os.path.join(kit.repo_root(), "assets", "blender", "l0", MODULE_ID + ".blend"))
    return result


print("RESULT", MODULE_ID, build())
