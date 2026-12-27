--------------------------------------------------------------------------------
-- Module Declaration
--

local mod, CL = BigWigs:NewBoss("Kathris the Haunted", 2981)
if not mod then return end
mod:RegisterEnableMob(250077) -- Kathris
mod:SetEncounterID(3346)
mod:SetAllowWin(true)

--------------------------------------------------------------------------------
-- Locals
--

local BOSS_CAST_CHECK_CALLBACK_ID = 1
local RAID_TARGET_POLL_CALLBACK_ID = 2

local castCollector = {}
local castSpellIDs = {}
local activeCast = {
	start = nil,
	units = {},
	spellID = nil,
	hasTarget = false,
}
local activeCastBarSpellID = nil
local activeChannelCastBarIDs = {}
local isHauntCastBarActive = false
local availableBossUnits = {}
local polledBoss = {
	unit = nil,
	castBarID = nil,
	castStart = nil,
	castSpellID = nil,
	castHasTarget = false,
	ignoredCastBarID = nil,
	swapStart = nil,
	channelStart = nil,
}
local encounterStartTime = 0
local shroudingBoltCount = 1
local shriekCount = 1
local hauntCount = 1
local soulTetherCount = 1
local prevShroudingBolt = 0
local prevShriek = 0
local prevShriekEnd = 0
local prevHaunt = 0
local prevSoulTether = 0
local soulTetherEndTime = 0
local nextShroudingBoltTime = 0
local nextShriekTime = 0
local isInSoulTether = false
local lastKathrisEvent = nil

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "Kathris the Haunted",
})
mod.displayName = L.bossName

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	[1269404] = {CL.tank_hit, CL.cast:format(CL.tank_hit), notes = {CL.generalNote, CL.castTimerNote}, original = {1269404, CL.cast:format(mod:SpellName(1269404))}}, -- Shrouding Bolt (Tank Hit)
	[1269546] = {CL.kick, CL.cast:format(CL.kick), notes = {CL.generalNote, CL.castTimerNote}, original = {1269546, CL.cast:format(mod:SpellName(1269546))}}, -- Shriek (Kick)
	[1269872] = {1269872, CL.cast:format(mod:SpellName(1269872)), notes = {CL.generalNote, CL.castTimerNote}, original = false}, -- Haunt
	[1270498] = {1270498, CL.cast:format(mod:SpellName(1270498)), notes = {CL.generalNote, CL.castTimerNote}, original = false}, -- Soul Tether
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1269555, 1286298, 1286299, soundOnApplied = "warning"}, -- Soul Rip
	{1269557, soundOnApplied = "none", mechanic = "stunned", tip = CL.postDebuffNote:format(mod:SpellName(1269555))}, -- Fractured Soul
	{1289433, soundOnApplied = "underyou", note = CL.pools, tip = CL.debuffUnderYouNote}, -- Shadow Vent (Pools)
	{1289435, soundOnApplied = "alarm", dispel = "curse", note = CL.curse}, -- Tortured Mind (Curse)
	{1289434, soundOnApplied = "alarm", mechanic = "charmed", note = CL.mind_control, tip = CL.postDebuffNote:format(mod:SpellName(1289435))}, -- Cause Insanity (Mind Control)
	{1294620, soundOnApplied = "alarm", mechanic = "fleeing"}, -- Aura of Fear
	{1269404, soundOnApplied = "warning", note = CL.tank_debuff, tip = CL.debuffTankAfterCastNote:format(mod:SpellName(1269404))}, -- Shrouding Bolt (Tank Debuff)
	{1269546, soundOnApplied = "none", mechanic = "silenced", note = CL.silence, tip = CL.debuffFailureInterruptNote:format(mod:SpellName(1269546))}, -- Shriek (Silence)
	{1270427, soundOnApplied = "none", soundOnAppliedDose = "none"}, -- Malady
})

function mod:GetOptions()
	return {
		{1269404, "TANK_HEALER", "CASTBAR"}, -- Shrouding Bolt (Tank Hit)
		{1269546, "CASTBAR"}, -- Shriek (Kick)
		{1269872, "CASTBAR"}, -- Haunt
		{1270498, "CASTBAR"}, -- Soul Tether
	}
end

--------------------------------------------------------------------------------
-- Initialization
--

local function pollRaidTargetsCallback()
	mod:PollRaidTargets()
end

