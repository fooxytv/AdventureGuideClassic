--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: FooxyTV
]]
select(2, ...).SetupGlobalFacade()

local component = UI.CreateComponent("QuestList")
local components
local scrollbox
local currentInstance

local GetItemInfoCompat = C_Item and C_Item.GetItemInfo or GetItemInfo

local function RequestLoadItemDataCompat(itemId)
	if C_Item and C_Item.RequestLoadItemDataByID then
		C_Item.RequestLoadItemDataByID(itemId)
	elseif GetItemInfo then
		GetItemInfo(itemId)
	end
end

--[[
A flat colour behind the panel rather than a texture.

The journal parchment shows through anything translucent laid over it, landing at a
warm mid-brown that gold and white text cannot sit on however the type is set. So the
panel paints a solid colour instead: near-black, biased warm so it belongs to the
journal rather than reading as a grey box dropped onto it.
]]
local GROUND = { 0.09, 0.075, 0.06 }

--[[
Not quite opaque, so the parchment grain reads faintly through the panel and it looks
like part of the page rather than a hole cut in it.

How far this can go is limited. The journal ground is a warm mid-brown, and every
percent of it that comes through lifts the panel towards it -- which is what made the
page unreadable when the fill was properly translucent. At 0.9 the texture is just
visible and the panel still sits near black, so gold and white text keep their contrast.
]]
local GROUND_ALPHA = 0.9

-- Steps in the soft edge. Each is a one-pixel line fading outwards, which turns the
-- boundary from a drawn rectangle into the panel simply running out.
local FEATHER = 10

-- A quest already in hand or already done is not something to go and pick up, so both
-- fade. The icon is what separates them, and it stays at full strength so it still
-- reads against a faded row.
local DIMMED_ALPHA = 0.45

local GOLD = { 1, 0.82, 0 }
local SUBTLE = { 0.62, 0.57, 0.5 }
local WHITE = { 1, 1, 1 }
-- Faint enough to read as the row lifting rather than as a selection.
local HIGHLIGHT = { 1, 0.82, 0, 0.07 }

-- Without a border the rule is the only separator, so the vertical gap is what keeps
-- one quest from reading as part of the next.
local PAD_X = 10
local PAD_Y = 8
local ICON = 16
local TITLE_H = 16
local SOURCE_H = 15
local REWARD_H = 17

--[[
Preferred minimum widths for the giver and zone names when the pair is too wide.

Both were sized to their own text with no cap, so a long quest giver followed by a long
zone ran past the panel edge. Shrinking them is the fix, but not to nothing: a giver
clipped to "Mar" or a zone clipped to the bullet alone is worse than an ellipsis, so
each is held at this width for as long as the row can afford it.

Preferences rather than guarantees. Staying inside the row wins over either floor, so on
a row too narrow to honour them both they are given up -- the zone first, then the
giver. At the width this panel actually is there is room for both.
]]
local GIVER_MIN = 60
local ZONE_MIN = 70

-- Wide enough that no name is constrained by it, so a string can be measured at its
-- natural width before the real cap is applied. Rows are recycled, and a string
-- measured while still narrowed by the previous quest would ratchet smaller on reuse.
local MEASURE_W = 600

--[[
The open row. One quest at a time, remembered by its id rather than by its row: rows are
recycled as the list scrolls, so a row cannot be what is open, only a quest can.
]]
local expandedQuestID

local GREEN = { 0.25, 0.85, 0.3 }
local CHEVRON = 14
-- How far the level number moves left to leave the plus sign its own space. It moves on
-- every row, with or without a plus sign, so the numbers stay in one column.
local CHEVRON_ROOM = 18
local PLUS = "Interface\\Buttons\\UI-PlusButton-Up"
local MINUS = "Interface\\Buttons\\UI-MinusButton-Up"

-- The detail lines up under the title, not under the state icon.
local DETAIL_INDENT = PAD_X + ICON + 6
-- Space above the hairline, and between it and the first line beneath.
local DETAIL_LEAD = 5
local DETAIL_GAP = 5
local OBJECTIVE_GAP = 4
local LABEL_W = 48
local PIN = 14
-- The scroll box is 360 wide once the panel is laid out; used only if a height is asked
-- for before that has happened.
local FALLBACK_ROW_W = 360

local function DetailWidth()
	local width = scrollbox and scrollbox:GetWidth() or 0
	if not width or width <= 0 then width = FALLBACK_ROW_W end
	return width - DETAIL_INDENT - PAD_X
end

--[[
How tall a piece of text is once wrapped to a width.

Asked of one string the component owns rather than of a row's own, because the height is
needed before there is a row: the scroll box asks how tall every quest is in order to lay
the list out, and only then hands out frames. Drawn at no opacity rather than hidden, so
there is no question of whether a hidden string still measures.
]]
local measure

local function MeasureText(text, width)
	if not measure then
		if not component.frame then return SOURCE_H end
		measure = component.frame:CreateFontString(nil, "BACKGROUND", "GameFontHighlightSmall")
		measure:SetPoint("TOPLEFT")
		measure:SetJustifyH("LEFT")
		measure:SetWordWrap(true)
		measure:SetAlpha(0)
	end
	measure:SetWidth(width)
	measure:SetText(text or "")
	local height = measure:GetStringHeight()
	if not height or height <= 0 then return SOURCE_H end
	return math.ceil(height)
end

--[[
The open row's detail, measured: its whole height, the lines QuestService says to draw,
and how tall each is. RowHeight and the row itself both ask here, so the space the list
leaves and the space the detail fills cannot disagree.

Every line may wrap. A hand-in with a long name in a long zone, or three quests of which
any one will do, is wider than the row, and cutting it short loses the very thing the
row was opened for.
]]
local function LayoutDetail(quest)
	local width = DetailWidth()
	local textWidth = width - LABEL_W - PIN - 4
	local lines = QuestService.GetDetailLines(quest)
	local heights = { }
	local height = DETAIL_LEAD + 1 + DETAIL_GAP
	for index, line in ipairs(lines) do
		if line.kind == "objective" then
			heights[index] = MeasureText(line.text, width) + OBJECTIVE_GAP
		else
			heights[index] = math.max(SOURCE_H, MeasureText(line.text, textWidth) + 2)
		end
		height = height + heights[index]
	end
	return height, lines, heights, width, textWidth
