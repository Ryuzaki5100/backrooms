--!strict

-- Merged chunk renderer (ADR 0024, ADR 0029).
--
-- The render unit is not the cell. A chunk gets merged floor and ceiling
-- rectangles per height level, merged wall runs, merged solid runs, and wedges
-- for ramps. That is what makes cell layouts affordable in Roblox.
--
-- Terrain: `floorY` varies per cell. Floors and ceilings are greedy rectangle
-- merged per level (a full-chunk slab at one level would float over or run
-- through cells at other levels).
--
-- Closed world (task 0009, ADR 0032 D67): floors and ceilings are solid mass,
-- not 0.5-stud slabs. A floor part is a box from the chunk base up to its walking
-- surface, a ceiling part a box from its underside up to the chunk top, so a
-- sunken area, a ramp side or an open rise never shows the sky box underneath.
-- Mass is the same greedy rectangles as before: thicker, not more.
--
-- Pure: emits part specs (the retired node-pipeline `Geometry` module emitted
-- the same shape), plus `wedge = true` for ramps, so `Build.apply` needs one new instance type.
--
-- Yaw is in DEGREES (`Build.apply` applies `math.rad(yaw)`). A wedge at yaw 0
-- rises towards +Z; rotating by yaw turns +Z towards +X, so: axis z, dir +1 -> 0;
-- axis z, dir -1 -> 180; axis x, dir +1 -> 90; axis x, dir -1 -> -90. `dir` points
-- at the HIGH end of the ramp (see `WalkGraph`).

local LayoutModule = if script ~= nil
	then require(script.Parent.ChunkLayout)
	else require("./ChunkLayout")

local ChunkRenderer = {}

local STEP_DEPTH = 4

-- Mass bounds. A chunk only reads its own floors and its east/south borders, not
-- its north/west neighbours, so the base cannot be matched to a neighbour: it has
-- to be deep enough that no neighbour floor can sit below it. Terrain floors are
-- {-rise, 0, +rise} (rise 4 shipped), so two chunks differ by at most 2 * rise = 8
-- studs; 10 covers that with 2 to spare. If a level ever ships a rise above 4,
-- raise BASE_MARGIN to 2 * rise + 2.
local BASE_MARGIN = 10
-- Ceiling mass above the highest ceiling of the chunk. Only appearance: closure
-- comes from every cell having mass over it, not from how thick it is.
local TOP_MARGIN = 2

-- Vertical envelope of a template model, by asset id (the Model's
-- `noclipTemplateId`), measured from its floor plane. `height` is the roof top,
-- `maxHeight + 0.5` (the contract's geometry extent,
-- `20-assets/templates/contract.md`): the cap over a footprint starts there.
-- `depth` is how far geometry reaches below the plane, `verticalAmount + 0.5` for
-- a drop: the floor mass under a footprint stops there. MUST match the asset's
-- `maxHeight` / `verticalAmount` attributes: a height too low walls in the
-- model's interior, one too high leaves a slit over the roof; a depth too large
-- fills a recess. Like Template.MODELS this is explicit, not derived:
-- manila_room 12 clear + 0.5 roof; stairwell_mezzanine maxHeight 16 (its
-- platform rises above the plane, nothing sinks below it); sunken_pool
-- maxHeight 12 with an 8-stud recess.
local TEMPLATE_ENVELOPES: { [string]: { height: number, depth: number } } = {
	manila_room = { height = 12.5, depth = 0.5 },
	stairwell_mezzanine = { height = 16.5, depth = 0.5 },
	sunken_pool = { height = 12.5, depth = 8.5 },
}
-- An id with no row: a conservative guess, the manila-room-class envelope.
local DEFAULT_TEMPLATE_ENVELOPE = { height = 13, depth = 0.5 }

function ChunkRenderer.templateHeight(modelId: string): number
	return (TEMPLATE_ENVELOPES[modelId] or DEFAULT_TEMPLATE_ENVELOPE).height
end

function ChunkRenderer.templateDepth(modelId: string): number
	return (TEMPLATE_ENVELOPES[modelId] or DEFAULT_TEMPLATE_ENVELOPE).depth
end

type Part = {
	kind: string,
	owner: string,
	size: { number },
	position: { number },
	yaw: number,
	pitch: number,
	material: string,
	color: { number },
	canCollide: boolean,
	tag: string?,
	wedge: boolean?,
	-- A clone order, not a box: `Build.apply` clones this asset id instead of
	-- creating a part (task 0038).
	template: string?,
	-- A kit module order (ADR 0041 D116): `Build.apply` clones the uploaded
	-- MeshPart instead of building the box, and falls back to the box (this spec's
	-- own `size` and `position`) when the module is not loaded. `position` is the
	-- module's floor-centre pivot, `yaw` degrees about Y (module X is its length).
	module: { id: string, assetId: string, position: { number }, yaw: number }?,
	-- The surface role the spec was emitted for (ADR 0033 D77), plus the optional
	-- extras of its material record; Build applies them.
	surface: string,
	variant: string?,
	reflectance: number?,
	transparency: number?,
	textures: { any }?,
}

local DEFAULTS = {
	wallThickness = 1,
	budget = 1200,
	-- Doorway opening (task 0093), `generate.openings` in a level config; the
	-- shipped doorway modules (l0_wall_doorway_*) are cut for exactly this.
	openings = { width = 10, height = 9 },
	materials = {
		wall = { material = "Concrete", color = { 0.52, 0.5, 0.44 } },
		floor = { material = "Fabric", color = { 0.33, 0.3, 0.24 } },
		ceiling = { material = "SmoothPlastic", color = { 0.78, 0.77, 0.7 } },
	},
}

local function budgetOf(value: any): number
	if type(value) == "number" then
		return value
	end
	if value ~= nil and value.parts ~= nil then
		return value.parts
	end
	return 1200
end

-- Surface roles (ADR 0033 D77). A role with no record borrows another role's, as
-- every part kind did before roles existed; wall, floor and ceiling are the roots.
local ROLES = {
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
}
local ROLE_FALLBACK: { [string]: string } = {
	ramp = "floor",
	step = "floor",
	column = "wall",
	soffit = "wall",
	hangWall = "wall",
	perimeter = "wall",
	mass = "wall",
	templateCap = "ceiling",
	templateBase = "floor",
}

-- One record per role, each tagged with its role so `add` can stamp
-- `spec.surface`. `given` is `options.surfaces` (resolved material records) and
-- wins over `materials`, the legacy wall / floor / ceiling trio, which wins over
-- DEFAULTS. Without `given` the records are today's materials exactly.
local function surfacesOf(materials: any, given: any): any
	local function pick(role: string): any
		local record = if given ~= nil then given[role] else nil
		if record ~= nil then
			return record
		end
		local fallback = ROLE_FALLBACK[role]
		if fallback ~= nil then
			return pick(fallback)
		end
		return materials[role] or DEFAULTS.materials[role]
	end
	local out = {}
	for _, role in ipairs(ROLES) do
		local record = table.clone(pick(role))
		record.surface = role
		out[role] = record
	end
	return out
end

local function styleOf(style: any, surfaces: any): any
	local s = style or {}
	-- `wallThickness` is a number or a distribution (task 0103); `wallThickness`
	-- below stays the number every non-wall reader uses (the base thickness).
	local thickness =
		LayoutModule.thicknessSpec(s.wallThickness or DEFAULTS.wallThickness, s.thicknessSeed)
	return {
		wallThickness = thickness.base,
		thickness = thickness,
		budget = budgetOf(s.budget),
		openings = {
			width = (s.openings and s.openings.width) or DEFAULTS.openings.width,
			height = (s.openings and s.openings.height) or DEFAULTS.openings.height,
		},
		surfaces = surfacesOf(s.materials or {}, surfaces),
		zoned = nil,
	}
end

local function idx(layout: any, i: number, j: number): number
	return LayoutModule.index(layout.n, i, j)
end

