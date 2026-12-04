--!strict

local Harness = require("./harness")
local fs = require("@lune/fs")
local process = require("@lune/process")

-- Every tests/<dir>/*.spec.luau runs (procgen, client), sorted per directory, so
-- adding a spec never means editing this file. Run from the repository root
-- (`lune run tests/run.luau`).
for _, dir in ipairs({ "procgen", "client" }) do
	local specs = {}
	for _, entry in ipairs(fs.readDir("tests/" .. dir)) do
		local name = string.match(entry, "^(.+)%.spec%.luau$")
		if name ~= nil then
			table.insert(specs, name)
		end
	end
	table.sort(specs)

	for _, name in ipairs(specs) do
		require("./" .. dir .. "/" .. name .. ".spec")
	end
end

process.exit(Harness.run())
