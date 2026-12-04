"""l0_pillar_square_a: square free-standing pillar, Level 0 kit.

Kit row: level-0-kit.md section 3 `pillar.square` (5 x 12 x 5 studs, wallpaper, no trim).
Note: config/scale.json studs.pillarSize is 2; the kit row (1.5 m) is used here and the
conflict is flagged in the task report.
Run: blender --background --python assets/blender/l0/l0_pillar_square_a.py (or exec via MCP).
Pivot at floor centre.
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

MODULE_ID = "l0_pillar_square_a"
SURFACE = "l0.wall"
PILLAR = 5  # studs, kit row


def build(export=True, save=True):
    studs = kit.load_scale()
    height = studs["ceilingHeights"][1]

    kit.new_scene()
    pillar = kit.add_box(MODULE_ID, (PILLAR, PILLAR, height), [SURFACE], center=(0, 0, height / 2))
    parts = [pillar]
    sockets = [kit.add_socket("base", (0, 0, 0), "+z")]
    result = kit.report(parts)
    if export:
        kit.export_fbx(MODULE_ID, parts + sockets)
    if save:
        kit.save_blend(os.path.join(kit.repo_root(), "assets", "blender", "l0", MODULE_ID + ".blend"))
    return result


print("RESULT", MODULE_ID, build())
