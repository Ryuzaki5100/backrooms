--!strict

-- Cell-grid layout (ADR 0024).
--
-- A cell strategy describes a chunk as cells and faces, not as nodes and edges.
-- That is the whole reason this package exists: a 18x18 chunk is 324 cells and
-- ~350 faces, which is a few kilobytes, whereas the node plan would need 324
-- nodes with ids, ports and a codec. Rendering merges this into a few dozen
-- parts.
--
-- Face ownership: a face is built by the cell with the lower world coordinate.
-- Inside a chunk that means `sealedE` and `sealedS` always, and `sealedW` /
-- `sealedN` are only ever read as border information (never built), so no face
-- is built twice and no chunk needs its neighbour's content.

local Hash = if script ~= nil then require(script.Parent.Parent.Hash) else require("../Hash")

local Layout = {}

export type Detail = {
	id: string,
	cellX: number,
	cellZ: number,
	x: number,
	z: number,
}

-- An authored set piece reserved on the grid. `cellX`/`cellZ` is the
-- north-west cell of the footprint; `x`/`z` is its centre in chunk-local studs;
-- `modelId` is the asset's `noclipTemplateId` (see 20-assets/templates).
export type Template = {
	ref: string,
	modelId: string,
	cellX: number,
	cellZ: number,
	w: number,
	d: number,
	x: number,
	z: number,
}

export type Layout = {
	cx: number,
	cz: number,
	n: number,
	cell: number,
	-- 1..n, index = i + (j - 1) * n
	solid: { boolean },
	-- Interior height (ceilingY = floorY + height).
	height: { number },
	-- Top surface of the floor. 0 everywhere until terrain (ADR 0029).
	floorY: { number },
	-- nil, or { axis = "x"|"z", dir = 1|-1, lowY, highY }. The cell's floor is
	-- replaced by a wedge; the ramp belongs to the higher side.
	ramp: { any },
	-- A thin column at the cell centre (a pillar-grid zone).
	column: { boolean },
	-- A wall with a crouch gap under it: passable, but blocked above `clearance`.
	hangE: { boolean },
	hangS: { boolean },
	-- Only the owning side is stored: E and S. Storing the mirror (W/N) too let
	-- the connectivity pass open one copy and leave the other, so borders
	-- disagreed with themselves.
	sealedE: { boolean },
	sealedS: { boolean },
	-- A doorway in a sealed face (task 0092): the face stays `sealed` (renderers
	-- still see a wall) but it is walkable, so every walk, metric and clearing
	-- check reads `sealed and not door`. Only owned faces (E and S) are stored, and
	-- never on the chunk border, so no seam has to agree on one.
	doorE: { boolean },
	doorS: { boolean },
	-- An arch in a sealed face (task 0094, always walkable since task 0102): a
	-- smooth curved opening a character can walk through. The face stays `sealed`
	-- (renderers still see a face to fill) and is never a door, but every walk,
	-- metric and clearing check treats it as open, like a doorway. Owned faces
	-- only, never on the chunk border.
	archE: { boolean },
	archS: { boolean },
	-- Heights and floor levels across the east and south borders, for wall spans.
	outHeightE: { number },
	outHeightS: { number },
	outFloorE: { number },
	outFloorS: { number },
	details: { Detail },
	-- Cells reserved by a template footprint (task 0036). Nothing is built from
	-- them yet: the descriptor only reserves ground for a future model.
	templateCell: { boolean },
	templates: { Template },
}

function Layout.index(n: number, i: number, j: number): number
	return i + (j - 1) * n
end

