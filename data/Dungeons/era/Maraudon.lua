--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: TomCat / TomCat's Gaming
]]
select(2, ...).SetupGlobalFacade()

InstanceService.AddDungeon({
	name = "Maraudon",
	instanceID = 232,
	minLevel = 25,
	levelRange = { 46, 55 },
	thumbnail = 608209,
	icon = 136345,
	splash = 608248,
	mapID = 349,
	seasonFilter = "all",
	overview = "According to legend, Zaetar, son of Cenarius, and the earth elemental princess Theradras begot the barbaric centaur race. Shortly after the centaur's creation, the ruthless creatures murdered their father. The grief-stricken Theradras is said to have trapped her lover's spirit within Maraudon, corrupting the region. Now, vicious centaur ghosts and twisted elemental minions roam every corner of the sprawling caves.",
	{
		name = "Noxxion",
		defeated = 0,
		encounterID = 13282,
		level = 48,
		creatureType = "Elemental",
		classification = "Elite",
		portrait = 607728,
		loot = {
			{ id = 17744, seasonFilter = "all" },
			{ id = 17745, seasonFilter = "all" },
			{ id = 17746, seasonFilter = "all" },
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		overview = {
			"Noxxion is a malevolent elemental lord who dwells within the putrid waters of Maraudon's inner sanctum. His watery form and toxic abilities have corrupted the once-pure waters of the cavern. Noxxion's presence in Maraudon is a stark reminder of the elemental chaos that has consumed the underground springs.",
			{ heading = "Overview" },
			"Focus on Noxxion, then defeat his smaller versions. Healers heal through mechanics, tanks pull Noxxion onto land for AoE attacks.",
			{
				role = DAMAGE,
				"Focus Noxxion, then his smaller versions."
			},
			{
				role = HEALER,
				"Heal through mechanics."
			},
			{
				role = TANK,
				"Pull Noxxion onto land, manage AoE."
			}
		},
		abilities = {
		}
	},
	{
		name = "Razorlash",
		defeated = 0,
		encounterID = 12258,
		level = 48,
		classification = "Elite",
		portrait = 607756,
		loot = {
			{ id = 17749, seasonFilter = "all" },
			{ id = 17748, seasonFilter = "all" },
			{ id = 17751, seasonFilter = "all" },
			{ id = 17750, seasonFilter = "all" },
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		overview = {
			"Razorlash is a monstrous thorned terror that has taken root within the lush greenery of Maraudon's inner sanctum. Its massive form and deadly thorns have overrun the verdant growth, twisting it into a dangerous and chaotic realm. Razorlash's presence within Maraudon represents the perversion of nature and the struggle to contain its unchecked power.",
			{ heading = "Overview" },
			"Melee damage dealers stand behind Razorlash, ranged at maximum range. Healers manage {spell:15976} bleed, stand at range. Tanks face Razorlash away from others.",
			{
				role = DAMAGE,
				"Melee behind Razorlash, ranged at max range."
			},
			{
				role = HEALER,
				"Manage bleed, heal at range."
			},
			{
				role = TANK,
				"Face Razorlash away, simple tanking."
			}
		},
		abilities = {
		}
	},
	{
		name = "Lord Vyletongue",
		defeated = 0,
		encounterID = 12236,
		level = 47,
		creatureType = "Demon",
		classification = "Elite",
		portrait = 607699,
		loot = {
			{ id = 17754, seasonFilter = "all" },
			{ id = 17752, seasonFilter = "all" },
			{ id = 17755, seasonFilter = "all" },
			{ id = 275864, filter = "forever" }, -- Putridus Wall
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		overview = {
			"Lord Vyletongue is a sinister satyr who has established a stronghold within Maraudon's inner sanctum. His dark sorcery and malevolent presence have corrupted the once-pure heart of the cavern. Lord Vyletongue's presence in Maraudon symbolizes the insidious influence of the Burning Legion on the sacred earth.",
			{ heading = "Overview" },
			"Focus Vyletongue, then adds. Stack to prevent {spell:14443}, manage {spell:1953} blinks. Healers stack, focus tank. Tanks manage Vyletongue and adds, stack.",
			{
				role = DAMAGE,
				"Focus Vyletongue, manage adds. Stack to prevent {spell:14443}."
			},
			{
				role = HEALER,
				"Heal tank, stack with group. Watch {spell:14443}."
			},
			{
				role = TANK,
				"Tank Vyletongue and adds, manage {spell:1953} blinks."
			}
		},
		abilities = {
			-- Abilities details go here
		}
	},
	{
		name = "Celebras the Cursed",
		defeated = 0,
		encounterID = 12225,
		level = 49,
		creatureType = "Humanoid",
		classification = "Elite",
		portrait = 607562,
		loot = {
			{ id = 17738, seasonFilter = "all" },
			{ id = 17739, seasonFilter = "all" },
			{ id = 17740, seasonFilter = "all" },
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		overview = {
			"Celebras the Cursed is a tragic figure who was once a guardian of Maraudon but has been twisted by corruption. His existence within the sacred cavern is a poignant reminder of the cataclysmic events that have befallen the area. Celebras's presence in Maraudon symbolizes the desperate struggle to restore balance and purity to the cavern's depths.",
			{ heading = "Overview" },
			"Focus Celebras, manage adds, use interrupts. Healers focus tank, manage {spell:12747} and {spell:21793}. Tanks tank Celebras and adds, coordinate interrupts.",
			{
				role = DAMAGE,
				"Focus Celebras, manage adds, interrupt spells."
			},
			{
				role = HEALER,
				"Heal tank, manage {spell:12747} and {spell:21793}."
			},
			{
				role = TANK,
				"Tank Celebras and adds, use interrupts."
			}
		},
		abilities = {
			-- Abilities details go here
		}
	},
	{
		name = "Landslide",
		defeated = 0,
		encounterID = 12203,
		level = 50,
		creatureType = "Giant",
		classification = "Elite",
		portrait = 607684,
		loot = {
			{ id = 17737, seasonFilter = "all" },
			{ id = 17943, seasonFilter = "all" },
			{ id = 17734, seasonFilter = "all" },
			{ id = 17736, seasonFilter = "all" },
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		overview = {
			"Landslide is a colossal earth elemental that roams the rocky passages of Maraudon's inner sanctum. Its immense size and destructive force have reshaped the underground terrain, turning it into a treacherous labyrinth. Landslide's presence within Maraudon reflects the elemental upheaval that has gripped the subterranean caverns.",
			{ heading = "Overview" },
			"Focus Landslide, manage adds, ranged at max range. Healers heal from distance, manage adds. Tanks engage Landslide, manage adds, back to wall.",
			{
				role = DAMAGE,
				"Focus Landslide, manage adds, ranged at max range."
			},
			{
				role = HEALER,
				"Heal from distance, manage adds."
			},
			{
				role = TANK,
				"Engage Landslide, manage adds, back to wall."
			}
		},
		abilities = {
		}
	},
	{
		name = "Tinkerer Gizlock",
		defeated = 0,
		encounterID = 13601,
		level = 50,
		creatureType = "Humanoid",
		classification = "Elite",
		portrait = 607796,
		loot = {
			{ id = 17718, seasonFilter = "all" },
			{ id = 17719, seasonFilter = "all" },
			{ id = 17717, seasonFilter = "all" },
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		overview = {
			"Tinkerer Gizlock is a cunning goblin engineer who has established a workshop within Maraudon's inner sanctum. His ingenious gadgets and destructive creations have added chaos to the cavern's already tumultuous environment. Tinkerer Gizlock's presence in Maraudon represents the volatile combination of goblin innovation and the cavern's inherent dangers.",
			{ heading = "Overview" },
			"Damage dealers stack behind Gizlock, avoid {spell:13183} and {spell:6660}. Healers stack, heal tank, watch for {spell:8858}. Tanks face Gizlock away, maintain threat.",
			{
				role = DAMAGE,
				"Stack behind Gizlock, avoid {spell:13183} and {spell:6660}."
			},
			{
				role = HEALER,
				"Stack with damage dealers, heal tank, watch for {spell:8858}."
			},
			{
				role = TANK,
				"Face Gizlock away, maintain threat."
			}
		},
		abilities = {
		}
	},
	{
		name = "Rotgrip",
		defeated = 0,
		encounterID = 13596,
		level = 50,
		creatureType = "Beast",
		classification = "Elite",
		portrait = 607761,
		loot = {
			{ id = 17728, seasonFilter = "all" },
			{ id = 17730, seasonFilter = "all" },
			{ id = 17732, seasonFilter = "all" },
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		overview = {
			"Rotgrip is a monstrous and ravenous hydra that lurks within the murky waters of Maraudon's inner sanctum. Its multiple heads and insatiable appetite have made it a feared inhabitant of the subterranean pools. Rotgrip's presence within Maraudon underscores the dangerous and diverse wildlife that inhabits the cavern.",
			{ heading = "Overview" },
			"Maximize damage, avoid threat. Healers focus tank, manage {spell:16495}. Tanks use ranged pull, face Rotgrip away, use defensive cooldowns.",
			{
				role = DAMAGE,
				"Maximize damage, manage threat, use {spell:5697} or {spell:131}."
			},
			{
				role = HEALER,
				"Focus tank, manage {spell:16495} bleed."
			},
			{
				role = TANK,
				"Ranged pull, face away, use defensive cooldowns."
			}
		},
		abilities = {
		}
	},
	{
		name = "Princess Theradras",
		defeated = 0,
		encounterID = 12201,
		level = 51,
		creatureType = "Elemental",
		classification = "Elite",
		portrait = 607747,
		loot = {
			{ id = 17713, seasonFilter = "all" },
			{ id = 17714, seasonFilter = "all" },
			{ id = 17710, seasonFilter = "all" },
			{ id = 17711, seasonFilter = "all" },
			{ id = 17715, seasonFilter = "all" },
			{ id = 17707, seasonFilter = "all" },
			{ id = 17766, seasonFilter = "all" },
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {
			{ id = 223964, seasonFilter = "exclusive" },
			{ id = 17780, seasonFilter = "restricted" },
		},
		extremelyRareLoot = {},
		overview = {
			"Princess Theradras is a powerful earth elemental lordess who has claimed Maraudon as her domain. Her dominion over the sacred cavern and her dark ambitions have made her a formidable and reviled figure. Princess Theradras's presence in Maraudon represents the ongoing struggle to cleanse and purify the cavern's depths.",
			{ heading = "Overview" },
			"Damage dealers manage {spell:21868}, avoid {spell:9483}, use fear break. Healers heal at range, manage {spell:6346} or {spell:8143}. Tanks face Theradras away, manage {spell:18499}.",
			{
				role = DAMAGE,
				"Manage {spell:21868}, avoid {spell:9483}, use fear break."
			},
			{
				role = HEALER,
				"Heal at range, manage {spell:6346} or {spell:8143}."
			},
			{
				role = TANK,
				"Face Theradras away, manage {spell:18499}."
			}
		},
		abilities = {
		}
	}
})
