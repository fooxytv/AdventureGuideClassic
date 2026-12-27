--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: FooxyTV
]]
select(2, ...).SetupGlobalFacade()

local component = UI.CreateComponent("Suggest")
local components
local suggest
local panes = { }
local offset = 0
--[[
	The right-hand carousel: the reminders last drawn, which one is showing, that
	card's key, and whether the reader has stepped it since the page was opened. Only
	a stepped carousel follows its card across a redraw; otherwise it shows the first,
	which is the best (SuggestionService.ReminderPosition). Opening the page or the
	journal starts again at the first card: a reminder is about now, and opening on
	the third card from last time would hide what the first one says today.
]]
local reminders = { }
local reminderPosition, reminderKey, reminderStepped = 1, nil, false

--[[
	Blizzard's own Adventure Guide furniture, measured off
	Interface/EncounterJournal/AdventureGuide.blp -- a 512x512 sheet that holds
	nothing but this page's parts. The atlas names (adventureguide-pane-large and
	the rest) do not resolve on these clients, so the sheet ships in images/ and
	the coordinates live here, as ui/SeasonalDecor.lua does for its own sheet.
]]
local SHEET = I.AdventureGuide
local LARGE = { 0, 0.654297, 0.322266, 0.980469, width = 335, height = 337 }
local SMALL = { 0, 0.671875, 0, 0.314453, width = 344, height = 161 }
local RING = { 0.775391, 0.958984, 0.001953, 0.1875, width = 94, height = 95 }
local REWARD = { 0.677734, 0.771484, 0.001953, 0.095703, width = 48, height = 48 }

local HEADER_HEIGHT = 44
-- 335 + 30 + 344. Blizzard drew these for a narrower frame than ours, so the
-- group is centred rather than stretched -- the panes are art, not a layout.
local GROUP_WIDTH = LARGE.width + 30 + SMALL.width

--[[
	Portrait and ring, at the size the art was drawn for and the size Blizzard draws
	it at: a 94pt ring around a 64pt icon, on both panes.

	The ring was shrunk once to stop it dominating the small pane, which treated the
	symptom. Measured off the sheet, its opaque band runs from radius 29 to 34 of the
	94pt box, so the hole is 58 across -- and a square icon cannot both fill that
	hole and keep its corners behind the band: 58 across to fill it, 48 at most to
	hide them. That is why the portrait is masked round rather than inset, and why
	shrinking it put corners out past the band.

	What keeps a 94pt ring off a 161pt pane is the overhang, not the size. Retail
	hangs the small pane's portrait off its top-left corner, which is copied below.
]]
-- 91, not Blizzard's 64: the mask below rounds an icon to 0.703 of its size, so
-- 64 came out a 45pt circle in a 58pt hole. 91 gives 64, which clears the hole
-- and still sits inside the band's solid part.
local RING_SIZE, ICON_SIZE = 94, 91
--[[
	The badge keeps its 30. Its ring's hole is 18 across and the mask rounds 30 to
	21, so it already fills -- which matches its looking right while the big one
	did not. Only the nudge is new.
]]
local REWARD_ICON = 30

--[[
	The mask that actually rounds an icon on these clients.

	Interface\CharacterFrame\TempPortraitAlphaMask was the obvious choice and does
	not work: it draws the art in the top-left of a disc wider than the icon, so
	the picture sits small and off-centre inside the ring with black around it.
	Its 64pt sibling does the same, and so does a centred 64pt circle made for the
	job, which rules out the file's dimensions as the difference.

	This one is already shipped and already used -- ui/EncounterFrame.lua masks the
	instance button's icon with it, on the texture ui/Info.lua builds -- and
	photographed against the others at 32, 64 and 96 points it is the only one
	that gives a filled circle at every size. Why the client treats it differently
	is not known; that it does is measured.

	/agc icontest on the debug/icon-probe branch draws that comparison, if a mask
	ever needs choosing again. Do not swap this on reasoning alone.
]]
local PORTRAIT_MASK = I.InstanceButtonIconMask

--[[
	Where that mask's circle actually is, and how big it comes out.

	It is cut for the instance button, not for a ring: the circle spans (3, 1) to
	(48, 46) of the 64pt file, so it is 45pt across -- 0.703 of the file -- with
	its middle 6.5 left and 8.5 up of the file's. Masking an icon with it
	therefore rounds the picture smaller than the icon and off to one side, which
	is why the portrait sat small and high-left inside the ring.

	Both are fixed by placing rather than by redrawing: the icon is sized so the
	circle reaches the hole, and moved by the offset so it lands in the middle.
	The ring is positioned by the layout and the icon hangs off the ring, which is
	the opposite of how it was -- anchored the other way the icon would drag the
	ring along with it and nothing would move.

	A copy of the file with its circle recentred would have been tidier and does
	not work: it renders with a flat dark band across the bottom, on every icon
	tried. Two files measuring as identical circles behave differently and nothing
	here explains why, so the working one is left alone. /agc icontest on the
	debug/icon-probe branch photographs the comparison.
]]
local MASK_OFFSET_X, MASK_OFFSET_Y = 6.5, 8.5

local function MaskOffset(size)
	local scale = size / 64
	return MASK_OFFSET_X * scale, -MASK_OFFSET_Y * scale
end

