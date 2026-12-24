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

local castCollector = {}
local castSpellIDs = {}
local activeCast = {
	start = nil,
	units = {},
	spellID = nil,
}
local activeCastBarSpellID = nil
local availableBossUnits = {}
local polledBoss = {
	unit = nil,
	castBarID = nil,
	castStart = nil,
	castSpellID = nil,
	swapStart = nil,
	ignoredCastBarID = nil,
}
local rottingSpitCount = 1
local boilingScreamCount = 1
local prevRottingSpit = 0
local prevBoilingScream = 0
local prevBoilingWater = 0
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
	[1263726] = {CL.pools, CL.cast:format(CL.pools), notes = {CL.generalNote, CL.castTimerNote}, original = {1263726, CL.cast:format(mod:SpellName(1263726))}}, -- Rotting Spit (Pools)
	[1263086] = {CL.raid_damage, CL.cast:format(CL.raid_damage), notes = {CL.generalNote, CL.castTimerNote}, original = {1263086, CL.cast:format(mod:SpellName(1263086))}}, -- Boiling Scream (Raid Damage)
	[1328846] = {CL.underyou:format(mod:SpellName(1328846)), notes = {CL.messageOnYouNote}, original = false}, -- Boiling Water
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1263738, soundOnApplied = "underyou", tip = CL.debuffUnderYouNote}, -- Rotting Spit
	{1298627, soundOnApplied = "alarm", mechanic = "snared"}, -- Reeking Miasma
	{1263129, soundOnApplied = "warning", dispel = "bleed", note = CL.tank_debuff}, -- Vicious Bite (Tank Debuff)
	{1263086, soundOnApplied = "none", tip = CL.debuffDotAfterCastNote:format(mod:SpellName(1263086))}, -- Boiling Scream
	{1328846, soundOnApplied = "underyou", tip = CL.debuffUnderYouNote}, -- Boiling Water
})

