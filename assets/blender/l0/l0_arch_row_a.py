"""l0_arch_row_a: one cell of an arch row (half wall, end posts, curved arch), Level 0 kit.

Kit row: level-0-kit.md section 3 `arch.row` (half wall 1 x 4 x 16, posts 1.5 x 9 x 1.5).
Row said "mesh not justified"; the task's Blender pipeline makes a real segmental arch
affordable (a few hundred tris). Posts at both cell ends, half wall between them, and a
spandrel whose underside is a circular segment (spring z = 6, apex z = 8, top z = 9).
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
SEGMENTS = 16


def spandrel(bm, x_half, thick):
    """Solid between the arch intrados and z = POST_H over x in [-x_half, x_half]."""
    rise = APEX_Z - SPRING_Z
    radius = (x_half**2 + rise**2) / (2 * rise)
    centre_z = APEX_Z - radius
    ys = (-thick / 2, thick / 2)
    curve, top = [], []
    for i in range(SEGMENTS + 1):
        x = -x_half + 2 * x_half * i / SEGMENTS
        z = centre_z + (radius**2 - x**2) ** 0.5
        curve.append([bm.verts.new((x, y, z)) for y in ys])
        top.append([bm.verts.new((x, y, POST_H)) for y in ys])
    for i in range(SEGMENTS):
        a, b = curve[i], curve[i + 1]
        ta, tb = top[i], top[i + 1]
        bm.faces.new((a[0], b[0], tb[0], ta[0]))  # front
        bm.faces.new((a[1], b[1], tb[1], ta[1]))  # back
        bm.faces.new((a[0], a[1], b[1], b[0]))  # intrados
        bm.faces.new((ta[0], tb[0], tb[1], ta[1]))  # top
    for end in (0, SEGMENTS):  # end caps against the posts
        bm.faces.new((curve[end][0], curve[end][1], top[end][1], top[end][0]))


def build(export=True, save=True):
    studs = kit.load_scale()
    width = studs["cell"]
    thick = studs["wallThickness"]
    x_half = width / 2 - POST

    kit.new_scene()
    bm = bmesh.new()
    for sx in (-1, 1):
        kit.bm_box(bm, (POST, POST, POST_H), (sx * (width - POST) / 2, 0, POST_H / 2))
    kit.bm_box(bm, (2 * x_half, thick, HALF_H), (0, 0, HALF_H / 2))
    spandrel(bm, x_half, thick)
    wall = kit.finish_mesh(MODULE_ID, bm, [SURFACE])
    parts = [wall]
    sockets = [
        kit.add_socket("end_neg", (-width / 2, 0, 0), "-x"),
        kit.add_socket("end_pos", (width / 2, 0, 0), "+x"),
    ]
    result = kit.report(parts)
    if export:
        kit.export_fbx(MODULE_ID, parts + sockets)
    if save:
        kit.save_blend(os.path.join(kit.repo_root(), "assets", "blender", "l0", MODULE_ID + ".blend"))
    return result


print("RESULT", MODULE_ID, build())
