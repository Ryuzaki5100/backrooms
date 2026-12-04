"""l0_wall_straight_a: one cell-wide straight wall, Level 0 kit.

Run: GUI Blender via MCP execute_blender_code (exec this file), or
     blender --background --python assets/blender/l0/l0_wall_straight_a.py
Idempotent: starts from an empty scene every run.
Axes (Blender): X = width, Y = thickness, Z = height. Pivot at floor centre.
"""

import os
import sys

_here = os.path.dirname(os.path.abspath(__file__)) if "__file__" in globals() else None
if _here is None:
    _here = os.path.join(os.getcwd(), "assets", "blender", "l0")
sys.path.insert(0, os.path.join(_here, "..", "lib"))

import importlib

import kit

importlib.reload(kit)

MODULE_ID = "l0_wall_straight_a"
SURFACE = "l0.wall"  # catalog material key; slot is named by it


def build(export=True, save=True):
    studs = kit.load_scale()
    width = studs["cell"]
    height = studs["ceilingHeights"][1]  # level-0 ceiling band 12 first
    thick = studs["wallThickness"]

    kit.new_scene()
    wall = kit.add_box(MODULE_ID, (width, thick, height), [SURFACE], center=(0, 0, height / 2))
    sockets = [
        kit.add_socket("end_neg", (-width / 2, 0, 0), "-x"),
        kit.add_socket("end_pos", (width / 2, 0, 0), "+x"),
    ]
    result = kit.report([wall])
    if export:
        kit.export_fbx(MODULE_ID, [wall] + sockets)
    if save:
        kit.save_blend(os.path.join(kit.repo_root(), "assets", "blender", "l0", MODULE_ID + ".blend"))
    return result


print("RESULT", MODULE_ID, build())