--[[
	The levelling reminder's portrait. A map, because that pane is about a place
	and the client has no art for a zone. Checked against the client's own icon
	set rather than guessed: I is a path generator, so a name that does not exist
	is a blank ring instead of an error.
]]
local LEFT_OFF_ICON = "Interface\\Icons\\INV_Misc_Map_01"

--[[
	Blizzard's own ink and lettering for these panes, read off the retail frame: a
	black heading over a dark red body, in two faces that differ by more than their
	size so the two do not read as one block of text. Near-black over dark red, in
	one face, read as exactly that.

	QuestFont_Huge and SystemFont_Med1 are the parchment pair and are what retail
	uses here. Both exist on the classic line, but a client that lacks one gets a
	plainer face rather than no face: a font string built from a template that does
	not exist has no font at all and draws nothing.
]]
local TITLE_COLOUR = { 0, 0, 0 }
local BODY_COLOUR = { 0.2824, 0.0157, 0.0157 }

local function FirstFont(...)
	for index = 1, select("#", ...) do
		local name = select(index, ...)
		if _G[name] then return name end
	end
	return "GameFontNormal"
end

local TITLE_FONT = FirstFont("QuestFont_Huge", "GameFontNormalLarge")
local BODY_FONT = FirstFont("SystemFont_Med1", "GameFontNormal")

-- `size` overrides the piece's natural dimensions, for the square ring pieces.
local function ApplyPiece(texture, piece, size)
	texture:SetTexture(SHEET)
	texture:SetTexCoord(piece[1], piece[2], piece[3], piece[4])
	texture:SetSize(size or piece.width, size or piece.height)
end

--[[
	A round portrait, where the client can do it.

	SetMask is what Blizzard uses here, and the ring is a ring -- its middle is
	transparent -- so an unmasked square icon shows its corners through it. Where
	the method is missing the icon is inset instead, which trims the icon's own
	border and leaves the ring sitting on a slightly small square. Less pretty,
	never broken.
]]
local function MaskIcon(texture)
	if texture.SetMask then
		texture:SetMask(PORTRAIT_MASK)
	else
		texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	end
end

--[[
	Mask first, texture second, and both every time a pane is filled rather than
	once when it is built. That is the order Blizzard's own refresh uses, in both of
	its branches, and it is not decoration: a mask set on a texture that already
	carries its file does not reliably take, and an unmasked icon shows its corners
	past the ring -- the hole is wider than the band can cover.
]]
local function SetIcon(texture, icon)
	MaskIcon(texture)
	texture:SetTexture(icon or QUESTION_MARK_ICON or 134400)
end

--[[
	What to put in the ring for an instance.

	Every instance with no art of its own carries the same placeholder id in the
	data files, and it draws as a question mark. That is honest in a list and poor
	in a 94pt ring, which is the whole subject of the pane.

	Five of those instances did have a picture -- the dungeon art shipped in
	images/ -- which is now cropped square and pointed at by their icon field, so
	they arrive here needing nothing special. What is left over gets the journal's
	own generic creature portrait, which is what retail shows for a creature it
	has no art for.

	Cropping the art rather than the quad is not a preference: a texture carrying
	a mask cannot be given tex coords at all, and asking raises an error.
]]
local PLACEHOLDER_ICON = 527422
local GENERIC_ICON = "Interface\\EncounterJournal\\UI-EJ-GenericSearchCreature"

local function InstanceIcon(instance)
	local icon = instance.icon
	if not icon or icon == PLACEHOLDER_ICON then return GENERIC_ICON end
	return icon
end

--[[
	What to say about an instance, from what the service decided is true of it.

	The words and which of them fit live in SuggestionService.Describe, because a
	card can now carry more reasons than its pane holds and choosing which survive
	is tested without frames. The view says which pane, and joins the lines.
]]
local function Describe(suggestion, large)
	local lines = SuggestionService.Describe(suggestion, large and "large" or "small")
	return table.concat(lines, "\n")
end

--[[
	What the pane's button offers.

	A locked instance reads as a look rather than as a trip: the journal shows its
	bosses and its loot at any level, which is the point of offering it four levels
	early, but the player cannot walk in yet and the button should not imply they
	can.
]]
local function ButtonLabel(suggestion)
	if suggestion.kind == "enchant" then return "Character" end
	if suggestion.kind == "locked" then return "Preview" end
	if suggestion.kind == "cleared" then return "Revisit" end
	return "Open"
end

-- How long ago, in words. Past a month the number stops being the useful part.
local function AgePhrase(days)
	if not days then return nil end
	if days == 0 then return "today" end
	if days == 1 then return "yesterday" end
	if days <= 30 then return ("%d days ago"):format(days) end
	return "a while back"
end

--[[
	The bottom-right pane: where this character was levelling.

	A card rather than a suggestion. It is not an instance and there is nowhere to
	send anyone -- the client will not open the world map to a zone by name -- so
	the pane hides its button rather than offering a trip it cannot make.

	The service decides which of the two cases holds and the words are here, as
	they are for the instances. A remembered zone is stated; a zone worked out
	from the quest log is worded as the deduction it is.
]]
--[[
	The quest badge's icon, and how many quests the tooltip names before it stops
	counting them out. Ten is already more than the pane could ever say.
]]
local QUEST_ICON = "Interface\\Icons\\INV_Misc_Note_01"
local MAX_TOOLTIP_QUESTS = 10

