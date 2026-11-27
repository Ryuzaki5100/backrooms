--!strict

-- Zones (ADR 0033 D79): a weighted set of zone types and the seeded field that
-- assigns one per region. The field itself is `level/Zones` (pure); the consumers
-- are generation (OpenAdditive block bands, Structures), render (ChunkRenderer
-- surfaces) and runtime (lighting, ClientLevel). This system owns the section and
-- checks that every zone's merged params and lighting still pass their owners'
-- validators.

local Zones = if script ~= nil then require(script.Parent.Parent.Zones) else require("../Zones")
local Features = if script ~= nil
	then require(script.Parent.Parent.Parent.features.Features)
	else require("../../features/Features")
local Structures = if script ~= nil
	then require(script.Parent.Parent.Parent.features.Structures)
	else require("../../features/Structures")
local lighting = if script ~= nil then require(script.Parent.lighting) else require("./lighting")

local function validate(_section: any, level: any): { string }
	local problems = Zones.validate(level)
	if #problems > 0 or type(level.zones) ~= "table" then
		return problems
	end
	for _, id in ipairs(Zones.ids(level)) do
		local overrides = Zones.overrides(level, id)
		if overrides == nil then
			continue
		end
		local prefix = `zones.types[{id}]: `
		if overrides.params ~= nil then
			local merged = table.clone(level)
			merged.strategy = table.clone(level.strategy or {})
			merged.strategy.params = Zones.paramsOf(level, id)
			for _, message in ipairs(Features.validateCeiling(merged)) do
				table.insert(problems, prefix .. message)
			end
			for _, message in ipairs(Structures.validate(merged.strategy.params.features)) do
				table.insert(problems, prefix .. message)
			end
		end
		if overrides.lighting ~= nil then
			for _, message in ipairs(lighting.validate(Zones.lighting(level, id))) do
				table.insert(problems, prefix .. message)
			end
		end
	end
	return problems
end

return {
	id = "zones",
	owns = { "zones" },
	phase = "generate",
	stage = "field",
	status = "active",
	validate = validate,
}
