"""l0_pillar_square_a: square free-standing pillar, Level 0 kit.

Kit row: level-0-kit.md section 3 `pillar.square` (5 x 12 x 5 studs, wallpaper, no trim).
Note: config/scale.json studs.pillarSize is 2; the kit row (1.5 m) is used here and the
conflict is flagged in the task report.
Run: blender --background --python assets/blender/l0/l0_pillar_square_a.py (or exec via MCP).
Pivot at floor centre.
Height variants from this one script (Level 0 ceiling bands used by pillarGrid columns):
l0_pillar_square_a = 12, l0_pillar_square_b = 14, l0_pillar_square_c = 16.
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

VARIANTS = (("l0_pillar_square_a", 12), ("l0_pillar_square_b", 14), ("l0_pillar_square_c", 16))
SURFACE = "l0.wall"
PILLAR = 5  # studs, kit row


def build(module_id, height, export=True, save=True):
    kit.new_scene()
    pillar = kit.add_box(module_id, (PILLAR, PILLAR, height), [SURFACE], center=(0, 0, height / 2))
    parts = [pillar]
    sockets = [kit.add_socket("base", (0, 0, 0), "+z")]
    result = kit.report(parts)
    if export:
        kit.export_fbx(module_id, parts + sockets)
    if save:
        kit.save_blend(os.path.join(kit.repo_root(), "assets", "blender", "l0", module_id + ".blend"))
    return result


for _id, _h in VARIANTS:
    print("RESULT", _id, build(_id, _h))