function mod:GetOptions()
	return {
		"stages",
		{1263726, "CASTBAR"}, -- Rotting Spit (Pools)
		{1263086, "CASTBAR"}, -- Boiling Scream (Raid Damage)
		1328846, -- Boiling Water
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
	availableBossUnits = {}
	local targetList, count = mod:GetGroupTargetList()
	for i = 1, count do
		local scanUnit = targetList[i]
		if UnitCanAttack("player", scanUnit) and mod:UnitLevel(scanUnit) == -1 and not UnitIsDead(scanUnit) then
			availableBossUnits[scanUnit] = true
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
	castSpellIDs = {}
	activeCast = { units = {} }
	activeCastBarSpellID = nil
	availableBossUnits = {}
	polledBoss = {}
	rottingSpitCount = 1
	boilingScreamCount = 1
	prevRottingSpit = 0
	prevBoilingScream = 0
	prevBoilingWater = 0
	stageStartTime = GetTime()
	self:SetStage(1)

	self:CDBar(1263726, 7.6, CL.count:format(self:GetRename(1263726), rottingSpitCount)) -- Rotting Spit
	self:CDBar(1263086, 11.2, CL.count:format(self:GetRename(1263086), boilingScreamCount)) -- Boiling Scream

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
	for trackedCastBarID, unit in next, activeCast.units do
		if mod:UnitCastBarID(unit) == trackedCastBarID then
			return unit
		end
		activeCast.units[trackedCastBarID] = nil
		castCollector[trackedCastBarID] = nil
		castSpellIDs[trackedCastBarID] = nil
	end
	activeCast = { units = {} }
	return nil
end

local function clearCastEntry(castBarID)
	if not castBarID then return end
	local castStart = castCollector[castBarID]
	castCollector[castBarID] = nil
	castSpellIDs[castBarID] = nil
	activeCast.units[castBarID] = nil
	if castStart and activeCast.start == castStart then
		if getActiveCastUnit() then
			return
		end
		mod:CancelCallback(ROTTING_SPIT_CHECK_CALLBACK_ID)
		if activeCastBarSpellID then
			mod:StopCastBar(activeCastBarSpellID, 2)
			activeCastBarSpellID = nil
		end
		castCollector = {}
		castSpellIDs = {}
	end
end

local function onBossCastStart(now, offset)
	local castStart = now - offset
	if mod:GetStage() == 2 then
		mod:EnterStage1(castStart)
		return nil
	end

	if prevRottingSpit == 0 and prevBoilingScream == 0 then
		mod:RottingSpit(offset)
		return 1263726
	end

	local isRottingSpitReady = prevRottingSpit < stageStartTime - 0.5 or castStart - prevRottingSpit >= 14.8
	local isBoilingScreamReady = prevBoilingScream < stageStartTime - 0.5 or castStart - prevBoilingScream >= 16.8
	if isRottingSpitReady and not isBoilingScreamReady then
		mod:RottingSpit(offset)
		return 1263726
	elseif isBoilingScreamReady and not isRottingSpitReady then
		mod:BoilingScream(offset)
		return 1263086
	end
	return nil
end

function mod:EnterStage2()
	if self:GetStage() == 2 then return end
	self:CancelCallback(ROTTING_SPIT_CHECK_CALLBACK_ID)
	self:StopBar(CL.count:format(self:GetRename(1263726), rottingSpitCount))
	self:StopBar(CL.count:format(self:GetRename(1263086), boilingScreamCount))
	if activeCastBarSpellID then
		self:StopCastBar(activeCastBarSpellID, 2)
		activeCastBarSpellID = nil
	end
	activeCast = { units = {} }
	castCollector = {}
	castSpellIDs = {}
	polledBoss.castStart = nil
	polledBoss.castSpellID = nil
	polledBoss.swapStart = nil
	self:SetStage(2)
	self:Message("stages", "cyan", self:GetRename("stages", 2), false)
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
	if not unit or UnitCanAttack("player", unit) or self:UnitLevel(unit) ~= -1 then return end
	if self:GetStage() == 1 then
		self:EnterStage2()
	end
end

local function resumePolledCast(castBarID, unit, now)
	activeCast = {
		start = polledBoss.castStart,
		units = { [castBarID] = unit },
		spellID = polledBoss.castSpellID,
	}
	castCollector = { [castBarID] = polledBoss.castStart }
	castSpellIDs = { [castBarID] = polledBoss.castSpellID }
	polledBoss.ignoredCastBarID = polledBoss.castBarID
	polledBoss.castStart = nil
	polledBoss.castSpellID = nil
	polledBoss.swapStart = nil
	if not activeCast.spellID then
		local remainingSeconds = 2.2 - (now - activeCast.start)
		mod:ScheduleCallback(ROTTING_SPIT_CHECK_CALLBACK_ID, remainingSeconds > 0.05 and remainingSeconds or 0.05, checkRottingSpitCallback)
	end
end

function mod:UNIT_SPELLCAST_START(_, unit, castGUID, _, castBarID)
	if not castBarID or castCollector[castBarID] or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

	local now = GetTime()
	if not castGUID then
		if activeCast.start and now - activeCast.start < 3.5 then
			castCollector[castBarID] = activeCast.start
			castSpellIDs[castBarID] = activeCast.spellID
			activeCast.units[castBarID] = unit
		elseif polledBoss.castStart and now - polledBoss.castStart < 3.5 then
			resumePolledCast(castBarID, unit, now)
		end
		return
	end

	if activeCast.start and now - activeCast.start < 0.8 then
		castCollector[castBarID] = activeCast.start
		castSpellIDs[castBarID] = activeCast.spellID
		activeCast.units[castBarID] = unit
		return
	end

	if polledBoss.castStart and now - polledBoss.castStart < 0.8 and polledBoss.castSpellID then
		resumePolledCast(castBarID, unit, now)
		return
	end
	polledBoss.castStart = nil
	polledBoss.castSpellID = nil
	polledBoss.swapStart = nil

	self:CancelCallback(ROTTING_SPIT_CHECK_CALLBACK_ID)
	activeCast = {
		start = now,
		units = { [castBarID] = unit },
	}
	activeCastBarSpellID = nil
	castCollector = { [castBarID] = now }
	castSpellIDs = {}

	local castSpellID = onBossCastStart(now, 0)
	if castSpellID then
		activeCast.spellID = castSpellID
		castSpellIDs[castBarID] = castSpellID
	else
		self:ScheduleCallback(ROTTING_SPIT_CHECK_CALLBACK_ID, 2.2, checkRottingSpitCallback)
	end
end

function mod:CheckRottingSpit()
	if not activeCast.start or activeCast.spellID then return end
	if not getActiveCastUnit() then
		castCollector = {}
		castSpellIDs = {}
		return
	end
	activeCast.spellID = 1263726
	for trackedCastBarID in next, activeCast.units do
		castSpellIDs[trackedCastBarID] = 1263726
	end
	local elapsed = GetTime() - activeCast.start
	self:RottingSpit(elapsed)
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, spellID, castBarID)
	if unit == "player" then
		if spellID == 1328846 then
			local now = GetTime()
			if now - prevBoilingWater > 2 then
				prevBoilingWater = now
				self:PersonalMessage(1328846, false)
			end
		end
		return
	end
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local castStart = castCollector[castBarID]
	if not castStart then return end
	local castSpellID = castSpellIDs[castBarID] or activeCast.spellID
	self:CancelCallback(ROTTING_SPIT_CHECK_CALLBACK_ID)
	activeCast = { units = {} }
	activeCastBarSpellID = nil
	castCollector = {}
	castSpellIDs = {}
	if castSpellID then return end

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
	local targetUnit = self:GetGroupUnitTarget(unit)
	if not targetUnit then return end

	if UnitCanAttack("player", targetUnit) and self:UnitLevel(targetUnit) == -1 and not UnitIsDead(targetUnit) then
		availableBossUnits[targetUnit] = true
		if not self:HasCallback(RAID_TARGET_POLL_CALLBACK_ID) then
			self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
		end
	else
		availableBossUnits[targetUnit] = nil
	end
end