-- Zones (ADR 0033 D79). `options.zoneAt(gx, gz)` names the zone of a world cell
-- and `options.surfacesFor(zoneId)` its resolved surface records. A spec takes
-- its surface from the zone of the cell it belongs to, and no greedy part spans
-- two zones. Without `zoneAt` there is one implicit zone and nothing changes.
local function zonedOf(layout: any, options: any?): any
	if options == nil or options.zoneAt == nil then
		return nil
	end
	local zoneAt = options.zoneAt
	local surfacesFor = options.surfacesFor
	local n = layout.n
	local originX, originZ = layout.cx * n, layout.cz * n
	local cache: { [number]: string } = {}
	local byZone: { [string]: any } = {}
	local function at(i: number, j: number): string
		if i < 1 or j < 1 or i > n or j > n then
			return zoneAt(originX + i - 1, originZ + j - 1)
		end
		local index = idx(layout, i, j)
		local zone = cache[index]
		if zone == nil then
			zone = zoneAt(originX + i - 1, originZ + j - 1)
			cache[index] = zone
		end
		return zone
	end
	local function surfacesOfZone(zoneId: string): any
		local records = byZone[zoneId]
		if records == nil then
			local given = if surfacesFor ~= nil then surfacesFor(zoneId) else options.surfaces
			records = surfacesOf((options.style and options.style.materials) or {}, given)
			byZone[zoneId] = records
		end
		return records
	end
	return { at = at, surfaces = surfacesOfZone }
end

-- The zone key of cell (i, j), or nil when the level has one implicit zone.
local function zoneKey(style: any, i: number, j: number): string?
	local zoned = style.zoned
	if zoned == nil then
		return nil
	end
	return zoned.at(i, j)
end

-- Thickness and segment of the face `axis` ("E" | "S") owned by cell (i, j)
-- (task 0103). With a single-number style the segment is always 0, so runs are
-- never cut by it.
local function faceThickness(
	style: any,
	layout: any,
	axis: string,
	i: number,
	j: number
): (number, number)
	return LayoutModule.faceThickness(style.thickness, layout, axis, i, j)
end

-- The surface record for `role` on the zone of cell (i, j). With a variant
-- picker (`options.variantFor`, ADR 0039 D102) the record may be a kit variant,
-- drawn per part from a key that is the role, the part's start cell in world
-- cells and its call site, so it is identical on rebuild and independent of
-- chunk-local indices.
local function surf(style: any, role: string, i: number, j: number, site: number?): any
	local zoned = style.zoned
	local base = if zoned == nil then style.surfaces[role] else zoned.surfaces(zoned.at(i, j))[role]
	local pick = style.variantFor
	if pick == nil or site == nil or site > 13 then
		return base
	end
	local zone = if zoned == nil then nil else zoned.at(i, j)
	local key = `{role}:{style.cellX0 + i - 1}:{style.cellZ0 + j - 1}:{site}`
	local variant = pick(zone, role, key)
	if variant == nil then
		return base
	end
	local record = table.clone(variant)
	record.surface = role
	return record
end

local function add(
	parts: { Part },
	kind: string,
	owner: string,
	size: { number },
	position: { number },
	material: any,
	extra: any?
): ()
	local part: Part = {
		kind = kind,
		owner = owner,
		size = size,
		position = position,
		yaw = 0,
		pitch = 0,
		material = material.material,
		color = material.color,
		canCollide = true,
		surface = material.surface,
		variant = material.variant,
		reflectance = material.reflectance,
		transparency = material.transparency,
		textures = material.textures,
	}
	if extra ~= nil then
		for key, value in pairs(extra) do
			part[key] = value
		end
	end
	table.insert(parts, part)
end

-- A cell reserved by a template footprint (task 0036). Out-of-chunk cells are
-- never reserved: a chunk only knows the templates it placed itself.
local function reserved(layout: any, i: number, j: number): boolean
	if i < 1 or j < 1 or i > layout.n or j > layout.n then
		return false
	end
	return layout.templateCell[idx(layout, i, j)] == true
end

local function floorAt(layout: any, i: number, j: number): number
	return layout.floorY[idx(layout, i, j)] or 0
end

local function ceilingAt(layout: any, i: number, j: number): number
	return (layout.floorY[idx(layout, i, j)] or 0) + layout.height[idx(layout, i, j)]
end

local function ownerOf(layout: any): string
	return "chunk:" .. layout.cx .. ":" .. layout.cz
end

-- Where the floor mass stops under a cell: the walking surface, or for a ramp
-- cell the low edge of the wedge (the wedge itself fills the rest).
local function massTop(layout: any, i: number, j: number): number
	local ramp = layout.ramp[idx(layout, i, j)]
	if ramp ~= nil then
		return ramp.lowY
	end
	return floorAt(layout, i, j)
end

-- Base and top of a chunk's mass: the lowest floor (cells, ramp low edges, and
-- the east/south border floors) minus BASE_MARGIN, and the highest ceiling (cells,
-- border ceilings and template roofs) plus TOP_MARGIN.
local function massBounds(layout: any): (number, number)
	local lowest, highest = math.huge, -math.huge
	for j = 1, layout.n do
		for i = 1, layout.n do
			lowest = math.min(lowest, massTop(layout, i, j), floorAt(layout, i, j))
			highest = math.max(highest, ceilingAt(layout, i, j))
		end
		lowest = math.min(lowest, layout.outFloorE[j] or 0, layout.outFloorS[j] or 0)
		highest = math.max(
			highest,
			(layout.outFloorE[j] or 0) + (layout.outHeightE[j] or 0),
			(layout.outFloorS[j] or 0) + (layout.outHeightS[j] or 0)
		)
	end
	for _, template in ipairs(layout.templates) do
		local level = floorAt(layout, template.cellX, template.cellZ)
		highest = math.max(highest, level + ChunkRenderer.templateHeight(template.modelId))
	end
	return lowest - BASE_MARGIN, highest + TOP_MARGIN
end

-- Floors: greedy rectangle merge per height level, as solid mass from the chunk
-- base up to the walking surface. A ramp cell contributes a column up to the
-- wedge's low edge and merges with floors at that level; the wedge fills the
-- rest. Template cells are skipped (the model owns its floor).
local function floors(
	parts: { Part },
	layout: any,
	originX: number,
	originZ: number,
	style: any,
	base: number
): ()
	local n, cell = layout.n, layout.cell
	local taken: { [number]: boolean } = {}
	for j = 1, n do
		for i = 1, n do
			local startIndex = idx(layout, i, j)
			if taken[startIndex] or reserved(layout, i, j) then
				continue
			end
			local level = massTop(layout, i, j)
			local zone = zoneKey(style, i, j)
			local iEnd = i
			while iEnd + 1 <= n do
				local nextIndex = idx(layout, iEnd + 1, j)
				if
					taken[nextIndex]
					or reserved(layout, iEnd + 1, j)
					or massTop(layout, iEnd + 1, j) ~= level
					or zoneKey(style, iEnd + 1, j) ~= zone
				then
					break
				end
				iEnd += 1
			end
			local jEnd = j
			local canGrow = true
			while canGrow and jEnd + 1 <= n do
				for k = i, iEnd do
					local nextIndex = idx(layout, k, jEnd + 1)
					if
						taken[nextIndex]
						or reserved(layout, k, jEnd + 1)
						or massTop(layout, k, jEnd + 1) ~= level
						or zoneKey(style, k, jEnd + 1) ~= zone
					then
						canGrow = false
						break
					end
				end
				if canGrow then
					jEnd += 1
				end
			end
			for jj = j, jEnd do
				for ii = i, iEnd do
					taken[idx(layout, ii, jj)] = true
				end
			end
			local width = (iEnd - i + 1) * cell
			local depth = (jEnd - j + 1) * cell
			add(parts, "floor", ownerOf(layout), { width, level - base, depth }, {
				originX + (i - 1) * cell + width / 2,
				(level + base) / 2,
				originZ + (j - 1) * cell + depth / 2,
			}, surf(style, "floor", i, j, 1))
		end
	end
end

