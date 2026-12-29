--------------------------------------------------------------------------------
-- Module Declaration
--

local mod, CL = BigWigs:NewBoss("Hyjal Summit Trash", 2981)
if not mod then return end
mod:SetTrashModule(true)

--------------------------------------------------------------------------------
-- Locals
--

local FLIGHT_DURATIONS = {
	[260756] = 41.7, -- Verdant Labyrinth (after Sylvestris and Stormwraith)
	[260729] = 61.2, -- The Undergrove (after Kathris the Haunted)
	[260757] = 30.6, -- Southern Peaks (after Tracker Stillwind)
}

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	flight_icon = 1284191, -- Ride Hippogryph
})

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	["flight"] = {1284191, notes = {CL.timerNote}, original = false}, -- Ride Hippogryph
})

--------------------------------------------------------------------------------
-- Initialization
--

function mod:GetOptions()
	return {
		{"flight", "COUNTDOWN"},
	}
end

function mod:OnBossEnable()
	self:RegisterUnitEvent("UNIT_ENTERED_VEHICLE", nil, "player")
end

--------------------------------------------------------------------------------
-- Event Handlers
--

function mod:UNIT_ENTERED_VEHICLE(_, _, _, _, _, vehicleGUID)
	local vehicleID = self:MobId(vehicleGUID)
	local duration = FLIGHT_DURATIONS[vehicleID]
	if duration then
		self:Message("flight", "cyan", CL.custom_sec:format(CL.landing, math.floor(duration / 10) * 10), L.flight_icon, nil, 5) -- Stay onscreen for 5s
		self:Bar("flight", duration, self:GetRename("flight"), L.flight_icon) -- Ride Hippogryph
		self:RegisterUnitEvent("UNIT_EXITED_VEHICLE", nil, "player")
	end
end

function mod:UNIT_EXITED_VEHICLE()
	self:UnregisterUnitEvent("UNIT_EXITED_VEHICLE", "player")
	self:StopBar(self:GetRename("flight")) -- Ride Hippogryph
end
