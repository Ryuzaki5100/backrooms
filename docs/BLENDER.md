# Blender MCP bridge

Agents drive Blender 5.3 (`/Applications/Blender.app`) through MCP to build kit
modules interactively. Amends ADR 0040 D111 (ADR to follow).

## Choice

No official Blender 5.x MCP server was found. We use ahujasid's
**`mcp-for-blender` 2.4.1** (the renamed `blender-mcp`; `uvx blender-mcp` still
works as a wrapper but prints a rename notice). It has two halves:

- MCP server: `uvx mcp-for-blender` (registered as `blender` in `.mcp.json`).
- Blender addon `blender_mcp.py`: a socket server on `localhost:9876` inside Blender.

## Setup (once per machine)

```sh
uvx mcp-for-blender install-addon
# -> ~/Library/Application Support/Blender/5.3/scripts/addons/blender_mcp.py
```

Then in Blender: Preferences > Add-ons > enable "Interface: MCP for Blender".
(Headless enabling works with `addon_utils.enable("blender_mcp", default_set=True)`.)

## Start order

1. Open Blender (GUI; the server refuses to start under `blender -b`).
2. 3D viewport sidebar (`N`) > "BlenderMCP" tab > **Start MCP Server**
   (a manual click; or enable "auto start" in the addon panel).
3. Start/restart the Claude Code session so the `blender` MCP server is picked up.

## Source of truth

- Generator `bpy` scripts live in git and are the source of truth; MCP is only the driver.
- `.blend` files are tracked in Git LFS.
- Exports (FBX/glTF/etc.) are gitignored build output.
- Anything built only by MCP clicks that is not captured in a script does not exist.

## Security

The addon exposes `execute_code`: anything that can reach port 9876 can run
arbitrary Python in Blender, with your user's permissions. It binds to localhost;
only start the server when needed, and stop it when done. Leave the optional
third-party asset/AI integrations (and their API keys) off.

## Smoke test

Socket protocol: JSON `{"type": ..., "params": {...}}` to `localhost:9876`.
Verified on Blender 5.3.0: `execute_code` creating a 1x1x1 cube
(`bpy.ops.mesh.primitive_cube_add(size=1)`) returned `status: success`, and
`get_scene_info` then listed the new `Cube.001` MESH.

## Troubleshooting

- `Connection refused` on 9876: server not started (step 2), or Blender is in `-b` mode.
- Tools missing in the session: MCP servers register only at session start; restart.
- Port clash: change the port in the addon panel and set `BLENDER_PORT` for the server.
- Addon not listed: rerun `install-addon`, then disable/enable it or restart Blender.

## Building a module

Layout:

- `assets/blender/lib/kit.py`: shared helpers (scale.json loader, clean scene, bmesh box,
  `SOCKET_<name>` empties, material slots named by catalog material key, tri count, FBX export).
- `assets/blender/<kit>/<module_id>.py`: one generator script per module (e.g.
  `assets/blender/l0/l0_wall_straight_a.py`). It rebuilds from an empty scene, so reruns are identical.
- `assets/blender/<kit>/<module_id>.blend`: saved scene (Git LFS).
- `assets/exports/<module_id>.fbx`: export (gitignored build output).

Units: 1 Blender unit = 1 stud; Blender Z-up, FBX exported Y-up / -Z forward. Dims, pivot
(floor centre) and sizes come from `config/scale.json`, never hardcoded.

FBX export scale: `kit.export_fbx` passes `global_scale=0.01`. Blender writes 1 BU as 100 cm and
Studio imported the first export 100x too large (1600x1200x100). After the
fix (current asset ids: `config/assets/bindings.json`) the MeshPart measured Size 16, 12, 1 in Studio (X = length, Y = height,
Z = thickness), so Blender stays in studs and catalog dims hold.

Run via MCP (GUI Blender, server started): `execute_blender_code` with
`exec(open("<repo>/assets/blender/l0/l0_wall_straight_a.py").read(), {"__file__": "<repo>/assets/blender/l0/l0_wall_straight_a.py"})`,
then `look` to check.

