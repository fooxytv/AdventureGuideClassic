--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: FooxyTV
]]
select(2, ...).SetupGlobalFacade()

--[[
	Release notes for the what's-new window, one entry per version, any order.

	The window opens once after an update whose base version (1.11.0 for every
	1.11.0 alpha) has an entry here, so a release with nothing to say simply
	leaves no entry.

	A feature's image is a PNG in images/, recommended 512x256. `I` returns a path
	for any key, so a typo or a screenshot that was never added shows as a blank
	picture rather than an error; leave `image` out for a text-only feature.
]]
WhatsNewService.Register({
	-- DRAFT: the maintainer edits this wording and supplies the screenshots.
	{
		version = "1.11.0",
		features = {
			{
				title = "Dungeon tracker",
				text = "Inside a dungeon or raid, a tracker lists its bosses and ticks"
					.. " them off as they fall. It times the run with a split for each"
					.. " boss, shows a boss's wishlist items when you hover over it, and"
					.. " comes in three styles: pick one in Settings.",
				image = I.WhatsNew_DungeonTracker,
			},
			{
				title = "Forever's dungeons",
				text = "Every Forever dungeon is now in the journal, with its bosses,"
					.. " quests and its own lore art.",
			},
			{
				title = "New boss portraits",
				text = "Many bosses that had a stand-in picture now have a portrait of"
					.. " their own, with more of Forever's on the way.",
			},
		},
		changes = {
			"Linking an item from a loot row now works with the chat box closed, and quest rewards can be linked too.",
			"Suggestions no longer offer a dungeon that belongs to the other faction.",
			"The minimap button now uses LibDBIcon, so minimap button addons can manage it.",
			"On Forever, the map button opens a dungeon's map in Leatrix Maps when you have it.",
			"On Forever, EllesmereUI can now skin the journal.",
			"Karazhan Crypts and Demon Fall Canyon have their own lore backgrounds.",
			"The instance list says so when it is empty instead of showing nothing.",
			"Fixed boss overview text that was sometimes cut off after one line.",
			"/agc layer shows which layer and shard you are on.",
		},
	},
	{
		version = "1.10.0",
		changes = {
			"The journal opens on what to do next: dungeons suggested for your level, open quests and wishlist.",
			"It remembers where you were levelling and reminds you when you come back.",
			"Every instance and boss shows its real level, type and classification.",
			"The journal reopens on the tab you closed it on.",
		},
	},
})
