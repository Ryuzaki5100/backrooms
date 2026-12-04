--!strict

-- Arch rooms (task 0094): the `arches` zone of Level 0. Lore: 60-lore/levels/level-0.md
-- (Arches row, deep-wet carpet, "arch rooms ~6%, small, often at dead ends", exempt
-- from Peripheral Shift). An arch face is a sealed wall the renderer builds see-through
-- (a half wall plus posts); it is NOT walkable, so the walk graph and metrics read it
-- as the wall it is.

local H = require("../harness")
local OpenAdditive = require("../../src/shared/procgen/strategies/OpenAdditive")
local ChunkLayout = require("../../src/shared/procgen/grid/ChunkLayout")
local ChunkRenderer = require("../../src/shared/procgen/grid/ChunkRenderer")
local WalkGraph = require("../../src/shared/procgen/grid/WalkGraph")
local Metrics = require("../../src/shared/procgen/Metrics")
local Zones = require("../../src/shared/procgen/level/Zones")
local Common = require("../../src/shared/procgen/features/Common")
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

-- Level 0 as shipped, on the 3x3 wrapping world the pins use.
local function wrapConfig(): any
	local config = clone(Level0)
	config.world.worldSizeChunks = 3
	config.world.boundaryMode = "wrap"
	return config
end

local function archShareOf(config: any): number
	return Zones.archShare(config, "arches")
end

local function countFlags(layout: any): number
	local count = 0
	for index = 1, layout.n * layout.n do
		count += (if layout.archE[index] then 1 else 0) + (if layout.archS[index] then 1 else 0)
	end
	return count
end

-- Every chunk of the 3x3 wrap world with at least one arch, for a seed.
local function layoutsOf(config: any, seed: number): { any }
	local make = OpenAdditive.world(config, seed)
	local out = {}
	for cz = 0, 2 do
		for cx = 0, 2 do
			table.insert(out, OpenAdditive.layout(make, cx, cz))
		end
	end
	return out
end

local function describeAll(config: any, seed: number, options: any?): { any }
	local make = OpenAdditive.world(config, seed)
	local parts = {}
	for cz = 0, 2 do
		for cx = 0, 2 do
			local layout = OpenAdditive.layout(make, cx, cz)
			for _, part in
				ipairs(ChunkRenderer.describe(layout, options or { style = { budget = 9000 } }))
			do
				table.insert(parts, part)
			end
		end
	end
	return parts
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

H.test(
	"the shipped Level 0 carries an arches zone, anchored, flagged for Peripheral Shift",
	function()
		local overrides = Zones.overrides(Level0, "arches")
		H.ok(overrides ~= nil, "arches has overrides")
		H.eq((overrides :: any).anchor, true, "anchor flag is readable via Zones.overrides")
		H.ok(Zones.anchor(Level0, "arches"), "Zones.anchor")
		H.ok(not Zones.anchor(Level0, "lobby"), "the lobby is not an anchor")
		H.ok(archShareOf(Level0) > 0, "arches carry a face share")
		H.eq(Zones.archShare(Level0, "lobby"), 0, "the lobby has no arches")
		H.eq(#Zones.validate(Level0), 0, "the zones validate")
		local entry
		for _, zone in ipairs(Level0.zones.types) do
			if zone.id == "arches" then
				entry = zone
			end
		end
		H.eq(entry.source, "60-lore/levels/level-0.md")
	end
)

H.test("arch zones cover about 6% of the area, measured over many seeds", function()
	local seeds, side = 40, 40
	local arches, total = 0, 0
	for seed = 1, seeds do
		local make = OpenAdditive.world(Level0, seed)
		for zz = 0, side - 1 do
			for zx = 0, side - 1 do
				-- one sample per zone cell (a zone cell is scaleBlocks x block cells)
				local gx = zx * make.block * Level0.zones.scaleBlocks
				local gz = zz * make.block * Level0.zones.scaleBlocks
				if Zones.at(make, gx, gz) == "arches" then
					arches += 1
				end
				total += 1
			end
		end
	end
	local share = arches / total
	print(
		string.format(
			"  [arches] area share %.4f over %d zone cells (%d seeds)",
			share,
			total,
			seeds
		)
	)
	H.ok(share >= 0.04 and share <= 0.08, `arch share {share} outside 6% +/- 2%`)
end)

H.test("a level with no arch zone, or arch share 0, is byte-identical to before", function()
	local pins = { [42] = { "c53902adf1cd9d87", 877 }, [1337] = { "e2ab74785d7724c2", 795 } }
	local function fingerprint(config: any, seed: number): (string, number)
		local lines = {}
		for _, part in ipairs(describeAll(config, seed)) do
			lines[#lines + 1] = table.concat({
				part.kind,
				part.owner,
				tostring(part.size[1]),
				tostring(part.size[2]),
				tostring(part.size[3]),
				tostring(part.position[1]),
				tostring(part.position[2]),
				tostring(part.position[3]),
				tostring(part.yaw),
				tostring(part.wedge or false),
			}, "|")
		end
		table.sort(lines)
		return require("../../src/shared/procgen/Hash").of(table.concat(lines, "\n")), #lines
	end

	local lobbyOnly = wrapConfig()
	lobbyOnly.zones.types = { lobbyOnly.zones.types[1] }
	local zero = wrapConfig()
	zero.zones.types[2].overrides.arch.share = 0
	for seed, pin in pairs(pins) do
		for label, config in pairs({ lobbyOnly = lobbyOnly, zero = zero }) do
			local fp, count = fingerprint(config, seed)
			H.eq(fp, pin[1], `{label} seed {seed} fingerprint`)
			H.eq(count, pin[2], `{label} seed {seed} part count`)
		end
	end
	for _, layout in ipairs(layoutsOf(lobbyOnly, 42)) do
		H.eq(countFlags(layout), 0, "no arch flags without an arch zone")
	end
end)

