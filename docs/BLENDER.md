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
