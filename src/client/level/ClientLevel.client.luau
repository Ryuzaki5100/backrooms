--!strict

-- Client half of the level runtime (ADR 0033 D78, D79). It decodes and validates
-- the lighting profile and the per-zone profiles the server publishes, finds the
-- zone under the camera (about 4 Hz) with Zones.at on the same world inputs the
-- server used (level id -> config, seed from NoclipActiveSeed; both pure), and
-- tweens Lighting to that zone's profile over ~1.5 s when the zone changes.
--
-- Logged lines (all prefixed "[noclip]"):
--   lighting profile <levelId>            the default profile decoded and valid
--   lighting zones <id>, <id>             the zone profiles decoded and valid
--   zone <id> (<title>)                   the camera entered a zone (also the first)
--
-- The Sky is never created, changed or removed here.

local HttpService = game:GetService("HttpService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Procgen = ReplicatedStorage:WaitForChild("Procgen")
local lighting =
	require(Procgen:WaitForChild("level"):WaitForChild("systems"):WaitForChild("lighting")) :: any
local Zones = require(Procgen:WaitForChild("level"):WaitForChild("Zones")) :: any
local Config = require(Procgen:WaitForChild("Config")) :: any
local Strategy = require(Procgen:WaitForChild("Strategy")) :: any

local ATTRIBUTE: string = lighting.ATTRIBUTE
local ZONES_ATTRIBUTE: string = lighting.ZONES_ATTRIBUTE
local TWEEN_SECONDS = 1.5
local POLL_SECONDS = 0.25

local function decode(raw: any, what: string): any
	if type(raw) ~= "string" then
		return nil
	end
	local ok, decoded = pcall(function()
		return HttpService:JSONDecode(raw)
	end)
	if not ok or type(decoded) ~= "table" then
		warn(`[noclip] {what} is not valid JSON`)
		return nil
	end
	return decoded
end

local function onProfile()
	local decoded = decode(workspace:GetAttribute(ATTRIBUTE), "lighting profile")
	if decoded == nil then
		return
	end
	local problems: { string } = lighting.validate(decoded)
	if #problems > 0 then
		warn("[noclip] lighting profile rejected: " .. table.concat(problems, "; "))
		return
	end
	local levelId = workspace:GetAttribute("NoclipLevelId")
	print(string.format("[noclip] lighting profile %s", tostring(levelId)))
end

-- Zone blending ------------------------------------------------------------------

local profiles: { [string]: any } = {}
local make: any = nil
local config: any = nil
local currentZone: string? = nil
local activeTweens: { Tween } = {}

local function color(hex: string): Color3
	return (Color3 :: any).fromHex(hex)
end

local function tweenTo(instance: Instance, goal: { [string]: any }, seconds: number)
	if seconds <= 0 then
		for property, value in pairs(goal) do
			(instance :: any)[property] = value
		end
		return
	end
	local tween = TweenService:Create(instance, TweenInfo.new(seconds), goal)
	table.insert(activeTweens, tween)
	tween:Play()
end

-- Eases the shared Lighting properties and the three Noclip effects toward a
-- profile. Effects the profile does not describe are left alone, and nothing is
-- created or removed here (the server owns that), so the Sky is never involved.
local function blendTo(profile: any, seconds: number)
	for _, tween in ipairs(activeTweens) do
		tween:Cancel()
	end
	table.clear(activeTweens)

	tweenTo(Lighting, {
		ClockTime = profile.clockTime,
		Brightness = profile.brightness,
		Ambient = color(profile.ambient),
		OutdoorAmbient = color(profile.outdoorAmbient),
		FogStart = profile.fogStart,
		FogEnd = profile.fogEnd,
		FogColor = color(profile.fogColor),
		ExposureCompensation = profile.exposure,
		EnvironmentDiffuseScale = profile.environmentDiffuseScale,
		EnvironmentSpecularScale = profile.environmentSpecularScale,
	}, seconds)
	Lighting.GlobalShadows = profile.globalShadows

	local bloom = Lighting:FindFirstChild("NoclipBloom")
	if bloom ~= nil and bloom:IsA("BloomEffect") and profile.bloom > 0 then
		tweenTo(bloom, { Intensity = profile.bloom }, seconds)
	end
	local atmosphere = Lighting:FindFirstChild("NoclipAtmosphere")
	local a = profile.atmosphere
	if atmosphere ~= nil and atmosphere:IsA("Atmosphere") and a ~= nil then
		tweenTo(atmosphere, {
			Density = a.density,
			Offset = a.offset,
			Color = color(a.color),
			Decay = color(a.decay),
			Glare = a.glare,
			Haze = a.haze,
		}, seconds)
	end
	local correction = Lighting:FindFirstChild("NoclipColorCorrection")
	local c = profile.colorCorrection
	if correction ~= nil and correction:IsA("ColorCorrectionEffect") and c ~= nil then
		tweenTo(correction, {
			Brightness = c.brightness,
			Contrast = c.contrast,
			Saturation = c.saturation,
			TintColor = color(c.tintColor),
		}, seconds)
	end
end

local function titleOf(zoneId: string): string
	local zones = config.zones
	if type(zones) == "table" and type(zones.types) == "table" then
		for _, entry in ipairs(zones.types) do
			if entry.id == zoneId then
				return entry.title
			end
		end
	end
	return zoneId
end

local function onZones()
	local decoded = decode(workspace:GetAttribute(ZONES_ATTRIBUTE), "lighting zones")
	if decoded == nil then
		return
	end
	local ids: { string } = {}
	for id, profile in pairs(decoded) do
		local problems: { string } = lighting.validate(profile)
		if #problems > 0 then
			warn(`[noclip] lighting zone {id} rejected: {table.concat(problems, "; ")}`)
			return
		end
		table.insert(ids, id)
	end
	table.sort(ids)
	profiles = decoded
	print("[noclip] lighting zones " .. table.concat(ids, ", "))
	-- A new profile set re-evaluates the zone under the camera.
	currentZone = nil
end

-- Same make inputs as the server: the level config by id, and the seed it chose.
local function ensureMake(): boolean
	if make ~= nil then
		return true
	end
	local levelId = workspace:GetAttribute("NoclipLevelId")
	local seed = workspace:GetAttribute("NoclipActiveSeed")
	if type(levelId) ~= "string" or type(seed) ~= "number" then
		return false
	end
	local moduleName = string.gsub(levelId, "^%l", string.upper)
	moduleName = string.gsub(moduleName, "[^%w]", "_")
	local module = ReplicatedStorage:FindFirstChild("Config")
	local levels = if module ~= nil then module:FindFirstChild("levels") else nil
	local levelModule = if levels ~= nil then levels:FindFirstChild(moduleName) else nil
	if levelModule == nil or not levelModule:IsA("ModuleScript") then
		return false
	end
	local ok, built = pcall(function()
		local loaded = Config.load(require(levelModule :: ModuleScript) :: any)
		return { config = loaded, make = Strategy.build(loaded, seed) }
	end)
	if not ok then
		warn("[noclip] client zone field unavailable: " .. tostring(built))
		return false
	end
	config = (built :: any).config
	make = (built :: any).make
	return true
end

local function checkZone()
	local camera = workspace.CurrentCamera
	if camera == nil or next(profiles) == nil or not ensureMake() then
		return
	end
	local position = camera.CFrame.Position
	local gx = math.floor(position.X / make.cell)
	local gz = math.floor(position.Z / make.cell)
	local zoneId: string = Zones.at(make, gx, gz)
	if zoneId == currentZone then
		return
	end
	local first = currentZone == nil
	currentZone = zoneId
	print(string.format("[noclip] zone %s (%s)", zoneId, titleOf(zoneId)))
	local profile = profiles[zoneId]
	if profile ~= nil then
		blendTo(profile, if first then 0 else TWEEN_SECONDS)
	end
end

workspace:GetAttributeChangedSignal(ATTRIBUTE):Connect(onProfile)
workspace:GetAttributeChangedSignal(ZONES_ATTRIBUTE):Connect(onZones)
onProfile()
onZones()

local sincePoll = POLL_SECONDS
RunService.Heartbeat:Connect(function(dt: number)
	sincePoll += dt
	if sincePoll < POLL_SECONDS then
		return
	end
	sincePoll = 0
	checkZone()
end)
