--!strict

-- Runtime kit modules (ADR 0041 D116, ADR 0040 D104): the uploaded catalog
-- modules a level binds with `style.modules`.
--
-- Binding keys (task 0086): a kit slot (`wall.straight`, resolved through
-- `style.surfaces`), `column` (a pillar; a list of ids picks the variant whose
-- height equals the column's) or `detail.<detailId>` (a ceiling fixture, e.g.
-- `detail.ceiling_light`). A value is a module id or a list of ids.
--
-- `load` runs once at boot, before the first chunk renders. It fetches every
-- bound asset with InsertService:LoadAsset on the server, keeps a template of
-- each in `ServerStorage.Assets.KitModules` (never in Workspace): the MeshPart
-- itself for a one-mesh module, a Model of all its MeshParts for a multi-part one
-- (the troffer: frame + lens). It gives up after a timeout. A module that fails to load is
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
local Materials = require(Config:WaitForChild("assets"):WaitForChild("Materials")) :: any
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

export type Module = {
	id: string,
	assetId: string,
	dims: { number },
	materialSlots: { { slot: string, material: string } },
}

-- A MeshPart (one-mesh module) or a Model of MeshParts (multi-part module).
local templates: { [string]: Instance } = {}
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

-- Parts named *lens* are the emissive face of a light module: their look comes
-- from the catalog's lens material (Materials library), not from the slot's
-- surface, and `Build` hangs the SurfaceLight on them.
local function isLens(mesh: MeshPart): boolean
	return string.find(string.lower(mesh.Name), "lens", 1, true) ~= nil
end

local function colorOf(value: any): Color3?
	if type(value) == "string" then
		local ok, color = pcall(Color3.fromHex, value)
		return if ok then color else nil
	elseif type(value) == "table" and #value == 3 then
		return Color3.new(value[1], value[2], value[3])
	end
	return nil
end

-- Make one cloned MeshPart safe to place: the slot's MaterialVariant must be what
-- shows, so any baked appearance goes. A lens takes the catalog's lens material.
local function prepare(part: MeshPart, entry: Module): ()
	for _, child in ipairs(part:GetChildren()) do
		if child:IsA("SurfaceAppearance") then
			child:Destroy()
		end
	end
	part.TextureID = ""
	part.Anchored = true
	if isLens(part) then
		part:SetAttribute("noclipLens", true)
		local record = nil
		for _, slot in ipairs(entry.materialSlots) do
			if slot.slot == "lens" then
				local records = Materials.materials
				record = if records ~= nil then records[slot.material] else nil
				break
			end
		end
		if record ~= nil then
			local ok, material = pcall(function()
				return Enum.Material[record.base]
			end)
			if ok and material ~= nil then
				part.Material = material
			end
			local color = colorOf(record.color)
			if color ~= nil then
				part.Color = color
			end
		end
	end
end

-- The template of a LoadAsset result, made safe to clone, or nil when it has no
-- MeshPart. Catalog dims are authoritative (a bounding box off by more than the
-- tolerance is rejected). The pivot is the floor centre the catalog promises.
-- One MeshPart stays a MeshPart (walls, pillars); several become a Model.
local function extract(model: Instance, entry: Module): Instance?
	local meshes: { MeshPart } = {}
	for _, descendant in ipairs(model:GetDescendants()) do
		if descendant:IsA("MeshPart") then
			table.insert(meshes, descendant)
		end
	end
	if #meshes == 0 then
		return nil
	end

	local result: Instance
	local size: Vector3
	if #meshes == 1 then
		local template = meshes[1]:Clone()
		prepare(template, entry)
		-- A MeshPart's CFrame is the centre of its bounding box.
		template.PivotOffset = CFrame.new(0, -template.Size.Y / 2, 0)
		size = template.Size
		result = template
	else
		local group = Instance.new("Model")
		for _, mesh in ipairs(meshes) do
			local copy = mesh:Clone()
			prepare(copy, entry)
			-- Collision comes from the per-part convex meshes authored in Blender (task
			-- 0091), so the opening between jambs is never filled. Never set
			-- CollisionFidelity at runtime: server scripts cannot write it, the pcall in
			-- extract swallows the error and the whole module is rejected.
			copy.Parent = group
		end
		local box, extents = group:GetBoundingBox()
		-- Bottom centre of the bounding box, as for a single MeshPart.
		group.WorldPivot = CFrame.new(box.X, box.Y - extents.Y / 2, box.Z)
		size = extents
		result = group
	end
	for i, expected in ipairs(entry.dims) do
		local actual = (size :: any)[({ "X", "Y", "Z" })[i]]
		if math.abs(actual - expected) > DIM_TOLERANCE then
			warnOnce(
				entry.id .. ":dims",
				string.format(
					"%s is %s studs, catalog says %s: not used",
					entry.id,
					tostring(size),
					table.concat(entry.dims :: any, "x")
				)
			)
			result:Destroy()
			return nil
		end
	end
	result.Name = entry.id
	result:SetAttribute("noclipModule", entry.id)
	return result
