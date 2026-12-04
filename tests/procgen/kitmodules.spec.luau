--!strict

-- Runtime kit modules (ADR 0041 D116, task 0079): the generated Catalog, the
-- `style.modules` level binding, and the renderer's module orders.
--
-- The checks that reject a bad binding (unknown module, no upload, dims that do not
-- fit) live in scripts/gen-config.luau, which exits non-zero; this spec pins the
-- shipped data to the same rules and the schema shape.

local H = require("../harness")
local fs = require("@lune/fs")
local serde = require("@lune/serde")
local ChunkLayout = require("../../src/shared/procgen/grid/ChunkLayout")
local ChunkRenderer = require("../../src/shared/procgen/grid/ChunkRenderer")
local Schema = require("../../tools/Schema")
local Catalog = require("../../src/config/assets/Catalog")
local Level0 = require("../../src/config/levels/Level_0")

local WALL_ASSET_ID: string =
	serde.decode("json", fs.readFile("config/assets/bindings.json")).l0_wall_straight_a.assetId

local MODULE = { id = "l0_wall_straight_a", assetId = WALL_ASSET_ID, dims = { 16, 12, 1 } }

local function json(path: string): any
	return serde.decode("json", fs.readFile(path))
end

local function empty(n: number, cell: number): any
	local layout = ChunkLayout.new(0, 0, n, cell)
	for j = 1, n do
		for i = 1, n do
			layout.height[ChunkLayout.index(n, i, j)] = 12
		end
	end
	return layout
end

local function provider(role: string, _zone: string?): any
	if role == "wall" then
		return MODULE
	end
	return nil
end

local function walls(parts: { any }): { any }
	local out = {}
	for _, part in ipairs(parts) do
		if part.kind == "wall" then
			table.insert(out, part)
		end
	end
	return out
end

local function describe(layout: any, moduleFor: any?): { any }
	return ChunkRenderer.describe(layout, { style = { budget = 200 }, moduleFor = moduleFor })
end

H.test("Catalog holds exactly the uploaded modules, from catalog.json and bindings.json", function()
	local catalog, bindings =
		json("config/assets/catalog.json"), json("config/assets/bindings.json")
	local expected = 0
	for _, module in ipairs(catalog.modules) do
		local binding = bindings[module.id]
		local entry = (Catalog :: any).modules[module.id]
		if binding ~= nil and binding.assetId ~= nil then
			expected += 1
			H.ok(entry ~= nil, module.id .. " is uploaded, so it is in the Catalog")
			H.eq(entry.assetId, binding.assetId, module.id .. " assetId")
			H.eq(entry.slot, module.slot, module.id .. " slot")
			H.eq(entry.pivot, module.pivot, module.id .. " pivot")
			H.eq(
				table.concat(entry.dims, "x"),
				table.concat(module.dims, "x"),
				module.id .. " dims"
			)
			H.eq(entry.materialSlots[1].material, module.materials[1].material, "material")
		else
			H.eq(entry, nil, module.id .. " has no assetId, so it is not in the Catalog")
		end
	end
	local count = 0
	for _ in pairs((Catalog :: any).modules) do
		count += 1
	end
	H.eq(count, expected, "no module beyond the uploaded ones")
	H.eq((Catalog :: any).modules.l0_wall_straight_a.assetId, WALL_ASSET_ID, "the L0 wall asset")
end)

H.test("level-0 binds wall.straight to an uploaded module that fits a cell", function()
	local style: any = (Level0 :: any).style
	H.eq(style.modules["wall.straight"], "l0_wall_straight_a", "binding")
	for slot, id in pairs(style.modules) do
		H.ok(style.kit[slot] ~= nil, slot .. " is a kit slot")
		local module = (Catalog :: any).modules[id]
		H.ok(module ~= nil, id .. " is in the Catalog")
		H.eq(module.dims[1], (Level0 :: any).strategy.params.cell, "length is one cell")
		H.eq(module.dims[3], style.wallThickness or 1, "thickness is the wall thickness")
	end
end)

