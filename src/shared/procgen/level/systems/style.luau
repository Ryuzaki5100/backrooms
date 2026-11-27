--!strict

-- The rest of `style`. Surface roles and materials (`style.surfaces`) belong to
-- the surfaces system, so the two systems own disjoint paths and ownership stays
-- total and unique.

return {
	id = "style",
	owns = { "style.palette", "style.materials", "style.budget", "style.wallThickness" },
	phase = "render",
	stage = "surfaces",
	status = "active",
}
