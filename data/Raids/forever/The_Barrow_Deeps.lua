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
	overview = "A prison beneath Mount Hyjal that once held Illidan Stormrage, its passages now standing open. There are three ways in: from Mount Hyjal, from the Ruins of Kel'Theril in Winterspring, and through a portal behind Varrox Bleakhoof at the end of Blackmaw Hold. Chillhowl, the Well of Sorrow, Amethrax, the spiders Khalith and Arrax and Elder Tangleclaw are found in the outer deeps. The inner door opens only to someone carrying the Brooch of the Wardens, and behind it are the sayaad Ravus and Darlissa, Del'lynar Songwood and the warden Sonya Darkhallow. Past her lies Umbrinoth, whose passage opens once she has been defeated, resurrected and spoken to.",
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
		overview = {
			"An overgrown yeti in the icy reaches beyond the elementals, not far inside the way in from Winterspring.",
			{ heading = "Overview" },
			"One phase and no adds, but the fight gets harder the longer it runs: every {spell:1302623} leaves the tank with another permanent stack of {spell:1302609}, and every {spell:1304936} leaves a puddle that does not fade. The moment that decides it is {spell:1302882}, which drags the raid towards him under a {spell:1311628}. Be at least 20 yards from him when the pull ends, because {spell:1304936} follows at once.",
			{
				role = DAMAGE,
				"Keep at least 5 yards from everyone else for the whole fight. {spell:1302989} cannot be dodged and also hits anyone standing beside its target.",
				"If {spell:1302770} is aimed at you, wait for the cast to finish and then step off the spot it is coming down on.",
				"Run outwards for the whole of {spell:1302882}. Running is slightly faster than the pull, and anyone within 20 yards of him when it ends takes {spell:1304936}.",
			},
			{
				role = HEALER,
				"{spell:1302989} always lands on two players and cannot be avoided, so top them up straight after each one.",
				"The whole raid takes {spell:1311628} damage while it runs out of {spell:1302882}. Keep moving with everyone else and heal on the way.",
			},
			{
				role = TANK,
				"Two tanks trade him so that {spell:1302609} stays roughly level on both. The stacks never drop off.",
				"Hold him at the edge of the room or in a corner so the puddles from {spell:1304936} stay out of the middle, and clear the room's trash before the pull.",
				"Tanks run out of {spell:1302882} as well; {spell:1304936} spares nobody close to him.",
			}
		},
		abilities = {
			{ spell = 1302623 }, -- Rime Slam
			{ spell = 1302609 }, -- Bitter Cold
			{ spell = 1302770 }, -- Snowlder Toss
			{ spell = 1302989 }, -- Stalagmite Upheaval
			{ spell = 1302882 }, -- Frigid Squall
			{ spell = 1311628 }, -- Blizzard
			{ spell = 1304936 }, -- Furious Smash
		}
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
		overview = {
			"A water elemental at the moonwell nearest the way in from Mount Hyjal, which offers the well's power to those who come against it. Few withstand the call.",
			{ heading = "Overview" },
			"A damage race against a hard enrage. Three players at a time are given {spell:1311134}: their abilities cost nothing and they gain haste with every stack, but the same stacks burn them and anyone standing close to them. Hold it for as long as the healers can keep up, then step into the puddle left by a dead Corrupted Tear to clear it.",
			{
				role = DAMAGE,
				"Spread at least 8 yards apart so that {spell:1311134} only hurts the player carrying it.",
				"With {spell:1311134}, spend freely. When the stacks are too high to heal, step into a Tear's puddle: it removes every stack and uses the puddle up.",
				"Cleave the Corrupted Tears from {spell:1293400} down on the boss, but have them die apart so their puddles do not overlap.",
				"Someone must be in melee range at all times, or the Well casts {spell:1293604} on the whole raid without pause.",
			},
			{
				role = HEALER,
				"Have the raid topped up before each {spell:1293569}.",
				"A healer given {spell:1311134} can cast their most expensive heals for nothing. Use that on the other two carriers.",
				"Say so when the stacks are getting past you. Dropping them early costs damage; a death costs more.",
			},
			{
				role = TANK,
				"One tank holds the Well for the whole fight and there is no swap. {spell:1293599} is a heavy Frost hit, so Frost resistance helps.",
				"Pick up the three Corrupted Tears as they appear and hold them on the boss, placed so that each dies on its own patch of floor.",
			}
		},
		abilities = {
			{ spell = 1311134 }, -- Power Overwhelming
			{ spell = 1293400 }, -- Summon Tears
			{ spell = 1293569 }, -- Merciless Flood
			{ spell = 1293599 }, -- Hydraulic Press
			{ spell = 1293604 }, -- Violent Swell
		}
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
		overview = {
			"A crystalline giant standing in an amethyst cavern, which speaks a word or two at a time, as though the cavern itself had woken.",
			{ heading = "Overview" },
			"One phase, no adds, and the same sequence every time: {spell:1305867} twice, {spell:1304518}, {spell:1322304} three times, then {spell:1305127}. Both crystal casts leave behind an {spell:1306262} that never goes away and burns everyone near it, so the raid works its way clockwise around the room. Running out of clean floor is what ends the attempt.",
			{
				role = DAMAGE,
				"Stand behind Amethrax. {spell:1322304} is a cone in front of him and is meant for one tank only.",
				"Move on with the tank each time an {spell:1306262} forms; do not stay to finish a cast beside it.",
				"Keep out of the path of the small crystals as {spell:1304518} drags them in across the room.",
			},
			{
				role = HEALER,
				"{spell:1305867} cannot be outranged. It hits everyone, leaves a short Arcane effect behind, and comes twice, so top the raid up between the two.",
				"The tank damage arrives in the three {spell:1322304} hits. Watch whichever tank is carrying {spell:1303673}.",
			},
			{
				role = TANK,
				"Take {spell:1322304} with your back to the wall: it knocks you back and resets threat.",
				"Alternate the three hits. One tank takes the first and third, the other takes the second, and whoever is not being hit taunts straight away. Never have both tanks in the cone, because {spell:1303673} makes the next hit far worse.",
				"After each {spell:1306262} forms, walk him clockwise to clean ground with the raid behind him.",
				"Clear the room's trash before the pull.",
			}
		},
		abilities = {
			{ spell = 1305867 }, -- Geode Pulse
			{ spell = 1304518 }, -- Amethyst Attunement
			{ spell = 1322304 }, -- Crystal Breaker
			{ spell = 1303673 }, -- Jagged Wounds
			{ spell = 1305127 }, -- Amethyst Expulsion
			{ spell = 1306262 }, -- Unstable Amethyst
		}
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
		overview = {
			"Two spiders sharing a webbed chamber: Khalith the Dreadspinner, who stalks her prey across it and cocoons whatever she catches, and Broodweaver Arrax, who keeps to the middle of the web.",
			{ heading = "Overview" },
			"Khalith cannot be tanked. She picks a player with {spell:1308207} and walks them down, and if she catches them she casts {spell:1308194}, a cocoon that holds them until the raid breaks it. Arrax stays in the middle of the room, hitting the tank with {spell:1292327} and the whole raid with {spell:1292328}. When either spider dies the other is empowered, Khalith with {spell:1311115} and Arrax with {spell:26662}, so bring them down together.",
			{
				role = DAMAGE,
				"Keep a slow on Khalith at all times: Hamstring, Crippling Poison, Frostbolt and Concussive Shot all work.",
				"When she fixates on you, lead her in circles close to Arrax so both can be cleaved. Stay off the webbed outer ring, which slows you.",
				"Break anyone caught in {spell:1308194} out at once.",
				"Keep the two spiders' health level. If one has to die first, make it Arrax.",
			},
			{
				role = HEALER,
				"After {spell:1292328}, heal the raid up first and cleanse the poison second. Poison Cleansing Totem covers its whole party.",
				"Have the tank high for each {spell:1292327}.",
			},
			{
				role = TANK,
				"One tank holds Arrax in the middle of the room. Use a defensive cooldown for {spell:1292327}.",
				"Leave Khalith alone. She follows {spell:1308207}, not threat, and picks a new target almost as soon as the last one ends.",
			}
		},
		abilities = {
			{ spell = 1308207 }, -- Fixate
			{ spell = 1308194 }, -- Coiled Gallows
			{ spell = 1292327 }, -- Dreadful Pierce
			{ spell = 1292328 }, -- Ruinous Blight
			{ spell = 1311115 }, -- Enrage
			{ spell = 26662 }, -- Berserk
		}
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
		overview = {
			"A furbolg elder and shaman of the Blackmaw, lost to the corruption, found near the portal that leads in from Blackmaw Hold with his totems around him.",
			{ heading = "Overview" },
			"Tangleclaw throws {spell:1302131} at random players all fight and raises two totems of random elements with each {spell:1298801}. The fire totem pulses {spell:1298920}, stronger with every stack of {spell:1298921}; the wind totem speeds his attacks with {spell:1299004}; the water totem traps a player in {spell:1301177}; the earth totem keeps sending Raging Rumblers at the healers. At 30% health {spell:1302496} raises all four at once and heals any that are already standing.",
			{
				role = DAMAGE,
				"Stay about 5 yards apart so {spell:1302131} has nobody to jump to.",
				"Kill order: a bubble with a healer inside it, then the fire totem, the wind totem, any other bubble, the water totem and the earth totem. The Rumblers die with their totem.",
				"Totems ignore debuffs and damage over time and are only hurt by single-target attacks, so hit them directly.",
				"Leave no fire or wind totem standing as he nears 30%, or {spell:1302496} heals it to full. Save cooldowns for that moment.",
			},
			{
				role = HEALER,
				"{spell:1298920} hits everyone and grows with each pulse, so raid damage climbs until the fire totem is dead.",
				"A player inside {spell:1301177} can do nothing and takes damage until the bubble is broken. Keep them alive while it is killed.",
				"The Raging Rumblers come for you. Take them to a tank and do not run from the raid.",
			},
			{
				role = TANK,
				"While the wind totem stands, each of his swings makes the next one faster. Call for it to die if {spell:1299004} is getting out of hand; destroying it resets the effect.",
				"A second tank is useful for gathering the Raging Rumblers off the healers.",
			}
		},
		abilities = {
			{ spell = 1302131 }, -- Chain Lightning
			{ spell = 1298801 }, -- Summon Totem
			{ spell = 1298920 }, -- Flame Nova
			{ spell = 1298921 }, -- Kindling Flame
			{ spell = 1299004 }, -- Furious Assault
			{ spell = 1301177 }, -- Crushing Waters
			{ spell = 1302496 }, -- Totemic Resurgence
		}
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
		overview = {
			"Ravus and Darlissa, a pair of sayaad in the inner prison, behind the door that opens only to the Brooch of the Wardens. They are stronger side by side, and they draw the unwary towards them.",
			{ heading = "Overview" },
			"The two share their health and use the same abilities. Standing near each other gives both {spell:1309016}, so each is tanked on its own side of the room. {spell:1292406} marks two players who then explode and leave a lasting pool of {spell:1292412}; the pools eat the room, which makes the fight a race against lost space. {spell:1292375} charms a player into walking towards a boss, and if they arrive they die and that boss gains {spell:1309016}.",
			{
				role = DAMAGE,
				"Marked by {spell:1292406}, carry it to a wall before it goes off so the pool lands at the edge.",
				"{spell:1292375} usually takes the player farthest from the boss who is not a tank, though not every time. Post one melee at the far side of each boss as bait.",
				"The charm breaks when its victim is brought to half health. Switch to them, and stun or slow them to buy time.",
			},
			{
				role = HEALER,
				"{spell:1293180} is Shadow damage to everyone in range of either boss. Heal through it.",
				"Both tanks take {spell:1292465} often and it hits hard.",
				"A player freed from {spell:1292375} comes out at half health and needs healing straight away.",
			},
			{
				role = TANK,
				"Two tanks, one boss each, on opposite sides of the room. Never let the pair close on each other.",
				"{spell:1292465} is frequent, heavy Physical damage. Keep cooldowns for when it lines up with other damage.",
			}
		},
		abilities = {
			{ spell = 1309016 }, -- Love Crazed
			{ spell = 1292465 }, -- Ravish
			{ spell = 1293180 }, -- Passion Nova
			{ spell = 1292406 }, -- Out With a Bang
			{ spell = 1292412 }, -- Wicked Discharge
			{ spell = 1292375 }, -- Primal Attraction
		}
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
		overview = {
			"An arcane caster in the inner prison, behind the door that opens only to the Brooch of the Wardens, with four Arcane Images around him. He does not stay to die: pressed hard enough, he leaves by portal.",
			{ heading = "Overview" },
			"Four Arcane Images appear on the pull, each channelling {spell:1295641} around itself before dashing to a random player and starting again. {spell:1297881} flies at the current tank and hits the whole raid when it arrives, for less with each player it passes through on the way, up to three; those players gain {spell:1298674} and cannot take the next one. After every second orb comes {spell:1297898}. At 10% health he casts {spell:1297966} and goes through {spell:1297971}, and that is the kill.",
			{
				role = DAMAGE,
				"Split into two teams of a tank, a healer and three damage dealers, and take turns standing in the path of {spell:1297881}.",
				"Keep away from the Arcane Images and move again each time they dash.",
				"For {spell:1297898} he and the images teleport to one wall and sweep across most of the room, leaving puddles. Run to the opposite wall, then come back to the centre once the images arrive.",
				"With {spell:1295659} on you, get 5 yards clear of everyone and use a defensive.",
			},
			{
				role = HEALER,
				"One healer goes with each team. The team that just soaked carries {spell:1298674}, so it must be out of the path of the next orb.",
				"The player with {spell:1295659} takes heavy pulsing damage for as long as it lasts.",
			},
			{
				role = TANK,
				"{spell:1297881} is aimed at whoever is tanking. Taunt off each other after every orb so the next one flies at the other team.",
			}
		},
		abilities = {
			{ spell = 1295641 }, -- Arcane Cascade
			{ spell = 1297881 }, -- Arcane Orb
			{ spell = 1298674 }, -- Arcane Vulnerability
			{ spell = 1297898 }, -- Inexorable Advance
			{ spell = 1295659 }, -- Runic Tempest
			{ spell = 1297966 }, -- Time Stop
			{ spell = 1297971 }, -- Open Portal
		}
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
		overview = {
			"A warden of the Barrow Deeps, standing at the end of the inner prison with shadows and guardian effigies at her call. The passage at the back of her chamber leads on to Umbrinoth.",
			{ heading = "Overview" },
			"Four phases, with an intermission at 75%, 50% and 25% health. Throughout, she knocks her tank back with {spell:1292753} and follows it with {spell:1292387}, and uses {spell:1292467} to reach a random player before {spell:1292396}. Each intermission darkens the room with {spell:1292989}, scatters {spell:1305350} runes and has her teleport three times for {spell:1305053}, each leaving a {spell:1305343} that never fades. Guardian Effigies join from the second phase with {spell:1310753}, and the last phase opens with {spell:1285610}.",
			{
				role = DAMAGE,
				"Ranged stay spread. {spell:1292467} favours players outside melee, and {spell:1292396} hits everyone around her and leaves a bleed.",
				"In an intermission, stack so each {spell:1305053} lands in one place, move on round the room after every teleport, and keep out of the {spell:1305350} runes, which root you and anyone beside you.",
				"{spell:1310753} is a beam that follows one player. If it is on you, walk it away from the others. There is one Effigy after 75% and two after 50%.",
				"After 25%, kill the Avatar first. Sonya takes almost no damage while it lives, and the Spirits of Vengeance firing {spell:1292604} cannot be killed; they only leave when the Avatar dies.",
			},
			{
				role = HEALER,
				"The tank hit by {spell:1292387} loses most of their armour and takes Shadow damage over time. Keep them up until the other tank has her.",
				"The darkness of an intermission damages the whole raid for as long as it lasts. Do not treat it as a rest.",
				"In the last phase the Spirits' damage builds the longer the Avatar lives.",
			},
			{
				role = TANK,
				"Stand a short way from a wall so {spell:1292753} cannot send you far. The other tank taunts the moment {spell:1292387} lands.",
				"The pools are permanent, so start each phase in a clean part of the room.",
				"In the last phase, one tank takes Sonya and one takes the Avatar, close enough together to keep trading on the kick.",
			}
		},
		abilities = {
			{ spell = 1292753 }, -- Forceful Kick
			{ spell = 1292387 }, -- Shadow Strike
			{ spell = 1292467 }, -- Blink
			{ spell = 1292396 }, -- Fan of Knives
			{ spell = 1292989 }, -- Enveloping Shadows
			{ spell = 1305350 }, -- Trap of Night
			{ spell = 1305053 }, -- Shadow Barrage
			{ spell = 1305343 }, -- Shadow Pool
			{ spell = 1310753 }, -- Mark of the Raven
			{ spell = 1285610 }, -- Avatar of Vengeance
			{ spell = 1292604 }, -- Shadow Sphere
		}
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
		overview = {
			"A demon of the Burning Legion, waiting down the passage that opens at the back of Sonya Darkhallow's chamber once she has been defeated, resurrected and spoken to.",
			{ heading = "Overview" },
			"Umbrinoth is optional. A race against {spell:1289125}. {spell:1295687} splits its damage between everyone in a long cone in front of him, so the raid stacks in it, and {spell:1295719} is healed through. Three marks arrive together again and again: {spell:1295704} on the closest player, {spell:1295809} on the tank, and {spell:1295767} on a random player. {spell:1295984} opens a portal at 80%, 60%, 40% and 20% health, bringing Fel Imps, an Enraged Felguard, four Felhunters, and then all three at once along with {spell:1295981}. {spell:1295983} follows the last portal.",
			{
				role = DAMAGE,
				"Stand in the cone of {spell:1295687} with the rest of the raid. It is shared damage, and fewer people means more for each.",
				"With {spell:1295767} as a random target, go to the edge of the room, away from where the portals open. An Infernal lands there and channels {spell:1295874} around itself for the rest of the fight.",
				"Kill the Fel Imps and interrupt {spell:1296425} when they teleport at low health. A ranged player kites the Felguard while it is slowed, stunned and killed quickly. Stun or interrupt the Felhunters' {spell:1296695} at once, then cleave them; Holy Wrath works on demons.",
				"Save cooldowns for 20%. Keep damage on Umbrinoth while the Felguard is kited and the Felhunters are stunned.",
			},
			{
				role = HEALER,
				"{spell:1295719} is heavy damage to the whole raid for its full length.",
				"{spell:1295704} kills its target if it is left to run out, and blasts players close to them when it is removed. Wait for the target to step clear, then decurse.",
				"Top the raid up before {spell:1295983} finishes casting, because it stuns everyone.",
			},
			{
				role = TANK,
				"Be the closest player to him so that {spell:1295704} lands on you, and step away from the raid before it is removed.",
				"With {spell:1295809} you drop a flame at your feet over and over until it ends. Keep moving round him so that you never stand in one.",
			}
		},
		abilities = {
			{ spell = 1289125 }, -- Berserk
			{ spell = 1295687 }, -- Infernal Slash
			{ spell = 1295719 }, -- Rain of Chaos
			{ spell = 1295704 }, -- Mark of Doom
			{ spell = 1295767 }, -- Mark of Chaos
			{ spell = 1295809 }, -- Mark of Chaos (on the tank)
			{ spell = 1295874 }, -- Hellfire
			{ spell = 1295984 }, -- Nether Tear
			{ spell = 1296422 }, -- Fel Blast
			{ spell = 1296425 }, -- Phase Explosion
			{ spell = 1296695 }, -- Fel Infusion
			{ spell = 1295981 }, -- Might of the Legion
			{ spell = 1295983 }, -- Cave In
		}
	},
})
