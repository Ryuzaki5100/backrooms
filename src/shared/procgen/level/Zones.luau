--!strict

-- Zones (ADR 0033 D79). A level is a weighted set of zone types; a seeded,
-- wrap-safe field assigns one type to every region; a zone type overrides the
-- generation params (`features`, `ceiling`) and the lighting profile of its
-- region. Surface overrides stay in `style.surfaces.<zoneId>` (the surfaces
-- system owns them).
--
--   config.zones = {
--     scaleBlocks = 3,            -- a zone cell is scaleBlocks x scaleBlocks blocks
--     default = "lobby",          -- the zone of a level with one type, and the fallback
--     types = { { id, weight, title, source?, overrides? = { params?, lighting? } } },
--   }
--
-- Pure: no Roblox API, so it runs under Lune, in Studio and on the client. A level
-- with one zone type never draws: `at` returns the default without hashing, so
-- one-zone output is byte-identical to a level with no zones at all.

local Rand = if script ~= nil then require(script.Parent.Rand) else require("./Rand")
local Common = if script ~= nil
	then require(script.Parent.Parent.features.Common)
	else require("../features/Common")
local World = if script ~= nil then require(script.Parent.Parent.World) else require("../World")

local Zones = {}

-- Cells per generation block (OpenAdditive.DEFAULTS.block; not configurable).
local BLOCK_CELLS = 6
local DEFAULT_ID = "default"

-- What an override may touch. Anything else is a typo and is reported.
local PARAM_KEYS: { [string]: { [string]: boolean } } = {
	features = { pillarGrid = true, hangingWall = true },
	ceiling = { bands = true, zoneBlocks = true },
}
local LIGHTING_KEYS: { [string]: boolean } = {
	clockTime = true,
	brightness = true,
	ambient = true,
	outdoorAmbient = true,
	fogStart = true,
	fogEnd = true,
	fogColor = true,
	exposure = true,
	globalShadows = true,
	environmentDiffuseScale = true,
	environmentSpecularScale = true,
	bloom = true,
	atmosphere = true,
	colorCorrection = true,
}

local function isArray(value: any): boolean
	return type(value) == "table" and value[1] ~= nil
end

-- A copy of `base` with `over` laid on top. Tables merge key by key; lists and
-- scalars in `over` replace. Neither input is mutated.
local function merge(base: any, over: any): any
	if type(base) ~= "table" or type(over) ~= "table" or isArray(base) or isArray(over) then
		return if type(over) == "table" then table.clone(over) else over
	end
	local out = table.clone(base)
	for key, value in pairs(over) do
		out[key] = merge(base[key], value)
	end
	return out
end
Zones.merge = merge

local function isPositiveInteger(value: any): boolean
	return type(value) == "number" and value > 0 and value % 1 == 0
end

local function sortedKeys(map: any): { string }
	local keys = {}
	for key in pairs(map) do
		table.insert(keys, tostring(key))
	end
	table.sort(keys)
	return keys
end

-- Reads -------------------------------------------------------------------------

local function section(config: any): any
	if type(config) == "table" and type(config.zones) == "table" then
		return config.zones
	end
	return nil
end

-- The zone types in config order; one implicit type when the level has none.
function Zones.ids(config: any): { string }
	local zones = section(config)
	if zones == nil or type(zones.types) ~= "table" then
		return { DEFAULT_ID }
	end
	local ids = {}
	for _, entry in ipairs(zones.types) do
		table.insert(ids, entry.id)
	end
	return ids
end

function Zones.default(config: any): string
	local zones = section(config)
	if zones ~= nil and type(zones.default) == "string" then
		return zones.default
	end
	return DEFAULT_ID
end

function Zones.overrides(config: any, zoneId: string): any
	local zones = section(config)
	if zones == nil or type(zones.types) ~= "table" then
		return nil
	end
	for _, entry in ipairs(zones.types) do
		if entry.id == zoneId then
			if type(entry.overrides) == "table" then
				return entry.overrides
			end
			return nil
		end
	end
	return nil
end

