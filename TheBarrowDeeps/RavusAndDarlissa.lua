--------------------------------------------------------------------------------
-- Module Declaration
--

local mod, CL = BigWigs:NewBoss("Ravus and Darlissa", 3052)
if not mod then return end
mod:RegisterEnableMob(259905, 259906) -- Ravus, Darlissa
mod:SetEncounterID(3485)
mod:SetAllowWin(true)
mod:SetUsesRangeChecks(true)

--------------------------------------------------------------------------------
-- Locals
--

local RAID_TARGET_POLL_CALLBACK_ID = 1

local castCollector = {}
local activeCast = {
	start = nil,
	units = {},
}
local isPassionNovaCastBarActive = false
local availableBossUnits = {}
local displayedPassionNovaTime = nil
local outWithABangCount = 1
local primalAttractionCount = 1
local prevPassionNovaAlert = 0
local prevPrimalAttraction = 0
local nextOutWithABangTime = 0
local pullTime = 0

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "Ravus and Darlissa",
})
mod.displayName = L.bossName

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	[1293180] = {1293180, CL.cast:format(mod:SpellName(1293180)), notes = {CL.generalNote, CL.castTimerNote}, original = false}, -- Passion Nova
	[1292397] = {CL.bombs}, -- Out With a Bang (Bombs)
	[1292375] = {CL.mind_control}, -- Primal Attraction (Mind Control)
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1292397, 1292407, soundOnApplied = "warning", note = CL.bomb}, -- Out With a Bang (Bomb)
	{1292412, soundOnApplied = "underyou", note = CL.pools, tip = CL.debuffUnderYouNote}, -- Wicked Discharge (Pools)
	{1292375, 1292376, soundOnApplied = "alarm", note = CL.mind_control, mechanic = "charmed"}, -- Primal Attraction (Mind Control), 1292375 first because 1292376 has no description
})

function mod:GetOptions()
	return {
		{1293180, "CASTBAR"}, -- Passion Nova
		1292397, -- Out With a Bang (Bombs)
		1292375, -- Primal Attraction (Mind Control)
	}
end

--------------------------------------------------------------------------------
-- Initialization
--

local function pollRaidTargetsCallback()
	mod:PollRaidTargets()
end

local function trackBossUnit(unit, now)
	if mod:UnitLevel(unit) ~= -1 or UnitIsDead(unit) then
		availableBossUnits[unit] = nil
		return
	end
	local initialCastBarID = mod:UnitCastBarID(unit)
	local nextPassionNovaTime = nil
	local maxDuration = nil
	local maxQueueDuration = nil
	if pullTime > 0 and now - pullTime < 15.0 then
		nextPassionNovaTime = pullTime + 15.4
		maxDuration = 15.4
		maxQueueDuration = 7
	end
	availableBossUnits[unit] = {
		castBarID = initialCastBarID,
		castStart = initialCastBarID and now or nil,
		nextPassionNovaTime = nextPassionNovaTime,
		maxDuration = maxDuration,
		maxQueueDuration = maxQueueDuration,
	}
	if not mod:HasCallback(RAID_TARGET_POLL_CALLBACK_ID) then
		mod:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
	end
end

local function scanRaidTargets(now)
	availableBossUnits = {}
	local targetList, count = mod:GetTargetList()
	for i = 1, count do
		local scanUnit = targetList[i]
		if scanUnit ~= "mouseover" and mod:UnitLevel(scanUnit) == -1 and not UnitIsDead(scanUnit) then
			trackBossUnit(scanUnit, now)
		end
	end
	if next(availableBossUnits) then
		mod:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
	else
		mod:CancelCallback(RAID_TARGET_POLL_CALLBACK_ID)
	end
end

function mod:OnEncounterStart()
	castCollector = {}
	activeCast = { units = {} }
	isPassionNovaCastBarActive = false
	availableBossUnits = {}
	displayedPassionNovaTime = nil
	outWithABangCount = 1
	primalAttractionCount = 1
	prevPassionNovaAlert = 0
	prevPrimalAttraction = 0

	local now = GetTime()
	pullTime = now
	nextOutWithABangTime = now + 15.65

	self:Bar(1292397, 15.65, CL.count:format(self:GetRename(1292397), outWithABangCount)) -- Out With a Bang
	self:ScheduleCallbackAt(1292397, nextOutWithABangTime, function() self:OutWithABangTimer() end)

	self:CDBar(1292375, 25.0, CL.count:format(self:GetRename(1292375), primalAttractionCount)) -- Primal Attraction

	scanRaidTargets(now)
	self:PollRaidTargets()

	self:RegisterEvent("UNIT_SPELLCAST_START")
	self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	self:RegisterEvent("UNIT_SPELLCAST_STOP")
	self:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED")
	self:RegisterEvent("CHAT_MSG_MONSTER_YELL")
	self:RegisterEvent("UNIT_TARGET")
	self:RegisterEvent("PLAYER_TARGET_CHANGED")
	self:RegisterEvent("PLAYER_FOCUS_CHANGED")
	self:RegisterEvent("NAME_PLATE_UNIT_ADDED")
	self:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
