--!strict

-- Logically infinite world (ADR 0038, task 0053): content is a pure function of
-- unbounded logical chunk coordinates, negatives included. Nothing repeats at
-- the old torus period, seams agree at huge coordinates, and every super-chunk
-- owns exactly one anchor chunk (the guaranteed-exit slot, no geometry yet).

local H = require("../harness")
local Hash = require("../../src/shared/procgen/Hash")
local World = require("../../src/shared/procgen/World")
local OpenAdditive = require("../../src/shared/procgen/strategies/OpenAdditive")
local Level0 = require("../../src/config/levels/Level_0")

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

-- Level 0 as shipped (infinite), terrain bands forced on like seams.spec so
-- borders and ramps are exercised.
local function infiniteWorld(seed: number): any
	local config = clone(Level0)
	config.strategy.params.terrain = {
		rise = 4,
		plateauShare = 0.15,
		sunkenShare = 0.15,
		rampChance = 1,
		minHeadroom = 9,
	}
	return OpenAdditive.world(config, seed)
end

-- A stable digest of everything a layout decides.
local function digest(make: any, cx: number, cz: number): string
	local layout = OpenAdditive.layout(make, cx, cz)
	local lines = {}
	for index = 1, layout.n * layout.n do
		table.insert(
			lines,
			table.concat({
				if layout.solid[index] then "S" else "o",
				tostring(layout.floorY[index]),
				if layout.sealedE[index] then "E" else "-",
				if layout.sealedS[index] then "s" else "-",
				if layout.ramp[index] ~= nil then "r" else "-",
				if layout.column[index] then "c" else "-",
			}, "")
		)
	end
	return Hash.of(table.concat(lines, "|"))
end

H.test("Level 0 ships as an infinite world", function()
	H.eq(Level0.world.boundaryMode, "infinite")
	H.eq(Level0.world.wrapMarginChunks, nil, "no wrap margin on an infinite level")
	local make = infiniteWorld(42)
	H.eq(make.boundary, "infinite")
	H.eq(World.isInfinite(Level0), true)
end)

H.test("chunks do not repeat at the old torus period (a)", function()
	local make = infiniteWorld(42)
	local period = make.chunks
	H.eq(period, 400, "the old vast period")
	local differing = 0
	for k = 0, 11 do
		if digest(make, k, 0) ~= digest(make, k + period, 0) then
			differing += 1
		end
		if digest(make, k, 0) ~= digest(make, k - period, 0) then
			differing += 1
		end
	end
	-- A repeat would make every pair equal; chance collisions are rare.
	H.ok(differing >= 22, "chunks k and k +/- period differ (" .. differing .. " of 24)")
end)

H.test("a wrap world still repeats at its period", function()
	local config = clone(Level0)
	config.world.worldSizeChunks = 3
	config.world.boundaryMode = "wrap"
	local make = OpenAdditive.world(config, 42)
	for k = 0, 2 do
		H.eq(digest(make, k, 0), digest(make, k + 3, 0), "wrap repeats at chunk " .. k)
	end
end)

H.test("seams agree between neighbours at large negative and positive coordinates (b)", function()
	local starts = { -2147483648, -1048577, -2, -1, 0, 1048576, 2147483646 }
	local pairsChecked = 0
	for _, seed in ipairs({ 7, 42 }) do
		local make = infiniteWorld(seed)
		local n = make.n
		for _, cx0 in ipairs(starts) do
			for _, cz0 in ipairs({ -2147483648, -1, 0, 2147483646 }) do
				for dx = 0, 1 do
					for dz = 0, 1 do
						local cx, cz = cx0 + dx, cz0 + dz
						local here = OpenAdditive.layout(make, cx, cz)
						local east = OpenAdditive.layout(make, cx + 1, cz)
						local south = OpenAdditive.layout(make, cx, cz + 1)
						local where = "seed " .. seed .. " chunk " .. cx .. "," .. cz
						for k = 1, n do
							H.eq(
								here.floorY[n + (k - 1) * n],
								east.floorY[1 + (k - 1) * n],
								where .. " E border row " .. k
							)
							H.eq(here.floorY[n + (k - 1) * n], 0, where .. " E border flat")
							H.eq(
								here.floorY[k + (n - 1) * n],
								south.floorY[k],
								where .. " S border col " .. k
							)
							H.eq(here.floorY[k + (n - 1) * n], 0, where .. " S border flat")
							pairsChecked += 2
						end
					end
				end
			end
		end
	end
	H.ok(pairsChecked > 0, "checked border pairs")
	print(
		string.format("  [infinite] %d border cell pairs agree at |coord| up to 2^31", pairsChecked)
	)
end)

