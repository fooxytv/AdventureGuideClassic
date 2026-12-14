--[[
Copyright (C) 2023 FooxyTV (simon@fooxy.tv)
All rights reserved.

Programming by: FooxyTV
]]
select(2, ...).SetupGlobalFacade()

SettingsService = { }


local defaults = {
	Toasts = {
		-- Forever shows its own level-up notification, so ours stays out of the way
		-- there unless the player asks for it.
		LevelUp = not Compat.isForever,
		BossDefeated = true,
		WishlistItem = true,
	},
	Scale = 1.0,
	ToastScale = 1.0,
	ToastPosition = { anchor = "TOP", relativeAnchor = "TOP", x = 0, y = -120 },
	-- Learnable-spell row on the level-up toast. Off by default while the data is
	-- still being validated; opt-in from the settings panel.
	LevelUpSpells = false,
	-- The on-screen boss list inside a dungeon or raid. Position is nil until the
	-- frame is first dragged.
	DungeonTracker = true,
	DungeonTrackerPosition = nil,
	-- The run clock and per-boss split times on the tracker.
	DungeonTrackerTimer = true,
	-- How the tracker is drawn: "journal", "quest" or "window".
	DungeonTrackerStyle = "journal",
}
local TRACKER_STYLES = { journal = true, quest = true, window = true }
local SCALE_MIN = 0.5
local SCALE_MAX = 1.5
local TOAST_TYPES = { "LevelUp", "BossDefeated", "WishlistItem" }


local function EnsureSettings()
	if not SavedVariables.Settings then
		SavedVariables.Settings = {}
	end
	if not SavedVariables.Settings.Toasts then
		SavedVariables.Settings.Toasts = {}
	end
	if not SavedVariables.Settings.ToastScales then
		SavedVariables.Settings.ToastScales = {}
	end
	if not SavedVariables.Settings.ToastPositions then
		SavedVariables.Settings.ToastPositions = {}
	end
end

local function CopyPosition(pos)
	return {
		anchor = pos.anchor,
		relativeAnchor = pos.relativeAnchor,
		x = pos.x,
		y = pos.y,
	}
end

local function ClampScale(value)
	if type(value) ~= "number" then return defaults.Scale end
	if value < SCALE_MIN then return SCALE_MIN end
	if value > SCALE_MAX then return SCALE_MAX end
	return value
end

function SettingsService.GetToastEnabled(toastType)
	EnsureSettings()
	local value = SavedVariables.Settings.Toasts[toastType]
	if value == nil then
		value = defaults.Toasts[toastType]
		-- Distinguish "defaults to off" from "no such toast", which the previous
		-- `or true` collapsed into always-on.
		if value == nil then return true end
	end
	return value
end

function SettingsService.SetToastEnabled(toastType, enabled)
	EnsureSettings()
	SavedVariables.Settings.Toasts[toastType] = enabled
end

function SettingsService.GetLevelUpSpellsEnabled()
	EnsureSettings()
	local value = SavedVariables.Settings.LevelUpSpells
	if value == nil then return defaults.LevelUpSpells end
	return value
end

function SettingsService.SetLevelUpSpellsEnabled(enabled)
	EnsureSettings()
	SavedVariables.Settings.LevelUpSpells = enabled
end

function SettingsService.GetDungeonTrackerEnabled()
	EnsureSettings()
	local value = SavedVariables.Settings.DungeonTracker
	if value == nil then return defaults.DungeonTracker end
	return value and true or false
end

function SettingsService.SetDungeonTrackerEnabled(enabled)
	EnsureSettings()
	SavedVariables.Settings.DungeonTracker = enabled and true or false
end

function SettingsService.GetDungeonTrackerTimerEnabled()
	EnsureSettings()
	local value = SavedVariables.Settings.DungeonTrackerTimer
	if value == nil then return defaults.DungeonTrackerTimer end
	return value and true or false
end

function SettingsService.SetDungeonTrackerTimerEnabled(enabled)
	EnsureSettings()
	SavedVariables.Settings.DungeonTrackerTimer = enabled and true or false