local function checkBossCastCallback()
	mod:CheckBossCast()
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
	activeCast = { units = {}, hasTarget = false }
	activeCastBarSpellID = nil
	activeChannelCastBarIDs = {}
	isHauntCastBarActive = false
	availableBossUnits = {}
	polledBoss = {}
	encounterStartTime = GetTime()
	shroudingBoltCount = 1
	shriekCount = 1
	hauntCount = 1
	soulTetherCount = 1
	prevShroudingBolt = 0
	prevShriek = 0
	prevShriekEnd = 0
	prevHaunt = 0
	prevSoulTether = 0
	soulTetherEndTime = 0
	nextShroudingBoltTime = encounterStartTime + 4.2
	nextShriekTime = encounterStartTime + 5.2
	isInSoulTether = false
	lastKathrisEvent = nil

	self:CDBar(1269404, {4.2, nil, 10}, CL.count:format(self:GetRename(1269404), shroudingBoltCount)) -- Shrouding Bolt
	self:CDBar(1269546, {5.2, nil, 10}, CL.count:format(self:GetRename(1269546), shriekCount)) -- Shriek
	self:CDBar(1269872, {20.0, nil, 10}, CL.count:format(self:GetRename(1269872), hauntCount)) -- Haunt

	scanRaidTargets()

	self:RegisterEvent("UNIT_SPELLCAST_START")
	self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	self:RegisterEvent("UNIT_SPELLCAST_STOP")
	self:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED")
	self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_START")
	self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_STOP")
	self:RegisterEvent("CHAT_MSG_MONSTER_YELL")
	self:RegisterEvent("UNIT_TARGET")
end

--------------------------------------------------------------------------------
-- Event Handlers
--

local function getActiveCastUnit(keepCastStart)
	for trackedCastBarID, unit in next, activeCast.units do
		if mod:UnitCastBarID(unit) == trackedCastBarID then
			return unit
		end
		activeCast.units[trackedCastBarID] = nil
		castCollector[trackedCastBarID] = nil
		castSpellIDs[trackedCastBarID] = nil
	end
	if keepCastStart then
		activeCast.units = {}
	else
		activeCast = { units = {}, hasTarget = false }
	end
	return nil
end

local function clearCastEntry(castBarID, keepCastStart)
	if not castBarID then return end
	local castStart = castCollector[castBarID]
	castCollector[castBarID] = nil
	castSpellIDs[castBarID] = nil
	activeCast.units[castBarID] = nil
	if castStart and activeCast.start == castStart then
		if getActiveCastUnit(keepCastStart) then
			return
		end
		mod:CancelCallback(BOSS_CAST_CHECK_CALLBACK_ID)
		if activeCastBarSpellID then
			mod:StopCastBar(activeCastBarSpellID, 2)
			activeCastBarSpellID = nil
		end
		castCollector = {}
		castSpellIDs = {}
	end
end

local function clearTrackedCastState(stopCastBar)
	mod:CancelCallback(BOSS_CAST_CHECK_CALLBACK_ID)
	if activeCastBarSpellID then
		if stopCastBar then
			mod:StopCastBar(activeCastBarSpellID, 2)
		end
		activeCastBarSpellID = nil
	end
	activeCast = { units = {}, hasTarget = false }
	castCollector = {}
	castSpellIDs = {}
	polledBoss.castStart = nil
	polledBoss.castSpellID = nil
	polledBoss.castHasTarget = false
	polledBoss.swapStart = nil
	polledBoss.channelStart = nil
end

local function extendShroudingBoltBar(minRemaining, now)
	if nextShroudingBoltTime > 0 and minRemaining > 0 and nextShroudingBoltTime - now < minRemaining then
		nextShroudingBoltTime = now + minRemaining
		mod:CDBar(1269404, {minRemaining, 21.5, 14}, CL.count:format(mod:GetRename(1269404), shroudingBoltCount))
	end
end

local function extendShriekBar(minRemaining, now)
	if nextShriekTime > 0 and minRemaining > 0 and nextShriekTime - now < minRemaining then
		nextShriekTime = now + minRemaining
		mod:CDBar(1269546, {minRemaining, 15.5, 10}, CL.count:format(mod:GetRename(1269546), shriekCount))
	end
end

local function refreshShriekCooldown(endTime)
	if prevShriekEnd > 0 and endTime - prevShriekEnd < 2 then return end
	prevShriekEnd = endTime
	local now = GetTime()
	local remaining = 15.0 - (now - endTime)
	if remaining > 0 then
		nextShriekTime = now + remaining
		mod:CDBar(1269546, {remaining, 15.5, 10}, CL.count:format(mod:GetRename(1269546), shriekCount))
	end
