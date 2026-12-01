--!strict

local H = require("../harness")
local Hash = require("../../src/shared/procgen/Hash")

H.test("fnv1a32 of an empty string is the basis constant", function()
	H.eq(Hash.u32(""), 2166136261)
end)

H.test("fingerprint is 16 lowercase hex characters", function()
	local fingerprint = Hash.of("level-0")
	H.eq(#fingerprint, 16, "length")
	H.ok(string.match(fingerprint, "^[0-9a-f]+$") ~= nil, "hex alphabet")
end)

H.test("fingerprint is stable for the same input", function()
	H.eq(Hash.of("level-0|seed"), Hash.of("level-0|seed"))
end)

H.test("fingerprint changes with the input", function()
	H.neq(Hash.of("level-0"), Hash.of("level-1"))
end)

H.test("canonical form ignores table key order", function()
	local a = Hash.canonical({ alpha = 1, beta = 2, gamma = 3 })
	local b = Hash.canonical({ gamma = 3, alpha = 1, beta = 2 })
	H.eq(a, b)
end)

H.test("canonical form distinguishes array order", function()
	H.neq(Hash.canonical({ 1, 2 }), Hash.canonical({ 2, 1 }))
end)

H.test("canonical form rejects floats", function()
	H.throws(function()
		Hash.canonical(1.5)
	end, "float")
end)

H.test("canonical form distinguishes 1 from '1'", function()
	H.neq(Hash.canonical(1), Hash.canonical("1"))
end)

H.test("mul32 is exact at the 32-bit boundary", function()
	H.eq(Hash.mul32(4294967295, 1), 4294967295)
	H.eq(Hash.mul32(4294967295, 2), 4294967294)
	H.eq(Hash.mul32(65536, 65536), 0)
end)

-- Unbounded coordinates (ADR 0038 §3) -------------------------------------------

H.test("lanes are exact at 0, +-1, +-2^20, +-(2^31-1) and 2^53", function()
	local function check(value: number)
		local lo, hi = Hash.lanes(value)
		H.ok(lo >= 0 and lo < 4294967296, "lo lane in range for " .. value)
		H.ok(hi >= 0 and hi < 4294967296, "hi lane in range for " .. value)
		-- Reassemble modulo 2^64 with the high lane signed back.
		local signedHi = if hi >= 2147483648 then hi - 4294967296 else hi
		H.eq(signedHi * 4294967296 + lo, value, "round trip " .. value)
	end
	for _, value in ipairs({
		0,
		1,
		-1,
		2 ^ 20,
		-(2 ^ 20),
		2 ^ 31 - 1,
		-(2 ^ 31 - 1),
		2 ^ 31,
		-(2 ^ 31),
		2 ^ 53,
		-(2 ^ 53),
	}) do
		check(value)
	end
	local lo, hi = Hash.lanes(-1)
	H.eq(lo, 4294967295)
	H.eq(hi, 4294967295)
end)

H.test("int text is exact past 1e14 and unchanged below it", function()
	H.eq(Hash.int(0), "0")
	H.eq(Hash.int(-7), "-7")
	H.eq(Hash.int(2147483647), tostring(2147483647))
	H.eq(Hash.int(99999999999999), tostring(99999999999999))
	H.eq(Hash.int(2 ^ 53), "9007199254740992")
	H.eq(Hash.int(-(2 ^ 53)), "-9007199254740992")
	H.neq(Hash.int(2 ^ 53 - 1), Hash.int(2 ^ 53 - 2), "neighbours stay distinct")
end)

H.test("coord hash is stable and separates neighbouring large coordinates", function()
	local values = { 0, 1, -1, 2 ^ 20, -(2 ^ 20), 2 ^ 31 - 1, -(2 ^ 31 - 1), 2 ^ 31, 2 ^ 53 - 1 }
	local seen: { [number]: string } = {}
	for _, a in ipairs(values) do
		for _, b in ipairs(values) do
			local h = Hash.coord(42, "t", a, b)
			H.eq(h, Hash.coord(42, "t", a, b), "stable")
			H.ok(h >= 0 and h < 4294967296, "32-bit result")
			local label = a .. "," .. b
			H.ok(seen[h] == nil, "collision between " .. label .. " and " .. tostring(seen[h]))
			seen[h] = label
		end
	end
	H.neq(Hash.coord(42, "t", 5, 6), Hash.coord(42, "t", 6, 5), "order matters")
	H.neq(Hash.coord(42, "t", 5, 6), Hash.coord(43, "t", 5, 6), "seed matters")
	H.neq(Hash.coord(42, "t", 5, 6), Hash.coord(42, "u", 5, 6), "salt matters")
	-- Coordinates 2^32 apart share a low lane; the high lane must tell them apart.
	H.neq(Hash.coord(42, "t", 7, 0), Hash.coord(42, "t", 7 + 2 ^ 32, 0), "2^32 apart")
end)
