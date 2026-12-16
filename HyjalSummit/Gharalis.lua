--------------------------------------------------------------------------------
-- Module Declaration
--

local mod, CL = BigWigs:NewBoss("Gharalis the Abyssal", 2981)
if not mod then return end
mod:RegisterEnableMob(250075, 254472) -- Gharalis the Abyssal, Kathris
mod:SetEncounterID(3345)
mod:SetAllowWin(true)
mod:SetStage(1)

--------------------------------------------------------------------------------
-- Locals
--

local ROTTING_SPIT_CHECK_CALLBACK_ID = 1
local RAID_TARGET_POLL_CALLBACK_ID = 2
local RAID_UNIT_TO_TARGET = {}
for i = 1, 40 do
	RAID_UNIT_TO_TARGET["raid" .. i] = "raid" .. i .. "target"
end

local castCollector = {}
local castHandled = {}
local activeCastStart = nil
local activeCastUnits = {}
local activeCastHandled = nil
local activeCastBarMsg = nil
local polledBossUnits = {}
local polledBossUnit = nil
local polledBossCastBarID = nil
local polledBossCastStart = nil
local polledBossCastHandled = nil
local polledBossIgnoredCastBarID = nil
local rottingSpitCount = 1
local boilingScreamCount = 1
local prevRottingSpit = 0
local prevBoilingScream = 0
local stageStartTime = 0

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "Gharalis the Abyssal",
})
mod.displayName = L.bossName

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	["stages"] = {CL.stage:format(1), CL.stage:format(2), original = false, notes = {CL.stage:format(1), CL.stage:format(2)}}, -- Stages
	[1263726] = {CL.pools}, -- Rotting Spit (Pools)
	[1263086] = {CL.raid_damage}, -- Boiling Scream (Raid Damage)
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1263738, soundOnApplied = "underyou", tip = CL.debuffUnderYouNote}, -- Rotting Spit
	{1298627, soundOnApplied = "alarm", mechanic = "snared"}, -- Reeking Miasma
	{1263129, soundOnApplied = "warning", dispel = "bleed", note = CL.tank_debuff}, -- Vicious Bite
	{1263086, soundOnApplied = "none", tip = CL.debuffDotAfterCastNote:format(mod:SpellName(1263086))}, -- Boiling Scream
})

function mod:GetOptions()
	return {
		"stages",
		{1263726, "CASTBAR"}, -- Rotting Spit
		{1263086, "CASTBAR"}, -- Boiling Scream
	}
end

--------------------------------------------------------------------------------
-- Initialization
--

local function pollRaidTargetsCallback()
	mod:PollRaidTargets()
end

local function checkRottingSpitCallback()
	mod:CheckRottingSpit()
end

local function scanRaidTargets()
	polledBossUnits = {}
	local targetList, count = mod:GetTargetList()
	for i = 44, count do
		local scanUnit = targetList[i]
		if UnitCanAttack("player", scanUnit) and mod:UnitLevel(scanUnit) == -1 and not UnitIsDead(scanUnit) then
			polledBossUnits[scanUnit] = true
		end
	end
	if next(polledBossUnits) then
		mod:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
	else
		mod:CancelCallback(RAID_TARGET_POLL_CALLBACK_ID)
	end
end

function mod:OnEncounterStart()
	castCollector = {}
	castHandled = {}
	activeCastStart = nil
	activeCastUnits = {}
	activeCastHandled = nil
	activeCastBarMsg = nil
	polledBossUnits = {}
	polledBossUnit = nil
	polledBossCastBarID = nil
	polledBossCastStart = nil
	polledBossCastHandled = nil
	polledBossIgnoredCastBarID = nil
	rottingSpitCount = 1
	boilingScreamCount = 1
	prevRottingSpit = 0
	prevBoilingScream = 0
	stageStartTime = GetTime()
	self:SetStage(1)

	local rottingSpitText = CL.count:format(self:GetRename(1263726), rottingSpitCount)
	local boilingScreamText = CL.count:format(self:GetRename(1263086), boilingScreamCount)

	self:CDBar(1263726, 8.0, rottingSpitText) -- Rotting Spit
	self:CDBar(1263086, 11.2, boilingScreamText) -- Boiling Scream

	scanRaidTargets()

	self:RegisterEvent("UNIT_SPELLCAST_START")
	self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	self:RegisterEvent("UNIT_SPELLCAST_STOP")
	self:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED")
	self:RegisterEvent("UNIT_TARGETABLE_CHANGED")
	self:RegisterEvent("UNIT_TARGET")