end

local function isSoulTetherPossible(castStart, hasTarget)
	return not hasTarget and soulTetherCount <= 3 and castStart - encounterStartTime >= 28 and (prevSoulTether == 0 or castStart - prevSoulTether >= 35)
end

local function onBossCastStart(now, offset, unit, hasTarget)
	local castStart = now - offset
	if isInSoulTether then
		if prevSoulTether > 0 and now - prevSoulTether >= 32.5 then
			mod:SoulTetherOver()
		else
			return nil
		end
	end

	if UnitSpellTargetName(unit) then
		mod:ShroudingBolt(offset, unit)
		return 1269404
	end

	if isSoulTetherPossible(castStart, hasTarget) then
		return nil
	end

	local isHauntReady = (prevHaunt == 0 and castStart - encounterStartTime >= 19.8) or (prevHaunt > 0 and castStart - prevHaunt >= 41.5)
	local isShriekReady = prevShriek == 0 or (prevShriekEnd > 0 and castStart - prevShriekEnd >= 14.8) or (prevShriekEnd == 0 and castStart - prevShriek >= 15.0)
	if isShriekReady and not isHauntReady then
		mod:Shriek(offset)
		return 1269546
	elseif isHauntReady and not isShriekReady then
		mod:Haunt(offset, false)
		return 1269872
	elseif isShriekReady and isHauntReady then
		local sinceSoulTetherEnd = soulTetherEndTime > 0 and (castStart - soulTetherEndTime) or nil
		if lastKathrisEvent == "soul_tether" and sinceSoulTetherEnd and sinceSoulTetherEnd < 0.15 then
			mod:Shriek(offset)
			return 1269546
		elseif (lastKathrisEvent == "soul_tether" and sinceSoulTetherEnd and sinceSoulTetherEnd >= 0.85) or not sinceSoulTetherEnd or sinceSoulTetherEnd >= 15.0 then
			mod:Haunt(offset, false)
			return 1269872
		end
	end
	return nil
end

function mod:CHAT_MSG_MONSTER_YELL()
	if isInSoulTether or soulTetherCount > 3 then return end

	local now = GetTime()
	if now - encounterStartTime < 28 or (prevSoulTether > 0 and now - prevSoulTether < 35) then return end

	if activeCast.start then
		if not activeCast.spellID and not activeCast.hasTarget then
			local castElapsed = now - activeCast.start
			if castElapsed >= 0 and castElapsed < 0.6 then
				self:CancelCallback(BOSS_CAST_CHECK_CALLBACK_ID)
				activeCast.spellID = 1270498
				for trackedCastBarID in next, activeCast.units do
					castSpellIDs[trackedCastBarID] = 1270498
				end
				self:SoulTether(castElapsed)
			end
		end
		return
	end

	if polledBoss.castStart then
		if not polledBoss.castSpellID and not polledBoss.castHasTarget then
			local castElapsed = now - polledBoss.castStart
			if castElapsed >= 0 and castElapsed < 0.8 then
				polledBoss.castSpellID = 1270498
				polledBoss.swapStart = nil
				self:SoulTether(castElapsed)
			end
		end
		return
	end

	if polledBoss.unit and UnitCanAttack("player", polledBoss.unit) and self:UnitLevel(polledBoss.unit) == -1 and not UnitIsDead(polledBoss.unit) then
		local currentCastBarID = self:UnitCastBarID(polledBoss.unit)
		if currentCastBarID and currentCastBarID ~= polledBoss.ignoredCastBarID and not UnitExists(polledBoss.unit .. "target") and not UnitSpellTargetName(polledBoss.unit) then
			polledBoss.castStart = now - 0.08
			polledBoss.castBarID = currentCastBarID
			polledBoss.castSpellID = 1270498
			polledBoss.castHasTarget = false
			polledBoss.swapStart = nil
			self:SoulTether(0.08)
		end
	end
end

