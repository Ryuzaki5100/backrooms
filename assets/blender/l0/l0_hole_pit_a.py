"""l0_hole_pit_a: floor pit, open-top void, Level 0 kit.

Kit row: level-0-kit.md section 3 `hole.pit`: 3.3 x 3.3 studs void, walls and floor
`#050505`, depth 6. Origin: floor centre of the opening at z = 0; the pit extends to z = -6.
Four 0.2-thick wall slabs and a floor slab, inward-facing shell around the void.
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

MODULE_ID = "l0_hole_pit_a"
PIT_MAT = "l0.carpet_stained"  # darkest existing key; #050505 applied at placement
S, DEPTH, T = 3.3, 6.0, 0.2


def build(export=True, save=True):
    kit.new_scene()
    bm = bmesh.new()
    for s in (-1, 1):
        kit.bm_box(bm, (T, S + 2 * T, DEPTH), (s * (S + T) / 2, 0, -DEPTH / 2))
        kit.bm_box(bm, (S, T, DEPTH), (0, s * (S + T) / 2, -DEPTH / 2))
    kit.bm_box(bm, (S, S, T), (0, 0, -DEPTH - T / 2))
    pit = kit.finish_mesh(MODULE_ID + "_pit", bm, [PIT_MAT])
    parts = [pit]
    sockets = [kit.add_socket("rim", (0, 0, 0), "+z")]
    result = kit.report(parts)
    if export:
        kit.export_fbx(MODULE_ID, parts + sockets)
    if save:
        kit.save_blend(os.path.join(kit.repo_root(), "assets", "blender", "l0", MODULE_ID + ".blend"))
    return result


print("RESULT", MODULE_ID, build())