H.test("the level schema takes style.modules as an object", function()
	-- The in-house validator does not check map values (as for style.kit); gen-config
	-- rejects a non-string or unknown id as an unknown module.
	local schema = json("config/schema.json")
	local function errorsFor(modules: any): { string }
		local config = json("config/levels/level-0.json")
		config.style.modules = modules
		return Schema.validate(schema, config)
	end
	H.eq(#errorsFor({ ["wall.straight"] = "l0_wall_straight_a" }), 0, "valid binding")
	H.ok(#errorsFor("l0_wall_straight_a") > 0, "modules must be an object")
end)

H.test("without a provider the specs carry no module order and keep their count", function()
	local layout = empty(8, 16)
	layout.sealedE[ChunkLayout.index(8, 3, 2)] = true
	layout.sealedS[ChunkLayout.index(8, 5, 4)] = true
	local plain = describe(layout)
	for _, part in ipairs(plain) do
		H.eq(part.module, nil, "no module order")
	end
	H.eq(#describe(layout, function()
		return nil
	end), #plain, "a provider with nothing to offer changes nothing")
	H.eq(#describe(layout, provider), #plain, "modules replace parts one for one")
end)

H.test("a one-cell run along Z orders the module turned 90 degrees at its floor centre", function()
	local layout = empty(8, 16)
	layout.sealedE[ChunkLayout.index(8, 3, 2)] = true
	local run = walls(describe(layout, provider))[1]
	H.ok(run.module ~= nil, "module order")
	H.eq(run.module.id, MODULE.id, "id")
	H.eq(run.module.assetId, MODULE.assetId, "asset")
	H.eq(run.module.yaw, 90, "length runs along Z")
	H.eq(run.module.position[1], 3 * 16, "x on the face between cells 3 and 4")
	H.eq(run.module.position[2], 0, "y is the floor, not the box centre")
	H.eq(run.module.position[3], 1 * 16 + 8, "z is the middle of cell row 2")
	-- The primitive it replaces stays on the spec, for the fallback.
	H.eq(run.size[3], 16, "primitive length")
	H.eq(run.position[2], 6, "primitive centre height")
end)

H.test("a one-cell run along X keeps yaw 0", function()
	local layout = empty(8, 16)
	layout.sealedS[ChunkLayout.index(8, 5, 4)] = true
	local run = walls(describe(layout, provider))[1]
	H.ok(run.module ~= nil, "module order")
	H.eq(run.module.yaw, 0, "length runs along X")
	H.eq(run.module.position[1], 4 * 16 + 8, "x is the middle of cell column 5")
	H.eq(run.module.position[2], 0, "floor")
	H.eq(run.module.position[3], 4 * 16, "z on the face between rows 4 and 5")
end)

H.test("the module sits on the lowest floor of its run", function()
	local layout = empty(8, 16)
	layout.floorY[ChunkLayout.index(8, 3, 2)] = 4
	layout.sealedE[ChunkLayout.index(8, 3, 2)] = true
	for _, part in ipairs(walls(describe(layout, provider))) do
		if part.module ~= nil then
			H.eq(part.module.position[2], part.position[2] - part.size[2] / 2, "bottom of the box")
		end
	end
end)

H.test("longer runs, other heights and variants keep their primitive", function()
	local layout = empty(8, 16)
	for j = 2, 3 do
		layout.sealedE[ChunkLayout.index(8, 3, j)] = true
	end
	for _, part in ipairs(walls(describe(layout, provider))) do
		H.eq(part.module, nil, "a two-cell run is not one module")
	end

	local tall = empty(8, 16)
	for j = 1, 8 do
		for i = 1, 8 do
			tall.height[ChunkLayout.index(8, i, j)] = 14
		end
	end
	tall.sealedE[ChunkLayout.index(8, 3, 2)] = true
	for _, part in ipairs(walls(describe(tall, provider))) do
		H.eq(part.module, nil, "a 14-stud wall is not the 12-stud module")
	end

	local single = empty(8, 16)
	single.sealedE[ChunkLayout.index(8, 3, 2)] = true
	local damaged = ChunkRenderer.describe(single, {
		style = { budget = 200 },
		moduleFor = provider,
		surfaces = { wall = { material = "Concrete", color = { 1, 1, 1 } } },
		variantFor = function(_zone: string?, role: string, _key: string): any
			if role == "wall" then
				return { material = "Concrete", color = { 0.5, 0.5, 0.5 }, variant = "damaged" }
			end
			return nil
		end,
	})
	for _, part in ipairs(walls(damaged)) do
		H.eq(part.module, nil, "a kit variant keeps its primitive")
	end
end)

H.test("a module order wears the slot's surface and is not a template", function()
	local layout = empty(8, 16)
	layout.sealedE[ChunkLayout.index(8, 3, 2)] = true
	local run = walls(ChunkRenderer.describe(layout, {
		style = { budget = 200 },
		moduleFor = provider,
		surfaces = {
			wall = { material = "Concrete", color = { 0.8, 0.8, 0.6 }, variant = "l0_wallpaper" },
		},
	}))[1]
	H.ok(run.module ~= nil, "module order")
	H.eq(run.variant, "l0_wallpaper", "MaterialVariant")
	H.eq(run.material, "Concrete", "base material")
	H.eq(run.canCollide, true, "same collision as the primitive")
	H.eq(run.template, nil, "not a template clone")
end)
