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
	H.eq(records.floor.material, "Fabric")
	H.eq(records.ceiling.material, "SmoothPlastic")
	H.eq(records.ramp.material, "Fabric")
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
	H.eq(base.ramp.material, "Fabric", "ramp -> floor")
	H.eq(base.step.material, "Fabric", "step -> floor")
	H.eq(base.column.material, "Concrete", "column -> wall")
	H.eq(base.soffit.material, "Concrete", "soffit -> wall")
	H.eq(base.hangWall.material, "Concrete", "hangWall -> wall")
	H.eq(base.perimeter.material, "Concrete", "perimeter -> wall")
	H.eq(base.mass.material, "Concrete", "mass -> wall")
	H.eq(base.templateCap.material, "SmoothPlastic", "templateCap -> ceiling")
	H.eq(base.templateBase.material, "Fabric", "templateBase -> floor")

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
	infinite: boolean?
): (string, number)
	local make = OpenAdditive.world(pinConfig(infinite), seed)
	local lines = {}
	for cz = 0, 2 do
		for cx = 0, 2 do
			local layout = OpenAdditive.layout(make, cx, cz)
			local options = { style = { budget = 9000 }, surfaces = surfaces }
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

H.test("Level 0 surfaces render the same materials and colours as the defaults", function()
	local resolved = Surfaces.resolve(Level0)
	for _, seed in ipairs({ 42, 1337 }) do
		local withLibrary, libraryCount = materialFingerprint(seed, resolved)
		local withDefaults, defaultCount = materialFingerprint(seed, nil)
		H.eq(withLibrary, withDefaults, `seed {seed} material fingerprint`)
		H.eq(libraryCount, defaultCount, `seed {seed} part count`)
	end
end)

H.test("material pin: today's per-part materials and colours", function()
	local fp42, count42 = materialFingerprint(42, nil)
	H.eq(count42, 603, "seed 42 part count")
	H.eq(fp42, "466d817d5972ed73", "seed 42 material fingerprint")
	local fp1337, count1337 = materialFingerprint(1337, nil)
	H.eq(count1337, 569, "seed 1337 part count")
	H.eq(fp1337, "9dc6483e2e5781c0", "seed 1337 material fingerprint")
end)

H.test("material pin: Level 0 as shipped (infinite) renders its own materials", function()
	local fp42, count42 = materialFingerprint(42, nil, true)
	H.eq(count42, 602, "seed 42 part count")
	H.eq(fp42, "99fa71865f0ff7d0", "seed 42 material fingerprint")
	local fp1337, count1337 = materialFingerprint(1337, nil, true)
	H.eq(count1337, 571, "seed 1337 part count")
	H.eq(fp1337, "f6250b109f6bae9e", "seed 1337 material fingerprint")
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
