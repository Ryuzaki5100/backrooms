--!strict

-- Entry point for tools/UploadAssets.luau. Run: lune run tools/UploadAssetsCli [--selftest]

local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")

local UploadAssets = require("./UploadAssets")

local function main()
	if table.find(process.args, "--selftest") then
		UploadAssets.selftest()
		return
	end
	local apiKey = process.env.ROBLOX_API_KEY
	if apiKey == nil or apiKey == "" then
		print("ROBLOX_API_KEY is not set")
		process.exit(1)
	end
	local creator: { [string]: string }
	if process.env.ROBLOX_CREATOR_GROUP_ID then
		creator = { groupId = process.env.ROBLOX_CREATOR_GROUP_ID }
	elseif process.env.ROBLOX_CREATOR_USER_ID then
		creator = { userId = process.env.ROBLOX_CREATOR_USER_ID }
	else
		print("set ROBLOX_CREATOR_USER_ID or ROBLOX_CREATOR_GROUP_ID")
		process.exit(1)
	end
	local catalog = serde.decode("json", fs.readFile("config/assets/catalog.json"))
	local bindings = serde.decode("json", fs.readFile("config/assets/bindings.json"))
	local function readExport(id: string): string?
		local path = "assets/exports/" .. id .. ".fbx"
		return if fs.isFile(path) then fs.readFile(path) else nil
	end
	local log, errors = UploadAssets.run(
		catalog,
		bindings,
		readExport,
		UploadAssets.defaultSend,
		apiKey,
		creator,
		os.date("!%Y-%m-%dT%H:%M:%SZ"),
		2
	)
	for _, line in log do
		print(line)
	end
	for _, line in errors do
		print("ERROR " .. line)
	end
	fs.writeFile("config/assets/bindings.json", serde.encode("json", bindings, true) .. "\n")
	local catalogText = fs.readFile("config/assets/catalog.json")
	for _, module in catalog.modules do
		catalogText = UploadAssets.patchStatus(catalogText, module.id, module.status) or catalogText
	end
	fs.writeFile("config/assets/catalog.json", catalogText)
	process.exit(if #errors > 0 then 1 else 0)
end

main()