H.test("every super-chunk in a 20 x 20 sweep has exactly one anchor (c)", function()
	local n = World.DEFAULT_SUPER_CHUNK
	H.eq(World.superChunkSize(Level0), n)
	local offsets: { [string]: boolean } = {}
	for _, seed in ipairs({ 1, 42, 1337 }) do
		for sx = -10, 9 do
			for sz = -10, 9 do
				local ax, az = World.superChunkAnchor(seed, sx, sz, n)
				H.eq(World.superChunkOf(ax, n), sx, "anchor x lies in its super-chunk")
				H.eq(World.superChunkOf(az, n), sz, "anchor z lies in its super-chunk")
				-- Stable across runs.
				local bx, bz = World.superChunkAnchor(seed, sx, sz, n)
				H.eq(bx, ax)
				H.eq(bz, az)
				-- Exactly one chunk of the block is the anchor.
				local count = 0
				for cx = sx * n, sx * n + n - 1 do
					for cz = sz * n, sz * n + n - 1 do
						if World.isAnchor(seed, cx, cz, n) then
							count += 1
							H.eq(cx, ax)
							H.eq(cz, az)
						end
					end
				end
				H.eq(count, 1, "seed " .. seed .. " super-chunk " .. sx .. "," .. sz)
				offsets[(ax - sx * n) .. ":" .. (az - sz * n)] = true
			end
		end
	end
	local distinct = 0
	for _ in pairs(offsets) do
		distinct += 1
	end
	H.ok(distinct > 16, "anchors vary inside their super-chunk (" .. distinct .. " offsets)")
end)

H.test("anchors depend on the seed and stay exact at huge coordinates", function()
	local n = 8
	local ax, az = World.superChunkAnchor(42, 2 ^ 28, -(2 ^ 28), n)
	local bx, bz = World.superChunkAnchor(42, 2 ^ 28, -(2 ^ 28), n)
	H.eq(ax, bx)
	H.eq(az, bz)
	H.eq(World.superChunkOf(ax, n), 2 ^ 28)
	H.eq(World.superChunkOf(az, n), -(2 ^ 28))
	local moved = 0
	for sx = -10, 9 do
		local a1 = World.superChunkAnchor(1, sx, 0, n)
		local a2 = World.superChunkAnchor(2, sx, 0, n)
		if a1 ~= a2 then
			moved += 1
		end
	end
	H.ok(moved > 0, "a different seed moves anchors")
end)

H.test("same seed and coordinates give an identical chunk digest (d)", function()
	local coords = { { -1, -1 }, { 0, 0 }, { 2 ^ 20, -(2 ^ 20) }, { 2147483646, 2147483646 } }
	for _, seed in ipairs({ 42, 1337 }) do
		local first = infiniteWorld(seed)
		local second = infiniteWorld(seed)
		for _, at in ipairs(coords) do
			H.eq(digest(first, at[1], at[2]), digest(second, at[1], at[2]), "seed " .. seed)
		end
	end
	local a, b = infiniteWorld(42), infiniteWorld(1337)
	H.neq(digest(a, -1, -1), digest(b, -1, -1), "a different seed differs")
	H.neq(digest(a, -1, -1), digest(a, 1, 1), "different coordinates differ")
end)

H.test("pinned infinite Level 0 chunk digests (seed 42)", function()
	local make = infiniteWorld(42)
	H.eq(digest(make, 0, 0), "14fcc35d0e4cf537", "chunk 0,0")
	H.eq(digest(make, -1, -1), "af1cf44bd1c0c16d", "chunk -1,-1")
	H.eq(digest(make, 1048576, -1048576), "92351cd1d371f0fb", "chunk 2^20,-2^20")
end)
