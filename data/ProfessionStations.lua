--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: FooxyTV

Crafting stations inside dungeons, for Suggested Content. Each is
{ instance, profession, minSkill, text, filter }: the instance by our name for it,
the profession by its English name (see services/ProfessionService.lua for why
English), the skill at which the station becomes useful, the line the card shows,
and a client tag read exactly as loot's is. The line is kept short -- the station's
name and "is here" -- because the small card holds three lines and a sentence that
wraps costs two of them (see SuggestionService.Describe).

The order is the priority for the right-hand card.

minSkill is the lowest skill at which a recipe needs the station, from memory of
the Classic recipes rather than from a source shipped with the addon, so treat it as
a judgement. Where unsure the higher number was taken, so a card can come late but
never early:

- Smelt Dark Iron needs Mining 230 and the Black Forge. Confident: 230 is also the
  skill Dark Iron ore needs to mine.
- The Black Anvil's lowest Dark Iron plans are the Dark Iron Pulverizer, at
  Blacksmithing 265 (Dark Iron Mail follows at 270), so 265. Fairly confident, and
  the reviewer remembered the same number.
- The vanilla flasks (Titans, Distilled Wisdom, Supreme Power, Chromatic
  Resistance, Petrification) need Alchemy 300 and the Alchemy Lab. Confident.

Tags: Blackrock Depths and both its stations are on every Classic-line client,
TBC included, so "all"; Forever shows them only if its client lists the
instance, which ProfessionService checks. The Alchemy Lab is tagged "classic"
(Era, SoD and Forever, not TBC) because whether TBC still requires it for the old
flasks is not known, and an absent card is better than a wrong one.
]]
select(2, ...).SetupGlobalFacade()

ProfessionService.Register({
	{
		instance = "Blackrock Depths",
		profession = "Blacksmithing",
		minSkill = 265,
		text = "The Black Anvil is here.",
		filter = "all",
	},
	{
		instance = "Blackrock Depths",
		profession = "Mining",
		minSkill = 230,
		text = "The Black Forge is here.",
		filter = "all",
	},
	{
		instance = "Scholomance",
		profession = "Alchemy",
		minSkill = 300,
		text = "The Alchemy Lab is here.",
		filter = "classic",
	},
})
