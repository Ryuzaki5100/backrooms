--!strict

-- Build-time config pipeline:
--
--   config/levels/*.json  ->  validate against config/schema.json
--                         ->  apply config/levels/<id>/addons/*.json (if any)
--                         ->  validate the merged config
--                         ->  check style.modules against the kit catalog
--                         ->  emit src/config/levels/<Module>.luau
--                             (+ <Module>_Addons.luau when add-ons exist)
--
--   config/assets/catalog.json + bindings.json
--                         ->  emit src/config/assets/Catalog.luau
--                             (uploaded modules only, ADR 0041 D116)
--
--   lune run scripts/gen-config.luau            # write
--   lune run scripts/gen-config.luau --check    # verify committed output

local fs = require("@lune/fs")
local serde = require("@lune/serde")
local process = require("@lune/process")

local Schema = require("../tools/Schema")
local ConfigGen = require("../tools/ConfigGen")

local SCHEMA_PATH = "config/schema.json"
local ADDON_SCHEMA_PATH = "config/addon.schema.json"
local LEVELS_DIR = "config/levels"
local OUT_DIR = "src/config/levels"
local MATERIALS_PATH = "config/assets/materials.json"
local MATERIALS_SCHEMA_PATH = "config/materials.schema.json"
local MATERIALS_OUT = "src/config/assets/Materials.luau"
local CATALOG_PATH = "config/assets/catalog.json"
local BINDINGS_PATH = "config/assets/bindings.json"
local CATALOG_OUT = "src/config/assets/Catalog.luau"

local checkOnly = false
for _, argument in ipairs(process.args or {}) do
	if argument == "--check" then
		checkOnly = true
	end
end

local schema = serde.decode("json", fs.readFile(SCHEMA_PATH))
local addonSchema = serde.decode("json", fs.readFile(ADDON_SCHEMA_PATH))

-- Kit catalog + bindings: the runtime contract for uploaded modules (ADR 0041
-- D116). Only modules with an assetId reach the generated Catalog.
local catalogDecoded, catalog = pcall(function()
	return serde.decode("json", fs.readFile(CATALOG_PATH))
end)
local bindingsDecoded, bindings = pcall(function()
	return serde.decode("json", fs.readFile(BINDINGS_PATH))
end)

local uploaded: { [string]: any } = {}
-- Modules with a `doorway` socket: the opening the `doorway` binding may name.
local hasDoorway: { [string]: boolean } = {}
if catalogDecoded and bindingsDecoded then
	for _, module in ipairs(catalog.modules or {}) do
		local binding = bindings[module.id]
		for _, socket in ipairs(module.sockets or {}) do
			if socket.kind == "doorway" then
				hasDoorway[module.id] = true
			end
		end
		if type(binding) == "table" and binding.assetId ~= nil then
			local materialSlots = {}
			for _, entry in ipairs(module.materials or {}) do
				table.insert(materialSlots, { slot = entry.slot, material = entry.material })
			end
			uploaded[module.id] = {
				id = module.id,
				slot = module.slot,
				dims = module.dims,
				pivot = module.pivot,
				materialSlots = materialSlots,
				assetId = binding.assetId,
			}
		end
	end
end

-- Module ids a binding value names: one id or a list of ids.
local function idsOf(value: any): { any }
	if type(value) == "table" then
		return value
	end
	return { value }
end

-- Every `pillarGrid.columnStuds` in the config (default 2): a column module's
-- footprint must be exactly these.
local function columnStudsOf(node: any, out: { number }): ()
	if type(node) ~= "table" then
		return
	end
	for key, value in pairs(node) do
		if key == "pillarGrid" and type(value) == "table" then
			table.insert(out, value.columnStuds or 2)
		end
		columnStudsOf(value, out)
	end
end

-- Problems with `style.modules`. A key is a kit slot, `column` or
-- `detail.<detailId>`; a value is a module id or a list of ids (task 0086). Every
-- id must name an uploaded catalog module of the key's family and fit the geometry:
--   kit slot (`wall.*`)  family wall: X length one cell, Z thickness the wall thickness
--   `column`             family pillar: footprint == pillarGrid columnStuds, one
--                        module per height (the renderer picks the variant by height)
--   `doorway`            family wall: X length one cell, Z the wall thickness, one
--                        module per height (the renderer picks by the wall's height),
--                        the opening (generate.openings) must fit inside the module
--   `arch`               family arch: X length one cell, one module per height
--                        (the renderer picks the tallest that fits the wall)
--   `detail.<id>`        family light: <id> must be a declared detail
local function checkModules(config: any): { string }
	local errors: { string } = {}
	local style = config.style
	local modules = if type(style) == "table" then style.modules else nil
	if type(modules) ~= "table" then
		return errors
	end
	local slots = {}
	for slot in pairs(modules) do
		table.insert(slots, tostring(slot))
	end
	table.sort(slots)
	local kit = style.kit or {}
	local params = if type(config.strategy) == "table" then config.strategy.params else nil
	local cell = if type(params) == "table" then params.cell else nil
	local thickness = style.wallThickness or 1
	local generate = if type(config.generate) == "table" then config.generate else {}
	local openings = if type(generate.openings) == "table" then generate.openings else {}
	local openWidth: number? = openings.width
	local openHeight: number? = openings.height
	local columnStuds: { number } = {}
	columnStudsOf(config, columnStuds)
	local detailIds: { [string]: boolean } = {}
	for _, detail in ipairs(config.details or {}) do
		detailIds[detail.id] = true
	end
	for _, slot in ipairs(slots) do
		local isColumn = slot == "column"
		local isDoorway = slot == "doorway"
		local isArch = slot == "arch"
		local detailId = string.match(slot, "^detail%.(.+)$")
		local family = if isColumn
			then "pillar"
			elseif detailId ~= nil then "light"
			elseif isDoorway then "wall"
			else string.match(slot, "^[^.]+")
		local heights: { [number]: string } = {}
		if
			not isColumn
			and not isDoorway
			and not isArch
			and detailId == nil
			and kit[slot] == nil
		then
			table.insert(errors, `$.style.modules.{slot}: '{slot}' is not a slot of style.kit`)
		elseif detailId ~= nil and not detailIds[detailId] then
			table.insert(
				errors,
				`$.style.modules.{slot}: '{detailId}' is not a declared detail (config.details)`
			)
		end
		for index, id in ipairs(idsOf(modules[slot])) do
			local at = if type(modules[slot]) == "table"
				then `$.style.modules.{slot}[{index - 1}]`
				else `$.style.modules.{slot}`
			local module = uploaded[id]
			if module == nil then
				table.insert(
					errors,
					`{at}: unknown module '{tostring(id)}' (not in the catalog, or not uploaded: no assetId in bindings.json)`
				)
			elseif module.slot ~= family then
				table.insert(
					errors,
					`{at}: module '{id}' is a {module.slot} module, slot '{slot}' needs {family}`
				)
			elseif family == "wall" then
				local dims = module.dims
				if isDoorway then
					if not hasDoorway[id] then
						table.insert(
							errors,
							`{at}: module '{id}' has no doorway socket, so it has no opening`
						)
					end
					if heights[dims[2]] ~= nil then
						table.insert(
							errors,
							`{at}: module '{id}' has the same height {dims[2]} as '{heights[dims[2]]}'`
						)
					end
					heights[dims[2]] = id
					if
						openWidth ~= nil
						and (openWidth >= dims[1] or openHeight == nil or openHeight >= dims[2])
					then
						table.insert(
							errors,
							`{at}: opening {tostring(openWidth)}x{tostring(openHeight)} does not fit module '{id}' ({dims[1]}x{dims[2]})`
						)
					end
				end
				if cell == nil or dims[1] ~= cell then
					table.insert(
						errors,
						`{at}: module '{id}' length {dims[1]} does not fit one cell ({tostring(cell)})`
					)
				end
				if type(thickness) == "number" and dims[3] ~= thickness then
					table.insert(
						errors,
						`{at}: module '{id}' thickness {dims[3]} does not fit the wall thickness {thickness}`
					)
				end
			elseif isArch then
				local dims = module.dims
				if cell == nil or dims[1] ~= cell then
					table.insert(
						errors,
						`{at}: module '{id}' length {dims[1]} does not fit one cell ({tostring(cell)})`
					)
				end
				if heights[dims[2]] ~= nil then
					table.insert(
						errors,
						`{at}: module '{id}' has the same height {dims[2]} as '{heights[dims[2]]}'`
					)
				end
				heights[dims[2]] = id
			elseif isColumn then
				local dims = module.dims
				for _, studs in ipairs(columnStuds) do
					if dims[1] ~= studs or dims[3] ~= studs then
						table.insert(
							errors,
							`{at}: module '{id}' footprint {dims[1]}x{dims[3]} is not columnStuds {studs}`
						)
					end
				end
				if heights[dims[2]] ~= nil then
					table.insert(
						errors,
						`{at}: module '{id}' has the same height {dims[2]} as '{heights[dims[2]]}'`
					)
				end
				heights[dims[2]] = id
			end
		end
	end
	return errors
end

local entries = fs.readDir(LEVELS_DIR)
table.sort(entries)

if not checkOnly and not fs.isDir(OUT_DIR) then
	fs.writeDir(OUT_DIR)
end

local failures = 0
local written = 0

for _, name in ipairs(entries) do
	if string.match(name, "%.json$") then
		local path = LEVELS_DIR .. "/" .. name

		local decoded, config = pcall(function()
			return serde.decode("json", fs.readFile(path))
		end)
		if not decoded then
			print("[parse]  " .. path .. ": " .. tostring(config))
			failures += 1
			continue
		end

		local errors = Schema.validate(schema, config)
		for _, errorMessage in ipairs(Schema.checkRelations(config)) do
			table.insert(errors, errorMessage)
		end

		if #errors > 0 then
			for _, errorMessage in ipairs(errors) do
				print("[schema] " .. path .. " " .. errorMessage)
			end
			failures += 1
			continue
		end

		-- Add-ons: config/levels/<level-id>/addons/*.json, when present.
		local addonsDir = LEVELS_DIR .. "/" .. string.gsub(name, "%.json$", "") .. "/addons"
		local hasAddons = fs.isDir(addonsDir)
		local addons: { any } = {}
		local addonsOk = true
		if hasAddons then
			local files = fs.readDir(addonsDir)
			table.sort(files)
			for _, file in ipairs(files) do
				if string.match(file, "%.json$") then
					local addonPath = addonsDir .. "/" .. file
					local addonDecoded, addon = pcall(function()
						return serde.decode("json", fs.readFile(addonPath))
					end)
					if addonDecoded then
						table.insert(addons, addon)
					else
						print("[parse]  " .. addonPath .. ": " .. tostring(addon))
						addonsOk = false
					end
				end
			end
		end
		if not addonsOk then
			failures += 1
			continue
		end

		local merged = config
		if hasAddons then
			local resolved, _, resolveErrors =
				ConfigGen.resolve(schema, addonSchema, config, addons, addonsDir)
			if resolved == nil then
				for _, errorMessage in ipairs(resolveErrors) do
					print("[addon]  " .. errorMessage)
				end
				failures += 1
				continue
			end
			merged = resolved
		end

		local moduleErrors = checkModules(merged)
		if #moduleErrors > 0 then
			for _, errorMessage in ipairs(moduleErrors) do
				print("[module] " .. path .. " " .. errorMessage)
			end
			failures += 1
			continue
		end

		local outputs: { { path: string, text: string, source: string } } = {}
		local moduleName = ConfigGen.moduleName(config.id)
		table.insert(outputs, {
			path = OUT_DIR .. "/" .. moduleName .. ".luau",
			text = ConfigGen.render(merged, path),
			source = path,
		})
		if hasAddons then
			table.insert(outputs, {
				path = OUT_DIR .. "/" .. moduleName .. "_Addons.luau",
				text = ConfigGen.renderAddons(config, addons, path),
				source = addonsDir,
			})
		end

		for _, output in ipairs(outputs) do
			if checkOnly then
				local existing = if fs.isFile(output.path) then fs.readFile(output.path) else nil
				if existing ~= output.text then
					print("[drift]  " .. output.path .. " is out of date with " .. output.source)
					failures += 1
				end
			else
				fs.writeFile(output.path, output.text)
				written += 1
				print("[write]  " .. output.path)
			end
		end
	end
end

-- Material library: validate, then emit src/config/assets/Materials.luau.
local materialsSchema = serde.decode("json", fs.readFile(MATERIALS_SCHEMA_PATH))
local libraryDecoded, library = pcall(function()
	return serde.decode("json", fs.readFile(MATERIALS_PATH))
end)
if not libraryDecoded then
	print("[parse]  " .. MATERIALS_PATH .. ": " .. tostring(library))
	failures += 1
else
	local materialErrors = ConfigGen.validateMaterials(materialsSchema, library)
	if #materialErrors > 0 then
		for _, errorMessage in ipairs(materialErrors) do
			print("[schema] " .. MATERIALS_PATH .. " " .. errorMessage)
		end
		failures += 1
	else
		local text = ConfigGen.renderMaterials(library, MATERIALS_PATH)
		if checkOnly then
			local existing = if fs.isFile(MATERIALS_OUT) then fs.readFile(MATERIALS_OUT) else nil
			if existing ~= text then
				print("[drift]  " .. MATERIALS_OUT .. " is out of date with " .. MATERIALS_PATH)
				failures += 1
			end
		else
			if not fs.isDir("src/config/assets") then
				fs.writeDir("src/config/assets")
			end
			fs.writeFile(MATERIALS_OUT, text)
			written += 1
			print("[write]  " .. MATERIALS_OUT)
		end
	end
end

-- Kit catalog: validate (parse only; `devenv test` runs CatalogCheck), then emit
-- src/config/assets/Catalog.luau from the uploaded modules.
if not catalogDecoded then
	print("[parse]  " .. CATALOG_PATH .. ": " .. tostring(catalog))
	failures += 1
elseif not bindingsDecoded then
	print("[parse]  " .. BINDINGS_PATH .. ": " .. tostring(bindings))
	failures += 1
else
	local text =
		ConfigGen.renderMaterials({ modules = uploaded }, CATALOG_PATH .. " + " .. BINDINGS_PATH)
	if checkOnly then
		local existing = if fs.isFile(CATALOG_OUT) then fs.readFile(CATALOG_OUT) else nil
		if existing ~= text then
			print("[drift]  " .. CATALOG_OUT .. " is out of date with " .. CATALOG_PATH)
			failures += 1
		end
	else
		if not fs.isDir("src/config/assets") then
			fs.writeDir("src/config/assets")
		end
		fs.writeFile(CATALOG_OUT, text)
		written += 1
		print("[write]  " .. CATALOG_OUT)
	end
end

if checkOnly then
	print(string.format("%d level config(s) checked, %d failure(s)", #entries, failures))
else
	print(string.format("%d level config(s) written, %d failure(s)", written, failures))
end

process.exit(if failures == 0 then 0 else 1)
