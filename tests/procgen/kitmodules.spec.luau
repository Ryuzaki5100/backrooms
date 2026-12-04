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

-- The module thickness is the heaviest band's (a distribution stands in only where
-- its segment matches, task 0107), or the number.
local function baseThickness(style: any): number
	local value = style.wallThickness
	if type(value) == "number" then
		return value
	end
	if type(value) ~= "table" then
		return 1
	end
	local best, weight = 1, 0
	for _, band in ipairs(value.bands or {}) do
		if (band.weight or 1) > weight then
			best, weight = band.min, band.weight or 1
		end
	end
	return best
end

H.test("level-0 binds wall.straight to an uploaded module that fits a cell", function()
	local style: any = (Level0 :: any).style
	H.eq(style.modules["wall.straight"], "l0_wall_straight_a", "binding")
	for slot, id in pairs(style.modules) do
		if slot == "wall.straight" then
			H.ok(style.kit[slot] ~= nil, slot .. " is a kit slot")
			local module = (Catalog :: any).modules[id]
			H.ok(module ~= nil, id .. " is in the Catalog")
			H.eq(module.dims[1], (Level0 :: any).strategy.params.cell, "length is one cell")
			H.eq(module.dims[3], baseThickness(style), "thickness is the wall thickness")
		end
	end
end)

H.test("level-0 binds columns by height and the ceiling light to a troffer", function()
	local style: any = (Level0 :: any).style
	local heights = {}
	for _, id in ipairs(style.modules.column) do
		local module = (Catalog :: any).modules[id]
		H.ok(module ~= nil, id .. " is in the Catalog")
		H.eq(module.slot, "pillar", id .. " is a pillar module")
		H.eq(module.dims[1], 5, id .. " footprint is columnStuds")
		H.eq(module.dims[3], 5, id .. " footprint is columnStuds")
		H.eq(heights[module.dims[2]], nil, "one module per height")
		heights[module.dims[2]] = id
	end
	H.eq(heights[12], "l0_pillar_square_a", "12")
	H.eq(heights[14], "l0_pillar_square_b", "14")
	H.eq(heights[16], "l0_pillar_square_c", "16")
	local troffer = (Catalog :: any).modules[style.modules["detail.ceiling_light"]]
	H.ok(troffer ~= nil, "troffer is in the Catalog")
	H.eq(troffer.slot, "light", "light module")
	H.eq(troffer.materialSlots[2].material, "l0.light_lens", "lens material")
end)