local function QuestBadge(state)
	local titles = state.questTitles
	if not (titles and #titles > 0) then return nil end
	local lines = { }
	for index = 1, math.min(#titles, MAX_TOOLTIP_QUESTS) do
		lines[index] = titles[index]
	end
	if #titles > MAX_TOOLTIP_QUESTS then
		lines[#lines + 1] = ("...and %d more."):format(#titles - MAX_TOOLTIP_QUESTS)
	end
	return { icon = QUEST_ICON, title = state.zone, lines = lines }
end

local function LeftOffCard()
	local state = LevellingService and LevellingService.GetWhereYouLeftOff()
	if not (state and state.zone) then return nil end

	local lines = { }
	if state.remembered then
		local age = AgePhrase(state.days)
		lines[1] = age and ("You left off here, %s."):format(age)
				or "This is where you left off."
		if state.level then
			lines[#lines + 1] = ("You were level %d."):format(state.level)
		end
	else
		lines[1] = "Where your open quests are."
	end

	local quests = state.quests or 0
	if quests == 1 then
		lines[#lines + 1] = "One quest still open."
	elseif quests > 1 then
		lines[#lines + 1] = ("%d quests still open."):format(quests)
	end

	return {
		title = state.zone,
		description = table.concat(lines, "\n"),
		icon = LEFT_OFF_ICON,
		badge = QuestBadge(state),
	}
end

--[[
	The enchant card's portrait: the Enchanting profession's own icon, a plain file
	path that every client in the line carries (CLAUDE.md, "Artwork": no atlas names).
]]
local ENCHANT_ICON = "Interface\\Icons\\Trade_Engraving"

--[[
	The enchant card's button opens the character pane, where the gear is.

	ToggleCharacter is Blizzard's own call for the C key. Opening a panel from addon
	code is fine out of combat; in combat lockdown the panel manager is not ours to
	drive, so the click does nothing then rather than risk a blocked action. A pane
	already open is left alone rather than toggled shut. No button at all on a client
	without the function.
]]
local function CanOpenCharacterPane()
	return ToggleCharacter ~= nil
end

local function OpenCharacterPane()
	if not CanOpenCharacterPane() or InCombatLockdown() then return end
	if PaperDollFrame and PaperDollFrame:IsVisible() then return end
	ToggleCharacter("PaperDollFrame")
end

--[[
	Find group: a small round icon at the portrait ring's lower left, the mirror of
	the badge at its lower right, so a card can carry both. Shown for a wishlist entry
	or an unsaved raid's lockout card, on either pane, where this client can do
	anything about it (SuggestionService.OffersFindGroup). Compat.FindGroup decides
	what a click does -- a search in the group finder, the group finder unfiltered, or
	a line left in chat to send -- and the tooltip says which before it is pressed.

	In combat lockdown Compat refuses and the click does nothing; the tooltip says so.
]]
local FIND_GROUP_LABEL = "Find group"

--[[
	The game's own looking-for-group eye: the first frame of the minimap eye's sprite
	sheet, 64pt frames on a 512x256 file, so one frame is an eighth across and a
	quarter down. A file path, not an atlas name (CLAUDE.md, "Artwork"). It carries
	tex coords, so it is never masked -- a masked texture refuses them -- and it does
	not need to be: the eye is drawn on a transparent ground and the ring covers its
	edge. A plain square fallback icon is inset the way an unmasked portrait is.

	If the eye ever comes up blank, the alternatives, most to least eye-like:
	  "Interface\\LFGFrame\\BattlenetWorking0"  -- one eye frame, coords nil
	  "Interface\\Icons\\INV_Misc_GroupLooking" -- square icon, coords nil
	  "Interface\\Icons\\INV_Misc_GroupNeedMore"
]]
local FIND_GROUP_ICON = "Interface\\LFGFrame\\LFG-Eye"

--[[
	Size and place, all tunable from one in-game look.

	First cut drew the badge at the reward ring's full 48 with the whole 64pt eye
	cell at 30. Measured off a screenshot (1.34px per pt: the big pane's 335pt is
	450px), that was a 55px ring beside a ~90px portrait ring, and the eye itself
	about 18px. The cell is mostly transparent padding -- the eye fills roughly its
	middle half -- so 30pt of cell is ~15pt of eye in a hole of ~20pt (the reward
	ring's hole is ~0.42 of its box, where a masked 30 icon rounds to 21 and fills).

	Now:
	  portrait ring  94pt box, visible band at radius 29-34 (64pt portrait)
	  badge          30pt box = 0.625 of 48, ring art scaled with it (48 texels
	                 drawn ~40px, a plain downscale)
	  hole           0.42 * 30 = ~12.5pt
	  eye crop       inset 0.24 of a cell each side -> 0.52 of a cell shown, eye
	                 0.5 / 0.52 = 96% of the texture
	  eye texture    14pt -> eye ~13.5pt, just over the hole so the band covers
	                 its rim; the square's corners (radius 9.9) sit under the band
	                 (radius 6.25-15)
	  position       centre (-23, -23) from the portrait ring's centre: radius 32.5
	                 at 7:30, on the visible band. It covers radius 17.5-47.5 of
	                 the portrait, never its middle.
	Small pane: centre at (-1, -57) from the pane's corner, box x -16..14, clear of
	the text at 70; the quest badge's 48 box is centred (21, -26) from the ring, 44
	away against the 39 the two radii need. Big pane: box bottom 72 down, above the
	title at 118.
]]
local FIND_GROUP_SIZE = 30            -- badge box, ring art and click area
local FIND_GROUP_EYE = 14             -- eye texture, sized to the ring's hole
local FIND_GROUP_HIGHLIGHT = 25       -- hover glow, 40 of 48 scaled
local FIND_GROUP_CELL_INSET = 0.24    -- fraction of one 64pt cell cropped per side
local FIND_GROUP_X, FIND_GROUP_Y = -23, -23  -- from the portrait ring's centre

-- The first cell (an eighth across, a quarter down), cropped inward to the eye.
local FIND_GROUP_COORDS = {
	FIND_GROUP_CELL_INSET * 0.125, (1 - FIND_GROUP_CELL_INSET) * 0.125,
	FIND_GROUP_CELL_INSET * 0.25, (1 - FIND_GROUP_CELL_INSET) * 0.25,
}
-- Where a client says outright that the eye is missing, this is drawn instead.
local FIND_GROUP_FALLBACK = "Interface\\Icons\\INV_Misc_GroupLooking"
-- The round hover glow the minimap buttons use, on every client in the line.
local ROUND_HIGHLIGHT = "Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight"

local FIND_GROUP_TOOLTIP = {
	-- The Group Finder module, with matched activities and without.
	moduleSearch = "Search Group Finder for %s.",
	moduleWindow = "Open Group Finder to look for %s.",
	search ="Search the group finder for %s, or just open it if its Browse tab cannot be found.",
	window = "Open the group finder to look for %s.",
	chat = "Put a looking-for-group line for %s in chat. You send it.",
}

local function FindGroupOnEnter(self)
	local entry = self:GetParent().entry
	local instance = entry and entry.instance
	if not instance then return end
	local how, ids = Compat.PlanFindGroup(instance)
	if how == "module" then
		how = (type(ids) == "table" and #ids > 0) and "moduleSearch" or "moduleWindow"
	end
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:SetText(FIND_GROUP_LABEL)
	local line = FIND_GROUP_TOOLTIP[how]
	GameTooltip:AddLine(line and line:format(instance.name)
		or "This client has no way to look for a group.", 1, 0.82, 0, true)
	if InCombatLockdown() then
		GameTooltip:AddLine("Out of combat only.", 1, 0.25, 0.25)
	end
	GameTooltip:Show()
end

-- The entry is read at the click, not when the icon was shown.
local function FindGroupOnClick(self)
	local entry = self:GetParent().entry
	local instance = entry and entry.instance
	if not instance then return end
	Compat.FindGroup(instance)
end

--[[
	The ring on the enchant card's shoulder: the first bare item's icon, and every slot
	in the tooltip, since the card's own line counts the tail once there are many.
]]
local function EnchantBadge(entry)
	local missing = entry.missing or { }
	local first = missing[1]
	if not first then return nil end
	local lines = { }
	for index, row in ipairs(missing) do
		local slotName = row.slotName:gsub("^%l", string.upper)
		lines[index] = ("%s: %s"):format(slotName, row.itemLink)
	end
	return {
		icon = Compat.GetItemIcon(tonumber(first.itemLink:match("item:(%-?%d+)"))),
		title = "Missing an enchant",
		lines = lines,
	}
end

local function GoTo(suggestion)
	local instance = suggestion and suggestion.instance
	if not instance then return end
	PlaySound(SOUNDKIT.IG_SPELLBOOK_OPEN)
	AdventureGuideNavigationService.Reset()
	--[[
		Clicking through leaves the journal showing a dungeon or a raid, so the lit
		tab has to agree with that rather than still claiming this one. Worked out
		from the raid list rather than stored, the way ui/Wishlist.lua does it.
	]]
	local isRaid = false
	for _, raid in ipairs(InstanceService.GetRaids() or { }) do
		if raid.name == instance.name then
			isRaid = true
			break
		end
	end
	AdventureGuideNavigationService.SetInstances(
			isRaid and InstanceService.GetRaids() or InstanceService.GetDungeons())
	components.InstanceSelect.SetTitle(isRaid and RAIDS or DUNGEONS)
	components.EncounterJournalTabs.SelectTab(
			isRaid and EncounterJournal.raidsTab or EncounterJournal.dungeonsTab)
	AdventureGuideNavigationService.SetInstance(instance)
	components.EncounterFrame.ShowInstanceInfo(instance)
	components.NavBar.SetInstance(instance)
end

--[[
	The small ring carries either an item or a list, so the tooltip does both. An
	item is the client's own tooltip; a list is a heading and its lines, which is
	what a card hangs there when it has more to say than three lines of pane hold.
]]
local function RewardOnEnter(self)
	if self.itemLink then
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetHyperlink(self.itemLink)
		GameTooltip:Show()
		return
	end
	if not self.tooltipTitle then return end
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:SetText(self.tooltipTitle)
	for _, line in ipairs(self.tooltipLines or { }) do
		GameTooltip:AddLine(line, 1, 0.82, 0)
	end
	GameTooltip:Show()
end

local function RewardOnLeave()
	GameTooltip_Hide()
end

--[[
	The reward corner: the one wishlist item that pulled this instance up, or else
	its best upgrade.

	Shown only when one of those is there, because otherwise the ring would be
	making a promise the ranking never made.
]]
local function BuildReward(pane)
	pane.reward = CreateFrame("Frame", nil, pane)
	pane.reward:SetSize(48, 48)
	pane.reward:EnableMouse(true)
	pane.reward.icon = pane.reward:CreateTexture(nil, "ARTWORK")
	pane.reward.icon:SetSize(REWARD_ICON, REWARD_ICON)
	-- The badge is masked by the same file, so it needs the same nudge, scaled.
	pane.reward.icon:SetPoint("CENTER", pane.reward, "CENTER", MaskOffset(REWARD_ICON))
	pane.reward.ring = pane.reward:CreateTexture(nil, "OVERLAY")
	ApplyPiece(pane.reward.ring, REWARD)
	pane.reward.ring:SetPoint("CENTER")
	pane.reward:SetScript("OnEnter", RewardOnEnter)
	pane.reward:SetScript("OnLeave", RewardOnLeave)
	pane.reward:Hide()
end

--[[
	The Find group icon: the badge's own ring, scaled down to a corner badge, carrying
	the eye instead of an item. Built once per pane and only shown or hidden after that.
]]
local function BuildFindGroup(pane)
	local button = CreateFrame("Button", nil, pane)
	button:SetSize(FIND_GROUP_SIZE, FIND_GROUP_SIZE)
	button:EnableMouse(true)
	button.icon = button:CreateTexture(nil, "ARTWORK")
	button.icon:SetSize(FIND_GROUP_EYE, FIND_GROUP_EYE)
	button.icon:SetPoint("CENTER")
	local found = button.icon:SetTexture(FIND_GROUP_ICON)
	local coords = FIND_GROUP_COORDS
	-- Only an explicit false: a client that reports nothing keeps the eye.
	if found == false then
		button.icon:SetTexture(FIND_GROUP_FALLBACK)
		coords = nil
	end
	if coords then
		button.icon:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
	else
		button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	end
	button.ring = button:CreateTexture(nil, "OVERLAY")
	ApplyPiece(button.ring, REWARD, FIND_GROUP_SIZE)
	button.ring:SetPoint("CENTER")
	-- The HIGHLIGHT layer draws only under the cursor; no SetHighlightTexture, which
	-- may stretch the glow over the whole box.
	local highlight = button:CreateTexture(nil, "HIGHLIGHT")
	highlight:SetTexture(ROUND_HIGHLIGHT)
	highlight:SetSize(FIND_GROUP_HIGHLIGHT, FIND_GROUP_HIGHLIGHT)
	highlight:SetPoint("CENTER")
	highlight:SetBlendMode("ADD")
	button:SetScript("OnClick", FindGroupOnClick)
	button:SetScript("OnEnter", FindGroupOnEnter)
	button:SetScript("OnLeave", GameTooltip_Hide)
	button:Hide()
	pane.findGroup = button
end

local function BuildPane(parent, large)
	local pane = CreateFrame("Frame", nil, parent)
	local piece = large and LARGE or SMALL
	pane:SetSize(piece.width, piece.height)
	-- Which text budget the description gets (SuggestionService.TEXT_BUDGETS).
	pane.large = large and true or false

	pane.bg = pane:CreateTexture(nil, "BACKGROUND")
	ApplyPiece(pane.bg, piece)
	pane.bg:SetAllPoints(pane)

	pane.ring = pane:CreateTexture(nil, "OVERLAY")
	ApplyPiece(pane.ring, RING, RING_SIZE)
	pane.icon = pane:CreateTexture(nil, "ARTWORK")
	pane.icon:SetSize(ICON_SIZE, ICON_SIZE)
	pane.icon:SetPoint("CENTER", pane.ring, "CENTER", MaskOffset(ICON_SIZE))

	pane.title = pane:CreateFontString(nil, "ARTWORK", TITLE_FONT)
	pane.title:SetTextColor(unpack(TITLE_COLOUR))
	pane.description = pane:CreateFontString(nil, "ARTWORK", BODY_FONT)
	pane.description:SetTextColor(unpack(BODY_COLOUR))
	pane.description:SetSpacing(2)

	pane.button = CreateFrame("Button", nil, pane, "UIPanelButtonTemplate")
	pane.button:SetScript("OnClick", function(self)
		local entry = self:GetParent().entry
		if entry and entry.kind == "enchant" then
			OpenCharacterPane()
			return
		end
		GoTo(entry)
	end)

	BuildReward(pane)
	BuildFindGroup(pane)
	if large then
		--[[
			Anchored by its centre rather than its top edge, so the ring can be
			resized without dragging the portrait up the page with it. The point is
			where a 64pt icon hung 2pt below the top edge put it, which is what
			leaves the ring overhanging the page the way Blizzard's does.
		]]
		pane.ring:SetPoint("CENTER", pane, "TOP", 0, -34)
		--[[
			The text block sits low rather than under the portrait. Composited at
			-78 it left a hand's width of blank parchment between the description
			and the button, with the reward ring stranded in the middle of it.
		]]
		pane.title:SetPoint("TOP", 0, -118)
		pane.title:SetWidth(264)
		pane.title:SetJustifyH("CENTER")
		pane.description:SetPoint("TOP", pane.title, "BOTTOM", 0, -12)
		pane.description:SetWidth(264)
		pane.description:SetJustifyH("CENTER")
		pane.button:SetSize(140, 30)
		pane.button:SetPoint("BOTTOM", 0, 34)
		-- Labelled, or the ring reads as an ornament rather than as the item.
		pane.reward:SetPoint("CENTER", pane, "BOTTOM", 34, 84)
		-- On the reward frame, not on the pane, so it hides with it. A frame does
		-- not clip its children, so anchoring it outside costs nothing.
		pane.reward.label = pane.reward:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
		pane.reward.label:SetTextColor(unpack(BODY_COLOUR))
		pane.reward.label:SetJustifyH("RIGHT")
		pane.reward.label:SetPoint("RIGHT", pane.reward, "LEFT", -8, 0)
		pane.reward.label:SetText("Still wanted")
	else
		--[[
			Retail's own offsets. The portrait hangs off the pane's top-left corner --
			a 64pt icon anchored at (-10, -2) from it, which is this centre -- so the
			ring overhangs the parchment instead of sitting on it, and the text starts
			at 70, just clear of the ring's edge at 69.
		]]
		pane.ring:SetPoint("CENTER", pane, "TOPLEFT", 22, -34)
		pane.title:SetPoint("TOPLEFT", 70, -20)
		pane.title:SetWidth(260)
		pane.title:SetJustifyH("LEFT")
		--[[
			-14, not -6. QuestFont_Huge sits high in its own line, so a gap that
			measures evenly leaves the text looking stuck to the title's feet.
		]]
		pane.description:SetPoint("TOPLEFT", pane.title, "BOTTOMLEFT", 0, -14)
		pane.description:SetWidth(240)
		pane.description:SetJustifyH("LEFT")
		pane.button:SetSize(116, 24)
		pane.button:SetPoint("TOPLEFT", 70, -108)
		-- Tucked into the portrait's lower right, where retail carries it.
		--[[
			Off the ring rather than off the icon, which has grown and moved. The
			icon's old corner was the ring's centre plus (32, -32), and this sat
			(-11, 6) from that, so the same spot is (-26, 21) from the ring's own
			corner -- the badge has not moved.
		]]
		pane.reward:SetPoint("CENTER", pane.ring, "BOTTOMRIGHT", -26, 21)
	end
	-- The Find group badge, on the portrait ring's lower-left edge on both panes.
	-- The arithmetic is with FIND_GROUP_SIZE.
	pane.findGroup:SetPoint("CENTER", pane.ring, "CENTER", FIND_GROUP_X, FIND_GROUP_Y)
	return pane
end

--[[
	A pane holds either a suggested instance or a card, told apart by whether it
	carries one. Everything the art provides is shared; what differs is that a card
	brings its own words and has no trip to offer.
]]
--[[
	The smaller ring on the portrait's shoulder. Retail hangs the reward item there;
	a card hangs a badge, which is the same ring carrying a tooltip instead of a
	trip. Both fields are cleared on every fill, or a pane that held one would keep
	showing its tooltip under the next thing put in it.
]]
local function ShowBadge(pane, badge)
	pane.reward.itemLink = nil
	pane.reward.tooltipTitle = nil
	pane.reward.tooltipLines = nil
	if not badge then
		pane.reward:Hide()
		return
	end
	SetIcon(pane.reward.icon, badge.icon)
	pane.reward.itemLink = badge.itemLink
	pane.reward.tooltipTitle = badge.title
	pane.reward.tooltipLines = badge.lines
	-- Only the big pane labels its ring, and the label says why the item is there.
	if pane.reward.label then
		pane.reward.label:SetText(badge.label or "Still wanted")
	end
	pane.reward:Show()
end

--[[
	What an instance's ring holds: the wishlist item if one pulled it up, since the
	player chose that, otherwise the best upgrade. Nothing for any other entry, so the
	ring never makes a promise the ranking did not. Asked of the count rather than the
	kind, because the lockout card carries a wishlist item under its own kind.
]]
local function InstanceBadge(entry)
	local item = (entry.wanted or 0) > 0 and entry.wantedItem
	if item then
		return {
			icon = Compat.GetItemIcon(item.itemID),
			itemLink = item.itemLink,
			label = "Still wanted",
		}
	end
	if entry.upgradeItem then
		return {
			icon = Compat.GetItemIcon(entry.upgradeItem),
			-- A bare item string is enough for SetHyperlink, and is all a cold
			-- cache can offer.
			itemLink = "item:" .. entry.upgradeItem,
			label = "Upgrade",
		}
	end
	return nil
end

local function FillPaneContents(pane, entry)
	pane.entry = entry
	if not entry then
		pane:Hide()
		return
	end
	pane:Show()
	pane.findGroup:SetShown(SuggestionService.OffersFindGroup(entry))

	-- The enchant reminder: worded by the service like an instance, but about gear.
	if entry.kind == "enchant" then
		SetIcon(pane.icon, ENCHANT_ICON)
		pane.title:SetText(entry.title)
		pane.description:SetText(Describe(entry, pane.large))
		pane.button:SetText(ButtonLabel(entry))
		pane.button:SetShown(CanOpenCharacterPane())
		ShowBadge(pane, EnchantBadge(entry))
		return
	end

	if not entry.instance then
		SetIcon(pane.icon, entry.icon)
		pane.title:SetText(entry.title)
		pane.description:SetText(entry.description)
		pane.button:Hide()
		ShowBadge(pane, entry.badge)
		return
	end

	SetIcon(pane.icon, InstanceIcon(entry.instance))
	pane.title:SetText(entry.name)
	pane.description:SetText(Describe(entry, pane.large))
	pane.button:SetText(ButtonLabel(entry))
	pane.button:Show()
	ShowBadge(pane, InstanceBadge(entry))
end

--[[
	A refill under the cursor (wheel or arrow step) leaves the Find group tooltip
	naming the previous entry's instance. So if the icon owns the tooltip its OnEnter
	runs again for the new entry, or the tooltip is dropped if the icon is now hidden.
]]
local function RefreshTooltip(owner)
	if not owner or not GameTooltip:IsOwned(owner) then return end
	GameTooltip:Hide()
	local onEnter = owner:GetScript("OnEnter")
	if owner:IsVisible() and onEnter then onEnter(owner) end
end

local function FillPane(pane, entry)
	FillPaneContents(pane, entry)
	RefreshTooltip(pane.findGroup)
end

local function Step(by)
	local ranked = SuggestionService.GetRanked()
	-- The last suggestion is the last page: paging past it would blank the big
	-- pane while the arrow stayed lit.
	local limit = math.max(#ranked - 1, 0)
	local wanted = math.min(math.max(offset + by, 0), limit)
	if wanted == offset then return end
	offset = wanted
	PlaySound(SOUNDKIT.IG_ABILITY_PAGE_TURN)
	component.Refresh()
end

-- The spellbook's page arrows, which both carousels use. `which` is "Prev" or "Next".
local function PageArrow(parent, which, onClick)
	local arrow = CreateFrame("Button", nil, parent)
	arrow:SetSize(32, 32)
	local base = "Interface\\Buttons\\UI-SpellbookIcon-" .. which .. "Page-"
	arrow:SetNormalTexture(base .. "Up")
	arrow:SetPushedTexture(base .. "Down")
	arrow:SetDisabledTexture(base .. "Disabled")
	arrow:SetScript("OnClick", onClick)
	return arrow
end

-- The right-hand card's arrows and wheel: one reminder at a time, stopping at the ends.
local function StepReminder(by)
	if #reminders < 2 then return end
	local wanted = SuggestionService.ReminderPosition(reminders, reminderPosition + by, nil, true)
	if wanted == reminderPosition then return end
	-- No key: an arrow asks for a position, not for the card that was showing. From
	-- here on a redraw follows the card the reader chose.
	reminderPosition, reminderKey, reminderStepped = wanted, nil, true
	PlaySound(SOUNDKIT.IG_ABILITY_PAGE_TURN)
	component.Refresh()
end

--[[
	Shown only when there is somewhere to go: a single reminder is a card, not a
	carousel, and arrows on it would promise more. Lit like the big pane's otherwise.
]]
local function ShowReminderArrows()
	local pane = panes.secondary
	local several = #reminders > 1
	pane.prev:SetShown(several)
	pane.next:SetShown(several)
	pane.prev:SetEnabled(reminderPosition > 1)
	pane.next:SetEnabled(reminderPosition < #reminders)
end

--[[
	The three panes, each answering its own question.

	Only the big one is a page of the ranking, and the offset is none of the other
	two's business -- retail's own frame calls it the *primary* offset for that
	reason, and fills its Suggestion2 and Suggestion3 from elsewhere entirely.

	So: what to do now, the reminders (what opens up next, lockouts, stations,
	enchants -- a carousel of its own), and where this character left off.
	Each side pane falls back to the ranking when it has nothing of its own to
	say, because an empty pane is a hole in the artwork rather than a blank space.
]]
function component.Refresh()
	local ranked = SuggestionService.GetRanked()
	if #ranked == 0 then
		FillPane(panes.primary, nil)
		FillPane(panes.secondary, nil)
		FillPane(panes.tertiary, nil)
		suggest.empty:Show()
		suggest.prev:SetEnabled(false)
		suggest.next:SetEnabled(false)
		-- The position and key are kept, so the carousel comes back where it was.
		reminders = { }
		ShowReminderArrows()
		return
	end

	suggest.empty:Hide()
	if offset > #ranked - 1 then offset = 0 end
	FillPane(panes.primary, ranked[offset + 1])
	reminders = SuggestionService.GetReminders(ranked)
	reminderPosition = SuggestionService.ReminderPosition(reminders, reminderPosition, reminderKey,
		reminderStepped)
	local reminder = reminders[reminderPosition]
	-- Kept only when there is a card, so an empty draw does not forget the last one.
	if reminder then reminderKey = SuggestionService.ReminderKey(reminder) end
	FillPane(panes.secondary, reminder)
	ShowReminderArrows()
	FillPane(panes.tertiary, LeftOffCard() or ranked[3])
	suggest.prev:SetEnabled(offset > 0)
	suggest.next:SetEnabled(offset + 1 < #ranked)
end

--[[
	A fresh look at the page: the carousel back on its first card with nothing
	followed, a fresh saved list, and a redraw. The saved list's answer redraws
	through the listener in Init; it is asked for here and not in Refresh, which that
	answer calls.

	Run as the page becomes visible -- the tab clicked, or the journal reopened on
	this page, which shows the frame again without calling Show -- so a page that was
	not redrawn while the journal was closed is drawn fresh before it is seen.
]]
local function Open()
	reminderPosition, reminderKey, reminderStepped = 1, nil, false
	LockoutService.Request()
	component.Refresh()
end

function component.Show()
	-- Already on screen (the tab clicked again) is a fresh look too; otherwise the
	-- frame's OnShow opens it as it becomes visible.
	local wasVisible = suggest:IsVisible()
	components.EncounterJournal.SetCurrentView(suggest)
	if wasVisible then Open() end
	components.NavBar.Reset()
end

function component.Init(components_)
	components = components_
	suggest = CreateFrame("Frame", EncounterJournal:GetName() .. "Suggest", EncounterJournal)
	component.frame = suggest
	EncounterJournal.suggest = suggest
	suggest:SetPoint("TOPLEFT", EncounterJournal.inset, 0, -2)
	suggest:SetPoint("BOTTOMRIGHT", EncounterJournal.inset, -3, 0)

	-- The same dark band the wishlist and the loot tab carry their title on.
	suggest.header = suggest:CreateTexture(nil, "BACKGROUND")
	suggest.header:SetColorTexture(0.102, 0.094, 0.086, 1)
	suggest.header:SetPoint("TOPLEFT", 3, -1)
	suggest.header:SetPoint("TOPRIGHT", -2, -1)
	suggest.header:SetHeight(HEADER_HEIGHT)

	suggest.title = suggest:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge2")
	suggest.title:SetJustifyH("LEFT")
	suggest.title:SetPoint("TOPLEFT", 20, -14)
	suggest.title:SetText("Suggested Content")

	local left = math.floor((EncounterJournal:GetWidth() - GROUP_WIDTH) / 2) - 4
	panes.primary = BuildPane(suggest, true)
	panes.primary:SetPoint("TOPLEFT", left, -(HEADER_HEIGHT + 14))
	panes.secondary = BuildPane(suggest, false)
	panes.secondary:SetPoint("TOPLEFT", panes.primary, "TOPRIGHT", 30, 0)
	panes.tertiary = BuildPane(suggest, false)
	panes.tertiary:SetPoint("TOPLEFT", panes.secondary, "BOTTOMLEFT", 0, -11)

	--[[
		The arrows move the big pane alone, one suggestion at a time, as the two
		buttons on retail's own primary pane do. They sit on that pane rather than
		on the page for the same reason: what they page is the thing they are drawn
		on, and a reader should not have to find that out by pressing one.
	]]
	suggest.prev = PageArrow(panes.primary, "Prev", function() Step(-1) end)
	suggest.prev:SetPoint("BOTTOMLEFT", 14, 10)
	suggest.next = PageArrow(panes.primary, "Next", function() Step(1) end)
	suggest.next:SetPoint("BOTTOMRIGHT", -14, 10)

	suggest:EnableMouseWheel(true)
	suggest:SetScript("OnMouseWheel", function(_, delta) Step(delta > 0 and -1 or 1) end)

	--[[
		The same arrows on the right-hand card, paging its reminders. On the button's
		row at the right, where nothing else is: the button ends 186 across, the
		description is 240 wide from 70 and three lines end about 97 down, and these
		start 262 across and 104 down. The ring and its badge are on the left.

		The wheel too, over this card alone, while it has more than one reminder. A
		frame that takes the wheel keeps it from the page behind, so with one card or
		none -- nothing to page here -- the wheel pages the big pane, as it did before
		this card had a carousel. The bottom card takes no wheel and always pages the
		big one.
	]]
	local side = panes.secondary
	side.next = PageArrow(side, "Next", function() StepReminder(1) end)
	side.next:SetPoint("TOPRIGHT", -16, -104)
	side.prev = PageArrow(side, "Prev", function() StepReminder(-1) end)
	side.prev:SetPoint("RIGHT", side.next, "LEFT", -2, 0)
	side.prev:Hide()
	side.next:Hide()
	side:EnableMouseWheel(true)
	side:SetScript("OnMouseWheel", function(_, delta)
		local by = delta > 0 and -1 or 1
		if #reminders < 2 then
			Step(by)
		else
			StepReminder(by)
		end
	end)

	--[[
		Nothing to suggest happens on a client whose whole instance list is behind
		the player's level -- a level 1 character on BCC, say -- so it reads as a
		sentence rather than as three blank sheets of parchment.
	]]
	suggest.empty = suggest:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	suggest.empty:SetPoint("CENTER", 0, 20)
	suggest.empty:SetSize(460, 40)
	suggest.empty:SetText("Nothing to suggest yet. Come back a few levels from now.")
	suggest.empty:Hide()

	suggest:SetScript("OnShow", Open)

	--[[
		Every listener below asks through one coalescing request: gear changing
		reaches both UpgradeService and EnchantService, and a set swap fires once per
		slot, so a burst is one redraw. Nothing is drawn while the page is not
		visible -- a closed journal included -- and Open redraws it when it is seen.
	]]
	local RequestRefresh = SuggestionService.CoalescedRequest(
		function() return suggest:IsVisible() end, component.Refresh)

	--[[
		The ranking reads the wishlist, so adding or removing an item while this is
		open should move the panes. ui/Loot.lua owns the single OnWishlistChanged
		slot, which is why this registers rather than assigns.
	]]
	WishlistService.RegisterChangeListener(RequestRefresh)

	-- Upgrades change with what is worn and fill in as item data arrives, so the
	-- panes follow them for the same reason.
	UpgradeService.RegisterChangeListener(RequestRefresh)

	-- And lockouts, when the server's answer to LockoutService.Request arrives.
	LockoutService.RegisterChangeListener(RequestRefresh)

	-- And the enchant card, when gear or level changes.
	EnchantService.RegisterChangeListener(RequestRefresh)

	suggest:Hide()
end

UI.Add(component)