end

--------------------------------------------------------------------------------
-- Event Handlers
--

local function getActiveCastUnit()
	for trackedCastBarID, unit in next, activeCastUnits do
		local _, _, _, _, _, _, _, _, _, currentCastBarID = UnitCastingInfo(unit)
		if currentCastBarID == trackedCastBarID then
			return unit
		end
		activeCastUnits[trackedCastBarID] = nil
		castCollector[trackedCastBarID] = nil
		castHandled[trackedCastBarID] = nil
	end
	activeCastStart = nil
	activeCastUnits = {}
	activeCastHandled = nil
	return nil
end

local function clearCastEntry(castBarID)
	if not castBarID then return end
	local castStart = castCollector[castBarID]
	castCollector[castBarID] = nil
	castHandled[castBarID] = nil
	activeCastUnits[castBarID] = nil
	if castStart and activeCastStart == castStart then
		if getActiveCastUnit() then
			return
		end
		mod:CancelCallback(ROTTING_SPIT_CHECK_CALLBACK_ID)
		if activeCastBarMsg then
			mod:StopCastBar(activeCastBarMsg)
			activeCastBarMsg = nil
		end
		castCollector = {}
		castHandled = {}
	end
end

local function handleBossCastStart(now, offset)
	local castStart = now - offset
	if mod:GetStage() == 2 then
		mod:EnterStage1(castStart)
		return nil
	end

	if prevRottingSpit == 0 and prevBoilingScream == 0 then
		mod:RottingSpit(offset)
		return 1263726
	end

	local spitReady = prevRottingSpit < stageStartTime - 0.5 or castStart - prevRottingSpit >= 14.8
	local screamReady = prevBoilingScream < stageStartTime - 0.5 or castStart - prevBoilingScream >= 16.8
	if spitReady and not screamReady then
		mod:RottingSpit(offset)
		return 1263726
	elseif screamReady and not spitReady then
		mod:BoilingScream(offset)
		return 1263086
	end
	return nil
end

function mod:EnterStage2()
	if self:GetStage() == 2 then return end
	self:CancelCallback(ROTTING_SPIT_CHECK_CALLBACK_ID)
	local rottingSpitText = CL.count:format(self:GetRename(1263726), rottingSpitCount)
	local boilingScreamText = CL.count:format(self:GetRename(1263086), boilingScreamCount)
	self:StopBar(rottingSpitText)
	self:StopBar(boilingScreamText)
	if activeCastBarMsg then
		self:StopCastBar(activeCastBarMsg)
		activeCastBarMsg = nil
	end
	activeCastStart = nil
	activeCastUnits = {}
	activeCastHandled = nil
	castCollector = {}
	castHandled = {}
	polledBossCastStart = nil
	polledBossCastHandled = nil
	self:SetStage(2)
	local stageText = self:GetRename("stages", 2)
	self:Message("stages", "cyan", stageText, false)
	self:PlaySound("stages", "long")
	self:CDBar("stages", {32.6, nil, 10}, self:GetRename("stages", 1), 1287664)
end

function mod:EnterStage1(castStart)
	if self:GetStage() == 1 then return end
	stageStartTime = castStart or GetTime()
	self:SetStage(1)

	local stageText = self:GetRename("stages", 1)
	self:StopBar(stageText)
	self:Message("stages", "cyan", stageText, false)
	self:PlaySound("stages", "long")
end

function mod:UNIT_TARGETABLE_CHANGED(_, unit)
	if not unit or UnitCanAttack("player", unit) then return end
	if self:GetStage() == 1 then
		self:EnterStage2()
	end
end

