"""l0_light_troffer_a: ceiling troffer, frame and lens as separate parts, Level 0 kit.

Kit row: level-0-kit.md section 3 `light.troffer_on` (frame 2.14 x 4.3 x 0.4 studs,
lens colour `#F2F5E6`). No Light objects: placement code adds the SurfaceLight at the
`light` socket. The lens should be Neon; materials.json has no lens key yet, so both parts
use l0.ceiling until one is added (flagged in the task report).
Origin is the floor-centre rule applied to the fixture: z = 0 is the lens-side bottom,
the ceiling mount is z = 0.4.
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

MODULE_ID = "l0_light_troffer_a"
FRAME_MAT = "l0.ceiling"
LENS_MAT = "l0.ceiling"  # TODO: dedicated Neon lens key
W, L, H = 2.14, 4.3, 0.4  # studs
RAIL = 0.17  # frame rail width
PLATE = 0.1  # frame top plate thickness
LENS_T = 0.1
LENS_Z = 0.05  # lens bottom, recessed above the rail bottoms


def build(export=True, save=True):
    kit.new_scene()
    bm = bmesh.new()
    rail_h = H - PLATE
    for sx in (-1, 1):  # long rails
        kit.bm_box(bm, (RAIL, L, rail_h), (sx * (W - RAIL) / 2, 0, rail_h / 2))
    for sy in (-1, 1):  # short rails between the long ones
        kit.bm_box(bm, (W - 2 * RAIL, RAIL, rail_h), (0, sy * (L - RAIL) / 2, rail_h / 2))
    kit.bm_box(bm, (W, L, PLATE), (0, 0, H - PLATE / 2))  # top plate
    frame = kit.finish_mesh(MODULE_ID + "_frame", bm, [FRAME_MAT])

    bm = bmesh.new()
    kit.bm_box(bm, (W - 2 * RAIL, L - 2 * RAIL, LENS_T), (0, 0, LENS_Z + LENS_T / 2))
    lens = kit.finish_mesh(MODULE_ID + "_lens", bm, [LENS_MAT])

    parts = [frame, lens]
    sockets = [
        kit.add_socket("mount", (0, 0, H), "+z"),
        kit.add_socket("light", (0, 0, 0), "-z"),
    ]
    result = kit.report(parts)
    if export:
        kit.export_fbx(MODULE_ID, parts + sockets)
    if save:
        kit.save_blend(os.path.join(kit.repo_root(), "assets", "blender", "l0", MODULE_ID + ".blend"))
    return result


print("RESULT", MODULE_ID, build())
