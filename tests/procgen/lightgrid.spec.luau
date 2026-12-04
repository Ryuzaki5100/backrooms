--!strict

-- Ceiling light grid (task 0101): deterministic, pitch-aligned, dim zones,
-- seam-safe across chunks.

local H = require("../harness")
local OpenAdditive = require("../../src/shared/procgen/strategies/OpenAdditive")
local Level0 = require("../../src/config/levels/Level_0")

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

local function gridConfig(): any
	for _, detail in ipairs(Level0.details) do
		if detail.id == "ceiling_light" then
			return detail.lightGrid
		end
	end
	error("level 0 has no lightGrid")
end

local function demo(seed: number): any
	local config = clone(Level0)
	config.world = clone(Level0.world)
	config.world.worldSizeChunks = 3
	config.world.boundaryMode = "wrap"
	return OpenAdditive.world(config, seed)
end

local SEED = 42

H.test("light state is deterministic", function()
	local grid = gridConfig()
	for gx = 0, 40 do
		for gz = 0, 40 do
			H.eq(
				OpenAdditive.lightState(SEED, grid, gx, gz),
				OpenAdditive.lightState(SEED, grid, gx, gz)
			)
		end
	end
end)

H.test("lights sit only on the pitch grid", function()
	local grid = gridConfig()
	local pitch = grid.pitch
	local on, total = 0, 0
	for gx = 0, 99 do
		for gz = 0, 99 do
			local state = OpenAdditive.lightState(SEED, grid, gx, gz)
			if gx % pitch ~= 0 or gz % pitch ~= 0 then
				H.eq(state, nil, "off-pitch cell has no fixture")
			else
				total += 1
				if state == "on" then
					on += 1
				end
			end
		end
	end
	H.ok(on / total > 0.6, "most grid sites are lit: " .. on / total)
end)

H.test("dim zones cover a modest share of the map", function()
	local grid = gridConfig()
	local dim, total = 0, 0
	for gx = 0, 399, 2 do
		for gz = 0, 399, 2 do
			total += 1
			if OpenAdditive.dimNoise(SEED, grid, gx, gz) > grid.dimZone.threshold then
				dim += 1
			end
		end
	end
	local share = dim / total
	H.ok(share > 0.05 and share < 0.4, "dim share " .. share)
end)

H.test("chunk lights are the global grid: seam-safe and aligned", function()
	local make = demo(SEED)
	local grid = gridConfig()
	local n = make.n
	for cz = 0, 2 do
		for cx = 0, 2 do
			local layout = OpenAdditive.layout(make, cx, cz)
			for _, detail in ipairs(layout.details) do
				if detail.id == "ceiling_light" or detail.id == "ceiling_light_off" then
					local gx = cx * n + detail.cellX - 1
					local gz = cz * n + detail.cellZ - 1
					local state = OpenAdditive.lightState(SEED, grid, gx, gz)
					H.eq(
						detail.id,
						if state == "off" then "ceiling_light_off" else "ceiling_light",
						"matches the global decision"
					)
				end
			end
		end
	end
end)