-- Ceilings: greedy rectangle merge per ceiling level, the same way floors()
-- merges per floor level. A rectangle only holds cells whose ceiling is at its
-- level, so a lower band never runs through a taller cell (task 0003). Each is
-- solid mass from the underside up to the chunk top. Template cells are skipped:
-- the model owns its own ceiling, and a coplanar slab would z-fight (template
-- contract, "Floor plane"); `templateCaps` closes above the model instead. Solid
-- cells are not special-cased, as in floors(). Only levels above zero are built,
-- as before.
local function ceilings(
	parts: { Part },
	layout: any,
	originX: number,
	originZ: number,
	style: any,
	top: number
): ()
	local n, cell = layout.n, layout.cell
	local taken: { [number]: boolean } = {}
	for j = 1, n do
		for i = 1, n do
			local startIndex = idx(layout, i, j)
			local level = ceilingAt(layout, i, j)
			local zone = zoneKey(style, i, j)
			if taken[startIndex] or level <= 0 or reserved(layout, i, j) then
				continue
			end
			local iEnd = i
			while iEnd + 1 <= n do
				local nextIndex = idx(layout, iEnd + 1, j)
				if
					taken[nextIndex]
					or reserved(layout, iEnd + 1, j)
					or ceilingAt(layout, iEnd + 1, j) ~= level
					or zoneKey(style, iEnd + 1, j) ~= zone
				then
					break
				end
				iEnd += 1
			end
			local jEnd = j
			local canGrow = true
			while canGrow and jEnd + 1 <= n do
				for k = i, iEnd do
					local nextIndex = idx(layout, k, jEnd + 1)
					if
						taken[nextIndex]
						or reserved(layout, k, jEnd + 1)
						or ceilingAt(layout, k, jEnd + 1) ~= level
						or zoneKey(style, k, jEnd + 1) ~= zone
					then
						canGrow = false
						break
					end
				end
				if canGrow then
					jEnd += 1
				end
			end
			for jj = j, jEnd do
				for ii = i, iEnd do
					taken[idx(layout, ii, jj)] = true
				end
			end
			local width = (iEnd - i + 1) * cell
			local depth = (jEnd - j + 1) * cell
			add(parts, "ceiling", ownerOf(layout), { width, top - level, depth }, {
				originX + (i - 1) * cell + width / 2,
				(level + top) / 2,
				originZ + (j - 1) * cell + depth / 2,
			}, surf(style, "ceiling", i, j, 2))
		end
	end
end

local function solids(
	parts: { Part },
	layout: any,
	originX: number,
	originZ: number,
	style: any
): ()
	local n, cell = layout.n, layout.cell
	for j = 1, n do
		local i = 1
		while i <= n do
			local startIndex = idx(layout, i, j)
			if not layout.solid[startIndex] then
				i += 1
				continue
			end
			local level = floorAt(layout, i, j)
			local height = layout.height[startIndex]
			local zone = zoneKey(style, i, j)
			local start = i
			while i + 1 <= n do
				local nextIndex = idx(layout, i + 1, j)
				if
					not layout.solid[nextIndex]
					or layout.height[nextIndex] ~= height
					or floorAt(layout, i + 1, j) ~= level
					or zoneKey(style, i + 1, j) ~= zone
				then
					break
				end
				i += 1
			end
			local finish = i
			local length = (finish - start + 1) * cell
			add(parts, "wall", ownerOf(layout), { length, height, cell }, {
				originX + (start - 1) * cell + length / 2,
				level + height / 2,
				originZ + (j - 0.5) * cell,
			}, surf(style, "mass", start, j, 3))
			i += 1
		end
	end
end

-- A wall spans from the lower floor to the higher ceiling, so a retaining edge
-- under a plateau is closed and a 1-stud step still has a back face.
local function wallSpanE(layout: any, i: number, j: number): (number, number)
	local floorA, ceilA = floorAt(layout, i, j), ceilingAt(layout, i, j)
	local floorB, ceilB
	if i == layout.n then
		floorB = layout.outFloorE[j] or 0
		ceilB = floorB + (layout.outHeightE[j] or 0)
	else
		floorB = floorAt(layout, i + 1, j)
		ceilB = ceilingAt(layout, i + 1, j)
	end
	return math.min(floorA, floorB), math.max(ceilA, ceilB)
end

local function wallSpanS(layout: any, i: number, j: number): (number, number)
	local floorA, ceilA = floorAt(layout, i, j), ceilingAt(layout, i, j)
	local floorB, ceilB
	if j == layout.n then
		floorB = layout.outFloorS[i] or 0
		ceilB = floorB + (layout.outHeightS[i] or 0)
	else
		floorB = floorAt(layout, i, j + 1)
		ceilB = ceilingAt(layout, i, j + 1)
	end
	return math.min(floorA, floorB), math.max(ceilA, ceilB)
end

-- Kit modules (ADR 0041 D116). `options.moduleFor(role, zoneId, height?)` returns
-- the module bound to the slot the role resolves to ({ id, assetId, dims }) or nil.
-- Roles: "wall"; "arch" (task 0094); "column" (with the column height: the variant of that height);
-- "detail.<id>" (a ceiling fixture such as detail.ceiling_light).
-- Without it, nothing here runs and the output is byte-identical to before.
--
-- A module stands in for a run only when the run is exactly the module's shape:
-- one cell long, wall thickness thick, as tall as the module, and the plain base
-- surface (a kit variant such as wall.damaged keeps its primitive). Module X is
-- its length, so a run along X keeps yaw 0 and a run along Z turns it 90 degrees;
-- the module is symmetric, so the turn direction does not matter. The module is
-- pivoted at its floor centre: the spec's position is the run's centre at its
-- lowest floor. One MeshPart replaces one primitive, so part counts are unchanged.
local function moduleOrder(
	style: any,
	i: number,
	j: number,
	record: any,
	length: number,
	bottom: number,
	top: number,
	position: { number },
	alongX: boolean,
	thickness: number
): any?
	local moduleFor = style.moduleFor
	if moduleFor == nil then
		return nil
	end
	local zoned = style.zoned
	local base = if zoned == nil then style.surfaces.wall else zoned.surfaces(zoned.at(i, j)).wall
	if record ~= base then
		return nil
	end
	local found = moduleFor("wall", zoneKey(style, i, j))
	if found == nil then
		return nil
	end
	local dims = found.dims
	if length ~= dims[1] or top - bottom ~= dims[2] or thickness ~= dims[3] then
		return nil
	end
	return {
		module = {
			id = found.id,
			assetId = found.assetId,
			position = { position[1], bottom, position[3] },
			yaw = if alongX then 0 else 90,
		},
	}
end

-- The plain, un-varied record of `role` at a cell: what a module may stand in for.
local function baseSurface(style: any, role: string, i: number, j: number): any
	local zoned = style.zoned
	return if zoned == nil then style.surfaces[role] else zoned.surfaces(zoned.at(i, j))[role]
end

-- A pillar module for a column (task 0086): `moduleFor("column", zone, height)`
-- offers the variant whose height is the column's. It stands in only when the
-- footprint is the module's, the height matches and the surface is the plain
-- base record (a kit variant keeps its primitive). Pivot: floor centre, no yaw.
-- One MeshPart replaces one primitive, so part counts are unchanged.
local function columnOrder(
	style: any,
	i: number,
	j: number,
	record: any,
	col: number,
	height: number,
	position: { number }
): any?
	local moduleFor = style.moduleFor
	if moduleFor == nil or record ~= baseSurface(style, "column", i, j) then
		return nil
	end
	local found = moduleFor("column", zoneKey(style, i, j), height)
	if found == nil then
		return nil
	end
	local dims = found.dims
	if dims[1] ~= col or dims[3] ~= col or dims[2] ~= height then
		return nil
	end
	return {
		module = {
			id = found.id,
			assetId = found.assetId,
			position = { position[1], position[2] - height / 2, position[3] },
			yaw = 0,
		},
	}
end

