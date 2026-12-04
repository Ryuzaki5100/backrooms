--!strict
--
-- Generated from config/levels/level-0.json by scripts/gen-config.luau.
-- Do not edit by hand: edit the JSON and run `lune run scripts/gen-config.luau`.
return {
	["dead_end"] = false,
	["details"] = {
		{
			["id"] = "ceiling_light",
			["lightGrid"] = {
				["dimZone"] = {
					["dropout"] = 0.8,
					["scale"] = 12,
					["threshold"] = 0.72,
				},
				["missingWeight"] = 0.03,
				["offWeight"] = 0.1,
				["pitch"] = 1,
			},
			["prefab"] = "ceiling_light",
		},
		{
			["chance"] = 0,
			["id"] = "ceiling_light_off",
			["prefab"] = "ceiling_light",
		},
		{
			["chance"] = 0.1,
			["densityCap"] = {
				["perChunk"] = 10,
			},
			["id"] = "wall_stain",
			["minSpacing"] = 24,
			["prefab"] = "wall_stain",
			["where"] = {
				"near_wall",
			},
		},
	},
	["entities"] = {},
	["generate"] = {
		["anchors"] = {
			["max"] = 5,
			["min"] = 3,
		},
		["connectivity"] = {
			["corridorBias"] = 0.6,
			["extraChance"] = 0,
			["roomToRoom"] = 0.55,
			["sealedShare"] = 0,
		},
		["connectorForms"] = {
			{
				["kind"] = "hole",
				["weight"] = 70,
			},
			{
				["kind"] = "shaft",
				["weight"] = 30,
			},
		},
		["corridors"] = {
			["maxShare"] = 0.14,
			["minShare"] = 0.06,
		},
		["deadEnds"] = 3,
		["decoys"] = {
			["share"] = 0.25,
			["trapShare"] = 0.25,
		},
		["exitSeparationShare"] = 0.2,
		["genMs"] = 1500,
		["kindMix"] = {
			["corridor"] = 0.09,
			["hall"] = 0.01,
			["room"] = 0.9,
		},
		["loopPreference"] = {
			["corridor_corridor"] = 3,
			["corridor_hall"] = 2,
			["room_room"] = 1,
			["vertical"] = 2,
		},
		["loopShare"] = 0.35,
		["loops"] = 4,
		["maxLevels"] = 1,
		["openings"] = {
			["height"] = 9,
			["share"] = 0.15,
			["width"] = 10,
		},
		["regions"] = {
			380,
			460,
		},
		["sizes"] = {
			["corridor"] = {
				["d"] = {
					24,
					56,
				},
				["h"] = {
					10,
					12,
				},
				["w"] = {
					8,
					12,
				},
			},
			["hall"] = {
				["d"] = {
					20,
					32,
				},
				["h"] = {
					12,
					14,
				},
				["w"] = {
					24,
					36,
				},
			},
			["room"] = {
				["d"] = {
					14,
					24,
				},
				["h"] = {
					10,
					12,
				},
				["w"] = {
					16,
					28,
				},
			},
			["shaft"] = {
				["d"] = {
					10,
					10,
				},
				["h"] = 32,
				["w"] = {
					10,
					10,
				},
			},
		},
		["tiles"] = 900,
	},
	["hazards"] = {
		{
			["gain"] = -24,
			["id"] = "l0.fluorescent-hum",
			["kind"] = "ambient",
		},
	},
	["id"] = "level-0",
	["lighting"] = {
		["ambient"] = "#47432f",
		["atmosphere"] = {
			["color"] = "#d8cf7a",
			["decay"] = "#8a8030",
			["density"] = 0.12,
			["glare"] = 0,
			["haze"] = 0.5,
			["offset"] = 0,
		},
		["bloom"] = 0.25,
		["brightness"] = 1.5,
		["clockTime"] = 13,
		["colorCorrection"] = {
			["brightness"] = 0,
			["contrast"] = 0.17,
			["saturation"] = -0.07,
			["tintColor"] = "#fff6d6",
		},
		["environmentDiffuseScale"] = 0.3,
		["environmentSpecularScale"] = 0.1,
		["exposure"] = -0.65,
		["fogColor"] = "#3a3620",
		["fogEnd"] = 420,
		["fogStart"] = 120,
		["globalShadows"] = true,
		["outdoorAmbient"] = "#47432f",
	},
	["props"] = {
		{
			["access"] = "walk",
			["anchor"] = "wall",
			["asset"] = "procedural:wall_outlet",
			["weight"] = 6,
		},
		{
			["access"] = "item:mask",
			["anchor"] = "ceiling",
			["asset"] = "procedural:ceiling_vent",
			["weight"] = 2,
		},
		{
			["access"] = "sealed",
			["anchor"] = "volume",
			["asset"] = "procedural:void_room",
			["weight"] = 1,
		},
	},
	["render"] = {
		["budget"] = {
			["parts"] = 8000,
		},
		["ceiling"] = "slab",
		["enclosure"] = "none",
		["maxLoadedParts"] = 8000,
	},
	["schema"] = 7,
	["source"] = {
		["note"] = "60-lore/levels/level-0.md",
		["revid"] = 1397338,
	},
	["strategy"] = {
		["name"] = "open_additive",
		["params"] = {
			["block"] = 6,
			["ceiling"] = {
				["bands"] = {
					{
						["height"] = 12,
						["weight"] = 1,
					},
					{
						["height"] = 14,
						["weight"] = 1,
					},
					{
						["height"] = 16,
						["weight"] = 1,
					},
				},
				["zoneBlocks"] = 1,
			},
			["cell"] = 16,
			["chunkCells"] = 18,
			["features"] = {
				["hangingWall"] = {
					["density"] = 0.35,
					["depth"] = 4,
					["share"] = 0.02,
				},
				["pillarGrid"] = {
					["columnStuds"] = 5,
					["share"] = 0.06,
					["spacing"] = 2,
				},
			},
			["hallBlocks"] = 2,
			["hallShare"] = 0.22,
			["pillarShare"] = 0.25,
			["pillarSize"] = 2,
			["runCount"] = {
				2,
				5,
			},
			["runLength"] = {
				2,
				6,
			},
			["spawn"] = {
				["minOpenFaces"] = 3,
				["openRadiusCells"] = 4,
			},
			["terrain"] = {
				["minHeadroom"] = 9,
				["plateauShare"] = {
					0.06,
					0.1,
				},
				["rampChance"] = 1,
				["rise"] = 4,
				["sunkenShare"] = {
					0.04,
					0.07,
				},
			},
		},
	},
	["style"] = {
		["budget"] = {
			["parts"] = 6000,
		},
		["invariants"] = {
			"wall.straight",
			"floor.carpet",
			"ceiling.plain",
		},
		["kit"] = {
			["ceiling.damaged"] = "l0.ceiling_damaged",
			["ceiling.plain"] = "l0.ceiling",
			["floor.carpet"] = "l0.carpet",
			["floor.carpet_deep_wet"] = "l0.carpet_deep_wet",
			["floor.carpet_stained"] = "l0.carpet_stained",
			["wall.damaged"] = "l0.wall_damaged",
			["wall.pale"] = "l0.wall",
			["wall.straight"] = "l0.wall",
		},
		["modules"] = {
			["arch"] = {
				"l0_arch_row_a",
				"l0_arch_row_b",
				"l0_arch_row_c",
			},
			["column"] = {
				"l0_pillar_square_a",
				"l0_pillar_square_b",
				"l0_pillar_square_c",
			},
			["detail.ceiling_light"] = "l0_light_troffer_a",
			["detail.ceiling_light_off"] = "l0_light_troffer_b",
			["doorway"] = {
				"l0_wall_doorway_a",
				"l0_wall_doorway_b",
				"l0_wall_doorway_c",
			},
			["wall.straight"] = "l0_wall_straight_a",
		},
		["surfaces"] = {
			["arches"] = {
				["column"] = "wall.pale",
				["floor"] = "floor.carpet_deep_wet",
				["perimeter"] = "wall.pale",
				["wall"] = "wall.pale",
			},
			["default"] = {
				["ceiling"] = "ceiling.plain",
				["column"] = "wall.straight",
				["floor"] = "floor.carpet",
				["hangWall"] = "wall.straight",
				["mass"] = "wall.straight",
				["perimeter"] = "wall.straight",
				["ramp"] = "floor.carpet",
				["soffit"] = "wall.straight",
				["step"] = "floor.carpet",
				["templateBase"] = "floor.carpet",
				["templateCap"] = "ceiling.plain",
				["wall"] = "wall.straight",
			},
		},
		["variantOf"] = {
			["floor.carpet_deep_wet"] = "floor.carpet",
			["wall.pale"] = "wall.straight",
		},
		["variants"] = {
			{
				["replaces"] = "floor.carpet",
				["slot"] = "floor.carpet_stained",
				["weight"] = 0,
			},
			{
				["replaces"] = "wall.straight",
				["slot"] = "wall.damaged",
				["weight"] = 0,
			},
			{
				["replaces"] = "ceiling.plain",
				["slot"] = "ceiling.damaged",
				["weight"] = 0.1,
			},
		},
		["wallThickness"] = {
			["bands"] = {
				{
					["max"] = 0.5,
					["min"] = 0.5,
					["weight"] = 12,
				},
				{
					["max"] = 1,
					["min"] = 1,
					["weight"] = 46,
				},
				{
					["max"] = 1.5,
					["min"] = 1.5,
					["weight"] = 18,
				},
				{
					["max"] = 2.5,
					["min"] = 2.5,
					["weight"] = 14,
				},
				{
					["max"] = 3.5,
					["min"] = 3.5,
					["weight"] = 10,
				},
			},
			["segmentCells"] = 2,
			["step"] = 0.5,
		},
	},
	["templates"] = {
		{
			["count"] = 1,
			["footprint"] = {
				["d"] = 3,
				["w"] = 3,
			},
			["ref"] = "manila",
			["spacing"] = 6,
		},
	},
	["tileset"] = "lobby",
	["title"] = "Level 0: The Lobby",
	["transitions"] = {
		{
			["gate"] = "phenomenon:phase_wall",
			["id"] = "l0.phase-wall",
			["outcomes"] = {
				{
					["kind"] = "level",
					["level"] = "level-1",
					["weight"] = 80,
				},
				{
					["kind"] = "level",
					["level"] = "level-0-1",
					["weight"] = 20,
				},
			},
			["resolve"] = "seed",
		},
		{
			["gate"] = "trigger:vent",
			["id"] = "l0.vent",
			["outcomes"] = {
				{
					["kind"] = "level",
					["level"] = "level-0-1",
					["weight"] = 100,
				},
			},
			["resolve"] = "seed",
		},
		{
			["gate"] = "trigger:glass_doors",
			["id"] = "l0.glass-doors",
			["outcomes"] = {
				{
					["kind"] = "level",
					["level"] = "level-13",
					["weight"] = 70,
				},
				{
					["kind"] = "void",
					["weight"] = 30,
				},
			},
			["resolve"] = "seed",
		},
	},
	["visibility"] = {
		["farPlane"] = 5000,
		["occluders"] = true,
	},
	["world"] = {
		["boundaryMode"] = "infinite",
		["generationRadius"] = 2,
		["maxChunksPerFrame"] = 2,
		["maxChunksPerSecond"] = 8,
		["maxLoadedChunksPerPlayer"] = 25,
		["sizeTier"] = "vast",
		["unloadRadius"] = 3,
		["walkSpeed"] = 16,
	},
	["zones"] = {
		["default"] = "lobby",
		["scaleBlocks"] = 3,
		["types"] = {
			{
				["id"] = "lobby",
				["source"] = "60-lore/levels/level-0.md",
				["title"] = "The Lobby",
				["weight"] = 94,
			},
			{
				["id"] = "arches",
				["overrides"] = {
					["anchor"] = true,
					["arch"] = {
						["share"] = 0.4,
					},
					["params"] = {
						["ceiling"] = {
							["bands"] = {
								{
									["height"] = 12,
									["weight"] = 45,
								},
								{
									["height"] = 16,
									["weight"] = 45,
								},
								{
									["height"] = 36,
									["weight"] = 10,
								},
							},
							["zoneBlocks"] = 1,
						},
					},
				},
				["source"] = "60-lore/levels/level-0.md",
				["title"] = "The Arches",
				["weight"] = 6,
			},
		},
	},
}
