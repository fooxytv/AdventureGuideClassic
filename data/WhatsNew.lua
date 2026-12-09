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

	The window is a copy of retail's What's New splash, with three picture slots,
	filled in order:

	  features[1]  the big round picture on the right, 410x410
	  features[2]  the top-left picture, 286x177
	  features[3]  the bottom-left picture, 286x177

	Further features are not shown. Each feature's title and text are drawn over
	the bottom of its picture, on a dark shade the window adds, so:

	  Big: a 410x410 PNG with the subject centred. It is cut to a circle about 408
	  across, so the corners are never seen; a PNG already cut to a circle on a
	  transparent ground works as well. The bottom ~260px sits under the shade and
	  the text. Title up to 2 lines, text up to 3 (about 100 characters).

	  Small: a 286x177 PNG. The bottom ~90px sits under the shade and the text.
	  Title 1 line, text up to 2 (about 80 characters).

	Longer text is cut off with an ellipsis.

	Two pictures may share one sheet: `texCoords = { left, right, top, bottom }`
	(fractions of the sheet) picks the part to show, as SetTexCoord does.

	A slot with no feature, or a feature with no `image`, shows the addon's own
	filler picture (the Hall of Thanes lore art) instead. `I` returns a path for
	any key, though, so a typo or a PNG that was never added draws as nothing
	rather than as the filler -- check new keys in game.

	Every change is listed on the window's "See all changes" page.
]]
WhatsNewService.Register({
	-- DRAFT: the maintainer edits this wording and supplies the screenshots.
	{
		version = "1.11.0",
		features = {
			-- The big round picture.
			{
				title = "Dungeon tracker",
				text = "Lists the bosses of your dungeon or raid, ticks them off and"
					.. " times the run. Three styles, in Settings.",
				-- Shows the filler until images/WhatsNew_DungeonTracker.png (410x410)
				-- exists; then add: image = I.WhatsNew_DungeonTracker,
			},
			-- Top left, then bottom left. No screenshots yet, so both show the filler.
			{
				title = "Forever's dungeons",
				text = "Forever's dungeons now have their bosses, quests and lore art"
					.. " in the journal.",
			},
			{
				title = "New boss portraits",
				text = "Many bosses now have a portrait of their own, with more of"
					.. " Forever's on the way.",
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
