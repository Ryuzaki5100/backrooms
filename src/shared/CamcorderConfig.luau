--!strict

-- Camcorder presentation (ADR 0042): every intensity in one place. `intensity`
-- is the master 0..1 (0 = fully off); the other values are the look at 1.
-- Asset ids are the uploaded assets/ui/camcorder/*.png (Image ids, not Decal ids); an
-- empty id falls back to gradient/frame stand-ins (no grain/scanline texture).
return {
	intensity = 1,
	reducedMotionBurstScale = 0.25,

	-- Screen-space effects (own instances; the level's NoclipBloom etc. are untouched).
	colorCorrection = {
		brightness = 0.02,
		contrast = -0.04,
		saturation = -0.12,
		tint = { 1, 0.97, 0.9 },
	},
	blurSize = 1.5,
	bloom = { intensity = 0.25, size = 14, threshold = 1.1 },

	-- Overlay layers (alpha = ImageTransparency complement at intensity 1).
	vignetteAlpha = 0.45,
	grainAlpha = 0.06,
	grainFps = 24,
	scanlineAlpha = 0.04,
	exposureBreath = 0.015, -- +- brightness, slow

	-- Static bursts: rare, short, faint.
	burst = { meanInterval = 25, minInterval = 8, duration = 0.18, maxAlpha = 0.09 },
	trackingBand = { alpha = 0.05, height = 0.012, speed = 0.08 },

	-- Optional extras, off by default.
	recOverlay = false,
	chromaticFringe = false,

	assets = {
		vignette = "rbxassetid://133120868125230",
		grain = "rbxassetid://74157289949022",
		scanlines = "rbxassetid://136478685350143",
		static = "rbxassetid://111009492462231",
	},
}