H.test("arch faces are interior, seam-pure, and never doors or hanging walls", function()
	local config = wrapConfig()
	local share = archShareOf(config)
	local checked, withArches = 0, 0
	for seed = 1, 24 do
		local forward = layoutsOf(config, seed)
		-- A fresh world in the opposite order must agree flag for flag: the flags are
		-- a function of the seed and the wall line, not of what was built before.
		local make = OpenAdditive.world(config, seed)
		for rev = 9, 1, -1 do
			local cx, cz = (rev - 1) % 3, math.floor((rev - 1) / 3)
			local again = OpenAdditive.layout(make, cx, cz)
			local layout = forward[rev]
			for index = 1, layout.n * layout.n do
				H.eq(again.archE[index], layout.archE[index], "archE is order-independent")
				H.eq(again.archS[index], layout.archS[index], "archS is order-independent")
			end
		end
		for _, layout in ipairs(forward) do
			local n = layout.n
			if countFlags(layout) > 0 then
				withArches += 1
			end
			for j = 1, n do
				for i = 1, n do
					local index = ChunkLayout.index(n, i, j)
					local gx = Common.canonical(make, layout.cx * n + i - 1)
					local gz = Common.canonical(make, layout.cz * n + j - 1)
					if layout.archE[index] then
						checked += 1
						H.ok(i < n, "no arch on the east border")
						H.ok(layout.sealedE[index], "an arch face is sealed")
						H.ok(not layout.doorE[index], "an arch face is not a door")
						H.ok(not layout.hangE[index], "an arch face is not a hanging wall")
						H.ok(
							Common.hash01(make.seed, "arch:x", gx + 1, gz) < share,
							"the flag is the pure hash"
						)
						H.ok(Zones.at(make, gx, gz) == "arches", "only in an arch zone")
						H.ok(
							not layout.column[index] and not layout.column[index + 1],
							"mouth kept clear of pillars"
						)
					end
					if layout.archS[index] then
						checked += 1
						H.ok(j < n, "no arch on the south border")
						H.ok(layout.sealedS[index], "an arch face is sealed")
						H.ok(not layout.doorS[index], "an arch face is not a door")
						H.ok(not layout.hangS[index], "an arch face is not a hanging wall")
						H.ok(
							Common.hash01(make.seed, "arch:z", gz + 1, gx) < share,
							"the flag is the pure hash"
						)
						H.ok(Zones.at(make, gx, gz) == "arches", "only in an arch zone")
						H.ok(
							not layout.column[index] and not layout.column[index + n],
							"mouth kept clear of pillars"
						)
					end
				end
			end
		end
	end
	print(
		string.format(
			"  [arches] %d arch faces checked, %d chunks with arches (24 seeds)",
			checked,
			withArches
		)
	)
	H.ok(checked > 0, "arch faces exist")
end)

