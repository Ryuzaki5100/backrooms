"""Shared helpers for Noclip Protocol Blender kit modules (ADR 0041).

Run inside Blender (GUI via MCP, or `blender --background --python <module>.py`).

Units: 1 Blender unit == 1 Roblox stud. Blender is Z-up, the FBX is exported
Y-up / -Z forward, so a module's Blender (x, y, z) becomes Roblox (x, z, -y).
Catalog dims are [x, height, depth] in Roblox order: Blender (X, Z, Y) extents.
FBX export uses global_scale=0.01 (see export_fbx): Studio reads FBX units as cm and
imports 100x too large otherwise (measured 1600x1200x100 for a 16x12x1 module).
Pivot: floor centre (origin at the centre of the footprint, z = 0 is the floor).
"""

import json
import os

import bpy
import bmesh
from mathutils import Vector

STUD_TO_BU = 1.0


def repo_root():
    here = os.path.dirname(os.path.abspath(__file__))
    return os.path.normpath(os.path.join(here, "..", "..", ".."))


def load_scale():
    with open(os.path.join(repo_root(), "config", "scale.json")) as fh:
        return json.load(fh)["studs"]


def new_scene():
    """Empty scene with no objects and no orphan data, so reruns rebuild identically."""
    bpy.ops.wm.read_homefile(use_empty=True)
    for coll in (bpy.data.meshes, bpy.data.materials):
        for block in list(coll):
            coll.remove(block)
    return bpy.context.scene


def get_material(key):
    """Material named by its catalog material key (e.g. 'l0.wall')."""
    mat = bpy.data.materials.get(key)
    if mat is None:
        mat = bpy.data.materials.new(key)
        mat.use_nodes = True
        path = os.path.join(repo_root(), "config", "assets", "materials.json")
        with open(path) as fh:
            entry = json.load(fh)["materials"].get(key)
        if entry:
            node = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
            node.inputs["Base Color"].default_value = (*entry["color"], 1.0)
    return mat


def add_box(name, size, material_keys, center=(0.0, 0.0, 0.0), face_materials=None):
    """Box mesh object via bmesh. size=(x, y, z) in studs, centred on `center`.

    material_keys: slot order. face_materials: optional {face_index: slot_index}.
    """
    sx, sy, sz = (s * STUD_TO_BU for s in size)
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = Vector((v.co.x * sx + center[0], v.co.y * sy + center[1], v.co.z * sz + center[2]))
    bm.normal_update()
    if face_materials:
        bm.faces.ensure_lookup_table()
        for idx, slot in face_materials.items():
            bm.faces[idx].material_index = slot
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    for key in material_keys:
        mesh.materials.append(get_material(key))
    return obj


def add_socket(name, position, facing):
    """Empty `SOCKET_<name>` at a studs position (Blender axes), arrow along `facing`."""
    empty = bpy.data.objects.new("SOCKET_" + name, None)
    empty.empty_display_type = "ARROWS"
    empty.empty_display_size = 0.5
    empty.location = Vector(position) * STUD_TO_BU
    empty["facing"] = facing
    bpy.context.scene.collection.objects.link(empty)
    return empty


def tri_count(objs):
    total = 0
    for obj in objs:
        if obj.type == "MESH":
            total += sum(len(p.vertices) - 2 for p in obj.data.polygons)
    return total


def bounds(objs):
    """World-space (min, max) over mesh objects, Blender axes."""
    pts = [obj.matrix_world @ Vector(c) for obj in objs if obj.type == "MESH" for c in obj.bound_box]
    lo = Vector((min(p[i] for p in pts) for i in range(3)))
    hi = Vector((max(p[i] for p in pts) for i in range(3)))
    return lo, hi


def report(objs):
    """Return {'dims': [x, height, depth] (Roblox order), 'tris': n}."""
    bpy.context.view_layer.update()
    lo, hi = bounds(objs)
    d = hi - lo
    return {"dims": [round(d.x, 4), round(d.z, 4), round(d.y, 4)], "tris": tri_count(objs)}


def export_fbx(module_id, objs):
    """Export meshes + sockets to assets/exports/<module_id>.fbx (gitignored)."""
    out_dir = os.path.join(repo_root(), "assets", "exports")
    os.makedirs(out_dir, exist_ok=True)
    path = os.path.join(out_dir, module_id + ".fbx")
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objs:
        obj.select_set(True)
    bpy.ops.export_scene.fbx(
        filepath=path,
        use_selection=True,
        object_types={"MESH", "EMPTY"},
        apply_scale_options="FBX_SCALE_NONE",
        # Blender writes 1 BU as 100 cm; Studio then imports it 100x too large (1600x1200x100
        # measured for the 16x12x1 wall). 0.01 on the FBX global scale fixes it while the
        # Blender scene stays in studs, so catalog dims remain true.
        global_scale=0.01,
        apply_unit_scale=True,
        bake_space_transform=True,
        axis_forward="-Z",
        axis_up="Y",
        use_mesh_modifiers=True,
        add_leaf_bones=False,
    )
    return path


def save_blend(path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=path, compress=True)
