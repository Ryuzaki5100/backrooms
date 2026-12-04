--!strict

-- Runtime kit modules (ADR 0041 D116, ADR 0040 D104): the uploaded catalog
-- MeshParts a level binds to kit slots with `style.modules`.
--
-- `load` runs once at boot, before the first chunk renders. It fetches every
-- bound asset with InsertService:LoadAsset on the server, keeps the first
-- MeshPart of each as a template in `ServerStorage.Assets.KitModules` (never in
-- Workspace), and gives up after a timeout. A module that fails to load is
-- warned about once and simply absent: `moduleFor` does not offer it, so the
-- renderer keeps primitives for that slot, and `Build` falls back to the
-- primitive for any order whose template is missing. Boot is never blocked past
-- the timeout.
--
-- `moduleFor` is what `LevelHost` hands to `ChunkRenderer.describe` as
-- `options.moduleFor` (nil -> primitives only).

local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Config = ReplicatedStorage:WaitForChild("Config")
local Catalog = require(Config:WaitForChild("assets"):WaitForChild("Catalog")) :: any
local Surfaces = require(
	ReplicatedStorage:WaitForChild("Procgen")
		:WaitForChild("level")
		:WaitForChild("systems")
		:WaitForChild("surfaces")
) :: any

local KitAssets = {}

local LOAD_TIMEOUT_SECONDS = 20
local FOLDER_NAME = "KitModules"
-- Catalog dims are authoritative; a mesh further off than this was imported at the
-- wrong scale (kb fbx-scale-100x) and is not used.
local DIM_TOLERANCE = 0.05

export type Module = { id: string, assetId: string, dims: { number } }

local templates: { [string]: MeshPart } = {}
local loaded: { [string]: Module } = {}
local warned: { [string]: boolean } = {}
-- Set once `load` returns: a load that finishes after the timeout is discarded.
local frozen = false

local function warnOnce(key: string, message: string): ()
	if not warned[key] then
		warned[key] = true
		warn("[noclip] KitAssets: " .. message)
	end
end

local function container(): Folder
	local assets = ServerStorage:FindFirstChild("Assets")
	if assets == nil then
		assets = Instance.new("Folder")
		assets.Name = "Assets"
		assets.Parent = ServerStorage
	end
	local folder = assets:FindFirstChild(FOLDER_NAME)
	if folder == nil then
		folder = Instance.new("Folder")
		folder.Name = FOLDER_NAME
		folder.Parent = assets
	end
	return folder :: Folder
end

-- The first MeshPart of a LoadAsset result, made safe to clone as a wall: the
-- slot's MaterialVariant must be what shows, so any baked appearance goes, and
-- the pivot is moved to the floor centre the catalog promises.
local function extract(model: Instance, entry: Module): MeshPart?
	local mesh: MeshPart? = nil
	for _, descendant in ipairs(model:GetDescendants()) do
		if descendant:IsA("MeshPart") then
			mesh = descendant
			break
		end
	end
	if mesh == nil then
		return nil
	end
	for i, expected in ipairs(entry.dims) do
		local actual = (mesh.Size :: any)[({ "X", "Y", "Z" })[i]]
		if math.abs(actual - expected) > DIM_TOLERANCE then
			warnOnce(
				entry.id .. ":dims",
				string.format(
					"%s is %s studs, catalog says %s: not used",
					entry.id,
					tostring(mesh.Size),
					table.concat(entry.dims :: any, "x")
				)
			)
			return nil
		end
	end
	local template = mesh:Clone()
	for _, child in ipairs(template:GetChildren()) do
		if child:IsA("SurfaceAppearance") then
			child:Destroy()
		end
	end
	template.TextureID = ""
	template.Anchored = true
	-- A MeshPart's CFrame is the centre of its bounding box.
	template.PivotOffset = CFrame.new(0, -template.Size.Y / 2, 0)
	template.Name = entry.id
	template:SetAttribute("noclipModule", entry.id)
	return template
end

-- Loads every module the level binds; returns how many are usable. Blocks until
-- all have finished or `timeout` seconds have passed.
function KitAssets.load(level: any, timeout: number?): number
	local style = level.style
	local bound = if type(style) == "table" and type(style.modules) == "table"
		then style.modules
		else {}
	local ids: { string } = {}
	for _, moduleId in pairs(bound) do
		if loaded[moduleId] == nil and not table.find(ids, moduleId) then
			table.insert(ids, moduleId)
		end
	end
	table.sort(ids)

	local pending = #ids
	local folder = container()
	for _, moduleId in ipairs(ids) do
		local def = Catalog.modules[moduleId]
		if def == nil then
			warnOnce(moduleId, `{moduleId} is not in the generated Catalog`)
			pending -= 1
			continue
		end
		local entry: Module = { id = def.id, assetId = def.assetId, dims = def.dims }
		task.spawn(function()
			local ok, result = pcall(function()
				return InsertService:LoadAsset(tonumber(entry.assetId) :: number)
			end)
			if not ok then
				warnOnce(
					moduleId,
					`LoadAsset {entry.assetId} ({moduleId}) failed: {tostring(result)}`
				)
			else
				local model = result :: Instance
				local extracted, template = pcall(extract, model, entry)
				pcall(function()
					model:Destroy()
				end)
				if not extracted then
					warnOnce(
						moduleId .. ":extract",
						`{moduleId} extract failed: {tostring(template)}`
					)
				elseif template == nil then
					warnOnce(
						moduleId .. ":empty",
						`{moduleId} ({entry.assetId}) has no usable MeshPart`
					)
				elseif frozen then
					(template :: Instance):Destroy()
					warnOnce(
						moduleId .. ":late",
						`{moduleId} finished after the timeout: discarded`
					)
				else
					(template :: MeshPart).Parent = folder
					templates[entry.assetId] = template :: MeshPart
					loaded[moduleId] = entry
				end
			end
			pending -= 1
		end)
	end

	local deadline = os.clock() + (timeout or LOAD_TIMEOUT_SECONDS)
	while pending > 0 and os.clock() < deadline do
		task.wait(0.1)
	end
	if pending > 0 then
		warnOnce(
			"timeout",
			`{pending} module(s) still loading after the timeout: primitives for those`
		)
	end

	frozen = true
	local count = 0
	for _ in pairs(loaded) do
		count += 1
	end
	return count
end

-- The template for an asset id, or nil (not loaded: the caller falls back).
function KitAssets.template(assetId: string): MeshPart?
	return templates[assetId]
end

-- The provider `ChunkRenderer` takes as `options.moduleFor`: the loaded module
-- bound to the slot that `role` resolves to in `zoneId`, or nil.
function KitAssets.moduleFor(level: any): (string, string?) -> Module?
	local style = level.style or {}
	local bound = style.modules
	local section = style.surfaces
	return function(role: string, zoneId: string?): Module?
		if type(bound) ~= "table" or type(section) ~= "table" then
			return nil
		end
		local default = if type(section.default) == "table" then section.default else {}
		local zone = if zoneId ~= nil and type(section[zoneId]) == "table"
			then section[zoneId]
			else nil
		local current: string? = role
		while current ~= nil do
			local slot = if zone ~= nil and zone[current] ~= nil
				then zone[current]
				else default[current]
			if slot ~= nil then
				local moduleId = bound[slot]
				return if moduleId ~= nil then loaded[moduleId] else nil
			end
			current = Surfaces.FALLBACK[current]
		end
		return nil
	end
end

return KitAssets
