"""l0_light_troffer_b: dead troffer, same frame as troffer_a with a dull lens, no light.

Kit row: level-0-kit.md section 3 `light.troffer_off`: same frame (2.14 x 4.3 x 0.4), lens
SmoothPlastic `#8D8C80`, no light. The lens is dull-gray via key l0.ceiling_damaged until
a dedicated material key exists. Origin as troffer_a.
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

MODULE_ID = "l0_light_troffer_b"
FRAME_MAT = "l0.ceiling"
LENS_MAT = "l0.ceiling_damaged"
W, L, H = 2.14, 4.3, 0.4
RAIL, PLATE, LENS_T, LENS_Z = 0.17, 0.1, 0.1, 0.05


def build(export=True, save=True):
    kit.new_scene()
    bm = bmesh.new()
    rail_h = H - PLATE
    for sx in (-1, 1):
        kit.bm_box(bm, (RAIL, L, rail_h), (sx * (W - RAIL) / 2, 0, rail_h / 2))
    for sy in (-1, 1):
        kit.bm_box(bm, (W - 2 * RAIL, RAIL, rail_h), (0, sy * (L - RAIL) / 2, rail_h / 2))
    kit.bm_box(bm, (W, L, PLATE), (0, 0, H - PLATE / 2))
    frame = kit.finish_mesh(MODULE_ID + "_frame", bm, [FRAME_MAT])
    bm = bmesh.new()
    kit.bm_box(bm, (W - 2 * RAIL, L - 2 * RAIL, LENS_T), (0, 0, LENS_Z + LENS_T / 2))
    lens = kit.finish_mesh(MODULE_ID + "_lens", bm, [LENS_MAT])
    parts = [frame, lens]
    sockets = [kit.add_socket("mount", (0, 0, H), "+z")]
    result = kit.report(parts)
    if export:
        kit.export_fbx(MODULE_ID, parts + sockets)
    if save:
        kit.save_blend(os.path.join(kit.repo_root(), "assets", "blender", "l0", MODULE_ID + ".blend"))
    return result


print("RESULT", MODULE_ID, build())
