--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer

print(string.format("[noclip] client ok - %s", player.Name))

local INVOKE_TIMEOUT = 10
local MAX_TRIES = 5
local RETRY_DELAY = 1

type BootState = { name: string, version: string, levelId: (string | number)?, seed: number? }

-- Invoke without ever blocking this thread forever: the call runs in a spawned thread and
-- we poll for its result until the deadline.
local function invokeOnce(remote: RemoteFunction): any?
	local done = false
	local result: any = nil
	task.spawn(function()
		local ok, value = pcall(function()
			return remote:InvokeServer()
		end)
		if ok then
			result = value
		end
		done = true
	end)
	local deadline = os.clock() + INVOKE_TIMEOUT
	while not done and os.clock() < deadline do
		task.wait(0.1)
	end
	return result
end

local function validate(value: any): BootState?
	if type(value) ~= "table" then
		return nil
	end
	if type(value.name) ~= "string" or type(value.version) ~= "string" then
		return nil
	end
	local levelId = value.levelId
	if levelId ~= nil and type(levelId) ~= "string" and type(levelId) ~= "number" then
		return nil
	end
	if value.seed ~= nil and type(value.seed) ~= "number" then
		return nil
	end
	return value :: BootState
end

task.spawn(function()
	local remote = ReplicatedStorage:WaitForChild("NoclipBootState", INVOKE_TIMEOUT)
	if remote == nil or not remote:IsA("RemoteFunction") then
		warn("[noclip] NoclipBootState not available; giving up")
		return
	end

	local state: BootState? = nil
	for attempt = 1, MAX_TRIES do
		state = validate(invokeOnce(remote))
		if state == nil then
			warn("[noclip] NoclipBootState returned no usable reply (timeout or bad shape)")
			return
		end
		if state.levelId ~= nil and state.seed ~= nil then
			break
		end
		if attempt < MAX_TRIES then
			task.wait(RETRY_DELAY)
		end
	end

	local s = state :: BootState
	print(
		string.format(
			"[noclip] client sees %s v%s level %s seed %s",
			s.name,
			s.version,
			if s.levelId ~= nil then tostring(s.levelId) else "?",
			if s.seed ~= nil then tostring(s.seed) else "?"
		)
	)
end)