H.test("arch faces stay sealed in the walk graph, closure and metrics", function()
	local config = wrapConfig()
	local checked = 0
	for seed = 1, 24 do
		local make = OpenAdditive.world(config, seed)
		local layouts = {}
		for cz = 0, 2 do
			for cx = 0, 2 do
				local layout = OpenAdditive.layout(make, cx, cz)
				layouts[cx .. ":" .. cz] = layout
				local n = layout.n
				local graph = WalkGraph.build(layout, { stepMax = 1 })
				for index = 1, n * n do
					for _, face in ipairs({ { "E", 1, layout.archE }, { "S", n, layout.archS } }) do
						if face[3][index] then
							checked += 1
							H.ok(
								ChunkLayout.isWall(
									layout,
									face[1],
									index % n == 0 and n or index % n,
									math.ceil(index / n)
								),
								"an arch is a wall"
							)
							H.eq(table.find(graph.adj[index], index + face[2]), nil, "not walkable")
						end
					end
				end
			end
		end
		-- Metrics read the same walls with the flags stripped: arches change nothing
		-- about connectivity, regions or the wall count.
		local with = Metrics.compute(make, layouts, { sightlineStride = 12 })
		for _, layout in pairs(layouts) do
			for index = 1, layout.n * layout.n do
				layout.archE[index], layout.archS[index] = false, false
			end
		end
		local without = Metrics.compute(make, layouts, { sightlineStride = 12 })
		H.eq(with.regions, without.regions, "regions unchanged")
		H.eq(with.wallFaces, without.wallFaces, "arch faces count as walls")
		H.eq(with.doorFaces, without.doorFaces, "no door taken")
	end
	H.ok(checked > 0, "arch faces were checked")
end)

-- A layout with exactly one arch face, for rendering.
local function oneArch(axis: string): any
	local layout = ChunkLayout.new(0, 0, 4, 16)
	for index = 1, 16 do
		layout.height[index] = 12
	end
	local at = ChunkLayout.index(4, 2, 2)
	if axis == "E" then
		layout.sealedE[at] = true
		layout.archE[at] = true
	else
		layout.sealedS[at] = true
		layout.archS[at] = true
	end
	return layout
end

H.test("without the module an arch renders a half wall plus two posts", function()
	for _, axis in ipairs({ "E", "S" }) do
		local parts = ChunkRenderer.describe(oneArch(axis), { style = { budget = 100 } })
		H.eq(#ofKind(parts, "arch"), 0, "no module order")
		local walls = ofKind(parts, "archWall")
		local posts = ofKind(parts, "archPost")
		H.eq(#walls, 1, "one half wall")
		H.eq(#posts, 2, "two posts")
		local size = walls[1].size
		local expected = if axis == "E" then { 1, 4, 16 } else { 16, 4, 1 }
		H.eq(table.concat(size, "x"), table.concat(expected, "x"), "half wall 1x4x16")
		for _, post in ipairs(posts) do
			H.eq(table.concat(post.size, "x"), "1.5x9x1.5", "post size")
		end
		H.eq(#ofKind(parts, "wall"), 0, "the face is not a full wall")
	end
end)

H.test("with the module an arch is one module order carrying its primitive fallback", function()
	local found = { id = "l0_arch_row_a", assetId = "rbxassetid://1", dims = { 16, 9, 1.5 } }
	local asked: { string } = {}
	local parts = ChunkRenderer.describe(oneArch("S"), {
		style = { budget = 100 },
		moduleFor = function(role: string, _zone: string?, _height: number?): any
			table.insert(asked, role)
			if role == "arch" then
				return found
			end
			return nil
		end,
	})
	local orders = ofKind(parts, "arch")
	H.eq(#orders, 1, "one module order")
	H.eq(orders[1].module.id, "l0_arch_row_a")
	H.eq(#orders[1].fallback, 3, "half wall and two posts as the fallback")
	H.eq(#ofKind(parts, "archPost"), 0, "the module is not also built from posts")
	H.ok(table.find(asked, "arch") ~= nil, "the renderer asked for the arch role")
	-- A module of the wrong span falls back to primitives.
	local wrong = ChunkRenderer.describe(oneArch("S"), {
		style = { budget = 100 },
		moduleFor = function(role: string): any
			if role == "arch" then
				return { id = "x", assetId = "rbxassetid://2", dims = { 12, 9, 1.5 } }
			end
			return nil
		end,
	})
	H.eq(#ofKind(wrong, "arch"), 0)
	H.eq(#ofKind(wrong, "archWall"), 1)
end)

H.test("part cost of the arches zone", function()
	local seeds = 12
	local base, on = 0, 0
	local chunks = 0
	local off = wrapConfig()
	off.zones.types = { off.zones.types[1] }
	for seed = 1, seeds do
		base += #describeAll(off, seed)
		on += #describeAll(wrapConfig(), seed)
		chunks += 9
	end
	print(
		string.format(
			"  [arches] parts per chunk: %.1f without arches, %.1f with (%+.1f) over %d chunks",
			base / chunks,
			on / chunks,
			(on - base) / chunks,
			chunks
		)
	)
	H.ok(on >= base, "arches never remove parts net")
end)
