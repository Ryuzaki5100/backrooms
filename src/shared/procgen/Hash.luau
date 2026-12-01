--!strict

-- FNV-1a 32-bit applied twice with different basis constants, giving a 64-bit
-- fingerprint as 16 hex characters. Also owns `mul32`, because Luau numbers are
-- doubles and there is no native 32-bit multiply.
--
-- No dependencies on purpose: this module is the bottom of the kernel and must
-- be requireable from anywhere.

local Hash = {}

local MOD32 = 4294967296
local FNV_PRIME = 16777619
local BASIS_A = 2166136261
local BASIS_B = 3735928559

-- (a * b) mod 2^32 without losing precision: split into 16-bit halves so every
-- intermediate stays below 2^53.
function Hash.mul32(a: number, b: number): number
	local aLo = a % 65536
	local aHi = (a - aLo) / 65536
	local bLo = b % 65536
	local bHi = (b - bLo) / 65536
	local lo = aLo * bLo
	local mid = (aHi * bLo + aLo * bHi) % 65536
	return (lo + mid * 65536) % MOD32
end

local function fnv1a32(text: string, basis: number): number
	local h = basis
	for i = 1, #text do
		h = bit32.bxor(h, string.byte(text, i))
		h = Hash.mul32(h, FNV_PRIME)
	end
	return h
end

-- Exact decimal text of an integer-valued number. `tostring` is `%.14g`, which
-- switches to scientific notation (and loses digits) from 1e14, so a coordinate
-- near 2^53 would collide with its neighbours. Integers below 1e14 print the
-- same either way, so existing hashes are unchanged.
function Hash.int(value: number): string
	if value % 1 == 0 then
		return string.format("%.0f", value)
	end
	return tostring(value)
end

-- Two 32-bit lanes of an integer, exact for |value| <= 2^53 and for negatives
-- (floored modulo, so -1 is lane 4294967295 / high 4294967295).
function Hash.lanes(value: number): (number, number)
	local lo = value % MOD32
	local hi = math.floor(value / MOD32) % MOD32
	return lo, hi
end

local function finalize(h: number): number
	h = Hash.mul32(bit32.bxor(h, bit32.rshift(h, 16)), 2246822507)
	h = Hash.mul32(bit32.bxor(h, bit32.rshift(h, 13)), 3266489909)
	return bit32.bxor(h, bit32.rshift(h, 16))
end

-- Order-dependent 32-bit hash of (seed, salt, a, b) for unbounded integer
-- coordinates, folded through 32-bit lanes so no float precision is lost.
function Hash.coord(seed: number, salt: string, a: number, b: number): number
	local h = fnv1a32(salt, BASIS_A)
	for _, value in ipairs({ seed, a, b }) do
		local lo, hi = Hash.lanes(value)
		h = Hash.mul32(bit32.bxor(h, lo), FNV_PRIME)
		h = finalize(bit32.bxor(h, hi))
	end
	return h
end

-- Low 32 bits of the fingerprint. Used where a number is needed (seeding).
function Hash.u32(text: string, basis: number?): number
	return fnv1a32(text, basis or BASIS_A)
end

-- 64-bit fingerprint, high half first.
function Hash.of(text: string): string
	return string.format("%08x%08x", fnv1a32(text, BASIS_B), fnv1a32(text, BASIS_A))
end

-- Deterministic string form of a value. Integers only: floats in a plan are a
-- determinism trap, so they are rejected rather than rounded.
function Hash.canonical(value: any): string
	local kind = type(value)
	if kind == "nil" or kind == "boolean" or kind == "string" then
		return kind .. ":" .. tostring(value)
	elseif kind == "number" then
		if value % 1 ~= 0 then
			error("Hash.canonical: non-integer number " .. tostring(value), 2)
		end
		return "n:" .. string.format("%.0f", value)
	elseif kind == "table" then
		local keys = {}
		for key in pairs(value) do
			table.insert(keys, key)
		end
		table.sort(keys, function(a, b)
			return tostring(a) < tostring(b)
		end)
		local parts = {}
		for _, key in ipairs(keys) do
			table.insert(parts, Hash.canonical(key) .. "=" .. Hash.canonical(value[key]))
		end
		return "t{" .. table.concat(parts, ",") .. "}"
	end
	error("Hash.canonical: unsupported type " .. kind, 2)
end

return Hash
