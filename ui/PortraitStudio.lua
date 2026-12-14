--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: FooxyTV

Developer rig for photographing a creature against a flat colour, so
tools/make_bossportrait.py can cut it out. Off by default and reachable only
through /agc portraits -- a tuning aid, not a user feature.

The repetitive half of making a portrait was never the model; it was staging the
shot. This covers the screen in a single colour the keyer can find, puts the model
on it as large as it will go, hides its own controls for the frame the shutter
fires on, and writes lossless screenshots, TGA and PNG, so the edge survives to be
keyed. What comes out needs no retouching, only tools/make_bossportrait.py.

It walks every boss in every instance and names each shot in chat as it takes it,
so a folder of timestamped screenshots can still be matched back to bosses
afterwards. The Needs art button narrows that to the encounters still carrying the
placeholder id, which is the worklist tools/make_bossportrait.py shares; the list
starts wide because retaking a portrait and looking up what a boss looks like are
both jobs about bosses that already have one.

Shoot all does a whole instance unattended: each boss wide, on magenta then
green, every plate logged to SavedVariables.PortraitShots for
make_bossportrait.py auto to name. AGC_PortraitShotsClear() empties that log.

A display id is suggested where the addon knows one and typed in otherwise.
Forever's creatures are not in the model data shipped here, and on an Era client
the client itself has never heard of them; what it does have is the vanilla model
most of them are built from, which is what the box is for. A model the running
client does not ship cannot be photographed on it at all -- Harbinger of Sin is a
recoloured Marrowgar, so he needs a client that has Icecrown Citadel.
]]
select(2, ...).SetupGlobalFacade()

local component = UI.CreateComponent("PortraitStudio")

local components
local studio

-- The id every boss with no art of its own carries, and the one the tool reads.
local PLACEHOLDER_PORTRAIT = 521744

--[[
	Backdrop colours, and why there is a choice.

	The keyer separates model from backdrop by how far the backdrop's own channels
	are apart, so the colour has to be one the creature cannot contain. Magenta
	suits almost everything; green is here for the demons and felguards that are
	magenta's one blind spot.
]]
local CHROMA = {
	{ label = "Magenta", r = 1, g = 0, b = 1 },
	{ label = "Green", r = 0, g = 1, b = 0 },
}

local MODEL_SIZE = 512
local MIN_ZOOM, MAX_ZOOM = 0.1, 6

--[[
	The camera distance Shoot all shoots every creature at.

	A run is unattended, so nobody is there to frame each creature's head and
	ribcage; make_bossportrait.py auto cuts its own bust candidates from the shot
	instead, and for that it wants the whole creature with air around it.

	It is an absolute zoom, in the same units as the Zoom buttons, not a multiple
	of the pose on screen: a run ignores saved and current poses alike, so every
	creature is framed the same way and a bust pose tuned by hand cannot crop one.
	1.6 is a starting value, to be tuned in game -- a creature that still loses
	its wings or tail at this wants it larger.
]]
local WIDE_ZOOM = 1.6

--[[
	The shape of a finished portrait, for the guide box.

	tools/make_bossportrait.py crops to the model's own outline and rescales it, so
	what it is shot at does not matter in the least -- only the proportions do. Two
	boxes say that better than a number:

	- OUTER is 128x61, the canvas. A model wider than this cannot be scaled to full
	  height without overflowing, so the tool scales it by width instead and it
	  lands short of the top.
	- INNER is 96x61, what retail's own 59 portraits actually fill. Match it and the
	  result sits with them.

	What goes *in* the box matters more than the box. A portrait is scaled to a
	fixed height whatever it was shot at, so a full-body pose spends that height on
	legs: measured against the shipped art, which fills a third to a half of its box
	with solid pixels, full-body shots of the same creature managed a tenth. Frame
	the head and ribcage. It also keeps the feet, and the glow they stand in, out of
	the picture -- that glow is additive, so it takes the backdrop's colour and keys
	as creature.

	The tool then stands the model on the bottom edge and centres it at x 59 of 128,
	which is why the centre tick is left of middle.
]]
local GUIDE_W, GUIDE_H = 128, 61
local GUIDE_INNER_W = 96
local GUIDE_CENTRE_X = 59
local GUIDE_SCALE = 3.6

--[[
	How tall a creature should stand in the canvas, from how tall it really is.

	The tool scales whatever it is handed to a fixed height, so size information is
	thrown away: a kobold and an ogre come out level, and which of two undead looks
	bigger is decided by how much air happened to surround them in the shot. Feeding
	the measured model height back in restores it, and does so without anyone having
	to label a creature's race -- two models the game says are the same size get the
	same number by construction, which is what asking for it by race was reaching
	for.

	Doublings rather than units, because the measured heights span 1.3 to 58.7: on a
	linear scale every boss in the journal would sit in the bottom tenth of it.

	**The two anchors are a judgement, not a measurement**, and worth knowing as
	one. There is nothing in the shipped art to fit them to -- every portrait there
	was already forced to 61 -- so they are set to put a human-sized creature a
	little short of full height and leave room above it for the genuinely big. They
	are three numbers in one place; move them if the set comes out wrong.
]]
local HEIGHT_ANCHOR_UNITS = 2.0     -- a human, an undead, a gnoll
local HEIGHT_ANCHOR_POINTS = 54     -- what that creature fills, of 61
local HEIGHT_PER_DOUBLING = 3.5
local HEIGHT_MIN, HEIGHT_MAX = 46, 61

local function SuggestedHeight(modelHeight)
	if not modelHeight or modelHeight <= 0 then return nil end
	local doublings = math.log(modelHeight / HEIGHT_ANCHOR_UNITS) / math.log(2)
	local points = HEIGHT_ANCHOR_POINTS + HEIGHT_PER_DOUBLING * doublings
	return math.max(HEIGHT_MIN, math.min(HEIGHT_MAX, math.floor(points + 0.5)))
end

--[[
	A display id to start from, where one is known.

	The model data shipped with the addon covers the clients' own creatures, so a
	vanilla boss arrives with its model already chosen and only Forever's need
	typing in.
]]
local function SuggestedDisplay(boss)
	if not (boss and boss.encounterID) then return nil end
	local ok, ids = pcall(CreatureModelService.GetDisplayIds, boss.encounterID)
	if ok and type(ids) == "table" and ids[1] then return ids[1] end
	return nil
end

