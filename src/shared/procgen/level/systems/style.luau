--!strict

-- The rest of `style`. Surface roles and materials (`style.surfaces`) belong to
-- the surfaces system, so the two systems own disjoint paths and ownership stays
-- total and unique. Kit slots, invariants and variants (ADR 0039 D101, D102) are
-- validated here; the slot logic lives in the surfaces module.

local Surfaces = if script ~= nil then require(script.Parent.surfaces) else require("./surfaces")

return {
	id = "style",
	owns = {
		"style.palette",
		"style.materials",
		"style.budget",
		"style.wallThickness",
		"style.kit",
		"style.invariants",
		"style.variantOf",
		"style.variants",
	},
	phase = "render",
	stage = "surfaces",
	status = "active",
	validate = function(_section: any, level: any): { string }
		return Surfaces.validateKit(level)
	end,
}
