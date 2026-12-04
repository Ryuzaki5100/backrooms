--!strict

-- Zones (ADR 0033 D79, task 0030): the seeded zone field, per-zone overrides of
-- generation, surfaces and lighting, validation, and Level 0 staying put.

local H = require("../harness")
local OpenAdditive = require("../../src/shared/procgen/strategies/OpenAdditive")
local ChunkRenderer = require("../../src/shared/procgen/grid/ChunkRenderer")
local ChunkLayout = require("../../src/shared/procgen/grid/ChunkLayout")
local Config = require("../../src/shared/procgen/Config")
local Hash = require("../../src/shared/procgen/Hash")
local Level = require("../../src/shared/procgen/level/Level")
local Zones = require("../../src/shared/procgen/level/Zones")
local Surfaces = require("../../src/shared/procgen/level/systems/surfaces")
local lighting = require("../../src/shared/procgen/level/systems/lighting")
local Level0 = require("../../src/config/levels/Level_0")
local fs = require("@lune/fs")
local serde = require("@lune/serde")

local function clone(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for k, v in pairs(value) do
		copy[k] = clone(v)
	end
	return copy
end

local function joined(list: { string }): string
	return table.concat(list, "; ")
end

local function hasProblem(list: { string }, needle: string): boolean
	return string.find(joined(list), needle, 1, true) ~= nil
end

local function baseConfig(): any
	local config = clone(Level0)
	config.world = clone(Level0.world)
	config.world.worldSizeChunks = 3
	config.world.boundaryMode = "wrap" -- the pins predate ADR 0038: Level 0 now ships infinite
	return config
end

-- Level 0 with the two-zone fixture merged over it.
local function fixtureConfig(): any
	local fixture = serde.decode("json", fs.readFile("tests/fixtures/zones/two-zones.json"))
	local config = baseConfig()
	config.zones = clone(fixture.zones)
	-- Level 0 now keeps fog far back (task 0104); zone b needs its own start below its end.
	for _, zoneType in ipairs(config.zones.types) do
		if zoneType.id == "b" then
			zoneType.overrides.lighting.fogStart = 10
		end
	end
	config.style = clone(config.style)
	config.style.surfaces = clone(config.style.surfaces)
	-- Zone b overrides wall and floor. Level 0 no longer locks those as invariant
	-- slots (the Arches zone re-points them, task 0094); the fixture keeps its own
	-- slots for them so it does not depend on that.
	config.style.kit = clone(config.style.kit)
	config.style.kit["fixture.wall"] = "l0.wall"
	config.style.kit["fixture.floor"] = "l0.carpet"
	config.style.surfaces.default = clone(config.style.surfaces.default)
	config.style.surfaces.default.wall = "fixture.wall"
	config.style.surfaces.default.floor = "fixture.floor"
	for zoneId, mapping in pairs(fixture.surfaces) do
		config.style.surfaces[zoneId] = clone(mapping)
	end
	return config
end

-- The render options LevelHost builds.
local function zonedOptions(config: any, make: any): any
	local byZone: { [string]: any } = {}
	return {
		style = { budget = 9000 },
		surfaces = Surfaces.resolve(config),
		zoneAt = function(gx: number, gz: number): string
			return Zones.at(make, gx, gz)
		end,
		surfacesFor = function(zoneId: string): any
			local records = byZone[zoneId]
			if records == nil then
				records = Surfaces.resolve(config, zoneId)
				byZone[zoneId] = records
			end
			return records
		end,
	}
end

-- The field --------------------------------------------------------------------

H.test("the zone field is deterministic and a pure function of (seed, cell)", function()
	local config = fixtureConfig()
	local a = OpenAdditive.world(config, 42)
	local b = OpenAdditive.world(config, 42)
	local differs = false
	local other = OpenAdditive.world(config, 43)
	for gz = -20, 80, 3 do
		for gx = -20, 80, 3 do
			H.eq(Zones.at(a, gx, gz), Zones.at(b, gx, gz), `cell {gx},{gz}`)
			if Zones.at(a, gx, gz) ~= Zones.at(other, gx, gz) then
				differs = true
			end
		end
	end
	H.ok(differs, "a different seed draws a different field")
end)

H.test("the zone field is constant across a zone cell and wraps at the world period", function()
	local make = OpenAdditive.world(fixtureConfig(), 42)
	H.eq(make.boundary, "wrap")
	local cell = 1 * make.block
	for gz = 0, make.period - 1 do
		for gx = 0, make.period - 1 do
			local zone = Zones.at(make, gx, gz)
			H.eq(zone, Zones.at(make, gx + make.period, gz), "one period east")
			H.eq(zone, Zones.at(make, gx, gz - make.period), "one period north")
			H.eq(zone, Zones.at(make, gx - 2 * make.period, gz + make.period), "wrapped twice")
			local originX = math.floor(gx / cell) * cell
			local originZ = math.floor(gz / cell) * cell
			H.eq(zone, Zones.at(make, originX, originZ), "constant over its zone cell")
		end
	end
end)

H.test("weights set the share of each zone type", function()
	local config: any = {
		zones = {
			scaleBlocks = 1,
			default = "x",
			types = {
				{ id = "x", weight = 1, title = "X" },
				{ id = "y", weight = 2, title = "Y" },
				{ id = "z", weight = 5, title = "Z" },
			},
		},
	}
	local make: any = { seed = 7, config = config, block = 6, boundary = "infinite", period = 0 }
	local counts = { x = 0, y = 0, z = 0 }
	local side = 120
	for zz = 0, side - 1 do
		for zx = 0, side - 1 do
			local id = Zones.at(make, zx * 6, zz * 6)
			counts[id] += 1
		end
	end
	local total = side * side
	H.ok(math.abs(counts.x / total - 1 / 8) < 0.02, `x share {counts.x / total}`)
	H.ok(math.abs(counts.y / total - 2 / 8) < 0.02, `y share {counts.y / total}`)
	H.ok(math.abs(counts.z / total - 5 / 8) < 0.02, `z share {counts.z / total}`)
	print(
		string.format(
			"  [zones] %d zone cells: x %.3f (1/8), y %.3f (2/8), z %.3f (5/8)",
			total,
			counts.x / total,
			counts.y / total,
			counts.z / total
		)
	)
end)

H.test("a level with one zone type is always its default and never draws", function()
	-- Level 0 ships two zone types since task 0094 (lobby, arches); the one-zone rule
	-- is checked on the lobby alone.
	local lobbyOnly = baseConfig()
	lobbyOnly.zones.types = { lobbyOnly.zones.types[1] }
	local make = OpenAdditive.world(lobbyOnly, 42)
	H.ok(not Zones.multiple(make), "one zone type draws nothing")
	for gx = -30, 200, 7 do
		H.eq(Zones.at(make, gx, gx * 3), "lobby")
	end
	-- Params are the world's own table, not a merged copy.
	H.ok(Zones.params(make, "lobby") == make.params, "default zone reads make.params")
	local bare = OpenAdditive.world(
		(function()
			local config = baseConfig()
			config.zones = nil
			return config
		end)(),
		42
	)
	H.eq(Zones.at(bare, 5, 5), "default")
end)

H.test("params and lighting merge per zone without touching the level", function()
	local config = fixtureConfig()
	local make = OpenAdditive.world(config, 42)
	local b = Zones.params(make, "b")
	H.eq(b.features.pillarGrid.share, 0.6)
	H.eq(b.features.pillarGrid.spacing, 2)
	H.eq(b.features.hangingWall.share, 0.02, "untouched keys survive")
	H.eq(#b.ceiling.bands, 2)
	H.eq(b.ceiling.zoneBlocks, 1)
	H.eq(config.strategy.params.features.pillarGrid.share, 0.06, "the level is not mutated")
	H.eq(#config.strategy.params.ceiling.bands, 3)
	H.ok(Zones.params(make, "b") == b, "cached per zone")
	H.ok(Zones.params(make, "a") == make.params, "a zone without overrides reads the world")
	local light = Zones.lighting(config, "b")
	H.eq(light.fogEnd, 30)
	H.eq(light.ambient, "#8a8660", "untouched lighting keys survive")
	H.eq(config.lighting.fogEnd, 420)
end)

-- Validation -------------------------------------------------------------------

H.test("Level 0 and the fixture resolve with no problems", function()
	local resolved = Level.resolve(Level0)
	H.eq(#resolved.problems, 0, joined(resolved.problems))
	local fixture = Level.resolve(fixtureConfig())
	H.eq(#fixture.problems, 0, joined(fixture.problems))
	H.eq(#Config.verify(fixtureConfig()), 0, joined(Config.verify(fixtureConfig())))
end)

local function problemsWith(mutate: (any) -> ()): { string }
	local config = fixtureConfig()
	mutate(config)
	return Level.resolve(config).problems
end

H.test("zone validation names every kind of mistake", function()
	local duplicate = problemsWith(function(c)
		c.zones.types[2].id = "a"
	end)
	H.ok(hasProblem(duplicate, "duplicate zone id"), joined(duplicate))

	local noDefault = problemsWith(function(c)
		c.zones.default = "missing"
	end)
	H.ok(hasProblem(noDefault, "zones.default: 'missing' is not a zone id"), joined(noDefault))

	local weight = problemsWith(function(c)
		c.zones.types[1].weight = 0
	end)
	H.ok(hasProblem(weight, "zones.types[a].weight: must be a number > 0"), joined(weight))

	for _, bad in ipairs({ 0, 1.5, -2 }) do
		local scale = problemsWith(function(c)
			c.zones.scaleBlocks = bad
		end)
		H.ok(hasProblem(scale, "zones.scaleBlocks: must be a positive integer"), joined(scale))
	end

	-- 3 chunks x 18 cells / 6 = 9 blocks per axis: 2 does not divide it.
	local wrap = problemsWith(function(c)
		c.zones.scaleBlocks = 2
	end)
	H.ok(hasProblem(wrap, "must divide the blocks per axis of a wrapping world"), joined(wrap))
	local wall = problemsWith(function(c)
		c.zones.scaleBlocks = 2
		c.world.boundaryMode = "wall"
	end)
	H.ok(not hasProblem(wall, "must divide"), "a walled world needs no tiling: " .. joined(wall))

	local empty = problemsWith(function(c)
		c.zones.types = {}
	end)
	H.ok(hasProblem(empty, "zones.types: must be a non-empty list"), joined(empty))

	local title = problemsWith(function(c)
		c.zones.types[1].title = ""
	end)
	H.ok(hasProblem(title, "zones.types[a].title"), joined(title))
end)

H.test("overrides may only touch params and lighting keys that exist", function()
	local unknown = problemsWith(function(c)
		c.zones.types[2].overrides.sound = {}
	end)
	H.ok(hasProblem(unknown, "overrides.sound: unknown override"), joined(unknown))

	local param = problemsWith(function(c)
		c.zones.types[2].overrides.params.terrain = { rise = 9 }
	end)
	H.ok(hasProblem(param, "overrides.params.terrain: not overridable"), joined(param))

	local inner = problemsWith(function(c)
		c.zones.types[2].overrides.params.features.pillarGrid2 = {}
	end)
	H.ok(hasProblem(inner, "overrides.params.features.pillarGrid2: unknown key"), joined(inner))

	local light = problemsWith(function(c)
		c.zones.types[2].overrides.lighting.fogDistance = 4
	end)
	H.ok(hasProblem(light, "overrides.lighting.fogDistance: unknown lighting key"), joined(light))
end)

H.test("merged zone params and lighting go through the owners' validators", function()
	local headroom = problemsWith(function(c)
		c.zones.types[2].overrides.params.ceiling.bands[1].height = 4
	end)
	H.ok(
		hasProblem(headroom, "zones.types[b]: strategy.params.ceiling.bands[1].height"),
		joined(headroom)
	)

	local spacing = problemsWith(function(c)
		c.zones.types[2].overrides.params.features.pillarGrid.spacing = 0
	end)
	H.ok(hasProblem(spacing, "zones.types[b]: features.pillarGrid.spacing"), joined(spacing))

	local fog = problemsWith(function(c)
		c.zones.types[2].overrides.lighting.fogStart = 90
		c.zones.types[2].overrides.lighting.fogEnd = 30
	end)
	H.ok(hasProblem(fog, "zones.types[b]: lighting: fogStart"), joined(fog))
end)

-- The two-zone fixture -----------------------------------------------------------

local function cellsOf(part: any, cell: number): { { number } }?
	local px, pz = part.position[1], part.position[3]
	local sx, sz = part.size[1], part.size[3]
	local function range(center: number, length: number): (number, number)
		return math.floor((center - length / 2) / cell + 0.5),
			math.floor((center + length / 2) / cell + 0.5) - 1
	end
	local cells = {}
	if part.kind == "floor" or part.kind == "ceiling" then
		local x0, x1 = range(px, sx)
		local z0, z1 = range(pz, sz)
		for gz = z0, z1 do
			for gx = x0, x1 do
				table.insert(cells, { gx, gz })
			end
		end
	elseif part.kind == "wall" then
		if sx == 1 then
			-- Vertical wall on a line: it belongs to the cell west of the line.
			local z0, z1 = range(pz, sz)
			for gz = z0, z1 do
				table.insert(cells, { math.floor(px / cell + 0.5) - 1, gz })
			end
		elseif sz == 1 then
			local x0, x1 = range(px, sx)
			for gx = x0, x1 do
				table.insert(cells, { gx, math.floor(pz / cell + 0.5) - 1 })
			end
		else
			-- Solid mass: a run of whole cells.
			local x0, x1 = range(px, sx)
			local z0, z1 = range(pz, sz)
			for gz = z0, z1 do
				for gx = x0, x1 do
					table.insert(cells, { gx, gz })
				end
			end
		end
	elseif part.kind == "ramp" or part.kind == "column" then
		table.insert(cells, { math.floor(px / cell), math.floor(pz / cell) })
	else
		return nil
	end
	return cells
end

local function sameColor(a: { number }, b: { number }): boolean
	return a[1] == b[1] and a[2] == b[2] and a[3] == b[3]
end

H.test("zone b shows every override and no part spans two zones", function()
	local config = fixtureConfig()
	local seed = 42
	local make = OpenAdditive.world(config, seed)
	local options = zonedOptions(config, make)
	local records = {
		a = Surfaces.resolve(config, "a"),
		b = Surfaces.resolve(config, "b"),
	}
	H.ok(
		not sameColor(records.a.wall.color, records.b.wall.color),
		"the fixture's wall override is visible"
	)
	local cell = make.cell
	local n = make.n

	local cellsByZone = { a = 0, b = 0 }
	local columnsByZone = { a = 0, b = 0 }
	local heights: { a: { [number]: number }, b: { [number]: number } } = { a = {}, b = {} }
	local checked, spanning, wrongSurface = 0, 0, 0
	local partsByZone = { a = 0, b = 0 }
	local wallsB, floorsB = 0, 0

	for cz = 0, 2 do
		for cx = 0, 2 do
			local layout = OpenAdditive.layout(make, cx, cz)
			for j = 1, n do
				for i = 1, n do
					local index = ChunkLayout.index(n, i, j)
					local zone = Zones.at(make, cx * n + i - 1, cz * n + j - 1)
					cellsByZone[zone] += 1
					if layout.column[index] then
						columnsByZone[zone] += 1
					end
					if not layout.templateCell[index] then
						local height = layout.height[index]
						heights[zone][height] = (heights[zone][height] or 0) + 1
					end
				end
			end
			for _, part in ipairs(ChunkRenderer.describe(layout, options)) do
				local cells = cellsOf(part, cell)
				if cells == nil then
					continue
				end
				local first = Zones.at(make, cells[1][1], cells[1][2])
				for _, owned in ipairs(cells) do
					if Zones.at(make, owned[1], owned[2]) ~= first then
						spanning += 1
						break
					end
				end
				local expected = records[first][part.surface]
				if expected == nil or not sameColor(part.color, expected.color) then
					wrongSurface += 1
				end
				checked += 1
				partsByZone[first] += 1
				if first == "b" and part.kind == "wall" and part.surface == "wall" then
					wallsB += 1
				end
				if first == "b" and part.kind == "floor" then
					floorsB += 1
				end
			end
		end
	end

	H.eq(spanning, 0, "parts that span two zones")
	H.eq(wrongSurface, 0, "parts whose surface is not their zone's")
	H.ok(partsByZone.a > 50 and partsByZone.b > 50, "both zones render parts")
	H.ok(wallsB > 0 and floorsB > 0, "zone b has walls and floors with the override surfaces")

	-- Ceiling bands: zone b takes 20 / 22, zone a keeps the level's 12 / 14 / 16.
	for height in pairs(heights.b) do
		H.ok(height == 20 or height == 22, `zone b ceiling height {height}`)
	end
	for height in pairs(heights.a) do
		H.ok(height == 12 or height == 14 or height == 16, `zone a ceiling height {height}`)
	end
	H.ok(next(heights.b) ~= nil and next(heights.a) ~= nil, "both zones have cells")

	-- Pillar grid share: 0.6 in b against 0.06 in a.
	local densityA = columnsByZone.a / cellsByZone.a
	local densityB = columnsByZone.b / cellsByZone.b
	H.ok(columnsByZone.b > 0, "zone b has pillar columns")
	H.ok(densityB > 4 * densityA, `column density b {densityB} vs a {densityA}`)

	-- Lighting: the zone's fog distance, the rest inherited.
	local profiles = lighting.resolveZones(config)
	H.eq(profiles.a.fogEnd, 420)
	H.eq(profiles.b.fogEnd, 30)
	H.eq(profiles.b.ambient, profiles.a.ambient)

	print(
		string.format(
			"  [zones] seed %d: %d cells (a %d, b %d), %d parts checked (a %d, b %d), 0 spanning, 0 wrong surface",
			seed,
			cellsByZone.a + cellsByZone.b,
			cellsByZone.a,
			cellsByZone.b,
			checked,
			partsByZone.a,
			partsByZone.b
		)
	)
	print(
		string.format(
			"  [zones] column density a %.4f b %.4f; zone b: %d walls, %d floors with override surfaces",
			densityA,
			densityB,
			wallsB,
			floorsB
		)
	)
end)

H.test("zone overrides change generation only inside their zone", function()
	local config = fixtureConfig()
	local plain = fixtureConfig()
	-- Same level, but zone b carries no overrides: zone a's cells must not change.
	plain.zones.types[2].overrides = nil
	local make = OpenAdditive.world(config, 42)
	local base = OpenAdditive.world(plain, 42)
	local n = make.n
	local compared = 0
	for cz = 0, 2 do
		for cx = 0, 2 do
			local withZones = OpenAdditive.layout(make, cx, cz)
			local without = OpenAdditive.layout(base, cx, cz)
			for j = 1, n do
				for i = 1, n do
					if Zones.at(make, cx * n + i - 1, cz * n + j - 1) == "a" then
						local index = ChunkLayout.index(n, i, j)
						H.eq(withZones.height[index], without.height[index], "zone a height")
						compared += 1
					end
				end
			end
		end
	end
	H.ok(compared > 500, `compared {compared} zone a cells`)
end)

-- Level 0 stays put -----------------------------------------------------------------

local function fingerprint(config: any, seed: number, material: boolean): (string, number)
	local make = OpenAdditive.world(config, seed)
	local lines = {}
	for cz = 0, 2 do
		for cx = 0, 2 do
			local layout = OpenAdditive.layout(make, cx, cz)
			for _, part in ipairs(ChunkRenderer.describe(layout, zonedOptions(config, make))) do
				local fields = if material
					then {
						part.kind,
						part.owner,
						part.material,
						tostring(part.color[1]),
						tostring(part.color[2]),
						tostring(part.color[3]),
						tostring(part.variant),
						tostring(part.reflectance),
						tostring(part.transparency),
						tostring(part.textures),
					}
					else {
						part.kind,
						part.owner,
						tostring(part.size[1]),
						tostring(part.size[2]),
						tostring(part.size[3]),
						tostring(part.position[1]),
						tostring(part.position[2]),
						tostring(part.position[3]),
						tostring(part.yaw),
						tostring(part.wedge or false),
					}
				lines[#lines + 1] = table.concat(fields, "|")
			end
		end
	end
	table.sort(lines)
	return Hash.of(table.concat(lines, "\n")), #lines
end

H.test("Level 0 through the zone-aware renderer keeps its geometry and material pins", function()
	local config = baseConfig()
	local fp42, count42 = fingerprint(config, 42, false)
	-- Task 0094: the Arches zone is on, so seed 42 gains an arch chunk (877 -> 958, then 945 once
	-- arches are walkable and the huge ones raise the ceiling, task 0102). Seed 1337 draws none in this 3x3 world and keeps every pin.
	H.eq(fp42, "da42d18378f6190d", "seed 42 geometry")
	H.eq(count42, 945, "seed 42 parts")
	local fp1337, count1337 = fingerprint(config, 1337, false)
	H.eq(fp1337, "e2ab74785d7724c2", "seed 1337 geometry")
	H.eq(count1337, 795, "seed 1337 parts")
	-- Task 0100: one uniform wallpaper and a lighter carpet change the wall and carpet
	-- colours, and wall.pale now maps to l0.wall, so both material fingerprints move.
	-- The geometry pins above are untouched.
	-- Task 0104: cooler cream wall and paler beige carpet colours move them again.
	H.eq((fingerprint(config, 42, true)), "238f4892b321624c", "seed 42 materials")
	H.eq((fingerprint(config, 1337, true)), "addcd85352bd835d", "seed 1337 materials")

	local flat = baseConfig()
	flat.strategy = clone(Level0.strategy)
	flat.strategy.params.terrain.plateauShare = 0
	flat.strategy.params.terrain.sunkenShare = 0
	flat.strategy.params.terrain.rampChance = 0
	local flat42, flatCount42 = fingerprint(flat, 42, false)
	H.eq(flat42, "ce00346714d756c1", "flat seed 42 geometry")
	H.eq(flatCount42, 876, "flat seed 42 parts")
	local flat1337, flatCount1337 = fingerprint(flat, 1337, false)
	H.eq(flat1337, "445c9222ef834690", "flat seed 1337 geometry")
	H.eq(flatCount1337, 748, "flat seed 1337 parts")
end)
