--!strict

-- Doorway flags (task 0092): `doorE` / `doorS` mark sealed faces that can be
-- walked through. The face stays sealed (renderers still see a wall); the walk
-- graph, metrics and template clearing read `sealed and not door`. Doors are
-- ADDED after the whole repair, so share 0 and share 0.15 differ by the flags
-- alone, and the placement is a pure function of seed and wall line.

local H = require("../harness")
local OpenAdditive = require("../../src/shared/procgen/strategies/OpenAdditive")
local ChunkLayout = require("../../src/shared/procgen/grid/ChunkLayout")
local WalkGraph = require("../../src/shared/procgen/grid/WalkGraph")
local Metrics = require("../../src/shared/procgen/Metrics")
local Config = require("../../src/shared/procgen/Config")
local ChunkRenderer = require("../../src/shared/procgen/grid/ChunkRenderer")
local Common = require("../../src/shared/procgen/features/Common")
local Level0 = require("../../src/config/levels/Level_0")

local SHARE = 0.15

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

-- Level 0 as shipped, with the doorway share overridden (nil removes it).
local function world(seed: number, share: number?, boundary: string?): any
	local config = clone(Level0)
	config.generate.openings.share = share
	if boundary == "wrap" then
		config.world.worldSizeChunks = 3
		config.world.boundaryMode = "wrap"
	end
	return OpenAdditive.world(config, seed)
end

-- The two cells either side of every door face of a layout.
local function mouthsOf(layout: any): { [number]: boolean }
	local n = layout.n
	local mouths = {}
	for index = 1, n * n do
		if layout.doorE[index] then
			mouths[index], mouths[index + 1] = true, true
		end
		if layout.doorS[index] then
			mouths[index], mouths[index + n] = true, true
		end
	end
	return mouths
end

-- Everything a layout decides except the door flags. `ignoreColumns` masks the
-- columns of those cells (a door mouth is kept clear of pillars, task 0093).
local function body(layout: any, ignoreColumns: { [number]: boolean }?): string
	local parts = {}
	for index = 1, layout.n * layout.n do
		parts[#parts + 1] = table.concat({
			if layout.solid[index] then "S" else "o",
			tostring(layout.height[index]),
			tostring(layout.floorY[index]),
			if layout.sealedE[index] then "E" else "-",
			if layout.sealedS[index] then "s" else "-",
			if layout.ramp[index] ~= nil then "r" else "-",
			if layout.column[index] and not (ignoreColumns ~= nil and ignoreColumns[index])
				then "c"
				else "-",
			if layout.hangE[index] then "h" else "-",
			if layout.hangS[index] then "v" else "-",
		})
	end
	return table.concat(parts, "|")
end