-- strategy.params of a config with a zone's `overrides.params` merged over it.
-- The base table itself when the zone has no param overrides.
function Zones.paramsOf(config: any, zoneId: string): any
	local base = (config.strategy and config.strategy.params) or {}
	local overrides = Zones.overrides(config, zoneId)
	if overrides == nil or overrides.params == nil then
		return base
	end
	return merge(base, overrides.params)
end

-- The lighting section with a zone's `overrides.lighting` merged over it.
function Zones.lighting(config: any, zoneId: string): any
	local base = config.lighting or {}
	local overrides = Zones.overrides(config, zoneId)
	if overrides == nil or overrides.lighting == nil then
		return base
	end
	return merge(base, overrides.lighting)
end

-- The field -----------------------------------------------------------------------

type State = {
	ids: { string },
	default: string,
	cumulative: { number },
	total: number,
	single: boolean,
	cell: number,
	params: { [string]: any },
}

local function stateOf(make: any): State
	local cached = make.zoneState
	if cached ~= nil then
		return cached
	end
	local config = make.config
	local zones = section(config)
	local ids = Zones.ids(config)
	local cumulative: { number } = {}
	local total = 0
	if zones ~= nil and type(zones.types) == "table" then
		for _, entry in ipairs(zones.types) do
			total += entry.weight
			table.insert(cumulative, total)
		end
	else
		total = 1
		cumulative = { 1 }
	end
	local state: State = {
		ids = ids,
		default = Zones.default(config),
		cumulative = cumulative,
		total = total,
		single = #ids <= 1,
		cell = ((zones and zones.scaleBlocks) or 1) * make.block,
		params = {},
	}
	make.zoneState = state
	return state
end

-- Whether the level has more than one zone type (so the field is ever drawn).
function Zones.multiple(make: any): boolean
	return not stateOf(make).single
end

