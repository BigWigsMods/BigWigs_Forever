--------------------------------------------------------------------------------
-- Module Declaration
--

local mod, CL = BigWigs:NewBoss("Bandalar, Summit Guardian", 2981)
if not mod then return end
mod:RegisterEnableMob(249790) -- Bandalar, Summit Guardian
mod:SetEncounterID(3337)
mod:SetAllowWin(true)

--------------------------------------------------------------------------------
-- Locals
--

local RAID_TARGET_POLL_CALLBACK_ID = 1

local castCollector = {}
local castSpellIDs = {}
local activeCast = {
	start = nil,
	units = {},
	spellID = nil,
}
local activeCastBarSpellID = nil
local activeChannelCastBarIDs = {}
local isForceOfNatureCastBarActive = false
local availableBossUnits = {}
local polledBoss = {
	unit = nil,
	castBarID = nil,
	castStart = nil,
	castSpellID = nil,
	swapStart = nil,
	ignoredCastBarID = nil,
	channelStart = nil,
}
local encounterStartTime = 0
local wildSlashCount = 1
local forceOfNatureCount = 1
local entanglingRootsCount = 1
local heavensWrathCount = 1
local prevWildSlash = 0
local nextWildSlashTime = 0
local prevForceOfNature = 0
local prevEntanglingRoots = 0
local prevHeavensWrath = 0
local isPrevForceOfNatureFallback = false
local isPrevEntanglingRootsFallback = false
local isPrevHeavensWrathFallback = false

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "Bandalar, Summit Guardian",
})
mod.displayName = L.bossName

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	[1250494] = {CL.frontal_cone}, -- Wild Slash (Frontal Cone)
	[1250316] = {CL.adds, CL.cast:format(CL.adds), notes = {CL.generalNote, CL.castTimerNote}, original = {1250316, CL.cast:format(mod:SpellName(1250316))}}, -- Force of Nature (Adds)
	[1250381] = {1250381, CL.cast:format(mod:SpellName(1250381)), notes = {CL.generalNote, CL.castTimerNote}, original = false}, -- Entangling Roots
	[1250387] = {CL.bombs, CL.cast:format(CL.bombs), notes = {CL.generalNote, CL.castTimerNote}, original = {1250387, CL.cast:format(mod:SpellName(1250387))}}, -- Heaven's Wrath (Bombs)
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1250387, soundOnApplied = "warning", note = CL.bomb, tip = CL.debuffPossibleAfterCastNote:format(mod:SpellName(1250387))}, -- Heaven's Wrath (Bomb)
	{1250381, soundOnApplied = "alarm", dispel = "magic", mechanic = "rooted", tip = CL.debuffPossibleAfterCastNote:format(mod:SpellName(1250381))}, -- Entangling Roots
})

function mod:GetOptions()
	return {
		1250494, -- Wild Slash (Frontal Cone)
		{1250316, "CASTBAR"}, -- Force of Nature (Adds)
		{1250381, "CASTBAR"}, -- Entangling Roots
		{1250387, "CASTBAR"}, -- Heaven's Wrath (Bombs)
	}
end

--------------------------------------------------------------------------------
-- Initialization
--