end

local function IsOpen(quest)
	return quest.id ~= nil and quest.id == expandedQuestID and QuestService.HasDetails(quest)
end

local function RowHeight(quest)
	local rewards = quest.rewards and #quest.rewards or 0
	local height = PAD_Y + TITLE_H
		+ (quest.startedBy and SOURCE_H or 0)
		+ rewards * REWARD_H
		+ PAD_Y
	if IsOpen(quest) then
		height = height + (LayoutDetail(quest))
	end
	return height
end

--[[
Marking a place on the map: what a pin says it will do, and what it does.

QuestService holds the one mark and ui/MapMarker.lua opens the map; a pin only asks.
Where the game has its own waypoint the mark is the game's map pin, and where it has
not it is a marker of ours, drawn by ui/MapMarker.lua. The tooltip says beforehand
which the click will be, because the game's pin replaces whichever the player had set.

A pin whose place is the one marked is drawn lit, and clicking it again takes the mark
away instead. A mark that is the game's pin also goes when the player removes that pin
or places their own, and the pin here goes dark with it.
]]
local WAYPOINT_SET = "Set the game's map pin here."
local WAYPOINT_REPLACES = "This replaces your own map pin."
local WAYPOINT_REMOVE = "Remove the map pin."
local MARK_ONLY = "Mark on the map."
local MARK_HOW_TO_REMOVE = "Right-click the mark to remove it."
local MARK_REMOVE = "Remove the mark."

local function MarkWording(mapID)
	local plan = Compat.PlanWaypoint(mapID)
	if plan == "native" then return WAYPOINT_SET, WAYPOINT_REPLACES end
	if plan == "marker" then return MARK_ONLY, MARK_HOW_TO_REMOVE end
	return nil
end

local function PinIsOn(pin)
	local mark = QuestService.GetMark()
	return mark ~= nil and mark.questID ~= nil and pin.quest ~= nil
		and mark.questID == pin.quest.id and mark.role == pin.role
end

local function ShowPinTooltip(pin)
	local first, second
	if PinIsOn(pin) then
		first = QuestService.GetMark().waypoint == "native" and WAYPOINT_REMOVE or MARK_REMOVE
	else
		first, second = MarkWording(pin.mapID)
	end
	GameTooltip:SetOwner(pin, "ANCHOR_RIGHT")
	GameTooltip:SetText(first or ("Open the map at " .. (pin.zoneName or "this place")), 1, 1, 1)
	if second then GameTooltip:AddLine(second, 1, 0.82, 0) end
	GameTooltip:Show()
end

-- Lit or not, and the tooltip reworded if the cursor is on it: the click that sets a
-- mark leaves the cursor on a pin that now does the opposite.
local function UpdatePin(pin)
	pin.on:SetShown(PinIsOn(pin))
	if GameTooltip:IsOwned(pin) then ShowPinTooltip(pin) end
end

local function ClickPin(pin)
	if PinIsOn(pin) then
		QuestService.ClearMark()
		return
	end
	-- nil where there is nothing to mark, and then the map simply opens at the zone.
	local mark = pin.quest and QuestService.SetMark(pin.quest, pin.role)
	components.MapMarker.OpenMap((mark and mark.mapID) or pin.mapID)
end

local function UpdateRowPins(row)
	if not (row.detail and row.detail:IsShown()) then return end
	for _, line in ipairs(row.detail.lines) do
		UpdatePin(line.pin)
	end
end

-- The mark changed, here or anywhere else. Registered once for the list, not per row.
local function OnMarkChanged()
	if scrollbox and type(scrollbox.ForEachFrame) == "function" then
		scrollbox:ForEachFrame(UpdateRowPins)
	end
end

-- Set further down, once the list can be rebuilt; a row's title calls it when clicked.
local ToggleQuest

--[[
Quests are separated by a hairline rather than boxed.

A bordered panel per quest is what the quest-chain browser on feature/suggested-content
uses, but that is a full page with a 232px rail and rows that carry hover and selection
states. This is a 390px tab with no row interaction and as many as 41 quests in
Blackrock Depths: forty-one nested borders inside an already bordered inset reads as
noise, and the edge art costs width the reward names need.
]]
--[[
	Hovering a row lifts the whole row, the way the quest log does, rather than only
	the piece under the cursor.

	The giver, the zone and each reward are their own buttons inside the row, so moving
	onto one of them fires the row's OnLeave. Hiding on that would flicker the highlight
	off whenever the cursor crossed a name. IsMouseOver is a test against the row's own
	rectangle and stays true over a child, so every leave asks it rather than assuming.
]]
local function HighlightRow(frame)
	local row = frame.highlight and frame or frame:GetParent()
	if row and row.highlight then row.highlight:Show() end
end

local function UnhighlightRow(frame)
	local row = frame.highlight and frame or frame:GetParent()
	if row and row.highlight then row.highlight:SetShown(row:IsMouseOver()) end
end

