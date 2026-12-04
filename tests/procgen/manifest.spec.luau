--!strict

local H = require("../harness")
local ManifestGen = require("../../tools/ManifestGen")

local catalog = {
	modules = {
		{
			id = "l0_b",
			slot = "floor",
			status = "planned",
			source = "assets/b.py",
			tris = 24,
			provenance = { class = "unspecified", ref = "pl|ace" },
		},
		{
			id = "l0_a",
			slot = "wall",
			status = "uploaded",
			source = "assets/a.py",
			tris = 12,
			provenance = { class = "original", ref = "" },
		},
	},
}
local bindings = { l0_a = "rbxassetid://123" }

local function has(text: string, needle: string): boolean
	return string.find(text, needle, 1, true) ~= nil
end

H.test("render sorts by id and fills the columns", function()
	local out = ManifestGen.render(catalog, bindings)
	H.ok(has(out, "| Name | Kind | assetId |"), "header")
	local a = string.find(out, "l0_a", 1, true)
	local b = string.find(out, "l0_b", 1, true)
	H.ok(a ~= nil and b ~= nil and a < b, "sorted")
	H.ok(has(out, "pl\\|ace"), "pipe escaped")
end)

H.test("bound vs unbound rows", function()
	local out = ManifestGen.render(catalog, bindings)
	H.ok(has(out, "| l0_a | module/wall | rbxassetid://123 |"), "bound")
	H.ok(has(out, "| l0_b | module/floor | — |"), "unbound")
	H.ok(has(ManifestGen.render(catalog, {}), "uploaded (unbound)"), "flags unbound upload")
end)

H.test("marker replacement keeps outside text byte-identical", function()
	local before = "# Manifest\n| hand | row |\n\n"
	local after = "\n\n## Set pieces\nhand-written\n"
	local text = before .. ManifestGen.START .. "\nOLD\n" .. ManifestGen.END .. after
	local new = ManifestGen.apply(text, ManifestGen.render(catalog, bindings))
	H.ok(string.sub(new, 1, #before) == before, "prefix")
	H.ok(string.sub(new, -#after) == after, "suffix")
	H.ok(not has(new, "OLD"), "old replaced")
	H.ok(has(new, "l0_a"), "new present")
end)

H.test("missing markers append; second run is idempotent", function()
	local rendered = ManifestGen.render(catalog, bindings)
	local original = "# Manifest\nhand\n"
	local once = ManifestGen.apply(original, rendered)
	H.ok(string.sub(once, 1, #original) == original, "original kept")
	H.ok(has(once, ManifestGen.START) and has(once, ManifestGen.END), "markers added")
	H.eq(ManifestGen.apply(once, rendered), once, "idempotent")
end)