H.test("level-0 binds doorway to a, b, c: one per height, a cell wide, the opening fits", function()
	local style: any = (Level0 :: any).style
	local openings: any = (Level0 :: any).generate.openings
	local cell = (Level0 :: any).strategy.params.cell
	local heights: { [number]: string } = {}
	H.eq(#style.modules.doorway, 3, "three variants")
	for _, id in ipairs(style.modules.doorway) do
		local module = (Catalog :: any).modules[id]
		H.ok(module ~= nil, id .. " is in the Catalog")
		H.eq(module.slot, "wall", id .. " is a wall-family module")
		H.eq(module.dims[1], cell, id .. " is one cell long")
		H.eq(module.dims[3], baseThickness(style), id .. " is wall thickness thick")
		H.ok(openings.width < module.dims[1], id .. " is wider than the opening")
		H.ok(openings.height < module.dims[2], id .. " is taller than the opening")
		H.eq(heights[module.dims[2]], nil, "one module per height")
		heights[module.dims[2]] = id
	end
	H.eq(heights[12], "l0_wall_doorway_a", "12")
	H.eq(heights[14], "l0_wall_doorway_b", "14")
	H.eq(heights[16], "l0_wall_doorway_c", "16")
	-- Every ceiling band of the level has a doorway of its height.
	for _, band in ipairs((Level0 :: any).strategy.params.ceiling.bands) do
		H.ok(heights[band.height] ~= nil, "a doorway for the " .. band.height .. " stud band")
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

-- Columns (task 0086) -------------------------------------------------------

local function pillar(height: number): any
	local letter = ({ [12] = "a", [14] = "b", [16] = "c" })[height]
	return {
		id = "l0_pillar_square_" .. letter,
		assetId = "pillar" .. height,
		dims = { 5, height, 5 },
	}
end

-- Offers the pillar variant of the asked height, like KitAssets.moduleFor.
local function columnProvider(role: string, _zone: string?, height: number?): any
	if role == "column" and (height == 12 or height == 14 or height == 16) then
		return pillar(height :: number)
	end
	return nil
end

local function columnLayout(height: number, floorY: number?): any
	local layout = empty(8, 16)
	layout.columnStuds = 5
	for j = 1, 8 do
		for i = 1, 8 do
			layout.height[ChunkLayout.index(8, i, j)] = height
			layout.floorY[ChunkLayout.index(8, i, j)] = floorY or 0
		end
	end
	layout.column[ChunkLayout.index(8, 3, 4)] = true
	return layout
end

local function ofKind(parts: { any }, kind: string): { any }
	local out = {}
	for _, part in ipairs(parts) do
		if part.kind == kind then
			table.insert(out, part)
		end
	end
	return out
end

H.test("a column orders the pillar variant whose height matches", function()
	for _, height in ipairs({ 12, 14, 16 }) do
		local column = ofKind(describe(columnLayout(height, 4), columnProvider), "column")[1]
		H.ok(column ~= nil and column.module ~= nil, height .. ": module order")
		H.eq(column.module.id, pillar(height).id, height .. ": variant")
		H.eq(column.module.position[1], 2 * 16 + 8, "x is the middle of cell column 3")
		H.eq(column.module.position[2], 4, "y is the floor under the column")
		H.eq(column.module.position[3], 3 * 16 + 8, "z is the middle of cell row 4")
		H.eq(column.module.yaw, 0, "no yaw")
		-- The primitive stays for the fallback.
		H.eq(column.size[2], height, "primitive height")
		H.eq(column.position[2], 4 + height / 2, "primitive centre")
	end
end)

H.test("a column of an unknown height, or another footprint, keeps its primitive", function()
	local odd = ofKind(describe(columnLayout(13), columnProvider), "column")
	H.eq(#odd, 1, "the column is still built")
	H.eq(odd[1].module, nil, "no variant for 13 studs")

	local thin = columnLayout(12)
	thin.columnStuds = 2
	H.eq(ofKind(describe(thin, columnProvider), "column")[1].module, nil, "2-stud column")
end)

H.test("columns without a provider are unchanged and replace parts one for one", function()
	local layout = columnLayout(12)
	local plain = describe(layout)
	for _, part in ipairs(plain) do
		H.eq(part.module, nil, "no module order")
	end
	H.eq(#describe(layout, columnProvider), #plain, "one MeshPart for one primitive")
end)

-- Troffer (task 0086) -------------------------------------------------------

local TROFFER = {
	id = "l0_light_troffer_a",
	assetId = "troffer",
	dims = { 2.14, 0.4, 4.3 },
}

local function lightProvider(role: string, _zone: string?, _height: number?): any
	if role == "detail.ceiling_light" then
		return TROFFER
	end
	return nil
end

local function lightLayout(): any
	local layout = empty(8, 16)
	layout.floorY[ChunkLayout.index(8, 3, 4)] = 2
	layout.details = {
		{ id = "ceiling_light", cellX = 3, cellZ = 4, x = 40, z = 56, y = 11.7 },
		{ id = "wall_stain", cellX = 5, cellZ = 5, x = 72, z = 72, y = 3 },
	}
	return layout
end

H.test("a ceiling_light detail orders the troffer flush under the ceiling", function()
	local layout = lightLayout()
	local lights = ofKind(describe(layout, lightProvider), "detail")
	H.eq(#lights, 1, "only the bound detail is built outside debug")
	local order = lights[1].module
	H.ok(order ~= nil, "module order")
	H.eq(order.id, TROFFER.id, "id")
	H.eq(order.position[1], 40, "centred on the detail x")
	H.eq(order.position[3], 56, "centred on the detail z")
	H.eq(order.position[2] + TROFFER.dims[2], 2 + 12, "top is the ceiling underside")
	H.eq(order.yaw, 0, "long axis along world Z")
	H.eq(lights[1].canCollide, false, "no collision")
	H.ok(
		math.abs(lights[1].position[2] - (order.position[2] + TROFFER.dims[2] / 2)) < 1e-9,
		"fallback box centre"
	)
end)

H.test("every other lit troffer is a lens-only primitive without a module (task 0104)", function()
	local layout = lightLayout()
	-- Global cell (2, 3) is odd, so the fixture above is lit. (3, 4) -> (2, 4) is even.
	table.insert(
		layout.details,
		{ id = "ceiling_light", cellX = 3, cellZ = 5, x = 40, z = 72, y = 11.7 }
	)
	local parts = describe(layout, lightProvider)
	local frames = ofKind(parts, "detail")
	H.eq(#frames, 2, "both fixtures keep a body")
	local withModule, without = 0, 0
	for _, part in ipairs(frames) do
		if part.module ~= nil then
			withModule += 1
		else
			without += 1
		end
	end
	H.eq(withModule, 1, "one troffer carries the module (and its SurfaceLight)")
	H.eq(without, 1, "the other is a primitive")
	local lenses = ofKind(parts, "detailLens")
	H.eq(#lenses, 1, "the unlit fixture keeps an emissive lens")
	H.eq(lenses[1].material, "Neon", "lens is emissive")
	H.eq(lenses[1].canCollide, false, "lens does not collide")
end)

H.test("details stay out of a non-debug build without a provider", function()
	local layout = lightLayout()
	H.eq(#ofKind(describe(layout), "detail"), 0, "no provider, no details")
	H.eq(#ofKind(
		describe(layout, function()
			return nil
		end),
		"detail"
	), 0, "a provider with nothing to offer, no details")
end)

H.test("a debug build keeps every tile and gives the bound one its module", function()
	local parts = ChunkRenderer.describe(
		lightLayout(),
		{ style = { budget = 200 }, moduleFor = lightProvider, debug = true }
	)
	local tiles = ofKind(parts, "detail")
	H.eq(#tiles, 2, "both debug tiles")
	H.ok(tiles[1].module ~= nil, "the ceiling light tile carries the order")
	H.eq(tiles[2].module, nil, "wall_stain has no module")
	local plain = ChunkRenderer.describe(lightLayout(), { style = { budget = 200 }, debug = true })
	H.eq(#ofKind(plain, "detail"), 2, "same tiles without a provider")
	H.eq(#parts, #plain, "modules replace tiles one for one")
end)

H.test("level-0 binds the arch role to the low, standard and huge arches", function()
	local style: any = (Level0 :: any).style
	H.eq(
		table.concat(style.modules.arch, ","),
		"l0_arch_row_a,l0_arch_row_b,l0_arch_row_c",
		"binding"
	)
	local heights = {}
	for _, id in ipairs(style.modules.arch) do
		local module = (Catalog :: any).modules[id]
		H.ok(module ~= nil, id .. " in the Catalog")
		H.eq(module.slot, "arch", "arch module")
		H.eq(module.dims[1], 16, "one cell long")
		table.insert(heights, module.dims[2])
	end
	H.eq(table.concat(heights, ","), "12,16,36", "one module per ceiling height")
end)

H.test("an arch binding with no loaded module falls back to primitives", function()
	local layout = empty(4, 16)
	local at = ChunkLayout.index(4, 2, 2)
	layout.sealedE[at] = true
	layout.archE[at] = true
	local plain = ChunkRenderer.describe(layout, { style = { budget = 200 } })
	local none = ChunkRenderer.describe(layout, {
		style = { budget = 200 },
		moduleFor = function()
			return nil
		end,
	})
	H.eq(#none, #plain, "same parts without a module")
	for _, part in ipairs(none) do
		H.eq(part.module, nil, "no module order")
	end
	local bound = ChunkRenderer.describe(layout, {
		style = { budget = 200 },
		moduleFor = function(role: string)
			if role == "arch" then
				return { id = "l0_arch_row_a", assetId = "1", dims = { 16, 9, 1.5 } }
			end
			return nil
		end,
	})
	local orders = 0
	for _, part in ipairs(bound) do
		if part.module ~= nil and part.module.id == "l0_arch_row_a" then
			orders += 1
		end
	end
	H.eq(orders, 1, "the arch face orders the module")
end)