local function BuildRow(row)
	row.highlight = row:CreateTexture(nil, "BACKGROUND")
	row.highlight:SetPoint("TOPLEFT", 2, -1)
	row.highlight:SetPoint("BOTTOMRIGHT", -2, 1)
	row.highlight:SetColorTexture(unpack(HIGHLIGHT))
	row.highlight:Hide()
	row:EnableMouse(true)
	row:SetScript("OnEnter", HighlightRow)
	row:SetScript("OnLeave", UnhighlightRow)

	row.rule = row:CreateTexture(nil, "ARTWORK")
	row.rule:SetHeight(1)
	row.rule:SetPoint("BOTTOMLEFT", PAD_X, 0)
	row.rule:SetPoint("BOTTOMRIGHT", -PAD_X, 0)
	row.rule:SetColorTexture(1, 0.92, 0.75, 0.16)

	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(ICON, ICON)
	row.icon:SetPoint("TOPLEFT", PAD_X, -PAD_Y)

	row.level = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	row.level:SetJustifyH("RIGHT")
	row.level:SetPoint("TOPRIGHT", -(PAD_X + CHEVRON_ROOM), -PAD_Y)

	row.title = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	row.title:SetJustifyH("LEFT")
	row.title:SetWordWrap(false)
	row.title:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, 1)
	row.title:SetPoint("RIGHT", row.level, "LEFT", -6, 0)
	row.title:SetTextColor(unpack(GOLD))

	--[[
	The title line is what opens the row: a button laid over the icon, the title and the
	level, with a plus or minus sign at its right end. Shown only for a quest that has
	something to open, so a title that does nothing never takes a click.

	It reaches a little below the title, into the top of whatever comes next: the
	giver's line, or the first reward on a quest with no giver. InitRow lifts those
	above it so that strip stays theirs.
	]]
	row.toggle = CreateFrame("Button", nil, row)
	row.toggle:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
	row.toggle:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, 0)
	row.toggle:SetHeight(PAD_Y + TITLE_H + 2)
	row.toggle:RegisterForClicks("LeftButtonUp")
	row.toggle:SetScript("OnClick", function(self)
		if ToggleQuest then ToggleQuest(self.questID) end
	end)
	row.toggle:SetScript("OnEnter", HighlightRow)
	row.toggle:SetScript("OnLeave", UnhighlightRow)
	row.toggle:Hide()

	row.chevron = row.toggle:CreateTexture(nil, "ARTWORK")
	row.chevron:SetSize(CHEVRON, CHEVRON)
	row.chevron:SetPoint("TOPRIGHT", -PAD_X, -PAD_Y)
	row.chevron:SetTexture(PLUS)

	--[[
	The quest giver is its own small button rather than a hyperlink inside a sentence.
	There is exactly one per quest, so hovering it needs no text parsing, and a button
	gives the model preview a real frame to anchor its enter and leave to.
	]]
	row.giver = CreateFrame("Button", nil, row)
	row.giver:SetHeight(SOURCE_H)
	row.giver:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -2)

	row.giverText = row.giver:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.giverText:SetJustifyH("LEFT")
	-- Anchored to both sides so the string is as wide as the button, which is what makes
	-- a non-wrapping string truncate with an ellipsis rather than overrun.
	row.giverText:SetPoint("LEFT")
	row.giverText:SetPoint("RIGHT")
	row.giverText:SetWordWrap(false)
	row.giver:SetFontString(row.giverText)

	row.zone = CreateFrame("Button", nil, row)
	row.zone:SetHeight(SOURCE_H)
	row.zone:SetPoint("LEFT", row.giver, "RIGHT", 0, 0)
	row.zoneText = row.zone:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.zoneText:SetJustifyH("LEFT")
	row.zoneText:SetPoint("LEFT")
	row.zoneText:SetPoint("RIGHT")
	row.zoneText:SetWordWrap(false)
	row.zone:SetFontString(row.zoneText)

	--[[
	Clicking the zone opens the world map there, which is the question the line exists
	to answer: where do I go to pick this up. Only where the zone resolved to a map id,
	so the name never looks clickable when nothing would happen.

	Where the giver's own spot is known and the quest is still to be picked up, the
	click marks it as well, as the Start pin of the open row does, and the tooltip says
	so first. Otherwise SetMark answers nil and the map opens at the zone.
	]]
	row.zone:SetScript("OnClick", function(self)
		local mark = self.quest and QuestService.SetMark(self.quest, "start")
		components.MapMarker.OpenMap((mark and mark.mapID) or self.mapID)
	end)
	row.zone:SetScript("OnEnter", function(self)
		HighlightRow(self)
		if not self.mapID then return end
		row.zoneText:SetTextColor(unpack(GOLD))
		local first, second
		if self.hasPoint and QuestService.CanMark(self.quest, "start") then
			first, second = MarkWording(self.mapID)
		end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(first or ("Open the map at " .. (self.zoneName or "")), 1, 1, 1)
		if second then GameTooltip:AddLine(second, 1, 0.82, 0) end
		GameTooltip:Show()
	end)
	row.zone:SetScript("OnLeave", function(self)
		row.zoneText:SetTextColor(unpack(SUBTLE))
		GameTooltip_Hide()
		UnhighlightRow(self)
	end)

	--[[
	A tooltip first, then the model beneath it. The reward rows already work this way,
	the loot tab before them, and hanging both previews off the tooltip puts them in the
	same place on screen instead of one by the cursor and one by the row.
	]]
	row.giver:SetScript("OnEnter", function(self)
		HighlightRow(self)
		row.giverText:SetTextColor(unpack(GOLD))
		if not self.npc then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(self.npc.name, 1, 0.82, 0)
		if self.npc.zone then
			GameTooltip:AddLine(self.npc.zone, 0.62, 0.57, 0.5)
		end
		GameTooltip:Show()
		if components and components.NpcPreview then
			components.NpcPreview.Show(self.npc)
		end
	end)
	row.giver:SetScript("OnLeave", function(self)
		if components and components.NpcPreview then
			components.NpcPreview.Hide()
		end
		GameTooltip_Hide()
		row.giverText:SetTextColor(unpack(row.giverIsPreviewable and WHITE or SUBTLE))
		UnhighlightRow(self)
	end)

	row.rewards = { }

	--[[
	What an open row adds, in the space RowHeight leaves at the bottom of the row: a
	hairline, the objective, then a line each for the start, the hand-in and whatever
	has to be done first.

	Anchored to the bottom of the row rather than under the last reward. The row is
	exactly as much taller as the detail is high, so the two come to the same place, and
	the detail does not have to know whether a giver line or any rewards sit above it.

	It takes no mouse input itself, so hovering it still lifts the row.
	]]
	row.detail = CreateFrame("Frame", nil, row)
	row.detail:SetPoint("BOTTOMLEFT", DETAIL_INDENT, PAD_Y)
	row.detail:SetPoint("BOTTOMRIGHT", -PAD_X, PAD_Y)
	row.detail:SetHeight(1)
	row.detail:Hide()

	row.detail.hairline = row.detail:CreateTexture(nil, "ARTWORK")
	row.detail.hairline:SetHeight(1)
	row.detail.hairline:SetPoint("TOPLEFT", 0, -DETAIL_LEAD)
	row.detail.hairline:SetPoint("TOPRIGHT", 0, -DETAIL_LEAD)
	row.detail.hairline:SetColorTexture(1, 0.92, 0.75, 0.1)

	row.detail.objective = row.detail:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.detail.objective:SetJustifyH("LEFT")
	row.detail.objective:SetJustifyV("TOP")
	row.detail.objective:SetWordWrap(true)

	row.detail.lines = { }
	row.initialized = true
