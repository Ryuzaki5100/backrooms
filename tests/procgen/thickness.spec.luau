--!strict

-- Variable wall thickness per wall segment (task 0103): determinism, the band
-- distribution, one thickness per segment, seam safety, the renderer's use of it,
-- the walk graph and metrics, and a single number staying exactly as it was.

local H = require("../harness")
local ChunkLayout = require("../../src/shared/procgen/grid/ChunkLayout")
local ChunkRenderer = require("../../src/shared/procgen/grid/ChunkRenderer")
local WalkGraph = require("../../src/shared/procgen/grid/WalkGraph")
local Metrics = require("../../src/shared/procgen/Metrics")
local OpenAdditive = require("../../src/shared/procgen/strategies/OpenAdditive")
local style = require("../../src/shared/procgen/level/systems/style")
local Level0 = require("../../src/config/levels/Level_0")
local fs = require("@lune/fs")
local serde = require("@lune/serde")

local MIX = {
	bands = {
		{ min = 0.5, max = 0.75, weight = 15 },
		{ min = 1, max = 1, weight = 55 },
		{ min = 1.25, max = 2, weight = 20 },
		{ min = 2.5, max = 3, weight = 10 },
	},
	step = 0.25,
	segmentCells = 3,
}

local function clone(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for k, v in pairs(value) do
		copy[k] = clone(v)
	end
	return copy
end

local function demo(seed: number): any
	local config = clone(Level0)
	config.world = clone(Level0.world)
	config.world.worldSizeChunks = 3
	config.world.boundaryMode = "wrap"
	return OpenAdditive.world(config, seed)
end

-- Thickness of a wall part: its short horizontal side. Perimeter-free demo worlds
-- only, where every tall "wall" part is a run, a jamb run or a soffit.
local function thicknessOf(part: any): number
	return math.min(part.size[1], part.size[3])
end

local function isWall(part: any): boolean
	-- Solid masses are wall parts too, but a cell wide; a wall is a thin slab.
	return part.kind == "wall" and part.size[2] > 4 and thicknessOf(part) < 8
end

H.test("a number is one thickness with no segments", function()
	local spec = ChunkLayout.thicknessSpec(1.5, 7)
	H.eq(spec.variable, false, "not variable")
	for k = -5, 40 do
		local t, segment = ChunkLayout.thicknessAt(spec, "E", k, k * 3)
		H.eq(t, 1.5, "thickness")
		H.eq(segment, 0, "segment")
	end
end)

H.test("thickness is deterministic and depends on the seed", function()
	local a = ChunkLayout.thicknessSpec(MIX, 42)
	local b = ChunkLayout.thicknessSpec(clone(MIX), 42)
	local other = ChunkLayout.thicknessSpec(MIX, 43)
	local differs = 0
	for line = -20, 20 do
		for along = -20, 20 do
			local ta, sa = ChunkLayout.thicknessAt(a, "S", line, along)
			local tb, sb = ChunkLayout.thicknessAt(b, "S", line, along)
			H.eq(ta, tb, "same inputs, same thickness")
			H.eq(sa, sb, "same segment")
			if ChunkLayout.thicknessAt(other, "S", line, along) ~= ta then
				differs += 1
			end
		end
	end
	H.ok(differs > 100, "another seed draws other thicknesses: " .. differs)
end)

H.test("the distribution follows its bands and snaps to step", function()
	local spec = ChunkLayout.thicknessSpec(MIX, 9)
	local counts = { thin = 0, one = 0, mid = 0, thick = 0 }
	local total = 0
	for line = 0, 99 do
		for segment = 0, 99 do
			-- one sample per segment: step by segmentCells along the line
			local t = ChunkLayout.thicknessAt(spec, "E", line, segment * spec.segmentCells)
			H.ok(t >= 0.5 and t <= 3, "inside the overall range: " .. t)
			H.eq(t % 0.25, 0, "snapped to the step: " .. t)
			total += 1
			if t <= 0.75 then
				counts.thin += 1
			elseif t == 1 then
				counts.one += 1
			elseif t <= 2 then
				counts.mid += 1
			else
				counts.thick += 1
			end
		end
	end
	local function share(name: string): number
		return (counts :: any)[name] / total
	end
	H.ok(math.abs(share("one") - 0.55) < 0.06, "mostly 1 stud: " .. share("one"))
	H.ok(math.abs(share("thin") - 0.15) < 0.05, "thin share " .. share("thin"))
	H.ok(math.abs(share("mid") - 0.20) < 0.05, "mid share " .. share("mid"))
	H.ok(math.abs(share("thick") - 0.10) < 0.05, "thick share " .. share("thick"))
	H.eq(spec.base, 1, "base is the heaviest band")
end)

H.test("a min / max shorthand is one band", function()
	local spec = ChunkLayout.thicknessSpec({ min = 1, max = 2 }, 1)
	local seen: { [number]: boolean } = {}
	for k = 0, 200 do
		local t = ChunkLayout.thicknessAt(spec, "E", 3, k * spec.segmentCells)
		H.ok(t >= 1 and t <= 2, "in range " .. t)
		seen[t] = true
	end
	H.ok(seen[1] and seen[2] and seen[1.5], "the whole range is used")
end)

H.test("thickness is constant within a segment and changes between segments", function()
	local spec = ChunkLayout.thicknessSpec(MIX, 5)
	local changed, boundaries = 0, 0
	for line = 0, 30 do
		local previousT, previousSegment: number? = nil, nil
		local runStart = 0
		for along = 0, 200 do
			local t, segment = ChunkLayout.thicknessAt(spec, "E", line, along)
			if previousSegment == segment then
				H.eq(t, previousT, "one thickness inside segment " .. segment)
			elseif previousSegment ~= nil then
				boundaries += 1
				H.eq(segment, (previousSegment :: number) + 1, "segments are consecutive")
				H.ok(
					along - runStart <= spec.segmentCells,
					"a segment is at most segmentCells long"
				)
				if t ~= previousT then
					changed += 1
				end
				runStart = along
			end
			previousT, previousSegment = t, segment
		end
	end
	H.ok(
		changed > boundaries * 0.4,
		"neighbouring segments differ: " .. changed .. "/" .. boundaries
	)
end)

H.test("E and S lines draw independently", function()
	local spec = ChunkLayout.thicknessSpec(MIX, 5)
	local same = 0
	for k = 0, 99 do
		if ChunkLayout.thicknessAt(spec, "E", 4, k) == ChunkLayout.thicknessAt(spec, "S", 4, k) then
			same += 1
		end
	end
	H.ok(same < 90, "axes are not copies of each other: " .. same)
end)

H.test("the face thickness is chunk independent: both sides of a seam agree", function()
	local spec = ChunkLayout.thicknessSpec(MIX, 11)
	local n = 18
	-- The same world face asked from two layouts: the owner at its local index, and
	-- a layout whose origin is shifted by one chunk.
	local left = ChunkLayout.new(0, 0, n, 16)
	local right = ChunkLayout.new(1, 0, n, 16)
	for j = 1, n do
		local tLeftEdge = ChunkLayout.faceThickness(spec, left, "E", n, j)
		local tWorld = ChunkLayout.thicknessAt(spec, "E", n - 1, j - 1)
		H.eq(tLeftEdge, tWorld, "E face on the chunk border")
	end
	for i = 1, n do
		-- S face along the seam between chunk 0 and chunk 1 in X: the world cell
		-- index of cell (i, j) of `right` continues `left`.
		local t1 = ChunkLayout.faceThickness(spec, right, "S", i, 4)
		local t2 = ChunkLayout.thicknessAt(spec, "S", 3, n + i - 1)
		H.eq(t1, t2, "S face past the seam")
	end
	-- A run crossing the seam keeps a thickness per segment, whatever the chunk.
	for j = 1, n do
		local a, sa = ChunkLayout.faceThickness(spec, left, "S", n, j)
		local b, sb = ChunkLayout.thicknessAt(spec, "S", j - 1, n - 1)
		H.eq(a, b, "thickness " .. j)
		H.eq(sa, sb, "segment " .. j)
	end
end)

H.test("a single-number style renders what it always did", function()
	local make = demo(42)
	for cz = 0, 2 do
		for cx = 0, 2 do
			local layout = OpenAdditive.layout(make, cx, cz)
			local plain = ChunkRenderer.describe(layout, { style = { budget = 5000 } })
			local one = ChunkRenderer.describe(
				layout,
				{ style = { budget = 5000, wallThickness = 1, thicknessSeed = 42 } }
			)
			H.eq(#plain, #one, "same part count")
			for k, part in ipairs(plain) do
				H.eq(part.size[1], one[k].size[1], "size x")
				H.eq(part.size[3], one[k].size[3], "size z")
				H.eq(part.position[1], one[k].position[1], "x")
				H.eq(part.position[3], one[k].position[3], "z")
			end
			for _, part in ipairs(plain) do
				if isWall(part) then
					H.eq(thicknessOf(part), 1, "every wall is one stud")
				end
			end
		end
	end
end)

H.test("the renderer builds walls of different thickness, constant per part", function()
	local make = demo(42)
	local seen: { [number]: number } = {}
	local walls = 0
	for cz = 0, 2 do
		for cx = 0, 2 do
			local layout = OpenAdditive.layout(make, cx, cz)
			local options = { style = { budget = 8000, wallThickness = MIX, thicknessSeed = 42 } }
			local parts = ChunkRenderer.describe(layout, options)
			local again = ChunkRenderer.describe(layout, options)
			H.eq(#parts, #again, "deterministic part count")
			for k, part in ipairs(parts) do
				H.eq(part.size[1], again[k].size[1], "deterministic size")
				if part.kind == "wall" and part.owner:sub(1, 6) == "chunk:" then
					local t = thicknessOf(part)
					if isWall(part) then
						walls += 1
						seen[t] = (seen[t] or 0) + 1
						H.ok(t >= 0.5 and t <= 3, "thickness in range: " .. t)
						-- A part never spans two segments: its length is at most one
						-- segment plus the cut offset, so it carries one thickness.
					end
				end
			end
		end
	end
	local kinds = 0
	for _ in pairs(seen) do
		kinds += 1
	end
	H.ok(walls > 50, "has walls: " .. walls)
	H.ok(kinds >= 5, "several thicknesses appear: " .. kinds)
	H.ok(seen[1] ~= nil and (seen[1] :: number) / walls > 0.3, "1 stud is the most common")
	H.ok(seen[3] ~= nil or seen[2.5] ~= nil, "thick walls appear")
	H.ok(seen[0.5] ~= nil or seen[0.75] ~= nil, "thin walls appear")
end)

H.test("a wall run is cut only where the thickness changes, not at every segment", function()
	local make = demo(42)
	local limit = MIX.segmentCells * 16
	local longest = 0
	for cz = 0, 2 do
		for cx = 0, 2 do
			local layout = OpenAdditive.layout(make, cx, cz)
			local parts = ChunkRenderer.describe(
				layout,
				{ style = { budget = 8000, wallThickness = MIX, thicknessSeed = 42 } }
			)
			for _, part in ipairs(parts) do
				if isWall(part) and part.kind == "wall" and part.owner:sub(1, 6) == "chunk:" then
					longest = math.max(longest, math.max(part.size[1], part.size[3]))
				end
			end
		end
	end
	-- Neighbouring segments often draw the same band; their runs now join.
	H.ok(longest > limit, "a run spans more than one segment: " .. longest)
end)

-- A chunk with a 1 stud S wall run along z = 2 cells and a perpendicular E wall
-- of the given thickness meeting a doorway or arch on it.
local function junction(kind: string, perp: number): any
	local layout = ChunkLayout.new(0, 0, 4, 16)
	for index = 1, 16 do
		layout.height[index] = 12
	end
	ChunkLayout.seal(layout, "E", 2, 2, true)
	ChunkLayout.seal(layout, "E", 2, 3, true)
	ChunkLayout.seal(layout, "S", 3, 2, true)
	if kind == "arch" then
		layout.archS = layout.archS or {}
		layout.archS[ChunkLayout.index(4, 3, 2)] = true
	else
		layout.doorS = layout.doorS or {}
		layout.doorS[ChunkLayout.index(4, 3, 2)] = true
	end
	return ChunkRenderer.describe(layout, {
		style = { budget = 500, wallThickness = { min = perp, max = perp } },
	})
end

H.test("a thick perpendicular wall never pokes into a doorway or arch opening", function()
	-- The E wall on x = 32 meets the S face of cell (3, 2): the opening's west edge is
	-- x = 32 + jamb (door, 3) or 32 + post (arch, 1.5). A 4 stud wall reaches to 34.
	local function edge(kind: string, perp: number): number
		local widest = 0
		for _, part in ipairs(junction(kind, perp)) do
			if part.kind == "doorJamb" or part.kind == "archPost" then
				if part.position[1] < 40 then
					widest = math.max(widest, part.size[1])
				end
			end
		end
		return widest
	end
	H.eq(edge("door", 4), 3, "a 4 stud wall stays inside the 3 stud jamb")
	H.eq(edge("arch", 4), 2, "the post grows to the wall's half thickness")
	H.eq(edge("arch", 1), 1.5, "a thin wall leaves the post alone")
	H.eq(edge("arch", 2), 1.5, "a 2 stud wall reaches 1, inside the post")
end)

H.test("an arch module thinner than the wall falls back to primitives", function()
	local function archModules(wall: number, moduleThickness: number): number
		local parts = junction("arch", wall)
		local layout = ChunkLayout.new(0, 0, 4, 16)
		for index = 1, 16 do
			layout.height[index] = 12
		end
		ChunkLayout.seal(layout, "S", 3, 2, true)
		layout.archS = {}
		layout.archS[ChunkLayout.index(4, 3, 2)] = true
		parts = ChunkRenderer.describe(layout, {
			style = { budget = 500, wallThickness = { min = wall, max = wall } },
			moduleFor = function(role: string)
				if role == "arch" then
					return { id = "a", assetId = "1", dims = { 16, 9, moduleThickness } }
				end
				return nil
			end,
		})
		local count = 0
		for _, part in ipairs(parts) do
			if part.module ~= nil then
				count += 1
			end
		end
		return count
	end
	H.eq(archModules(1, 1.5), 1, "a thicker module frames a thin wall")
	H.eq(archModules(1.5, 1.5), 1, "an equal module fits")
	H.eq(archModules(3, 3), 1, "a module as thick as the wall fits")
	H.eq(archModules(3, 1.5), 0, "a thinner module falls back to boxes")
end)

H.test("the style validator needs 4 studs clear beside the thickest band", function()
	local function problems(value: any, cell: number?): { string }
		return style.validate(nil, {
			style = { wallThickness = value },
			strategy = { params = { cell = cell } },
		})
	end
	H.eq(#problems(MIX, 16), 0, "16 - 3 is plenty")
	H.eq(#problems({ min = 1, max = 4 }, 16), 0, "16 - 4 = 12")
	H.ok(#problems({ min = 1, max = 4 }, 7) > 0, "7 - 4 leaves 3")
	H.eq(#problems({ min = 1, max = 3 }, 7), 0, "7 - 3 leaves 4")
	H.ok(#problems(2, 5) > 0, "a number is checked too")
end)

H.test("doorway and arch pieces take the segment thickness", function()
	local make = demo(42)
	local doors, arches = 0, 0
	for cz = 0, 2 do
		for cx = 0, 2 do
			local layout = OpenAdditive.layout(make, cx, cz)
			local parts = ChunkRenderer.describe(
				layout,
				{ style = { budget = 8000, wallThickness = MIX, thicknessSeed = 42 } }
			)
			for _, part in ipairs(parts) do
				if part.kind == "doorJamb" then
					doors += 1
					local across = math.min(part.size[1], part.size[3])
					H.ok(across >= 0.5 and across <= 3, "jamb thickness " .. across)
				elseif part.kind == "archWall" then
					arches += 1
					local across = math.min(part.size[1], part.size[3])
					H.ok(across >= 0.5 and across <= 3, "arch wall thickness " .. across)
				end
			end
		end
	end
	H.ok(doors + arches > 0, "the demo world has doorways or arches")
end)

H.test("a wall module stands in only where its thickness matches", function()
	local make = demo(42)
	local function moduleFor(role: string): any
		if role == "wall" then
			return { id = "l0_wall", assetId = "rbxassetid://1", dims = { 16, 12, 1 } }
		end
		return nil
	end
	local modules, others = 0, 0
	for cz = 0, 2 do
		for cx = 0, 2 do
			local layout = OpenAdditive.layout(make, cx, cz)
			local parts = ChunkRenderer.describe(layout, {
				style = { budget = 8000, wallThickness = MIX, thicknessSeed = 42 },
				moduleFor = moduleFor,
			})
			for _, part in ipairs(parts) do
				if part.kind == "wall" and part.module ~= nil then
					modules += 1
					H.eq(thicknessOf(part), 1, "a module only stands in for a 1 stud wall")
				elseif isWall(part) then
					others += 1
				end
			end
		end
	end
	H.ok(others > 0, "other thicknesses keep their primitive")
	print(string.format("  [thickness] %d wall modules, %d primitive walls", modules, others))
end)

H.test("thick walls never close a walkable cell", function()
	local spec = ChunkLayout.thicknessSpec(MIX, 3)
	H.eq(WalkGraph.clearWidth(ChunkLayout.new(0, 0, 4, 16), MIX, 3), 13, "16 - 3 studs clear")
	H.eq(spec.max, 3, "max")
	local make = demo(42)
	for cz = 0, 2 do
		for cx = 0, 2 do
			local layout = OpenAdditive.layout(make, cx, cz)
			local blocked = WalkGraph.blockedByThickness(layout, MIX, 42)
			H.eq(#blocked, 0, "no cell narrower than 4 studs")
			-- Thickness never changes the edges: walls are centred on their face.
			local before = WalkGraph.build(layout)
			local after = WalkGraph.build(layout, { thickness = MIX })
			H.eq(#before.edges, #after.edges, "same edges")
		end
	end
	-- A 16-stud cell pinched by two 12-stud walls would be blocked.
	local pinched = ChunkLayout.new(0, 0, 3, 16)
	for index = 1, 9 do
		pinched.height[index] = 12
	end
	ChunkLayout.seal(pinched, "E", 1, 2, true)
	ChunkLayout.seal(pinched, "E", 2, 2, true)
	local fat = { min = 4, max = 4 }
	H.eq(#WalkGraph.blockedByThickness(pinched, fat, 1, 14), 1, "the middle cell is pinched")
end)

H.test("metrics measure wall area by the segment thickness", function()
	local make = demo(42)
	local layouts = {}
	for cz = 0, 2 do
		for cx = 0, 2 do
			layouts[cx .. ":" .. cz] = OpenAdditive.layout(make, cx, cz)
		end
	end
	local plain = Metrics.compute(make, layouts, { sightlineStride = 12 })
	local one = Metrics.compute(make, layouts, { sightlineStride = 12, wallThickness = 1 })
	H.eq(plain.walkable, one.walkable, "a number is today's walkable area")
	H.eq(plain.meanWallThickness, 1, "mean of one")
	local mixed = Metrics.compute(
		make,
		layouts,
		{ sightlineStride = 12, wallThickness = MIX, thicknessSeed = 42 }
	)
	H.eq(mixed.wallLength, plain.wallLength, "walls are the same walls")
	H.ok(mixed.meanWallThickness > 0.8 and mixed.meanWallThickness < 1.8, "mean thickness")
	H.eq(mixed.wallArea, mixed.wallLength * mixed.meanWallThickness, "area = length x mean")
end)

H.test("the style system validates wall thickness", function()
	local function problems(value: any): { string }
		return style.validate(nil, { style = { wallThickness = value } })
	end
	H.eq(#problems(nil), 0, "absent is fine")
	H.eq(#problems(1), 0, "a number")
	H.eq(#problems(MIX), 0, "a distribution")
	H.eq(#problems({ min = 1, max = 2 }), 0, "a range")
	H.ok(#problems(0.1) > 0, "too thin")
	H.ok(#problems(5) > 0, "too thick")
	H.ok(#problems({ min = 2, max = 1 }) > 0, "min above max")
	H.ok(#problems({ bands = {} }) > 0, "no bands")
	H.ok(#problems({ bands = { { min = 1, max = 2, weight = 0 } } }) > 0, "zero weight")
	H.ok(#problems({ min = 1, max = 2, segmentCells = 1.5 }) > 0, "fractional segment")
end)

H.test("the schema accepts a number or a distribution for style.wallThickness", function()
	local schema = serde.decode("json", fs.readFile("config/schema.json"))
	local property = schema.properties.style.properties.wallThickness
	H.ok(property ~= nil, "wallThickness is in the schema")
	local kinds = table.concat(property.type, ",")
	H.ok(string.find(kinds, "number", 1, true) ~= nil, "a number")
	H.ok(string.find(kinds, "object", 1, true) ~= nil, "an object")
	H.ok(property.properties.bands ~= nil, "bands")
end)
