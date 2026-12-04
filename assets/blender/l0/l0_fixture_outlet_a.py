"""l0_fixture_outlet_a: wall outlet plate with two slots, Level 0 kit.

Kit row: level-0-kit.md section 3 `fixture.outlet` (0.5 x 0.8 x 0.1 studs plate `#CFC3A0`,
two 0.12 x 0.2 slots). Origin: bottom-centre of the plate, back face at y = 0 on the wall,
plate protrudes along Blender +y. Placement code lifts it to 1 stud height.
"""

import os
import sys

_here = os.path.dirname(os.path.abspath(__file__)) if "__file__" in globals() else None
if _here is None:
    _here = os.path.join(os.getcwd(), "assets", "blender", "l0")
sys.path.insert(0, os.path.join(_here, "..", "lib"))

import importlib

import bmesh
import bpy
import kit

importlib.reload(kit)

MODULE_ID = "l0_fixture_outlet_a"
PLATE_MAT = "l0.wall"  # nearest existing key; #CFC3A0 plate colour is applied at placement
SLOT_MAT = "l0.carpet"  # darker key for the two slots
W, H, T = 0.5, 0.8, 0.1
SLOT_W, SLOT_H, SLOT_T = 0.12, 0.2, 0.02


def build(export=True, save=True):
    kit.new_scene()
    bm = bmesh.new()
    kit.bm_box(bm, (W, T, H), (0, T / 2, H / 2))
    plate = kit.finish_mesh(MODULE_ID + "_plate", bm, [PLATE_MAT])
    bm = bmesh.new()
    for dz in (0.25, 0.55):
        kit.bm_box(bm, (SLOT_W, SLOT_T, SLOT_H), (0, T + SLOT_T / 2, dz))
    slots = kit.finish_mesh(MODULE_ID + "_slots", bm, [SLOT_MAT])
    parts = [plate, slots]
    sockets = [kit.add_socket("wall", (0, 0, 0), "-y")]
    result = kit.report(parts)
    if export:
        kit.export_fbx(MODULE_ID, parts + sockets)
    if save:
        kit.save_blend(os.path.join(kit.repo_root(), "assets", "blender", "l0", MODULE_ID + ".blend"))
    return result


print("RESULT", MODULE_ID, build())