-- Doorways (task 0093). A face flagged `doorE` / `doorS` (task 0092) stays
-- `sealed` for every other reader and is cut open here: the wall run is broken at
-- the face and the face renders as one doorway instead. The opening is centred on
-- the cell face, from the floor up, `openings.width` wide and `openings.height`
-- tall (clamped to the lower of the two clear heights, and to the cell).
--
-- Uneven ceilings: the wall at a face spans the lower floor to the HIGHER ceiling
-- (`wallSpanE`), so the doorway is that tall and everything above the opening up
-- to the high ceiling is header. The opening itself never exceeds the lower clear
-- height, so the low side never has a door taller than its room.
--
-- The pieces are `doorJamb` / `doorHeader` (the module spec is `doorway`), not
-- `wall`: they are sub-cell pieces, not wall runs, and run-based analyses that
-- count or span `wall` parts must not read them as runs.
--
-- Two renderings, picked per face:
--   module     `moduleFor("doorway", zone, wallHeight)` offers the multi-part module
--              (jambs + header, 16 x wallHeight x thickness) whose height is the
--              wall's. The spec is one module order; `fallback` carries the
--              primitive jambs and header for a module that is not loaded, because
--              the spec's own box would fill the opening.
--   primitive  no module of that height: the same three boxes straight into the
--              part list (two jambs + a header over the opening).
local function isDoor(layout: any, axis: string, index: number): boolean
	local flags = if axis == "E" then layout.doorE else layout.doorS
	return flags ~= nil and flags[index] == true
end

-- The two ceilings either side of an E / S face, own side first.
local function faceCeilings(layout: any, axis: string, i: number, j: number): (number, number)
	local n = layout.n
	local own = ceilingAt(layout, i, j)
	if axis == "E" then
		if i == n then
			return own, (layout.outFloorE[j] or 0) + (layout.outHeightE[j] or 0)
		end
		return own, ceilingAt(layout, i + 1, j)
	end
	if j == n then
		return own, (layout.outFloorS[i] or 0) + (layout.outHeightS[i] or 0)
	end
	return own, ceilingAt(layout, i, j + 1)
end

-- Perpendicular walls meeting an opening (task 0107). A wall is centred on its face,
-- so one that meets a doorway or arch at a node reaches half its thickness along
-- the opening's wall, and a thick one pokes past the jamb or post into the opening.
-- `reach` is how far the perpendicular walls at each end of the face reach: the
-- jamb or post is widened to at least that, so the opening edge is flush and no
-- wall pokes in. Walls are never cut: a cut would leave a hole where the door wall
-- has no neighbour. Faces outside the chunk are not seen here and reach nothing.
local function openingReach(
	layout: any,
	style: any,
	axis: string,
	i: number,
	j: number
): (number, number)
	local n = layout.n
	local perp = if axis == "S" then "E" else "S"
	local function at(faces: { { number } }): number
		local reach = 0
		for _, face in ipairs(faces) do
			local fi, fj = face[1], face[2]
			if fi < 1 or fj < 1 or fi > n or fj > n then
				continue
			end
			local sealed = if perp == "E" then layout.sealedE else layout.sealedS
			if sealed[idx(layout, fi, fj)] then
				reach = math.max(reach, faceThickness(style, layout, perp, fi, fj) / 2)
			end
		end
		return reach
	end
	if axis == "S" then
		return at({ { i - 1, j }, { i - 1, j + 1 } }), at({ { i, j }, { i, j + 1 } })
	end
	return at({ { i, j - 1 }, { i + 1, j - 1 } }), at({ { i, j }, { i + 1, j } })
end

-- The primitive boxes of one doorway. `centre` is the face centre at `bottom`
-- (x, z); `alongX` is true for an S face (the wall runs along X). Offsets are
-- along the wall; the box thickness is across it.
local function doorwayBoxes(
	centre: { number },
	bottom: number,
	top: number,
	openWidth: number,
	openHeight: number,
	cell: number,
	alongX: boolean,
	thickness: number,
	reachLow: number,
	reachHigh: number
): { { kind: string, size: { number }, position: { number } } }
	local jamb = (cell - openWidth) / 2
	local jambLow, jambHigh = math.max(jamb, reachLow), math.max(jamb, reachHigh)
	local openLow, openHigh = -cell / 2 + jambLow, cell / 2 - jambHigh
	local function box(kind: string, along: number, length: number, low: number, high: number)
		local height = high - low
		local x = if alongX then centre[1] + along else centre[1]
		local z = if alongX then centre[3] else centre[3] + along
		return {
			kind = kind,
			size = if alongX then { length, height, thickness } else { thickness, height, length },
			position = { x, low + height / 2, z },
		}
	end
	local boxes = {}
	if jambLow > 0 then
		table.insert(boxes, box("doorJamb", (-cell + jambLow) / 2, jambLow, bottom, top))
	end
	if jambHigh > 0 then
		table.insert(boxes, box("doorJamb", (cell - jambHigh) / 2, jambHigh, bottom, top))
	end
	if bottom + openHeight < top then
		table.insert(
			boxes,
			box(
				"doorHeader",
				(openLow + openHigh) / 2,
				openHigh - openLow,
				bottom + openHeight,
				top
			)
		)
	end
	return boxes
end

-- Emits the doorway of one flagged face. `i`, `j` is the owning cell.
local function doorway(
	parts: { Part },
	layout: any,
	originX: number,
	originZ: number,
	style: any,
	axis: string,
	i: number,
	j: number
): ()
	local cell = layout.cell
	local alongX = axis == "S"
	local bottom, top
	if alongX then
		bottom, top = wallSpanS(layout, i, j)
	else
		bottom, top = wallSpanE(layout, i, j)
	end
	local ownCeiling, otherCeiling = faceCeilings(layout, axis, i, j)
	local openings = style.openings
	local openWidth = math.min(openings.width, cell)
	local openHeight = math.min(openings.height, math.min(ownCeiling, otherCeiling) - bottom)
	local centre = if alongX
		then { originX + (i - 0.5) * cell, bottom, originZ + j * cell }
		else { originX + i * cell, bottom, originZ + (j - 0.5) * cell }
	-- A doorway is always the plain wall surface: a damaged variant is a stain on
	-- a run, not on a frame.
	local record = baseSurface(style, "wall", i, j)
	local thickness = faceThickness(style, layout, axis, i, j)
	local reachLow, reachHigh = openingReach(layout, style, axis, i, j)
	local boxes = doorwayBoxes(
		centre,
		bottom,
		top,
		openWidth,
		openHeight,
		cell,
		alongX,
		thickness,
		reachLow,
		reachHigh
	)

	local order: any = nil
	local moduleFor = style.moduleFor
	if moduleFor ~= nil then
		local found = moduleFor("doorway", zoneKey(style, i, j), top - bottom)
		if
			found ~= nil
			and found.dims[1] == cell
			and found.dims[2] == top - bottom
			and found.dims[3] == thickness
			and openWidth == openings.width
			and openHeight == openings.height
			and reachLow <= (cell - openWidth) / 2
			and reachHigh <= (cell - openWidth) / 2
		then
			order = found
		end
	end

	if order == nil then
		for _, box in ipairs(boxes) do
			add(parts, box.kind, ownerOf(layout), box.size, box.position, record)
		end
		return
	end

	-- The module spec: its own box is the whole face (what a loader that cannot
	-- place the module would get), so `fallback` replaces it with the real boxes.
	local fallback: { Part } = {}
	for _, box in ipairs(boxes) do
		add(fallback, box.kind, ownerOf(layout), box.size, box.position, record)
	end
	add(
		parts,
		"doorway",
		ownerOf(layout),
		if alongX then { cell, top - bottom, thickness } else { thickness, top - bottom, cell },
		{ centre[1], bottom + (top - bottom) / 2, centre[3] },
		record,
		{
			module = {
				id = order.id,
				assetId = order.assetId,
				position = { centre[1], bottom, centre[3] },
				yaw = if alongX then 0 else 90,
			},
			fallback = fallback,
		}
	)
end

