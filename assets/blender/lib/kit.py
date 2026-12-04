"""Shared helpers for Noclip Protocol Blender kit modules (ADR 0041).

Run inside Blender (GUI via MCP: build only, no export/save; or `blender --background --python <module>.py`).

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


def parse_color(value):
    """Linear RGB 3-tuple from a float list (already linear) or an sRGB hex string
    ('#F2F5E6' / 'F2F5E6'). Hex is converted sRGB -> linear for node inputs."""
    if isinstance(value, str):
        h = value.strip().lstrip("#")
        if len(h) != 6:
            raise ValueError("bad hex colour: " + repr(value))
        chans = [int(h[i : i + 2], 16) / 255.0 for i in (0, 2, 4)]
        return tuple(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in chans)
    return tuple(float(c) for c in value[:3])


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
            node.inputs["Base Color"].default_value = (*parse_color(entry["color"]), 1.0)
    return mat


def studs_per_tile(key):
    """Studs per material tile: config/assets/materials.json `studsPerTile` (mirrors the place's
    MaterialVariant StudsPerTile). Falls back to 8 when a key has none."""
    path = os.path.join(repo_root(), "config", "assets", "materials.json")
    with open(path) as fh:
        entry = json.load(fh)["materials"].get(key) or {}
    return float(entry.get("studsPerTile", 8.0))


def apply_world_uv(bm, material_keys):
    """World-scaled box-projected UVs: 1 UV unit == the face material's StudsPerTile.

    A MeshPart's MaterialVariant follows the mesh UVs, so this makes the tile size on a
    mesh equal what a primitive Part gets from StudsPerTile. Each face is projected along
    its dominant normal axis using local coordinates (modules are built at the origin).
    """
    layer = bm.loops.layers.uv.get("UVMap") or bm.loops.layers.uv.new("UVMap")
    spt = [studs_per_tile(k) for k in material_keys]
    bm.normal_update()
    for f in bm.faces:
        scale = spt[min(f.material_index, len(spt) - 1)] if spt else 8.0
        n = f.normal
        ax = max(range(3), key=lambda i: abs(n[i]))
        for loop in f.loops:
            c = loop.vert.co
            if ax == 0:
                u, v = c.y, c.z
            elif ax == 1:
                u, v = c.x, c.z
            else:
                u, v = c.x, c.y
            loop[layer].uv = (u / scale, v / scale)


def bm_box(bm, size, center=(0.0, 0.0, 0.0), material_index=0):
    """Append an axis-aligned box (studs) to `bm`; returns its faces."""
    res = bmesh.ops.create_cube(bm, size=1.0)
    for v in res["verts"]:
        v.co = Vector(
            (
                v.co.x * size[0] * STUD_TO_BU + center[0],
                v.co.y * size[1] * STUD_TO_BU + center[1],
                v.co.z * size[2] * STUD_TO_BU + center[2],
            )
        )
    faces = list({f for v in res["verts"] for f in v.link_faces})
    for f in faces:
        f.material_index = material_index
    return faces


def finish_mesh(name, bm, material_keys):
    """Turn `bm` into a linked mesh object with UVs and material slots, then free it."""
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    apply_world_uv(bm, material_keys)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    for key in material_keys:
        mesh.materials.append(get_material(key))
    return obj


def add_box(name, size, material_keys, center=(0.0, 0.0, 0.0), face_materials=None):
    """Box mesh object via bmesh. size=(x, y, z) in studs, centred on `center`.

    material_keys: slot order. face_materials: optional {face_index: slot_index}.
    UVs are world-scaled to the material's StudsPerTile (see apply_world_uv).
    """
    bm = bmesh.new()
    bm_box(bm, size, center)
    bm.faces.ensure_lookup_table()
    if face_materials:
        for idx, slot in face_materials.items():
            bm.faces[idx].material_index = slot
    return finish_mesh(name, bm, material_keys)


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
    """Export meshes + sockets to assets/exports/<module_id>.fbx (gitignored).

    Headless only. Under Blender MCP (GUI) this is a no-op returning None: the addon's
    execution context has no selected_objects and a temp_override retry crashed Blender
    (task 0085). Export with `blender --background --python <module>.py`.
    """
    if not bpy.app.background:
        print("kit.export_fbx: skipped (GUI/MCP session); export headless")
        return None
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
    """Save the scene. Headless only; skipped in a GUI/MCP session so the user's open
    file is not re-pointed at the tracked .blend."""
    if not bpy.app.background:
        print("kit.save_blend: skipped (GUI/MCP session); save headless")
        return None
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=path, compress=True)
