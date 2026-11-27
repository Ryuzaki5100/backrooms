--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local NoclipConfig = require(ReplicatedStorage:WaitForChild("NoclipConfig"))

-- The client asks for this once at startup; levelId/seed are nil until LevelHost has
-- published the Workspace attributes.
local bootState = Instance.new("RemoteFunction")
bootState.Name = "NoclipBootState"
bootState.OnServerInvoke = function(_player: Player)
	return {
		name = NoclipConfig.name,
		version = NoclipConfig.version,
		levelId = workspace:GetAttribute("NoclipLevelId"),
		seed = workspace:GetAttribute("NoclipActiveSeed"),
	}
end
bootState.Parent = ReplicatedStorage

print(string.format("[noclip] boot ok - %s v%s", NoclipConfig.name, NoclipConfig.version))