local function pollRaidTargetsCallback()
	mod:PollRaidTargets()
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
	activeChannelCastBarIDs = {}
	isForceOfNatureCastBarActive = false
	availableBossUnits = {}
	polledBoss = {}
	encounterStartTime = GetTime()
	wildSlashCount = 1
	forceOfNatureCount = 1
	entanglingRootsCount = 1
	heavensWrathCount = 1
	prevWildSlash = 0
	nextWildSlashTime = encounterStartTime + 10.3
	prevForceOfNature = 0
	prevEntanglingRoots = 0
	prevHeavensWrath = 0
	isPrevForceOfNatureFallback = false
	isPrevEntanglingRootsFallback = false
	isPrevHeavensWrathFallback = false

	self:CDBar(1250494, 10.3, CL.count:format(self:GetRename(1250494), wildSlashCount)) -- Wild Slash
	self:Bar(1250316, 20.6, CL.count:format(self:GetRename(1250316), forceOfNatureCount)) -- Force of Nature
	self:Bar(1250381, 45.9, CL.count:format(self:GetRename(1250381), entanglingRootsCount)) -- Entangling Roots
	self:Bar(1250387, 49.5, CL.count:format(self:GetRename(1250387), heavensWrathCount)) -- Heaven's Wrath

	self:ScheduleCallback(1250316, 22.6, function() self:ForceOfNature(2.0, false, true) end)
	self:ScheduleCallback(1250381, 47.9, function() self:EntanglingRoots(2.0, false, true) end)
	self:ScheduleCallback(1250387, 51.4, function() self:HeavensWrath(1.9, false, true) end)

	scanRaidTargets()

	self:RegisterEvent("UNIT_SPELLCAST_START")
	self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	self:RegisterEvent("UNIT_SPELLCAST_STOP")
	self:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED")
	self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_START")
	self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_STOP")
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
		if activeCastBarSpellID then
			mod:StopCastBar(activeCastBarSpellID, 2)
			activeCastBarSpellID = nil
		end
		castCollector = {}
		castSpellIDs = {}
	end
end

local function extendWildSlashBar(minRemaining, now)
	if minRemaining > 0 and nextWildSlashTime - now < minRemaining then
		nextWildSlashTime = now + minRemaining
		mod:CDBar(1250494, {minRemaining, 16.6}, CL.count:format(mod:GetRename(1250494), wildSlashCount))
	end
end

local function onBossCastStart(now, offset, unit, isDirectEvent)
	local castTime = now - offset
	if castTime - encounterStartTime < 20.0 then
		if castTime - prevWildSlash > 10 then
			mod:WildSlash(offset)
			return 1250494
		end
		return nil
	end

	local cycleStartTime = prevForceOfNature > 0 and prevForceOfNature or (encounterStartTime + 20.6)
	local cycleElapsed = (castTime - cycleStartTime) % 60.7
	if cycleElapsed < 21.0 then
		if castTime - prevWildSlash > 10 then
			mod:WildSlash(offset)
			return 1250494
		end
	elseif cycleElapsed < 26.7 then
		if castTime - prevEntanglingRoots > 30 then
			mod:EntanglingRoots(offset)
			return 1250381
		elseif isPrevEntanglingRootsFallback and castTime - prevEntanglingRoots < 10 then
			mod:EntanglingRoots(offset, true)
			return 1250381
		end
	else
		local isHeavensWrathWindow = cycleElapsed < 29.8 or (isDirectEvent and cycleElapsed < 31.0 and not UnitExists(unit .. "target"))
		if isHeavensWrathWindow and castTime - prevHeavensWrath > 30 then
			mod:HeavensWrath(offset)
			return 1250387
		elseif isHeavensWrathWindow and isPrevHeavensWrathFallback and castTime - prevHeavensWrath < 10 then
			mod:HeavensWrath(offset, true)
			return 1250387
		elseif castTime - prevWildSlash > 10 then
			mod:WildSlash(offset)
			return 1250494
		end
	end
	return nil
end

local function onBossCastEnd(now, castDuration, offset)
	if castDuration >= 0.6 and castDuration < 1.5 then -- Wild Slash (1.0s)
		if now - prevWildSlash > 10 then
			mod:WildSlash(offset)
		end
	elseif castDuration >= 1.5 and castDuration < 2.5 then -- Heaven's Wrath (2.0s)
		if now - prevHeavensWrath > 30 then
			mod:HeavensWrath(offset)
		elseif isPrevHeavensWrathFallback and now - prevHeavensWrath < 10 then
			mod:HeavensWrath(offset, true)
		end
	elseif castDuration >= 2.5 then -- Entangling Roots (3.0s)
		if now - prevEntanglingRoots > 30 then
			mod:EntanglingRoots(offset)
		elseif isPrevEntanglingRootsFallback and now - prevEntanglingRoots < 10 then
			mod:EntanglingRoots(offset, true)
		end
	end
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

function mod:UNIT_SPELLCAST_CHANNEL_START(_, unit, _, _, castBarID)
	if not castBarID or activeChannelCastBarIDs[castBarID] or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

	local now = GetTime()
	if now - prevForceOfNature > 30 then
		activeChannelCastBarIDs = { [castBarID] = true }
		polledBoss.channelStart = nil
		self:ForceOfNature(0)
	else
		activeChannelCastBarIDs[castBarID] = true
	end