end

-- Module ids a binding value names: one id or a list of ids.
local function idsOf(value: any): { string }
	if type(value) == "string" then
		return { value }
	elseif type(value) == "table" then
		local out: { string } = {}
		for _, item in ipairs(value) do
			if type(item) == "string" then
				table.insert(out, item)
			end
		end
		return out
	end
	return {}
end

-- Loads every module the level binds; returns how many are usable. Blocks until
-- all have finished or `timeout` seconds have passed.
function KitAssets.load(level: any, timeout: number?): number
	local style = level.style
	local bound = if type(style) == "table" and type(style.modules) == "table"
		then style.modules
		else {}
	local ids: { string } = {}
	for _, value in pairs(bound) do
		for _, moduleId in ipairs(idsOf(value)) do
			if loaded[moduleId] == nil and not table.find(ids, moduleId) then
				table.insert(ids, moduleId)
			end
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
		local entry: Module = {
			id = def.id,
			assetId = def.assetId,
			dims = def.dims,
			materialSlots = def.materialSlots or {},
		}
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
					(template :: Instance).Parent = folder
					templates[entry.assetId] = template :: Instance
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
function KitAssets.template(assetId: string): Instance?
	return templates[assetId]
end

-- The first loaded module of a binding value. With a height (columns, doorways),
-- the first whose height matches: that is how a pillar or doorway variant is picked.
local function pick(value: any, height: number?): Module?
	for _, moduleId in ipairs(idsOf(value)) do
		local module = loaded[moduleId]
		if module ~= nil and (height == nil or math.abs(module.dims[2] - height) < 1e-6) then
			return module
		end
	end
	return nil
end

-- The tallest loaded arch that fits `height` (task 0102): low, standard and huge
-- arches are told apart by the wall they stand in. Without a height, the first.
local function pickArch(value: any, height: number?): Module?
	local best: Module? = nil
	for _, moduleId in ipairs(idsOf(value)) do
		local module = loaded[moduleId]
		if module ~= nil then
			if height == nil then
				return module
			end
			local fits = module.dims[2] <= height + 1e-6
			if fits and (best == nil or module.dims[2] > best.dims[2]) then
				best = module
			end
		end
	end
	return best
end

-- The provider `ChunkRenderer` takes as `options.moduleFor`: the loaded module
-- for `role` in `zoneId`, or nil. `column` and `detail.<id>` read their own
-- binding key (`height` selects the column variant); any other role resolves to
-- a kit slot through `style.surfaces`, as walls always did.
function KitAssets.moduleFor(level: any): (string, string?, number?) -> Module?
	local style = level.style or {}
	local bound = style.modules
	local section = style.surfaces
	return function(role: string, zoneId: string?, height: number?): Module?
		if type(bound) ~= "table" then
			return nil
		end
		-- `doorway` (task 0093) reads its own key like `column`: the module whose
		-- height is the wall's (a, b, c = 12, 14, 16). `arch` (tasks 0095, 0102) takes the tallest that fits.
		if role == "arch" then
			return pickArch(bound[role], height)
		end
		if role == "column" or role == "doorway" or string.sub(role, 1, 7) == "detail." then
			return pick(bound[role], height)
		end
		if type(section) ~= "table" then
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
				return pick(bound[slot], nil)
			end
			current = Surfaces.FALLBACK[current]
		end
		return nil
	end
end

return KitAssets