end

--[[
One line of the open row: what it is ("Start"), the text, and a pin at the right end for
a place that can be shown on the map. Made the first time a row needs that many and kept
with the row afterwards, like the rewards.

The pin marks the place on the world map and opens the map there; see ClickPin.
]]
local function DetailLine(row, index)
	local detail = row.detail
	local line = detail.lines[index]
	if line then return line end

	line = { }
	line.label = detail:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	line.label:SetJustifyH("LEFT")
	line.label:SetWordWrap(false)
	line.label:SetWidth(LABEL_W)
	line.label:SetTextColor(unpack(SUBTLE))

	line.text = detail:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	line.text:SetJustifyH("LEFT")
	line.text:SetJustifyV("TOP")
	line.text:SetWordWrap(true)

	line.pin = CreateFrame("Button", nil, detail)
	line.pin:SetSize(PIN, PIN)
	line.pin:RegisterForClicks("LeftButtonUp")
	line.pin.icon = line.pin:CreateTexture(nil, "ARTWORK")
	line.pin.icon:SetAllPoints()
	line.pin.icon:SetTexture("Interface/Icons/INV_Misc_Map_01")
	line.pin.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	line.pin:SetHighlightTexture("Interface/Buttons/ButtonHilight-Square", "ADD")
	-- Shown while this pin's place is the one marked.
	line.pin.on = line.pin:CreateTexture(nil, "OVERLAY")
	line.pin.on:SetPoint("TOPLEFT", -3, 3)
	line.pin.on:SetPoint("BOTTOMRIGHT", 3, -3)
	line.pin.on:SetTexture("Interface/Buttons/CheckButtonHilight")
	line.pin.on:SetBlendMode("ADD")
	line.pin.on:Hide()
	line.pin:SetScript("OnClick", ClickPin)
	-- The pin's parent is the detail, not the row, so the row is named outright.
	line.pin:SetScript("OnEnter", function(self)
		HighlightRow(row)
		ShowPinTooltip(self)
	end)
	line.pin:SetScript("OnLeave", function()
		GameTooltip_Hide()
		UnhighlightRow(row)
	end)
	line.pin:Hide()

	detail.lines[index] = line
	return line
end

--[[
Draws the open row's detail from what QuestService says it holds.

Rows are recycled, so everything a previous quest left here is either rewritten or
hidden: the objective when this quest has none, and every pooled line past the ones this
quest uses. Only the surplus is hidden, for the reason SetRewards gives -- hiding a pin
under the cursor and showing it again would put it through leave and enter on every
refresh.
]]
local function FillDetail(row, quest)
	local detail = row.detail
	local height, lines, heights, width, textWidth = LayoutDetail(quest)
	detail:SetHeight(height)

	local y = DETAIL_LEAD + 1 + DETAIL_GAP
	local used = 0
	local hasObjective = false
	for index, line in ipairs(lines) do
		if line.kind == "objective" then
			hasObjective = true
			detail.objective:SetWidth(width)
			detail.objective:SetText(line.text)
			detail.objective:ClearAllPoints()
			detail.objective:SetPoint("TOPLEFT", detail, "TOPLEFT", 0, -y)
		else
			used = used + 1
			local drawn = DetailLine(row, used)
			drawn.label:SetText(line.label or "")
			drawn.label:ClearAllPoints()
			drawn.label:SetPoint("TOPLEFT", detail, "TOPLEFT", 0, -y)
			drawn.label:Show()

			drawn.text:SetWidth(textWidth)
			drawn.text:SetText(line.text or "")
			drawn.text:SetTextColor(unpack(line.done and GREEN or WHITE))
			drawn.text:ClearAllPoints()
			drawn.text:SetPoint("TOPLEFT", detail, "TOPLEFT", LABEL_W, -y)
			drawn.text:Show()

			drawn.pin.mapID = line.mapID
			drawn.pin.zoneName = line.zone
			drawn.pin.role = line.role
			drawn.pin.quest = quest
			drawn.pin:ClearAllPoints()
			drawn.pin:SetPoint("TOPRIGHT", detail, "TOPRIGHT", 0, -y)
			-- Only an end of the quest still ahead of the player: where it starts
			-- until it is taken, where it is handed in until it is done. The line
			-- keeps its text either way.
			drawn.pin:SetShown(line.role ~= nil and QuestService.CanMark(quest, line.role))
			UpdatePin(drawn.pin)
		end
		y = y + heights[index]
	end
	detail.objective:SetShown(hasObjective)

	for index = used + 1, #detail.lines do
		local surplus = detail.lines[index]
		surplus.label:Hide()
		surplus.text:Hide()
		surplus.pin:Hide()
	end
	detail:Show()
end

--[[
A reward behaves like a loot row: its tooltip on hover, and holding Ctrl dresses the
preview model in it. The preview frame belongs to the Loot component rather than being
stood up again here, so there is one model and one place that knows how to undress it
first.
]]
local function RewardOnEnter(self)
	HighlightRow(self)
	if not self.link then return end
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:SetHyperlink(self.link)
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine("|cffaaaaaa(Hold Ctrl to preview)|r")
	GameTooltip:Show()
	self.checkCtrl = true
end

local function RewardOnLeave(self)
	UnhighlightRow(self)
	self.checkCtrl = false
	self.wasCtrlDown = false
	if components and components.Loot then components.Loot.HidePreview() end
	GameTooltip_Hide()
end

local function RewardOnUpdate(self)
	if not self.checkCtrl then return end
	local down = IsControlKeyDown()
	if down and not self.wasCtrlDown then
		if components and components.Loot then components.Loot.PreviewItem(self.link) end
		self.wasCtrlDown = true
	elseif not down and self.wasCtrlDown then
		if components and components.Loot then components.Loot.HidePreview() end
		self.wasCtrlDown = false
	end
