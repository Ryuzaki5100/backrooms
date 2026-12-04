--!strict

-- Kit catalog validator (Lune only). Schema check plus cross-file rules:
-- unique ids, material keys exist, bindings point at catalog modules, tris limit.

local fs = require("@lune/fs")
local serde = require("@lune/serde")

local Schema = require("./Schema")

local CatalogCheck = {}

local TRIS_LIMIT = 20000

local function loadJson(path: string): any
	return serde.decode("json", fs.readFile(path))
end

function CatalogCheck.load(): (any, any, any, any)
	return loadJson("config/catalog.schema.json"),
		loadJson("config/assets/catalog.json"),
		loadJson("config/assets/bindings.json"),
		loadJson("config/assets/materials.json")
end

-- Returns error strings; empty means valid.
function CatalogCheck.check(schema: any, catalog: any, bindings: any, materials: any): { string }
	local errors = Schema.validate(schema, catalog)
	if type(catalog) ~= "table" then
		return errors
	end

	local kitIds: { [string]: boolean } = {}
	for index, kit in ipairs(catalog.kits or {}) do
		if kit.id ~= nil then
			if kitIds[kit.id] then
				table.insert(
					errors,
					"$.kits[" .. (index - 1) .. "].id: duplicate '" .. kit.id .. "'"
				)
			end
			kitIds[kit.id] = true
		end
	end

	local moduleIds: { [string]: boolean } = {}
	local materialTable = if type(materials) == "table" then materials.materials or {} else {}
	for index, module in ipairs(catalog.modules or {}) do
		local at = "$.modules[" .. (index - 1) .. "]"
		if module.id ~= nil then
			if moduleIds[module.id] then
				table.insert(errors, at .. ".id: duplicate '" .. module.id .. "'")
			end
			moduleIds[module.id] = true
		end
		if module.kit ~= nil and not kitIds[module.kit] then
			table.insert(errors, at .. ".kit: unknown kit '" .. tostring(module.kit) .. "'")
		end
		for slotIndex, entry in ipairs(module.materials or {}) do
			if entry.material ~= nil and materialTable[entry.material] == nil then
				table.insert(
					errors,
					at
						.. ".materials["
						.. (slotIndex - 1)
						.. "].material: unknown material key '"
						.. tostring(entry.material)
						.. "'"
				)
			end
		end
		if type(module.tris) == "number" and module.tris > TRIS_LIMIT then
			table.insert(errors, at .. ".tris: above limit " .. TRIS_LIMIT)
		end
	end

	if type(bindings) == "table" then
		for key in pairs(bindings) do
			if not moduleIds[key] then
				table.insert(errors, "$bindings." .. tostring(key) .. ": not a catalog module")
			end
		end
	end

	return errors
end

return CatalogCheck
