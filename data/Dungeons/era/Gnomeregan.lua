--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: TomCat / TomCat's Gaming
]]
select(2, ...).SetupGlobalFacade()

InstanceService.AddDungeon({
	name = "Gnomeregan",
	instanceID = 231,
	minLevel = 19,
	levelRange = { 29, 38 },
	thumbnail = 608202,
	icon = 136336,
	splash = 608241,
	mapID = 90,
	seasonFilter = "restricted",
	overview = "Built deep within the mountains of Dun Morogh, the wondrous city of Gnomeregan was a testament to the gnomes' intelligence and industry. But when the capital was invaded by troggs, the gnomish high tinker was betrayed by his advisor Sicco Thermaplugg. As a result, Gnomeregan was irradiated, and most of its inhabitants slain. The surviving gnomes fled, vowing to return someday and retake their home.",
	{
		name = "Grubbis",
		defeated = 0,
		encounterID = 7361,
		level = 32,
		creatureType = "Humanoid",
		classification = "Elite",
		portrait = 607628,
		loot = {
			{ id = 19445, seasonFilter = "all" },
			{ id = 274042, filter = "forever" }, -- Skullduggery Belt
			{ id = 274043, filter = "forever" }, -- Irradiated Shield
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = {},
		overview = {
			"Grubbis is a vile trogg who has taken residence within the irradiated depths of Gnomeregan. He is notorious for his relentless pursuit of discarded technology and his propensity for causing havoc. Grubbis's presence within the irradiated tunnels is a grim reminder of the troggs' intrusion into the once-great gnome city.",
			{ heading = "Overview" },
			"Manage Grubbis and his pet, Chomper. Damage dealers focus on Grubbis, healers prioritize tank and aggroed damage dealers, tanks maximize threat.",
			{
				role = DAMAGE,
				"Do maximum damage, watch your threat, and prioritize killing Grubbis's pet. Both can be stunned or feared.",
			},
			{
				role = HEALER,
				"Focus healing on the tank. If damage dealers take aggro, prioritize their survival.",
			},
			{
				role = TANK,
				"Maximize threat on Grubbis and his pet, Chomper. Both can be stunned or feared.",
			}
		},
		abilities = {
		}
	},
	{
		name = "Viscous Fallout",
		defeated = 0,
		encounterID = 7079,
		level = 30,
		creatureType = "Elemental",
		classification = "Elite",
		portrait = 607808,
		loot = {
			{ id = 9454, seasonFilter = "all" },
			{ id = 9452, seasonFilter = "all" },
			{ id = 9453, seasonFilter = "all" }
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		overview = {
			"Viscous Fallout is a sentient and corrosive ooze that lurks within the depths of Gnomeregan. Its acidic nature and malevolence make it a hazardous inhabitant of the irradiated tunnels. Viscous Fallout's presence within Gnomeregan is a chilling testament to the dangers that have befallen the gnome city.",
			{ heading = "Overview" },
			"Focus on Viscous Fallout while managing threat. Healers focus on the tank, tanks generate high threat.",
			{
				role = DAMAGE,
				"Maximize damage, watch threat, note frost immunity."
			},
			{
				role = HEALER,
				"Heal the tank, manage damage dealer aggro."
			},
			{
				role = TANK,
				"Generate high threat, simple tanking."
			}
		},
		abilities = {
		}
	},
	{
		name = "Electrocutioner 6000",
		defeated = 0,
		encounterID = 6235,
		level = 32,
		creatureType = "Mechanical",
		classification = "Elite",
		portrait = 607594,
		loot = {
			{ id = 9447, seasonFilter = "all" },
			{ id = 9446, seasonFilter = "all" },
			{ id = 9448, seasonFilter = "all" }
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		overview = {
			"Electrocutioner 6000 is a formidable mechanical monstrosity designed for the purpose of security and defense within Gnomeregan. Its advanced electrical weaponry and ruthless efficiency have made it a significant obstacle for those seeking to reclaim the city. Electrocutioner 6000's presence within Gnomeregan highlights the advanced technology that once thrived in the gnome city.",
			{ heading = "Overview" },
			"Manage Electrocutioner's attacks, spread out to avoid {spell:11085}. Healers focus on the tank, tanks stay at max melee range.",
			{
				role = DAMAGE,
				"Focus damage, spread for {spell:11085}."
			},
			{
				role = HEALER,
				"Prioritize tank, heal after {spell:11085}."
			},
			{
				role = TANK,
				"Max range tanking, manage {spell:11082} and {spell:11085}."
			}
		},
		abilities = {
		}
	},
	{
		name = "Crowd Pummeler 9-60",
		defeated = 0,
		encounterID = 6229,
		level = 32,
		creatureType = "Mechanical",
		classification = "Elite",
		portrait = 607572,
		loot = {
			{ id = 9449, seasonFilter = "all" },
			{ id = 9450, seasonFilter = "all" },
			{ id = 274068, filter = "forever" }, -- Thermaplugg Medal of Honor
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		overview = {
			"Crowd Pummeler 9-60 is a remarkable piece of gnomish engineering, designed for the purpose of maintaining order and security within Gnomeregan. Its efficient crowd control abilities and relentless combat prowess have made it a significant challenge for those attempting to reclaim the city. Crowd Pummeler 9-60's presence within Gnomeregan underscores the ingenuity and technology that were once hallmarks of the gnome civilization.",
			{ heading = "Overview" },
			"Manage {spell:8374} radius, melee max range, casters at max distance. Healers focus on tank, tanks position away from healer.",
			{
				role = DAMAGE,
				"Manage {spell:8374}, melee max range."
			},
			{
				role = HEALER,
				"Heal from max range, focus tank."
			},
			{
				role = TANK,
				"Position away from healer, back to wall."
			}
		},
		abilities = {
		}
	},
	{
		name = "Dark Iron Ambassador",
		defeated = 0,
		encounterID = 6228,
		level = 33,
		creatureType = "Humanoid",
		classification = "Rare Elite",
		portrait = I.UIEJBossDarkIronAmbassador,
		loot = {
			{ id = 9456, seasonFilter = "all" },
			{ id = 9457, seasonFilter = "all" },
			{ id = 9455, seasonFilter = "all" }
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		overview = {
			"The Dark Iron Ambassador is an emissary of the Dark Iron dwarves who has established a presence within the depths of Gnomeregan. His diplomatic mission, shrouded in secrecy, hints at the complex interactions between the various factions within the city's depths. The Dark Iron Ambassador's presence within Gnomeregan signifies the intrigue and alliances that have developed in the city's underground.",
			{ heading = "Overview" },
			"Defeat adds, interrupt {spell:9053}. Healers heal at max range, tanks manage Ambassador and adds.",
			{
				role = DAMAGE,
				"Defeat adds, interrupt {spell:9053}."
			},
			{
				role = HEALER,
				"Heal group, max range focus."
			},
			{
				role = TANK,
				"Tank Ambassador, manage adds."
			}
		},
		abilities = {
		}
	},
	{
		name = "Mekgineer Thermaplugg",
		defeated = 0,
		encounterID = 7800,
		level = 34,
		creatureType = "Mechanical",
		classification = "Elite",
		portrait = 607714,
		loot = {
			{ id = 9458, seasonFilter = "all" },
			{ id = 9459, seasonFilter = "all" },
			{ id = 9461, seasonFilter = "all" },
			{ id = 9492, seasonFilter = "all" }
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		overview = {
			"Mekgineer Thermaplugg is a once-respected gnome engineer who has fallen from grace, seizing control of Gnomeregan's lower levels through a violent coup. His transformation into a cybernetic abomination and his tyrannical rule over the irradiated tunnels have made him a despised figure. Mekgineer Thermaplugg's presence within Gnomeregan symbolizes the tragic descent of a brilliant inventor into madness and tyranny.",
			{ heading = "Overview" },
			"Manage bomb adds, watch for {spell:11130}. Healers focus on tank and bomb damage, tanks center position, manage threat reset.",
			{
				role = DAMAGE,
				"Manage bomb adds, watch for {spell:11130}, manage threat."
			},
			{
				role = HEALER,
				"Heal tank, manage bomb damage."
			},
			{
				role = TANK,
				"Tank in center, manage {spell:11130}, reset threat."
			}
		},
		abilities = {
		}
	}
})