function mod:UNIT_SPELLCAST_START(_, unit, castGUID, _, castBarID)
	if not castBarID or castCollector[castBarID] or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

	local now = GetTime()
	if not castGUID then
		if activeCastStart and now - activeCastStart < 3.5 then
			castCollector[castBarID] = activeCastStart
			castHandled[castBarID] = activeCastHandled
			activeCastUnits[castBarID] = unit
		elseif polledBossCastStart and now - polledBossCastStart < 3.5 then
			activeCastStart = polledBossCastStart
			activeCastUnits = { [castBarID] = unit }
			activeCastHandled = polledBossCastHandled
			castCollector = { [castBarID] = polledBossCastStart }
			castHandled = { [castBarID] = polledBossCastHandled }
			polledBossCastStart = nil
			polledBossCastHandled = nil
			if not activeCastHandled then
				local remaining = 2.2 - (now - activeCastStart)
				self:ScheduleCallback(ROTTING_SPIT_CHECK_CALLBACK_ID, remaining > 0.05 and remaining or 0.05, checkRottingSpitCallback)
			end
		end
		return
	end

	if activeCastStart and now - activeCastStart < 0.8 then
		castCollector[castBarID] = activeCastStart
		castHandled[castBarID] = activeCastHandled
		activeCastUnits[castBarID] = unit
		return
	end

	if polledBossCastStart and now - polledBossCastStart < 0.8 and polledBossCastHandled then
		activeCastStart = polledBossCastStart
		activeCastUnits = { [castBarID] = unit }
		activeCastHandled = polledBossCastHandled
		castCollector = { [castBarID] = polledBossCastStart }
		castHandled = { [castBarID] = polledBossCastHandled }
		polledBossCastStart = nil
		polledBossCastHandled = nil
		return
	end
	polledBossCastStart = nil
	polledBossCastHandled = nil

	self:CancelCallback(ROTTING_SPIT_CHECK_CALLBACK_ID)
	activeCastStart = now
	activeCastUnits = { [castBarID] = unit }
	activeCastHandled = nil
	activeCastBarMsg = nil
	castCollector = { [castBarID] = now }
	castHandled = {}

	local handled = handleBossCastStart(now, 0)
	if handled then
		activeCastHandled = handled
		castHandled[castBarID] = handled
	else
		self:ScheduleCallback(ROTTING_SPIT_CHECK_CALLBACK_ID, 2.2, checkRottingSpitCallback)
	end
end

function mod:CheckRottingSpit()
	if not activeCastStart or activeCastHandled then return end
	if not getActiveCastUnit() then
		if activeCastBarMsg then
			self:StopCastBar(activeCastBarMsg)
			activeCastBarMsg = nil
		end
		castCollector = {}
		castHandled = {}
		return
	end
	activeCastHandled = 1263726
	for trackedCastBarID in next, activeCastUnits do
		castHandled[trackedCastBarID] = 1263726
	end
	local elapsed = GetTime() - activeCastStart
	self:RottingSpit(elapsed)
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local castStart = castCollector[castBarID]
	if not castStart then return end
	local handled = castHandled[castBarID] or activeCastHandled
	self:CancelCallback(ROTTING_SPIT_CHECK_CALLBACK_ID)
	activeCastStart = nil
	activeCastUnits = {}
	activeCastHandled = nil
	activeCastBarMsg = nil
	castCollector = {}
	castHandled = {}
	if handled then return end

	local castDuration = GetTime() - castStart
	if castDuration >= 2.4 then -- Rotting Spit (3.0s)
		self:RottingSpit(castDuration)
	elseif castDuration >= 1.5 then -- Boiling Scream (2.0s)
		self:BoilingScream(castDuration)
	end
end

function mod:UNIT_SPELLCAST_STOP(_, _, _, _, castBarID)
	clearCastEntry(castBarID)
end

function mod:UNIT_SPELLCAST_INTERRUPTED(_, _, _, _, _, castBarID)
	clearCastEntry(castBarID)
end

function mod:UNIT_TARGET(_, unit)
	local targetUnit = RAID_UNIT_TO_TARGET[unit]
	if not targetUnit then return end

	if UnitCanAttack("player", targetUnit) and self:UnitLevel(targetUnit) == -1 and not UnitIsDead(targetUnit) then
		polledBossUnits[targetUnit] = true
		if not self:HasCallback(RAID_TARGET_POLL_CALLBACK_ID) then
			self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
		end
	else
		polledBossUnits[targetUnit] = nil
	end
end

