--!strict

-- Uploads catalog modules (status "modelled" with an FBX in assets/exports) to Roblox via
-- Open Cloud and records {assetId, uploaded, sha256} in config/assets/bindings.json.
-- Needs ROBLOX_API_KEY and ROBLOX_CREATOR_USER_ID (or ROBLOX_CREATOR_GROUP_ID) in the
-- environment. Skips modules whose export sha256 is unchanged. Never stores credentials.
-- Run: lune run tools/UploadAssets   |   lune run tools/UploadAssets --selftest
-- As a library: set `_G.UPLOAD_ASSETS_LIBRARY = true` before require to skip main().

local fs = require("@lune/fs")
local net = require("@lune/net")
local process = require("@lune/process")
local serde = require("@lune/serde")
local task = require("@lune/task")

local BASE = "https://apis.roblox.com"

export type Request = { url: string, method: string, headers: { [string]: string }, body: string }
export type Response = { ok: boolean, statusCode: number, body: string }
export type Send = (Request) -> Response

local UploadAssets = {}

local function sha256(data: string): string
	return serde.hash("sha256", data)
end

local function multipart(boundary: string, requestJson: string, fileName: string, data: string)
	return table.concat({
		"--" .. boundary,
		'Content-Disposition: form-data; name="request"',
		"Content-Type: application/json",
		"",
		requestJson,
		"--" .. boundary,
		'Content-Disposition: form-data; name="fileContent"; filename="' .. fileName .. '"',
		"Content-Type: model/fbx",
		"",
		data,
		"--" .. boundary .. "--",
		"",
	}, "\r\n")
end

local function defaultSend(request: Request): Response
	local response = net.request({
		url = request.url,
		method = request.method,
		headers = request.headers,
		body = request.body,
	})
	return { ok = response.ok, statusCode = response.statusCode, body = response.body }
end

-- Uploads one FBX and returns its assetId, or nil plus an error message.
function UploadAssets.uploadOne(
	send: Send,
	apiKey: string,
	creator: { [string]: string },
	name: string,
	data: string,
	pollDelay: number
): (string?, string?)
	local requestJson = serde.encode("json", {
		assetType = "Model",
		displayName = name,
		description = name,
		creationContext = { creator = creator },
	})
	local boundary = "----noclip" .. string.sub(sha256(data), 1, 16)
	local created = send({
		url = BASE .. "/assets/v1/assets",
		method = "POST",
		headers = {
			["x-api-key"] = apiKey,
			["Content-Type"] = "multipart/form-data; boundary=" .. boundary,
		},
		body = multipart(boundary, requestJson, name .. ".fbx", data),
	})
	if not created.ok then
		return nil, "create failed " .. created.statusCode .. ": " .. created.body
	end
	local operation = serde.decode("json", created.body)
	local operationId =
		tostring(operation.operationId or operation.path or ""):gsub("^operations/", "")
	for _ = 1, 30 do
		local polled = send({
			url = BASE .. "/assets/v1/operations/" .. operationId,
			method = "GET",
			headers = { ["x-api-key"] = apiKey },
			body = "",
		})
		if not polled.ok then
			return nil, "poll failed " .. polled.statusCode .. ": " .. polled.body
		end
		local state = serde.decode("json", polled.body)
		if state.done then
			if state.error then
				return nil, "operation error: " .. serde.encode("json", state.error)
			end
			return tostring(state.response.assetId), nil
		end
		if pollDelay > 0 then
			task.wait(pollDelay)
		end
	end
	return nil, "operation timed out"
end

-- Uploads every eligible module. `readExport` returns the FBX bytes or nil when absent.
function UploadAssets.run(
	catalog: any,
	bindings: any,
	readExport: (string) -> string?,
	send: Send,
	apiKey: string,
	creator: { [string]: string },
	now: string,
	pollDelay: number
): ({ string }, { string })
	local log, errors = {}, {}
	for _, module in ipairs(catalog.modules) do
		if module.status ~= "modelled" and module.status ~= "uploaded" then
			continue
		end
		local data = readExport(module.id)
		if data == nil then
			table.insert(log, module.id .. ": no export, skipped")
			continue
		end
		local hash = sha256(data)
		local bound = bindings[module.id]
		if bound ~= nil and bound.sha256 == hash then
			table.insert(log, module.id .. ": unchanged, skipped")
			continue
		end
		local assetId, err =
			UploadAssets.uploadOne(send, apiKey, creator, module.id, data, pollDelay)
		if assetId == nil then
			table.insert(errors, module.id .. ": " .. tostring(err))
		else
			bindings[module.id] = { assetId = assetId, uploaded = now, sha256 = hash }
			module.status = "uploaded"
			table.insert(log, module.id .. ": uploaded as " .. assetId)
		end
	end
	return log, errors
end

-- Sets only the "status" line of the named module in the raw catalog text, so the rest of
-- the file keeps its formatting. Returns nil when the module or its status line is missing.
function UploadAssets.patchStatus(text: string, id: string, status: string): string?
	local _, idEnd = string.find(text, '"id": "' .. id .. '"', 1, true)
	if idEnd == nil then
		return nil
	end
	local s, e, head = string.find(text, '("status": ")[^"]*"', idEnd + 1)
	if s == nil then
		return nil
	end
	return string.sub(text, 1, s - 1) .. head .. status .. '"' .. string.sub(text, e + 1)
end

local function selftest()
	local calls = 0
	local function stub(request: Request): Response
		calls += 1
		if request.method == "POST" then
			return { ok = true, statusCode = 200, body = '{"operationId":"op1"}' }
		end
		return {
			ok = true,
			statusCode = 200,
			body = '{"done":true,"response":{"assetId":"12345"}}',
		}
	end
	local catalog = { modules = { { id = "m", status = "modelled" } } }
	local bindings: any = {}
	local read = function(_: string): string?
		return "fbxbytes"
	end
	local _, errors = UploadAssets.run(catalog, bindings, read, stub, "k", { userId = "1" }, "t", 0)
	assert(#errors == 0 and bindings.m.assetId == "12345", "upload should record binding")
	assert(catalog.modules[1].status == "uploaded", "status should become uploaded")
	local before = calls
	UploadAssets.run(catalog, bindings, read, stub, "k", { userId = "1" }, "t", 0)
	assert(calls == before, "unchanged sha256 must skip")
	local raw = '{ "modules": [\n  { "id": "m", "status": "modelled", "tris": 12 }\n] }\n'
	local patched = UploadAssets.patchStatus(raw, "m", "uploaded")
	assert(patched == raw:gsub("modelled", "uploaded"), "patchStatus must touch only status")
	print("UploadAssets selftest ok")
end

local function main()
	if table.find(process.args, "--selftest") then
		selftest()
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
		defaultSend,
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

if not _G.UPLOAD_ASSETS_LIBRARY then
	main()
end

return UploadAssets
