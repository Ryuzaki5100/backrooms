"""l0_arch_row_a: one cell of an arch row (half wall, end posts, curved arch), Level 0 kit.

Kit row: level-0-kit.md section 3 `arch.row` (half wall 1 x 4 x 16, posts 1.5 x 9 x 1.5).
Authored as convex MeshParts (runtime cannot change CollisionFidelity; one concave mesh
would get a filled hull): two posts, the half wall, and the spandrel split into ARCH_PARTS
trapezoid slices whose undersides are chords of a circular segment (spring z = 6, apex
z = 8, top z = 9). Parts: _post_l, _post_r, _half, _arch_0.._arch_N.
Axes (Blender): X = along the row, Y = thickness, Z = height. Pivot at floor centre.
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

MODULE_ID = "l0_arch_row_a"
SURFACE = "l0.wall"
POST = 1.5  # studs
POST_H = 9
HALF_H = 4
SPRING_Z = 6
APEX_Z = 8
ARCH_PARTS = 6


def slice_part(name, x0, z0, x1, z1, thick):
    """Convex trapezoid prism: underside is the chord (x0,z0)-(x1,z1), top is z = POST_H."""
    bm = bmesh.new()
    ring = [(x0, z0), (x1, z1), (x1, POST_H), (x0, POST_H)]
    front = [bm.verts.new((x, -thick / 2, z)) for x, z in ring]
    back = [bm.verts.new((x, thick / 2, z)) for x, z in ring]
    bm.faces.new(front[::-1])
    bm.faces.new(back)
    for k in range(4):
        n = (k + 1) % 4
        bm.faces.new((front[k], front[n], back[n], back[k]))
    return kit.finish_mesh(name, bm, [SURFACE])


def box_part(name, size, center):
    bm = bmesh.new()
    kit.bm_box(bm, size, center)
    return kit.finish_mesh(name, bm, [SURFACE])


def build(export=True, save=True):
    studs = kit.load_scale()
    width = studs["cell"]
    thick = studs["wallThickness"]
    x_half = width / 2 - POST
    rise = APEX_Z - SPRING_Z
    radius = (x_half**2 + rise**2) / (2 * rise)
    centre_z = APEX_Z - radius

    kit.new_scene()
    parts = []
    for tag, sx in (("post_l", -1), ("post_r", 1)):
        parts.append(
            box_part(
                MODULE_ID + "_" + tag, (POST, POST, POST_H), (sx * (width - POST) / 2, 0, POST_H / 2)
            )
        )
    parts.append(box_part(MODULE_ID + "_half", (2 * x_half, thick, HALF_H), (0, 0, HALF_H / 2)))
    xs = [-x_half + 2 * x_half * i / ARCH_PARTS for i in range(ARCH_PARTS + 1)]
    zs = [centre_z + (radius**2 - x**2) ** 0.5 for x in xs]
    for i in range(ARCH_PARTS):
        parts.append(
            slice_part(f"{MODULE_ID}_arch_{i}", xs[i], zs[i], xs[i + 1], zs[i + 1], thick)
        )
    sockets = [
        kit.add_socket("end_neg", (-width / 2, 0, 0), "-x"),
        kit.add_socket("end_pos", (width / 2, 0, 0), "+x"),
    ]
    result = kit.report(parts)
    result["parts"] = [p.name for p in parts]
    if export:
        kit.export_fbx(MODULE_ID, parts + sockets)
    if save:
        kit.save_blend(os.path.join(kit.repo_root(), "assets", "blender", "l0", MODULE_ID + ".blend"))
    return result


print("RESULT", MODULE_ID, build())