function mod:PollRaidTargets()
	local now = GetTime()
	if activeCast.start and getActiveCastUnit() then
		polledBoss.castStart = nil
		polledBoss.castSpellID = nil
		polledBoss.swapStart = nil
		if polledBoss.unit and UnitCanAttack("player", polledBoss.unit) and self:UnitLevel(polledBoss.unit) == -1 and not UnitIsDead(polledBoss.unit) then
			local activeCastBarID = self:UnitCastBarID(polledBoss.unit)
			polledBoss.castBarID = activeCastBarID
			polledBoss.ignoredCastBarID = activeCastBarID
		end
	else
		local isPolledBossValid = polledBoss.unit and UnitCanAttack("player", polledBoss.unit) and self:UnitLevel(polledBoss.unit) == -1 and not UnitIsDead(polledBoss.unit)
		if not isPolledBossValid then
			if polledBoss.unit then
				availableBossUnits[polledBoss.unit] = nil
			end
			local newBossUnit = nil
			for scanUnit in next, availableBossUnits do
				if UnitCanAttack("player", scanUnit) and self:UnitLevel(scanUnit) == -1 and not UnitIsDead(scanUnit) then
					newBossUnit = scanUnit
					break
				end
				availableBossUnits[scanUnit] = nil
			end
			if newBossUnit then
				local newCastBarID = self:UnitCastBarID(newBossUnit)
				polledBoss.unit = newBossUnit
				if polledBoss.castStart then
					if newCastBarID then
						polledBoss.castBarID = newCastBarID
					end
				else
					polledBoss.castBarID = newCastBarID
					polledBoss.ignoredCastBarID = newCastBarID
				end
			else
				if polledBoss.castStart then
					activeCastBarSpellID = nil
				end
				polledBoss = {}
			end
		end

		if polledBoss.unit then
			local currentCastBarID = self:UnitCastBarID(polledBoss.unit)
			if currentCastBarID then
				if currentCastBarID ~= polledBoss.ignoredCastBarID then
					if not polledBoss.castStart then
						polledBoss.castStart = now - 0.1
						polledBoss.castBarID = currentCastBarID
						polledBoss.swapStart = nil
						polledBoss.castSpellID = onBossCastStart(now, 0.1)
					elseif currentCastBarID ~= polledBoss.castBarID then
						polledBoss.castBarID = currentCastBarID
						local minSwapElapsed = polledBoss.castSpellID == 1263726 and 2.7 or 1.7
						if now - polledBoss.castStart >= minSwapElapsed and not polledBoss.swapStart then
							polledBoss.swapStart = now - 0.1
						end
					end
					if polledBoss.swapStart then
						local confirmElapsed = polledBoss.castSpellID == 1263086 and 2.25 or 3.25
						if now - polledBoss.castStart >= confirmElapsed then
							if not polledBoss.castSpellID then
								self:BoilingScream(now - polledBoss.castStart)
							end
							polledBoss.castStart = polledBoss.swapStart
							polledBoss.swapStart = nil
							activeCastBarSpellID = nil
							polledBoss.castSpellID = onBossCastStart(now, now - polledBoss.castStart)
						end
					elseif not polledBoss.castSpellID and now - polledBoss.castStart >= 2.2 then
						polledBoss.castSpellID = 1263726
						local elapsed = now - polledBoss.castStart
						self:RottingSpit(elapsed)
					end
				end
			else
				polledBoss.ignoredCastBarID = nil
				if polledBoss.castStart then
					local castDuration = (now - 0.1) - polledBoss.castStart
					local elapsedFromStart = now - polledBoss.castStart
					local castSpellID = polledBoss.castSpellID
					polledBoss.castStart = nil
					polledBoss.castBarID = nil
					polledBoss.castSpellID = nil
					polledBoss.swapStart = nil
					activeCastBarSpellID = nil
					if not castSpellID then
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

	if next(availableBossUnits) then
		self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
	end
end

function mod:RottingSpit(offset) -- Pools
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevRottingSpit > 0 and castStart - prevRottingSpit < 10 then return end
	prevRottingSpit = castStart

	local text = CL.count:format(self:GetRename(1263726), rottingSpitCount)
	self:StopBar(text)
	self:Message(1263726, "orange", text)
	if offset < 2.5 then
		self:CastBar(1263726, 3 - offset, 2)
		activeCastBarSpellID = 1263726
	end
	rottingSpitCount = rottingSpitCount + 1
	self:CDBar(1263726, 15.4 - offset, CL.count:format(self:GetRename(1263726), rottingSpitCount))
	self:PlaySound(1263726, "alert")
end

function mod:BoilingScream(offset) -- Raid Damage
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevBoilingScream > 0 and castStart - prevBoilingScream < 10 then return end
	prevBoilingScream = castStart

	local text = CL.count:format(self:GetRename(1263086), boilingScreamCount)
	self:StopBar(text)
	self:Message(1263086, "red", text)
	if offset < 1.5 then
		self:CastBar(1263086, 2 - offset, 2)
		activeCastBarSpellID = 1263086
	end
	boilingScreamCount = boilingScreamCount + 1
	self:PlaySound(1263086, "alarm")
end