end

-- Ctrl dresses the preview model, as it does on a loot row; anything else links
-- the item into chat, which is what a reward row has never done and is the one
-- thing you want from it while asking a guild whether the quest is worth doing.
local function RewardOnClick(self)
	if not self.link then return end
	if IsControlKeyDown() and DressUpItemLink then
		DressUpItemLink(self.link)
		return
	end
	UI.LinkItem(self.link)
end

--[[
Only the surplus buttons are hidden.

Hiding every reward and showing them all again looks harmless, but hiding a frame under
the cursor fires its OnLeave and showing it back fires its OnEnter. A refresh under the
pointer therefore put the hovered reward through leave-and-enter, which cleared the
Ctrl-held flag and set it again, and the next frame started the preview over: undress,
wait, try on. Refreshes come from GET_ITEM_INFO_RECEIVED, which is what hovering a
reward causes in the first place, so previewing an item in a cold cache restarted itself
once per item that arrived -- and settled the moment the cache was warm.

Showing a frame that is already shown does nothing at all, so the ones that stay are
left alone and only their contents are rewritten.
]]
--[[
Fit the giver and the zone into the width the row actually has.

They sit side by side on one line and each was sized to its own text, so a long pair --
a full quest giver name followed by a long zone -- ran past the panel edge and out of
the journal. The line has to be budgeted instead.

The zone gives up space first. The giver is the thing being looked for, and a zone is
still recognisable from its opening words, whereas a truncated name may not be. If the
pair still does not fit once the zone is down to ZONE_MIN, the giver is truncated too.

The floors are preferences, and the budget outranks them. A row narrower than
GIVER_MIN + ZONE_MIN cannot honour both, so the last two lines hold the total to the
budget whatever the floors asked for -- the zone reaching zero before the giver is cut
below its own floor. No row is anywhere near that narrow at this panel's width; it is
here so the function has no width at which it overflows rather than one that is merely
never reached.

Only ever shrinks. Sizing a button wider than its text would push the zone rightwards
and reintroduce the overflow the budget exists to prevent.
]]
local function FitSourceLine(row)
	local available = row:GetWidth()
	if not available or available <= 0 then
		available = scrollbox and scrollbox:GetWidth() or 0
	end
	local budget = available - (PAD_X + ICON + 6) - PAD_X
	local giverW = row.giverText:GetStringWidth() + 2
	local zoneW = row.zoneText:GetStringWidth() + 2
	if budget > 0 and giverW + zoneW > budget then
		zoneW = math.min(zoneW, math.max(budget - giverW, math.min(zoneW, ZONE_MIN)))
		giverW = math.min(giverW, math.max(budget - zoneW, math.min(giverW, GIVER_MIN)))
		giverW = math.min(giverW, budget)
		zoneW = math.min(zoneW, math.max(budget - giverW, 0))
	end
	row.giver:SetWidth(giverW)
	row.zone:SetWidth(zoneW)
end

local function SetRewards(row, rewards, anchor)
	local wanted = rewards and #rewards or 0
	for index = wanted + 1, #row.rewards do
		row.rewards[index]:Hide()
	end
	if wanted == 0 then return end

	for index, itemId in ipairs(rewards) do
		local reward = row.rewards[index]
		if not reward then
			reward = CreateFrame("Button", nil, row)
			reward:SetHeight(REWARD_H)
			reward:RegisterForClicks("LeftButtonUp")
			reward:SetScript("OnEnter", RewardOnEnter)
			reward:SetScript("OnLeave", RewardOnLeave)
			reward:SetScript("OnUpdate", RewardOnUpdate)
			reward:SetScript("OnClick", RewardOnClick)
			reward.icon = reward:CreateTexture(nil, "ARTWORK")
			reward.icon:SetSize(13, 13)
			reward.icon:SetPoint("LEFT")
			reward.label = reward:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			reward.label:SetJustifyH("LEFT")
			reward.label:SetPoint("LEFT", reward.icon, "RIGHT", 5, 0)
			row.rewards[index] = reward
		end

		--[[
		Reward names come from the item cache, which is cold the first time an instance
		is opened. A missing one is requested and the row shows its icon alone until the
		cache answers; the component refreshes on GET_ITEM_INFO_RECEIVED.
		]]
		local name, link, quality, _, _, _, _, _, _, icon = GetItemInfoCompat(itemId)
		if not name then
			RequestLoadItemDataCompat(itemId)
		end
		reward.itemId = itemId
		reward.link = link
		reward.icon:SetTexture(icon or "Interface/Icons/INV_Misc_QuestionMark")
		reward.label:SetText(name or "")
		local color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
		if color then
			reward.label:SetTextColor(color.r, color.g, color.b)
		else
			reward.label:SetTextColor(unpack(SUBTLE))
		end

		reward:ClearAllPoints()
		reward:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", index == 1 and 2 or 0, index == 1 and -3 or 0)
		reward:SetPoint("RIGHT", row, "RIGHT", -PAD_X, 0)
		reward:Show()
		anchor = reward
	end
end

