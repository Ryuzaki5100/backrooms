--!strict

-- Whole-game camcorder look (ADR 0042). Owns its own Camcorder* effects and a
-- ScreenGui; never touches the level's NoclipBloom / NoclipColorCorrection /
-- NoclipAtmosphere. All numbers live in CamcorderConfig; FX math in CamcorderFX.

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserGameSettings = UserSettings():GetService("UserGameSettings")

local config = require(ReplicatedStorage:WaitForChild("CamcorderConfig")) :: any
local CamcorderFX = require(script.Parent:WaitForChild("CamcorderFX")) :: any

if config.intensity <= 0 then
	return
end

local function img(id: string): string
	return id
end

local cc = Instance.new("ColorCorrectionEffect")
cc.Name = "CamcorderColorCorrection"
cc.Brightness = config.colorCorrection.brightness
cc.Contrast = config.colorCorrection.contrast
cc.Saturation = config.colorCorrection.saturation * config.intensity
local tint = config.colorCorrection.tint
cc.TintColor = Color3.new(1, 1, 1):Lerp(Color3.new(tint[1], tint[2], tint[3]), config.intensity)
cc.Parent = Lighting

local blur = Instance.new("BlurEffect")
blur.Name = "CamcorderBlur"
blur.Size = config.blurSize * config.intensity
blur.Parent = Lighting

local bloom = Instance.new("BloomEffect")
bloom.Name = "CamcorderBloom"
bloom.Intensity = config.bloom.intensity * config.intensity
bloom.Size = config.bloom.size
bloom.Threshold = config.bloom.threshold
bloom.Parent = Lighting

local gui = Instance.new("ScreenGui")
gui.Name = "CamcorderGui"
gui.IgnoreGuiInset = true
gui.DisplayOrder = 1000
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

local function layer(name: string, assetId: string): ImageLabel
	local l = Instance.new("ImageLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.Size = UDim2.fromScale(1, 1)
	l.Image = img(assetId)
	l.ImageTransparency = 1
	l.Active = false
	l.Parent = gui
	return l
end

local vignette = layer("Vignette", config.assets.vignette)
local grain = layer("Grain", config.assets.grain)
grain.ScaleType = Enum.ScaleType.Tile
grain.TileSize = UDim2.fromOffset(128, 128)
local scan = layer("Scanlines", config.assets.scanlines)
scan.ScaleType = Enum.ScaleType.Tile
scan.TileSize = UDim2.fromOffset(4, 4)
local static = layer("Static", config.assets.static)
static.ScaleType = Enum.ScaleType.Tile
static.TileSize = UDim2.fromOffset(128, 128)

local band = Instance.new("Frame")
band.Name = "TrackingBand"
band.BorderSizePixel = 0
band.BackgroundColor3 = Color3.new(1, 1, 1)
band.BackgroundTransparency = 1
band.Size = UDim2.fromScale(1, config.trackingBand.height)
band.Parent = gui

-- Without a vignette asset, fall back to a plain dark gradient frame at the edges.
if config.assets.vignette == "" then
	vignette.Visible = false
	local edge = Instance.new("Frame")
	edge.Name = "VignetteFallback"
	edge.Size = UDim2.fromScale(1, 1)
	edge.BackgroundColor3 = Color3.new(0, 0, 0)
	edge.BackgroundTransparency = 1
	edge.BorderSizePixel = 0
	local g = Instance.new("UIGradient")
	g.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.3, 1),
		NumberSequenceKeypoint.new(0.7, 1),
		NumberSequenceKeypoint.new(1, 0),
	})
	g.Parent = edge
	edge.Parent = gui
end

if config.recOverlay then
	local rec = Instance.new("TextLabel")
	rec.Name = "Rec"
	rec.BackgroundTransparency = 1
	rec.Position = UDim2.fromOffset(24, 20)
	rec.Size = UDim2.fromOffset(120, 24)
	rec.Font = Enum.Font.Code
	rec.TextSize = 20
	rec.TextColor3 = Color3.fromRGB(235, 235, 235)
	rec.TextXAlignment = Enum.TextXAlignment.Left
	rec.Text = "● REC"
	rec.Parent = gui
end

gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

local seed = math.floor(os.clock() * 1000) % 100000
local start = os.clock()

local function reduced(): boolean
	local ok, value = pcall(function()
		return (UserGameSettings :: any).ReducedMotion
	end)
	return ok and value == true
end

RunService.RenderStepped:Connect(function()
	local t = os.clock() - start
	local p = CamcorderFX.params(config, seed, t, reduced())
	vignette.ImageTransparency = 1 - p.vignetteAlpha
	grain.ImageTransparency = 1 - p.grainAlpha
	grain.TileSize = UDim2.fromOffset(128, 128)
	grain.Position = UDim2.fromOffset(-p.grainOffsetX * 128, -p.grainOffsetY * 128)
	grain.Size = UDim2.new(1, 128, 1, 128)
	scan.ImageTransparency = 1 - p.scanlineAlpha
	static.ImageTransparency = 1 - p.burstAlpha
	band.BackgroundTransparency = 1 - p.bandAlpha
	band.Position = UDim2.fromScale(0, p.bandY)
	cc.Brightness = config.colorCorrection.brightness + p.exposure
end)