--[[
	Every boss in every instance, in list order.

	It used to return only the encounters still carrying the placeholder, which is
	the right worklist for finishing the set but the wrong one for everything else:
	a portrait that came out badly cannot be retaken, and a model cannot be looked
	up for a boss that already has art. The placeholder set is still one button
	away -- see the Needs art toggle -- and `needsArt` marks them in the list.
]]
local function AllBosses()
	local found = { }
	for _, instance in ipairs(InstanceService.GetAllInstances() or { }) do
		for _, encounter in ipairs(instance) do
			local boss = {
				instance = instance.name,
				name = encounter.name,
				encounterID = encounter.encounterID,
				needsArt = encounter.portrait == PLACEHOLDER_PORTRAIT,
			}
			-- Whether data/CreatureModels.lua has a display for this encounter.
			-- Marked in the encounter list, because a boss the addon cannot put a
			-- model to is a gap in the data rather than a gap in the art.
			boss.hasModel = SuggestedDisplay(boss) ~= nil
			found[#found + 1] = boss
		end
	end
	return found
end

local function WorkList(onlyNeedingArt)
	local all = AllBosses()
	if not onlyNeedingArt then return all end
	local found = { }
	for _, boss in ipairs(all) do
		if boss.needsArt then found[#found + 1] = boss end
	end
	return found
end

local function CurrentBoss()
	return studio and studio.bosses[studio.index]
end

-- Defined below, because loading a model and framing one call each other.
local Frame

--[[
	The pose each creature was last photographed in.

	Dialling a creature in takes a minute, and a /reload threw it away: the panel
	opened on zoom 1 and the next shot of the same boss started from whatever the
	previous boss had wanted. Keeping it is worth more here than in most places,
	because a portrait that comes out badly is retaken, and a retake wants the
	pose it nearly worked at.

	Keyed by display id, not encounter. The pose belongs to the model -- half of
	Karazhan Crypts shares Marrowgar's -- so framing one of them frames the rest.

	SavedVariables is bound on ADDON_LOADED, long before the studio is ever asked
	for, but it is still read on use rather than at file scope: that is the
	pattern every service here follows and the one that cannot be got wrong.
]]
local function PoseStore()
	if not SavedVariables then return nil end
	SavedVariables.PortraitStudioPoses = SavedVariables.PortraitStudioPoses or { }
	return SavedVariables.PortraitStudioPoses
end

-- Returns whether it stored anything, so the readout can say "saved" only when
-- that is true: with no display loaded there is no key to file the pose under.
--
-- `turned` says a Turn button was pressed on this display. The facing is saved
-- either way, but without the flag it is only the turn carried over from the
-- last boss, and Shoot all must not take it for this one's.
local function SavePose()
	local store = PoseStore()
	if not (store and studio and studio.loadedDisplay) then return false end
	store[studio.loadedDisplay] = {
		zoom = studio.zoom,
		facing = studio.facing,
		height = studio.height,
		side = studio.side,
		turned = studio.turned or nil,
	}
	return true
end

-- Nothing saved leaves the current pose alone, which is what carries a tuned
-- framing on to the next boss -- the behaviour that was there before this. A
-- pose saved before `turned` existed reads as not turned.
local function LoadPose(displayId)
	local store = PoseStore()
	local saved = store and store[displayId]
	studio.turned = saved and saved.turned == true or false
	if not saved then return false end
	studio.zoom = saved.zoom or studio.zoom
	studio.facing = saved.facing or studio.facing
	studio.height = saved.height or studio.height
	studio.side = saved.side or studio.side
	return true
end

local function ApplyModel()
	if not (studio and studio.model) then return end
	local displayId = tonumber(studio.displayBox:GetText())
	if not displayId then
		studio.loadedDisplay = nil
		studio.model:Hide()
		return
	end
	studio.model:Show()
	if displayId ~= studio.loadedDisplay then
		studio.loadedDisplay = displayId
		studio.poseIsSaved = LoadPose(displayId)
		-- Cleared before the load is asked for and set again by OnModelLoaded,
		-- so Shoot all can tell when the creature is really there.
		studio.modelLoaded = false
		studio.model:ClearModel()
		studio.model:SetDisplayInfo(displayId)
	end
	Frame()
end

--[[
	Point the camera at the creature.

	This is the whole reason a typed display id used to show nothing. The studio
	asked for the automatic camera and then multiplied it -- SetPortraitZoom plus
	SetCamDistanceScale -- which ModelFrame had already proved, with AGC_ModelPoke,
	puts the camera *inside* the model: a correctly loaded creature, an empty
	screen, and no amount of zooming or lifting brings it back, because nothing is
	misplaced except the camera. Skul was the model it was proved on, and he is the
	same model Karazhan Crypts' first boss uses.

	So the framing goes through ModelFrame.AimCameraAt, which aims a custom camera
	and is what the journal's own viewer uses. The buttons move that camera: zoom is
	its distance, lift its height, turn the model's facing. The pose is deliberately
	not reset between bosses -- tune it once and the rest arrive wearing it.

	Height comes from the measured model heights, so one zoom value frames a gnome
	and a kodo alike. Forever's creatures have no measured height and fall back to
	the neutral one, so they still need an eye on them.

	During Shoot all the pose is set aside for a fixed one: WIDE_ZOOM, no lift, no
	pan, and the turn saved for that display if Turn was pressed on it, else 0.
	That is done here rather than by the run, because the model reframes itself
	through this when it finishes loading: a framing set anywhere else would be
	undone a frame later.
]]
Frame = function()
	local model = studio and studio.model
	local displayId = studio and studio.loadedDisplay
	if not (model and displayId) then return end
	local preset = {
		scale = studio.zoom,
		y = studio.side,
		z = studio.height,
		facing = studio.facing,
	}
	if studio.run then
		-- A boss whose models rest facing the wrong way is turned once by hand; the
		-- Turn buttons save that per display, and the run keeps it. Every other boss
		-- keeps its own resting turn (facing 0): carrying the studio's current turn
		-- onto them turned Varrox Bleakhoof away. A saved pose is not enough to go
		-- on, since Zoom or Lift on a boss saves the turn carried over from the last
		-- one; only `turned` says Turn was pressed on this display. Zoom, lift and
		-- pan stay fixed so the offline crop always sees the whole creature.
		local facing = studio.turned and studio.facing or 0
		preset = { scale = WIDE_ZOOM, y = 0, z = 0, facing = facing }
	end
	local height = CreatureModelService.GetHeight(displayId)
	studio.modelHeight = height
	local aimed = false
	if components and components.ModelFrame and components.ModelFrame.AimCameraAt then
		aimed = components.ModelFrame.AimCameraAt(model, height, preset)
	end
	if not aimed then
		-- No custom camera on this client. The automatic one is all there is, and
		-- its framing is the best that can be done here.
		if model.SetPortraitZoom then model:SetPortraitZoom(0) end
		if model.SetCamDistanceScale then model:SetCamDistanceScale(preset.scale) end
		if model.SetPosition then
			model:SetPosition(0, preset.y, preset.z)
		end
	end
	if model.SetFacing then model:SetFacing(preset.facing) end
end

local function Status()
	local boss = CurrentBoss()
	if not boss then
		return studio.onlyNeedingArt and "nothing left on the placeholder"
			or "no bosses"
	end
	return ("%d/%d   %s  --  %s%s"):format(studio.index, #studio.bosses,
		boss.name, boss.instance, boss.needsArt and "   |cffffd100needs art|r" or "")
end

--[[
	Put the crown line where this creature should reach.

	A creature with no measured height gets no line rather than a guessed one --
	31 displays are in that position, and a line in the wrong place is worse than
	none, because it looks just as authoritative as a right one.
]]
local function UpdateCrown()
	local guide = studio and studio.guide
	if not (guide and guide.crown) then return end
	local points = SuggestedHeight(studio.modelHeight)
	studio.suggestedHeight = points
	if not points then
		guide.crown:Hide()
		guide.crownLabel:Hide()
		return
	end
	guide.crown:SetPoint("LEFT", guide, "BOTTOMLEFT", 0,
		points / GUIDE_H * guide:GetHeight())
	guide.crown:SetPoint("RIGHT", guide, "BOTTOMRIGHT", 0,
		points / GUIDE_H * guide:GetHeight())
	guide.crownLabel:SetText(("crown -- build with --height %d"):format(points))
	guide.crown:Show()
	guide.crownLabel:Show()
end

local function Refresh()
	if not studio then return end
	UpdateCrown()
	studio.status:SetText(Status())
	if studio.instanceDropdown then
		local boss = CurrentBoss()
		UIDropDownMenu_SetText(studio.instanceDropdown,
			boss and boss.instance or "--")
		UIDropDownMenu_SetText(studio.encounterDropdown, boss and boss.name or "--")
	end
	studio.readout:SetText(("pose: zoom %.2f   turn %.2f   lift %.2f   pan %.2f   model height %s%s"):format(
		studio.zoom, studio.facing, studio.height, -studio.side,
		studio.modelHeight and ("%.2f"):format(studio.modelHeight) or "unmeasured",
		studio.poseIsSaved and "   |cff66ff66saved|r" or ""))
end

--[[
	Show whatever studio.index now points at.

	Shared by the arrows and the two dropdowns, so a boss reached either way
	arrives with its suggested display id already in the box.
]]
local function SelectCurrent()
	local boss = CurrentBoss()
	studio.displayBox:SetText(tostring(SuggestedDisplay(boss) or ""))
	ApplyModel()
	Refresh()
end

--[[
	Every control that picks a boss or moves the pose does nothing during Shoot
	all. The panel comes back between plates, and a press then would change the
	creature or the framing between its magenta and green plates.
]]
local function Step(delta)
	if studio.run or #studio.bosses == 0 then return end
	studio.index = studio.index + delta
	if studio.index < 1 then studio.index = #studio.bosses end
	if studio.index > #studio.bosses then studio.index = 1 end
	SelectCurrent()
end

-- The instances represented in the current worklist, in list order.
local function InstanceNames()
	local seen, order = { }, { }
	for _, boss in ipairs(studio.bosses) do
		if not seen[boss.instance] then
			seen[boss.instance] = true
			order[#order + 1] = boss.instance
		end
	end
	return order
end

local function JumpToInstance(name)
	if studio.run then return end
	for i, boss in ipairs(studio.bosses) do
		if boss.instance == name then
			studio.index = i
			SelectCurrent()
			return
		end
	end
end

local function InitInstanceDropdown()
	local current = CurrentBoss()
	local info = UIDropDownMenu_CreateInfo()
	for _, name in ipairs(InstanceNames()) do
		info.text = name
		info.value = name
		info.checked = current ~= nil and current.instance == name
		info.func = function(button)
			JumpToInstance(button.value)
			CloseDropDownMenus()
		end
		UIDropDownMenu_AddButton(info)
	end
end

--[[
	The bosses of whichever instance is selected.

	A boss with no display id in data/CreatureModels.lua is marked rather than
	hidden: walking an instance and seeing which entries say "no model" is the
	quickest way to find holes in the data, which is half of what this panel is
	for now.
]]
local function InitEncounterDropdown()
	local current = CurrentBoss()
	if not current then return end
	local info = UIDropDownMenu_CreateInfo()
	for i, boss in ipairs(studio.bosses) do
		if boss.instance == current.instance then
			info.text = boss.name
				.. (boss.hasModel and "" or "   |cffff7f7fno model|r")
				.. (boss.needsArt and "   |cffffd100needs art|r" or "")
			info.value = i
			info.checked = (i == studio.index)
			info.func = function(button)
				if not studio.run then
					studio.index = button.value
					SelectCurrent()
				end
				CloseDropDownMenus()
			end
			UIDropDownMenu_AddButton(info)
		end
	end
end

--[[
	Take the shot.

	Everything that is not the creature is hidden first -- the panel and the guide
	both, since the keyer crops to the outline of whatever is not backdrop and a
	panel in shot becomes part of the model's bounding box. That is exactly what
	happened to the first Harbinger of Sin shot: a correct model, keyed against a
	panel 1500 pixels below it, came out as a speck in the corner.

	There are two waits here and both are needed, which is why the first attempt
	at this still photographed the panel.

	The first is before the shutter: Screenshot captures the frame already drawn,
	so firing immediately -- or on a timer at zero -- catches the frame that still
	had the panel in it.

	The second is after. Screenshot does not capture when it is called; it queues
	the capture for the end of the frame. Showing the controls again on the next
	line therefore puts them back *before* the picture is taken, which is exactly
	what it looked like: a panel hidden for no observable time at all.

	Era and Forever both have C_Timer; without it the shot is taken anyway and the
	panel is simply in it, which is better than silently doing nothing.
]]
local SHUTTER_DELAY = 0.1
local RESTORE_DELAY = 0.5
local SHOT_TIMEOUT = 5

--[[
	Each shot is taken twice: TGA for the keyer, then PNG to look at. The format is
	switched only once the first file is written, in case the client reads the
	setting when it saves rather than when it captures.

	The callback is told whether the file was written. Shoot ignores it; Shoot all
	logs it, because a plate that was never saved has no file for the tool to find
	and must not be paired with whichever one comes next. A timeout counts as not
	written.

	timeout, if given, replaces SHOT_TIMEOUT. Shoot all passes a longer one: see
	RUN_SHOT_TIMEOUT.
]]
local shotWaiter = CreateFrame("Frame")
shotWaiter:SetScript("OnEvent", function(self, event)
	if self.callback then self.callback(event == "SCREENSHOT_SUCCEEDED") end
end)
Compat.RegisterEvents(shotWaiter, "SCREENSHOT_SUCCEEDED", "SCREENSHOT_FAILED")

local function AfterShot(callback, timeout)
	local done = false
	local function finish(ok)
		if done then return end
		done = true
		if shotWaiter.callback == finish then shotWaiter.callback = nil end
		callback(ok == true)
	end
	shotWaiter.callback = finish
	C_Timer.After(timeout or SHOT_TIMEOUT, finish)
end

-- True only if the client kept the value, so an unsupported format is skipped.
local function SetScreenshotFormat(format)
	pcall(SetCVar, "screenshotFormat", format)
	return GetCVar("screenshotFormat") == format
end

local pngWarned = false

--[[
	Where the guide box sits, in the pixels the screenshot will have.

	Until this existed the white box was advice and nothing more. The tool crops
	to the outline of everything that is not backdrop, so a shot framed perfectly
	inside the box still handed it the legs and the ground glow below them, and
	the portrait's 61pt height was spent on those instead of on the head. The
	difference is not small: the same plate measures 18% solid cropped to the
	whole creature and 36% cropped to the box, which is the band retail's own art
	sits in.

	So the rectangle is printed beside the boss's name, in the same line the shot
	is already announced on, and make_bossportrait.py takes it as --crop. A folder
	of timestamped screenshots then carries its crops in the chat log with it.

	GetRect is UI units measured from the bottom left; a screenshot is pixels from
	the top left, so the scale goes on and the y axis flips.
]]
local function GuideCrop()
	if not (studio and studio.guide and GetPhysicalScreenSize) then return nil end
	local left, bottom, width, height = studio.guide:GetRect()
	if not (left and width and width > 0 and height and height > 0) then return nil end
	local scale = studio.guide:GetEffectiveScale()
	local _, screenHeight = GetPhysicalScreenSize()
	local function px(value) return math.floor(value + 0.5) end
	return ("%d,%d,%d,%d"):format(
		px(left * scale),
		px(screenHeight - (bottom + height) * scale),
		px(width * scale),
		px(height * scale))
end

--[[
	The shutter: hide everything that is not the creature, wait, fire, wait, put
	it all back. Shared by Shoot and Shoot all, so the waits explained above are
	written once.

	beforeFire, if given, runs on the line before Screenshot -- Shoot all reads the
	clock there, so its stamp and the file's name agree. Returning false from it
	calls the shot off: the controls come back, nothing fires and afterWritten is
	not called. That is for a run stopped inside the shutter delay, when the
	studio may already be closed and the format put back. afterWritten runs once
	the file is saved, failed or timed out, with whether it was written and the
	Restore that brings the controls back; it decides when to call that. On a
	client with no timer or no CVars the controls come back on their own and
	afterWritten is never called, which is why Shoot all refuses to start there.
	timeout goes to AfterShot.
]]
local function Expose(beforeFire, afterWritten, timeout)
	local guideWasShown = studio.guide and studio.guide:IsShown()
	studio.controls:Hide()
	if studio.guide then studio.guide:Hide() end

	local function Restore()
		if not studio then return end
		studio.controls:Show()
		if guideWasShown and studio.guide then studio.guide:Show() end
	end

	local function Fire()
		if beforeFire and beforeFire() == false then
			Restore()
			return
		end
		if _G.Screenshot then _G.Screenshot() end
		if not (C_Timer and C_Timer.After) then
			Restore()
			return
		end
		if not (_G.Screenshot and GetCVar and SetCVar) then
			C_Timer.After(RESTORE_DELAY, Restore)
			return
		end
		AfterShot(function(ok) afterWritten(ok, Restore) end, timeout)
	end

	if C_Timer and C_Timer.After then
		C_Timer.After(SHUTTER_DELAY, Fire)
	else
		Fire()
	end
end

local function Shoot()
	local boss = CurrentBoss()
	if boss then
		-- The flags the shot wants, printed where the shot is named, so a folder of
		-- timestamped screenshots carries its own build line in the chat log.
		local flags = GuideCrop()
		flags = flags and ("--crop " .. flags) or ""
		if studio.suggestedHeight and studio.suggestedHeight ~= GUIDE_H then
			flags = flags .. (" --height %d"):format(studio.suggestedHeight)
		end
		print(("|cff66ff66[AGC]|r shooting %s (%s)%s"):format(
			boss.name, boss.instance,
			flags ~= "" and ("  |cffffd100" .. flags .. "|r") or ""))
	end

	Expose(nil, function(_, Restore)
		-- The studio closing in between has already put the user's format back.
		if not (studio and studio.oldFormat) then
			Restore()
			return
		end
		if not SetScreenshotFormat("png") then
			SetScreenshotFormat("tga")
			if not pngWarned then
				pngWarned = true
				print("|cff66ff66[AGC]|r this client cannot save PNG screenshots; TGA only.")
			end
			Restore()
			return
		end
		_G.Screenshot()
		AfterShot(function()
			if studio and studio.oldFormat then SetScreenshotFormat("tga") end
			Restore()
		end)
	end)
end

--[[
	Lossless screenshots while the studio is open.

	The client writes JPEG by default, and JPEG rings around a hard colour edge --
	exactly the edge the keyer has to find. The setting is put back on the way out
	so this does not quietly change how the rest of the game screenshots.
]]
local function PushScreenshotFormat()
	if not (GetCVar and SetCVar) then return end
	studio.oldFormat = GetCVar("screenshotFormat")
	studio.oldQuality = GetCVar("screenshotQuality")
	pcall(SetCVar, "screenshotFormat", "tga")
	pcall(SetCVar, "screenshotQuality", "10")
end

local function PopScreenshotFormat()
	if not (SetCVar and studio and studio.oldFormat) then return end
	pcall(SetCVar, "screenshotFormat", studio.oldFormat)
	if studio.oldQuality then
		pcall(SetCVar, "screenshotQuality", studio.oldQuality)
	end
	studio.oldFormat, studio.oldQuality = nil, nil
end

-- Switch the backdrop to one of CHROMA, and the button with it.
local function SetChroma(index)
	studio.chroma = index
	local c = CHROMA[index]
	studio.backdrop:SetColorTexture(c.r, c.g, c.b, 1)
	studio.chromaButton:SetText(c.label)
end

--[[
	Shoot all: every boss of the selected instance, unattended.

	Each boss is shot twice, magenta then green, with its animation paused so the
	two plates line up; make_bossportrait.py auto keys whichever the creature does
	not contain. Nothing is framed by hand -- see WIDE_ZOOM -- and nothing is named
	in chat for a human to copy. Instead every plate is logged to
	SavedVariables.PortraitShots, and the tool pairs each record with its file by
	matching the record's stamp to the time in WoW's screenshot name.

	That name is only to the second, and a second shot inside the same second
	overwrites the first, losing a plate. So before each shot the run waits for the
	clock to leave the second the previous shot *finished* in -- not the one it
	started in, because a large TGA can be written in the next second -- and reads
	the stamp on the line before Screenshot. Each stamp is then unique, in shot
	order, and no later than its file's name.

	TGA only: the second, PNG copy Shoot takes would be a third file per boss
	sharing a stamp.
]]
-- Two seconds: a model plays a turn or spawn animation just after it loads, and
-- the freeze below has to catch it once that has finished, not part-way through.
-- One caught Overseer Wrex mid-turn; three and five held every model the
-- maintainer checked but made a run feel slow. Five did not help Tidemistress
-- Ca'zass either: her turning is her idle, not a settle.
local SETTLE_DELAY = 2.0
local STAMP_POLL = 0.1
--[[
	How long a boss's model may take to load before the run shoots it anyway.

	SETTLE_DELAY counts from when the model has loaded, not from when it was asked
	for: on a first visit nothing is cached, and textures arriving between the
	magenta and green plates make two plates that do not match. The wait is capped
	because OnModelLoaded does not always come -- two bosses in a row on the same
	display id never reload -- and five seconds is well past a cold load from disk.
]]
local MODEL_LOAD_TIMEOUT = 5
local MODEL_POLL = 0.1
--[[
	How long a plate may take to be written before the run gives up on it.

	Longer than Shoot's five seconds, because a run cannot shrug a slow write off.
	A plate that times out and is then written late leaves a file the log calls
	failed, and its late SCREENSHOT_SUCCEEDED would answer the *next* plate's wait,
	putting every record after it one file out. So the first failure stops the run
	(see Plate), and a timeout set too short would stop runs that were only slow.
	A full-screen 4K TGA is around 33MB; fifteen seconds is well past what writing
	that takes on any disk this is likely to run on, and costs nothing when the
	file is quick.
]]
local RUN_SHOT_TIMEOUT = 15
local STAMP_FORMAT = "%m%d%y_%H%M%S"
local CHROMA_MAGENTA, CHROMA_GREEN = 1, 2

-- Read on use, as PoseStore is; nil before SavedVariables is bound.
local function ShotLog()
	if not SavedVariables then return nil end
	SavedVariables.PortraitShots = SavedVariables.PortraitShots or { }
	return SavedVariables.PortraitShots
end

_G.AGC_PortraitShotsClear = function()
	if not SavedVariables then return end
	SavedVariables.PortraitShots = { }
	print("|cff66ff66[AGC]|r portrait shot log cleared.")
end

local pauseWarned = false

--[[
	Stop the creature moving between its two plates, or start it again.

	A paused model is the whole of what makes the magenta and green plates
	interchangeable. A client without SetPaused gets the stand animation, which
	still breathes, so it is said once rather than left to be found in the keyer.
]]
local function Freeze(paused)
	local model = studio.model
	-- Not FreezeAnimation: tried on Forever, it left every boss moving slightly
	-- between plates and a flying one flapping, where SetPaused alone held four of
	-- five still. The naga that moved under SetPaused was mid-turn after loading,
	-- which SETTLE_DELAY now waits out.
	if type(model.SetPaused) == "function" then
		model:SetPaused(paused)
		return
	end
	if not paused then return end
	if type(model.SetAnimation) == "function" then model:SetAnimation(0) end
	if not pauseWarned then
		pauseWarned = true
		print("|cff66ff66[AGC]|r this client cannot pause a model; "
			.. "the magenta and green plates may not line up.")
	end
end

local function WhenSecondTurns(previous, callback)
	if date(STAMP_FORMAT) ~= previous then
		callback()
		return
	end
	C_Timer.After(STAMP_POLL, function() WhenSecondTurns(previous, callback) end)
end

-- callback once the model has loaded, the run is stopped, or MODEL_LOAD_TIMEOUT
-- has passed, whichever is first.
local function WhenModelLoaded(run, callback, waited)
	waited = waited or 0
	if studio.modelLoaded or run.cancelled or waited >= MODEL_LOAD_TIMEOUT then
		callback()
		return
	end
	C_Timer.After(MODEL_POLL, function()
		WhenModelLoaded(run, callback, waited + MODEL_POLL)
	end)
end

--[[
	The end of a run, finished or stopped: the model moving again, the user's
	backdrop back, and the normal framing restored for whichever boss is showing.
]]
local function FinishRun(run)
	if studio.run ~= run then return end
	studio.run = nil
	Freeze(false)
	SetChroma(run.chroma)
	studio.shootAllButton:SetText("Shoot all")
	ApplyModel()
	Refresh()
	print(("|cff66ff66[AGC]|r %s: %d plates shot, %d bosses skipped, %d plates "
		.. "failed -- then /reload and copy Screenshots and SavedVariables to the "
		.. "NAS."):format(
		run.cancelled and "Shoot all stopped" or "Shoot all done",
		run.shot, run.skipped, run.failed))
end

--[[
	One plate of one boss on one backdrop, logged, then nextStep.

	Two ways out besides nextStep, both ending the run:

	- Stopped inside the shutter delay. The studio may already be closed and the
	  format put back, so a shot fired now would be a JPEG of the game world
	  logged as a TGA plate. It is called off instead, and nothing is logged.
	- A plate not written. It is logged as failed and the run stops there: if the
	  file turns up late, its event would otherwise answer the next plate's wait
	  and put every record after it one file out.
]]
local function Plate(run, boss, chroma, nextStep)
	if run.cancelled then
		FinishRun(run)
		return
	end
	SetChroma(chroma)
	local backdrop = chroma == CHROMA_GREEN and "green" or "magenta"
	WhenSecondTurns(run.lastSecond, function()
		if run.cancelled then
			FinishRun(run)
			return
		end
		local stamp, display
		Expose(function()
			if run.cancelled or not studio:IsShown() then
				run.cancelled = true
				FinishRun(run)
				return false
			end
			stamp = date(STAMP_FORMAT)
			display = studio.loadedDisplay
			run.inFlight = true
		end, function(ok, Restore)
			run.inFlight = false
			Restore()
			run.lastSecond = date(STAMP_FORMAT)
			local log = ShotLog()
			if log then
				log[#log + 1] = {
					seq = #log + 1,
					stamp = stamp,
					encounterID = boss.encounterID,
					boss = boss.name,
					instance = boss.instance,
					display = display,
					backdrop = backdrop,
					ok = ok,
				}
			end
			if not ok then
				run.failed = run.failed + 1
				run.cancelled = true
				print(("|cffff5555[AGC]|r the %s plate of %s was not written; "
					.. "stopping the run there."):format(backdrop, boss.name))
				FinishRun(run)
				return
			end
			run.shot = run.shot + 1
			nextStep()
		end, RUN_SHOT_TIMEOUT)
	end)
end

local function NextBoss(run)
	if run.cancelled or run.at >= #run.queue then
		FinishRun(run)
		return
	end
	run.at = run.at + 1
	local entry = run.queue[run.at]
	local boss = entry.boss
	print(("|cff66ff66[AGC]|r %d/%d %s"):format(run.at, #run.queue, boss.name))
	-- Moving again first, so the new creature loads into its stand rather than
	-- into whatever frame the last one was stopped on.
	Freeze(false)
	studio.index = entry.index
	studio.displayBox:SetText(tostring(SuggestedDisplay(boss)))
	ApplyModel()
	Refresh()
	-- Loaded first, then settled, then frozen: the pause has to catch the
	-- creature as it is drawn, not the empty frame it is loading into.
	WhenModelLoaded(run, function()
		if run.cancelled then
			FinishRun(run)
			return
		end
		C_Timer.After(SETTLE_DELAY, function()
			if run.cancelled then
				FinishRun(run)
				return
			end
			Freeze(true)
			Plate(run, boss, CHROMA_MAGENTA, function()
				Plate(run, boss, CHROMA_GREEN, function() NextBoss(run) end)
			end)
		end)
	end)
end

--[[
	The Shoot all button: start a run, or stop the one going.

	Stopping is never immediate: the run ends at the next point it checks. A shot
	still inside its shutter delay is called off and not logged; one already fired
	is waited for and logged -- so the log never holds a plate whose file is
	missing because the run walked away from it.
]]
local function ShootAll()
	if studio.run then
		studio.run.cancelled = true
		print("|cff66ff66[AGC]|r stopping after the current shot.")
		return
	end
	if not (_G.Screenshot and C_Timer and C_Timer.After and GetCVar and SetCVar
		and studio.model) then
		print("|cffff5555[AGC]|r this client cannot take screenshots unattended.")
		return
	end
	if not ShotLog() then
		print("|cffff5555[AGC]|r SavedVariables are not loaded yet, so nothing "
			.. "would record which boss each shot is.")
		return
	end
	local current = CurrentBoss()
	if not current then return end

	local run = {
		queue = { },
		at = 0,
		chroma = studio.chroma,
		shot = 0,
		skipped = 0,
		failed = 0,
		-- The second now, so the first plate cannot share one with a shot just taken.
		lastSecond = date(STAMP_FORMAT),
	}
	local skipped = { }
	for i, boss in ipairs(studio.bosses) do
		if boss.instance == current.instance then
			if SuggestedDisplay(boss) then
				run.queue[#run.queue + 1] = { index = i, boss = boss }
			else
				skipped[#skipped + 1] = boss.name
			end
		end
	end
	run.skipped = #skipped
	if #skipped > 0 then
		print(("|cff66ff66[AGC]|r skipping, no model: %s"):format(
			table.concat(skipped, ", ")))
	end
	if #run.queue == 0 then
		print(("|cff66ff66[AGC]|r nothing in %s has a model to shoot."):format(
			current.instance))
		return
	end

	studio.run = run
	studio.shootAllButton:SetText("Stop")
	print(("|cff66ff66[AGC]|r shooting %d bosses of %s, magenta then green. "
		.. "Stop or Escape ends it after the current shot."):format(
		#run.queue, current.instance))
	NextBoss(run)
end

--[[
	Closing the studio stops a run as well as putting the screenshot format back:
	the shots after it would photograph the game world, not a backdrop.

	The run is finished there and then unless a shot is in flight, which has to be
	waited for and logged. Left to the next timer that checks, a studio reopened
	in the meantime would still hold the run and its controls stay locked.
	Whatever timer is still pending then finds the run cancelled, and FinishRun
	ignores a run that is no longer the studio's.
]]
local function OnStudioHidden()
	local run = studio.run
	if run then
		run.cancelled = true
		if not run.inFlight then FinishRun(run) end
	end
	PopScreenshotFormat()
end

--[[
	An outlined rectangle, drawn as four one-pixel textures.

	Deliberately not a backdrop: a backdrop's edge file is art with a thickness of
	its own, and this has to read as a measuring line over a flat colour.
]]
local function AddOutline(parent, width, height, r, g, b, a)
	local box = CreateFrame("Frame", nil, parent)
	box:SetSize(width, height)
	local function Edge(point1, point2, w, h)
		local line = box:CreateTexture(nil, "OVERLAY")
		line:SetColorTexture(r, g, b, a)
		line:SetPoint(point1)
		line:SetPoint(point2)
		if w then line:SetWidth(w) end
		if h then line:SetHeight(h) end
		return line
	end
	Edge("TOPLEFT", "TOPRIGHT", nil, 1)
	Edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 1)
	Edge("TOPLEFT", "BOTTOMLEFT", 1, nil)
	Edge("TOPRIGHT", "BOTTOMRIGHT", 1, nil)
	return box
end

--[[
	The guide: the finished portrait's shape, laid over the model.

	It takes no mouse input and sits above the model, so it can be left on while
	posing. Shoot hides it with the controls -- a measuring line in the picture
	would be keyed as part of the creature.
]]
local function CreateGuide(parent)
	local guide = CreateFrame("Frame", nil, parent)
	guide:SetSize(GUIDE_W * GUIDE_SCALE, GUIDE_H * GUIDE_SCALE)
	guide:SetPoint("CENTER", 0, 40)
	guide:EnableMouse(false)

	local outer = AddOutline(guide, GUIDE_W * GUIDE_SCALE, GUIDE_H * GUIDE_SCALE,
		0, 0, 0, 0.55)
	outer:SetPoint("CENTER")

	local inner = AddOutline(guide, GUIDE_INNER_W * GUIDE_SCALE,
		GUIDE_H * GUIDE_SCALE, 1, 1, 1, 0.85)
	inner:SetPoint("CENTER")

	-- Where the tool centres the model: x 59 of 128, so left of middle.
	local tick = guide:CreateTexture(nil, "OVERLAY")
	tick:SetColorTexture(1, 1, 1, 0.5)
	tick:SetSize(1, 12)
	tick:SetPoint("BOTTOM", guide, "BOTTOMLEFT",
		GUIDE_CENTRE_X * GUIDE_SCALE, 0)

	--[[
		The crown line: how tall this creature should stand in the canvas.

		Without it every portrait came out the same height, because the tool scales
		whatever it is given to a fixed 61 points. Two undead of the same build ended
		up different sizes next to each other for no reason but how much air happened
		to be around them in the shot.

		The line moves with the creature's measured model height, so two creatures
		the game says are the same size get the same line without anyone deciding
		they are both "undead". Shoot with the crown on it, build with the --height
		the studio prints, and they match.
	]]
	guide.crown = guide:CreateTexture(nil, "OVERLAY")
	guide.crown:SetColorTexture(1, 0.82, 0, 0.9)
	guide.crown:SetHeight(1)
	guide.crown:SetPoint("LEFT", guide, "BOTTOMLEFT", 0, 0)
	guide.crown:SetPoint("RIGHT", guide, "BOTTOMRIGHT", 0, 0)
	guide.crown:Hide()

	guide.crownLabel = guide:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	guide.crownLabel:SetPoint("BOTTOMLEFT", guide.crown, "TOPLEFT", 2, 2)
	guide.crownLabel:Hide()

	local label = guide:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	label:SetPoint("BOTTOM", guide, "TOP", 0, 6)
	label:SetText("head and ribcage filling the white box -- not the whole model, "
		.. "and keep the feet and their glow out of shot")

	guide:Hide()
	return guide
end

local function AddButton(parent, text, width, point, x, y, onClick)
	local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	button:SetSize(width, 20)
	button:SetPoint(point, x, y)
	button:SetText(text)
	button:SetScript("OnClick", onClick)
	return button
end

--[[
	Sideways is the camera's offset, not the model's.

	AimCameraAt moves the camera and its target together, so a positive y walks
	the camera to the right and the creature appears to go left. The sign here is
	taken from ModelFrame's own drag-to-pan, which subtracts the cursor's travel
	from y so the model follows the hand -- so Right subtracts.

	It earns its place because the guide box is wider than the creature and the
	tool centres on x 59 of 128, left of middle: a creature sitting right of the
	box's centre is cropped with air on its left and loses height to keep it.
]]
local function Nudge(field, delta)
	if studio.run then return end -- see Step
	local step = IsShiftKeyDown() and 5 or 1
	if field == "zoom" then
		studio.zoom = math.max(MIN_ZOOM, math.min(MAX_ZOOM,
			studio.zoom + 0.1 * delta * step))
	elseif field == "facing" then
		studio.facing = studio.facing + 0.1 * delta * step
		studio.turned = true
	elseif field == "side" then
		studio.side = studio.side + 0.1 * delta * step
	else
		studio.height = studio.height + 0.1 * delta * step
	end
	studio.poseIsSaved = SavePose()
	ApplyModel()
	Refresh()
end

local function CreateStudio()
	if studio then return studio end
	studio = CreateFrame("Frame", "AGCPortraitStudio", UIParent)
	studio:SetAllPoints(UIParent)
	studio:SetFrameStrata("FULLSCREEN_DIALOG")
	studio:EnableMouse(true)
	--[[
		The wheel zooms, which is how every other model view in the game behaves and
		the first thing a hand reaches for. Shift still means a bigger step, as it
		does on the buttons.
	]]
	studio:EnableMouseWheel(true)
	studio:SetScript("OnMouseWheel", function(_, delta) Nudge("zoom", delta) end)
	studio:Hide()
	--[[
		Escape closes it, as it does the journal and the map.

		It matters more here than there: the studio covers the whole screen and
		takes the mouse, so without this the only ways out are the Close button and
		running the command again.
	]]
	table.insert(UISpecialFrames, studio:GetName())
	--[[
		Put the screenshot format back however the studio closes.

		Escape goes straight to Hide without passing through the Close button, so
		restoring in the button's handler left the client writing 10MB lossless
		screenshots for the rest of the session. On hide covers every route out,
		and stops a Shoot all run for the same reason.
	]]
	studio:SetScript("OnHide", OnStudioHidden)
	studio.zoom, studio.facing, studio.height, studio.side = 1, 0, 0, 0
	studio.fitted = 1
	studio.chroma = 1
	studio.bosses = { }
	studio.index = 1

	studio.backdrop = studio:CreateTexture(nil, "BACKGROUND")
	studio.backdrop:SetAllPoints(studio)
	studio.backdrop:SetColorTexture(1, 0, 1, 1)

	local ok, model = pcall(CreateFrame, "PlayerModel", nil, studio)
	if ok and model and type(model.SetDisplayInfo) == "function" then
		studio.model = model
		model:SetSize(MODEL_SIZE, MODEL_SIZE)
		model:SetPoint("CENTER", 0, 40)
		model:EnableMouse(false)
		-- SetDisplayInfo zeroes the transform and finishes a frame later, so the
		-- framing has to go on again once the model is actually there. Without
		-- this the camera is aimed at a creature that has not loaded yet.
		model:SetScript("OnModelLoaded", function()
			studio.modelLoaded = true
			Frame()
		end)
	else
		studio.supported = false
	end

	local controls = CreateFrame("Frame", nil, studio, "BackdropTemplate")
	controls:SetSize(580, 172)
	controls:SetPoint("BOTTOM", 0, 40)
	--[[
		Drag the panel by its background.

		It sits over the model, and the pose that suits one creature hides another
		behind the controls. Moving the panel is far less disruptive than moving the
		model, which would change the shot.
	]]
	controls:EnableMouse(true)
	controls:SetMovable(true)
	controls:SetClampedToScreen(true)
	controls:RegisterForDrag("LeftButton")
	controls:SetScript("OnDragStart", function(self) self:StartMoving() end)
	controls:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
	controls:SetBackdrop({
		bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		tile = true, tileSize = 16, edgeSize = 16,
		insets = { left = 4, right = 4, top = 4, bottom = 4 },
	})
	controls:SetBackdropColor(0, 0, 0, 0.92)
	studio.controls = controls

	studio.status = controls:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	studio.status:SetPoint("TOPLEFT", 12, -10)
	studio.status:SetWidth(556)
	studio.status:SetJustifyH("LEFT")

	studio.readout = controls:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	studio.readout:SetPoint("TOPLEFT", 12, -28)

	--[[
		Pick an instance and a boss directly.

		Prev and Next are still here and still the right tool for sweeping a
		worklist, but 393 presses is not a way to reach one creature, and checking
		whether an instance's models are right means going to that instance.
	]]
	studio.instanceDropdown = CreateFrame("Frame", "AGCPortraitStudioInstance",
		controls, "UIDropDownMenuTemplate")
	studio.instanceDropdown:SetPoint("TOPLEFT", -4, -42)
	UIDropDownMenu_SetWidth(studio.instanceDropdown, 200)
	UIDropDownMenu_Initialize(studio.instanceDropdown, InitInstanceDropdown)

	studio.encounterDropdown = CreateFrame("Frame", "AGCPortraitStudioEncounter",
		controls, "UIDropDownMenuTemplate")
	studio.encounterDropdown:SetPoint("TOPLEFT", 272, -42)
	UIDropDownMenu_SetWidth(studio.encounterDropdown, 200)
	UIDropDownMenu_Initialize(studio.encounterDropdown, InitEncounterDropdown)

	local displayLabel = controls:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	displayLabel:SetPoint("TOPLEFT", 12, -92)
	displayLabel:SetText("Display id")

	local box = CreateFrame("EditBox", nil, controls, "InputBoxTemplate")
	box:SetSize(80, 18)
	box:SetPoint("TOPLEFT", 78, -90)
	box:SetAutoFocus(false)
	box:SetNumeric(true)
	box:SetScript("OnTextChanged", function(_, userInput)
		-- Refresh as well as ApplyModel: typing a display id can restore a pose,
		-- and the readout is where that shows. Ignored during Shoot all, as Step is;
		-- the run puts each boss's own id back in the box.
		if userInput and not studio.run then ApplyModel() Refresh() end
	end)
	box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	studio.displayBox = box

	AddButton(controls, "Prev", 48, "TOPLEFT", 172, -90, function() Step(-1) end)
	AddButton(controls, "Next", 48, "TOPLEFT", 222, -90, function() Step(1) end)
	-- Ignored during Shoot all: the panel is back between its plates, and a hand
	-- shot then would take over the screenshot events the run is waiting on.
	AddButton(controls, "Shoot", 70, "TOPLEFT", 276, -90, function()
		if not studio.run then Shoot() end
	end)
	studio.shootAllButton = AddButton(controls, "Shoot all", 74, "TOPLEFT", 494, -90,
		ShootAll)

	--[[
		Which bosses the Prev/Next pair walks. "All" is the default because the
		common jobs -- retaking a portrait that came out badly, or looking up what
		a boss actually looks like -- are about bosses that already have art.
		"Needs art" is the finishing worklist, and the one the tool shares.
	]]
	studio.scopeButton = AddButton(controls, "All bosses", 86, "TOPLEFT", 12, -142,
		function()
			if studio.run then return end -- see Step
			studio.onlyNeedingArt = not studio.onlyNeedingArt
			component.Rebuild()
		end)

	studio.guide = CreateGuide(studio)
	AddButton(controls, "Left", 56, "TOPLEFT", 196, -142,
		function() Nudge("side", 1) end)
	AddButton(controls, "Right", 56, "TOPLEFT", 254, -142,
		function() Nudge("side", -1) end)

	studio.guideButton = AddButton(controls, "Guide off", 86, "TOPLEFT", 104, -142,
		function()
			studio.guide:SetShown(not studio.guide:IsShown())
			studio.guideButton:SetText(studio.guide:IsShown() and "Guide on"
				or "Guide off")
		end)

	studio.chromaButton = AddButton(controls, "Magenta", 76, "TOPLEFT", 350, -90,
		function()
			-- During Shoot all the run owns the backdrop, and puts this one back.
			if studio.run then return end
			SetChroma((studio.chroma % #CHROMA) + 1)
		end)

	AddButton(controls, "Close", 60, "TOPLEFT", 430, -90, function()
		component.Hide()
	end)

	AddButton(controls, "Zoom -", 56, "TOPLEFT", 12, -116,
		function() Nudge("zoom", -1) end)
	AddButton(controls, "Zoom +", 56, "TOPLEFT", 70, -116,
		function() Nudge("zoom", 1) end)
	AddButton(controls, "Turn -", 56, "TOPLEFT", 132, -116,
		function() Nudge("facing", -1) end)
	AddButton(controls, "Turn +", 56, "TOPLEFT", 190, -116,
		function() Nudge("facing", 1) end)
	AddButton(controls, "Lift -", 56, "TOPLEFT", 252, -116,
		function() Nudge("height", -1) end)
	AddButton(controls, "Lift +", 56, "TOPLEFT", 310, -116,
		function() Nudge("height", 1) end)

	local hint = controls:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	hint:SetPoint("TOPLEFT", 372, -120)
	hint:SetWidth(176)
	hint:SetJustifyH("LEFT")
	hint:SetText("Wheel zooms, Shift for bigger steps. Shots are lossless "
		.. "while this is open.")

	return studio
end

function component.Hide()
	if not studio then return end
	studio:Hide()
end

function component.Toggle()
	CreateStudio()
	if studio:IsShown() then
		component.Hide()
		return
	end
	if studio.supported == false then
		print("|cffff5555[AGC]|r this client cannot show creature models.")
		return
	end
	component.Rebuild()
	PushScreenshotFormat()
	studio:Show()
end

--[[
	Rebuild the worklist for the current scope and show its first boss.

	Keeps the boss being looked at where it can: switching to "Needs art" from a
	boss that needs art should not throw away the place in the list.
]]
function component.Rebuild()
	if not studio then return end
	local wanted = CurrentBoss()
	studio.bosses = WorkList(studio.onlyNeedingArt)
	studio.scopeButton:SetText(studio.onlyNeedingArt and "Needs art" or "All bosses")
	studio.index = 1
	if wanted then
		for i, boss in ipairs(studio.bosses) do
			if boss.name == wanted.name and boss.instance == wanted.instance then
				studio.index = i
				break
			end
		end
	end
	if #studio.bosses == 0 and studio.onlyNeedingArt then
		print("|cff66ff66[AGC]|r every boss already has a portrait.")
	end
	local boss = CurrentBoss()
	studio.displayBox:SetText(tostring(SuggestedDisplay(boss) or ""))
	ApplyModel()
	Refresh()
end

function component.Init(components_)
	components = components_
end

--[[
	A reload or a logout with the studio still open tears the frame down without
	ever hiding it, so OnHide never runs and the lossless screenshot setting
	survives into the next session -- where nothing explains why every screenshot
	is suddenly a 10MB TGA. The CVar is restored here instead.
]]
local exitFrame = CreateFrame("Frame")
Compat.RegisterEvents(exitFrame, "PLAYER_LOGOUT")
exitFrame:SetScript("OnEvent", function()
	if studio and studio:IsShown() then PopScreenshotFormat() end
end)

UI.Add(component)
