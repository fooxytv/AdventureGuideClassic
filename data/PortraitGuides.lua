select(2, ...).SetupGlobalFacade()

--[[
	Retail portraits to line a new cut up against, per encounterID, shown by the
	portrait studio's guide overlay (ui/PortraitGuide.lua).

	GENERATED FILE -- written by tools/gen_portrait_guides.py from a wago.tools
	model match. Do not hand-edit except to add or override an entry; a regenerate
	replaces the lot.

	file   the retail portrait's file id
	boss   the retail boss that shares the model
	name   that boss's UI-EJ-BOSS-<...> portrait name
	match  how the model was matched: "display" (same display id), "skin" (same
	       model and skin) or "model" (same model only, weakest)
]]
PortraitGuides = {
	[3494] = { file = 607538, boss = "Ancient Stone Keeper", name = "UI-EJ-BOSS-Ancient Stone Keeper", match = "model" }, -- Plunder (The Hall of Thanes)
}