local function InitRow(row, quest)
	if not row.initialized then
		BuildRow(row)
	end

	local state = QuestService.GetState(quest.id)
	--[[
		Once a quest is taken or finished, the detail under the title dims and the title
		itself does not, which is what the objective tracker does.

		Dimming the whole row instead buried the title of every quest already in hand,
		so the list stopped reading as a list of quests at a glance. The gold stays put
		and the giver, the zone and the rewards carry the state.
	]]
	local dim = (state == "active" or state == "completed") and DIMMED_ALPHA or 1

	row.icon:SetTexture(QuestService.GetStateIcon(quest.id))
	row.title:SetText(quest.name or "")
	row.title:SetAlpha(1)
	row.level:SetText(quest.level and tostring(quest.level) or "")
	row.level:SetAlpha(1)

	--[[
	The giver this player is sent to, which is not always the first the data names: a
	quest given on both sides lists one faction's giver first, and QuestService picks.

	A giver inside the dungeon is said to be just that. The source's name for where it
	stands is a sub-area of the instance, which reads as a place to travel to, and
	there is no outdoor map to open for it.
	]]
	local start = QuestService.GetStart(quest)
	local hasGiver = start ~= nil and start.name ~= nil
	local zoneName = hasGiver and QuestService.GetPlaceZone(start) or nil
	row.giver:SetShown(hasGiver)
	row.zone:SetShown(zoneName ~= nil)
	if hasGiver then
		-- Widened before measuring so each string reports its natural width and not the
		-- cap left behind by whichever quest last used this recycled row.
		row.giver:SetWidth(MEASURE_W)
		row.zone:SetWidth(MEASURE_W)
		row.giverText:SetText(start.name)
		-- White for a giver there is a model for, which brightens to gold on hover;
		-- subdued for one there is not, so the difference still reads before hovering.
		row.giverIsPreviewable = start.display and true or false
		row.giverText:SetTextColor(unpack(start.display and WHITE or SUBTLE))
		row.giver:SetAlpha(dim)
		row.zoneText:SetText(zoneName and (" \226\128\162 " .. zoneName) or "")
		row.zoneText:SetTextColor(unpack(SUBTLE))
		row.zone:SetAlpha(dim)
		FitSourceLine(row)
		-- Not every start zone resolves on every client; GetStart drops the map id of
		-- one that does not. See Compat.IsMapUsable.
		row.zone.mapID = not start.inside and start.mapID or nil
		row.zone.zoneName = start.zone
		row.zone.quest = quest
		row.zone.hasPoint = (start.x and start.y) and true or false
		row.zone:EnableMouse(row.zone.mapID ~= nil)
		--[[
		Only a giver we have a model for is worth hovering. Without one the name still
		shows, in the plain colour, so the row never offers a link that does nothing.
		]]
		row.giver.npc = start.display
			and { name = start.name, display = start.display, zone = zoneName }
			or nil
		row.giver:EnableMouse(row.giver.npc ~= nil)
	end

	local anchor = hasGiver and row.giver or row.title
	SetRewards(row, quest.rewards, anchor)
	for _, reward in ipairs(row.rewards) do
		reward:SetAlpha(dim)
	end

	--[[
	The title button overlaps the top few pixels of the line beneath it, so everything
	with a click of its own is kept one level above it. Set here rather than once when
	the row is built: rewards are made as quests need them, and a recycled row is not
	promised the levels it was given the first time.
	]]
	local lifted = row.toggle:GetFrameLevel() + 1
	row.giver:SetFrameLevel(lifted)
	row.zone:SetFrameLevel(lifted)
	for _, reward in ipairs(row.rewards) do
		reward:SetFrameLevel(lifted)
	end

	--[[
	Asked of the quest every time, never left over from the last one: this row was
	some other quest's a moment ago. The plus sign shows only where opening would show
	something, and the detail only on the one quest that is open.
	]]
	local open = IsOpen(quest)
	row.toggle.questID = quest.id
	row.toggle:SetShown(quest.id ~= nil and QuestService.HasDetails(quest))
	row.chevron:SetTexture(open and MINUS or PLUS)
	if open then
		FillDetail(row, quest)
	else
		row.detail:Hide()
	end
end

