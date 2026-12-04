--!strict

-- Pure per-frame camcorder parameters from time, a seed and a config table.
-- No Roblox APIs: the Lune suite runs it directly.

local CamcorderFX = {}

export type Params = {
	vignetteAlpha: number,
	grainAlpha: number,
	grainOffsetX: number,
	grainOffsetY: number,
	scanlineAlpha: number,
	exposure: number,
	burstAlpha: number,
	bandAlpha: number,
	bandY: number,
}

local function hash(a: number, b: number): number
	local h = (a * 374761393 + b * 668265263) % 4294967296
	h = (bit32.bxor(h, h // 8192) * 1274126177) % 4294967296
	h = bit32.bxor(h, h // 65536) % 4294967296
	return h / 4294967296
end

local function clamp01(x: number): number
	return math.max(0, math.min(1, x))
end

-- Burst k starts at (sum of intervals); interval is seeded so it is deterministic.
local function burstStart(config: any, seed: number, k: number, burstScale: number): number
	local b = config.burst
	local mean = b.meanInterval / math.max(burstScale, 0.01)
	local min = b.minInterval / math.max(burstScale, 0.01)
	return k * mean + (hash(seed, k) - 0.5) * (mean - min)
end

function CamcorderFX.burstAlpha(
	config: any,
	seed: number,
	t: number,
	reducedMotion: boolean?
): number
	local intensity = clamp01(config.intensity)
	if intensity <= 0 then
		return 0
	end
	local scale = if reducedMotion then config.reducedMotionBurstScale else 1
	local b = config.burst
	local mean = b.meanInterval / math.max(scale, 0.01)
	local k = math.floor(t / mean + 0.5)
	for kk = math.max(0, k - 1), k + 1 do
		local start = burstStart(config, seed, kk, scale)
		local age = t - start
		if age >= 0 and age < b.duration then
			local env = math.sin(math.pi * age / b.duration)
			return b.maxAlpha * intensity * env * (0.6 + 0.4 * hash(seed + 7, kk))
		end
	end
	return 0
end

function CamcorderFX.params(config: any, seed: number, t: number, reducedMotion: boolean?): Params
	local intensity = clamp01(config.intensity)
	if intensity <= 0 then
		return {
			vignetteAlpha = 0,
			grainAlpha = 0,
			grainOffsetX = 0,
			grainOffsetY = 0,
			scanlineAlpha = 0,
			exposure = 0,
			burstAlpha = 0,
			bandAlpha = 0,
			bandY = 0,
		}
	end
	local frame = math.floor(t * config.grainFps)
	local bandPhase = (t * config.trackingBand.speed + hash(seed, 99)) % 1
	local burst = CamcorderFX.burstAlpha(config, seed, t, reducedMotion)
	return {
		vignetteAlpha = config.vignetteAlpha * intensity,
		grainAlpha = config.grainAlpha * intensity,
		grainOffsetX = hash(seed, frame * 2),
		grainOffsetY = hash(seed, frame * 2 + 1),
		scanlineAlpha = config.scanlineAlpha * intensity,
		exposure = math.sin(t * 0.7 + seed) * config.exposureBreath * intensity,
		burstAlpha = burst,
		-- the band only shows during a burst, so it stays rare
		bandAlpha = if burst > 0 then config.trackingBand.alpha * intensity else 0,
		bandY = bandPhase,
	}
end

return CamcorderFX
