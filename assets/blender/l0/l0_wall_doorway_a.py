"""l0_wall_doorway_a/b/c: one-cell wall with a doorless opening, Level 0 kit.

Kit row: level-0-kit.md section 3 `wall.doorway` (10 x 9 opening, matches
config/levels/level-0.json generate.openings width 10 / height 9).
Three convex MeshParts per module (`_jamb_l`, `_jamb_r`, `_header`) so the opening stays
walkable: runtime cannot change CollisionFidelity and one MeshPart gets a hull that fills
the opening (task 0079 review). Height variants 12 / 14 / 16 like the pillar script.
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

VARIANTS = (("l0_wall_doorway_a", 12), ("l0_wall_doorway_b", 14), ("l0_wall_doorway_c", 16))
SURFACE = "l0.wall"
OPENING_W = 10  # studs, generate.openings.width
OPENING_H = 9  # studs, generate.openings.height


def part(name, size, center):
    bm = bmesh.new()
    kit.bm_box(bm, size, center)
    return kit.finish_mesh(name, bm, [SURFACE])


def build(module_id, height, export=True, save=True):
    studs = kit.load_scale()
    width = studs["cell"]
    thick = studs["wallThickness"]
    side = (width - OPENING_W) / 2

    kit.new_scene()
    parts = []
    for tag, sign in (("jamb_l", -1), ("jamb_r", 1)):  # flanking panels, full height
        parts.append(
            part(
                module_id + "_" + tag,
                (side, thick, height),
                (sign * (OPENING_W + side) / 2, 0, height / 2),
            )
        )
    parts.append(  # header over the opening
        part(
            module_id + "_header",
            (OPENING_W, thick, height - OPENING_H),
            (0, 0, OPENING_H + (height - OPENING_H) / 2),
        )
    )
    sockets = [
        kit.add_socket("end_neg", (-width / 2, 0, 0), "-x"),
        kit.add_socket("end_pos", (width / 2, 0, 0), "+x"),
        kit.add_socket("opening", (0, 0, 0), "+y"),
    ]
    result = kit.report(parts)
    result["parts"] = [p.name for p in parts]
    if export:
        kit.export_fbx(module_id, parts + sockets)
    if save:
        kit.save_blend(os.path.join(kit.repo_root(), "assets", "blender", "l0", module_id + ".blend"))
    return result


for _id, _h in VARIANTS:
    print("RESULT", _id, build(_id, _h))