-- Arches (task 0094). A face flagged `archE` / `archS` stays `sealed` for
-- the renderer and is open to every walk, metric and clearing check, like a
-- doorway (task 0102). It renders as an arch: a smooth curved opening with a post
-- at each end. The wall run is broken at the face, as at a door.
-- The opening is always walkable (task 0102): there is no half wall at the floor.
--
--   module     `moduleFor("arch", zone, span)` offers the multi-part module (one cell
--              long) of the tallest variant that fits the wall's span: low,
--              standard or huge, told apart by the room's ceiling. The spec is one
--              module order whose own box is the lintel; `fallback` carries the
--              primitive pieces for a module not loaded.
--   primitive  no module: a lintel above ARCH_CLEAR_HEIGHT (thickness x the rest
--              of the span x cell) and two ARCH_POST x span x ARCH_POST posts.
-- CollisionFidelity is never set here or at runtime: the pieces are plain parts.
local ARCH_CLEAR_HEIGHT = 9
local ARCH_POST = 1.5

local function isArch(layout: any, axis: string, index: number): boolean
	local flags = if axis == "E" then layout.archE else layout.archS
	return flags ~= nil and flags[index] == true
end

local function archBoxes(
	centre: { number },
	bottom: number,
	top: number,
	cell: number,
	alongX: boolean,
	thickness: number,
	reachLow: number,
	reachHigh: number
): { { kind: string, size: { number }, position: { number } } }
	local function box(
		kind: string,
		along: number,
		length: number,
		width: number,
		height: number,
		lift: number
	)
		local x = if alongX then centre[1] + along else centre[1]
		local z = if alongX then centre[3] else centre[3] + along
		return {
			kind = kind,
			size = if alongX then { length, height, width } else { width, height, length },
			position = { x, bottom + lift + height / 2, z },
		}
	end
	local span = top - bottom
	local clear = math.min(ARCH_CLEAR_HEIGHT, span)
	local postLow, postHigh = math.max(ARCH_POST, reachLow), math.max(ARCH_POST, reachHigh)
	return {
		box("archWall", 0, cell, thickness, span - clear, clear),
		box("archPost", (-cell + postLow) / 2, postLow, ARCH_POST, span, 0),
		box("archPost", (cell - postHigh) / 2, postHigh, ARCH_POST, span, 0),
	}
end

-- Emits the arch of one flagged face. `i`, `j` is the owning cell.
local function arch(
	parts: { Part },
	layout: any,
	originX: number,
	originZ: number,
	style: any,
	axis: string,
	i: number,
	j: number
): ()
	local cell = layout.cell
	local alongX = axis == "S"
	local bottom, top
	if alongX then
		bottom, top = wallSpanS(layout, i, j)
	else
		bottom, top = wallSpanE(layout, i, j)
	end
	local centre = if alongX
		then { originX + (i - 0.5) * cell, bottom, originZ + j * cell }
		else { originX + i * cell, bottom, originZ + (j - 0.5) * cell }
	local record = baseSurface(style, "wall", i, j)
	local reachLow, reachHigh = openingReach(layout, style, axis, i, j)
	local boxes = archBoxes(
		centre,
		bottom,
		top,
		cell,
		alongX,
		faceThickness(style, layout, axis, i, j),
		reachLow,
		reachHigh
	)

	local found: any = nil
	local moduleFor = style.moduleFor
	if moduleFor ~= nil then
		found = moduleFor("arch", zoneKey(style, i, j), top - bottom)
		-- An arch module thinner than the segment's wall falls back to the primitive
		-- boxes (task 0107): it would sit recessed in a thick wall. One as thick or
		-- thicker stays, a frame proud of the wall as the 1.5 stud arch rows are in a
		-- 1 stud wall. Modules carry no scale, so none is stretched across the wall.
		if
			found ~= nil
			and (
				found.dims[1] ~= cell
				or found.dims[2] > top - bottom
				or found.dims[3] < faceThickness(style, layout, axis, i, j)
				or math.max(reachLow, reachHigh) > ARCH_POST
			)
		then
			found = nil
		end
	end

	if found == nil then
		for _, piece in ipairs(boxes) do
			add(parts, piece.kind, ownerOf(layout), piece.size, piece.position, record)
		end
		return
	end

	local fallback: { Part } = {}
	for _, piece in ipairs(boxes) do
		add(fallback, piece.kind, ownerOf(layout), piece.size, piece.position, record)
	end
	local first = boxes[1]
	add(parts, "arch", ownerOf(layout), first.size, first.position, record, {
		module = {
			id = found.id,
			assetId = found.assetId,
			position = { centre[1], bottom, centre[3] },
			yaw = if alongX then 0 else 90,
		},
		fallback = fallback,
	})
end

local function walls(parts: { Part }, layout: any, originX: number, originZ: number, style: any): ()
	local n, cell = layout.n, layout.cell

	-- A face with a template cell on either side is the model's own shell: the
	-- template authors perimeter walls inside its footprint (task 0038).
	for i = 1, n do
		local j = 1
		while j <= n do
			local startIndex = idx(layout, i, j)
			if
				not layout.sealedE[startIndex]
				or reserved(layout, i, j)
				or reserved(layout, i + 1, j)
			then
				j += 1
				continue
			end
			if isDoor(layout, "E", startIndex) then
				doorway(parts, layout, originX, originZ, style, "E", i, j)
				j += 1
				continue
			end
			if isArch(layout, "E", startIndex) then
				arch(parts, layout, originX, originZ, style, "E", i, j)
				j += 1
				continue
			end
			local bottom, top = wallSpanE(layout, i, j)
			local start = j
			local zone = zoneKey(style, i, j)
			local thickness = faceThickness(style, layout, "E", i, j)
			while j + 1 <= n do
				local nextIndex = idx(layout, i, j + 1)
				if
					not layout.sealedE[nextIndex]
					or reserved(layout, i, j + 1)
					or reserved(layout, i + 1, j + 1)
					or isDoor(layout, "E", nextIndex)
					or isArch(layout, "E", nextIndex)
				then
					break
				end
				local nextBottom, nextTop = wallSpanE(layout, i, j + 1)
				if nextBottom ~= bottom or nextTop ~= top or zoneKey(style, i, j + 1) ~= zone then
					break
				end
				if (faceThickness(style, layout, "E", i, j + 1)) ~= thickness then
					break
				end
				j += 1
			end
			local finish = j
			local length = (finish - start + 1) * cell
			local position = {
				originX + i * cell,
				bottom + (top - bottom) / 2,
				originZ + (start - 1) * cell + length / 2,
			}
			local record = surf(style, "wall", i, start, 4)
			add(
				parts,
				"wall",
				ownerOf(layout),
				{ thickness, top - bottom, length },
				position,
				record,
				moduleOrder(
					style,
					i,
					start,
					record,
					length,
					bottom,
					top,
					position,
					false,
					thickness
				)
			)
			j += 1
		end
	end

	for j = 1, n do
		local i = 1
		while i <= n do
			local startIndex = idx(layout, i, j)
			if
				not layout.sealedS[startIndex]
				or reserved(layout, i, j)
				or reserved(layout, i, j + 1)
			then
				i += 1
				continue
			end
			if isDoor(layout, "S", startIndex) then
				doorway(parts, layout, originX, originZ, style, "S", i, j)
				i += 1
				continue
			end
			if isArch(layout, "S", startIndex) then
				arch(parts, layout, originX, originZ, style, "S", i, j)
				i += 1
				continue
			end
			local bottom, top = wallSpanS(layout, i, j)
			local start = i
			local zone = zoneKey(style, i, j)
			local thickness = faceThickness(style, layout, "S", i, j)
			while i + 1 <= n do
				local nextIndex = idx(layout, i + 1, j)
				if
					not layout.sealedS[nextIndex]
					or reserved(layout, i + 1, j)
					or reserved(layout, i + 1, j + 1)
					or isDoor(layout, "S", nextIndex)
					or isArch(layout, "S", nextIndex)
				then
					break
				end
				local nextBottom, nextTop = wallSpanS(layout, i + 1, j)
				if nextBottom ~= bottom or nextTop ~= top or zoneKey(style, i + 1, j) ~= zone then
					break
				end
				if (faceThickness(style, layout, "S", i + 1, j)) ~= thickness then
					break
				end
				i += 1
			end
			local finish = i
			local length = (finish - start + 1) * cell
			local position = {
				originX + (start - 1) * cell + length / 2,
				bottom + (top - bottom) / 2,
				originZ + j * cell,
			}
			local record = surf(style, "wall", start, j, 5)
			add(
				parts,
				"wall",
				ownerOf(layout),
				{ length, top - bottom, thickness },
				position,
				record,
				moduleOrder(style, start, j, record, length, bottom, top, position, true, thickness)
			)
			i += 1
		end
	end