end

function mod:UNIT_SPELLCAST_CHANNEL_STOP(_, unit, _, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

	local wasTrackedChannel = activeChannelCastBarIDs[castBarID]
	activeChannelCastBarIDs[castBarID] = nil

	local now = GetTime()
	if isPrevForceOfNatureFallback and now - prevForceOfNature < 20 then
		activeChannelCastBarIDs = {}
		polledBoss.channelStart = nil
		self:ForceOfNature(10, true)
	elseif wasTrackedChannel and isForceOfNatureCastBarActive and now - prevForceOfNature >= 8 then
		isForceOfNatureCastBarActive = false
		activeChannelCastBarIDs = {}
		polledBoss.channelStart = nil
	end
end

local function resumePolledCast(castBarID, unit)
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
			resumePolledCast(castBarID, unit)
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
		resumePolledCast(castBarID, unit)
		return
	end
	polledBoss.castStart = nil
	polledBoss.castSpellID = nil
	polledBoss.swapStart = nil

	activeCast = {
		start = now,
		units = { [castBarID] = unit },
	}
	activeCastBarSpellID = nil
	castCollector = { [castBarID] = now }
	castSpellIDs = {}

	local castSpellID = onBossCastStart(now, 0, unit, true)
	activeCast.spellID = castSpellID
	castSpellIDs[castBarID] = castSpellID
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local castStart = castCollector[castBarID]
	if not castStart then return end
	local castSpellID = castSpellIDs[castBarID]
	activeCast = { units = {} }
	activeCastBarSpellID = nil
	castCollector = {}
	castSpellIDs = {}
	if castSpellID then return end

	local now = GetTime()
	local castDuration = now - castStart
	onBossCastEnd(now, castDuration, castDuration)
end

function mod:UNIT_SPELLCAST_STOP(_, _, _, _, castBarID)
	clearCastEntry(castBarID)
end

function mod:UNIT_SPELLCAST_INTERRUPTED(_, _, _, _, _, castBarID)
	clearCastEntry(castBarID)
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
						polledBoss.castSpellID = onBossCastStart(now, 0.1, polledBoss.unit, false)
					elseif currentCastBarID ~= polledBoss.castBarID then
						polledBoss.castBarID = currentCastBarID
						local minSwapElapsed = polledBoss.castSpellID == 1250381 and 2.7 or polledBoss.castSpellID == 1250387 and 1.7 or 0.7
						if now - polledBoss.castStart >= minSwapElapsed and not polledBoss.swapStart then
							polledBoss.swapStart = now - 0.1
						end
					end
					if polledBoss.swapStart then
						local confirmElapsed = polledBoss.castSpellID == 1250494 and 1.25 or polledBoss.castSpellID == 1250387 and 2.25 or 3.25
						if now - polledBoss.castStart >= confirmElapsed then
							if not polledBoss.castSpellID then
								local prevCastDuration = polledBoss.swapStart - polledBoss.castStart
								onBossCastEnd(now, prevCastDuration, now - polledBoss.castStart)
							end
							polledBoss.castStart = polledBoss.swapStart
							polledBoss.swapStart = nil
							activeCastBarSpellID = nil
							polledBoss.castSpellID = onBossCastStart(now, now - polledBoss.castStart, polledBoss.unit, false)
						end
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
						onBossCastEnd(now, castDuration, elapsedFromStart)
					end
				end
			end

			local currentChannelBarID = self:UnitChannelBarID(polledBoss.unit)
			if currentChannelBarID then
				if not polledBoss.channelStart then
					polledBoss.channelStart = now - 0.1
					if now - prevForceOfNature > 30 then
						self:ForceOfNature(0.1)
					end
				end
			elseif polledBoss.channelStart then
				polledBoss.channelStart = nil
				if isPrevForceOfNatureFallback and now - prevForceOfNature < 20 then
					self:ForceOfNature(10.1, true)
				elseif isForceOfNatureCastBarActive and now - prevForceOfNature >= 8 then
					isForceOfNatureCastBarActive = false
				end
			end
		end
	end

	if next(availableBossUnits) then
		self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
	end
end

function mod:WildSlash(offset) -- Frontal Cone
	offset = offset or 0
	local now = GetTime()
	prevWildSlash = now - offset
	local text = CL.count:format(self:GetRename(1250494), wildSlashCount)
	self:StopBar(text)
	self:Message(1250494, "purple", text)
	wildSlashCount = wildSlashCount + 1
	nextWildSlashTime = prevWildSlash + 16.6
	self:CDBar(1250494, 16.6 - offset, CL.count:format(self:GetRename(1250494), wildSlashCount))
	self:PlaySound(1250494, "info")
end

function mod:ForceOfNature(offset, isSilent, isFallback) -- Adds
	offset = offset or 0
	local now = GetTime()
	prevForceOfNature = now - offset
	isPrevForceOfNatureFallback = isFallback and true or false

	if isSilent then
		if isForceOfNatureCastBarActive then
			self:StopCastBar(1250316, 2)
			isForceOfNatureCastBarActive = false
		end
	else
		local text = CL.count:format(self:GetRename(1250316), forceOfNatureCount)
		self:StopBar(text)
		self:Message(1250316, "yellow", text)
		if offset < 9 then
			self:CastBar(1250316, 10 - offset, 2)
			isForceOfNatureCastBarActive = true
		end
		forceOfNatureCount = forceOfNatureCount + 1
		self:PlaySound(1250316, "long")
	end

	self:Bar(1250316, 60.7 - offset, CL.count:format(self:GetRename(1250316), forceOfNatureCount))
	self:ScheduleCallback(1250316, 62.7 - offset, function() self:ForceOfNature(2.0, false, true) end)

	extendWildSlashBar(10.0 - offset, now)
end

function mod:EntanglingRoots(offset, isSilent, isFallback)
	offset = offset or 0
	local now = GetTime()
	prevEntanglingRoots = now - offset
	isPrevEntanglingRootsFallback = isFallback and true or false

	if not isSilent then
		local text = CL.count:format(self:GetRename(1250381), entanglingRootsCount)
		self:StopBar(text)
		self:Message(1250381, "orange", text)
		if not isFallback and offset < 2.5 then
			self:CastBar(1250381, 3 - offset, 2)
			activeCastBarSpellID = 1250381
		end
		entanglingRootsCount = entanglingRootsCount + 1
		self:PlaySound(1250381, "alert")
	end

	self:Bar(1250381, 60.7 - offset, CL.count:format(self:GetRename(1250381), entanglingRootsCount))
	self:ScheduleCallback(1250381, 62.7 - offset, function() self:EntanglingRoots(2.0, false, true) end)

	if now - prevHeavensWrath > 10 then
		local heavensWrathRemaining = 3.6 - offset
		if heavensWrathRemaining > 0 then
			self:Bar(1250387, {heavensWrathRemaining, heavensWrathCount == 1 and 49.5 or 60.7}, CL.count:format(self:GetRename(1250387), heavensWrathCount))
		end
		self:ScheduleCallback(1250387, 5.6 - offset, function() self:HeavensWrath(2.0, false, true) end)
	end

	extendWildSlashBar(5.6 - offset, now)
end

function mod:HeavensWrath(offset, isSilent, isFallback) -- Bombs
	offset = offset or 0
	local now = GetTime()
	prevHeavensWrath = now - offset
	isPrevHeavensWrathFallback = isFallback and true or false

	if not isSilent then
		local text = CL.count:format(self:GetRename(1250387), heavensWrathCount)
		self:StopBar(text)
		self:Message(1250387, "red", text)
		if not isFallback and offset < 1.5 then
			self:CastBar(1250387, 2 - offset, 2)
			activeCastBarSpellID = 1250387
		end
		heavensWrathCount = heavensWrathCount + 1
		self:PlaySound(1250387, "alarm")
	end

	self:Bar(1250387, 60.7 - offset, CL.count:format(self:GetRename(1250387), heavensWrathCount))
	self:ScheduleCallback(1250387, 62.7 - offset, function() self:HeavensWrath(2.0, false, true) end)

	extendWildSlashBar(2.0 - offset, now)
end
