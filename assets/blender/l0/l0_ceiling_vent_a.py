"""l0_ceiling_vent_a: air-return vent tile, Level 0 kit.

Kit row: level-0-kit.md section 3 `ceiling.vent`: 2.14 x 2.14 x 0.2 studs plate with 6 slats
0.15 x 1.9 x 0.1. Origin: z = 0 is the room-side face, mount (ceiling) face at z = 0.2.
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

MODULE_ID = "l0_ceiling_vent_a"
PLATE_MAT = "l0.ceiling"
SLAT_MAT = "l0.ceiling_damaged"
S, H = 2.14, 0.2
SLATS, SLAT_W, SLAT_L, SLAT_T = 6, 0.15, 1.9, 0.1


def build(export=True, save=True):
    kit.new_scene()
    bm = bmesh.new()
    kit.bm_box(bm, (S, S, H), (0, 0, H / 2))
    plate = kit.finish_mesh(MODULE_ID + "_plate", bm, [PLATE_MAT])
    bm = bmesh.new()
    pitch = SLAT_L / SLATS
    for i in range(SLATS):
        x = (i - (SLATS - 1) / 2) * pitch
        kit.bm_box(bm, (SLAT_W, SLAT_L, SLAT_T), (x, 0, -SLAT_T / 2))
    slats = kit.finish_mesh(MODULE_ID + "_slats", bm, [SLAT_MAT])
    parts = [plate, slats]
    sockets = [kit.add_socket("mount", (0, 0, H), "+z")]
    result = kit.report(parts)
    if export:
        kit.export_fbx(MODULE_ID, parts + sockets)
    if save:
        kit.save_blend(os.path.join(kit.repo_root(), "assets", "blender", "l0", MODULE_ID + ".blend"))
    return result


print("RESULT", MODULE_ID, build())