end

-- Soffits close the band between two ceilings on an open face (ADR 0028).
local function soffits(
	parts: { Part },
	layout: any,
	originX: number,
	originZ: number,
	style: any
): ()
	local n, cell = layout.n, layout.cell

	local function ceilE(i: number, j: number): (number, number)
		local own = ceilingAt(layout, i, j)
		local other
		if i == n then
			local floorOut = layout.outFloorE[j] or 0
			other = floorOut + (layout.outHeightE[j] or 0)
		else
			other = ceilingAt(layout, i + 1, j)
		end
		return own, other
	end

	local function ceilS(i: number, j: number): (number, number)
		local own = ceilingAt(layout, i, j)
		local other
		if j == n then
			local floorOut = layout.outFloorS[i] or 0
			other = floorOut + (layout.outHeightS[i] or 0)
		else
			other = ceilingAt(layout, i, j + 1)
		end
		return own, other
	end

	for i = 1, n do
		local j = 1
		while j <= n do
			local own, other = ceilE(i, j)
			local index = idx(layout, i, j)
			if
				layout.sealedE[index]
				or layout.hangE[index]
				or reserved(layout, i, j)
				or reserved(layout, i + 1, j)
				or own == other
				or own == 0
				or other == 0
			then
				j += 1
				continue
			end
			local low, high = math.min(own, other), math.max(own, other)
			local start = j
			local zone = zoneKey(style, i, j)
			local thickness = faceThickness(style, layout, "E", i, j)
			while j + 1 <= n do
				local nextOwn, nextOther = ceilE(i, j + 1)
				local nextIndex = idx(layout, i, j + 1)
				if
					layout.sealedE[nextIndex]
					or reserved(layout, i, j + 1)
					or reserved(layout, i + 1, j + 1)
					or nextOwn == nextOther
					or nextOwn == 0
					or nextOther == 0
					or math.min(nextOwn, nextOther) ~= low
					or math.max(nextOwn, nextOther) ~= high
					or zoneKey(style, i, j + 1) ~= zone
					or (faceThickness(style, layout, "E", i, j + 1)) ~= thickness
				then
					break
				end
				j += 1
			end
			local finish = j
			local length = (finish - start + 1) * cell
			add(parts, "wall", ownerOf(layout), { thickness, high - low, length }, {
				originX + i * cell,
				low + (high - low) / 2,
				originZ + (start - 1) * cell + length / 2,
			}, surf(style, "soffit", i, start, 6))
			j += 1
		end
	end

	for j = 1, n do
		local i = 1
		while i <= n do
			local own, other = ceilS(i, j)
			local index = idx(layout, i, j)
			if
				layout.sealedS[index]
				or layout.hangS[index]
				or reserved(layout, i, j)
				or reserved(layout, i, j + 1)
				or own == other
				or own == 0
				or other == 0
			then
				i += 1
				continue
			end
			local low, high = math.min(own, other), math.max(own, other)
			local start = i
			local zone = zoneKey(style, i, j)
			local thickness = faceThickness(style, layout, "S", i, j)
			while i + 1 <= n do
				local nextOwn, nextOther = ceilS(i + 1, j)
				local nextIndex = idx(layout, i + 1, j)
				if
					layout.sealedS[nextIndex]
					or reserved(layout, i + 1, j)
					or reserved(layout, i + 1, j + 1)
					or nextOwn == nextOther
					or nextOwn == 0
					or nextOther == 0
					or math.min(nextOwn, nextOther) ~= low
					or math.max(nextOwn, nextOther) ~= high
					or zoneKey(style, i + 1, j) ~= zone
					or (faceThickness(style, layout, "S", i + 1, j)) ~= thickness
				then
					break
				end
				i += 1
			end
			local finish = i
			local length = (finish - start + 1) * cell
			add(parts, "wall", ownerOf(layout), { length, high - low, thickness }, {
				originX + (start - 1) * cell + length / 2,
				low + (high - low) / 2,
				originZ + j * cell,
			}, surf(style, "soffit", start, j, 7))
			i += 1
		end
	end
end

-- Ramps: a true prism (WedgePart). The high edge meets the upper floor plane,
-- the low edge the lower one, and the cell has no floor slab.
-- Thin columns on a lattice (a pillar-grid zone). A column is one small part,
-- not a solid cell.
local function columns(
	parts: { Part },
	layout: any,
	originX: number,
	originZ: number,
	style: any
): ()
	local n, cell = layout.n, layout.cell
	local col = layout.columnStuds or 2
	for j = 1, n do
		for i = 1, n do
			local index = idx(layout, i, j)
			if layout.column[index] and not layout.templateCell[index] then
				local level = floorAt(layout, i, j)
				local height = layout.height[index]
				local position = {
					originX + (i - 0.5) * cell,
					level + height / 2,
					originZ + (j - 0.5) * cell,
				}
				local record = surf(style, "column", i, j, 8)
				add(
					parts,
					"column",
					ownerOf(layout),
					{ col, height, col },
					position,
					record,
					columnOrder(style, i, j, record, col, height, position)
				)
			end
		end
	end
end

-- Hanging walls: a wall from `clearance` to the ceiling, so you crouch under it.
local function hangWalls(
	parts: { Part },
	layout: any,
	originX: number,
	originZ: number,
	style: any
): ()
	local n, cell = layout.n, layout.cell
	local depth = layout.hangDepth or 4

	for i = 1, n do
		local j = 1
		while j <= n do
			local startIndex = idx(layout, i, j)
			if
				not layout.hangE[startIndex]
				or reserved(layout, i, j)
				or reserved(layout, i + 1, j)
			then
				j += 1
				continue
			end
			local top = select(2, wallSpanE(layout, i, j))
			local hangBottom = top - depth
			local start = j
			local zone = zoneKey(style, i, j)
			local thickness = faceThickness(style, layout, "E", i, j)
			while j + 1 <= n do
				local nextIndex = idx(layout, i, j + 1)
				if
					not layout.hangE[nextIndex]
					or reserved(layout, i, j + 1)
					or reserved(layout, i + 1, j + 1)
				then
					break
				end
				local nextTop = select(2, wallSpanE(layout, i, j + 1))
				if
					nextTop - depth ~= hangBottom
					or nextTop ~= top
					or zoneKey(style, i, j + 1) ~= zone
					or (faceThickness(style, layout, "E", i, j + 1)) ~= thickness
				then
					break
				end
				j += 1
			end
			local finish = j
			local length = (finish - start + 1) * cell
			add(parts, "wall", ownerOf(layout), { thickness, top - hangBottom, length }, {
				originX + i * cell,
				hangBottom + (top - hangBottom) / 2,
				originZ + (start - 1) * cell + length / 2,
			}, surf(style, "hangWall", i, start, 9))
			j += 1
		end
	end

	for j = 1, n do
		local i = 1
		while i <= n do
			local startIndex = idx(layout, i, j)
			if
				not layout.hangS[startIndex]
				or reserved(layout, i, j)
				or reserved(layout, i, j + 1)
			then
				i += 1
				continue
			end
			local top = select(2, wallSpanS(layout, i, j))
			local hangBottom = top - depth
			local start = i
			local zone = zoneKey(style, i, j)
			local thickness = faceThickness(style, layout, "S", i, j)
			while i + 1 <= n do
				local nextIndex = idx(layout, i + 1, j)
				if
					not layout.hangS[nextIndex]
					or reserved(layout, i + 1, j)
					or reserved(layout, i + 1, j + 1)
				then
					break
				end
				local nextTop = select(2, wallSpanS(layout, i + 1, j))
				if
					nextTop - depth ~= hangBottom
					or nextTop ~= top
					or zoneKey(style, i + 1, j) ~= zone
					or (faceThickness(style, layout, "S", i + 1, j)) ~= thickness
				then
					break
				end
				i += 1
			end
			local finish = i
			local length = (finish - start + 1) * cell
			add(parts, "wall", ownerOf(layout), { length, top - hangBottom, thickness }, {
				originX + (start - 1) * cell + length / 2,
				hangBottom + (top - hangBottom) / 2,
				originZ + j * cell,
			}, surf(style, "hangWall", start, j, 10))
			i += 1
		end
	end
