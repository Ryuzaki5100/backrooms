--!strict

-- Lighting system (task 0029): profile resolver defaults, validation, Level 0.

local H = require("../harness")
local lighting = require("../../src/shared/procgen/level/systems/lighting") :: any
local Level0 = require("../../src/config/levels/Level_0")

local function has(problems: { string }, needle: string): boolean
	for _, message in ipairs(problems) do
		if string.find(message, needle, 1, true) ~= nil then
			return true
		end
	end
	return false
end

H.test("lighting: resolve fills defaults for missing keys", function()
	local p = lighting.resolve({ clockTime = 9 })
	H.eq(p.clockTime, 9)
	H.eq(p.brightness, 2)
	H.eq(p.ambient, "#000000")
	H.eq(p.outdoorAmbient, "#000000", "follows ambient")
	H.eq(p.fogStart, 0)
	H.eq(p.fogEnd, 100000)
	H.eq(p.fogColor, "#000000", "follows ambient")
	H.eq(p.exposure, 0)
	H.eq(p.globalShadows, true)
	H.eq(p.environmentDiffuseScale, 0)
	H.eq(p.environmentSpecularScale, 0)
	H.eq(p.bloom, 0)
	H.eq(p.atmosphere, nil)
	H.eq(p.colorCorrection, nil)
end)

H.test("lighting: nested groups resolve with defaults", function()
	local p = lighting.resolve({
		clockTime = 1,
		ambient = "#102030",
		atmosphere = { density = 0.5 },
		colorCorrection = { saturation = -0.2 },
	})
	H.eq(p.outdoorAmbient, "#102030")
	H.eq(p.atmosphere.density, 0.5)
	H.eq(p.atmosphere.haze, 0)
	H.eq(p.atmosphere.color, "#c7c7c7")
	H.eq(p.colorCorrection.saturation, -0.2)
	H.eq(p.colorCorrection.tintColor, "#ffffff")
end)

H.test("lighting: Level 0 resolves to its declared values", function()
	local p = lighting.resolve(Level0.lighting)
	H.eq(p.clockTime, 13)
	H.eq(p.brightness, 1.5)
	H.eq(p.fogStart, 120)
	H.eq(p.fogEnd, 420)
	H.eq(p.bloom, 0.25)
	H.eq(p.exposure, -0.65)
	H.eq(p.ambient, "#47432f")
	H.eq(p.outdoorAmbient, "#47432f")
	H.eq(p.colorCorrection.contrast, 0.17)
	H.eq(p.colorCorrection.saturation, -0.07)
	H.eq(p.fogColor, "#3a3620")
	H.ok(p.atmosphere ~= nil and p.atmosphere.haze == 0.5, "fluorescent haze atmosphere")
	H.ok(p.colorCorrection ~= nil and p.colorCorrection.tintColor == "#fff6d6", "warm tint")
	H.eq(#lighting.validate(Level0.lighting), 0)
	print(
		string.format(
			"  [lighting] Level 0: clock %s bright %s ambient %s outdoor %s fog %s..%s %s exp %s shadows %s diff %s spec %s bloom %s",
			p.clockTime,
			p.brightness,
			p.ambient,
			p.outdoorAmbient,
			p.fogStart,
			p.fogEnd,
			p.fogColor,
			p.exposure,
			tostring(p.globalShadows),
			p.environmentDiffuseScale,
			p.environmentSpecularScale,
			p.bloom
		)
	)
end)

H.test("lighting: validation reports bad hex, ranges, types and fog order", function()
	H.ok(has(lighting.validate({ clockTime = 12, ambient = "3a3620" }), "lighting.ambient"), "hex")
	H.ok(
		has(lighting.validate({ clockTime = 12, fogColor = "#12345" }), "lighting.fogColor"),
		"hex"
	)
	H.ok(has(lighting.validate({ clockTime = 25 }), "lighting.clockTime"), "range")
	H.ok(has(lighting.validate({ clockTime = 1, bloom = 3 }), "lighting.bloom"), "range")
	H.ok(has(lighting.validate({ clockTime = "noon" }), "expected a number"), "type")
	H.ok(has(lighting.validate({ clockTime = 1, globalShadows = 1 }), "globalShadows"), "bool")
	H.ok(has(lighting.validate("dusk"), "lighting: expected a table"), "section type")
	H.ok(
		has(lighting.validate({ clockTime = 1, fogStart = 90, fogEnd = 80 }), "fogStart"),
		"fogStart >= fogEnd"
	)
	H.ok(
		has(
			lighting.validate({ clockTime = 1, atmosphere = { color = "red" } }),
			"atmosphere.color"
		),
		"nested hex"
	)
	H.eq(#lighting.validate({ clockTime = 1, fogStart = 10, fogEnd = 80 }), 0, "valid fog")
end)

local function fakeInstance(className: string, name: string): any
	local inst: any = { ClassName = className, Name = name, destroyed = false }
	function inst:Destroy()
		self.destroyed = true
	end
	function inst:FindFirstChild(childName: string): any
		for _, c in ipairs(self.kids or {}) do
			if c.Name == childName and not c.destroyed then
				return c
			end
		end
		return nil
	end
	return inst
end

H.test("lighting: sweep removes stray effects, keeps Noclip*/Camcorder*/Sky", function()
	local service = fakeInstance("Lighting", "Lighting")
	local kids = {
		fakeInstance("Atmosphere", "Atmosphere"),
		fakeInstance("BloomEffect", "Bloom"),
		fakeInstance("ColorCorrectionEffect", "ColorCorrection"),
		fakeInstance("ColorGradingEffect", "ColorGrading"),
		fakeInstance("Sky", "Sky"),
		fakeInstance("Atmosphere", "NoclipAtmosphere"),
		fakeInstance("BlurEffect", "CamcorderBlur"),
	}
	service.kids = kids
	function service:GetChildren()
		local live = {}
		for _, c in ipairs(kids) do
			if not c.destroyed then
				table.insert(live, c)
			end
		end
		return live
	end
	local removed = lighting.sweep(service)
	H.eq(#removed, 4, "four strays removed")
	local left = {}
	for _, c in ipairs(service:GetChildren()) do
		table.insert(left, c.Name)
	end
	H.eq(table.concat(left, ","), "Sky,NoclipAtmosphere,CamcorderBlur")
	H.eq(#lighting.sweep(service), 0, "idempotent")
	H.eq(#lighting.sweep(service, true), 1, "Sky removed only when replaced")
end)