function mod:PollRaidTargets()
	local now = GetTime()
	if activeCastStart and getActiveCastUnit() then
		polledBossCastStart = nil
		polledBossCastHandled = nil
		if polledBossUnit and UnitCanAttack("player", polledBossUnit) and self:UnitLevel(polledBossUnit) == -1 and not UnitIsDead(polledBossUnit) then
			local _, _, _, _, _, _, _, _, _, nativeCastBarID = UnitCastingInfo(polledBossUnit)
			polledBossCastBarID = nativeCastBarID
			polledBossIgnoredCastBarID = nativeCastBarID
		end
	else
		local bossValid = polledBossUnit and UnitCanAttack("player", polledBossUnit) and self:UnitLevel(polledBossUnit) == -1 and not UnitIsDead(polledBossUnit)
		if not bossValid then
			if polledBossUnit then
				polledBossUnits[polledBossUnit] = nil
			end
			local newBossUnit = nil
			for scanUnit in next, polledBossUnits do
				if UnitCanAttack("player", scanUnit) and self:UnitLevel(scanUnit) == -1 and not UnitIsDead(scanUnit) then
					newBossUnit = scanUnit
					break
				end
				polledBossUnits[scanUnit] = nil
			end
			if newBossUnit then
				local _, _, _, _, _, _, _, _, _, newCastBarID = UnitCastingInfo(newBossUnit)
				polledBossUnit = newBossUnit
				if polledBossCastStart then
					if newCastBarID then
						polledBossCastBarID = newCastBarID
					end
				else
					polledBossCastBarID = newCastBarID
					polledBossIgnoredCastBarID = newCastBarID
				end
			else
				if polledBossCastStart and activeCastBarMsg then
					self:StopCastBar(activeCastBarMsg)
					activeCastBarMsg = nil
				end
				polledBossUnit = nil
				polledBossCastBarID = nil
				polledBossCastStart = nil
				polledBossCastHandled = nil
				polledBossIgnoredCastBarID = nil
			end
		end

		if polledBossUnit then
			local _, _, _, _, _, _, _, _, _, currentCastBarID = UnitCastingInfo(polledBossUnit)
			if currentCastBarID then
				if currentCastBarID ~= polledBossIgnoredCastBarID then
					if not polledBossCastStart then
						polledBossCastStart = now - 0.1
						polledBossCastBarID = currentCastBarID
						polledBossCastHandled = handleBossCastStart(now, 0.1)
					elseif currentCastBarID ~= polledBossCastBarID then
						polledBossCastBarID = currentCastBarID
					end
					if not polledBossCastHandled and now - polledBossCastStart >= 2.2 then
						polledBossCastHandled = 1263726
						local elapsed = now - polledBossCastStart
						self:RottingSpit(elapsed)
					end
				end
			else
				polledBossIgnoredCastBarID = nil
				if polledBossCastStart then
					local castDuration = (now - 0.1) - polledBossCastStart
					local elapsedFromStart = now - polledBossCastStart
					local wasHandled = polledBossCastHandled
					polledBossCastStart = nil
					polledBossCastBarID = nil
					polledBossCastHandled = nil
					activeCastBarMsg = nil
					if not wasHandled then
						if castDuration >= 2.4 then
							self:RottingSpit(elapsedFromStart)
						elseif castDuration >= 1.75 then
							self:BoilingScream(elapsedFromStart)
						end
					end
				end
			end
		end
	end

	if next(polledBossUnits) then
		self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
	end
end

function mod:RottingSpit(offset)
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevRottingSpit > 0 and castStart - prevRottingSpit < 10 then return end
	prevRottingSpit = castStart

	local rename = self:GetRename(1263726)
	local msg = CL.count:format(rename, rottingSpitCount)
	self:StopBar(msg)
	self:Message(1263726, "orange", msg)
	if offset < 2.5 then
		self:CastBar(1263726, 3 - offset, msg)
		activeCastBarMsg = msg
	end
	rottingSpitCount = rottingSpitCount + 1
	local nextRottingSpitText = CL.count:format(rename, rottingSpitCount)
	self:CDBar(1263726, 15.4 - offset, nextRottingSpitText)
	self:PlaySound(1263726, "alert")
end

function mod:BoilingScream(offset)
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevBoilingScream > 0 and castStart - prevBoilingScream < 10 then return end
	prevBoilingScream = castStart

	local msg = CL.count:format(self:GetRename(1263086), boilingScreamCount)
	self:StopBar(msg)
	self:Message(1263086, "red", msg)
	if offset < 1.5 then
		self:CastBar(1263086, 2 - offset, msg)
		activeCastBarMsg = msg
	end
	boilingScreamCount = boilingScreamCount + 1
	self:PlaySound(1263086, "alarm")
end