end

-- Anything saved that is not a known style, including nil, reads as the default.
function SettingsService.GetDungeonTrackerStyle()
	EnsureSettings()
	local value = SavedVariables.Settings.DungeonTrackerStyle
	if TRACKER_STYLES[value] then return value end
	return defaults.DungeonTrackerStyle
end

function SettingsService.SetDungeonTrackerStyle(style)
	EnsureSettings()
	SavedVariables.Settings.DungeonTrackerStyle = TRACKER_STYLES[style] and style or nil
end

--[[
	The same { anchor, relativeAnchor, x, y } shape the toasts save, copied both ways
	so the caller can never hand in, or get back, something saved state shares. nil
	means "not moved yet"; the tracker picks its own default spot.
]]
function SettingsService.GetDungeonTrackerPosition()
	EnsureSettings()
	local saved = SavedVariables.Settings.DungeonTrackerPosition
	if type(saved) ~= "table" then return nil end
	return CopyPosition(saved)
end

function SettingsService.SetDungeonTrackerPosition(pos)
	EnsureSettings()
	SavedVariables.Settings.DungeonTrackerPosition = type(pos) == "table" and CopyPosition(pos) or nil
end

function SettingsService.IsLevelUpToastEnabled()
	return SettingsService.GetToastEnabled("LevelUp")
end

function SettingsService.IsBossDefeatedToastEnabled()
	return SettingsService.GetToastEnabled("BossDefeated")
end

function SettingsService.IsWishlistToastEnabled()
	return SettingsService.GetToastEnabled("WishlistItem")
end

local scaleListeners = {}

function SettingsService.GetScale()
	EnsureSettings()
	local value = SavedVariables.Settings.Scale
	if value == nil then return defaults.Scale end
	return ClampScale(value)
end

function SettingsService.SetScale(value)
	EnsureSettings()
	value = ClampScale(value)
	SavedVariables.Settings.Scale = value
	for _, listener in ipairs(scaleListeners) do
		listener(value)
	end
end

function SettingsService.GetScaleBounds()
	return SCALE_MIN, SCALE_MAX
end

function SettingsService.RegisterScaleListener(callback)
	table.insert(scaleListeners, callback)
end

local toastListeners = {}

local function NotifyToastListeners(toastType)
	for _, listener in ipairs(toastListeners) do
		listener(toastType)
	end
end

function SettingsService.GetToastTypes()
	return TOAST_TYPES
end

function SettingsService.GetToastScale(toastType)
	EnsureSettings()
	local value = SavedVariables.Settings.ToastScales[toastType]
	if value == nil then return defaults.ToastScale end
	return ClampScale(value)
end

function SettingsService.SetToastScale(toastType, value)
	EnsureSettings()
	value = ClampScale(value)
	SavedVariables.Settings.ToastScales[toastType] = value
	NotifyToastListeners(toastType)
end

function SettingsService.GetToastPosition(toastType)
	EnsureSettings()
	local saved = SavedVariables.Settings.ToastPositions[toastType]
	if not saved then return CopyPosition(defaults.ToastPosition) end
	return {
		anchor = saved.anchor or defaults.ToastPosition.anchor,
		relativeAnchor = saved.relativeAnchor or defaults.ToastPosition.relativeAnchor,
		x = saved.x or defaults.ToastPosition.x,
		y = saved.y or defaults.ToastPosition.y,
	}
end

function SettingsService.SetToastPosition(toastType, position)
	EnsureSettings()
	SavedVariables.Settings.ToastPositions[toastType] = {
		anchor = position.anchor,
		relativeAnchor = position.relativeAnchor,
		x = position.x,
		y = position.y,
	}
	NotifyToastListeners(toastType)
end

function SettingsService.ResetToastPosition(toastType)
	EnsureSettings()
	SavedVariables.Settings.ToastPositions[toastType] = nil
	NotifyToastListeners(toastType)
end

function SettingsService.RegisterToastListener(callback)
	table.insert(toastListeners, callback)
end
