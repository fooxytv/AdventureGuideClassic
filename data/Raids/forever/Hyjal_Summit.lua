--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: FooxyTV
]]
select(2, ...).SetupGlobalFacade()

InstanceService.AddRaid({
	name = "Hyjal Summit",
	thumbnail = I.UIEJDungeonButtonHyjalSummit,
	icon = I.UIEJDungeonPortraitHyjalSummit,
	splash = I.UIEJLoreBGHyjalSummit,
	seasonFilter = "forever",
	groupSize = 20,
	overview = "A raid found only on Forever, with 13 bosses. Loot comes from community-recorded drops and may be incomplete.",
	{
		name = "Bandalar",
		defeated = 0,
		encounterID = 3337,
		loot = {
			{ id = 18202, filter = "forever" }, -- Eskhandar's Left Claw
			{ id = 278202, filter = "forever" }, -- Dreampiercer
			{ id = 278203, filter = "forever" }, -- Moonwoven Leggings
			{ id = 278204, filter = "forever" }, -- Wildkeeper's Cord
			{ id = 278205, filter = "forever" }, -- Longwatch Handguards
			{ id = 278206, filter = "forever" }, -- Dreamcaller's Visage
			{ id = 278207, filter = "forever" }, -- Ironoak Breastplate
			{ id = 278208, filter = "forever" }, -- Seed of Eternity
			{ id = 278209, filter = "forever" }, -- Bandalar's Grasp
			{ id = 278210, filter = "forever" }, -- Moonwake Bands
			{ id = 278211, filter = "forever" }, -- Grovewalker Treads
			{ id = 278212, filter = "forever" }, -- Mantle of the Greatstag
			{ id = 278213, filter = "forever" }, -- Stormroot Bindings
			{ id = 278214, filter = "forever" }, -- Rootbreaker Boots
			{ id = 278215, filter = "forever" }, -- Drape of the Black Thorn
			{ id = 278496, filter = "forever" }, -- Starbreaker Gauntlets
			{ id = 278509, filter = "forever" }, -- Vest of the Lightless Sky
			{ id = 278513, filter = "forever" }, -- Belt of Fallen Kingdoms
			{ id = 278519, filter = "forever" }, -- Votive Ring
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 249790 },
	},
	{
		name = "Old Gloomlurker",
		defeated = 0,
		encounterID = 3338,
		loot = {
			{ id = 278226, filter = "forever" }, -- Wand of Forgotten Wails
			{ id = 278227, filter = "forever" }, -- Dreadmire Hatchet
			{ id = 278413, filter = "forever" }, -- Mirewoven Mitts
			{ id = 278414, filter = "forever" }, -- Miststalker Leggings
			{ id = 278416, filter = "forever" }, -- Belt of Faded Steps
			{ id = 278417, filter = "forever" }, -- Helm of the Murkwatch
			{ id = 278418, filter = "forever" }, -- Suffocating Gauntlets
			{ id = 278419, filter = "forever" }, -- Old Gloomlurker Eye
			{ id = 278420, filter = "forever" }, -- Robe of Unseen Whispers
			{ id = 278421, filter = "forever" }, -- Spaulders of Lost Paths
			{ id = 278422, filter = "forever" }, -- Gloomhide Chestguard
			{ id = 278424, filter = "forever" }, -- Girdle of the Drowned
			{ id = 278425, filter = "forever" }, -- Patient Terror Pauldrons
			{ id = 278426, filter = "forever" }, -- Gloomrunner's Ring
			{ id = 278503, filter = "forever" }, -- Boots of Hidden Tracks
			{ id = 278508, filter = "forever" }, -- Last Seer's Handwraps
			{ id = 278510, filter = "forever" }, -- Thunderwake Handguards
			{ id = 278514, filter = "forever" }, -- Shroud of Bygone Thrones
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 250070 },
	},
	{
		name = "Time-Lost Battalion",
		defeated = 0,
		encounterID = 3339,
		loot = {
			{ id = 278218, filter = "forever" }, -- Rumination
			{ id = 278254, filter = "forever" }, -- Footwraps of the Fallen Watch
			{ id = 278255, filter = "forever" }, -- Echoesworn Brigandine
			{ id = 278256, filter = "forever" }, -- Belt of Endless Marches
			{ id = 278257, filter = "forever" }, -- Spiritbound Wristguards
			{ id = 278258, filter = "forever" }, -- Greathelm of the Colossus
			{ id = 278259, filter = "forever" }, -- Phantom Commander Cloak
			{ id = 278260, filter = "forever" }, -- Wraithfang Knives
			{ id = 278263, filter = "forever" }, -- Spritewing Mantle
			{ id = 278264, filter = "forever" }, -- Vaelorian's Clutches
			{ id = 278266, filter = "forever" }, -- Legionstriders
			{ id = 278267, filter = "forever" }, -- Legguards of the Last Stand
			{ id = 278268, filter = "forever" }, -- Girdle of Living Granite
			{ id = 278269, filter = "forever" }, -- Basaltus' Seal
			{ id = 278498, filter = "forever" }, -- Astraea's Promise
			{ id = 278520, filter = "forever" }, -- Moonscribe Trousers
			{ id = 278526, filter = "forever" }, -- Pauldrons of Zin-Azshari
			{ id = 278539, filter = "forever" }, -- Astral Veil
			{ id = 279489, filter = "forever" }, -- Starcaller Cord
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = {}, -- npc id not known yet
	},
	{
		name = "Sylvestris and Stormwraith",
		defeated = 0,
		encounterID = 3340,
		loot = {
			{ id = 18203, filter = "forever" }, -- Eskhandar's Right Claw
			{ id = 278219, filter = "forever" }, -- Featherstorm Longbow
			{ id = 278220, filter = "forever" }, -- Stormwraith's Talon
			{ id = 278272, filter = "forever" }, -- Belt of Restorative Gales
			{ id = 278273, filter = "forever" }, -- Roostkeeper's Visage
			{ id = 278274, filter = "forever" }, -- Summitrider Footpads
			{ id = 278275, filter = "forever" }, -- Cuirass of the Broken Oath
			{ id = 278277, filter = "forever" }, -- Huntmaster's Gauntlets
			{ id = 278278, filter = "forever" }, -- Libram of the Wild Sky
			{ id = 278280, filter = "forever" }, -- Tempestwing Circlet
			{ id = 278294, filter = "forever" }, -- Dusksong Dungarees
			{ id = 278295, filter = "forever" }, -- Girdle of Soothing Winds
			{ id = 278296, filter = "forever" }, -- Aerieguard Breastplate
			{ id = 278297, filter = "forever" }, -- Thundercrest Pauldrons
			{ id = 278298, filter = "forever" }, -- Skywarden Pendant
			{ id = 278499, filter = "forever" }, -- Kindred Bands
			{ id = 278537, filter = "forever" }, -- Great-Horn Gauntlets
			{ id = 278546, filter = "forever" }, -- Shockseed Amulet
			{ id = 278547, filter = "forever" }, -- Nighthunt Signet
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 257638 }, -- Sylvestris Dusksong
	},
	{
		name = "Priestess of the Eclipse",
		defeated = 0,
		encounterID = 3341,
		loot = {
			{ id = 278221, filter = "forever" }, -- Eventide Blade
			{ id = 278299, filter = "forever" }, -- Robe of Veiled Stars
			{ id = 278300, filter = "forever" }, -- Astral Bindings
			{ id = 278301, filter = "forever" }, -- Phasewalkers
			{ id = 278302, filter = "forever" }, -- Crown of the Crescent Hunt
			{ id = 278303, filter = "forever" }, -- Shattering Star Girdle
			{ id = 278304, filter = "forever" }, -- Prism of Duality
			{ id = 278305, filter = "forever" }, -- Wand of Pale Light
			{ id = 278306, filter = "forever" }, -- Moonstep Slippers
			{ id = 278307, filter = "forever" }, -- Starshaper Vestments
			{ id = 278308, filter = "forever" }, -- Moonsplitter Cord
			{ id = 278309, filter = "forever" }, -- Starfall Leggings
			{ id = 278310, filter = "forever" }, -- Gauntlets of Lunar Resolve
			{ id = 278311, filter = "forever" }, -- Ring of Last Light
			{ id = 278500, filter = "forever" }, -- Convergence Plate
			{ id = 278524, filter = "forever" }, -- Moon Guard Warhelm
			{ id = 278538, filter = "forever" }, -- Oath of Elune
			{ id = 278540, filter = "forever" }, -- Starlight Throwing Knives
			{ id = 279487, filter = "forever" }, -- Shoulders of the First Priestess
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 249787 }, -- Anara Chillwind
	},
	{
		name = "The Restoration of Ala'ro",
		defeated = 0,
		encounterID = 3342,
		loot = {
			{ id = 278222, filter = "forever" }, -- Beastbreaker
			{ id = 278223, filter = "forever" }, -- Fang of the Forlorn
			{ id = 278312, filter = "forever" }, -- Frozen Shoulderpads
			{ id = 278313, filter = "forever" }, -- Cowl of Winter's Grace
			{ id = 278314, filter = "forever" }, -- Chain of the Dark Elder
			{ id = 278315, filter = "forever" }, -- Helm of the Unbreakable
			{ id = 278316, filter = "forever" }, -- Froststride Sabatons
			{ id = 278317, filter = "forever" }, -- Shroud of Vitality
			{ id = 278318, filter = "forever" }, -- Headdress of Enduring Faith
			{ id = 278319, filter = "forever" }, -- Leggings of the White Summit
			{ id = 278320, filter = "forever" }, -- Waistband of Ala'ro
			{ id = 278321, filter = "forever" }, -- Snowdrift Bindings
			{ id = 278322, filter = "forever" }, -- Bearclaw Bracers
			{ id = 278323, filter = "forever" }, -- Great Bear's Mark
			{ id = 278480, filter = "forever" }, -- Foreststalker Treads
			{ id = 278501, filter = "forever" }, -- Blackthorne Boots
			{ id = 278541, filter = "forever" }, -- Vest of Unshackled Beasts
			{ id = 278542, filter = "forever" }, -- Dreamsap Wristguards
			{ id = 278544, filter = "forever" }, -- Wildfang Chainmail
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 253861 }, -- Elder Minderel
	},
	{
		name = "Tracker Stillwind",
		defeated = 0,
		encounterID = 3343,
		loot = {
			{ id = 278224, filter = "forever" }, -- Yjn'raathma, Sword of the Still Wind
			{ id = 278389, filter = "forever" }, -- Wildweave Pants
			{ id = 278390, filter = "forever" }, -- Godhunter Grips
			{ id = 278393, filter = "forever" }, -- Primeval Beast Girdle
			{ id = 278410, filter = "forever" }, -- Spaulders of the King's Hunt
			{ id = 278412, filter = "forever" }, -- Cloak of the Unerring
			{ id = 278451, filter = "forever" }, -- Crown of Vigilance
			{ id = 278502, filter = "forever" }, -- Stillwind's Bindings
			{ id = 279040, filter = "forever" }, -- Corrupted Boots of the Warden
			{ id = 279041, filter = "forever" }, -- Corrupted Boots of the Sentinel
			{ id = 279042, filter = "forever" }, -- Corrupted Boots of the Harbinger
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 250074 },
	},
	{
		name = "Ancient of Decay",
		defeated = 0,
		encounterID = 3344,
		loot = {
			{ id = 272403, filter = "forever" }, -- Valiant's Waistguard
			{ id = 278216, filter = "forever" }, -- Bulwark of Lost Seasons
			{ id = 278217, filter = "forever" }, -- Wyr'raendor, the Rotcleaver
			{ id = 278236, filter = "forever" }, -- Robe of Withered Boughs
			{ id = 278237, filter = "forever" }, -- Mask of Festering Madness
			{ id = 278238, filter = "forever" }, -- Thornrot Treads
			{ id = 278239, filter = "forever" }, -- Grips of Fading Life
			{ id = 278240, filter = "forever" }, -- Rootbound Girdle
			{ id = 278247, filter = "forever" }, -- Hood of Twisted Renewal
			{ id = 278248, filter = "forever" }, -- Leggings of Forgotten Duty
			{ id = 278250, filter = "forever" }, -- Sporebloom Bracers
			{ id = 278251, filter = "forever" }, -- Blightbark Hauberk
			{ id = 278253, filter = "forever" }, -- Fallen Grove Sabatons
			{ id = 278270, filter = "forever" }, -- Decayer's Drape
			{ id = 278271, filter = "forever" }, -- Seed of Unreason
			{ id = 278497, filter = "forever" }, -- Cord of Ancient Burden
			{ id = 278511, filter = "forever" }, -- Kaldorei Resistance Leggings
			{ id = 279484, filter = "forever" }, -- Shawl of the Seventh Vision
			{ id = 279485, filter = "forever" }, -- Gloves of Unbound Thought
			{ id = 279486, filter = "forever" }, -- Dynastic Breastplate
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 250076 },
	},
	{
		name = "Gharalis the Abyssal",
		defeated = 0,
		encounterID = 3345,
		loot = {
			{ id = 278228, filter = "forever" }, -- Halberd of Regret
			{ id = 278428, filter = "forever" }, -- Cincture of Possession
			{ id = 278430, filter = "forever" }, -- Rothide Handguards
			{ id = 278431, filter = "forever" }, -- Pauldrons of the Hollow God
			{ id = 278432, filter = "forever" }, -- Helm of the Empty Vessel
			{ id = 278433, filter = "forever" }, -- Loop of Lingering Echoes
			{ id = 278434, filter = "forever" }, -- Specterskin Bracers
			{ id = 278435, filter = "forever" }, -- Bands of the Abyss
			{ id = 278436, filter = "forever" }, -- Leggings of Borrowed Flesh
			{ id = 278438, filter = "forever" }, -- Soulwake Gauntlets
			{ id = 278439, filter = "forever" }, -- Monolith Sabatons
			{ id = 278440, filter = "forever" }, -- Totem of The Undergrove
			{ id = 278442, filter = "forever" }, -- Sunken Spaulders
			{ id = 278504, filter = "forever" }, -- Gharalis' Nightmare
			{ id = 278545, filter = "forever" }, -- Dawnbloom Bracers
			{ id = 279491, filter = "forever" }, -- Stagspeaker Sash
			{ id = 279492, filter = "forever" }, -- Boots of Gentle Rain
			{ id = 280206, filter = "forever" }, -- Abysswalker Greathammer
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 250075 },
	},
	{
		name = "Kathris the Haunted",
		defeated = 0,
		encounterID = 3346,
		loot = {
			{ id = 278229, filter = "forever" }, -- Soulrip Staff
			{ id = 278445, filter = "forever" }, -- Vambraces of Bound Spirit
			{ id = 278449, filter = "forever" }, -- Tunic of the Restless
			{ id = 278450, filter = "forever" }, -- Phantomspeaker Mask
			{ id = 278453, filter = "forever" }, -- Whisperchain Amulet
			{ id = 278463, filter = "forever" }, -- Shriekstep Slippers
			{ id = 278474, filter = "forever" }, -- Legplates of Mourning
			{ id = 278505, filter = "forever" }, -- Shackles of Lost Sisters
			{ id = 279028, filter = "forever" }, -- Corrupted Pauldrons of the Warden
			{ id = 279029, filter = "forever" }, -- Corrupted Pauldrons of the Sentinel
			{ id = 279030, filter = "forever" }, -- Corrupted Pauldrons of the Harbinger
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 250077 },
	},
	{
		name = "Council of Thorns",
		defeated = 0,
		encounterID = 3347,
		loot = {
			{ id = 278392, filter = "forever" }, -- Grovemender's Cinch
			{ id = 278407, filter = "forever" }, -- Gloves of Flourishing Grace
			{ id = 278409, filter = "forever" }, -- Ashleaf Treads
			{ id = 278411, filter = "forever" }, -- Legplates of Predatory Instinct
			{ id = 278443, filter = "forever" }, -- Leggings of Ancient Council
			{ id = 278446, filter = "forever" }, -- Cloak of the Verdant Conclave
			{ id = 278447, filter = "forever" }, -- Sacred Glade Talwar
			{ id = 278454, filter = "forever" }, -- Astralthorn Dagger
			{ id = 278455, filter = "forever" }, -- Footwraps of Serenity
			{ id = 278456, filter = "forever" }, -- Rootbinder's Boots
			{ id = 278457, filter = "forever" }, -- Starsong Circlet
			{ id = 278458, filter = "forever" }, -- Bracers of Natural Order
			{ id = 278459, filter = "forever" }, -- Direclaw Greaves
			{ id = 278460, filter = "forever" }, -- Idol of the Wild Court
			{ id = 278506, filter = "forever" }, -- Ring of Root and Star
			{ id = 278522, filter = "forever" }, -- Footpads of the Sisterhood
			{ id = 279488, filter = "forever" }, -- Nightsaber Leggings
			{ id = 279490, filter = "forever" }, -- Vanguard Greathelm
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 250082 },
	},
	{
		name = "Nythus the Dreambound",
		defeated = 0,
		encounterID = 3348,
		loot = {
			{ id = 266151, filter = "forever" }, -- Twisted Bough of the World Tree
			{ id = 278394, filter = "forever" }, -- Drake Root Pauldrons
			{ id = 278395, filter = "forever" }, -- Band of the Bound Wyrm
			{ id = 278405, filter = "forever" }, -- Despair's End
			{ id = 278408, filter = "forever" }, -- Chaps of Faded Reverie
			{ id = 278429, filter = "forever" }, -- Dreambound Husk
			{ id = 278441, filter = "forever" }, -- Dreamless Sky Epaulets
			{ id = 278444, filter = "forever" }, -- Boots of Emerald Lightning
			{ id = 278448, filter = "forever" }, -- Lucid Slumber Leggings
			{ id = 278461, filter = "forever" }, -- Secare'alas, Edge of Shattering Skies
			{ id = 278464, filter = "forever" }, -- Gloves of Bitter Service
			{ id = 278473, filter = "forever" }, -- Sky-Shorn Bracers
			{ id = 278475, filter = "forever" }, -- Gorget of Remorse
			{ id = 278476, filter = "forever" }, -- Bark of the Scale
			{ id = 278507, filter = "forever" }, -- Dream Prison Shackles
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 250078 },
	},
	{
		name = "The Wild King",
		defeated = 0,
		encounterID = 3349,
		loot = {
			{ id = 278427, filter = "forever" }, -- Worldspine Maul
			{ id = 278477, filter = "forever" }, -- Sorlandris, Branch of a Thousand Shapes
			{ id = 278478, filter = "forever" }, -- Temerabor, Greatsword of Reckoning
			{ id = 278481, filter = "forever" }, -- Final Bloom Spaulders
			{ id = 278486, filter = "forever" }, -- Mortal King Legguards
			{ id = 278487, filter = "forever" }, -- Wild God's Favor
			{ id = 278488, filter = "forever" }, -- Thaloruun, Crown of the Wild King
			{ id = 278495, filter = "forever" }, -- King's Covenant
			{ id = 279024, filter = "forever" }, -- Corrupted Chestguard of the Warden
			{ id = 279025, filter = "forever" }, -- Corrupted Chestguard of the Sentinel
			{ id = 279026, filter = "forever" }, -- Corrupted Chestguard of the Harbinger
			{ id = 279482, filter = "forever" }, -- Mantle of Malignant Ascension
			{ id = 280205, filter = "forever" }, -- Cloak of Wild Majesty
			{ id = 280207, filter = "forever" }, -- Amalgamation Splitter
			{ id = 280208, filter = "forever" }, -- Bracers of the Unmade King
			{ id = 280209, filter = "forever" }, -- Gloves of Stolen Divinity
			{ id = 280210, filter = "forever" }, -- Ritualforged Breastplate
			{ id = 280211, filter = "forever" }, -- Bracers of Borrowed Power
			{ id = 280212, filter = "forever" }, -- Band of Fallen Ambition
			{ id = 280213, filter = "forever" }, -- Darkened Apotheosis Signet
			{ id = 291869, filter = "forever" }, -- Wild God's Blessing
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 250079 },
	},
})
