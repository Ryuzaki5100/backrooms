--!strict

-- Surface roles and the material library (ADR 0033 D77, task 0028).

local H = require("../harness")
local OpenAdditive = require("../../src/shared/procgen/strategies/OpenAdditive")
local ChunkRenderer = require("../../src/shared/procgen/grid/ChunkRenderer")
local Hash = require("../../src/shared/procgen/Hash")
local Level = require("../../src/shared/procgen/level/Level")
local Surfaces = require("../../src/shared/procgen/level/systems/surfaces")
local Materials = require("../../src/config/assets/Materials")
local Level0 = require("../../src/config/levels/Level_0")
local ConfigGen = require("../../tools/ConfigGen")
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

H.test("the shipped library is valid", function()
	H.eq(#Surfaces.validateLibrary(Materials), 0, joined(Surfaces.validateLibrary(Materials)))
	local schema = serde.decode("json", fs.readFile("config/materials.schema.json"))
	local library = serde.decode("json", fs.readFile("config/assets/materials.json"))
	local errors = ConfigGen.validateMaterials(schema, library)
	H.eq(#errors, 0, joined(errors))
end)

H.test("a bad base material, colour or texture is reported", function()
	local library = clone(Materials)
	library.materials["bad.base"] = { base = "Unobtainium", color = { 0.5, 0.5, 0.5 } }
	library.materials["bad.color"] = { base = "Concrete", color = "red" }
	library.materials["bad.range"] = { base = "Concrete", color = { 0.5, 2, 0.5 } }
	library.materials["bad.texture"] = {
		base = "Concrete",
		color = "#808080",
		textures = { { face = "Sideways", texture = "rbxassetid://1", studsU = 4, studsV = 0 } },
	}
	local problems = Surfaces.validateLibrary(library)
	H.ok(hasProblem(problems, "'bad.base': unknown base material 'Unobtainium'"), joined(problems))
	H.ok(hasProblem(problems, "'bad.color': color must be"), joined(problems))
	H.ok(hasProblem(problems, "'bad.range': color must be"), joined(problems))
	H.ok(hasProblem(problems, "unknown face 'Sideways'"), joined(problems))
	H.ok(hasProblem(problems, "studsV must be a positive number"), joined(problems))

	local schema = serde.decode("json", fs.readFile("config/materials.schema.json"))
	local errors = ConfigGen.validateMaterials(schema, library)
	H.ok(hasProblem(errors, "bad.base.base"), joined(errors))
	H.ok(hasProblem(errors, "bad.color.color"), joined(errors))
	H.ok(hasProblem(errors, "bad.texture.textures"), joined(errors))
end)

H.test("hex colours and texture extras resolve to renderer records", function()
	local library = {
		materials = {
			rich = {
				base = "Brick",
				color = "#ff8000",
				variant = "Wallpaper",
				reflectance = 0.1,
				transparency = 0.2,
				textures = {
					{
						face = "all",
						texture = "rbxassetid://1",
						studsU = 4,
						studsV = 4,
						color3 = "#000000",
					},
				},
			},
		},
	}
	local level = { style = { surfaces = { default = { wall = "rich" } } } }
	local record = Surfaces.resolve(level, nil, library).wall
	H.eq(record.material, "Brick")
	H.eq(record.color[1], 1)
	H.eq(record.color[3], 0)
	H.ok(math.abs(record.color[2] - 128 / 255) < 1e-9, "green channel")
	H.eq(record.variant, "Wallpaper")
	H.eq(record.reflectance, 0.1)
	H.eq(record.transparency, 0.2)
	local textures = record.textures :: any
	H.eq(textures[1].color3[1], 0, "texture hex colour is normalised")
	H.eq(textures[1].face, "all")
end)

H.test("an unknown id or role is a Level.resolve problem", function()
	local config = clone(Level0)
	config.style.surfaces.default.wall = "nope.wall"
	config.style.surfaces.default.skirting = "l0.wall"
	local problems = Level.resolve(config).problems
	H.ok(hasProblem(problems, "style.surfaces.default.wall: unknown material id 'nope.wall'"))
	H.ok(hasProblem(problems, "style.surfaces.default.skirting: unknown surface role"))
end)

H.test("Level 0 resolves with no problems and maps every role", function()
	local resolved = Level.resolve(Level0)
	H.eq(#resolved.problems, 0, joined(resolved.problems))
	local records = Surfaces.resolve(Level0)
	for _, role in ipairs(Surfaces.ROLES) do
		H.ok(records[role] ~= nil, "role " .. role)
	end
	H.eq(records.wall.material, "Concrete")
	H.eq(records.floor.material, "Carpet")
	H.eq(records.ceiling.material, "SmoothPlastic")
	H.eq(records.ramp.material, "Carpet")
	H.eq(records.templateCap.material, "SmoothPlastic")
end)

H.test("unmapped roles fall back, and zones override per region", function()
	local level = {
		style = {
			surfaces = {
				default = { wall = "l0.wall", floor = "l0.carpet", ceiling = "l0.ceiling" },
				pool = { floor = "l0.ceiling" },
			},
		},
	}
	local base = Surfaces.resolve(level)
	H.eq(base.ramp.material, "Carpet", "ramp -> floor")
	H.eq(base.step.material, "Carpet", "step -> floor")
	H.eq(base.column.material, "Concrete", "column -> wall")
	H.eq(base.soffit.material, "Concrete", "soffit -> wall")
	H.eq(base.hangWall.material, "Concrete", "hangWall -> wall")
	H.eq(base.perimeter.material, "Concrete", "perimeter -> wall")
	H.eq(base.mass.material, "Concrete", "mass -> wall")
	H.eq(base.templateCap.material, "SmoothPlastic", "templateCap -> ceiling")
	H.eq(base.templateBase.material, "Carpet", "templateBase -> floor")

	local pool = Surfaces.resolve(level, "pool")
	H.eq(pool.floor.material, "SmoothPlastic", "zone floor")
	H.eq(pool.ramp.material, "SmoothPlastic", "zone floor reaches its fallbacks")
	H.eq(pool.wall.material, "Concrete", "zone keeps default wall")

	-- A level with no surfaces resolves to nothing; the renderer keeps its defaults.
	H.eq(next(Surfaces.resolve({})), nil)
end)

local function pinConfig(infinite: boolean?): any
	local config = clone(Level0)
	config.world = clone(Level0.world)
	config.world.worldSizeChunks = 3
	if not infinite then
		config.world.boundaryMode = "wrap" -- the pins predate ADR 0038: Level 0 now ships infinite
	end
	return config
end

-- Hash of (kind, owner, material, colour) for every spec over 3x3 chunks.
local function materialFingerprint(
	seed: number,
	surfaces: any?,
	infinite: boolean?,
	variantSeed: number?
): (string, number)
	local make = OpenAdditive.world(pinConfig(infinite), seed)
	local lines = {}
	for cz = 0, 2 do
		for cx = 0, 2 do
			local layout = OpenAdditive.layout(make, cx, cz)
			local options: any = { style = { budget = 9000 }, surfaces = surfaces }
			if variantSeed ~= nil then
				options.variantFor = function(zoneId: string?, role: string, key: string): any
					return Surfaces.variantFor(Level0, role, zoneId, variantSeed, key)
				end
			end
			for _, part in ipairs(ChunkRenderer.describe(layout, options)) do
				lines[#lines + 1] = table.concat({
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
				}, "|")
			end
		end
	end
	table.sort(lines)
	return Hash.of(table.concat(lines, "\n")), #lines
end

-- Level 0's kit now differs from the renderer defaults on purpose (task 0059):
-- carpet base Fabric -> Carpet and the art-bible palette tints. Geometry is the same.
H.test("Level 0 surfaces keep the defaults' part count and change only materials", function()
	local resolved = Surfaces.resolve(Level0)
	for _, seed in ipairs({ 42, 1337 }) do
		local withLibrary, libraryCount = materialFingerprint(seed, resolved)
		local withDefaults, defaultCount = materialFingerprint(seed, nil)
		H.ok(withLibrary ~= withDefaults, `seed {seed} palette differs from defaults`)
		H.eq(libraryCount, defaultCount, `seed {seed} part count`)
	end
end)

H.test("material pin: today's per-part materials and colours", function()
	local fp42, count42 = materialFingerprint(42, nil)
	-- Task 0094: seed 42 gains an arch chunk (877 -> 958); task 0102 (walkable arches,
	-- raised huge-arch ceiling) moves it to 945. Seed 1337 is unmoved.
	H.eq(count42, 945, "seed 42 part count")
	H.eq(fp42, "10f851809cc2b866", "seed 42 material fingerprint")
	local fp1337, count1337 = materialFingerprint(1337, nil)
	H.eq(count1337, 795, "seed 1337 part count")
	H.eq(fp1337, "6bb95ff3f99613c1", "seed 1337 material fingerprint")
end)

H.test("material pin: Level 0 as shipped (infinite) renders its own materials", function()
	local fp42, count42 = materialFingerprint(42, nil, true)
	-- Task 0094: the infinite Level 0 gains the same arch chunk (876 -> 957); task 0102 -> 945.
	H.eq(count42, 945, "seed 42 part count")
	H.eq(fp42, "f87277fe1005d298", "seed 42 material fingerprint")
	local fp1337, count1337 = materialFingerprint(1337, nil, true)
	H.eq(count1337, 797, "seed 1337 part count")
	H.eq(fp1337, "855f956d4cebf447", "seed 1337 material fingerprint")
end)

H.test("every spec carries its surface role, and a role override reaches only that role", function()
	local make = OpenAdditive.world(pinConfig(), 42)
	local override = Surfaces.resolve(Level0)
	override.column = { material = "Brick", color = { 1, 0, 0 } }
	override.perimeter = { material = "Metal", color = { 0, 1, 0 }, variant = "Steel" }
	local roles: { [string]: boolean } = {}
	for _, role in ipairs(Surfaces.ROLES) do
		roles[role] = true
	end
	local seen: { [string]: number } = {}
	for cz = 0, 2 do
		for cx = 0, 2 do
			local layout = OpenAdditive.layout(make, cx, cz)
			local options = {
				style = { budget = 9000 },
				surfaces = override,
				enclosure = "perimeter",
				worldChunks = 3,
			}
			for _, part in ipairs(ChunkRenderer.describe(layout, options)) do
				H.ok(roles[part.surface] == true, "role " .. tostring(part.surface))
				seen[part.surface] = (seen[part.surface] or 0) + 1
				if part.surface == "column" then
					H.eq(part.material, "Brick")
				elseif part.surface == "perimeter" then
					H.eq(part.material, "Metal")
					H.eq(part.variant, "Steel")
				elseif part.surface == "wall" then
					H.eq(part.material, "Concrete")
				end
			end
		end
	end
	for _, role in ipairs({ "floor", "ceiling", "wall", "perimeter", "templateCap" }) do
		H.ok((seen[role] or 0) > 0, "emitted role " .. role)
	end
end)

-- Kit variants in built parts (ADR 0039 D102, task 0059) ---------------------------

local function recordOf(slot: string): any
	return Materials.materials[(Level0.style.kit :: any)[slot]]
end

local function sameColor(color: { number }, def: any): boolean
	return math.abs(color[1] - def.color[1]) < 1e-9
		and math.abs(color[2] - def.color[2]) < 1e-9
		and math.abs(color[3] - def.color[3]) < 1e-9
end

H.test("Level 0 variant shares in built parts track the configured weights", function()
	local resolved = Surfaces.resolve(Level0)
	local variantOf = {
		floor = recordOf("floor.carpet_stained"),
		wall = recordOf("wall.damaged"),
		ceiling = recordOf("ceiling.damaged"),
	}
	-- Task 0100: floor and wall variants are off (one uniform wallpaper and carpet).
	local weight = { floor = 0, wall = 0, ceiling = 0.1 }
	local total: { [string]: number } = { floor = 0, wall = 0, ceiling = 0 }
	local hits: { [string]: number } = { floor = 0, wall = 0, ceiling = 0 }
	for seed = 1, 10 do
		local make = OpenAdditive.world(pinConfig(true), seed)
		for cz = 0, 2 do
			for cx = 0, 2 do
				local options = {
					style = { budget = 9000 },
					surfaces = resolved,
					variantFor = function(zoneId: string?, role: string, key: string): any
						return Surfaces.variantFor(Level0, role, zoneId, seed, key)
					end,
				}
				local layout = OpenAdditive.layout(make, cx, cz)
				for _, part in ipairs(ChunkRenderer.describe(layout, options)) do
					local role = part.surface
					-- Doorway frames (task 0093) are sub-cell pieces that never take
					-- a damaged variant; they are not part of the wall population.
					local isDoorPiece = part.kind == "doorJamb"
						or part.kind == "doorHeader"
						or part.kind == "doorway"
					if total[role] ~= nil and not isDoorPiece then
						total[role] += 1
						if sameColor(part.color, variantOf[role]) then
							hits[role] += 1
						end
					end
				end
			end
		end
	end
	for role, expected in pairs(weight) do
		H.ok(total[role] > 100, `{role}: enough parts ({total[role]})`)
		local share = hits[role] / total[role]
		H.ok(
			math.abs(share - expected) <= 0.05,
			`{role} variant share {share} not within 0.05 of {expected}`
		)
	end
end)

H.test("variant draws are deterministic per seed and differ across seeds", function()
	local resolved = Surfaces.resolve(Level0)
	local a, countA = materialFingerprint(42, resolved, true, 42)
	local b, countB = materialFingerprint(42, resolved, true, 42)
	local other = materialFingerprint(42, resolved, true, 43)
	H.eq(a, b)
	H.eq(countA, countB)
	H.ok(a ~= other, "another seed draws other variants")
	H.ok(a ~= (materialFingerprint(42, resolved, true)), "variants change the output")
end)

H.test("variant keys are world cells, so a border cell draws the same from either chunk", function()
	local resolved = Surfaces.resolve(Level0)
	local make = OpenAdditive.world(pinConfig(true), 42)
	local n = OpenAdditive.layout(make, 0, 0).n
	local choice: { [string]: string } = {}
	for _, cx in ipairs({ 0, 1 }) do
		local seen: { [string]: boolean } = {}
		local options = {
			style = { budget = 9000 },
			surfaces = resolved,
			variantFor = function(zoneId: string?, role: string, key: string): any
				local record = Surfaces.variantFor(Level0, role, zoneId, 42, key)
				local text = if record == nil then "base" else record.material .. record.color[1]
				-- The same key must always draw the same variant.
				H.eq(choice[key] or text, text, key)
				choice[key] = text
				seen[key] = true
				local x = tonumber(string.split(key, ":")[2]) :: number
				H.ok(x >= cx * n and x < (cx + 1) * n, `key {key} lies in chunk {cx}`)
				return record
			end,
		}
		ChunkRenderer.describe(OpenAdditive.layout(make, cx, 0), options)
		H.ok(next(seen) ~= nil, "keys drawn")
	end
end)
