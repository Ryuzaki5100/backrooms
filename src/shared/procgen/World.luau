--!strict

-- World shape: size tiers, wrap arithmetic, chunk addressing (ADR 0026).
--
-- Every number here is derived from config. A level picks a tier and a chunk
-- size; the world size in chunks follows from "how long should one lap take at
-- walk speed", which is the only definition of "enormous" that means anything.
--
-- `boundaryMode = "infinite"` (ADR 0038): chunk coordinates are unbounded
-- logical integers, negatives included, used exactly as given. Nothing is
-- wrapped and `distance` is plain Euclidean. `chunks` then only sizes the
-- analysis window and the lap-time maths, never the content.
--
-- Pure: no Roblox APIs.

local Hash = if script ~= nil then require(script.Parent.Hash) else require("./Hash")

local World = {}

export type Size = {
	tier: string,
	chunks: number,
	chunkSize: number,
	studs: number,
}

-- Target lap time per tier, in seconds. `endless` has no finite size; with
-- `boundaryMode = "infinite"` it resolves to a small analysis window.
local TARGET_SECONDS = {
	tiny = 60,
	small = 180,
	medium = 600,
	large = 1800,
	vast = 7200,
}

-- Chunks per axis of the analysis window of an `endless` infinite world.
local ENDLESS_WINDOW_CHUNKS = 4

-- Super-chunk edge in chunks when `world.superChunkChunks` is absent (ADR 0038 §4).
World.DEFAULT_SUPER_CHUNK = 8

local TIERS = { "tiny", "small", "medium", "large", "vast", "endless" }

function World.isTier(name: string): boolean
	for _, tier in ipairs(TIERS) do
		if tier == name then
			return true
		end
	end
	return false
end

function World.tiers(): { string }
	return table.clone(TIERS)
end

-- Resolve the configured world into studs and chunks.
function World.resolve(config: any): Size
	local world = config.world or {}
	local cell = (config.strategy and config.strategy.params and config.strategy.params.cell)
		or world.cell
		or 16
	local chunkCells = world.chunkCells or 18
	local chunkSize = cell * chunkCells
	local walkSpeed = world.walkSpeed or 16
	local tier = world.sizeTier or "medium"

	local chunks = world.worldSizeChunks
	if chunks == nil then
		local seconds = TARGET_SECONDS[tier]
		if seconds == nil and world.boundaryMode == "infinite" then
			chunks = ENDLESS_WINDOW_CHUNKS
		elseif seconds == nil then
			-- `endless` is unbounded by definition; a boundary mode that wraps
			-- still needs a finite period, so require an explicit override.
			error(
				"World.resolve: sizeTier 'endless' needs boundaryMode 'infinite' or worldSizeChunks",
				2
			)
		else
			chunks = math.max(3, math.ceil(walkSpeed * seconds / chunkSize))
		end
	end
	if chunks < 3 then
		error("World.resolve: worldSizeChunks must be at least 3", 2)
	end

	return {
		tier = tier,
		chunks = chunks,
		chunkSize = chunkSize,
		studs = chunks * chunkSize,
	}
end

function World.wrap(value: number, period: number): number
	return ((value % period) + period) % period
end

function World.isInfinite(config: any): boolean
	return config.world ~= nil and config.world.boundaryMode == "infinite"
end

-- Minimum toroidal distance between two points. On a wrapped world x = 0 and
-- x = W - 1 are neighbours, so every spatial rule must use this, not subtraction.
-- Without a period (an infinite world) it is the plain Euclidean distance.
function World.distance(ax: number, az: number, bx: number, bz: number, period: number?): number
	local dx = math.abs(ax - bx)
	local dz = math.abs(az - bz)
	if period ~= nil and period > 0 then
		dx = math.min(dx, period - dx)
		dz = math.min(dz, period - dz)
	end
	return math.sqrt(dx * dx + dz * dz)
end

-- Super-chunks (ADR 0038 §4) ----------------------------------------------------

-- Edge of a super-chunk in chunks; N from `world.superChunkChunks`.
function World.superChunkSize(config: any): number
	local world = config.world or {}
	return world.superChunkChunks or World.DEFAULT_SUPER_CHUNK
end

-- Super-chunk coordinate containing a chunk coordinate (floored, so -1 is -1).
function World.superChunkOf(chunk: number, n: number): number
	return math.floor(chunk / n)
end

-- The one anchor chunk of super-chunk (sx, sz): a pure function of (seed, sx, sz,
-- n), exact for unbounded and negative coordinates. This is the guaranteed-exit
-- slot; it carries no geometry yet (exits are M22).
function World.superChunkAnchor(seed: number, sx: number, sz: number, n: number): (number, number)
	local ox = Hash.coord(seed, "anchor:x", sx, sz) % n
	local oz = Hash.coord(seed, "anchor:z", sx, sz) % n
	return sx * n + ox, sz * n + oz
end

function World.isAnchor(seed: number, cx: number, cz: number, n: number): boolean
	local ax, az =
		World.superChunkAnchor(seed, World.superChunkOf(cx, n), World.superChunkOf(cz, n), n)
	return ax == cx and az == cz
end

function World.chunkOf(cell: number, chunkCells: number): number
	return math.floor(cell / chunkCells)
end

-- Canonical cell coordinate for a wrapped world.
function World.wrapCell(value: number, chunks: number, chunkCells: number): number
	return World.wrap(value, chunks * chunkCells)
end

-- Crossing time in seconds for one lap and for the diagonal.
function World.crossing(world: Size, walkSpeed: number?): (number, number)
	local speed = walkSpeed or 16
	local lap = world.studs / speed
	return lap, lap * math.sqrt(2)
end

-- Radius required so the streaming boundary is never inside the visible range,
-- and the parts that costs at a given per-chunk part count.
function World.requiredRadius(visibleStuds: number, chunkSize: number): number
	return math.ceil(visibleStuds / chunkSize) + 1
end

function World.loadedChunks(radius: number): number
	return (radius * 2 + 1) ^ 2
end

return World