end

--------------------------------------------------------------------------------
-- Event Handlers
--

local function getActiveCastUnit()
	for trackedCastBarID, unit in next, activeCast.units do
		if mod:UnitCastBarID(unit) == trackedCastBarID then
			return unit
		end
		activeCast.units[trackedCastBarID] = nil
		castCollector[trackedCastBarID] = nil
	end
	activeCast = { units = {} }
	return nil
end

local function clearCastEntry(castBarID, isSucceeded)
	if not castBarID then return end
	local castStart = castCollector[castBarID]
	local wasActiveUnit = activeCast.units[castBarID]
	castCollector[castBarID] = nil
	activeCast.units[castBarID] = nil
	if wasActiveUnit or (castStart and activeCast.start == castStart) then
		if not isSucceeded and getActiveCastUnit() then
			return
		end
		if isPassionNovaCastBarActive then
			if not isSucceeded then
				mod:StopCastBar(1293180, 2)
			end
			isPassionNovaCastBarActive = false
		end
		activeCast = { units = {} }
		castCollector = {}
	end
end

local function pollBossUnits(now, offset)
	local shouldAlert = false
	local bestNextTime = nil
	local bestMaxDuration = nil
	local bestMaxQueueDuration = nil

	for scanUnit, state in next, availableBossUnits do
		if mod:UnitLevel(scanUnit) ~= -1 or UnitIsDead(scanUnit) then
			availableBossUnits[scanUnit] = nil
		else
			local canAttack = UnitCanAttack("player", scanUnit)
			local currentCastBarID = mod:UnitCastBarID(scanUnit)
			if currentCastBarID then
				if not state.castStart then
					local castStart = now - offset
					state.castBarID = currentCastBarID
					state.castStart = castStart
					state.nextPassionNovaTime = castStart + 17.0
					state.maxDuration = 17.0
					state.maxQueueDuration = 8
					if canAttack and mod:UnitWithinRange(scanUnit, 30) then
						shouldAlert = true
					end
				elseif currentCastBarID ~= state.castBarID then
					state.castBarID = currentCastBarID
				end
			else
				state.castStart = nil
				state.castBarID = nil
			end

			if canAttack and state.nextPassionNovaTime and now <= state.nextPassionNovaTime + state.maxQueueDuration and mod:UnitWithinRange(scanUnit, 30) then
				if not bestNextTime or state.nextPassionNovaTime < bestNextTime then
					bestNextTime = state.nextPassionNovaTime
					bestMaxDuration = state.maxDuration
					bestMaxQueueDuration = state.maxQueueDuration
				end
			end
		end
	end

	if shouldAlert then
		mod:PassionNova(offset)
	end

	if not bestNextTime then
		if displayedPassionNovaTime then
			mod:StopBar(mod:GetRename(1293180))
			displayedPassionNovaTime = nil
		end
	elseif not displayedPassionNovaTime or math.abs(bestNextTime - displayedPassionNovaTime) > 0.5 then
		local remaining = bestNextTime - now
		if remaining > 0 then
			mod:CDBar(1293180, {remaining, bestMaxDuration, bestMaxQueueDuration}, mod:GetRename(1293180))
			displayedPassionNovaTime = bestNextTime
		else
			local remainingQueue = (bestNextTime + bestMaxQueueDuration) - now
			if remainingQueue > 0.2 then
				mod:CDBar(1293180, {0.01, bestMaxDuration, remainingQueue}, mod:GetRename(1293180))
				displayedPassionNovaTime = bestNextTime
			elseif displayedPassionNovaTime then
				mod:StopBar(mod:GetRename(1293180))
				displayedPassionNovaTime = nil
			end
		end
	end
end

function mod:PollRaidTargets()
	local now = GetTime()
	pollBossUnits(now, 0.1)
	if next(availableBossUnits) then
		self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
	end
end

function mod:UNIT_TARGET(_, unit)
	local targetUnit = self:GetGroupUnitTarget(unit)
	if not targetUnit then return end

	local now = GetTime()
	trackBossUnit(targetUnit, now)
end

function mod:PLAYER_TARGET_CHANGED()
	local now = GetTime()
	trackBossUnit("target", now)
end

function mod:PLAYER_FOCUS_CHANGED()
	local now = GetTime()
	trackBossUnit("focus", now)
end

function mod:NAME_PLATE_UNIT_ADDED(_, unit)
	if self:UnitLevel(unit) == -1 and not UnitIsDead(unit) then
		local now = GetTime()
		trackBossUnit(unit, now)
	end
