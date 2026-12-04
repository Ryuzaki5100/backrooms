"""l0_arch_row_c: one cell of an arch row, Level 0 kit. HUGE: module height 36 for a raised-ceiling room, soffit 24.5 to 31 (a semicircle).

Smooth circular-segment arch: the opening is the full cell between two posts (clear width
13 studs, an R15 character is about 5.5 wide and 5.5 tall), springing at z = 24.5 and
peaking at z = 31 under a solid lintel up to the module height 36. The soffit is
ARCH_SEGMENTS = 32 flat-quad steps of equal angle, smooth-shaded. There is no half wall:
the floor of the opening is clear, so the arch is always walkable.
Authored as convex-ish MeshParts (runtime cannot change CollisionFidelity; one concave mesh
would get a filled hull): two posts and ARCH_GROUPS spandrel groups of ARCH_SEGMENTS /
ARCH_GROUPS soffit steps each, so a group's hull intrudes into the opening by well under
half a stud. Parts: _post_l, _post_r, _arch_0.._arch_N.
Axes (Blender): X = along the row, Y = thickness, Z = height. Pivot at floor centre.
Kit row: level-0-kit.md section 3 `arch.row`; arch height variants are creative (task 0102).
"""

import math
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

MODULE_ID = "l0_arch_row_c"
SURFACE = "l0.wall"
POST = 1.5  # studs
TOTAL_H = 36
SPRING_Z = 24.5
APEX_Z = 31
ARCH_SEGMENTS = 32
ARCH_GROUPS = 8


def spandrel_part(name, pts, thick):
    """Prism over the profile: soffit points left to right, then up to TOTAL_H and back."""
    bm = bmesh.new()
    ring = list(pts) + [(pts[-1][0], TOTAL_H), (pts[0][0], TOTAL_H)]
    front = [bm.verts.new((x, -thick / 2, z)) for x, z in ring]
    back = [bm.verts.new((x, thick / 2, z)) for x, z in ring]
    count = len(ring)
    bm.faces.new(front[::-1])
    bm.faces.new(back)
    soffit = []
    for k in range(count):
        n = (k + 1) % count
        face = bm.faces.new((front[k], front[n], back[n], back[k]))
        if k < len(pts) - 1:
            soffit.append(face)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for face in soffit:
        face.smooth = True
    bmesh.ops.triangulate(bm, faces=list(bm.faces))
    return kit.finish_mesh(name, bm, [SURFACE])


def box_part(name, size, center):
    bm = bmesh.new()
    kit.bm_box(bm, size, center)
    return kit.finish_mesh(name, bm, [SURFACE])


def soffit_points(x_half):
    rise = APEX_Z - SPRING_Z
    radius = (x_half**2 + rise**2) / (2 * rise)
    centre_z = APEX_Z - radius
    theta0 = math.asin(x_half / radius)
    pts = []
    for i in range(ARCH_SEGMENTS + 1):
        theta = -theta0 + 2 * theta0 * i / ARCH_SEGMENTS
        pts.append((radius * math.sin(theta), centre_z + radius * math.cos(theta)))
    pts[0] = (-x_half, SPRING_Z)
    pts[-1] = (x_half, SPRING_Z)
    return pts


def build(export=True, save=True):
    studs = kit.load_scale()
    width = studs["cell"]
    thick = studs["wallThickness"]
    x_half = width / 2 - POST

    kit.new_scene()
    parts = []
    for tag, sx in (("post_l", -1), ("post_r", 1)):
        parts.append(
            box_part(
                MODULE_ID + "_" + tag,
                (POST, POST, TOTAL_H),
                (sx * (width - POST) / 2, 0, TOTAL_H / 2),
            )
        )
    pts = soffit_points(x_half)
    step = ARCH_SEGMENTS // ARCH_GROUPS
    for g in range(ARCH_GROUPS):
        parts.append(
            spandrel_part(f"{MODULE_ID}_arch_{g}", pts[g * step : (g + 1) * step + 1], thick)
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