local function doorsOf(layout: any): string
	local parts = {}
	for index = 1, layout.n * layout.n do
		parts[#parts + 1] = (if layout.doorE[index] then "E" else "-")
			.. (if layout.doorS[index] then "s" else "-")
	end
	return table.concat(parts)
end

local function countDoors(layout: any): number
	local count = 0
	for index = 1, layout.n * layout.n do
		if layout.doorE[index] then
			count += 1
		end
		if layout.doorS[index] then
			count += 1
		end
	end
	return count
end

H.test("share 0 (or absent) is inert: no doors, the same layout, the same fingerprint", function()
	for _, seed in ipairs({ 42, 1337 }) do
		local absent = world(seed, nil)
		local zero = world(seed, 0)
		for cz = 0, 1 do
			for cx = 0, 1 do
				local a = OpenAdditive.layout(absent, cx, cz)
				local b = OpenAdditive.layout(zero, cx, cz)
				H.eq(countDoors(a), 0, "no doors without a share")
				H.eq(countDoors(b), 0, "no doors at share 0")
				H.eq(body(a), body(b), "layouts identical")
				H.eq(doorsOf(a), doorsOf(b))
			end
		end
	end
	local plain, zero, shared = clone(Level0), clone(Level0), clone(Level0)
	plain.generate.openings.share = nil
	zero.generate.openings.share = 0
	shared.generate.openings.share = SHARE
	H.eq(Config.fingerprint(zero), Config.fingerprint(plain), "share 0 keeps the fingerprint")
	H.neq(Config.fingerprint(shared), Config.fingerprint(plain), "a share changes it")
end)

H.test("the shipped Level 0 carries the doorway share", function()
	H.eq(Level0.generate.openings.share, SHARE)
	H.eq(world(42, SHARE).doorShare, SHARE)
end)

-- Wall-mounted details (`where: near_wall`) the doorway filter may drop.
local function mountedIds(): { [string]: boolean }
	local ids = {}
	for _, detail in ipairs(Level0.details) do
		for _, rule in ipairs(detail.where or {}) do
			if rule == "near_wall" then
				ids[detail.id] = true
			end
		end
	end
	return ids
end

H.test("doors are additive: share 0.15 adds flags and clears only the door mouths", function()
	local mounted = mountedIds()
	H.ok(mounted.wall_stain == true, "wall_stain is the near_wall detail")
	local cleared, dropped = 0, 0
	for _, seed in ipairs({ 42, 1337 }) do
		local without = world(seed, 0)
		local with = world(seed, SHARE)
		for cz = 0, 1 do
			for cx = 0, 1 do
				local a = OpenAdditive.layout(without, cx, cz)
				local b = OpenAdditive.layout(with, cx, cz)
				local mouths = mouthsOf(b)
				local where = "seed " .. seed .. " chunk " .. cx .. "," .. cz
				-- Every cell, wall, height and ramp as without doors; a column at a door
				-- mouth is the one thing that may be missing.
				H.eq(body(a, mouths), body(b, mouths), where)
				for index in pairs(mouths) do
					H.ok(not b.column[index], where .. ": a pillar stands in a doorway mouth")
					if a.column[index] then
						cleared += 1
					end
				end
				-- Details: the same, minus wall-mounted ones at a door mouth.
				local kept = {}
				for _, detail in ipairs(a.details) do
					local at = ChunkLayout.index(a.n, detail.cellX, detail.cellZ)
					if mounted[detail.id] and mouths[at] then
						dropped += 1
					else
						table.insert(kept, detail)
					end
				end
				H.eq(#b.details, #kept, where .. ": details")
				for position, detail in ipairs(b.details) do
					H.eq(detail.id, kept[position].id, where .. ": detail order")
					H.eq(detail.cellX, kept[position].cellX)
					H.eq(detail.cellZ, kept[position].cellZ)
				end
				for _, detail in ipairs(b.details) do
					local at = ChunkLayout.index(b.n, detail.cellX, detail.cellZ)
					H.ok(
						not (mounted[detail.id] and mouths[at]),
						where .. ": " .. detail.id .. " at a door mouth"
					)
				end
			end
		end
	end
	print(
		string.format(
			"  [doors] mouths cleared of %d pillars and %d wall details over 8 chunks",
			cleared,
			dropped
		)
	)
end)

H.test("doors are deterministic per seed and independent of chunk order", function()
	local first = world(42, SHARE)
	local alone = OpenAdditive.layout(first, 2, 1)
	local second = world(42, SHARE)
	OpenAdditive.layout(second, 0, 0)
	OpenAdditive.layout(second, 1, 1)
	local after = OpenAdditive.layout(second, 2, 1)
	H.eq(doorsOf(alone), doorsOf(after), "chunk order independence")
	H.eq(doorsOf(alone), doorsOf(OpenAdditive.layout(world(42, SHARE), 2, 1)), "same seed")
	H.neq(
		doorsOf(alone),
		doorsOf(OpenAdditive.layout(world(1337, SHARE), 2, 1)),
		"a different seed moves the doors"
	)
end)

H.test("doors stand only on sealed, flat, walkable faces inside the chunk", function()
	local total = 0
	for _, seed in ipairs({ 42, 1337 }) do
		local make = world(seed, SHARE)
		local n = make.n
		for cz = -1, 1 do
			for cx = -1, 1 do
				local layout = OpenAdditive.layout(make, cx, cz)
				for j = 1, n do
					for i = 1, n do
						local index = ChunkLayout.index(n, i, j)
						local where = "seed " .. seed .. " chunk " .. cx .. "," .. cz
						for _, face in ipairs({ { "E", 1, 0 }, { "S", 0, 1 } }) do
							local door = if face[1] == "E" then layout.doorE else layout.doorS
							if door[index] then
								total += 1
								local other = ChunkLayout.index(n, i + face[2], j + face[3])
								H.ok(
									i + face[2] <= n and j + face[3] <= n,
									where .. ": on the border"
								)
								H.ok(
									ChunkLayout.isSealed(layout, face[1], i, j),
									where .. ": door in an open face"
								)
								H.ok(
									not layout.solid[index] and not layout.solid[other],
									where .. ": mass"
								)
								H.ok(
									not layout.templateCell[index]
										and not layout.templateCell[other],
									where .. ": template"
								)
								H.ok(
									layout.ramp[index] == nil and layout.ramp[other] == nil,
									where .. ": ramp"
								)
								H.eq(layout.floorY[index], layout.floorY[other], where .. ": step")
								H.ok(
									not ChunkLayout.isWall(layout, face[1], i, j),
									where .. ": isWall"
								)
							end
						end
					end
				end
			end
		end
	end
	H.ok(total > 0, "the sweep found doors")
end)

H.test("a door agrees with the wall-line hash and no two stand side by side", function()
	for _, seed in ipairs({ 42, 1337 }) do
		-- Infinite world: chunk borders at negative and positive coordinates.
		local make = world(seed, SHARE)
		local n = make.n
		local doorAt: { [string]: boolean } = {}
		for cz = -1, 1 do
			for cx = -1, 1 do
				local layout = OpenAdditive.layout(make, cx, cz)
				for j = 1, n do
					for i = 1, n do
						local index = ChunkLayout.index(n, i, j)
						local gx, gz = cx * n + i - 1, cz * n + j - 1
						if layout.doorE[index] then
							doorAt["x:" .. (gx + 1) .. ":" .. gz] = true
							local roll = Common.hash01(seed, "door:x", gx + 1, gz)
							H.ok(roll < SHARE, "door rolls below the share")
							H.ok(
								not (Common.hash01(seed, "door:x", gx + 1, gz - 1) < SHARE),
								"the face before it does not roll a door"
							)
						end
						if layout.doorS[index] then
							doorAt["z:" .. (gz + 1) .. ":" .. gx] = true
							H.ok(Common.hash01(seed, "door:z", gz + 1, gx) < SHARE)
							H.ok(not (Common.hash01(seed, "door:z", gz + 1, gx - 1) < SHARE))
						end
					end
				end
			end
		end
		-- Adjacent along a line, across chunk borders too (rows n and 1 of two
		-- chunks are rows k and k + 1 of one line).
		local seen = 0
		for key in pairs(doorAt) do
			seen += 1
			local axis, line, k = string.match(key, "^(%a):(-?%d+):(-?%d+)$")
			H.ok(axis ~= nil, "key")
			H.eq(
				doorAt[axis .. ":" .. line .. ":" .. (tonumber(k) :: number) + 1],
				nil,
				"adjacent doors on " .. key
			)
		end
		H.ok(seen > 0, "seed " .. seed .. " has doors")
	end
end)

H.test("a wrapped chunk repeats its doors", function()
	local make = world(42, SHARE, "wrap")
	H.eq(
		doorsOf(OpenAdditive.layout(make, 0, 0)),
		doorsOf(OpenAdditive.layout(make, 3, 0)),
		"chunk 3 is chunk 0"
	)
end)

H.test("the walk graph and metrics treat a door as open", function()
	local make = world(42, SHARE, "wrap")
	local n = make.n
	local stepMax = 1
	local checked = 0
	local layouts = {}
	for cz = 0, 2 do
		for cx = 0, 2 do
			local layout = OpenAdditive.layout(make, cx, cz)
			layouts[cx .. ":" .. cz] = layout
			local graph = WalkGraph.build(layout, { stepMax = stepMax })
			for index = 1, n * n do
				for _, face in ipairs({ { "E", 1 }, { "S", n } }) do
					local door = if face[1] == "E" then layout.doorE else layout.doorS
					if door[index] then
						checked += 1
						H.ok(
							table.find(graph.adj[index], index + face[2]) ~= nil,
							"the door joins its two cells"
						)
						H.ok(
							table.find(graph.adj[index + face[2]], index) ~= nil,
							"and symmetrically"
						)
						-- Without the flag the wall is a wall again.
						door[index] = false
						local closed = WalkGraph.build(layout, { stepMax = stepMax })
						H.eq(
							table.find(closed.adj[index], index + face[2]),
							nil,
							"a plain sealed face does not join"
						)
						door[index] = true
					end
				end
			end
		end
	end
	H.ok(checked > 0, "doors were checked")

	-- Metrics: a door is open and not a wall.
	local metrics = Metrics.compute(make, layouts, { sightlineStride = 12 })
	local sealed, doors = 0, 0
	for _, layout in pairs(layouts) do
		for index = 1, n * n do
			sealed += (if layout.sealedE[index] then 1 else 0) + (if layout.sealedS[index]
				then 1
				else 0)
			doors += (if layout.doorE[index] then 1 else 0) + (if layout.doorS[index] then 1 else 0)
		end
	end
	H.eq(metrics.doorFaces, doors, "door faces counted")
	H.eq(
		metrics.wallFaces + metrics.doorFaces + metrics.archFaces,
		sealed,
		"doors and arches are not wall faces"
	)
end)

H.test("a hand-built door joins two cells; a layout without door tables still walks", function()
	local layout = ChunkLayout.new(0, 0, 4, 16)
	for index = 1, 16 do
		layout.height[index] = 12
	end
	layout.sealedE[ChunkLayout.index(4, 2, 2)] = true
	local before = WalkGraph.build(layout, { stepMax = 1 })
	H.eq(table.find(before.adj[ChunkLayout.index(4, 2, 2)], ChunkLayout.index(4, 3, 2)), nil)
	layout.doorE[ChunkLayout.index(4, 2, 2)] = true
	local after = WalkGraph.build(layout, { stepMax = 1 })
	H.ok(table.find(after.adj[ChunkLayout.index(4, 2, 2)], ChunkLayout.index(4, 3, 2)) ~= nil)
	H.ok(ChunkLayout.isSealed(layout, "E", 2, 2), "the face stays sealed")
	H.ok(not ChunkLayout.isWall(layout, "E", 2, 2), "but is not a wall")

	local bare: any = {
		n = 4,
		solid = layout.solid,
		templateCell = layout.templateCell,
		floorY = layout.floorY,
		ramp = layout.ramp,
		sealedE = { [ChunkLayout.index(4, 2, 2)] = true },
		sealedS = {},
	}
	local graph = WalkGraph.build(bare, { stepMax = 1 })
	H.eq(table.find(graph.adj[ChunkLayout.index(4, 2, 2)], ChunkLayout.index(4, 3, 2)), nil)
end)

H.test("door counts per chunk (seeds 42 and 1337, 3x3 wrapped world)", function()
	for _, seed in ipairs({ 42, 1337 }) do
		local make = world(seed, SHARE, "wrap")
		local counts, total = {}, 0
		for cz = 0, 2 do
			for cx = 0, 2 do
				local count = countDoors(OpenAdditive.layout(make, cx, cz))
				counts[#counts + 1] = tostring(count)
				total += count
			end
		end
		print(
			string.format(
				"  [doors] seed %d: %d doors over 9 chunks (%s)",
				seed,
				total,
				table.concat(counts, " ")
			)
		)
		H.ok(total > 0, "seed " .. seed)
	end
end)

-- Doorway rendering (task 0093) ------------------------------------------------

local OPEN_W, OPEN_H = 10, 9

local function doorModule(height: number): any
	local letter = ({ [12] = "a", [14] = "b", [16] = "c" })[height]
	return {
		id = "l0_wall_doorway_" .. letter,
		assetId = "door" .. height,
		dims = { 16, height, 1 },
	}
end

-- Offers a doorway module by the wall's height, as KitAssets.moduleFor does.
local function doorProvider(role: string, _zone: string?, height: number?): any
	if role == "doorway" and (height == 12 or height == 14 or height == 16) then
		return doorModule(height :: number)
	end
	return nil
end

local function render(layout: any, moduleFor: any?): { any }
	return ChunkRenderer.describe(layout, { style = { budget = 9000 }, moduleFor = moduleFor })
end

-- A flat n x n layout with one ceiling height per cell, all open.
local function flat(n: number, heightOf: (number, number) -> number): any
	local layout = ChunkLayout.new(0, 0, n, 16)
	for j = 1, n do
		for i = 1, n do
			layout.height[ChunkLayout.index(n, i, j)] = heightOf(i, j)
		end
	end
	return layout
end

local function ofKind(parts: { any }, kind: string): { any }
	local out = {}
	for _, part in ipairs(parts) do
		if part.kind == kind then
			table.insert(out, part)
		end
	end
	return out
end

-- The opening of the door face at cell (i, j): an axis-aligned box.
local function openingBox(layout: any, axis: string, i: number, j: number): (any, any)
	local n, cell = layout.n, layout.cell
	local index = ChunkLayout.index(n, i, j)
	local floor = layout.floorY[index]
	local originX, originZ = layout.cx * n * cell, layout.cz * n * cell
	local cx, cz
	local halfX, halfZ
	if axis == "E" then
		cx, cz = originX + i * cell, originZ + (j - 0.5) * cell
		halfX, halfZ = 0.5, OPEN_W / 2
	else
		cx, cz = originX + (i - 0.5) * cell, originZ + j * cell
		halfX, halfZ = OPEN_W / 2, 0.5
	end
	return { cx - halfX, floor, cz - halfZ }, { cx + halfX, floor + OPEN_H, cz + halfZ }
end

-- Does a (yaw-free) part box overlap the open interior of the box lo..hi?
local function overlaps(part: any, lo: any, hi: any): boolean
	for axis = 1, 3 do
		local half = part.size[axis] / 2
		local centre = part.position[axis]
		if centre + half <= lo[axis] + 1e-6 or centre - half >= hi[axis] - 1e-6 then
			return false
		end
	end
	return true
end

-- Does a part box contain the point?
local function contains(part: any, point: { number }): boolean
	for axis = 1, 3 do
		local half = part.size[axis] / 2
		if math.abs(point[axis] - part.position[axis]) > half + 1e-6 then
			return false
		end
	end
	return true
end

H.test("one door face renders as two jambs and a header around a 10 x 9 opening", function()
	local layout = flat(8, function()
		return 12
	end)
	local index = ChunkLayout.index(8, 3, 2)
	layout.sealedE[index] = true
	layout.doorE[index] = true
	local parts = render(layout)
	H.eq(#ofKind(parts, "wall"), 0, "no wall run on a door face")
	H.eq(#ofKind(parts, "doorway"), 0, "no module without a provider")
	local jambs, headers = ofKind(parts, "doorJamb"), ofKind(parts, "doorHeader")
	H.eq(#jambs, 2, "two jambs")
	H.eq(#headers, 1, "one header")
	-- Jambs: 3 wide each (16 - 10) / 2, full height, on both sides of the opening.
	local zs = { jambs[1].position[3], jambs[2].position[3] }
	table.sort(zs)
	H.eq(zs[1], 1 * 16 + 8 - 6.5, "jamb centre, low side")
	H.eq(zs[2], 1 * 16 + 8 + 6.5, "jamb centre, high side")
	for _, jamb in ipairs(jambs) do
		H.eq(jamb.size[1], 1, "wall thickness")
		H.eq(jamb.size[2], 12, "full wall height")
		H.eq(jamb.size[3], 3, "jamb width")
		H.eq(jamb.position[1], 3 * 16, "on the face line")
		H.eq(jamb.canCollide, true)
	end
	H.eq(headers[1].size[3], OPEN_W, "header spans the opening")
	H.eq(headers[1].size[2], 12 - OPEN_H, "header fills above the opening")
	H.eq(headers[1].position[2], OPEN_H + (12 - OPEN_H) / 2, "header sits on the opening")
	local lo, hi = openingBox(layout, "E", 3, 2)
	for _, part in ipairs(parts) do
		H.ok(not overlaps(part, lo, hi), "a " .. part.kind .. " fills the opening")
	end
end)

H.test("a door run along X is the same frame turned", function()
	local layout = flat(8, function()
		return 14
	end)
	local index = ChunkLayout.index(8, 5, 4)
	layout.sealedS[index] = true
	layout.doorS[index] = true
	local parts = render(layout)
	H.eq(#ofKind(parts, "wall"), 0)
	local jambs = ofKind(parts, "doorJamb")
	H.eq(#jambs, 2)
	for _, jamb in ipairs(jambs) do
		H.eq(jamb.size[1], 3, "jamb width along X")
		H.eq(jamb.size[3], 1, "thickness across")
		H.eq(jamb.position[3], 4 * 16, "on the face line")
	end
	local lo, hi = openingBox(layout, "S", 5, 4)
	for _, part in ipairs(parts) do
		H.ok(not overlaps(part, lo, hi), "a " .. part.kind .. " fills the opening")
	end
end)

H.test("a door breaks a wall run: the run resumes on both sides", function()
	local layout = flat(8, function()
		return 12
	end)
	for j = 1, 5 do
		layout.sealedE[ChunkLayout.index(8, 3, j)] = true
	end
	layout.doorE[ChunkLayout.index(8, 3, 3)] = true
	local parts = render(layout)
	local runs = ofKind(parts, "wall")
	H.eq(#runs, 2, "a two-cell run on each side")
	for _, run in ipairs(runs) do
		H.eq(run.size[3], 32, "two cells long")
	end
	H.eq(#ofKind(parts, "doorJamb"), 2)
end)

H.test(
	"the doorway module is chosen by the wall's height, with its jambs as the fallback",
	function()
		for _, height in ipairs({ 12, 14, 16 }) do
			local layout = flat(8, function()
				return height
			end)
			local index = ChunkLayout.index(8, 3, 2)
			layout.sealedE[index] = true
			layout.doorE[index] = true
			local parts = render(layout, doorProvider)
			local doorways = ofKind(parts, "doorway")
			H.eq(#doorways, 1, height .. ": one module order")
			H.eq(#ofKind(parts, "doorJamb"), 0, "the module is not also built from boxes")
			local door = doorways[1]
			H.eq(door.module.id, doorModule(height).id, height .. ": variant by height")
			H.eq(door.module.yaw, 90, "an E face runs along Z")
			H.eq(door.module.position[1], 3 * 16)
			H.eq(door.module.position[2], 0, "floor centre pivot")
			H.eq(door.module.position[3], 1 * 16 + 8)
			-- Not loaded: Build builds `fallback` instead of the spec's own box.
			H.eq(#door.fallback, 3, "two jambs and a header")
			local lo, hi = openingBox(layout, "E", 3, 2)
			for _, piece in ipairs(door.fallback) do
				H.ok(
					not overlaps(piece, lo, hi),
					"a fallback " .. piece.kind .. " fills the opening"
				)
			end
		end
		-- And a turned S face.
		local layout = flat(8, function()
			return 16
		end)
		local index = ChunkLayout.index(8, 5, 4)
		layout.sealedS[index] = true
		layout.doorS[index] = true
		local door = ofKind(render(layout, doorProvider), "doorway")[1]
		H.eq(door.module.id, "l0_wall_doorway_c")
		H.eq(door.module.yaw, 0)
	end
)

H.test("no module of the wall's height falls back to primitives", function()
	local layout = flat(8, function()
		return 13
	end)
	local index = ChunkLayout.index(8, 3, 2)
	layout.sealedE[index] = true
	layout.doorE[index] = true
	local parts = render(layout, doorProvider)
	H.eq(#ofKind(parts, "doorway"), 0, "no 13-stud doorway module")
	H.eq(#ofKind(parts, "doorJamb"), 2)
	H.eq(#ofKind(parts, "doorHeader"), 1)
end)

H.test(
	"uneven ceilings: the wall is the taller side, the opening never exceeds the lower",
	function()
		-- East of column 3 is 16 high, west of it 12.
		local layout = flat(8, function(i)
			return if i <= 3 then 12 else 16
		end)
		local index = ChunkLayout.index(8, 3, 2)
		layout.sealedE[index] = true
		layout.doorE[index] = true
		local parts = render(layout)
		local header = ofKind(parts, "doorHeader")[1]
		H.eq(header.size[2], 16 - OPEN_H, "header runs up to the higher ceiling")
		for _, jamb in ipairs(ofKind(parts, "doorJamb")) do
			H.eq(jamb.size[2], 16, "jambs span the whole wall")
		end
		-- The module of the WALL's height (16) is the right frame for it.
		local door = ofKind(render(layout, doorProvider), "doorway")[1]
		H.eq(door.module.id, "l0_wall_doorway_c")

		-- A low side under the opening clamps it: 8 high -> an 8 stud opening, which
		-- the 9 stud modules do not fit, so primitives.
		local low = flat(8, function(i)
			return if i <= 3 then 8 else 12
		end)
		low.sealedE[index] = true
		low.doorE[index] = true
		local lowParts = render(low, doorProvider)
		H.eq(#ofKind(lowParts, "doorway"), 0, "a 9 stud module does not fit an 8 stud room")
		local lowHeader = ofKind(lowParts, "doorHeader")[1]
		H.eq(
			lowHeader.position[2] - lowHeader.size[2] / 2,
			8,
			"opening clamped to the lower ceiling"
		)
	end
)

H.test("a plain wall keeps its run; a share of 0 renders no doorway at all", function()
	local layout = flat(8, function()
		return 12
	end)
	layout.sealedE[ChunkLayout.index(8, 3, 2)] = true
	local parts = render(layout, doorProvider)
	H.eq(#ofKind(parts, "wall"), 1)
	H.eq(#ofKind(parts, "doorway") + #ofKind(parts, "doorJamb") + #ofKind(parts, "doorHeader"), 0)

	for _, seed in ipairs({ 42, 1337 }) do
		local make = world(seed, 0, "wrap")
		for cz = 0, 2 do
			for cx = 0, 2 do
				for _, part in ipairs(render(OpenAdditive.layout(make, cx, cz), doorProvider)) do
					H.ok(
						part.kind ~= "doorway"
							and part.kind ~= "doorJamb"
							and part.kind ~= "doorHeader",
						"door piece without doors"
					)
				end
			end
		end
	end
end)

-- The rendered world matches the flags 1:1, with and without modules.
local function checkRendered(seed: number, moduleFor: any?): (number, number, number)
	local make = world(seed, SHARE, "wrap")
	local n, cell = make.n, make.cell
	local doors, walled, archs = 0, 0, 0
	for cz = 0, 2 do
		for cx = 0, 2 do
			local layout = OpenAdditive.layout(make, cx, cz)
			local parts = render(layout, moduleFor)
			local where = "seed " .. seed .. " chunk " .. cx .. "," .. cz
			local originX, originZ = cx * n * cell, cz * n * cell
			local solids = {}
			local doorPieces = 0
			for _, part in ipairs(parts) do
				if part.kind == "arch" then
					-- A module's own box is the lintel: its pieces are the fallback.
					for _, piece in ipairs(part.fallback) do
						table.insert(solids, piece)
					end
				elseif part.kind == "doorway" then
					doorPieces += 1
					-- A module's own box is the whole face: its pieces are the fallback.
					for _, piece in ipairs(part.fallback) do
						table.insert(solids, piece)
					end
				elseif part.canCollide and not part.wedge then
					table.insert(solids, part)
					if part.kind == "doorJamb" then
						doorPieces += 0.5
					end
				end
			end
			local doorsHere = 0
			for j = 1, n do
				for i = 1, n do
					local index = ChunkLayout.index(n, i, j)
					for _, face in ipairs({ "E", "S" }) do
						local isDoor = if face == "E"
							then layout.doorE[index]
							else layout.doorS[index]
						local sealed = if face == "E"
							then layout.sealedE[index]
							else layout.sealedS[index]
						if isDoor then
							doorsHere += 1
							local lo, hi = openingBox(layout, face, i, j)
							for _, part in ipairs(solids) do
								H.ok(
									not overlaps(part, lo, hi),
									where .. ": solid in a door opening"
								)
							end
						elseif if face == "E" then layout.archE[index] else layout.archS[index] then
							-- An arch is always walkable (task 0102): nothing solid at the
							-- face centre, at knee height or above a character's head.
							local centre = if face == "E"
								then { originX + i * cell, originZ + (j - 0.5) * cell }
								else { originX + (i - 0.5) * cell, originZ + j * cell }
							for _, lift in ipairs({ 0.5, 8.5 }) do
								local point = { centre[1], layout.floorY[index] + lift, centre[2] }
								for _, part in ipairs(solids) do
									H.ok(
										not contains(part, point),
										where .. ": solid in an arch opening"
									)
								end
							end
							archs += 1
						elseif sealed then
							local reserved = layout.templateCell[index]
								or (face == "E" and i < n and layout.templateCell[ChunkLayout.index(
									n,
									i + 1,
									j
								)])
								or (
									face == "S"
									and j < n
									and layout.templateCell[ChunkLayout.index(n, i, j + 1)]
								)
							if not reserved then
								local point = if face == "E"
									then {
										originX + i * cell,
										layout.floorY[index] + 0.5,
										originZ + (j - 0.5) * cell,
									}
									else {
										originX + (i - 0.5) * cell,
										layout.floorY[index] + 0.5,
										originZ + j * cell,
									}
								local covered = false
								for _, part in ipairs(solids) do
									if contains(part, point) then
										covered = true
										break
									end
								end
								H.ok(
									covered,
									where
										.. ": sealed face "
										.. face
										.. i
										.. ","
										.. j
										.. " has no wall"
								)
								walled += 1
							end
						end
					end
				end
			end
			doors += doorsHere
			H.eq(
				doorPieces,
				doorsHere * (if moduleFor ~= nil then 1 else 1),
				where .. ": door pieces"
			)
		end
	end
	return doors, walled, archs
end

H.test("rendered openings match the door flags 1:1 (primitives)", function()
	for _, seed in ipairs({ 42, 1337 }) do
		local doors, walled, archs = checkRendered(seed, nil)
		print(
			string.format(
				"  [doorway] seed %d: %d openings, %d sealed faces walled, %d arch openings",
				seed,
				doors,
				walled,
				archs
			)
		)
		H.ok(doors > 0 and walled > 0, "the sweep saw doors and walls")
	end
end)

H.test("rendered openings match the door flags 1:1 (modules where one fits)", function()
	for _, seed in ipairs({ 42, 1337 }) do
		local doors = checkRendered(seed, doorProvider)
		H.ok(doors > 0)
	end
end)

-- A wrapped world has no seam: row 0 follows row period - 1 on every wall line, so
-- the "no door beside this one" clause of a door on row 0 reads row period - 1
-- (not -1, which no cell has), like every other pair (task 0093).
H.test("wrap seam: a door on row or column 0 reads the last one as its neighbour", function()
	local onSeam, total = 0, 0
	for seed = 1, 200 do
		local make = world(seed, SHARE, "wrap")
		local n, period = make.n, make.period
		for cz = 0, 2 do
			for cx = 0, 2 do
				local layout = OpenAdditive.layout(make, cx, cz)
				for j = 1, n do
					for i = 1, n do
						local index = ChunkLayout.index(n, i, j)
						local gx, gz = cx * n + i - 1, cz * n + j - 1
						if layout.doorE[index] then
							total += 1
							local before = (gz - 1) % period
							H.ok(
								not (Common.hash01(seed, "door:x", gx + 1, before) < SHARE),
								"seed " .. seed .. ": east door beside a door at row " .. before
							)
							if gz == 0 then
								onSeam += 1
							end
						end
						if layout.doorS[index] then
							total += 1
							local before = (gx - 1) % period
							H.ok(
								not (Common.hash01(seed, "door:z", gz + 1, before) < SHARE),
								"seed " .. seed .. ": south door beside a door at column " .. before
							)
							if gx == 0 then
								onSeam += 1
							end
						end
					end
				end
			end
		end
	end
	H.ok(total > 0 and onSeam > 0, "the sweep reached the seam (" .. onSeam .. " doors on it)")
end)

H.test("a door mouth is kept clear of pillars", function()
	local cleared = 0
	for seed = 1, 40 do
		local without = world(seed, 0, "wrap")
		local with = world(seed, SHARE, "wrap")
		for cz = 0, 2 do
			for cx = 0, 2 do
				local a = OpenAdditive.layout(without, cx, cz)
				local b = OpenAdditive.layout(with, cx, cz)
				for index in pairs(mouthsOf(b)) do
					H.ok(not b.column[index], "seed " .. seed .. ": pillar in a door mouth")
					if a.column[index] then
						cleared += 1
					end
				end
			end
		end
	end
	H.ok(cleared > 0, "some pillar stood where a door now is (" .. cleared .. ")")
end)