end

local function ramps(parts: { Part }, layout: any, originX: number, originZ: number, style: any): ()
	local cell = layout.cell
	for j = 1, layout.n do
		for i = 1, layout.n do
			local ramp = layout.ramp[idx(layout, i, j)]
			if ramp ~= nil then
				local low, high = ramp.lowY, ramp.highY
				local yaw = 0
				if ramp.axis == "x" then
					yaw = if ramp.dir > 0 then 90 else -90
				elseif ramp.dir < 0 then
					yaw = 180
				end
				add(parts, "ramp", ownerOf(layout), { cell, high - low, cell }, {
					originX + (i - 0.5) * cell,
					(high + low) / 2,
					originZ + (j - 0.5) * cell,
				}, surf(style, "ramp", i, j, 11), { yaw = yaw, wedge = true })
			end
		end
	end
end

-- Steps: a 1-stud rise on an open face gets a tread on the low side. The floor
-- slabs already sit at their own levels, so the tread only has to fill the band.
local function steps(parts: { Part }, layout: any, originX: number, originZ: number, style: any): ()
	local n, cell = layout.n, layout.cell
	for i = 1, n do
		for j = 1, n do
			if
				i < n
				and not layout.sealedE[idx(layout, i, j)]
				and not reserved(layout, i, j)
				and not reserved(layout, i + 1, j)
			then
				local low = math.min(floorAt(layout, i, j), floorAt(layout, i + 1, j))
				local high = math.max(floorAt(layout, i, j), floorAt(layout, i + 1, j))
				if high - low == 1 then
					local lowSide = if floorAt(layout, i, j) < floorAt(layout, i + 1, j)
						then i
						else i + 1
					local x = originX
						+ if lowSide == i
							then i * cell - STEP_DEPTH / 2
							else (i + 1) * cell + STEP_DEPTH / 2
					add(
						parts,
						"step",
						ownerOf(layout),
						{ STEP_DEPTH, high - low, cell },
						{ x, low + (high - low) / 2, originZ + (j - 0.5) * cell },
						surf(style, "step", i, j, 12)
					)
				end
			end
			if
				j < n
				and not layout.sealedS[idx(layout, i, j)]
				and not reserved(layout, i, j)
				and not reserved(layout, i, j + 1)
			then
				local low = math.min(floorAt(layout, i, j), floorAt(layout, i, j + 1))
				local high = math.max(floorAt(layout, i, j), floorAt(layout, i, j + 1))
				if high - low == 1 then
					local lowSide = if floorAt(layout, i, j) < floorAt(layout, i, j + 1)
						then j
						else j + 1
					local z = originZ
						+ if lowSide == j
							then j * cell - STEP_DEPTH / 2
							else (j + 1) * cell + STEP_DEPTH / 2
					add(
						parts,
						"step",
						ownerOf(layout),
						{ cell, high - low, STEP_DEPTH },
						{ originX + (i - 0.5) * cell, low + (high - low) / 2, z },
						surf(style, "step", i, j, 13)
					)
				end
			end
		end
	end
end

-- World-edge walls, from the chunk base to the chunk top so the enclosure has no
-- slit under or over it.
local function perimeter(
	parts: { Part },
	layout: any,
	originX: number,
	originZ: number,
	style: any,
	worldChunks: number,
	base: number,
	top: number
): ()
	if worldChunks == nil then
		return
	end
	local n, cell = layout.n, layout.cell
	local span = n * cell
	local height = top - base
	local centreY = (top + base) / 2
	local owner = ownerOf(layout)
	local thickness = style.wallThickness

	-- Runs of equal zone along one edge, so a perimeter wall never spans two
	-- zones. `cellAt(k)` is the edge cell at position k. One run when unzoned.
	local function runs(cellAt: (number) -> (number, number)): { { number } }
		local out: { { number } } = {}
		local start = 1
		local zone = zoneKey(style, cellAt(1))
		for k = 2, n do
			local here = zoneKey(style, cellAt(k))
			if here ~= zone then
				table.insert(out, { start, k - 1 })
				start = k
				zone = here
			end
		end
		table.insert(out, { start, n })
		return out
	end

	local function edge(vertical: boolean, offset: number, cellAt: (number) -> (number, number))
		for _, run in ipairs(runs(cellAt)) do
			local length = (run[2] - run[1] + 1) * cell
			local ci, cj = cellAt(run[1])
			local role = surf(style, "perimeter", ci, cj, 14)
			if vertical then
				add(
					parts,
					"wall",
					owner,
					{ thickness, height, length },
					{ originX + offset, centreY, originZ + (run[1] - 1) * cell + length / 2 },
					role
				)
			else
				add(
					parts,
					"wall",
					owner,
					{ length, height, thickness },
					{ originX + (run[1] - 1) * cell + length / 2, centreY, originZ + offset },
					role
				)
			end
		end
	end

	if layout.cx == 0 then
		edge(true, 0, function(k)
			return 1, k
		end)
	end
	if layout.cx == worldChunks - 1 then
		edge(true, span, function(k)
			return n, k
		end)
	end
	if layout.cz == 0 then
		edge(false, 0, function(k)
			return k, 1
		end)
	end
	if layout.cz == worldChunks - 1 then
		edge(false, span, function(k)
			return k, n
		end)
	end
end

-- Troffer modules (task 0086): a `ceiling_light` detail is a flush ceiling
-- fixture. `moduleFor("detail.<id>", zone)` offers the module bound to it; the
-- module is centred on the detail's cell position with its top on the ceiling
-- underside, its long axis along world Z (yaw 0) so every fixture reads alike.
local function detailOrder(
	layout: any,
	originX: number,
	originZ: number,
	detail: any,
	style: any
): (any?, any?)
	local moduleFor = style.moduleFor
	if moduleFor == nil then
		return nil, nil
	end
	local found = moduleFor("detail." .. detail.id, zoneKey(style, detail.cellX, detail.cellZ))
	if found == nil then
		return nil, nil
	end
	local ceiling = ceilingAt(layout, detail.cellX, detail.cellZ)
	return found,
		{
			module = {
				id = found.id,
				assetId = found.assetId,
				position = { originX + detail.x, ceiling - found.dims[2], originZ + detail.z },
				yaw = 0,
			},
		}
end