-- The zone of world cell (gx, gz). Canonical coordinates, so the two sides of a
-- wrap seam agree. One zone type: the default, no draw.
function Zones.at(make: any, gx: number, gz: number): string
	local state = stateOf(make)
	if state.single then
		return state.default
	end
	local zx = math.floor(Common.canonical(make, gx) / state.cell)
	local zz = math.floor(Common.canonical(make, gz) / state.cell)
	local target = Rand.hash01(make.seed, "zones", zx, zz) * state.total
	for index, upTo in ipairs(state.cumulative) do
		if target < upTo then
			return state.ids[index]
		end
	end
	return state.ids[#state.ids]
end

-- strategy.params with the zone's overrides merged, cached per zone. The world's
-- own params table when the zone has no param overrides.
function Zones.params(make: any, zoneId: string): any
	local state = stateOf(make)
	local cached = state.params[zoneId]
	if cached == nil then
		cached = Zones.paramsOf(make.config, zoneId)
		state.params[zoneId] = cached
	end
	return cached
end

-- Whether a zone is an anchor (task 0094): exempt from Peripheral Shift. Nothing
-- reads it yet; the flag is config only.
function Zones.anchor(config: any, zoneId: string): boolean
	local overrides = Zones.overrides(config, zoneId)
	return overrides ~= nil and overrides.anchor == true
end

-- Share of eligible interior wall faces of a zone that render as arches (task
-- 0094); 0 when the zone has none.
function Zones.archShare(config: any, zoneId: string): number
	local overrides = Zones.overrides(config, zoneId)
	if overrides == nil or type(overrides.arch) ~= "table" then
		return 0
	end
	local share = overrides.arch.share
	return if type(share) == "number" then share else 0
end

-- Validation ----------------------------------------------------------------------

local function checkOverrides(problems: { string }, label: string, overrides: any)
	if type(overrides) ~= "table" then
		table.insert(problems, `{label}: must be an object`)
		return
	end
	for _, key in ipairs(sortedKeys(overrides)) do
		if key ~= "params" and key ~= "lighting" and key ~= "anchor" and key ~= "arch" then
			table.insert(
				problems,
				`{label}.{key}: unknown override (params, lighting, anchor or arch)`
			)
		end
	end
	if overrides.anchor ~= nil and type(overrides.anchor) ~= "boolean" then
		table.insert(problems, `{label}.anchor: must be a boolean`)
	end
	if overrides.arch ~= nil then
		local arch = overrides.arch
		local share = if type(arch) == "table" then arch.share else nil
		if type(arch) ~= "table" or type(share) ~= "number" or share < 0 or share > 1 then
			table.insert(problems, `{label}.arch.share: must be a number from 0 to 1`)
		end
	end
	local params = overrides.params
	if params ~= nil then
		if type(params) ~= "table" then
			table.insert(problems, `{label}.params: must be an object`)
		else
			for _, key in ipairs(sortedKeys(params)) do
				local allowed = PARAM_KEYS[key]
				if allowed == nil then
					table.insert(
						problems,
						`{label}.params.{key}: not overridable (features or ceiling)`
					)
				elseif type(params[key]) ~= "table" then
					table.insert(problems, `{label}.params.{key}: must be an object`)
				else
					for _, inner in ipairs(sortedKeys(params[key])) do
						if not allowed[inner] then
							table.insert(problems, `{label}.params.{key}.{inner}: unknown key`)
						end
					end
				end
			end
		end
	end
	local lighting = overrides.lighting
	if lighting ~= nil then
		if type(lighting) ~= "table" then
			table.insert(problems, `{label}.lighting: must be an object`)
		else
			for _, key in ipairs(sortedKeys(lighting)) do
				if not LIGHTING_KEYS[key] then
					table.insert(problems, `{label}.lighting.{key}: unknown lighting key`)
				end
			end
		end
	end
end

-- Structural problems of `config.zones`; empty when the level has none. The
-- merged params and lighting are checked by the zones system, which can reach
-- the owning validators.
function Zones.validate(config: any): { string }
	if config.zones == nil then
		return {}
	end
	local zones = section(config)
	if zones == nil then
		return { "zones: must be an object" }
	end
	local problems: { string } = {}

	if not isPositiveInteger(zones.scaleBlocks) then
		table.insert(problems, "zones.scaleBlocks: must be a positive integer")
	elseif ((config.world and config.world.boundaryMode) or "wrap") == "wrap" then
		local ok, size = pcall(World.resolve, config)
		if ok then
			local params = (config.strategy and config.strategy.params) or {}
			local chunkCells = params.chunkCells or (config.world and config.world.chunkCells) or 18
			local blocksPerAxis = size.chunks * chunkCells / BLOCK_CELLS
			if blocksPerAxis % zones.scaleBlocks ~= 0 then
				table.insert(
					problems,
					`zones.scaleBlocks: must divide the blocks per axis of a wrapping world ({blocksPerAxis} blocks), got {zones.scaleBlocks}`
				)
			end
		end
	end

	local seen: { [string]: boolean } = {}
	if type(zones.types) ~= "table" or #zones.types == 0 then
		table.insert(problems, "zones.types: must be a non-empty list")
	else
		for index, entry in ipairs(zones.types) do
			local label = `zones.types[{index}]`
			if type(entry) ~= "table" then
				table.insert(problems, `{label}: must be an object`)
				continue
			end
			if type(entry.id) ~= "string" or entry.id == "" then
				table.insert(problems, `{label}.id: must be a non-empty string`)
			else
				label = `zones.types[{entry.id}]`
				if seen[entry.id] then
					table.insert(problems, `{label}: duplicate zone id`)
				end
				seen[entry.id] = true
			end
			if
				type(entry.weight) ~= "number"
				or entry.weight ~= entry.weight
				or entry.weight <= 0
			then
				table.insert(problems, `{label}.weight: must be a number > 0`)
			end
			if type(entry.title) ~= "string" or entry.title == "" then
				table.insert(problems, `{label}.title: must be a non-empty string`)
			end
			if entry.source ~= nil and type(entry.source) ~= "string" then
				table.insert(problems, `{label}.source: must be a string`)
			end
			if entry.overrides ~= nil then
				checkOverrides(problems, `{label}.overrides`, entry.overrides)
			end
		end
	end

	if type(zones.default) ~= "string" or not seen[zones.default] then
		table.insert(problems, `zones.default: '{tostring(zones.default)}' is not a zone id`)
	end
	return problems
end

return Zones