function Layout.new(cx: number, cz: number, n: number, cell: number): Layout
	local layout: Layout = {
		cx = cx,
		cz = cz,
		n = n,
		cell = cell,
		solid = {},
		height = {},
		floorY = {},
		ramp = {},
		column = {},
		hangE = {},
		hangS = {},
		sealedE = {},
		sealedS = {},
		doorE = {},
		doorS = {},
		archE = {},
		archS = {},
		outHeightE = {},
		outHeightS = {},
		outFloorE = {},
		outFloorS = {},
		details = {},
		templateCell = {},
		templates = {},
	}
	for index = 1, n * n do
		layout.solid[index] = false
		layout.height[index] = 0
		layout.floorY[index] = 0
		layout.column[index] = false
		layout.hangE[index] = false
		layout.hangS[index] = false
		layout.sealedE[index] = false
		layout.sealedS[index] = false
		layout.doorE[index] = false
		layout.doorS[index] = false
		layout.archE[index] = false
		layout.archS[index] = false
		layout.templateCell[index] = false
	end
	for j = 1, n do
		layout.outHeightE[j] = 0
		layout.outHeightS[j] = 0
		layout.outFloorE[j] = 0
		layout.outFloorS[j] = 0
	end
	return layout
end

function Layout.get(layout: Layout, i: number, j: number): boolean
	return layout.solid[Layout.index(layout.n, i, j)] == true
end

function Layout.set(layout: Layout, i: number, j: number, solid: boolean): ()
	local index = Layout.index(layout.n, i, j)
	layout.solid[index] = solid
end

-- Origin of the chunk in world studs.
function Layout.origin(layout: Layout): (number, number)
	return layout.cx * layout.n * layout.cell, layout.cz * layout.n * layout.cell
end

function Layout.worldCell(layout: Layout, i: number, j: number): (number, number)
	return layout.cx * layout.n + i - 1, layout.cz * layout.n + j - 1
end

-- Whether a face is sealed. `axis` is "E" (between i and i+1) or "S" (between j
-- and j+1). Used by the connectivity pass, which is allowed to open faces.
function Layout.isSealed(layout: Layout, axis: string, i: number, j: number): boolean
	local index = Layout.index(layout.n, i, j)
	if axis == "E" then
		return layout.sealedE[index] == true
	end
	return layout.sealedS[index] == true
end

-- Whether a face is a wall nothing can walk through: sealed and without a
-- doorway or an arch (task 0102). Hand-built layouts may carry no door or arch
-- tables.
function Layout.isWall(layout: Layout, axis: string, i: number, j: number): boolean
	local index = Layout.index(layout.n, i, j)
	local sealed, door, arch = layout.sealedS, layout.doorS, layout.archS
	if axis == "E" then
		sealed, door, arch = layout.sealedE, layout.doorE, layout.archE
	end
	return sealed[index] == true
		and not (door ~= nil and door[index] == true)
		and not (arch ~= nil and arch[index] == true)
end

function Layout.seal(layout: Layout, axis: string, i: number, j: number, value: boolean): ()
	local index = Layout.index(layout.n, i, j)
	if axis == "E" then
		layout.sealedE[index] = value
	else
		layout.sealedS[index] = value
	end
end

-- Is the cell inside the chunk (not on the outer ring)?
function Layout.isInner(layout: Layout, i: number, j: number): boolean
	return i > 1 and j > 1 and i < layout.n and j < layout.n
end

-- Wall thickness (task 0103).
--
-- `style.wallThickness` is a number (one thickness everywhere, as before) or a
-- distribution:
--
--   { bands = { { min, max, weight? }, ... }, step = 0.25, segmentCells = 3, base? }
--   { min, max }                      -- shorthand for one band
--
-- A wall SEGMENT is `segmentCells` consecutive cells along one wall line, cut at
-- world coordinates (shifted per line by a hash so the cuts of neighbouring
-- lines do not align). A segment takes one thickness, a pure function of
-- (seed, axis, line, segment): the band is drawn by weight, the value uniformly
-- inside the band and snapped to `step`. Nothing depends on the chunk, so two
-- chunks agree about a wall that crosses their seam, and a wall never jitters
-- from cell to cell. A plain number has no segments: `segment` is always 0 and
-- the thickness is that number, so a single-number level builds exactly what it
-- built before.
--
-- Walls stay centred on their face, so a wall of thickness t reaches t / 2 into
-- each neighbouring cell. `Layout.clearWidth` is what is left of a cell between
-- two opposing walls of the thickest kind.
export type Thickness = {
	variable: boolean,
	base: number,
	max: number,
	min: number,
	step: number,
	segmentCells: number,
	seed: number,
	bands: { { min: number, max: number, weight: number } },
	total: number,
}

