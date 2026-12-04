--!strict

-- Renders the kit-module section of the vault's 20-assets/manifest.md from
-- config/assets/catalog.json + bindings.json (ADR 0041 D116). Lune only.
--   lune run tools/ManifestGen.luau [--check] <manifest path>
-- Only the text between the markers is replaced; the block is appended when the
-- markers are missing. --check exits nonzero if the file would change.

local ManifestGen = {}

local START = "<!-- generated:modules:start -->"
local END = "<!-- generated:modules:end -->"

ManifestGen.START = START
ManifestGen.END = END

local function cell(value: any): string
	if value == nil or value == "" then
		return "—"
	end
	return (string.gsub(string.gsub(tostring(value), "|", "\\|"), "[\r\n]+", " "))
end

local function boundId(binding: any): any
	if type(binding) == "table" then
		return binding.assetId
	end
	return binding
end

local function provenance(module: any): string
	local p = module.provenance
	if type(p) ~= "table" then
		return "—"
	end
	if p.ref ~= nil and p.ref ~= "" then
		return tostring(p.class) .. ": " .. tostring(p.ref)
	end
	return tostring(p.class)
end

-- Pure: returns the markdown table (no markers, no trailing newline).
function ManifestGen.render(catalog: any, bindings: any): string
	local modules = {}
	for _, module in ipairs(catalog.modules or {}) do
		table.insert(modules, module)
	end
	table.sort(modules, function(a, b)
		return a.id < b.id
	end)

	local lines = {
		"| Name | Kind | assetId | Source script | Licence/provenance | Tris | Status | Notes |",
		"|---|---|---|---|---|---|---|---|",
	}
	for _, module in ipairs(modules) do
		local assetId = boundId((bindings or {})[module.id])
		local status = module.status
		if assetId == nil and status == "uploaded" then
			status = "uploaded (unbound)"
		end
		table.insert(lines, "| " .. table.concat({
			cell(module.id),
			cell(module.slot and ("module/" .. module.slot) or "module"),
			cell(assetId),
			cell(module.source),
			cell(provenance(module)),
			cell(module.tris),
			cell(status),
			cell(module.notes),
		}, " | ") .. " |")
	end
	return table.concat(lines, "\n")
end

-- Pure: replaces the marked block in `text`, or appends it when absent.
function ManifestGen.apply(text: string, rendered: string): string
	local block = START .. "\n" .. rendered .. "\n" .. END
	local s = string.find(text, START, 1, true)
	if s ~= nil then
		local _, e = string.find(text, END, s + #START, true)
		if e ~= nil then
			return string.sub(text, 1, s - 1) .. block .. string.sub(text, e + 1)
		end
	end
	local sep = if text == "" then "" elseif string.sub(text, -1) == "\n" then "\n" else "\n\n"
	return text .. sep .. block .. "\n"
end

local function main(args: { string })
	local fs = require("@lune/fs")
	local process = require("@lune/process")
	local serde = require("@lune/serde")

	local check = false
	local path: string? = nil
	for _, arg in ipairs(args) do
		if arg == "--check" then
			check = true
		else
			path = arg
		end
	end
	if path == nil then
		return
	end

	local catalog = serde.decode("json", fs.readFile("config/assets/catalog.json"))
	local bindings = serde.decode("json", fs.readFile("config/assets/bindings.json"))
	local old = if fs.isFile(path) then fs.readFile(path) else ""
	local new = ManifestGen.apply(old, ManifestGen.render(catalog, bindings))
	if new == old then
		return
	end
	if check then
		print("manifest out of date: " .. path)
		process.exit(1)
	end
	fs.writeFile(path, new)
	print("manifest updated: " .. path)
end

-- CLI only when a path argument is present (the test runner passes none).
local process = require("@lune/process")
main(process.args)

return ManifestGen