end

function mod:NAME_PLATE_UNIT_REMOVED(_, unit)
	availableBossUnits[unit] = nil
end

function mod:UNIT_SPELLCAST_START(_, unit, castGUID, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 then return end

	local now = GetTime()
	local state = availableBossUnits[unit]
	if not castGUID then
		if state and state.castStart and now - state.castStart < 2.5 then
			state.castBarID = castBarID
		end
		if activeCast.start and now - activeCast.start < 2.5 and UnitCanAttack("player", unit) and self:UnitWithinRange(unit, 30) then
			castCollector[castBarID] = activeCast.start
			activeCast.units[castBarID] = unit
		end
		return
	end

	if not state then
		state = {}
		availableBossUnits[unit] = state
		if not self:HasCallback(RAID_TARGET_POLL_CALLBACK_ID) then
			self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
		end
	elseif state.castStart and now - state.castStart > 3.0 then
		state.castStart = nil
		state.castBarID = nil
	end

	pollBossUnits(now, 0)

	if isPassionNovaCastBarActive and now - prevPassionNovaAlert < 0.8 and UnitCanAttack("player", unit) and self:UnitWithinRange(unit, 30) then
		castCollector[castBarID] = activeCast.start
		activeCast.units[castBarID] = unit
	end
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 then return end
	local state = availableBossUnits[unit]
	if state and state.castBarID == castBarID then
		state.castStart = nil
		state.castBarID = nil
	end
	if castCollector[castBarID] then
		clearCastEntry(castBarID, true)
	end
end

function mod:UNIT_SPELLCAST_STOP(_, unit, _, _, castBarID)
	local state = availableBossUnits[unit]
	if state and state.castBarID == castBarID then
		state.castStart = nil
		state.castBarID = nil
	end
	clearCastEntry(castBarID)
end

function mod:UNIT_SPELLCAST_INTERRUPTED(_, unit, _, _, _, castBarID)
	local state = availableBossUnits[unit]
	if state and state.castBarID == castBarID then
		state.castStart = nil
		state.castBarID = nil
	end
	clearCastEntry(castBarID)
end

function mod:CHAT_MSG_MONSTER_YELL()
	local now = GetTime()
	local inPrimalAttractionWindow = (prevPrimalAttraction == 0 and now - pullTime >= 24.8)
		or (prevPrimalAttraction > 0 and now - prevPrimalAttraction >= 39.5)
	if not inPrimalAttractionWindow then return end

	self:PrimalAttraction(0.1)
end

function mod:PassionNova(offset)
	offset = offset or 0
	local now = GetTime()
	if prevPassionNovaAlert > 0 and now - prevPassionNovaAlert < 0.8 then return end
	prevPassionNovaAlert = now

	if isPassionNovaCastBarActive then
		self:StopCastBar(1293180, 2)
	end
	activeCast = { start = now - offset, units = {} }
	castCollector = {}
	self:Message(1293180, "orange", self:GetRename(1293180))
	local remaining = 2 - offset
	if remaining > 0.3 then
		self:CastBar(1293180, remaining, 2)
		isPassionNovaCastBarActive = true
	else
		isPassionNovaCastBarActive = false
	end
	self:PlaySound(1293180, "alert")
end

function mod:OutWithABangTimer() -- Bombs
	outWithABangCount = outWithABangCount + 1
	nextOutWithABangTime = nextOutWithABangTime + 30.41
	local remaining = nextOutWithABangTime - GetTime()
	if remaining > 0 then
		self:Bar(1292397, remaining, CL.count:format(self:GetRename(1292397), outWithABangCount))
		self:ScheduleCallbackAt(1292397, nextOutWithABangTime, function() self:OutWithABangTimer() end)
	end
end

function mod:PrimalAttraction(offset) -- Mind Control
	offset = offset or 0
	local now = GetTime()
	if prevPrimalAttraction > 0 and now - prevPrimalAttraction < 35 then return end
	prevPrimalAttraction = now - offset

	if primalAttractionCount == 1 and outWithABangCount == 2 then
		nextOutWithABangTime = prevPrimalAttraction + 20.67
		local remaining = nextOutWithABangTime - now
		if remaining > 0 then
			local outWithABangText = CL.count:format(self:GetRename(1292397), outWithABangCount)
			self:StopBar(outWithABangText)
			self:Bar(1292397, {remaining, 30.41}, outWithABangText)
			self:ScheduleCallbackAt(1292397, nextOutWithABangTime, function() self:OutWithABangTimer() end)
		end
	end

	self:StopBar(CL.count:format(self:GetRename(1292375), primalAttractionCount))
	primalAttractionCount = primalAttractionCount + 1
	self:CDBar(1292375, 40.0 - offset, CL.count:format(self:GetRename(1292375), primalAttractionCount))
end