local DEFAULT_THICKNESS_STEP = 0.25
local DEFAULT_SEGMENT_CELLS = 3

function Layout.thicknessSpec(value: any, seed: number?): Thickness
	if type(value) ~= "table" then
		local base = if type(value) == "number" then value else 1
		return {
			variable = false,
			base = base,
			max = base,
			min = base,
			step = DEFAULT_THICKNESS_STEP,
			segmentCells = DEFAULT_SEGMENT_CELLS,
			seed = 0,
			bands = {},
			total = 0,
		}
	end
	local bands = {}
	local total = 0
	local lo, hi = math.huge, 0
	local heaviest, heaviestWeight = 1, -1
	local source = value.bands or { { min = value.min, max = value.max, weight = 1 } }
	for _, band in ipairs(source) do
		local bandMin = band.min or band.max or 1
		local bandMax = band.max or bandMin
		local weight = band.weight or 1
		table.insert(bands, { min = bandMin, max = bandMax, weight = weight })
		total += weight
		lo = math.min(lo, bandMin)
		hi = math.max(hi, bandMax)
		if weight > heaviestWeight then
			heaviest, heaviestWeight = #bands, weight
		end
	end
	if #bands == 0 then
		return Layout.thicknessSpec(1, seed)
	end
	local top = bands[heaviest]
	return {
		variable = true,
		base = value.base or (top.min + top.max) / 2,
		max = hi,
		min = lo,
		step = value.step or DEFAULT_THICKNESS_STEP,
		segmentCells = math.max(1, math.floor(value.segmentCells or DEFAULT_SEGMENT_CELLS)),
		seed = math.floor(seed or 0),
		bands = bands,
		total = total,
	}
end

-- Thickness and segment index of the wall at world cell `along` of wall line
-- `line`. `axis` is "E" (a face between world cells line and line + 1, running
-- along world Z) or "S" (between line and line + 1 in Z, running along world X).
function Layout.thicknessAt(
	spec: Thickness,
	axis: string,
	line: number,
	along: number
): (number, number)
	if not spec.variable then
		return spec.base, 0
	end
	local segmentCells = spec.segmentCells
	local offset = Hash.coord(spec.seed, "wall.thickness.cut:" .. axis, line, 0) % segmentCells
	local segment = math.floor((along + offset) / segmentCells)
	local h = Hash.coord(spec.seed, "wall.thickness:" .. axis, line, segment)
	local pick = (h % 65536) / 65536 * spec.total
	local band = spec.bands[#spec.bands]
	local acc = 0
	for _, candidate in ipairs(spec.bands) do
		acc += candidate.weight
		if pick < acc then
			band = candidate
			break
		end
	end
	local fraction = bit32.rshift(h, 16) / 65536
	local value = band.min + fraction * (band.max - band.min)
	if spec.step > 0 then
		value = math.floor(value / spec.step + 0.5) * spec.step
	end
	return math.clamp(value, band.min, band.max), segment
end

-- Thickness of the face owned by cell (i, j) of `layout`, and its segment.
function Layout.faceThickness(
	spec: Thickness,
	layout: Layout,
	axis: string,
	i: number,
	j: number
): (number, number)
	if not spec.variable then
		return spec.base, 0
	end
	local gx, gz = layout.cx * layout.n + i - 1, layout.cz * layout.n + j - 1
	if axis == "E" then
		return Layout.thicknessAt(spec, "E", gx, gz)
	end
	return Layout.thicknessAt(spec, "S", gz, gx)
end

-- Width of a cell that stays clear between two opposing walls of the thickest
-- kind: both reach `max / 2` into the cell.
function Layout.clearWidth(spec: Thickness, cell: number): number
	return cell - spec.max
end

return Layout
