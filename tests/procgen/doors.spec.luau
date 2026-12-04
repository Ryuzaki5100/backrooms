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

-- Everything a layout decides except the door flags.
local function body(layout: any): string
	local parts = {}
	for index = 1, layout.n * layout.n do
		parts[#parts + 1] = table.concat({
			if layout.solid[index] then "S" else "o",
			tostring(layout.height[index]),
			tostring(layout.floorY[index]),
			if layout.sealedE[index] then "E" else "-",
			if layout.sealedS[index] then "s" else "-",
			if layout.ramp[index] ~= nil then "r" else "-",
			if layout.column[index] then "c" else "-",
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

H.test("doors are additive: share 0.15 changes the flags and nothing else", function()
	for _, seed in ipairs({ 42, 1337 }) do
		local without = world(seed, 0)
		local with = world(seed, SHARE)
		for cz = 0, 1 do
			for cx = 0, 1 do
				local a = OpenAdditive.layout(without, cx, cz)
				local b = OpenAdditive.layout(with, cx, cz)
				H.eq(body(a), body(b), "seed " .. seed .. " chunk " .. cx .. "," .. cz)
				H.eq(#a.details, #b.details, "details unchanged")
			end
		end
	end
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
	H.eq(metrics.wallFaces + metrics.doorFaces, sealed, "doors are not wall faces")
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
