select(2, ...).SetupGlobalFacade()

--[[
	Retail portraits to line a new cut up against, per encounterID, shown by the
	portrait studio's guide overlay (ui/PortraitGuide.lua).

	GENERATED FILE -- written by tools/gen_portrait_guides.py from a wago.tools
	model match. Do not hand-edit except to add or override an entry; a regenerate
	rewrites every entry the match covers and keeps the rest as written. To keep
	a hand entry for an encounter the match does cover, end its line with a
	comment containing "override", e.g. -- Bjork, override: frames him better.

	file   the retail portrait's file id
	boss   the retail boss that shares the model
	name   that boss's UI-EJ-BOSS-<...> portrait name
	match  how the model was matched, best first: "display" (same display id),
	       "name" (same boss name), "skin" (same model and skin), "model" (same
	       model, or retail's remake of it), "race" (same humanoid race body:
	       gear and face differ) or "family" (the same kind of creature only:
	       a pose guide at best)
]]
PortraitGuides = {
	[594] = { file = 607614, boss = "Gahz'rilla", name = "UI-EJ-BOSS-ghazan", match = "name" }, -- Gahz'rilla (Zul'Farrak)
	[2742] = { file = 5875512, boss = "Sneed", name = "UI-EJ-BOSS-Sneed", match = "name" }, -- Sneed (The Deadmines)
	[3312] = { file = 607540, boss = "Anomalus", name = "UI-EJ-BOSS-Anomalus", match = "skin" }, -- Mana Wraith (City of Dalaran)
	[3353] = { file = 607719, boss = "Mother Smolderweb", name = "UI-EJ-BOSS-Mother Smolderweb", match = "family" }, -- Witherfang (Ruins of Lordaeron)
	[3357] = { file = 607792, boss = "The Unforgiven", name = "UI-EJ-BOSS-The Unforgiven", match = "family" }, -- The Abandoned (Ruins of Lordaeron)
	[3408] = { file = 5875510, boss = "Postmaster Malown", name = "UI-EJ-BOSS-postmastermalown", match = "race" }, -- Lordaeron Captain (Ruins of Lordaeron)
	[3412] = { file = 607791, boss = "Magistrate Barthilas", name = "UI-EJ-BOSS-the ravenian", match = "model" }, -- Bjork (Ruins of Lordaeron)
	[3449] = { file = 607811, boss = "Warbringer O'mrogg", name = "UI-EJ-BOSS-Warbringer Omrogg", match = "family" }, -- Nar'gurk (Krol'dok Stronghold)
	[3450] = { file = 5875511, boss = "Rhahk'Zor", name = "UI-EJ-BOSS-RhahkZor", match = "family" }, -- Slavecrusher Grox (Krol'dok Stronghold)
	[3451] = { file = 1378985, boss = "High King Maulgar", name = "UI-EJ-BOSS-High King Maulgar", match = "skin" }, -- Overseer Mugg (Krol'dok Stronghold)
	[3452] = { file = 1778351, boss = "Skycap'n Kragg", name = "UI-EJ-BOSS-Skycapn Kragg", match = "race" }, -- Twilight Commander Zarmok (Krol'dok Stronghold)
	[3453] = { file = 2497787, boss = "Ma'ra Grimfang", name = "UI-EJ-BOSS-mara-grimfang", match = "race" }, -- Handler Ashka (Krol'dok Stronghold)
	[3474] = { file = 522230, boss = "Gri'lek", name = "UI-EJ-BOSS-Grilek", match = "model" }, -- Zul'Alai (The Drowned City)
	[3475] = { file = 1378986, boss = "High Warlord Naj'entus", name = "UI-EJ-BOSS-High Warlord Najentus", match = "model" }, -- Var'Taka (The Drowned City)
	[3476] = { file = 1778351, boss = "Skycap'n Kragg", name = "UI-EJ-BOSS-Skycapn Kragg", match = "race" }, -- Captain Dreadrise (The Drowned City)
	[3479] = { file = 2497779, boss = "Pa'ku's Aspect", name = "UI-EJ-BOSS-gonks-aspect", match = "race" }, -- Min'loth the Serpent (The Drowned City)
	[3480] = { file = 607761, boss = "Rotgrip", name = "UI-EJ-BOSS-Rotgrip", match = "skin" }, -- Saltspine (Excavation Site: Wetlands)
	[3482] = { file = 607729, boss = "Obsidian Sentinel", name = "UI-EJ-BOSS-Obsidian Sentinel", match = "model" }, -- Relic Guardian (Excavation Site: Wetlands)
	[3494] = { file = 607538, boss = "Ancient Stone Keeper", name = "UI-EJ-BOSS-Ancient Stone Keeper", match = "model" }, -- Plunder (The Hall of Thanes)
	[3498] = { file = 607672, boss = "King Dred", name = "UI-EJ-BOSS-King Dred", match = "model" }, -- Titanosaur (The Shaper's Terrace)
	[3500] = { file = 607775, boss = "Skum", name = "UI-EJ-BOSS-Skum", match = "model" }, -- Thunderhoof (The Shaper's Terrace)
	[3502] = { file = 607664, boss = "Ironaya", name = "UI-EJ-BOSS-Ironaya", match = "model" }, -- Nanaya (The Shaper's Terrace)
	[3504] = { file = 2497780, boss = "Grong the Revenant", name = "UI-EJ-BOSS-grong-the-revenant", match = "family" }, -- King Op (The Shaper's Terrace)
	[3507] = { file = 796774, boss = "Horridon", name = "UI-EJ-BOSS-Horridon", match = "family" }, -- Direhorn Matriarch (The Shaper's Terrace)
	[3644] = { file = 607805, boss = "Verdan the Everliving", name = "UI-EJ-BOSS-Verdan the Everliving", match = "model" }, -- Highland Horror (Excavation Site: Wetlands)
}