function mod:UNIT_SPELLCAST_CHANNEL_START(_, unit, _, _, castBarID)
	if not castBarID or activeChannelCastBarIDs[castBarID] or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

	local now = GetTime()
	if isInSoulTether then
		activeChannelCastBarIDs[castBarID] = true
		return
	end

	local castStart = activeCast.start
	local castSpellID = activeCast.spellID
	local hadTarget = activeCast.hasTarget
	if not castStart and polledBoss.castStart then
		castStart = polledBoss.castStart
		castSpellID = polledBoss.castSpellID
		hadTarget = polledBoss.castHasTarget
	end

	if not castStart then
		if prevHaunt > 0 and now - prevHaunt < 8 then
			activeChannelCastBarIDs[castBarID] = true
		end
		return
	end

	local castDuration = now - castStart
	if castSpellID == 1269872 then
		clearTrackedCastState(false)
		activeChannelCastBarIDs = { [castBarID] = true }
		if isHauntCastBarActive then
			self:CastBar(1269872, 5, 2)
		end
		return
	elseif castDuration >= 2.5 and castDuration < 3.6 and isSoulTetherPossible(castStart, hadTarget) then
		clearTrackedCastState(true)
		activeChannelCastBarIDs = { [castBarID] = true }
		self:SoulTether(castDuration)
	elseif not castSpellID and castDuration >= 1.15 and castDuration < 2.2 and (hadTarget or (prevSoulTether > 0 and now - prevSoulTether <= 36)) and (prevHaunt == 0 or castStart - prevHaunt >= 41.0) then
		clearTrackedCastState(true)
		activeChannelCastBarIDs = { [castBarID] = true }
		self:Haunt(castDuration, true)
	elseif prevHaunt > 0 and now - prevHaunt < 8 then
		activeChannelCastBarIDs[castBarID] = true
	end
end

