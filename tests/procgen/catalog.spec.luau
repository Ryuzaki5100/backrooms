--!strict

local H = require("../harness")
local CatalogCheck = require("../../tools/CatalogCheck")

local schema, catalog, bindings, materials = CatalogCheck.load()

local function clone(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for key, item in pairs(value) do
		copy[key] = clone(item)
	end
	return copy
end

local function hasError(errors: { string }, needle: string): boolean
	for _, message in ipairs(errors) do
		if string.find(message, needle, 1, true) then
			return true
		end
	end
	return false
end

H.test("shipped catalog and bindings validate", function()
	local errors = CatalogCheck.check(schema, catalog, bindings, materials)
	H.eq(#errors, 0, "errors: " .. table.concat(errors, " | "))
end)

H.test("a duplicated module id fails", function()
	local broken = clone(catalog)
	table.insert(broken.modules, clone(broken.modules[1]))
	H.ok(hasError(CatalogCheck.check(schema, broken, bindings, materials), "duplicate"), "dup")
end)

H.test("an unknown material key fails", function()
	local broken = clone(catalog)
	broken.modules[1].materials[1].material = "l0.nope"
	H.ok(
		hasError(CatalogCheck.check(schema, broken, bindings, materials), "unknown material key"),
		"material"
	)
end)

H.test("an orphan binding fails", function()
	local orphan = { l0_wall_missing_a = { assetId = 1, uploaded = "2026-12-04", sha256 = "x" } }
	H.ok(
		hasError(CatalogCheck.check(schema, catalog, orphan, materials), "not a catalog module"),
		"orphan"
	)
end)

H.test("tris above 20000 fails", function()
	local broken = clone(catalog)
	broken.modules[1].tris = 20001
	H.ok(hasError(CatalogCheck.check(schema, broken, bindings, materials), "tris"), "tris")
end)

H.test("a schema violation fails", function()
	local broken = clone(catalog)
	broken.modules[1].extra = true
	H.ok(hasError(CatalogCheck.check(schema, broken, bindings, materials), "unknown key"), "key")
end)