function component.Init(components_)
	components = components_
	QuestService.RegisterMarkListener(OnMarkChanged)

	local quests = CreateFrame("Frame", nil, EncounterJournal.encounter)
	component.frame = quests
	EncounterJournal.encounter.quests = quests
	--[[
		Held off the journal's own border at the bottom and the right, where the panel
		used to run over it. The Loot container sits in the same parent without doing
		that and keeps five pixels from the right edge, so the panel now does too.

		The size shrinks by as much as the anchor moves, which leaves the top and left
		edges exactly where they were: only the two edges that overlapped move.
	]]
	quests:SetSize(386, 421)
	quests:SetPoint("BOTTOMRIGHT", -5, 6)

	--[[
	Sit above the journal's own furniture.

	Every view on this side of the page is a sibling under EncounterJournal.encounter,
	and a frame's textures only draw over a sibling's if its level is higher. Taking the
	default left that to creation order, so whether the dark ground was visible depended
	on which component happened to be built last -- which is why it came and went.
	]]
	local parentLevel = EncounterJournal.encounter:GetFrameLevel() or 0
	quests:SetFrameLevel(parentLevel + 10)

	--[[
	The panel fills its side of the journal below the header, rather than floating
	inside it.

	InsetFrameTemplate was drawing a second border within the journal's own inset, so
	the dark ground read as a box dropped onto the page with parchment showing round it.
	The ground now runs to the edges, seated with a one-pixel dark line rather than a
	frame of its own.

	It stops short at the top. The journal draws the instance name in that strip, and
	running the ground the full height of the column covered it.

	The strip it leaves clear stays clear. It belongs to the journal's own instance
	title -- covering it is what made the panel wrong in the first place -- so a heading
	of ours competes with that for the same few pixels, and gets clipped by the frame's
	top edge into the bargain. The tab's own icon says which view this is, and the nav
	bar says which instance.
	]]
	local HEADER = 34
	local ground = quests:CreateTexture(nil, "BACKGROUND", nil, 1)
	ground:SetColorTexture(GROUND[1], GROUND[2], GROUND[3], GROUND_ALPHA)
	ground:SetPoint("TOPLEFT", 2, -HEADER)
	ground:SetPoint("BOTTOMRIGHT", -2, 2)

	for step = 1, FEATHER do
		local alpha = GROUND_ALPHA * (1 - step / (FEATHER + 1))
		local offset = step - 1

		local top = quests:CreateTexture(nil, "BACKGROUND", nil, 1)
		top:SetColorTexture(GROUND[1], GROUND[2], GROUND[3], alpha)
		top:SetHeight(1)
		top:SetPoint("BOTTOMLEFT", ground, "TOPLEFT", 0, offset)
		top:SetPoint("BOTTOMRIGHT", ground, "TOPRIGHT", 0, offset)

		local bottom = quests:CreateTexture(nil, "BACKGROUND", nil, 1)
		bottom:SetColorTexture(GROUND[1], GROUND[2], GROUND[3], alpha)
		bottom:SetHeight(1)
		bottom:SetPoint("TOPLEFT", ground, "BOTTOMLEFT", 0, -offset)
		bottom:SetPoint("TOPRIGHT", ground, "BOTTOMRIGHT", 0, -offset)

		local left = quests:CreateTexture(nil, "BACKGROUND", nil, 1)
		left:SetColorTexture(GROUND[1], GROUND[2], GROUND[3], alpha)
		left:SetWidth(1)
		left:SetPoint("TOPRIGHT", ground, "TOPLEFT", -offset, 0)
		left:SetPoint("BOTTOMRIGHT", ground, "BOTTOMLEFT", -offset, 0)

		local right = quests:CreateTexture(nil, "BACKGROUND", nil, 1)
		right:SetColorTexture(GROUND[1], GROUND[2], GROUND[3], alpha)
		right:SetWidth(1)
		right:SetPoint("TOPLEFT", ground, "TOPRIGHT", offset, 0)
		right:SetPoint("BOTTOMLEFT", ground, "BOTTOMRIGHT", offset, 0)
	end

	quests.empty = quests:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	quests.empty:SetPoint("TOPLEFT", 16, -(HEADER + 14))
	quests.empty:SetPoint("TOPRIGHT", -16, -(HEADER + 14))
	quests.empty:SetJustifyH("LEFT")
	quests.empty:SetText("No dungeon quests are known for this instance.")
	quests.empty:SetTextColor(unpack(SUBTLE))
	quests.empty:Hide()

	scrollbox = CreateFrame("Frame", nil, quests, "WowScrollBoxList")
	scrollbox:SetPoint("TOPLEFT", 6, -(HEADER + 6))
	scrollbox:SetPoint("BOTTOMRIGHT", -20, 8)
	--[[
	Clip to the box. Without this a row scrolled half out of view keeps drawing past the
	top of the panel and onto the parchment above it, which is the fragment of the
	previous quest that was sitting in the header strip.
	]]
	if type(scrollbox.SetClipsChildren) == "function" then
		scrollbox:SetClipsChildren(true)
	end

	local scrollbar = CreateFrame("EventFrame", nil, quests, "MinimalScrollBar")
	scrollbar:SetPoint("TOPLEFT", scrollbox, "TOPRIGHT", 6, 0)
	scrollbar:SetPoint("BOTTOMLEFT", scrollbox, "BOTTOMRIGHT", 6, 0)

	local view = CreateScrollBoxListLinearView()
	view:SetElementInitializer("Frame", InitRow)
	view:SetElementExtentCalculator(function(_, quest) return RowHeight(quest) end)
	view:SetPadding(2, 2, 0, 0, 4)
	ScrollUtil.InitScrollBoxWithScrollBar(scrollbox, scrollbar, view)

	--[[
	Fade the list out at the top and bottom, instead of cutting it off.

	A row scrolling past either end used to stop against a hard line, which read as the
	list being clipped rather than continuing. Fading it into the ground lets it recede
	into the page, which is what the panel is meant to be.

	It has to live on its own frame above the scroll box. A texture on the panel draws
	underneath the box's rows however high its layer, because a child frame is drawn over
	its parent's regions regardless.

	It covers the scroll box exactly. Anchored to the panel instead, most of the top
	fade landed in the gap above the first row, where there is nothing to fade, while
	the bottom hung below the box and drew onto the journal's own frame.

	Matching the box also keeps it clear of the scrollbar to its right, and it takes no
	mouse input, so scrolling and row hovering still reach the rows underneath it.
	]]
	local FADE = 16
	local fade = CreateFrame("Frame", nil, quests)
	fade:SetPoint("TOPLEFT", scrollbox, "TOPLEFT", 0, 0)
	fade:SetPoint("BOTTOMRIGHT", scrollbox, "BOTTOMRIGHT", 0, 0)
	fade:SetFrameLevel(scrollbox:GetFrameLevel() + 5)
	for step = 1, FADE do
		local alpha = GROUND_ALPHA * (1 - (step - 1) / FADE)
		local offset = step - 1

		local top = fade:CreateTexture(nil, "OVERLAY")
		top:SetColorTexture(GROUND[1], GROUND[2], GROUND[3], alpha)
		top:SetHeight(1)
		top:SetPoint("TOPLEFT", fade, "TOPLEFT", 0, -offset)
		top:SetPoint("TOPRIGHT", fade, "TOPRIGHT", 0, -offset)

		local bottom = fade:CreateTexture(nil, "OVERLAY")
		bottom:SetColorTexture(GROUND[1], GROUND[2], GROUND[3], alpha)
		bottom:SetHeight(1)
		bottom:SetPoint("BOTTOMLEFT", fade, "BOTTOMLEFT", 0, offset)
		bottom:SetPoint("BOTTOMRIGHT", fade, "BOTTOMRIGHT", 0, offset)
	end

	quests:Hide()
end

--[[
Hands the scroll box the current instance's quests, and returns how many there are.

A fresh data provider is how the list is told a row's height changed: the view asks
RowHeight again for every quest and lays them out afresh. Opening or closing a row keeps
the scroll position while it does, where the client's scroll box can; showing an
instance starts from the top, as it always has.
]]
local function SetList(retainScroll)
	local quests = QuestService.GetQuests(currentInstance and currentInstance.name)
	local dataProvider = CreateDataProvider()
	for _, quest in ipairs(quests) do
		dataProvider:Insert(quest)
	end
	scrollbox:SetDataProvider(dataProvider, retainScroll and Compat.RetainScrollPosition() or nil)
	return #quests
end

-- One row open at a time: opening another closes the first, and clicking the open one
-- closes it.
ToggleQuest = function(questID)
	if not questID or not scrollbox then return end
	expandedQuestID = (expandedQuestID ~= questID) and questID or nil
	SetList(true)
end

function component.Show(instance)
	-- A row left open belongs to the instance it was opened in.
	if instance ~= currentInstance then expandedQuestID = nil end
	currentInstance = instance
	EncounterJournal.encounter.info.encounterTitle:SetText("")

	local count = SetList(false)

	component.frame.empty:SetShown(count == 0)
	components.EncounterFrame.SetCurrentView(component.frame)
