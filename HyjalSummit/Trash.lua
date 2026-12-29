--------------------------------------------------------------------------------
-- Module Declaration
--

local mod, CL = BigWigs:NewBoss("Hyjal Summit Trash", 2981)
if not mod then return end
mod:SetTrashModule(true)

--------------------------------------------------------------------------------
-- Locals
--

local LANDING_DURATIONS = {
	[3340] = 37.4, -- Sylvestris and Stormwraith
	[3346] = 24.7, -- Kathris the Haunted
	[3343] = 10.0, -- Tracker Stillwind
}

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
	self:RegisterEvent("ENCOUNTER_END")
	self:RegisterUnitEvent("UNIT_ENTERED_VEHICLE", nil, "player")
end

--------------------------------------------------------------------------------
-- Event Handlers
--

function mod:ENCOUNTER_END(_, encounterID, _, _, _, status)
	if encounterID == 3348 and status == 1 then -- Nythus the Dreambound
		-- Wait 2s so Nythus's post-win yell doesn't trigger the Wild King warmup
		self:ScheduleCallback(3348, 2, function()
			self:RegisterEvent("CHAT_MSG_MONSTER_YELL")
		end)
	elseif status == 1 then
		local duration = LANDING_DURATIONS[encounterID]
		if duration then
			self:Bar("flight", duration, CL.landing, L.flight_icon)
			-- The flight option counts down by default, so cancel the countdown on this bar without adding a separate option for the landing wait
			self:SendMessage("BigWigs_StopCountdown", self, CL.landing)
		end
	end
end

function mod:CHAT_MSG_MONSTER_YELL()
	if not self:IsAnyEncounterInProgress() then
		self:UnregisterEvent("CHAT_MSG_MONSTER_YELL")
		local wildKingModule = BigWigs:GetBossModule("The Wild King", true)
		if wildKingModule then
			wildKingModule:Enable()
			wildKingModule:Warmup()
		end
	end
end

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
