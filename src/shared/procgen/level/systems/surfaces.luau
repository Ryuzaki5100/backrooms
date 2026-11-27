--!strict

-- Surface roles and the shared material library (ADR 0033 D77).
--
-- A level maps each renderer role (floor, wall, ...) to a material id under
-- `style.surfaces.default`; the ids live in the library `config/assets/materials.json`
-- (generated to `src/config/assets/Materials.luau`). `surfaces.resolve` turns that
-- mapping into the renderer-shaped records `ChunkRenderer.describe` takes as
-- `options.surfaces`. Zone overrides (task 0030) are `style.surfaces.<zoneId>`
-- tables with the same shape; a zone's roles win over `default`.
--
-- Pure: no Roblox API, so it runs under Lune and in Studio alike.

local Materials = if script ~= nil
	then require(
		(game :: any)
			:GetService("ReplicatedStorage")
			:WaitForChild("Config")
			:WaitForChild("assets")
			:WaitForChild("Materials")
	)
	else require("../../../../config/assets/Materials")

export type Library = { schema: number?, materials: { [string]: any } }

-- A resolved surface: what ChunkRenderer copies onto a spec and Build applies.
export type Record = {
	material: string,
	color: { number },
	variant: string?,
	reflectance: number?,
	transparency: number?,
	textures: { any }?,
}

local surfaces: any = {}

-- The renderer's fixed role list.
surfaces.ROLES = {
	"floor",
	"ceiling",
	"wall",
	"ramp",
	"step",
	"column",
	"soffit",
	"hangWall",
	"perimeter",
	"mass",
	"templateCap",
	"templateBase",
} :: { string }

-- A role with no mapping borrows another role's, exactly as the renderer did
-- before roles existed. floor, ceiling and wall have no fallback.
surfaces.FALLBACK = {
	ramp = "floor",
	step = "floor",
	column = "wall",
	soffit = "wall",
	hangWall = "wall",
	perimeter = "wall",
	mass = "wall",
	templateCap = "ceiling",
	templateBase = "floor",
} :: { [string]: string }

local ROLE_SET: { [string]: boolean } = {}
for _, role in ipairs(surfaces.ROLES) do
	ROLE_SET[role] = true
end

local BASE_MATERIALS: { [string]: boolean } = {}
for _, name in ipairs({
	"Plastic",
	"SmoothPlastic",
	"Wood",
	"WoodPlanks",
	"Marble",
	"Basalt",
	"Slate",
	"CrackedLava",
	"Concrete",
	"Limestone",
	"Granite",
	"Pavement",
	"Brick",
	"Pebble",
	"Cobblestone",
	"Rock",
	"Sandstone",
	"CorrodedMetal",
	"DiamondPlate",
	"Foil",
	"Metal",
	"Grass",
	"LeafyGrass",
	"Sand",
	"Fabric",
	"Snow",
	"Mud",
	"Ground",
	"Asphalt",
	"Salt",
	"Ice",
	"Glacier",
	"Glass",
	"Neon",
	"ForceField",
	"Cardboard",
	"Carpet",
	"CeramicTiles",
	"ClayRoofTiles",
	"RoofShingles",
	"Leather",
	"Plaster",
	"Rubber",
}) do
	BASE_MATERIALS[name] = true
end

local FACES: { [string]: boolean } = {
	Top = true,
	Bottom = true,
	Front = true,
	Back = true,
	Left = true,
	Right = true,
	all = true,
}

-- "#rrggbb" or {r, g, b} floats in 0..1 -> {r, g, b}; nil when malformed.
local function toRgb(value: any): { number }?
	if type(value) == "string" then
		local r, g, b = string.match(value, "^#(%x%x)(%x%x)(%x%x)$")
		if r == nil or g == nil or b == nil then
			return nil
		end
		return {
			(tonumber(r, 16) :: number) / 255,
			(tonumber(g, 16) :: number) / 255,
			(tonumber(b, 16) :: number) / 255,
		}
	end
	if type(value) == "table" and #value == 3 then
		for i = 1, 3 do
			local channel = value[i]
			if type(channel) ~= "number" or channel < 0 or channel > 1 then
				return nil
			end
		end
		return { value[1], value[2], value[3] }
	end
	return nil
end

local function unitNumber(value: any): boolean
	return type(value) == "number" and value >= 0 and value <= 1
end