end

-- For other views that draw quests the same way.
component.BuildRow = BuildRow
component.InitRow = InitRow
component.RowHeight = RowHeight

--[[
Quest state changes while the guide is open -- picking one up, handing it in -- and item
names arrive late, so the list is rebuilt on both rather than only on show.

Coalesced, because QUEST_LOG_UPDATE fires many times a second and
GET_ITEM_INFO_RECEIVED arrives once per item as a cold cache fills. Rebuilding on each
one tore the data provider down under the cursor: the quest giver button beneath the
pointer went away and came back, so its preview was hidden and re-shown, and the model
restarted its idle animation every time. That is the stutter.

A tenth of a second is under a frame's notice for a list that only has to keep up with
picking up a quest, and it collapses a burst of twenty events into one rebuild.
]]
local REFRESH_DELAY = 0.1
local refreshPending = false

--[[
Re-draws the rows that are on screen, without touching the data provider.

Replacing the provider rebuilds the list from the top, and these events fire while the
player is reading: QUEST_LOG_UPDATE many times a second, and GET_ITEM_INFO_RECEIVED once
per reward as a cold cache fills -- which hovering a row causes more of, because that is
what requests the item. So the list kept jumping back under the pointer, and scrolling
fought it every time the mouse moved.

Nothing here changes which quests are in the list, only how they are drawn, so the rows
already laid out are the right ones to restyle.
]]
local function RefreshVisibleRows()
	if not scrollbox or type(scrollbox.ForEachFrame) ~= "function" then
		return false
	end
	scrollbox:ForEachFrame(InitRow)
	return true
end

local function RequestRefresh()
	if refreshPending then return end
	if not (component.frame and component.frame:IsShown() and currentInstance) then return end

	refreshPending = true
	C_Timer.After(REFRESH_DELAY, function()
		refreshPending = false
		if not (component.frame and component.frame:IsShown() and currentInstance) then return end
		if not RefreshVisibleRows() then
			component.Show(currentInstance)
		end
	end)
end

local eventFrame = CreateFrame("Frame")
Compat.RegisterEvents(eventFrame,
	"QUEST_LOG_UPDATE",
	"QUEST_TURNED_IN",
	"GET_ITEM_INFO_RECEIVED")
eventFrame:SetScript("OnEvent", RequestRefresh)

UI.Add(component)

--[[
	Draw every row as though the quest were in that state, so the three cases can be
	seen without finding, accepting and handing in a real quest for each.

	  /run AGC_PreviewQuests("active")     as though in progress
	  /run AGC_PreviewQuests("completed")  as though handed in
	  /run AGC_PreviewQuests("available")  as though untouched
	  /run AGC_PreviewQuests()             back to what the game says

	It goes through QuestService rather than through this file, so the state icons in
	the search results agree with the list instead of the two disagreeing on screen.
]]
_G.AGC_PreviewQuests = function(state)
	if not QuestService.SetPreviewState(state) then
		print("|cffff9900[AGC]|r AGC_PreviewQuests(\"available\"|\"active\"|\"completed\") or no argument to clear")
		return
	end
	if state then
		print("|cff00ff00[AGC]|r Quest rows drawn as: " .. state)
	else
		print("|cff00ff00[AGC]|r Quest rows back to their real state")
	end
	if component.frame and component.frame:IsShown() and currentInstance then
		component.Show(currentInstance)
	end
end

--[[
	Everything an open row would say about a quest, and where each thing it must follow
	stands, without finding the quest in the list. The id is the game's quest id.

	  /run AGC_QuestHelp(214)
]]
_G.AGC_QuestHelp = function(questID)
	local quest, instanceName = QuestService.GetByID(questID)
	if not quest then
		print("|cffff9900[AGC]|r AGC_QuestHelp(questID): no dungeon quest is known with id " .. tostring(questID))
		return
	end
	print(("|cff00ff00[AGC]|r %s (%d), %s"):format(tostring(quest.name), questID, tostring(instanceName)))

	local lines = QuestService.GetDetailLines(quest)
	if #lines == 0 then print("  nothing to open: no objective, place or prerequisite is recorded") end
	for _, line in ipairs(lines) do
		print(("  %s%s%s%s"):format(
			line.label and (line.label .. ": ") or "",
			tostring(line.text),
			line.role and "  [pin]" or "",
			line.done and "  (done)" or ""))
	end

	for _, entry in ipairs(QuestService.GetPrerequisites(quest)) do
		print(("  first, %s: %s (%d) - %s"):format(
			entry.all and "required" or "any one of",
			tostring(entry.name), entry.id, entry.done and "done" or "not done"))
	end
end

--[[
	Marks a point on a map the way a pin does, without needing a quest that starts
	there: the same mark, as the game's waypoint where a pin would set one and as our
	marker where not. x and y are 0..1 across and down the map. No arguments takes the
	mark away.

	  /run AGC_Waypoint(1453, 0.5, 0.5)   the middle of Stormwind
	  /run AGC_Waypoint()                 clear it
]]
_G.AGC_Waypoint = function(mapID, x, y)
	if mapID == nil then
		print("|cff00ff00[AGC]|r " .. (QuestService.ClearMark() and "Mark removed" or "There was no mark to remove"))
		return
	end
	local mark = QuestService.SetMarkAt(mapID, x, y, "AGC_Waypoint")
	if not mark then
		local why = "x and y must be numbers from 0 to 1"
		if type(x) == "number" and type(y) == "number" then
			why = "this client does not know map " .. tostring(mapID)
		end
		print("|cffff9900[AGC]|r AGC_Waypoint(mapID, x, y): not marked, " .. why)
		return
	end
	local opened = components and components.MapMarker.OpenMap(mark.mapID)
	print(("|cff00ff00[AGC]|r Marked map %d at %.3f, %.3f: %s%s"):format(
		mark.mapID, mark.x, mark.y,
		mark.waypoint == "native" and "the game's waypoint" or "our marker (right-click it to remove)",
		opened and "" or "; the map could not be opened"))
end