-- Task 0104: only every other lit troffer carries a SurfaceLight (the light is
-- hung on the module clone's lens by `Build`). On the checkerboard of global cells
-- where x + z is even the fixture is built as primitives instead: same footprint,
-- emissive lens, no light. Dead (`_off`) fixtures keep their own module.
local LENS_INSET = 0.34
local LENS_THICKNESS = 0.06
local LENS_SINK = 0.02
local LENS_SURFACE = {
	material = "Neon",
	color = { 0.949, 0.961, 0.902 },
	surface = "detail",
}

local function unlitTroffer(style: any, detail: any): boolean
	if detail.id ~= "ceiling_light" then
		return false
	end
	local gx = (style.cellX0 or 0) + detail.cellX - 1
	local gz = (style.cellZ0 or 0) + detail.cellZ - 1
	return (gx + gz) % 2 == 0
end

-- Debug markers (tiles) as before; with a module provider, a detail that has a
-- bound module is also built for real. Without a provider a non-debug build
-- emits no detail at all, as before.
local function details(
	parts: { Part },
	layout: any,
	originX: number,
	originZ: number,
	style: any,
	debug: boolean
): ()
	if not debug and style.moduleFor == nil then
		return
	end
	for _, detail in ipairs(layout.details) do
		local index = idx(layout, detail.cellX, detail.cellZ)
		local level = (layout.floorY[index] or 0) + layout.height[index]
		local found, order = detailOrder(layout, originX, originZ, detail, style)
		local material = surf(style, "ceiling", detail.cellX, detail.cellZ, 15)
		if debug then
			local extra: any = { canCollide = false }
			if order ~= nil then
				extra.module = order.module
			end
			add(
				parts,
				"detail",
				"detail:" .. detail.id,
				{ 2, 0.2, 2 },
				{ originX + detail.x, detail.y or (level - 0.3), originZ + detail.z },
				material,
				extra
			)
		elseif order ~= nil and unlitTroffer(style, detail) then
			-- Task 0104: every other lit troffer is a plain fixture, a frame box with an
			-- emissive lens strip and no SurfaceLight, which keeps the light count down.
			-- Build only hangs a light on a module clone, so this is two primitives.
			local dims = found.dims
			local cx, cz = originX + detail.x, originZ + detail.z
			add(
				parts,
				"detail",
				"detail:" .. detail.id,
				{ dims[1], dims[2], dims[3] },
				{ cx, level - dims[2] / 2, cz },
				material,
				{ canCollide = false }
			)
			add(
				parts,
				"detailLens",
				"detail:" .. detail.id,
				{ dims[1] - LENS_INSET, LENS_THICKNESS, dims[3] - LENS_INSET },
				{ cx, level - dims[2] - LENS_THICKNESS / 2 + LENS_SINK, cz },
				LENS_SURFACE,
				{ canCollide = false }
			)
		elseif order ~= nil then
			-- The primitive is only the fallback if the template vanishes after the
			-- provider offered it: a box of the module's size under the ceiling.
			local dims = found.dims
			add(
				parts,
				"detail",
				"detail:" .. detail.id,
				{ dims[1], dims[2], dims[3] },
				{ originX + detail.x, level - dims[2] / 2, originZ + detail.z },
				material,
				{ canCollide = false, module = order.module }
			)
		end
	end
end

-- Template caps (task 0009): the procedural ceiling is cut over a footprint and
-- the model's own roof (`templateHeight`) can sit below the neighbouring
-- ceilings, which left the footprint open to the sky. A cap is a solid box over
-- the whole footprint from the roof up to the chunk top. Its side faces are also
-- the skirt over the model's walls: any neighbouring ceiling above the roof ends
-- against the cap, so there is no band left open around the footprint.
local function templateCaps(
	parts: { Part },
	layout: any,
	originX: number,
	originZ: number,
	style: any,
	top: number
): ()
	local cell = layout.cell
	for _, template in ipairs(layout.templates) do
		local level = floorAt(layout, template.cellX, template.cellZ)
		local bottom = level + ChunkRenderer.templateHeight(template.modelId)
		local width, depth = template.w * cell, template.d * cell
		add(parts, "templateCap", "template:" .. template.ref, { width, top - bottom, depth }, {
			originX + (template.cellX - 1) * cell + width / 2,
			(bottom + top) / 2,
			originZ + (template.cellZ - 1) * cell + depth / 2,
		}, surf(style, "templateCap", template.cellX, template.cellZ, 16))
	end
end

-- Template bases (task 0009): the model brings its own floor, but nothing below
-- it, so a footprint beside a lower floor (a plateau template next to ground
-- level) opened a tunnel under the model. Solid mass from the chunk base up to
-- the deepest geometry of the model (`templateDepth`); a drop template keeps its
-- recess. Cells beside a template at the same level cannot reach under it, and a
-- drop template beside a lower neighbour still shows a shallow cavity between
-- the walkway slab and the mass, which is inside the model's own shell.
local function templateBases(
	parts: { Part },
	layout: any,
	originX: number,
	originZ: number,
	style: any,
	base: number
): ()
	local cell = layout.cell
	for _, template in ipairs(layout.templates) do
		local level = floorAt(layout, template.cellX, template.cellZ)
		local top = level - ChunkRenderer.templateDepth(template.modelId)
		if top > base then
			local width, depth = template.w * cell, template.d * cell
			add(parts, "templateBase", "template:" .. template.ref, { width, top - base, depth }, {
				originX + (template.cellX - 1) * cell + width / 2,
				(top + base) / 2,
				originZ + (template.cellZ - 1) * cell + depth / 2,
			}, surf(style, "templateBase", template.cellX, template.cellZ, 17))
		end
	end
end

-- A template is a clone order, not geometry. The renderer emits one spec per
-- descriptor carrying the asset id; `Build.apply` clones that model from
-- `ServerStorage.Assets.Templates` instead of building a box (task 0038). The
-- position is the footprint's minimum corner on the floor plane, which is where
-- the model's `WorldPivot` is authored, so the clone needs no further maths.
-- `size` is advisory: the model carries its own dimensions.
--
-- M19 takes over how and when this is applied (streaming, unloading, yaw and
-- opening choice); this module only states the order.
local function templateModels(
	parts: { Part },
	layout: any,
	originX: number,
	originZ: number,
	style: any
): ()
	local cell = layout.cell
	for _, template in ipairs(layout.templates) do
		local index = idx(layout, template.cellX, template.cellZ)
		local level = layout.floorY[index] or 0
		add(
			parts,
			"template",
			"template:" .. template.ref,
			{ template.w * cell, 0, template.d * cell },
			{
				originX + (template.cellX - 1) * cell,
				level,
				originZ + (template.cellZ - 1) * cell,
			},
			surf(style, "ceiling", template.cellX, template.cellZ, 18),
			{ template = template.modelId }
		)
	end
end

-- Debug only (task 0036): a flat pad over a reserved template footprint, so
-- placement is visible on its own. Production emits the clone order instead, so
-- the marker never reaches a geometry fingerprint.
local function templateMarkers(
	parts: { Part },
	layout: any,
	originX: number,
	originZ: number,
	style: any
): ()
	local cell = layout.cell
	for _, template in ipairs(layout.templates) do
		local index = idx(layout, template.cellX, template.cellZ)
		local level = layout.floorY[index] or 0
		add(
			parts,
			"templateMarker",
			"template:" .. template.ref,
			{ template.w * cell, 0.2, template.d * cell },
			{ originX + template.x, level + 0.1, originZ + template.z },
			surf(style, "ceiling", template.cellX, template.cellZ, 19),
			{ canCollide = false, tag = "qa" }
		)
	end
end

function ChunkRenderer.describe(layout: any, options: any?): { Part }
	local style = styleOf(options and options.style, options and options.surfaces)
	style.zoned = zonedOf(layout, options)
	style.variantFor = if options ~= nil then options.variantFor else nil
	style.moduleFor = if options ~= nil then options.moduleFor else nil
	if options ~= nil and options.openings ~= nil then
		style.openings = {
			width = options.openings.width or DEFAULTS.openings.width,
			height = options.openings.height or DEFAULTS.openings.height,
		}
	end
	style.cellX0 = layout.cx * layout.n
	style.cellZ0 = layout.cz * layout.n
	local parts: { Part } = {}
	local originX, originZ = LayoutModule.origin(layout)
	local debug = options ~= nil and options.debug == true

	local base, top = massBounds(layout)

	floors(parts, layout, originX, originZ, style, base)
	ceilings(parts, layout, originX, originZ, style, top)
	solids(parts, layout, originX, originZ, style)
	walls(parts, layout, originX, originZ, style)
	soffits(parts, layout, originX, originZ, style)
	hangWalls(parts, layout, originX, originZ, style)
	columns(parts, layout, originX, originZ, style)
	ramps(parts, layout, originX, originZ, style)
	steps(parts, layout, originX, originZ, style)
	templateBases(parts, layout, originX, originZ, style, base)
	templateCaps(parts, layout, originX, originZ, style, top)
	templateModels(parts, layout, originX, originZ, style)
	if options ~= nil and options.enclosure == "perimeter" then
		perimeter(parts, layout, originX, originZ, style, options.worldChunks, base, top)
	end
	details(parts, layout, originX, originZ, style, debug)
	if debug then
		templateMarkers(parts, layout, originX, originZ, style)
	end

	if #parts > style.budget then
		error(
			string.format("ChunkRenderer: %d parts exceeds the budget of %d", #parts, style.budget),
			2
		)
	end
	return parts
end

return ChunkRenderer