-- Problems with one library entry, each prefixed by `label`.
local function checkMaterial(label: string, def: any, out: { string })
	if type(def) ~= "table" then
		table.insert(out, `{label}: must be an object`)
		return
	end
	if type(def.base) ~= "string" or not BASE_MATERIALS[def.base] then
		table.insert(out, `{label}: unknown base material '{tostring(def.base)}'`)
	end
	if toRgb(def.color) == nil then
		table.insert(out, `{label}: color must be '#rrggbb' or three floats in 0..1`)
	end
	if def.variant ~= nil and (type(def.variant) ~= "string" or def.variant == "") then
		table.insert(out, `{label}: variant must be a non-empty string`)
	end
	if def.reflectance ~= nil and not unitNumber(def.reflectance) then
		table.insert(out, `{label}: reflectance must be a number in 0..1`)
	end
	if def.transparency ~= nil and not unitNumber(def.transparency) then
		table.insert(out, `{label}: transparency must be a number in 0..1`)
	end
	if def.textures ~= nil then
		if type(def.textures) ~= "table" then
			table.insert(out, `{label}: textures must be a list`)
			return
		end
		for index, texture in ipairs(def.textures) do
			local at = `{label}.textures[{index}]`
			if type(texture) ~= "table" then
				table.insert(out, `{at}: must be an object`)
				continue
			end
			if type(texture.face) ~= "string" or not FACES[texture.face] then
				table.insert(out, `{at}: unknown face '{tostring(texture.face)}'`)
			end
			if type(texture.texture) ~= "string" or texture.texture == "" then
				table.insert(out, `{at}: texture must be an asset id string`)
			end
			if type(texture.studsU) ~= "number" or texture.studsU <= 0 then
				table.insert(out, `{at}: studsU must be a positive number`)
			end
			if type(texture.studsV) ~= "number" or texture.studsV <= 0 then
				table.insert(out, `{at}: studsV must be a positive number`)
			end
			if texture.color3 ~= nil and toRgb(texture.color3) == nil then
				table.insert(out, `{at}: color3 must be '#rrggbb' or three floats in 0..1`)
			end
			if texture.transparency ~= nil and not unitNumber(texture.transparency) then
				table.insert(out, `{at}: transparency must be a number in 0..1`)
			end
		end
	end
end

-- Problems with a whole library; empty means valid.
function surfaces.validateLibrary(library: any): { string }
	local out: { string } = {}
	if type(library) ~= "table" or type(library.materials) ~= "table" then
		return { "library: missing materials table" }
	end
	local ids = {}
	for id in pairs(library.materials) do
		table.insert(ids, tostring(id))
	end
	table.sort(ids)
	for _, id in ipairs(ids) do
		checkMaterial(`material '{id}'`, library.materials[id], out)
	end
	return out
end

local function copyTexture(texture: any): any
	local copy = table.clone(texture)
	if texture.color3 ~= nil then
		copy.color3 = toRgb(texture.color3)
	end
	return copy
end

-- Library entry -> renderer record (colour normalised to {r, g, b}).
local function toRecord(def: any): Record?
	local color = toRgb(def.color)
	if type(def.base) ~= "string" or color == nil then
		return nil
	end
	local record: any = { material = def.base, color = color }
	record.variant = def.variant
	record.reflectance = def.reflectance
	record.transparency = def.transparency
	if def.textures ~= nil then
		local textures = {}
		for _, texture in ipairs(def.textures) do
			table.insert(textures, copyTexture(texture))
		end
		record.textures = textures
	end
	return record
end

-- style.surfaces: { default = { <role> = <id> }, <zoneId> = { <role> = <id> } }.
local function validate(section: any, _level: any): { string }
	local out: { string } = {}
	if type(section) ~= "table" then
		return { "style.surfaces must be an object" }
	end
	local library: any = Materials
	local names = {}
	for name in pairs(section) do
		table.insert(names, tostring(name))
	end
	table.sort(names)
	for _, name in ipairs(names) do
		local mapping = section[name]
		if type(mapping) ~= "table" then
			table.insert(out, `style.surfaces.{name} must be an object`)
			continue
		end
		local roles = {}
		for role in pairs(mapping) do
			table.insert(roles, tostring(role))
		end
		table.sort(roles)
		for _, role in ipairs(roles) do
			local id = mapping[role]
			if not ROLE_SET[role] then
				table.insert(out, `style.surfaces.{name}.{role}: unknown surface role`)
			elseif type(id) ~= "string" then
				table.insert(out, `style.surfaces.{name}.{role}: material id must be a string`)
			elseif library.materials[id] == nil then
				table.insert(out, `style.surfaces.{name}.{role}: unknown material id '{id}'`)
			end
		end
	end
	for _, problem in ipairs(surfaces.validateLibrary(library)) do
		table.insert(out, problem)
	end
	return out
end

-- Role -> record for a level, with a zone's overrides applied over `default`.
-- Only resolvable roles appear: an unmapped role takes its FALLBACK role's
-- record, and floor / ceiling / wall with no mapping are left out so the
-- renderer keeps its own defaults. Unknown ids are skipped (validate reports
-- them).
function surfaces.resolve(level: any, zoneId: string?, library: Library?): { [string]: Record }
	local lib: any = library or Materials
	local style = if type(level) == "table" then level.style else nil
	local section = if type(style) == "table" then style.surfaces else nil
	local out: { [string]: Record } = {}
	if type(section) ~= "table" then
		return out
	end
	local default: any = if type(section.default) == "table" then section.default else {}
	local zone: any = if zoneId ~= nil and type(section[zoneId]) == "table"
		then section[zoneId]
		else nil

	local function idOf(role: string): string?
		local id = if zone ~= nil then zone[role] else nil
		if id == nil then
			id = default[role]
		end
		return id
	end

	local function recordOf(role: string): Record?
		local id = idOf(role)
		if id ~= nil then
			local def = lib.materials[id]
			if def == nil then
				return nil
			end
			return toRecord(def)
		end
		local fallback = surfaces.FALLBACK[role]
		if fallback ~= nil then
			return recordOf(fallback)
		end
		return nil
	end

	for _, role in ipairs(surfaces.ROLES) do
		local record = recordOf(role)
		if record ~= nil then
			out[role] = record
		end
	end
	return out
end

surfaces.id = "surfaces"
surfaces.owns = { "style.surfaces" }
surfaces.phase = "render"
surfaces.stage = "surfaces"
surfaces.status = "active"
surfaces.validate = validate

return surfaces
