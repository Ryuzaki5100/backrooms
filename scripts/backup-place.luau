--!strict

-- Merge the Rojo-built scripts into the tracked Studio place for a complete backup.
--
--   lune run scripts/backup-place.luau <place.rbxlx> <rojo-build.rbxlx> <out.rbxlx>
--
-- Every instance default.project.json maps with a $path is replaced (or inserted) in the
-- place copy at the same path; everything else in the place is kept. Never writes to the
-- place input.

local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

type Node = { [string]: any }

local args = process.args
if #args ~= 3 then
	print("usage: lune run scripts/backup-place.luau <place.rbxlx> <rojo-build.rbxlx> <out.rbxlx>")
	process.exit(2)
end
local placePath, buildPath, outPath = args[1], args[2], args[3]
if outPath == placePath or outPath:match("^place/") then
	print("refusing to write into the tracked place")
	process.exit(2)
end

local project = serde.decode("json", fs.readFile("default.project.json")) :: Node
local place = roblox.deserializePlace(fs.readFile(placePath))
local build = roblox.deserializePlace(fs.readFile(buildPath))

local replaced, inserted, kept = 0, 0, 0

local function countDescendants(inst: roblox.Instance): number
	return #inst:GetDescendants() + 1
end

local function findChild(parent: roblox.Instance, name: string): roblox.Instance?
	return parent:FindFirstChild(name)
end

local function getRoot(dm: roblox.DataModel, name: string): roblox.Instance
	local ok, svc = pcall(function()
		return dm:GetService(name)
	end)
	if ok and svc then
		return svc :: roblox.Instance
	end
	return dm:FindFirstChild(name) :: roblox.Instance
end

-- Walk a project node; `placeParent` / `buildParent` are the matching instances.
local function walk(node: Node, placeParent: roblox.Instance, buildParent: roblox.Instance)
	for name, child in node do
		if string.sub(name, 1, 1) == "$" then
			continue
		end
		local childNode = child :: Node
		local buildInst = findChild(buildParent, name)
		local placeInst = findChild(placeParent, name)
		if childNode["$path"] ~= nil then
			if buildInst == nil then
				error("build is missing mapped instance " .. name)
			end
			if placeInst ~= nil then
				placeInst:Destroy()
				replaced += 1
			else
				inserted += 1
			end
			buildInst:Clone().Parent = placeParent
		elseif placeInst == nil then
			-- Class-only leaf (e.g. SpawnLocation): keep Studio's version, else insert.
			if buildInst ~= nil then
				buildInst:Clone().Parent = placeParent
				inserted += 1
			end
		elseif buildInst ~= nil then
			walk(childNode, placeInst, buildInst)
		end
	end
end

local before = countDescendants(place :: any)
local tree = project.tree :: Node
for name, child in tree do
	if string.sub(name, 1, 1) == "$" then
		continue
	end
	walk(child :: Node, getRoot(place, name), getRoot(build, name))
end

local total = countDescendants(place :: any)
kept = before - replaced
print(
	`replaced={replaced} inserted={inserted} kept={kept} instances_before={before} instances_after={total}`
)

local sss = place:GetService("ServerScriptService")
if sss:FindFirstChild("NoclipBoot") == nil then
	print("ERROR: ServerScriptService.NoclipBoot missing from output")
	process.exit(1)
end

fs.writeFile(outPath, roblox.serializePlace(place, true))
print("wrote " .. outPath)