function mod:UNIT_SPELLCAST_CHANNEL_STOP(_, unit, _, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

	local now = GetTime()
	if isInSoulTether then
		if now - prevSoulTether >= 30 then
			self:SoulTetherOver()
		end
	elseif activeChannelCastBarIDs[castBarID] then
		activeChannelCastBarIDs = {}
		polledBoss.channelStart = nil
		if isHauntCastBarActive then
			self:StopCastBar(1269872, 2)
			isHauntCastBarActive = false
		end
	end
end

local function resumePolledCast(castBarID, unit, now)
	activeCast = {
		start = polledBoss.castStart,
		units = { [castBarID] = unit },
		spellID = polledBoss.castSpellID,
		hasTarget = polledBoss.castHasTarget,
	}
	castCollector = { [castBarID] = polledBoss.castStart }
	castSpellIDs = { [castBarID] = polledBoss.castSpellID }
	polledBoss.ignoredCastBarID = polledBoss.castBarID
	polledBoss.castStart = nil
	polledBoss.castSpellID = nil
	polledBoss.castHasTarget = false
	polledBoss.swapStart = nil
	if not activeCast.spellID and not isInSoulTether then
		local targetDelay = isSoulTetherPossible(activeCast.start, activeCast.hasTarget) and 2.2 or 1.65
		local remaining = targetDelay - (now - activeCast.start)
		mod:ScheduleCallback(BOSS_CAST_CHECK_CALLBACK_ID, remaining > 0.05 and remaining or 0.05, checkBossCastCallback)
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
	polledBoss.castHasTarget = false
	polledBoss.swapStart = nil

	self:CancelCallback(BOSS_CAST_CHECK_CALLBACK_ID)
	if activeCastBarSpellID then
		self:StopCastBar(activeCastBarSpellID, 2)
		activeCastBarSpellID = nil
	end
	local hasTarget = UnitExists(unit .. "target") and true or false
	activeCast = {
		start = now,
		units = { [castBarID] = unit },
		hasTarget = hasTarget,
	}
	castCollector = { [castBarID] = now }
	castSpellIDs = {}

	local castSpellID = onBossCastStart(now, 0, unit, hasTarget)
	if castSpellID then
		activeCast.spellID = castSpellID
		castSpellIDs[castBarID] = castSpellID
	elseif not isInSoulTether then
		local delay = isSoulTetherPossible(now, hasTarget) and 2.2 or 1.65
		self:ScheduleCallback(BOSS_CAST_CHECK_CALLBACK_ID, delay, checkBossCastCallback)
	end
end

function mod:CheckBossCast()
	if isInSoulTether or not activeCast.start or activeCast.spellID then return end
	if not getActiveCastUnit(false) then
		castCollector = {}
		castSpellIDs = {}
		return
	end

	local now = GetTime()
	local elapsed = now - activeCast.start
	if isSoulTetherPossible(activeCast.start, activeCast.hasTarget) then
		if elapsed >= 2.1 then
			activeCast.spellID = 1270498
			for trackedCastBarID in next, activeCast.units do
				castSpellIDs[trackedCastBarID] = 1270498
			end
			self:SoulTether(elapsed)
		end
	else
		activeCast.spellID = 1269546
		for trackedCastBarID in next, activeCast.units do
			castSpellIDs[trackedCastBarID] = 1269546
		end
		self:Shriek(elapsed)
	end
end

function mod:UNIT_SPELLCAST_INTERRUPTED(_, unit, _, _, interruptedBy, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local castStart = castCollector[castBarID]
	if not castStart then return end
	local castSpellID = castSpellIDs[castBarID] or activeCast.spellID
	if interruptedBy and castSpellID == 1269546 then
		local now = GetTime()
		refreshShriekCooldown(now)
		if activeCastBarSpellID then
			self:StopCastBar(1269546, 2)
			activeCastBarSpellID = nil
			self:Message(1269546, "red", CL.interrupted:format(CL.count:format(self:GetRename(1269546), shriekCount - 1)))
		end
	end
	clearCastEntry(castBarID, false)
	if castSpellID or not interruptedBy or isInSoulTether then return end

	local castDuration = GetTime() - castStart
	if castDuration < 2.4 and (prevShriek == 0 or castStart - prevShriek >= 14.0) then
		self:Shriek(castDuration, true)
	end
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local castStart = castCollector[castBarID]
	if not castStart then return end
	local castSpellID = castSpellIDs[castBarID] or activeCast.spellID
	local now = GetTime()
	self:CancelCallback(BOSS_CAST_CHECK_CALLBACK_ID)
	activeCast = { units = {}, hasTarget = false }
	activeCastBarSpellID = nil
	castCollector = {}
	castSpellIDs = {}
	if castSpellID == 1269546 and not isInSoulTether then
		refreshShriekCooldown(now)
	end
	if castSpellID or isInSoulTether then return end

	local castDuration = now - castStart
	if castDuration >= 1.75 and castDuration < 2.4 then -- Shriek (2.0s)
		if prevShriek == 0 or castStart - prevShriek >= 14.0 then
			self:Shriek(castDuration, false, true)
		end
	elseif castDuration >= 1.15 and castDuration < 1.75 then -- Shrouding Bolt (1.5s)
		if prevShroudingBolt == 0 or castStart - prevShroudingBolt >= 2.0 then
			self:ShroudingBolt(castDuration, unit)
		end
	end
end

function mod:UNIT_SPELLCAST_STOP(_, _, _, _, castBarID)
	clearCastEntry(castBarID, true)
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
	if activeCast.start and getActiveCastUnit(true) then
		polledBoss.castStart = nil
		polledBoss.castSpellID = nil
		polledBoss.castHasTarget = false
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
			local currentChannelBarID = self:UnitChannelBarID(polledBoss.unit)
			if currentCastBarID then
				if currentCastBarID ~= polledBoss.ignoredCastBarID then
					if not polledBoss.castStart then
						polledBoss.castStart = now - 0.1
						polledBoss.castBarID = currentCastBarID
						polledBoss.swapStart = nil
						polledBoss.castHasTarget = UnitExists(polledBoss.unit .. "target") and true or false
						polledBoss.castSpellID = onBossCastStart(now, 0.1, polledBoss.unit, polledBoss.castHasTarget)
					elseif currentCastBarID ~= polledBoss.castBarID then
						local minSwapElapsed = nil
						if polledBoss.castSpellID == 1269404 or not polledBoss.castSpellID then
							minSwapElapsed = 1.2
						elseif polledBoss.castSpellID == 1269546 then
							minSwapElapsed = 1.7
						end
						if minSwapElapsed and now - polledBoss.castStart >= minSwapElapsed and not polledBoss.swapStart then
							polledBoss.swapStart = now - 0.1
						end
						polledBoss.castBarID = currentCastBarID
					end
					if polledBoss.swapStart then
						local confirmElapsed = 2.25
						if polledBoss.castSpellID == 1269404 then
							confirmElapsed = 1.75
						elseif not polledBoss.castSpellID and isSoulTetherPossible(polledBoss.castStart, polledBoss.castHasTarget) then
							confirmElapsed = 3.25
						end
						if now - polledBoss.castStart >= confirmElapsed then
							if activeCastBarSpellID then
								self:StopCastBar(activeCastBarSpellID, 2)
								activeCastBarSpellID = nil
							end
							if polledBoss.castSpellID == 1269546 and not isInSoulTether then
								refreshShriekCooldown(polledBoss.swapStart)
							elseif not polledBoss.castSpellID and not isInSoulTether then
								local prevCastDuration = polledBoss.swapStart - polledBoss.castStart
								if prevCastDuration >= 1.75 and prevCastDuration < 2.4 and (prevShriek == 0 or polledBoss.castStart - prevShriek >= 14.0) then
									self:Shriek(now - polledBoss.castStart, false, true)
								end
							end
							local newStart = polledBoss.swapStart
							local newOffset = now - newStart
							polledBoss.castStart = newStart
							polledBoss.swapStart = nil
							polledBoss.castHasTarget = UnitExists(polledBoss.unit .. "target") and true or false
							polledBoss.castSpellID = onBossCastStart(now, newOffset, polledBoss.unit, polledBoss.castHasTarget)
						end
					end
					if not polledBoss.castSpellID and not isInSoulTether then
						local elapsed = now - polledBoss.castStart
						if isSoulTetherPossible(polledBoss.castStart, polledBoss.castHasTarget) then
							if elapsed >= 2.2 then
								polledBoss.castSpellID = 1270498
								self:SoulTether(elapsed)
							end
						elseif elapsed >= 1.65 then
							polledBoss.castSpellID = 1269546
							self:Shriek(elapsed)
						end
					end
				end
			else
				polledBoss.ignoredCastBarID = nil
				if polledBoss.castStart then
					local castDuration = (now - 0.1) - polledBoss.castStart
					local elapsedFromStart = now - polledBoss.castStart
					local castSpellID = polledBoss.castSpellID
					local hadTarget = polledBoss.castHasTarget
					local savedCastStart = polledBoss.castStart
					polledBoss.castStart = nil
					polledBoss.castBarID = nil
					polledBoss.castSpellID = nil
					polledBoss.castHasTarget = false
					polledBoss.swapStart = nil
					if activeCastBarSpellID then
						self:StopCastBar(activeCastBarSpellID, 2)
						activeCastBarSpellID = nil
					end
					if currentChannelBarID then
						polledBoss.channelStart = now
						if castSpellID == 1269872 then
							if isHauntCastBarActive then
								self:CastBar(1269872, 5, 2)
							end
						elseif not castSpellID and not isInSoulTether then
							if castDuration >= 2.5 and castDuration < 3.6 and isSoulTetherPossible(savedCastStart, hadTarget) then
								self:SoulTether(elapsedFromStart)
							elseif castDuration >= 1.15 and castDuration < 2.2 and (hadTarget or (prevSoulTether > 0 and now - prevSoulTether <= 36)) and (prevHaunt == 0 or savedCastStart - prevHaunt >= 41.0) then
								self:Haunt(elapsedFromStart, true)
							end
						end
					elseif castSpellID == 1269546 and not isInSoulTether then
						refreshShriekCooldown(now - 0.1)
					elseif not castSpellID and not isInSoulTether and castDuration >= 1.75 and castDuration < 2.4 then
						if prevShriek == 0 or savedCastStart - prevShriek >= 14.0 then
							self:Shriek(elapsedFromStart, false, true)
						end
					end
				end
			end

			if currentChannelBarID then
				if not polledBoss.channelStart and isInSoulTether then
					polledBoss.channelStart = now
				end
			elseif polledBoss.channelStart then
				polledBoss.channelStart = nil
				if isInSoulTether then
					if now - prevSoulTether >= 30 then
						self:SoulTetherOver()
					end
				elseif isHauntCastBarActive then
					self:StopCastBar(1269872, 2)
					isHauntCastBarActive = false
				end
			end
		end
	end

	if next(availableBossUnits) then
		self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
	end
end

function mod:ShroudingBolt(offset, unit) -- Tank Hit
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevShroudingBolt > 0 and castStart - prevShroudingBolt < 2 then return end
	prevShroudingBolt = castStart
	lastKathrisEvent = "shrouding_bolt"

	local text = CL.count:format(self:GetRename(1269404), shroudingBoltCount)
	self:StopBar(text)
	self:SecretTargetMessage(1269404, "purple", unit, text)
	if offset < 1.2 then
		self:CastBar(1269404, 1.5 - offset, 2)
		activeCastBarSpellID = 1269404
	end
	shroudingBoltCount = shroudingBoltCount + 1
	local cooldownSeconds = 21.5 - offset
	nextShroudingBoltTime = now + cooldownSeconds
	self:CDBar(1269404, {cooldownSeconds, nil, 14}, CL.count:format(self:GetRename(1269404), shroudingBoltCount))
	self:PlaySound(1269404, "info")
end

function mod:Shriek(offset, isInterrupted, isFinished) -- Kick
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevShriek > 0 and castStart - prevShriek < 14.0 then return end
	prevShriek = castStart
	lastKathrisEvent = "shriek"

	local text = CL.count:format(self:GetRename(1269546), shriekCount)
	self:StopBar(text)
	if isInterrupted then
		self:Message(1269546, "red", CL.interrupted:format(text))
	else
		self:Message(1269546, "red", text)
		if not isFinished and offset < 1.8 then
			self:CastBar(1269546, 2 - offset, 2)
			activeCastBarSpellID = 1269546
		end
		self:PlaySound(1269546, "warning")
	end
	shriekCount = shriekCount + 1
	local cooldownSeconds
	if isInterrupted or isFinished then
		prevShriekEnd = now
		cooldownSeconds = 15.0
	else
		cooldownSeconds = 15.5 - offset
	end
	nextShriekTime = now + cooldownSeconds
	self:CDBar(1269546, {cooldownSeconds, nil, 10}, CL.count:format(self:GetRename(1269546), shriekCount))
end

function mod:Haunt(offset, isChannelStart)
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevHaunt > 0 and castStart - prevHaunt < 38 then return end
	prevHaunt = castStart
	lastKathrisEvent = "haunt"

	local text = CL.count:format(self:GetRename(1269872), hauntCount)
	self:StopBar(text)
	self:Message(1269872, "orange", text)
	isHauntCastBarActive = true
	if isChannelStart then
		self:CastBar(1269872, 5, 2)
		extendShroudingBoltBar(5.0, now)
		extendShriekBar(5.0, now)
	else
		if offset < 1.2 then
			self:CastBar(1269872, 1.5 - offset, 2)
			activeCastBarSpellID = 1269872
		end
		extendShroudingBoltBar(6.5 - offset, now)
		extendShriekBar(6.5 - offset, now)
	end
	hauntCount = hauntCount + 1
	self:CDBar(1269872, {42.0 - offset, nil, 12}, CL.count:format(self:GetRename(1269872), hauntCount))
	self:PlaySound(1269872, "alert")
end

function mod:SoulTether(offset)
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if isInSoulTether or soulTetherCount > 3 then return end
	prevSoulTether = castStart
	isInSoulTether = true

	self:CancelCallback(BOSS_CAST_CHECK_CALLBACK_ID)
	if activeCastBarSpellID then
		self:StopCastBar(activeCastBarSpellID, 2)
		activeCastBarSpellID = nil
	end
	if isHauntCastBarActive then
		self:StopCastBar(1269872, 2)
		isHauntCastBarActive = false
	end

	self:StopBar(CL.count:format(self:GetRename(1269404), shroudingBoltCount))
	self:StopBar(CL.count:format(self:GetRename(1269546), shriekCount))
	self:StopBar(CL.count:format(self:GetRename(1269872), hauntCount))
	nextShroudingBoltTime = 0
	nextShriekTime = 0

	self:Message(1270498, "cyan", CL.count:format(self:GetRename(1270498), soulTetherCount))
	if offset < 2.5 then
		self:CastBar(1270498, 3 - offset, 2)
		activeCastBarSpellID = 1270498
	end
	soulTetherCount = soulTetherCount + 1

	self:Bar(1270498, 33 - offset, CL.over:format(self:GetRename(1270498)))
	self:ScheduleCallback(1270498, 33.5 - offset, function() self:SoulTetherOver(true) end)
	self:PlaySound(1270498, "long")
end

function mod:SoulTetherOver(isFallback)
	if not isInSoulTether then return end
	isInSoulTether = false
	local now = GetTime()
	soulTetherEndTime = isFallback and (prevSoulTether + 33.0) or now
	lastKathrisEvent = "soul_tether"
	self:CancelCallback(1270498)
	clearTrackedCastState(true)
	activeChannelCastBarIDs = {}

	local overText = CL.over:format(self:GetRename(1270498))
	self:StopBar(overText)
	self:Message(1270498, "cyan", overText)
	self:PlaySound(1270498, "info")
end
