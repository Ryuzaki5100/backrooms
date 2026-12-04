--!strict

local H = require("../harness")
local FX = require("../../src/client/camcorder/CamcorderFX")

local function cfg(intensity: number): any
	return {
		intensity = intensity,
		reducedMotionBurstScale = 0.25,
		vignetteAlpha = 0.55,
		grainAlpha = 0.10,
		grainFps = 24,
		scanlineAlpha = 0.07,
		exposureBreath = 0.025,
		burst = { meanInterval = 15, minInterval = 6, duration = 0.18, maxAlpha = 0.13 },
		trackingBand = { alpha = 0.08, height = 0.012, speed = 0.08 },
	}
end

H.test("camcorder: params are deterministic for a seed and time", function()
	local a = FX.params(cfg(1), 42, 12.34)
	local b = FX.params(cfg(1), 42, 12.34)
	for k, v in pairs(a) do
		H.eq((b :: any)[k], v, k)
	end
end)

H.test("camcorder: intensity 0 is fully off", function()
	for t = 0, 300, 0.5 do
		local p = FX.params(cfg(0), 7, t)
		for k, v in pairs(p) do
			H.eq(v, 0, k)
		end
	end
end)

H.test("camcorder: bursts are rare, short and faint", function()
	local config = cfg(1)
	local active, total, peak = 0, 0, 0
	for i = 0, 36000 do -- 600 s at 60 Hz
		local a = FX.burstAlpha(config, 3, i / 60)
		total += 1
		if a > 0 then
			active += 1
		end
		peak = math.max(peak, a)
	end
	H.ok(peak <= config.burst.maxAlpha, "peak within maxAlpha")
	H.ok(active > 0, "at least one burst in 10 minutes")
	H.ok(active / total < 0.03, "bursts cover under 3% of time")
end)

H.test("camcorder: reduced motion has fewer bursts", function()
	local config = cfg(1)
	local normal, reduced = 0, 0
	for i = 0, 72000 do
		local t = i / 60
		if FX.burstAlpha(config, 3, t) > 0 then
			normal += 1
		end
		if FX.burstAlpha(config, 3, t, true) > 0 then
			reduced += 1
		end
	end
	H.ok(reduced < normal, "reduced motion bursts less")
end)

H.test("camcorder: static layers stay faint", function()
	local p = FX.params(cfg(1), 1, 5)
	H.ok(p.grainAlpha <= 0.1 and p.vignetteAlpha <= 0.6, "faint layers")
end)
