--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: TomCat / TomCat's Gaming
]]
select(2, ...).SetupGlobalFacade()

InstanceService.AddDungeon({
	name = "Stratholme",
	instanceID = 236,
	minLevel = 37,
	levelRange = { 58, 60 },
	thumbnail = 608216,
	icon = 136359,
	splash = 608255,
	mapID = 329,
	seasonFilter = "all",
	overview = "Stratholme was once the jewel of northern Lordaeron, but today it is remembered for its harrowing fall to ruin. It was here that Prince Arthas turned his back on the noble paladin Uther Lightbringer, slaughtering countless residents believed to be infected with the horrific plague of undeath. Ever since, cursed Stratholme has been marred by death, betrayal, and hopelessness.",
	{
		name = "Skul",
		defeated = 0,
		encounterID = 10393,
		level = 58,
		creatureType = "Undead",
		classification = "Rare Elite",
		portrait = 607804,
		loot = {
			{ id = 13395, seasonFilter = "all" },
			{ id = 13394, seasonFilter = "all" },
			{ id = 13396, seasonFilter = "all" },
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 10393 },
		overview = {
			"Skul, the Necropolis' caretaker, is a loyal servant of the Scourge and is responsible for overseeing the undead within Stratholme. He is known for his eerie demeanor and his role as a sentinel of the cursed city. Skul's presence within Stratholme reflects the grim authority of the Scourge over the city's ruins.",
			{ heading = "Overview" },
			"Skul is a rare mob who spawns near the main entrance of Stratholme. Damage dealers should interrupt SKu's abilities and let the tank handle threat, healers keep the tank's health topped up.",
			{
				role = DAMAGE,
				"Try to interrupt Skul's abilities as much as possible. Let your tank maintain threat while you take Skul down.",
			},
			{
				role = HEALER,
				"Keep your tank health topped up as much as possible.",
			},
			{
				role = TANK,
				"This encounter is essentially a simple tank encounter. Interrupt Skul's abilities as much as possible.",
			}
		},
		abilities = {
		}
	},
	{
		name = "Hearthsinger Forresten",
		defeated = 0,
		encounterID = 10558,
		level = 57,
		creatureType = "Undead",
		classification = "Rare Elite",
		portrait = I.UIEJBossHearthsingerForresten,
		loot = {
			{ id = 16682, seasonFilter = "all" },
			{ id = 13384, seasonFilter = "all" },
			{ id = 13378, seasonFilter = "all" },
			{ id = 13383, seasonFilter = "all" },
			{ id = 13379, seasonFilter = "all" },
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 10558 },
		overview = {
			"Hearthsinger Forresten was once a renowned bard and entertainer in Stratholme before its fall. However, he succumbed to the plague and now roams the city as a tormented spirit, seeking to relive his past glory. Forresten's presence within Stratholme reflects the tragedy and despair that befell its inhabitants.",
			{ heading = "Overview" },
			"Hearthsinger Forresten, a rare mob, spawns near Fras Siabi or on Market Row. Damage dealers should disperse to lessen {spell:2643} impact and control {spell:16798} sleep. Healers must maintain tank health, use shields wisely, and anticipate sleep effects. Tanks should keep Forresten away from patrols and recover threat swiftly after sleep disruptions.",
			{
				role = DAMAGE,
				"Avoid stacking and be ready for an 8 second sleep from {spell:16798} while spreading out to minimize hits from {spell:2643}.",
			},
			{
				role = HEALER,
				"Maintain the tank's health and shield them without impacting threat, and be prepared for sleep from {spell:16798}, while staying spread out to evade {spell:2643}.",
			},
			{
				role = TANK,
				"Tank Hearthsinger Forresten away from patrol, quickly recover from the sleep effect of {spell:16798}, and regain threat.",
			}
		},
		abilities = {
		}
	},
	{
		name = "The Unforgiven",
		defeated = 0,
		encounterID = 10516,
		level = 57,
		creatureType = "Undead",
		classification = "Elite",
		portrait = 607792,
		loot = {
			{ id = 13404, seasonFilter = "all" },
			{ id = 13408, seasonFilter = "all" },
			{ id = 13409, seasonFilter = "all" },
			{ id = 13405, seasonFilter = "all" },
			{ id = 16717, seasonFilter = "all" },
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 10516 },
		overview = {
			"The Unforgiven is a vengeful spirit who dwells within Stratholme, driven by a burning desire for retribution against those he deems responsible for his suffering. His presence reflects the lingering torment and anger that permeate the cursed city.",
			{ heading = "Overview" },
			"The Unforgiven is an undead spirit who will spawn some non-elite adds when engaged. Damage dealers should prioritize adds before attacking The Unforgiven, healers need to maintain everyone's health, tanks should secure threat on The Unforgiven while damage dealers handle the adds.",
			{
				role = DAMAGE,
				"Prioritize defeating the adds before attacking The Unforgiven, ensuring the tank has established threat first.",
			},
			{
				role = HEALER,
				"Keep everyone's health up as damage dealers target the adds, focusing on the tank once the adds are defeated.",
			},
			{
				role = TANK,
				"Establish threat on The Unforgiven while damage dealers eliminate the adds, simplifying the encounter afterward.",
			}
		},
		abilities = {
		}
	},
	{
		name = "Postmaster Malown",
		defeated = 0,
		encounterID = 11143,
		level = 60,
		creatureType = "Undead",
		classification = "Elite",
		portrait = I.UIEJBossPostmasterMalown,
		loot = {
			{ id = 13393, seasonFilter = "all" },
			{ id = 13390, seasonFilter = "all" },
			{ id = 13392, seasonFilter = "all" },
			{ id = 13391, seasonFilter = "all" },
			{ id = 13389, seasonFilter = "all" },
			{ id = 13388, seasonFilter = "all" },
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 11143 },
		overview = {
			"Postmaster Malown was once responsible for Stratholme's mail service before its fall to the Scourge. He has been transformed into a malevolent undead postmaster who now haunts the city's post office. Malown's presence reflects the perversion of everyday life within Stratholme by the Scourge.",
			{ heading = "Overview" },
			"Postmaster Malown appears after the third mailbox in Stratholme is opened with a Market Row Postbox Key, dropped by the Stratholme Curier. Malown, accompanied by three Undead Postmen applying Wailing Dead stacks, can be controlled with {spell:19725} or {spell:11444}. Damage dealers should control adds, healers should manage high tank damage and dispel {spell:411959} promptly, while tanks separate Malown from controlled adds and maintain threat on all mobs.",
			{
				role = DAMAGE,
				"Apply crowd control on adds, prioritize non-crowd controllable adds first before focusing on Postmaster Malown, and decurse party members if possible.",
			},
			{
				role = HEALER,
				"Manage heavy tank damage due to limited crowd control on adds, quickly dispel {spell:411959}, and decurse as needed.",
			},
			{
				role = TANK,
				"Separate Postmaster Malown from crowd-controlled adds, maintain threat on all engaged mobs, allowing damage dealers to focus on adds before Postmaster Malown.",
			}
		},
		abilities = {
		}
	},
	{
		name = "Timmy the Cruel",
		defeated = 0,
		encounterID = 10808,
		level = 58,
		creatureType = "Undead",
		classification = "Rare Elite",
		portrait = 607795,
		loot = {
			{ id = 13403, seasonFilter = "all" },
			{ id = 16724, seasonFilter = "all" },
			{ id = 13401, seasonFilter = "all" },
			{ id = 13402, seasonFilter = "all" },
			{ id = 13400, seasonFilter = "all" },
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 10808 },
		overview = {
			"Timmy the Cruel is a tormented child spirit who wanders the streets of Stratholme, consumed by the darkness that plagues the city. His presence reflects the tragedy of innocent lives lost during the city's fall to the Scourge.",
			{ heading = "Overview" },
			"Timmy the Cruel emerges from the left of the courtyard after all mobs outside the Scarlet domain are defeated. Damage dealers should let the tank establish threat. Healers should prioritize tank health, especially during Timmy's {spell:425415} phase. Tanks should maintain threat for optimal damage dealer output.",
			{
				role = DAMAGE,
				"Wait for the tank to establish threat, then focus on maximizing damage output.",
			},
			{
				role = HEALER,
				"Ensure the tank's health is fully replenished, particularly during Timmy's use of {spell:425415}.",
			},
			{
				role = TANK,
				"Maintain threat, enabling damage dealers to optimize their damage output.",
			}
		},
		abilities = {
		}
	},
	{
		name = "Malor the Zealous",
		filter = "forever",
		defeated = 0,
		encounterID = 476,
		optional = true,
		level = 60,
		creatureType = "Humanoid",
		classification = "Elite",
		loot = {
			{ id = 276397, filter = "forever" }, -- Hand of the Zealous
			{ id = 276398, filter = "forever" }, -- Scarlet Malice
			{ id = 276399, filter = "forever" }, -- Plate of the Scarlet Bastion
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 11032 },
	},
	{
		name = "Cannon Master Willey",
		defeated = 0,
		encounterID = 10997,
		level = 60,
		creatureType = "Humanoid",
		classification = "Elite",
		portrait = I.UIEJBossCannonMasterWilley,
		loot = {
			{ id = 22405, seasonFilter = "all" },
			{ id = 22407, seasonFilter = "all" },
			{ id = 22403, seasonFilter = "all" },
			{ id = 22404, seasonFilter = "all" },
			{ id = 22406, seasonFilter = "all" },
			{ id = 18721, seasonFilter = "all" },
			{ id = 13382, seasonFilter = "all" },
			{ id = 13381, seasonFilter = "all" },
			{ id = 16708, seasonFilter = "all" },
			{ id = 13380, seasonFilter = "all" },
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 10997 },
		overview = {
			"Cannon Master Willey was once a skilled engineer in Stratholme, responsible for the city's defenses. In undeath, he has been transformed into a fearsome cannon master who guards the city's gates. Willey's presence reflects the militarization and fortification of Stratholme by the Scourge.",
			{ heading = "Overview" },
			"Cannon Master Willey spawns adds which will need to be either crowd controlled or defeated quickly. You can also pick up a cannon ball in the room and fire it from one of the cannons in the room to deal significant damage to the adds.",
			{
				role = DAMAGE,
				"Focus your damage output on the boss. When adds spawns, crowd control them or utilize the cannons in the room to defeat them.",
			},
			{
				role = HEALER,
				"Keep your distance from the boss during the encounter so that the adds do not run straight to you when they spawn. Make sure to stand behind the cannon.",
			},
			{
				role = TANK,
				"Keep Willey aggroed and away from the groupm, be ready to pickup adds when they spawn.",
			}
		},
		abilities = {
		}
	},
	{
		name = "Archivist Galford",
		defeated = 0,
		encounterID = 10811,
		level = 60,
		creatureType = "Humanoid",
		classification = "Elite",
		portrait = I.UIEJBossArchivistGalford,
		loot = {
			{ id = 13386, seasonFilter = "all" },
			{ id = 18716, seasonFilter = "all" },
			{ id = 16692, seasonFilter = "all" },
			{ id = 13385, seasonFilter = "all" },
			{ id = 13387, seasonFilter = "all" },
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 10811 },
		overview = {
			"Archivist Galford was once a scholar and historian in Stratholme, responsible for preserving its knowledge and history. In undeath, he has been transformed into a malevolent archivist who guards the city's secrets. Galford's presence reflects the corruption of knowledge and the manipulation of history by the Scourge.",
			{ heading = "Overview" },
			"Archivist Galford is located in his own library across from the final chamber of the Crimson Domain. Engage Archivist in his room and have the group spread out while bringing Galford down.",
			{
				role = DAMAGE,
				"Utilize any self healing or defensive cooldowns as necessary.",
			},
			{
				role = HEALER,
				"Rotate your healing accordingly. Focus the tank, and try to place shield or heal over time effects on your party members. Any member of the party may be targeted with {spell:17293}. If the tank is targeted, the boss may choose to switch targets until the tank gets threat back.",
			},
			{
				role = TANK,
				"Focus Galford. It is possible that you will be targeted by {spell:17293}. Make sure to get threat back as quickly as possible when it wears off.",
			}
		},
		abilities = {
		}
	},
	{
		name = "Balnazzar",
		defeated = 0,
		encounterID = 10813,
		level = 62,
		creatureType = "Demon",
		classification = "Elite",
		portrait = 607551,
		loot = {
			{ id = 22334, seasonFilter = "all" },
			{ id = 13348, seasonFilter = "all" },
			{ id = 13369, seasonFilter = "all" },
			{ id = 13359, seasonFilter = "all" },
			{ id = 13360, seasonFilter = "all" },
			{ id = 12103, seasonFilter = "all" },
			{ id = 13358, seasonFilter = "all" },
			{ id = 16725, seasonFilter = "all" },
			{ id = 18717, seasonFilter = "all" },
			{ id = 18718, seasonFilter = "all" },
			{ id = 18720, seasonFilter = "all" },
			{ id = 22334, seasonFilter = "all" },
		},
		sharedLoot = {},
		rareLoot = {
			{ id = 228539, seasonFilter = "exclusive" },
			{ id = 13353, seasonFilter = "restricted" },
		},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 10812, 10813 },
		overview = {
			"Balnazzar is a powerful dreadlord and one of the dreadlords who manipulated the events that led to Stratholme's fall. He serves as a central figure in the Scourge's control of the city and its undead inhabitants. Balnazzar's presence reflects the malevolent influence of the Nathrezim over Stratholme.",
			{ heading = "Overview" },
			"The final encounter of Stratholme Live begins with with Grand Crusader Dathrophan. Just when the fight seems to be over, he will transform into the powerful demon Balnazzar.",
			{
				role = DAMAGE,
				"Balnazzar's {spell:9256} ability can be dispelled. {spell:22884} can be avoided if standing at maximum range.",
			},
			{
				role = HEALER,
				"The entire group will likely be taking damage at some point during this encounter, so try to keep everyone topped off. {spell:22884} can be outranged if you are at maximum distance from the boss. Dispel {spell:9256} from your party members if possible.",
			},
			{
				role = TANK,
				"Tank the boss in the middle of the room so that the group can spread out.",
			}
		},
		abilities = {
		}
	},
	{
		name = "Magistrate Barthilas",
		defeated = 0,
		encounterID = 10435,
		level = 58,
		creatureType = "Undead",
		classification = "Elite",
		portrait = 607704,
		loot = {
			{ id = 23198, seasonFilter = "all" },
			{ id = 18725, seasonFilter = "all" },
			{ id = 18726, seasonFilter = "all" },
			{ id = 18722, seasonFilter = "all" },
			{ id = 18727, seasonFilter = "all" },
			{ id = 13376, seasonFilter = "all" },
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 10435 },
		overview = {
			"Magistrate Barthilas was once a lawkeeper in Stratholme, responsible for maintaining order and justice. In undeath, he has become a malevolent magistrate who enforces the twisted laws of the Scourge. Barthilas's presence reflects the perversion of justice and order within the cursed city.",
			{ heading = "Overview" },
			"Magistrate Barthilas is either located near the church at the beginning of the instance, or just before the courtyard where you fight Ramstein. Barthilas drops the Key to the City which gets you in the back gate.",
			{
				role = DAMAGE,
				"For damage dealers, this fight is essentially a straight forward encounter, let the tank establish threat, then maximize your damage output on the boss.",
			},
			{
				role = HEALER,
				"While healing this fight, the entire group may take damage from {spell:10887}, but in general only the tank should be taking damage from the boss.",
			},
			{
				role = TANK,
				"Position Barthilas facing away from the group and towards a wall so that his {spell:14099} does not knock you into other mobs.",
			}
		},
		abilities = {
		}
	},
	{
		name = "Stonespine",
		defeated = 0,
		encounterID = 10809,
		level = 60,
		creatureType = "Undead",
		classification = "Rare Elite",
		portrait = 607675,
		loot = {
			{ id = 13954, seasonFilter = "all" },
			{ id = 13397, seasonFilter = "all" },
			{ id = 13399, seasonFilter = "all" },
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 10809 },
		overview = {
			"Stonespine is a monstrous and undead giant who guards the corridors of Stratholme with brute strength. He is known for his formidable presence and his role as a sentinel of the city's depths. Stonespine's presence reflects the overwhelming power of the Scourge within the cursed city.",
			{ heading = "Overview" },
			"Stonespine is a rare spawn that partols around the area between Nerub'enkan and Baroness Anastari's ziggurats.",
			{
				role = DAMAGE,
				"This rare mob is a simple encounter. Let the tank establish threat, then maximize your damage output on the boss.",
			},
			{
				role = HEALER,
				"Only the tank should be taking damage during this encounter. Keep an eye out for {spell:14331} and do your best to heal through the bleed effect.",
			},
			{
				role = TANK,
				"Tanking this rare mob is nothing out of the ordinary. Pull it away from areas where other mobs are patrolling and use defensive cooldowns to handle the {spell:14331} bleed effect.",
			}
		},
		abilities = {
		}
	},
	{
		name = "Nerub'enkan",
		defeated = 0,
		encounterID = 10437,
		level = 60,
		creatureType = "Undead",
		classification = "Elite",
		portrait = 607724,
		loot = {
			{ id = 16675, seasonFilter = "all" },
			{ id = 18738, seasonFilter = "all" },
			{ id = 18739, seasonFilter = "all" },
			{ id = 13529, seasonFilter = "all" },
			{ id = 18740, seasonFilter = "all" },
			{ id = 13531, seasonFilter = "all" },
			{ id = 13530, seasonFilter = "all" },
			{ id = 13532, seasonFilter = "all" },
			{ id = 13533, seasonFilter = "all" },
			{ id = 13508, seasonFilter = "all" },
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 10437 },
		overview = {
			"Nerub'enkan is an undead nerubian who has been twisted and enslaved by the Scourge to guard Stratholme's inner chambers. He is known for his ruthless nature and his role as a sentinel of the city's depths. Nerub'enkan's presence reflects the corruption of the nerubian race by the dark forces that control the city.",
			{ heading = "Overview" },
			"Nerub'enkan stands at the top of the first msall ziggurat you encounter off to the left. Be sure to clear any groups of hostile mobs in the area before engaging Nerb'enkan, as it will complicate the encounter to include them at the same time. After defeating the boss, be sure to clear the Thuzodin Acolytes within the ziggurat.",
			{
				role = DAMAGE,
				"When Nerub'enkan spawns adds from {spell:16418} and {spell:17235}, utilize AoE effects to damage them along with the boss. They don't have much health or deal much damage. Focus your damage on the boss without overtaking the primary threat position from the tank.",
			},
			{
				role = HEALER,
				"While healing this encounter, keep your istance as best as possible while remaining within line of sight. The ramp of the ziggurat with the high ledges can make this challenging at times.",
			},
			{
				role = TANK,
				"Tank Nerub'enkan at the top of the ramp of the ziggurat where it already stands. Try to be sure you are always in line of sight of your healer. When adds spawn, utilize AoE effects to establish some threat on them. Escape {spell:4962} if possible, but you should be able to maintain threat while snared.",
			}
		},
		abilities = {
		}
	},
	{
		name = "Black Guard Swordsmith",
		defeated = 0,
		encounterID = 11121,
		level = "61-62",
		creatureType = "Undead",
		classification = "Elite",
		portrait = I.UIEJBossBlackGuardSwordsmith,
		loot = {
			{ id = 18783, seasonFilter = "all" },
			{ id = 276434, filter = "forever" }, -- Black Guard Skullcap
			{ id = 276455, filter = "forever" }, -- Swordsmith Mitts
			{ id = 276456, filter = "forever" }, -- Plague Defiled Buckler
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 11121 },
		overview = {
			"The Black Guard Swordsmith is an undead blacksmith who forges deadly weapons for the Scourge within Stratholme. He is known for his skill in crafting blades of death and his role as a weapon forger. The Swordsmith's presence reflects the Scourge's relentless pursuit of arms and power within the city.",
			{ heading = "Overview" },
			"The Black Guard Swordsmith will spawn if someone clicks on the pattern on the ground. This will easily happen if a party member doesn't realize what will happen so this boss usually comes as an unexpected add while the party is pulling regular mob packs.",
			{
				role = DAMAGE,
				"To help the party out don't click on the pattern in the middle of a fight with mob packs. If you want to kill him then announce it to the party.",
			},
			{
				role = HEALER,
				"This encounter is more like a surprise add than a boss. Stay alert to identify it and provide necessary healing.",
			},
			{
				role = TANK,
				"Stay alert to identify the Black Guard Swordsmith and pick him up as soon as possible.",
			}
		},
		abilities = {
		}
	},
	{
		name = "Crimson Hammersmith",
		filter = "forever",
		defeated = 0,
		encounterID = 2796,
		optional = true,
		level = 60,
		creatureType = "Humanoid",
		classification = "Elite",
		loot = {
			{ id = 276403, filter = "forever" }, -- Scarlet Bonebreaker
			{ id = 276404, filter = "forever" }, -- Masterwork Crimson Hammer
			{ id = 276419, filter = "forever" }, -- Lightcrest Hammer
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 11120 },
	},
	{
		name = "Ezra Grimm",
		filter = "forever",
		defeated = 0,
		encounterID = 2797,
		optional = true,
		level = 61,
		creatureType = "Undead",
		classification = "Elite",
		loot = {
			{ id = 276394, filter = "forever" }, -- Luxurious Smoking Jacket
			{ id = 276395, filter = "forever" }, -- Grimm's Packing Gloves
			{ id = 276396, filter = "forever" }, -- Ezra's Seal of Authenticity
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 11058 },
	},
	{
		name = "Maleki the Pallid",
		defeated = 0,
		encounterID = 10438,
		level = 61,
		creatureType = "Humanoid",
		classification = "Elite",
		portrait = 607707,
		loot = {
			{ id = 18737, seasonFilter = "all" },
			{ id = 16691, seasonFilter = "all" },
			{ id = 18735, seasonFilter = "all" },
			{ id = 18734, seasonFilter = "all" },
			{ id = 13524, seasonFilter = "all" },
			{ id = 13509, seasonFilter = "all" },
			{ id = 13526, seasonFilter = "all" },
			{ id = 13525, seasonFilter = "all" },
			{ id = 13527, seasonFilter = "all" },
			{ id = 13528, seasonFilter = "all" },
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 10438 },
		overview = {
			"Maleki the Pallid is a sinister and powerful undead sorcerer who serves as a guardian of Stratholme's inner chambers. He is known for his mastery of dark magic and his role as a sentinel of the city's depths. Maleki's presence reflects the malevolent and arcane forces that infest the cursed city.",
			{ heading = "Overview" },
			"Maleki the Pallid stands atop the third and final ziggurat. Maleki hits hard but he is easier than the other two bosses. Just make sure to not get adds during the encounter.",
			{
				role = DAMAGE,
				"Allow for the tank to establish threat, then begin your damage rotation. Interrupt {spell:13439} and {spell:16375} as much as possible. {spell:16869} will be cast on the tank, and the second highest damage dealer will get threat from the boss. Be prepared to self heal, use defensive cooldowns, or drop threat if possible.",
			},
			{
				role = HEALER,
				"The only member of the party that should be taking damage is the tank, so keep them topped off. When Maleki uses {spell:16869} on the tank, the boss will change targets to another party member. Do your best to keep them alive until the tank is freed 6 seconds later and can pick the boss back up.",
			},
			{
				role = TANK,
				"Maleki actually hits pretty hard, so utilize your defensive cooldowns as necessary. Interrupt {spell:16375} and {spell:13439} if possible. He will use {spell:16869} against the primary threat target, which should be the tank. As soon as you are free, taunt the boss back and reestablish threat.",
			}
		},
		abilities = {
		}
	},
	{
		name = "Baroness Anastari",
		defeated = 0,
		encounterID = 10436,
		level = 59,
		creatureType = "Undead",
		classification = "Elite",
		portrait = 607553,
		loot = {
			{ id = 18728, seasonFilter = "all" },
			{ id = 13534, seasonFilter = "all" },
			{ id = 16704, seasonFilter = "all" },
			{ id = 18729, seasonFilter = "all" },
			{ id = 18730, seasonFilter = "all" },
			{ id = 13538, seasonFilter = "all" },
			{ id = 13539, seasonFilter = "all" },
			{ id = 13514, seasonFilter = "all" },
			{ id = 13537, seasonFilter = "all" },
			{ id = 13535, seasonFilter = "all" },
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 10436 },
		overview = {
			"Baroness Anastari is an elegant and deadly undead noble who was once a prominent figure in Stratholme's aristocracy. In undeath, she has become a malevolent baroness who commands the undead with regal authority. Anastari's presence reflects the perversion of nobility and power by the Scourge.",
			{ heading = "Overview" },
			"Baroness Anastari, a banshee atop the second ziggurat, uses {spell:17244} to control group members, who must be damaged to 50% health to break free. She also uses {spell:15487} and {spell:5884}. Damage dealers should focus on Anastari, switching to controlled members when necessary, and decurse {spell:5884} if possible. Healers should keep everyone healthy, especially after {spell:17244}, and decurse {spell:5884} if possible. Tanks should keep Anastari's attention, switching to controlled members when necessary.",
			{
				role = DAMAGE,
				"Once the tank has threat, use damage cooldowns. Focus on Anastari, but switch to controlled members when necessary. Decurse {spell:5884} if possible. Be aware of {spell:15487}.",
			},
			{
				role = HEALER,
				"Maintain party health, especially after {spell:17244}. Decurse {spell:5884} if possible. Be prepared for {spell:15487}.",
			},
			{
				role = TANK,
				"Tank Anastari at the ziggurat top. Switch to controlled members when necessary, then regain Anastari's attention.",
			}
		},
		abilities = {
		}
	},
	{
		name = "Ramstein the Gorger",
		defeated = 0,
		encounterID = 10439,
		level = 61,
		creatureType = "Undead",
		classification = "Elite",
		portrait = 607752,
		loot = {
			{ id = 13373, seasonFilter = "all" },
			{ id = 18723, seasonFilter = "all" },
			{ id = 13375, seasonFilter = "all" },
			{ id = 16737, seasonFilter = "all" },
			{ id = 13515, seasonFilter = "all" },
			{ id = 13372, seasonFilter = "all" },
			{ id = 13374, seasonFilter = "all" },
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 10439 },
		overview = {
			"Ramstein the Gorger is a monstrous and grotesque abomination who dwells within the depths of Stratholme. He is known for his insatiable appetite for flesh and his role as a guardian of the city's catacombs. Ramstein's presence reflects the grotesque and horrifying creations of the Scourge.",
			{ heading = "Overview" },
			"Ramstein the Gorger appears in the courtyard before Baron Rivendare's room after all courtyard abominations are defeated. Ramstein hits hard and has a threat drop mechanic. Damage dealers should manage threat carefully due to Ramstein's {spell:17307}, allowing a plate or ranged damage dealer to kite him if necessary. Healers should prepare heals for the damage dealer Ramstein will switch to when he casts {spell:17307}, keeping all party members as healthy as possible. Tanks should pull Ramstein away from the group, establish threat, and have a taunt ready for when Ramstein uses {spell:17307}.",
			{
				role = DAMAGE,
				"Pay careful attention to threat during this encounter, as Ramstein's {spell:17307} ability will switch his primary target to whoever is in the secondary threat position. Try to let this be either a plate damage dealer or a ranged damage dealer who can kite him around for a little bit.",
			},
			{
				role = HEALER,
				"Prepare heals for whichever damage dealer Ramstein will switch to when he casts {spell:17307}. Keep all party members topped off as much as possible.",
			},
			{
				role = TANK,
				"The boss will enter the room once the last abomination has been cleared. Pull him away from the group and establish threat. Be sure you have a taunt ability prepared to get aggro back on the boss when he uses {spell:17307}.",
			}
		},
		abilities = {
		}
	},
	{
		name = "Baron Rivendare",
		defeated = 0,
		encounterID = 10440,
		level = 62,
		creatureType = "Undead",
		classification = "Elite",
		portrait = I.UIEJBossBaronRivendare,
		loot = {
			{ id = 22412, seasonFilter = "all" },
			{ id = 22409, seasonFilter = "all" },
			{ id = 22410, seasonFilter = "all" },
			{ id = 22411, seasonFilter = "all" },
			{ id = 22408, seasonFilter = "all" },
			{ id = 13349, seasonFilter = "all" },
			{ id = 13344, seasonFilter = "all" },
			{ id = 13345, seasonFilter = "all" },
			{ id = 13340, seasonFilter = "all" },
			{ id = 13346, seasonFilter = "all" },
			{ id = 13361, seasonFilter = "all" },
			{ id = 13368, seasonFilter = "all" },
			{ id = 16719, seasonFilter = "all" },
			{ id = 16678, seasonFilter = "all" },
			{ id = 16687, seasonFilter = "all" },
			{ id = 16728, seasonFilter = "all" },
			{ id = 16694, seasonFilter = "all" },
			{ id = 16709, seasonFilter = "all" },
			{ id = 16668, seasonFilter = "all" },
			{ id = 16699, seasonFilter = "all" },
			{ id = 16732, seasonFilter = "all" },
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {
			{ id = 228543, seasonFilter = "sod" },
			{ id = 13505, seasonFilter = "restricted" },
			{ id = 13335, seasonFilter = "all" },
		},
		npcs = { 10440 },
		overview = {
			"Baron Rivendare is a powerful and ruthless undead noble who serves as the master of Stratholme. He is responsible for maintaining the Scourge's control over the cursed city. Rivendare's presence reflects the central authority of the Scourge within Stratholme.",
			{ heading = "Overview" },
			"Baron Rivendare, the final boss of Stratholme Undead, challenges the group with spell, reducing healing on the tank, and spell, damaging all nearby party members. Ranged damage dealers should stay at maximum range, prioritizing skeleton adds over the boss. Melee should stay behind Rivendare to avoid spell. Healers should maintain distance, use healing cooldowns when the tank is affected by spell, and consistently heal melee players affected by spell. Tanks should position Rivendare away from the group, use defensive cooldowns for spell, and trust damage dealers to handle skeleton adds.",
			{
				role = DAMAGE,
				"Ranged dealers should stay at maximum range on the room's left side. Prioritize skeleton adds over the boss. Melee should stay behind Rivendare to avoid spell.",
			},
			{
				role = HEALER,
				"Stay with ranged dealers at maximum distance from Rivendare. Use healing cooldowns when the tank is affected by spell. Consistently heal melee players affected by spell.",
			},
			{
				role = TANK,
				"Engage Rivendare with the group, positioning him at the room's back right side. Use defensive cooldowns for spell. Trust DPS to handle skeleton adds and avoid turning Rivendare or exposing the group to spell.",
			}
		},
		abilities = {
		}
	},
	{
		name = "Jarien and Sothos",
		filter = "forever",
		defeated = 0,
		encounterID = 3760,
		optional = true,
		loot = {},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = {},
	},
})
