--!strict

-- Kit slots, style invariants and variants (ADR 0039 D101, D102, task 0057).

local H = require("../harness")
local Level = require("../../src/shared/procgen/level/Level")
local Surfaces = require("../../src/shared/procgen/level/systems/surfaces")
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

local function has(list: { string }, needle: string): boolean
	return string.find(table.concat(list, "; "), needle, 1, true) ~= nil
end

local function level(): any
	return {
		style = {
			surfaces = { default = { floor = "floor.carpet", wall = "wall.straight" } },
			kit = {
				["wall.straight"] = "l0.wall",
				["floor.carpet"] = "l0.carpet",
				["floor.carpet_stained"] = "l0.ceiling",
			},
			invariants = { "wall.straight" },
			variants = {
				{ slot = "floor.carpet_stained", replaces = "floor.carpet", weight = 0.25 },
			},
		},
	}
end

H.test("Level 0 ships a valid kit", function()
	H.eq(#Surfaces.validateKit(Level0), 0, table.concat(Surfaces.validateKit(Level0), "; "))
	local resolved = Level.resolve(clone(Level0))
	H.eq(#resolved.problems, 0, table.concat(resolved.problems, "; "))
end)

H.test("an unfilled slot is an error naming the slot", function()
	local broken = level()
	broken.style.kit["wall.doorway"] = "no.such.material"
	H.ok(has(Surfaces.validateKit(broken), "style.kit.wall.doorway: unfilled slot"))

	broken = level()
	broken.style.invariants = { "light.on" }
	H.ok(has(Surfaces.validateKit(broken), "unfilled slot 'light.on'"))

	broken = level()
	broken.style.variants[1].slot = "floor.missing"
	H.ok(has(Surfaces.validateKit(broken), "unfilled slot 'floor.missing'"))

	broken = level()
	broken.style.surfaces.default.ceiling = "ceiling.plain"
	H.ok(has(Surfaces.validate(broken.style.surfaces, broken), "ceiling.plain"))
end)

H.test("variant weights must lie in 0..1", function()
	local broken = level()
	broken.style.variants[1].weight = 1.5
	H.ok(has(Surfaces.validateKit(broken), "weight"))
end)

H.test("a zone override of an invariant slot is an error", function()
	local broken = level()
	broken.style.surfaces.pool = { wall = "floor.carpet" }
	H.ok(
		has(
			Surfaces.validate(broken.style.surfaces, broken),
			"overrides invariant slot 'wall.straight'"
		)
	)

	local fine = level()
	fine.style.surfaces.pool = { floor = "l0.ceiling" }
	H.eq(#Surfaces.validate(fine.style.surfaces, fine), 0)
end)

H.test("variant shares track their weight and are deterministic", function()
	local config = level()
	local total, hits = 0, 0
	for seed = 1, 10 do
		for key = 1, 400 do
			total += 1
			if Surfaces.pickSlot(config, "floor.carpet", seed, key) == "floor.carpet_stained" then
				hits += 1
			end
		end
	end
	local share = hits / total
	H.ok(math.abs(share - 0.25) <= 0.05, `share {share} not within 0.05 of 0.25`)

	for key = 1, 50 do
		H.eq(
			Surfaces.pickSlot(config, "floor.carpet", 7, key),
			Surfaces.pickSlot(config, "floor.carpet", 7, key)
		)
	end
	-- A slot nothing replaces never changes.
	H.eq(Surfaces.pickSlot(config, "wall.straight", 3, 1), "wall.straight")
	H.eq(Surfaces.resolveSlot(config, "wall.straight", 3, 1).material, "Concrete")
end)

-- Declared variants (ADR 0039 D101 amendment, task 0094) ---------------------

local function variantLevel(): any
	local config = level()
	config.style.kit["wall.pale"] = "l0.ceiling"
	config.style.variantOf = { ["wall.pale"] = "wall.straight" }
	return config
end

H.test("a zone may re-point an invariant slot to its declared variant", function()
	local config = variantLevel()
	config.style.surfaces.arches = { wall = "wall.pale" }
	H.eq(
		#Surfaces.validate(config.style.surfaces, config),
		0,
		table.concat(Surfaces.validate(config.style.surfaces, config), "; ")
	)
	H.eq(#Surfaces.validateKit(config), 0)
end)

H.test("a variant declared for another slot does not unlock this one", function()
	local config = variantLevel()
	config.style.kit["floor.carpet_deep_wet"] = "l0.ceiling"
	config.style.variantOf["floor.carpet_deep_wet"] = "floor.carpet"
	config.style.invariants = { "wall.straight", "floor.carpet" }
	config.style.surfaces.default.floor = "floor.carpet"
	config.style.surfaces.arches = { wall = "floor.carpet_deep_wet" }
	H.ok(
		has(
			Surfaces.validate(config.style.surfaces, config),
			"overrides invariant slot 'wall.straight'"
		)
	)
end)

H.test("an undeclared override of an invariant slot is rejected", function()
	local config = variantLevel()
	config.style.variantOf = nil
	config.style.surfaces.arches = { wall = "wall.pale" }
	H.ok(
		has(
			Surfaces.validate(config.style.surfaces, config),
			"style.surfaces.arches.wall: overrides invariant slot 'wall.straight'"
		)
	)
end)

H.test("style.variantOf entries must name filled slots and not themselves", function()
	local config = variantLevel()
	config.style.variantOf = { ["wall.ghost"] = "wall.straight" }
	H.ok(has(Surfaces.validateKit(config), "style.variantOf.wall.ghost: unfilled slot"))

	config = variantLevel()
	config.style.variantOf = { ["wall.pale"] = "wall.nothing" }
	H.ok(has(Surfaces.validateKit(config), "unfilled base slot 'wall.nothing'"))

	config = variantLevel()
	config.style.variantOf = { ["wall.pale"] = "wall.pale" }
	H.ok(has(Surfaces.validateKit(config), "cannot vary itself"))
end)

H.test("Level 0 keeps its invariants and styles arches by declared variants", function()
	local invariants = table.concat(Level0.style.invariants, ",")
	H.eq(invariants, "wall.straight,floor.carpet,ceiling.plain")
	H.eq(Level0.style.variantOf["wall.pale"], "wall.straight")
	H.eq(Level0.style.variantOf["floor.carpet_deep_wet"], "floor.carpet")
	H.eq(#Surfaces.validate(Level0.style.surfaces, Level0), 0)

	local broken = clone(Level0)
	broken.style.variantOf = {}
	H.ok(has(Surfaces.validate(broken.style.surfaces, broken), "overrides invariant slot"))
end)
