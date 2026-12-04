"""l0_wall_corner_a: L-shaped wall corner, Level 0 kit.

Kit row: level-0-kit.md section 3 `wall.corner` (two 1 x 12 x 8 stud wall parts,
square join). Footprint 8 x 8; corner at (-4, -4) in Blender XY; arms run +X and +Y.
Run: blender --background --python assets/blender/l0/l0_wall_corner_a.py (or exec via MCP).
Axes (Blender): X, Y = plan, Z = height. Pivot at floor centre of the 8 x 8 footprint.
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

MODULE_ID = "l0_wall_corner_a"
SURFACE = "l0.wall"
ARM = 8  # studs, kit row


def build(export=True, save=True):
    studs = kit.load_scale()
    height = studs["ceilingHeights"][1]
    thick = studs["wallThickness"]
    h = ARM / 2

    kit.new_scene()
    bm = bmesh.new()
    kit.bm_box(bm, (ARM, thick, height), (0, -h + thick / 2, height / 2))  # arm along X
    kit.bm_box(  # arm along Y, abutting the first so the corner is solid
        bm, (thick, ARM - thick, height), (-h + thick / 2, thick / 2, height / 2)
    )
    wall = kit.finish_mesh(MODULE_ID, bm, [SURFACE])
    parts = [wall]
    sockets = [
        kit.add_socket("end_x", (h, -h + thick / 2, 0), "+x"),
        kit.add_socket("end_y", (-h + thick / 2, h, 0), "+y"),
    ]
    result = kit.report(parts)
    if export:
        kit.export_fbx(MODULE_ID, parts + sockets)
    if save:
        kit.save_blend(os.path.join(kit.repo_root(), "assets", "blender", "l0", MODULE_ID + ".blend"))
    return result


print("RESULT", MODULE_ID, build())
