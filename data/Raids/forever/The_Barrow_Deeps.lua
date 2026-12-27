--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: FooxyTV
]]
select(2, ...).SetupGlobalFacade()

InstanceService.AddRaid({
	name = "The Barrow Deeps",
	thumbnail = I.UIEJDungeonButtonTheBarrowDeeps,
	icon = I.UIEJDungeonPortraitTheBarrowDeeps,
	splash = I.UIEJLoreBGTheBarrowDeeps,
	seasonFilter = "forever",
	groupSize = 10,
	overview = "A raid found only on Forever, with 9 bosses. Loot comes from community-recorded drops and may be incomplete.",
	{
		name = "Chillhowl",
		defeated = 0,
		encounterID = 3491,
		loot = {
			{ id = 18204, filter = "forever" }, -- Eskhandar's Pelt
			{ id = 278555, filter = "forever" }, -- Deepscar Knucklebreaker
			{ id = 278607, filter = "forever" }, -- Auroral Epaulets
			{ id = 278611, filter = "forever" }, -- Legguards of Bitter Cold
			{ id = 278615, filter = "forever" }, -- Crown of the Hollow Queen
			{ id = 278616, filter = "forever" }, -- Winterhide Cinch
			{ id = 278656, filter = "forever" }, -- Snowrunners
			{ id = 278657, filter = "forever" }, -- Deepwell Armguards
			{ id = 278666, filter = "forever" }, -- Crystalstring Hornbow
			{ id = 279493, filter = "forever" }, -- Chillhowl's Dominion
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 259867 },
	},
	{
		name = "Well of Sorrow",
		defeated = 0,
		encounterID = 3483,
		loot = {
			{ id = 278661, filter = "forever" }, -- Hexcalibur
			{ id = 278667, filter = "forever" }, -- Sorrow's Reflection
			{ id = 278927, filter = "forever" }, -- Purified Loop
			{ id = 278928, filter = "forever" }, -- Manaflow Bracers
			{ id = 278929, filter = "forever" }, -- Moonmist Mask
			{ id = 278930, filter = "forever" }, -- Stillwater Striders
			{ id = 278931, filter = "forever" }, -- Breastplate of the Drowned Moon
			{ id = 278932, filter = "forever" }, -- Undertow Legplates
			{ id = 278933, filter = "forever" }, -- Riptide Pendant
			{ id = 279495, filter = "forever" }, -- Leggings of Overwhelming Power
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 259866 },
	},
	{
		name = "Amethrax",
		defeated = 0,
		encounterID = 3484,
		loot = {
			{ id = 278614, filter = "forever" }, -- Strataspike
			{ id = 278658, filter = "forever" }, -- Crystalline Rampart
			{ id = 278662, filter = "forever" }, -- Garb of Endless Gleam
			{ id = 278663, filter = "forever" }, -- Cabochon-Stitched Leggings
			{ id = 278914, filter = "forever" }, -- Crystalheart Skullcap
			{ id = 278918, filter = "forever" }, -- Gemcutter's Grips
			{ id = 278919, filter = "forever" }, -- Pulsewalker Boots
			{ id = 278920, filter = "forever" }, -- Talusguard Legplates
			{ id = 278921, filter = "forever" }, -- Ring of Violet Diamonds
			{ id = 279494, filter = "forever" }, -- Vambraces of Echoing Stone
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 259907 },
	},
	{
		name = "Khalith the Dreadspinner",
		defeated = 0,
		encounterID = 3489,
		loot = {
			{ id = 278659, filter = "forever" }, -- Webwoven Sash
			{ id = 278660, filter = "forever" }, -- Twin Fang Mantle
			{ id = 278664, filter = "forever" }, -- Gallowsbough
			{ id = 278934, filter = "forever" }, -- Dreadspun Legwraps
			{ id = 278935, filter = "forever" }, -- Scarletfang Vest
			{ id = 278936, filter = "forever" }, -- Mask of the Dreadmother
			{ id = 278938, filter = "forever" }, -- Venomclasp Gauntlets
			{ id = 278939, filter = "forever" }, -- The Hanging Thread
			{ id = 278942, filter = "forever" }, -- Gravesilk Mantle
			{ id = 279496, filter = "forever" }, -- Broodweaver's Sabatons
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 259902 },
	},
	{
		name = "Elder Tangleclaw",
		defeated = 0,
		encounterID = 3486,
		loot = {
			{ id = 278668, filter = "forever" }, -- The Tangleclaw
			{ id = 278669, filter = "forever" }, -- Blackmaw Chopper
			{ id = 278947, filter = "forever" }, -- Hands of the Ancestors
			{ id = 278958, filter = "forever" }, -- Greatbear Legguards
			{ id = 278959, filter = "forever" }, -- Skyhowl Spaulder
			{ id = 278960, filter = "forever" }, -- Crown of the Blackmaw
			{ id = 278961, filter = "forever" }, -- Earthshaker Sabatons
			{ id = 278962, filter = "forever" }, -- Omenfur Pelt
			{ id = 278963, filter = "forever" }, -- Totem of Elders
			{ id = 279497, filter = "forever" }, -- Warbelt of the Wildlord
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 259904 },
	},
	{
		name = "Torment of the Sayaad",
		defeated = 0,
		encounterID = 3485,
		loot = {
			{ id = 278556, filter = "forever" }, -- Sayaadstep Sandals
			{ id = 278670, filter = "forever" }, -- Edge of Obsession
			{ id = 278916, filter = "forever" }, -- Waistguard of Hidden Splendor
			{ id = 278964, filter = "forever" }, -- Darlissa's Embrace
			{ id = 278965, filter = "forever" }, -- Lover's Guile
			{ id = 278966, filter = "forever" }, -- Footpads of Secret Trysts
			{ id = 278967, filter = "forever" }, -- Kilt of Eternal Devotion
			{ id = 278968, filter = "forever" }, -- Mantle of Desire
			{ id = 278969, filter = "forever" }, -- Idol of Primal Attraction
			{ id = 279034, filter = "forever" }, -- Corrupted Gloves of the Warden
			{ id = 279035, filter = "forever" }, -- Corrupted Gloves of the Sentinel
			{ id = 279036, filter = "forever" }, -- Corrupted Gloves of the Harbinger
			{ id = 279498, filter = "forever" }, -- Locket of Forbidden Love
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 259905 }, -- Ravus; the fight is Ravus and Darlissa
	},
	{
		name = "Del'lynar Songwood",
		defeated = 0,
		encounterID = 3487,
		loot = {
			{ id = 278665, filter = "forever" }, -- Riftbite
			{ id = 278671, filter = "forever" }, -- Parallax
			{ id = 278937, filter = "forever" }, -- Flickerstep Treads
			{ id = 278940, filter = "forever" }, -- Circlet of Preserved Moments
			{ id = 278941, filter = "forever" }, -- Songwood Grasps
			{ id = 278943, filter = "forever" }, -- Bracers of Elsewhere
			{ id = 278945, filter = "forever" }, -- The Uncertain Circle
			{ id = 278971, filter = "forever" }, -- Gloves of Distant Self
			{ id = 278975, filter = "forever" }, -- Inverted Stopwatch
			{ id = 279499, filter = "forever" }, -- Paradox Band
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 259911 },
	},
	{
		name = "Sonya Darkhallow",
		defeated = 0,
		encounterID = 3490,
		loot = {
			{ id = 269027, filter = "forever" }, -- Sonya's Darkened Glaive
			{ id = 278944, filter = "forever" }, -- Waistguard of the Inexorable
			{ id = 278957, filter = "forever" }, -- Buriza-Do Kyanon
			{ id = 278976, filter = "forever" }, -- Footpads of Final Judgment
			{ id = 278977, filter = "forever" }, -- Nightwarden Bindings
			{ id = 278979, filter = "forever" }, -- Warden's Resolve
			{ id = 278980, filter = "forever" }, -- Hunter's Trophy
			{ id = 278981, filter = "forever" }, -- Signet of Darkhallow
			{ id = 279037, filter = "forever" }, -- Corrupted Leggings of the Warden
			{ id = 279038, filter = "forever" }, -- Corrupted Leggings of the Sentinel
			{ id = 279039, filter = "forever" }, -- Corrupted Leggings of the Harbinger
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 259912 },
	},
	{
		name = "Umbrinoth",
		defeated = 0,
		encounterID = 3488,
		loot = {
			{ id = 278608, filter = "forever" }, -- Demonhide Harness
			{ id = 278613, filter = "forever" }, -- Pit Lord Pauldrons
			{ id = 278678, filter = "forever" }, -- Drazhuul, Harvester of Empires
			{ id = 278685, filter = "forever" }, -- Armplates of Dominion
			{ id = 278913, filter = "forever" }, -- Umbrinoth's Heart
			{ id = 278915, filter = "forever" }, -- Pauldrons of Shattered Summits
			{ id = 278922, filter = "forever" }, -- Legion Commander Mantle
			{ id = 278923, filter = "forever" }, -- Grips of Tortured Worlds
			{ id = 278924, filter = "forever" }, -- Mooncrusher Handguards
			{ id = 278925, filter = "forever" }, -- Skullforged Pauldrons
			{ id = 278926, filter = "forever" }, -- Fallen World Girdle
			{ id = 278946, filter = "forever" }, -- Deepburn Mantle
			{ id = 278951, filter = "forever" }, -- Darklash Girdle
			{ id = 278970, filter = "forever" }, -- Legwraps of Gathering Flame
			{ id = 278973, filter = "forever" }, -- Warhide Vest
			{ id = 278985, filter = "forever" }, -- Felbrand
			{ id = 278986, filter = "forever" }, -- Defiance Waistcord
			{ id = 278988, filter = "forever" }, -- Legionmaster's Handgrips
			{ id = 278989, filter = "forever" }, -- Worldbreaker Belt
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 259913 },
	},
})
