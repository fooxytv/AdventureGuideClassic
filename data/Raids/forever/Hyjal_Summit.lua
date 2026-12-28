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
	overview = "The summit of Mount Hyjal, near the World Tree Nordrassil, is held in the name of the Wild King. Bandalar guards the Rootspire at its entrance, and past him three ways lead on: the Verdant Labyrinth to the east, the Undergrove to the north and the Southern Peaks to the south. Each has three guardians of its own, and they can be taken in any order. Once all three are clear, the way down into the Rootspire opens, to the Council of Thorns, Nythus the Dreambound and the Wild King himself.",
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
		overview = {
			"Bandalar, Summit Guardian, a centaur-like keeper who holds the entrance to the Rootspire in the Wild King's name.",
			{ heading = "Overview" },
			"A single-phase fight that repeats the same few abilities in a steady rhythm. {spell:1250494} cuts a cone in front of him, so only the tank stands there. {spell:1250381} pins several players in place, and {spell:1250387} follows shortly after, marking players to explode on everyone near them. {spell:1281782} calls a pack of Treants at regular intervals, and {spell:1330887} hurts anyone hitting him in melee. The three wings stay shut until he falls.",
			{
				role = DAMAGE,
				"Spread out before {spell:1250387} lands and stay spread. Two overlapping blasts on one player are usually fatal.",
				"Switch to the Treants once the off-tank has gathered them beside the boss, and cleave them down together.",
				"Melee take steady damage from {spell:1330887}, so keep an eye on your own health.",
			},
			{
				role = HEALER,
				"Dispel {spell:1250381} at once. It is a Magic effect, and a rooted player cannot move away before {spell:1250387} goes off.",
				"{spell:1250387} cannot be dispelled. Top up the marked players before it detonates.",
				"New Treants tend to run at healers first.",
			},
			{
				role = TANK,
				"Face Bandalar away from the raid so {spell:1250494} only hits you.",
				"The second tank picks up each wave of Treants and brings them next to the boss to be cleaved.",
			}
		},
		abilities = {
			{ spell = 1250494 }, -- Wild Slash
			{ spell = 1250381 }, -- Entangling Roots
			{ spell = 1250387 }, -- Heaven's Wrath
			{ spell = 1281782 }, -- Force of Nature
			{ spell = 1330887 }, -- Thorns Aura
		}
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
		overview = {
			"A swamp lurker lying in a lake at the mouth of the Undergrove, north of the Rootspire, unseen in the fog until something wades in.",
			{ heading = "Overview" },
			"The whole fight happens in the water under {spell:1271816}, which hides everything more than a short distance away, and leaving the water resets the boss. {spell:1315307} calls a Mist-Forgotten Horror somewhere out in the fog. The Horror channels {spell:1271867} on the whole raid until it dies, and {spell:1289927} heals it for as long as Old Gloomlurker is close by. Meanwhile the boss hits everyone near it with {spell:1271848} and throws its tank back with {spell:1306438}, wiping their threat.",
			{
				role = DAMAGE,
				"Find and kill each Mist-Forgotten Horror as soon as it appears. It needs no tank, and {spell:1271867} does not stop until it is dead.",
				"Agree raid markers around the lake before the pull and call the Horror's position by marker, since nobody can see across the arena.",
				"Stay in the water. Stepping out resets the fight.",
			},
			{
				role = HEALER,
				"Send a pair of healers out with the group hunting the Horror. They will be out of sight of everyone else.",
				"Raid damage keeps coming for as long as a Horror is alive, on top of {spell:1271848} on anyone near the boss.",
			},
			{
				role = TANK,
				"Taunt the moment {spell:1306438} lands. The tank who was hit is knocked away and has no threat left.",
				"Drag the boss away from each Horror so {spell:1289927} stops healing it.",
			}
		},
		abilities = {
			{ spell = 1271816 }, -- Unnerving Mist
			{ spell = 1315307 }, -- Beseech the Mists
			{ spell = 1271867 }, -- Writhing Agony
			{ spell = 1289927 }, -- Renewing Fog
			{ spell = 1271848 }, -- Gruesome Wail
			{ spell = 1306438 }, -- Mournful Blow
		}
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
		overview = {
			"Vaelorian, a night elf demon hunter, Basaltus, a rock giant, and Astraea, a faerie dragon, standing together in the Verdant Labyrinth beyond the Ancient of Decay and barring the way to Sylvestris Dusksong.",
			{ heading = "Overview" },
			"The three fight one after another, in that order, and the raid goes round them twice. On the first pass the next one wakes when the current one reaches half health, and the current one goes dormant a little below that, so two are briefly active together. On the second pass the next wakes when the current one is nearly dead, and each stays down once killed. Small groups of adds arrive throughout. Vaelorian trails {spell:1313148} under his tank with {spell:1290793}, spreads {spell:1290729} and takes demon form with {spell:1291019}. Basaltus roots a player with {spell:1313153} and throws {spell:1291080} along the line he is facing. Astraea shields herself with {spell:1291152} and marks a player with {spell:1313330}.",
			{
				role = DAMAGE,
				"Spread out while Vaelorian is in {spell:1291019}. {spell:1294592} hits random players and everyone standing near them.",
				"Step out of the line Basaltus is facing before {spell:1291080} flies. {spell:1291107} cannot be avoided and throws everyone into the air.",
				"Break {spell:1291152} quickly, as it pulses on the raid until the shield is gone, and keep out of the arcane pools that form while it is up.",
				"If you have {spell:1313330}, walk out of the group before it is dispelled. Cleave the adds down wherever the free tank has gathered them.",
			},
			{
				role = HEALER,
				"Dispel {spell:1290729} promptly, and remove {spell:1313153} at once so the rooted player can get out of the boulder's path.",
				"Wait for the {spell:1313330} carrier to move clear before dispelling. It explodes when it is removed or runs out.",
				"Magic, Curse and Poison removal are all needed here. The Dryad adds apply a poison that should be cleansed.",
				"Astraea is the healing-heavy part of the fight: {spell:1291152} hits the whole raid, and {spell:1291146} does too when it runs out on the tank.",
			},
			{
				role = TANK,
				"Keep moving along the edge of the room during {spell:1290793} so the {spell:1313148} patches trail behind you, out of the raid's way.",
				"Taunt Vaelorian when he changes back from {spell:1291019}. His threat is wiped.",
				"Basaltus hits the hardest of the three, so put the sturdier tank on him. Whoever is free collects the adds.",
			}
		},
		abilities = {
			{ spell = 1290793 }, -- Chaos Brand
			{ spell = 1313148 }, -- Fel Fire
			{ spell = 1290729 }, -- Fel Kindling
			{ spell = 1291019 }, -- Metamorphosis
			{ spell = 1294592 }, -- Chaotic Attack
			{ spell = 1291080 }, -- Boulder Toss
			{ spell = 1313153 }, -- Curse of the Mountain
			{ spell = 1291107 }, -- Avalanche Wave
			{ spell = 1291152 }, -- Prismatic Aegis
			{ spell = 1291146 }, -- Phasic Rend
			{ spell = 1313330 }, -- Arcane Bloom
		}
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
		overview = {
			"Sylvestris Dusksong, a night elf archer, and Stormwraith, the hippogryph Wild God she rides, holding the far end of the Verdant Labyrinth together.",
			{ heading = "Overview" },
			"The two share one health pool and the fight moves through three phases as it drops. Sylvestris fights alone first, with {spell:1272771} on her tank, {spell:1272606} on a random player's position and {spell:1272758} bouncing between players who stand close together. Stormwraith then lands and takes over while she kneels under {spell:1272794}, bringing {spell:1272962} and the curse {spell:1272973}. In the last phase, from a little over half health, she mounts him and the raid deals with every ability at once, with {spell:1307008} adding Nature damage around them. A hippogryph carries the raid back to the Rootspire afterwards.",
			{
				role = DAMAGE,
				"Ranged spread out so {spell:1272758} has nobody to bounce to. Melee split into two groups at the edge of their reach.",
				"Move out of {spell:1272606} straight away, and expect the boss to be moved if it lands on the melee.",
				"Do not waste damage on Sylvestris while {spell:1272794} is up. Stormwraith is the target in that phase.",
			},
			{
				role = HEALER,
				"Remove {spell:1272973} immediately. It lands on many players at once and does its damage when it runs out, so spread the Mages and Druids around the room.",
				"Whoever {spell:1272962} lands on takes damage along with everyone near them, and is slowed.",
				"The tank's {spell:1272982} bleed stacks, and the last phase adds {spell:1307008} on top of everything else.",
			},
			{
				role = TANK,
				"{spell:1272771} knocks its target back and wipes their threat. The other tank taunts during the cast, and tanking her with your back to a pillar keeps you in place.",
				"Swap when {spell:1272982} reaches two or three stacks.",
				"In the last phase take one boss each and keep them together for cleave, trading bosses after every {spell:1272771}. The trade also lets {spell:1272982} drop.",
			}
		},
		abilities = {
			{ spell = 1272771 }, -- Charged Shot
			{ spell = 1272606 }, -- Rain of Arrows
			{ spell = 1272758 }, -- Ricochet
			{ spell = 1272794 }, -- Elune's Grace
			{ spell = 1272962 }, -- Storm Leap
			{ spell = 1272973 }, -- Ruination
			{ spell = 1272982 }, -- Rupture
			{ spell = 1307008 }, -- Lightning Aura
		}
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
		overview = {
			"Anara Chillwind, a night elf priestess of Elune who guards the snowy Southern Peaks and is the first to meet anyone climbing into them. She calls on the moon in two aspects, one bright and one dark.",
			{ heading = "Overview" },
			"Anara fights in two aspects, a Lunar one of Arcane magic and an Umbral one of Shadow. In the Lunar phase {spell:1271351} burns the players it lands on until it is dispelled, and each dispel leaves a {spell:1271414} behind, while {spell:1286114} drops stars on the spots where players were standing. The phase ends with {spell:1288388}, cast from the centre of the room. In the Umbral phase {spell:1271352} works the same way, except that its pool drags nearby players in and swallows any {spell:1271414} close to it, and the big cast is {spell:1293991}, which pulls the whole raid towards a core that kills on contact. Her tank carries {spell:1270650} or {spell:1270651} throughout.",
			{
				role = DAMAGE,
				"With {spell:1271351} or {spell:1271352} on you, walk to the agreed spot at the outside of the room and wait there for the dispel.",
				"Stay stacked for {spell:1286114} and step a few yards together as the cast ends. The stars fall where you were.",
				"Run far out for {spell:1293991}, or break line of sight under the ramp. The same cover works against {spell:1288388}.",
				"If she raises a bulwark shield before a phase change, hold your attacks until it drops; hitting it is said to cost the attacker mana.",
			},
			{
				role = HEALER,
				"Time the mark dispels: only once the player has reached the outer spot, but before the damage wears them down.",
				"Dispel {spell:1270650} and {spell:1270651} only after the tank has run to the far side of the room. They blast everyone nearby when removed.",
				"{spell:1288388} can be healed through if the raid does not hide from it.",
			},
			{
				role = TANK,
				"When {spell:1270650} or {spell:1270651} lands on you, the other tank taunts and you carry it well away from the raid before it is dispelled or runs out.",
				"She walks to the centre for {spell:1288388} and {spell:1293991}. Be ready to pick her up again afterwards.",
			}
		},
		abilities = {
			{ spell = 1271351 }, -- Lunar Mark
			{ spell = 1271414 }, -- Collapsing Star
			{ spell = 1286114 }, -- Starfall
			{ spell = 1270650 }, -- Lunar Fire
			{ spell = 1288388 }, -- Lunar Cascade
			{ spell = 1271352 }, -- Umbral Mark
			{ spell = 1270651 }, -- Umbral Fire
			{ spell = 1293991 }, -- Singularity
		}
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
		overview = {
			"The bear Ala'ro, held captive by Elder Minderel on an icy platform in the Southern Peaks, beyond the priestess's watch. Minderel's huntresses and druids stand guard over him.",
			{ heading = "Overview" },
			"Minderel cannot be harmed at first. The raid has to heal Ala'ro to full health, at which point he breaks free and shatters Minderel's protection. While that happens, Huntress Aelandra and Huntress Sylandris are tanked on opposite sides, since {spell:1307848} strengthens them when they stand together, and each casts {spell:1306794} at half health. Druids of the Talon channel {spell:1307882} into Ala'ro from the side platforms to undo the healing, Druids of the Claw arrive with {spell:1331089} active, and Blackthorne Sentinels trickle in. Once Minderel is vulnerable he uses {spell:1288561} on his tank, {spell:1289916}, {spell:1331079} and {spell:1286043}, and the adds keep coming. Ala'ro helps by casting {spell:1293889}, which freezes Minderel and his adds for a moment and leaves them weak to Fire.",
			{
				role = DAMAGE,
				"Kill order is Druid of the Claw, then Druid of the Talon, then Sentinels and Huntresses. Slow, stun and kite a Druid of the Claw; under {spell:1331089} it kills whoever it reaches.",
				"Ranged kill the Druids of the Talon on the side platforms so {spell:1307882} stops undoing the healing.",
				"When a Huntress casts {spell:1306794}, switch to the other one until it ends. Both should be dead before Ala'ro is at full health, and {spell:1300821} beams on the ground are to be stepped out of.",
				"Stay out of the path of {spell:1289916}, which travels out along his facing and then comes back. At low boss health, crowd-control the adds and finish Minderel.",
			},
			{
				role = HEALER,
				"In the first phase Ala'ro is a heal target. Getting him to full health is what starts the second phase.",
				"{spell:1286043} hands out {spell:1288559} (Poison), {spell:1288560} (Disease) and {spell:1288558} (Curse) to several players each. Everyone who can cleanse should, and cleansing totems help.",
				"{spell:1331079} cannot be dispelled, so heal through it. Anyone caught by {spell:1289941} is stunned and takes much less healing.",
				"It is a long fight. Pace your mana.",
			},
			{
				role = TANK,
				"One tank on each Huntress, held far enough apart that {spell:1307848} does not apply.",
				"Swap on {spell:1288561}, which strips armour and resistances and cannot be dispelled.",
				"Pick up the Blackthorne Sentinels so they do not pile up, and the Druids of the Talon once they start attacking players in the second phase.",
			}
		},
		abilities = {
			{ spell = 1288471 }, -- Glaive
			{ spell = 1300821 }, -- Lucent Beam
			{ spell = 1307848 }, -- Strength of the Moon
			{ spell = 1306794 }, -- Lunar Rage
			{ spell = 1307882 }, -- Debilitate
			{ spell = 1331089 }, -- Berserk
			{ spell = 1288561 }, -- Faerie Fire
			{ spell = 1289916 }, -- Cyclone
			{ spell = 1289941 }, -- Cyclonic Winds
			{ spell = 1286043 }, -- Prismatic Affliction
			{ spell = 1288559 }, -- Bloom
			{ spell = 1288560 }, -- Wither
			{ spell = 1288558 }, -- Enfeeble
			{ spell = 1331079 }, -- Moonfire
			{ spell = 1293889 }, -- Crystallize
		}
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
		overview = {
			"A night elf hunter who holds the last platform of the Southern Peaks with his bird companion, turning from fire to frost and back as it suits him.",
			{ heading = "Overview" },
			"There are no adds. Stillwind alternates between {spell:1294270} and {spell:1294274} for the whole fight, starting with fire, while {spell:1289375} chills the raid throughout and {spell:1287976} leaves several players bleeding in either stance. With fire he strikes with {spell:1294269}, which also catches anyone beside the tank, and turns on a random player to channel {spell:1288961} in a cone. With frost he stacks {spell:1294273} on his tank and lays {spell:1288847} traps under players, then {spell:1285990} shoves the raid across the platform. Anyone pushed over the edge dies. A hippogryph returns the raid to the Rootspire once he is dead.",
			{
				role = DAMAGE,
				"In the fire stance stay close around and behind him, never beside the tank, and step out of the {spell:1288961} cone when he turns.",
				"In the frost stance stay near the middle of the platform. His bird at the arena's edge shows which way {spell:1285990} will push.",
				"Do not walk into a {spell:1288847} trap. Once one has gone off, though, standing on the ice patch it leaves resists the push.",
			},
			{
				role = HEALER,
				"{spell:1289375} is constant light damage on everyone, and {spell:1287976} adds a burst and a bleed on several players at a time. Both are simply healed through.",
				"The tank takes much more while {spell:1288908} has their armour down.",
			},
			{
				role = TANK,
				"Swap on {spell:1288908}. It can be dodged, parried or blocked, so a swap is only needed when it actually lands.",
				"Hold him near the centre and keep your side clear, since {spell:1294269} hits players next to you.",
				"{spell:1294273} stacks through the frost stance, slowing you as it builds.",
			}
		},
		abilities = {
			{ spell = 1289375 }, -- Biting Chill
			{ spell = 1287976 }, -- Serrated Barb
			{ spell = 1288908 }, -- Pierce Armor
			{ spell = 1294270 }, -- Fiery Armaments
			{ spell = 1294269 }, -- Burning Blade
			{ spell = 1288961 }, -- Multi-Shot
			{ spell = 1294274 }, -- Frosted Armaments
			{ spell = 1294273 }, -- Chilling Blade
			{ spell = 1288847 }, -- Freezing Arrow
			{ spell = 1285990 }, -- Howling Wind
		}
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
		overview = {
			"A giant corrupted Ancient standing guard where the Verdant Labyrinth begins, east of the Rootspire, with mushrooms spreading wherever its decay takes hold.",
			{ heading = "Overview" },
			"One phase and no adds; the fight is about keeping the floor usable. {spell:1258971} is put on random players again and again, tanks included, and leaves a mushroom patch where it is removed. Standing in a patch applies {spell:1258753}, which stacks and cannot be removed. Every so often the Ancient channels {spell:1258974}, bursting mushrooms under players' feet for the length of the cast. The tank deals with {spell:1258277} and with {spell:1258572}, a frontal cone that cuts healing taken and stacks.",
			{
				role = DAMAGE,
				"With {spell:1258971} on you, go to the agreed side of the room before it is cleansed, so the patches pile up in one place.",
				"During {spell:1258974} move with the raid in small steps along the lane that has been kept clear. The mushrooms vanish once they have burst.",
				"Stay out of the patches. Each stack of {spell:1258753} makes all the Nature damage here hurt more.",
			},
			{
				role = HEALER,
				"Cleanse {spell:1258971} only once the carrier has reached the dumping side. It keeps ticking until it is removed, so do not leave it long either.",
				"A tank with stacks of {spell:1258572} takes less healing. Plan for the swap rather than trying to heal through it.",
			},
			{
				role = TANK,
				"Face the Ancient away from the raid and swap at one or two stacks of {spell:1258572}. It cannot be dispelled.",
				"Shift the boss along as one side fills with patches, keeping the opposite side clear for {spell:1258974}.",
			}
		},
		abilities = {
			{ spell = 1258277 }, -- Putrid Strike
			{ spell = 1258572 }, -- Rotting Breath
			{ spell = 1258971 }, -- Mycosis
			{ spell = 1258753 }, -- Spore-Scarred
			{ spell = 1258974 }, -- Putrefaction
		}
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
		overview = {
			"An undead diemetradon swimming the waters of the Undergrove beyond Old Gloomlurker's lake, its body possessed by the spirit Kathris the Haunted.",
			{ heading = "Overview" },
			"Gharalis starts out of reach in the water. Players dive for Pearls of Elune on the lake bed and set them on the pedestals on the platform, and he climbs up to fight. Each time he is killed, Kathris leaves the body and can be attacked for a while, then goes back in and raises him at full health with {spell:1287664}, so he hits harder but also takes more damage. The cycle repeats until Kathris herself has been worn down to around 40% health, when she flees and the fight ends. Gharalis uses {spell:1263129} on his tank, {spell:1263086} on the whole raid, {spell:1263726} at players and {spell:1298627}, which only the water washes off.",
			{
				role = DAMAGE,
				"With {spell:1298627}, step into the water around the platform to clear it. It slows you and damages the players next to you until you do.",
				"Players spread loosely along the platform's edge so {spell:1298627} catches as few neighbours as possible.",
				"Dodge the {spell:1263726} globs and stay out of the pools they leave. Do not let pools build up between the raid and the water.",
				"Save damage cooldowns for the revived Gharalis, who takes extra damage under {spell:1287664}, and hit Kathris hard whenever she is out.",
			},
			{
				role = HEALER,
				"{spell:1263086} cannot be removed and is up for most of the fight, so raid damage is constant.",
				"The tank takes a heavy hit and a long bleed from every {spell:1263129}.",
				"Expect {spell:1298627} damage on the players carrying it and anyone next to them until they reach the water.",
			},
			{
				role = TANK,
				"Swap after each {spell:1263129}.",
				"Tank him near the water's edge so players carrying {spell:1298627} have a short walk.",
			}
		},
		abilities = {
			{ spell = 1263129 }, -- Vicious Bite
			{ spell = 1263086 }, -- Boiling Scream
			{ spell = 1263726 }, -- Rotting Spit
			{ spell = 1298627 }, -- Reeking Miasma
			{ spell = 1287664 }, -- Unstable Possession
		}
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
		overview = {
			"The tormented spirit that drove Gharalis, cornered at the end of the Undergrove after fleeing his body, and wanting only for the torment to end.",
			{ heading = "Overview" },
			"A short fight that tests the raid's damage. She begins already wounded, at around 40% health. Between intermissions Kathris casts {spell:1269546}, which damages and silences the raid unless it is interrupted, curses players with {spell:1289435}, hits her tank with {spell:1269404} and channels {spell:1269554} on everyone. At around 30%, 20% and 10% health she moves to the centre of the room and casts {spell:1270498}, giving {spell:1269555} to more players each time. When it runs out, each carrier drops a pool of shadow and a ghost that walks towards Kathris. Every ghost that reaches her hurts the whole raid, and every ghost spawned adds a stack of {spell:1270187}.",
			{
				role = DAMAGE,
				"Interrupt every {spell:1269546}. Set an order before the pull.",
				"With {spell:1269555}, run well away from the boss and stand loosely with the other carriers, so the ghosts appear together and have a long walk. Then kill them before they arrive; stuns work on them.",
				"At the last intermission, with the most ghosts, many groups control the ghosts and finish the boss instead.",
			},
			{
				role = HEALER,
				"Remove the {spell:1289435} curse quickly. A player who keeps it too long is mind controlled.",
				"Heal through {spell:1269554}, and expect a spike in each intermission as {spell:1269555} goes off on its carriers and the players beside them.",
				"She may also fear several players at once, so bring Tremor Totem or Fear Ward if you have them.",
			},
			{
				role = TANK,
				"{spell:1269404} leaves you taking far more from the next one. Swap after each if you have two tanks; some groups use one and ride it out.",
				"Hold her at the edge of the room ahead of each intermission, so the centre she moves to is as far from the raid as possible.",
			}
		},
		abilities = {
			{ spell = 1269546 }, -- Shriek
			{ spell = 1289435 }, -- Tortured Mind
			{ spell = 1269404 }, -- Shrouding Bolt
			{ spell = 1269554 }, -- Haunt
			{ spell = 1270498 }, -- Soul Tether
			{ spell = 1269555 }, -- Soul Rip
			{ spell = 1270187 }, -- Soul Vigor
		}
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
		overview = {
			"Elder Sendariel, Lady Starsong, Baelin Ashleaf and Mave Whisperwind, four druids who serve the Wild King. They gather beneath the Rootspire, where the way down opens only once the guardians of all three paths have fallen.",
			{ heading = "Overview" },
			"All four fight at once and share a single health pool. Each carries an aura that reaches the players or council members near them, so they are tanked apart. Mave is the healer: {spell:1289135} strengthens the others and her {spell:1280634} undoes the raid's work if it is ever allowed to finish. Baelin shifts between cat and bear, shielding his allies with {spell:1289138}; as a cat he bleeds his tank and uses {spell:1289238}, as a bear he hits with {spell:1289144} and casts {spell:1289145}, and when bear form ends he is stunned ({spell:1289143}). Lady Starsong weakens nearby players with {spell:1289131} and casts {spell:1280468}, {spell:1280472} and {spell:1289133}. Elder Sendariel is usually the raid's main target: {spell:1289126} cuts healing for players near him, and he calls Treants with {spell:1281765}, drops {spell:1289130} and protects himself or an ally with {spell:1289128}.",
			{
				role = DAMAGE,
				"Interrupt every {spell:1280634}. This is the one job that cannot be missed.",
				"Switch targets when {spell:1289128} goes up, and leave {spell:1289130} as soon as it lands on you.",
				"Hunters remove {spell:1289238} from Baelin with Tranquilizing Shot. Purge {spell:1280564} from the council where you can.",
				"Cleave the Treants down where their tank holds them, and make the most of the window while Baelin is stunned.",
			},
			{
				role = HEALER,
				"Cleanse {spell:1289133}, a Poison that lands on a large part of the raid and lowers their chance to hit.",
				"Dispelling {spell:1280468} from Starsong's tank leaves a pool of {spell:1335345} beneath them, so make sure they are ready to step out.",
				"Baelin hits the hardest of the four, and his tank wants a healer of their own.",
				"Anyone standing near Sendariel receives less healing from {spell:1289126}.",
			},
			{
				role = TANK,
				"Hold the four well apart so their auras do not overlap, one tank to each where numbers allow.",
				"Tank Baelin behind a pillar or up the ramp. {spell:1289145} needs line of sight to reach his allies.",
				"Lady Starsong can be held by a ranged tank from outside {spell:1289131}. Sendariel's Treants need picking up as each batch appears.",
			}
		},
		abilities = {
			{ spell = 1289135 }, -- Lunar Guidance
			{ spell = 1280634 }, -- Tranquility
			{ spell = 1280564 }, -- Rejuvenation
			{ spell = 1280669 }, -- Sunfire
			{ spell = 1289138 }, -- Savage Guidance
			{ spell = 1289140 }, -- Rake
			{ spell = 1289141 }, -- Rip
			{ spell = 1289238 }, -- Tiger's Fury
			{ spell = 1289144 }, -- Maul
			{ spell = 1289145 }, -- Empowering Roar
			{ spell = 1289143 }, -- Stun
			{ spell = 1289131 }, -- Astral Weakness
			{ spell = 1280468 }, -- Moonfire
			{ spell = 1335345 }, -- Arcane Weakness
			{ spell = 1280472 }, -- Starsurge
			{ spell = 1280471 }, -- Arcane Wrath
			{ spell = 1289133 }, -- Mass Insect Swarm
			{ spell = 1289126 }, -- Emerald Weakness
			{ spell = 1281765 }, -- Force of Nature
			{ spell = 1289130 }, -- Hurricane
			{ spell = 1289128 }, -- Barkskin
		}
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
		overview = {
			"A green dragon tied to the Emerald Dream, bound in roots where the council's chamber has collapsed. He wants only to be left to his peace, and has to be subdued rather than slain.",
			{ heading = "Overview" },
			"Nythus is rooted at the back of the platform and can be turned but not moved. {spell:1270260} wears at the whole raid for the entire fight. {spell:1315237} is a frontal breath that makes its victims take more Nature damage, {spell:1271000} binds several players in vines that kill them if they are not freed in time, and {spell:1270262} strikes whoever stands farthest from him and chains to players near them. He starts with no mana; when it fills he casts {spell:1270643}, which speeds up the raid and its mana regeneration for a while, and then falls into {spell:1270648}, stunned and taking extra damage. The fight ends at around 10% health, when he turns friendly.",
			{
				role = DAMAGE,
				"Swap to the brambles the moment {spell:1271000} goes out. A bound player can attack their own, and crowd control on a bramble resets its killing cast.",
				"Two ranged players stand apart in the middle of the room and take turns being farthest away, to bait {spell:1270262}. Nobody else stands near them.",
				"Save cooldowns for {spell:1270648}. A set of brambles comes just before it, so free those players first.",
			},
			{
				role = HEALER,
				"{spell:1270260} is steady raid damage from start to finish.",
				"Players held by {spell:1271000} take damage until they are freed, and one of them may be a tank.",
				"Use the mana from {spell:1270810} freely. It is there to be spent.",
			},
			{
				role = TANK,
				"Turn Nythus to one side so {spell:1315237} hits only you, with the raid on the other side.",
				"Swap every one or two stacks of {spell:1315237}, since each makes the next breath worse.",
			}
		},
		abilities = {
			{ spell = 1270260 }, -- Rootbound Agony
			{ spell = 1315237 }, -- Breath of Decay
			{ spell = 1271000 }, -- Crushing Brambles
			{ spell = 1270262 }, -- Emerald Lightning
			{ spell = 1270643 }, -- Unstable Dream
			{ spell = 1270810 }, -- Unstable Dream (the players' buff)
			{ spell = 1270648 }, -- Dreamless Waking
		}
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
		overview = {
			"Valdrus Blackthorne, the Wild King, whom Bandalar and the Council of Thorns serve, waiting beyond the portal that opens once Nythus has been subdued. He draws on the powers of several Wild Gods, and is at times overwhelmed by them.",
			{ heading = "Overview" },
			"In the first phase he cycles through three animal forms in a random order, dropping back to human form in between to cast {spell:1270178} at his tank. {spell:1268774} brings {spell:1269603} and {spell:1269585}. {spell:1268815} brings {spell:1269624} and {spell:1269767}. {spell:1268826} brings {spell:1269904} and {spell:1269868}. As his health falls he adds {spell:1269045}, constant damage on the raid, and then {spell:1269047}, which sends Wild Spirits after random players for the rest of the fight. At a little under half health he casts {spell:1269150} and the second phase begins: he keeps most of his earlier abilities, loses {spell:1269767} and {spell:1269868}, and adds {spell:1269532} pools that heal him from anyone standing inside.",
			{
				role = DAMAGE,
				"Break teammates out of {spell:1269767} as soon as the cocoons appear.",
				"In {spell:1268826}, melee stand behind him at the edge of their reach and ranged stay well back, so {spell:1269904} has few players to chain to. Move away from where {spell:1269868} lands, then re-form.",
				"Ranged kill the Wild Spirits first. If one is fixed on you, lead it through the boss so melee can cleave it.",
				"Get out of {spell:1269532} pools at once. Every tick you take heals him.",
			},
			{
				role = HEALER,
				"Dispel {spell:1269585}, a Magic fear on several players, and keep a Tremor Totem down. Cleanse the {spell:1269624} poison.",
				"A tank with {spell:1269603} bleeds heavily and takes much less healing until the swap.",
				"{spell:1269045} never stops once it starts, so raid healing only gets heavier as the fight goes on.",
			},
			{
				role = TANK,
				"Swap on each {spell:1269603}.",
				"In {spell:1268826} stand alone in front of him. {spell:1269904} starts on you and jumps to anyone close.",
				"In the second phase do not taunt for {spell:1269603} while {spell:1269904} is being cast, or it chains into the melee. A Grounding Totem in the tank's party can absorb one.",
			}
		},
		abilities = {
			{ spell = 1270178 }, -- Cosmic Wrath
			{ spell = 1268774 }, -- Dread Raven Form
			{ spell = 1269603 }, -- Dire Laceration
			{ spell = 1269585 }, -- Dreadful Screech
			{ spell = 1268815 }, -- Spider Form
			{ spell = 1269624 }, -- Malignancy
			{ spell = 1269767 }, -- Silken Tomb
			{ spell = 1268826 }, -- Thunder Lizard Form
			{ spell = 1269904 }, -- Chain Lightning
			{ spell = 1269868 }, -- Savage Slam
			{ spell = 1269045 }, -- Dreamfall
			{ spell = 1269047 }, -- Convoke the Spirits
			{ spell = 1269150 }, -- Wild Form
			{ spell = 1269532 }, -- Assimilation
		}
	},
})
