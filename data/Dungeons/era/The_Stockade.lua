--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: TomCat / TomCat's Gaming
]]
select(2, ...).SetupGlobalFacade()

InstanceService.AddDungeon({
	name = "Stormwind Stockade",
	instanceID = 238,
	minLevel = 15,
	levelRange = { 24, 32 },
	thumbnail = 608223,
	icon = 136358,
	splash = 608262,
	mapID = 34,
	seasonFilter  = "all",
	side = "Alliance",
	overview = "Stormwind Stockade is a closely guarded prison built beneath the canals of Stormwind City. Warden Thelwater keeps watch over the stockade and the highly dangerous criminals who call it home. Recently, the inmates revolted, overthrowing their guards and plunging the prison into a state of pandemonium.",
	{
		name = "Targorr the Dread",
		defeated = 0,
		encounterID = 1696,
		level = 24,
		creatureType = "Humanoid",
		classification = "Elite",
		portrait = I.UIEJBossTargorrTheDread,
		loot = {
			{ id = 273804, filter = "forever" }, -- Executioner Mantle
			{ id = 273805, filter = "forever" }, -- Blackrock Harness
			{ id = 273806, filter = "forever" }, -- Dark Horde Band
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = {},
		overview = {
			"Targorr the Dread is a menacing ogre warden who presides over the prisoners within the Stockade. Known for his ruthless and oppressive rule, he represents the brutal authority of the prison's wardens. Targorr's presence within the Stockade reflects the grim and unforgiving environment in which the inmates are held.",
			{ heading = "Overview" },
			"Targorr the Dread is not officially accompanied by any other monsters, but nearby Defias will often join the fight.",
			{
				role = DAMAGE,
				"Damage dealers should do as much damage as possible while watching their threat. Focus on killing the adds before engaging Targorr the Dread.",
			},
			{
				role = HEALER,
				"Focus your healing on the tank.",
			},
			{
				role = TANK,
				"Tank should focus on doing as much threat as possible. so the damage dealers can go all-out.",
			}
		},
		abilities = {
		}
	},
	{
		name = "Kam Deepfury",
		defeated = 0,
		encounterID = 1666,
		level = 27,
		creatureType = "Humanoid",
		classification = "Elite",
		portrait = I.UIEJBossKamDeepfury,
		loot = {
			{ id = 273807, filter = "forever" }, -- Demolition Girdle
			{ id = 273808, filter = "forever" }, -- Bridgebreaker Bindings
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = { 1666 },
		overview = {
			"Kam Deepfury is a corrupt dwarf officer who has aligned himself with the criminal elements within the Stockade. He serves as an enforcer for the corrupt leadership and has a reputation for brutality. Kam's presence in the Stockade reflects the mingling of criminal elements with the prison's staff.",
			{ heading = "Overview" },
			"Kam Deepfury is not officially accompanied by any other mobs, but nearby defias will often join the fight. Kam Deepfury does a high amount of damage while also frequently stunning his target with {spell:8242}.",
			{
				role = DAMAGE,
				"Do as much damage as possible while watching your threat. Damage dealers should focus on killing the adds before Kam Deepfury.",
			},
			{
				role = HEALER,
				"Focus your healing on the tank. Healers should keep track of their mana, as Kam Deepfury can deal significant damage to the party.",
			},
			{
				role = TANK,
				"Kam Deepfury does a high amount of damage while also frequently stunning his target with {spell:8242}.",
				"Tanks should be aware that an early stun can make holding aggro tricky.",
			}
		},
		abilities = {
		}
	},
	{
		name = "Hamhock",
		defeated = 0,
		encounterID = 1717,
		level = 28,
		creatureType = "Humanoid",
		classification = "Elite",
		portrait = I.UIEJBossHamhock,
		loot = {
			{ id = 273809, filter = "forever" }, -- Hamhock's Cleaver
			{ id = 273810, filter = "forever" }, -- Ogre Grips
			{ id = 273811, filter = "forever" }, -- Repurposed Rack
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = {},
		overview = {
			"Hamhock is a massive ogre who has been incarcerated within the Stockade for his crimes. Despite his imposing size, he is often manipulated by the corrupt staff and used as muscle for their schemes. Hamhock's presence in the Stockade reflects the complex power dynamics and the exploitation of inmates within the prison.",
			{ heading = "Overview" },
			"Hamhock is accompanied by two Defias. If you are a Shaman or Priest, purge his {spell:6742} effect. Group should keep in mind that they can interrupt his {spell:421} if they have any interrupt abilities.",
			{
				role = DAMAGE,
				"Hamhock is accompanied by two adds that should be killed before engaging him.",
				"Damage dealers can interrupt Hamhock's {spell:421} and purge his {spell:6742} effect.",
			},
			{
				role = HEALER,
				"Healers should focus healing on the tank. If you are a Shaman or Priest, purge his {spell:6742} effect.",
			},
			{
				role = TANK,
				"Tanks should focus on doing as much threat as possible on Hamhock, so the damage dealers can go all-out.",
				"Tanks should keep in mind that they can interrupt his {spell:421} if they have any interrupt abilities.",
			}
		},
		abilities = {
		}
	},
	{
		name = "Dextren Ward",
		defeated = 0,
		encounterID = 1663,
		level = 26,
		creatureType = "Humanoid",
		classification = "Elite",
		portrait = I.UIEJBossDextrenWard,
		loot = {
			{ id = 273817, filter = "forever" }, -- Graverobber's Shovel
			{ id = 273819, filter = "forever" }, -- Boneslicer
			{ id = 273820, filter = "forever" }, -- Nightskulker Ring
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = {},
		overview = {
			"Dextren Ward is a defias traitor who was imprisoned within the Stockade for his crimes against the brotherhood. Despite his past loyalties, he has become a victim of the very organization he once served. Dextren's presence in the Stockade highlights the internal strife and betrayals that often occur among criminal factions.",
			{ heading = "Overview" },
			"Dextren Ward is not officially accompanied by any other monsters, but nerby Defias will often join the fight. Dextren Ward deals significant damage. The group should be aware of his {spell:5246} and keep track of the entire party's position to quickly get back in healing range.",
			{
				role = DAMAGE,
				"Focus on defeating the adds first before engaging Dextren Ward while being cautious of his {spell:5246}",
			},
			{
				role = HEALER,
				"Dextren Ward deals significant damage.",
				"Healers should be aware of his {spell:5246} and keep track of the entire party's position to quickly get back in healing range.",
			},
			{
				role = TANK,
				"Tanks should focus on doing as much threat as possible on Dextren, so the damage dealers can go all-out.",
				"Dextran Ward deals significant damage. Tanks should be careful not to lose aggro, and use their defensive cooldowns properly.",
			}
		},
		abilities = {
		}
	},
	{
		name = "Bazil Thredd",
		defeated = 0,
		encounterID = 1716,
		level = 29,
		creatureType = "Humanoid",
		classification = "Elite",
		portrait = I.UIEJBossBazilThredd,
		loot = {
			{ id = 273824, filter = "forever" }, -- Defias Jailbreakers
			{ id = 273825, filter = "forever" }, -- Red Wool Cloak
			{ id = 273827, filter = "forever" }, -- Debt Collector
			{ id = 273829, filter = "forever" }, -- Concealed Hand Crossbow
		},
		sharedLoot = {},
		rareLoot = {},
		veryRareLoot = {},
		extremelyRareLoot = {},
		npcs = {},
		overview = {
			"Bazil Thredd is a cunning and treacherous defias rogue who has taken control of the Stockade's operations. He is responsible for the corruption and chaos that have engulfed the prison. Bazil's presence within the Stockade represents the power and influence of the Defias Brotherhood over the institution.",
			{ heading = "Overview" },
			"Bazil Thredd is the final boss of The Stockade. He is a defias rogue. He is accompanied by adds. Bazil Thredd deals high amounts of damage that can be perilous to a damage dealer if they manage to gain his attention.",
			{
				role = DAMAGE,
				"Bazil Thredd deals high amounts of damage that can be perilous to a damage dealer if they manage to gain his attention.",
			},
			{
				role = HEALER,
				"Focus your healing on the tank. This boss deals significant damage to your tank.",
			},
			{
				role = TANK,
				"Maintain aggro on the adds while damage dealers kill them.",
			}
		},
		abilities = {
		}
	},
})
