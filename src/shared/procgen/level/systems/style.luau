--!strict

-- The rest of `style`. Surface roles and materials (`style.surfaces`) belong to
-- the surfaces system, so the two systems own disjoint paths and ownership stays
-- total and unique. Kit slots, invariants and variants (ADR 0039 D101, D102) are
-- validated here; the slot logic lives in the surfaces module.

local Surfaces = if script ~= nil then require(script.Parent.surfaces) else require("./surfaces")

-- Wall thickness (task 0103): a number, or a distribution of weighted bands cut
-- into segments of `segmentCells` cells. Every thickness stays in [MIN, MAX]:
-- walls are centred on their face and reach half their thickness into each
-- neighbouring cell, so the cap keeps a 16-stud cell wide open between two
-- opposing walls.
local THICKNESS_MIN = 0.25
local THICKNESS_MAX = 4

local function validateThickness(value: any): { string }
	local errors: { string } = {}
	local function range(label: string, low: any, high: any)
		if type(low) ~= "number" or type(high) ~= "number" then
			table.insert(errors, `style.wallThickness: {label} needs a numeric min and max`)
		elseif low > high then
			table.insert(errors, `style.wallThickness: {label} min is greater than max`)
		elseif low < THICKNESS_MIN or high > THICKNESS_MAX then
			table.insert(
				errors,
				`style.wallThickness: {label} must lie in {THICKNESS_MIN}..{THICKNESS_MAX} studs`
			)
		end
	end
	if value == nil then
		return errors
	end
	if type(value) == "number" then
		range("value", value, value)
		return errors
	end
	if type(value) ~= "table" then
		table.insert(errors, "style.wallThickness: must be a number or a distribution")
		return errors
	end
	if value.bands == nil then
		range("range", value.min, value.max)
	else
		if #value.bands == 0 then
			table.insert(errors, "style.wallThickness: bands must not be empty")
		end
		for k, band in ipairs(value.bands) do
			range(`bands[{k}]`, band.min, band.max or band.min)
			if band.weight ~= nil and (type(band.weight) ~= "number" or band.weight <= 0) then
				table.insert(errors, `style.wallThickness: bands[{k}].weight must be above 0`)
			end
		end
	end
	if value.step ~= nil and (type(value.step) ~= "number" or value.step < 0) then
		table.insert(errors, "style.wallThickness: step must not be negative")
	end
	local cells = value.segmentCells
	if cells ~= nil and (type(cells) ~= "number" or cells < 1 or cells % 1 ~= 0) then
		table.insert(errors, "style.wallThickness: segmentCells must be a whole number of cells")
	end
	return errors
end

-- The thickest a wall of this style gets (a number, a range or the heaviest band).
local function thickest(value: any): number?
	if type(value) == "number" then
		return value
	end
	if type(value) ~= "table" then
		return nil
	end
	local top: number? = nil
	local function take(candidate: any)
		if type(candidate) == "number" and (top == nil or candidate > top) then
			top = candidate
		end
	end
	if value.bands == nil then
		take(value.max)
	else
		for _, band in ipairs(value.bands) do
			take(band.max or band.min)
		end
	end
	return top
end

-- Two opposing walls of the thickest band leave `cell - thickest` clear between them
-- (task 0107): under MIN_CLEAR studs a cell pinches shut for a character.
local MIN_CLEAR = 4
local DEFAULT_CELL = 16

local function validateClear(level: any): { string }
	local value = (level.style or {}).wallThickness
	local top = thickest(value)
	if top == nil then
		return {}
	end
	local params = if type(level.strategy) == "table" then level.strategy.params else nil
	local cell = if type(params) == "table" and type(params.cell) == "number"
		then params.cell
		else DEFAULT_CELL
	if cell - top < MIN_CLEAR then
		return {
			`style.wallThickness: the thickest band ({top}) leaves {cell - top} studs clear in a {cell} stud cell, under {MIN_CLEAR}`,
		}
	end
	return {}
end

return {
	id = "style",
	owns = {
		"style.palette",
		"style.materials",
		"style.budget",
		"style.wallThickness",
		"style.kit",
		"style.invariants",
		"style.variantOf",
		"style.variants",
	},
	phase = "render",
	stage = "surfaces",
	status = "active",
	validate = function(_section: any, level: any): { string }
		local errors = Surfaces.validateKit(level)
		for _, message in ipairs(validateThickness((level.style or {}).wallThickness)) do
			table.insert(errors, message)
		end
		for _, message in ipairs(validateClear(level)) do
			table.insert(errors, message)
		end
		return errors
	end,
}