Run headless (same result, prints `RESULT <id> {dims, tris}`):

```sh
/Applications/Blender.app/Contents/MacOS/Blender -b --python assets/blender/l0/l0_wall_straight_a.py
```

### Verified MCP parity (task 0074, Blender 5.3.0, addon 2.1)

Both paths gave `dims [16, 12, 1]`, `tris 12`, one `l0.wall` slot, sockets
`SOCKET_end_neg` at (-8,0,0) and `SOCKET_end_pos` at (8,0,0).

1. Start GUI Blender with the addon enabled and its server started (no `-b`):

   ```sh
   /Applications/Blender.app/Contents/MacOS/Blender --factory-startup --python <start.py>
   ```

   `<start.py>` calls `addon_utils.enable("blender_mcp", default_set=True)`, then
   after a short timer `bpy.ops.blendermcp.start_server()`. Wait for `localhost:9876`.
2. Send `execute_code` over the socket (JSON `{"type": "execute_code", "params": {"code": ...}}`).
   The code must not contain the factory-reset call: the addon refuses it when it
   appears anywhere in the submitted text, including comments, and the refusal
   message says it disconnects the add-on for good. Instead, the run:
   - patches `kit.new_scene` to use `bpy.ops.wm.read_homefile(use_empty=True)` (same
     clear-data loop as `kit.py`), and `kit.save_blend` / `kit.export_fbx` to write to a
     scratch directory, so the committed `.blend` and `assets/exports/` are not touched;
   - reads the script text, replaces `importlib.reload(kit)` with `pass` (a reload
     would undo the patches), and `exec`s it with `__file__` set to the real script path.
3. Headless parity: copy `assets/blender/lib/`, `assets/blender/l0/l0_wall_straight_a.py`,
   `config/scale.json` and `config/assets/materials.json` into a scratch tree with the
   same layout, then run `blender -b --factory-startup --python assets/blender/l0/l0_wall_straight_a.py`
   there. Running it in the worktree would overwrite the tracked `.blend`.
4. Quit Blender from the socket (`bpy.ops.wm.quit_blender()`) when done.

Known gap: `assets/blender/lib/kit.py:new_scene` still calls
`read_factory_settings`, so the script cannot run unpatched under MCP. The fix belongs
in `kit.py` (use `read_homefile(use_empty=True)`), which is a follow-up task.

Then copy the printed dims/tris, sockets and material slots into `config/assets/catalog.json`
and run `lune run tests/run.luau` (includes the catalog check).

### UV tiling and the six-module batch (task 0081)

`kit.finish_mesh` / `kit.add_box` unwrap faces with world-scaled box projection
(`kit.apply_world_uv`): 1 UV unit = the face material's StudsPerTile (`kit.STUDS_PER_TILE`,
overridable by a `studsPerTile` field in materials.json). `l0.wall` = 10 (variant
`l0_wallpaper`). A MeshPart's MaterialVariant follows these UVs, so a mesh wall tiles like a
primitive wall (checked side by side in Studio). Modules: wall_straight, wall_doorway,
wall_corner, pillar_square, light_troffer (frame + lens parts), arch_row (real arch, 168 tris).
Open: no lens material key exists, so the troffer lens uses `l0.ceiling` until one is added.

### Rule: MCP builds, headless exports (task 0087)

Blender MCP is for interactive building and inspection (`look`, dims/tris). Export and
`.blend` saves happen headless (`blender --background --python <module>.py`).

Task 0085 incident: FBX export over MCP failed (the addon's execution context has no
`context.selected_objects`) and a `temp_override` retry crashed the user's Blender.
So `kit.export_fbx` and `kit.save_blend` are no-ops unless `bpy.app.background` is true;
module scripts under MCP build, validate and print `RESULT <id> {dims, tris}` only. There
is no `temp_override` export path; do not add one. `kit.new_scene` already uses
`read_homefile(use_empty=True)`, so modules run unpatched under MCP (the old "known gap"
above is closed).

`materials.json` colours may be float lists (linear) or sRGB hex strings (`"#F2F5E6"`);
`kit.parse_color` converts hex to linear.
