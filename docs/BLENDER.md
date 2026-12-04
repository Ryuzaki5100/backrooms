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

Run via MCP (GUI Blender, server started): `execute_blender_code` with
`exec(open("<repo>/assets/blender/l0/l0_wall_straight_a.py").read(), {"__file__": "<repo>/assets/blender/l0/l0_wall_straight_a.py"})`,
then `look` to check.

Run headless (same result, prints `RESULT <id> {dims, tris}`):

```sh
/Applications/Blender.app/Contents/MacOS/Blender -b --python assets/blender/l0/l0_wall_straight_a.py
```

Then copy the printed dims/tris, sockets and material slots into `config/assets/catalog.json`
and run `lune run tests/run.luau` (includes the catalog check).
