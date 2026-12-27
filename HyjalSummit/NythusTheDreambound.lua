--------------------------------------------------------------------------------
-- Module Declaration
--

local mod, CL = BigWigs:NewBoss("Nythus the Dreambound", 2981)
if not mod then return end
mod:RegisterEnableMob(250078) -- Nythus the Dreambound
mod:SetEncounterID(3348)
mod:SetAllowWin(true)

--------------------------------------------------------------------------------
-- Locals
--

local RAID_TARGET_POLL_CALLBACK_ID = 1

local castCollector = {}
local castSpellIDs = {}
local activeCast = { start = nil, units = {}, spellID = nil }
local activeCastBarSpellID = nil
local availableBossUnits = {}
local polledBoss = {
	unit = nil,
	castBarID = nil,
	castStart = nil,
	castSpellID = nil,
	checkKind = nil,
	ignoredCastBarID = nil,
	swapStart = nil,
}
local pullTime = 0
local emeraldLightningCount = 1
local breathOfDecayCount = 1
local crushingBramblesCount = 1
local unstableDreamCount = 1
local prevEmeraldLightning = 0
local prevBreathOfDecay = 0
local wasBreathOfDecayCancelledByDreamlessWaking = false
local prevUnstableDream = 0
local prevDreamlessWaking = 0
local prevCrushingBrambles = 0
local prevModelChange = 0
local isInUnstableDream = false
local unstableDreamAppliedTime = 0

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "Nythus the Dreambound",
	["1296416_desc"] = 1270262, -- 1296416 has a broken description (up to 0 targets)
})
mod.displayName = L.bossName

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	[1296416] = {1296416, CL.cast:format(mod:SpellName(1296416)), notes = {CL.generalNote, CL.castTimerNote}, original = false}, -- Emerald Lightning
	[1315237] = {CL.breath, CL.cast:format(CL.breath), notes = {CL.generalNote, CL.castTimerNote}, original = {1315237, CL.cast:format(mod:SpellName(1315237))}}, -- Breath of Decay (Breath)
	[1271000] = {CL.adds}, -- Crushing Brambles (Adds)
	[1270643] = {1270643, CL.cast:format(mod:SpellName(1270643)), notes = {CL.generalNote, CL.castTimerNote}, original = false}, -- Unstable Dream
	[1270648] = {CL.weakened}, -- Dreamless Waking (Weakened)
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1315237, soundOnApplied = "warning", soundOnAppliedDose = "warning", note = CL.tank_debuff, tip = CL.debuffHitByCastNote:format(mod:SpellName(1315237))}, -- Breath of Decay (Tank Debuff)
	{1271000, soundOnApplied = "alert", mechanic = "rooted"}, -- Crushing Brambles
	{1334278, soundOnApplied = "alarm", mechanic = "stunned"}, -- Crushing Embrace
	{1270810, soundOnApplied = "info", isPlayerSource = true}, -- Unstable Dream
})

function mod:GetOptions()
	return {
		{1296416, "CASTBAR"}, -- Emerald Lightning
		{1315237, "TANK_HEALER", "CASTBAR"}, -- Breath of Decay (Breath)
		1271000, -- Crushing Brambles (Adds)
		{1270643, "CASTBAR"}, -- Unstable Dream
		1270648, -- Dreamless Waking (Weakened)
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
	activeCast = { start = nil, units = {}, spellID = nil }
	activeCastBarSpellID = nil
	availableBossUnits = {}
	polledBoss = {
		unit = nil,
		castBarID = nil,
		castStart = nil,
		castSpellID = nil,
		checkKind = nil,
		ignoredCastBarID = nil,
		swapStart = nil,
	}
	emeraldLightningCount = 1
	breathOfDecayCount = 1
	crushingBramblesCount = 1
	unstableDreamCount = 1
	prevEmeraldLightning = 0
	prevBreathOfDecay = 0
	wasBreathOfDecayCancelledByDreamlessWaking = false
	prevUnstableDream = 0
	prevDreamlessWaking = 0
	prevCrushingBrambles = 0
	prevModelChange = 0
	isInUnstableDream = false
	unstableDreamAppliedTime = 0

	pullTime = GetTime()

	self:CDBar(1296416, 8.0, CL.count:format(self:GetRename(1296416), emeraldLightningCount)) -- Emerald Lightning
	self:CDBar(1315237, 12.1, CL.count:format(self:GetRename(1315237), breathOfDecayCount)) -- Breath of Decay
	self:CDBar(1271000, {30.0, nil, 10}, CL.count:format(self:GetRename(1271000), crushingBramblesCount)) -- Crushing Brambles
	self:CDBar(1270643, {47.0, nil, 12}, self:GetRename(1270643)) -- Unstable Dream

	scanRaidTargets()

	self:RegisterEvent("UNIT_SPELLCAST_START")
	self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	self:RegisterEvent("UNIT_SPELLCAST_STOP")
	self:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED")
	self:RegisterEvent("UNIT_MODEL_CHANGED")
	self:RegisterEvent("UNIT_TARGET")
	self:RegisterEvent("NAME_PLATE_UNIT_ADDED")
end

--------------------------------------------------------------------------------
-- Event Handlers
--

local function getActiveCastUnit()
	for trackedCastBarID, unit in next, activeCast.units do
		local currentCastBarID = mod:UnitCastBarID(unit)
		if currentCastBarID == trackedCastBarID then
			return unit
		else
			activeCast.units[trackedCastBarID] = nil
			castCollector[trackedCastBarID] = nil
			castSpellIDs[trackedCastBarID] = nil
		end
	end
end

local function clearCastEntry(castBarID)
	if not castBarID then return end
	local castStart = castCollector[castBarID]
	castCollector[castBarID] = nil
	castSpellIDs[castBarID] = nil
	local wasActiveCast = activeCast.units[castBarID] or (castStart and activeCast.start == castStart)
	activeCast.units[castBarID] = nil
	if wasActiveCast then
		if getActiveCastUnit() then
			return
		end
		mod:CancelCallback(1315237)
		mod:CancelCallback(1270643)
		if isInUnstableDream and (activeCast.spellID == 1315237 or (activeCast.spellID ~= 1296416 and unstableDreamAppliedTime > 0 and GetTime() - unstableDreamAppliedTime >= 26.0)) then
			wasBreathOfDecayCancelledByDreamlessWaking = true
		end
		castCollector = {}
		castSpellIDs = {}
		activeCast = { start = nil, units = {}, spellID = nil }
		if activeCastBarSpellID then
			mod:StopCastBar(activeCastBarSpellID, 2)
			activeCastBarSpellID = nil
		end
	end
end

local function classifyBossCastStart(now, offset)
	local castStart = now - offset
	local isOutsideUnstableDreamWindow = castStart - pullTime < 45.8 or unstableDreamCount > 1
	local isEmeraldLightningOnCD = prevEmeraldLightning > 0 and castStart - prevEmeraldLightning < 13.0
	local breathOfDecayCDFloor = wasBreathOfDecayCancelledByDreamlessWaking and 9.8 or 16.0
	local isBreathOfDecayOnCD = (prevBreathOfDecay > 0 and castStart - prevBreathOfDecay < breathOfDecayCDFloor) or (unstableDreamAppliedTime > 0 and castStart - unstableDreamAppliedTime < 7.0)

	if prevEmeraldLightning == 0 and prevBreathOfDecay == 0 and castStart - pullTime < 11.7 then
		mod:EmeraldLightning(offset)
		return 1296416, nil
	elseif isOutsideUnstableDreamWindow then
		if isEmeraldLightningOnCD and not isBreathOfDecayOnCD then
			mod:BreathOfDecay(offset)
			return 1315237, nil
		elseif isBreathOfDecayOnCD and not isEmeraldLightningOnCD then
			mod:EmeraldLightning(offset)
			return 1296416, nil
		else
			return nil, "breath"
		end
	else
		if isEmeraldLightningOnCD and isBreathOfDecayOnCD then
			mod:UnstableDream(offset)
			return 1270643, nil
		elseif isBreathOfDecayOnCD then
			return nil, "unstable_short"
		else
			return nil, "unstable_long"
		end
	end
end

local function schedulePendingCastCheck(checkKind, elapsed)
	if checkKind == "breath" then
		mod:ScheduleCallback(1315237, math.max(0.05, 2.25 - elapsed), function() mod:CheckBreathOfDecay() end)
	elseif checkKind == "unstable_short" then
		mod:ScheduleCallback(1270643, math.max(0.05, 2.25 - elapsed), function() mod:CheckUnstableDream() end)
	elseif checkKind == "unstable_long" then
		mod:ScheduleCallback(1270643, math.max(0.05, 3.25 - elapsed), function() mod:CheckUnstableDream() end)
	end
end

local function resumePolledCast(castBarID, unit, now)
	local checkKind = polledBoss.checkKind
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
	polledBoss.checkKind = nil
	polledBoss.swapStart = nil
	if not activeCast.spellID and checkKind then
		schedulePendingCastCheck(checkKind, now - activeCast.start)
	end
end

function mod:UNIT_SPELLCAST_START(_, unit, castGUID, _, castBarID)
	if not castBarID or castCollector[castBarID] or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

	local now = GetTime()
	if not castGUID then
		if activeCast.start and now - activeCast.start < 5.5 then
			castCollector[castBarID] = activeCast.start
			castSpellIDs[castBarID] = activeCast.spellID
			activeCast.units[castBarID] = unit
		elseif polledBoss.castStart and now - polledBoss.castStart < 5.5 then
			resumePolledCast(castBarID, unit, now)
		end
		return
	end

	if (prevEmeraldLightning > 0 and now - prevEmeraldLightning < 1.9) or (prevBreathOfDecay > 0 and now - prevBreathOfDecay < 2.9) or (prevUnstableDream > 0 and now - prevUnstableDream < 4.9) then
		return
	end

	if activeCast.start and now - activeCast.start < 1 then
		castCollector[castBarID] = activeCast.start
		castSpellIDs[castBarID] = activeCast.spellID
		activeCast.units[castBarID] = unit
		return
	end

	if polledBoss.castStart and now - polledBoss.castStart < 0.8 then
		resumePolledCast(castBarID, unit, now)
		return
	end
	polledBoss.castStart = nil
	polledBoss.castSpellID = nil
	polledBoss.checkKind = nil
	polledBoss.swapStart = nil

	self:CancelCallback(1315237)
	self:CancelCallback(1270643)

	castCollector = { [castBarID] = now }
	castSpellIDs = {}
	activeCast = { start = now, units = { [castBarID] = unit }, spellID = nil }
	activeCastBarSpellID = nil

	local castSpellID, checkKind = classifyBossCastStart(now, 0)
	if castSpellID then
		castSpellIDs[castBarID] = castSpellID
		activeCast.spellID = castSpellID
	elseif checkKind then
		schedulePendingCastCheck(checkKind, 0)
	end
end

function mod:CheckBreathOfDecay()
	if not activeCast.start or activeCast.spellID then return end
	if not getActiveCastUnit() then
		self:CancelCallback(1270643)
		if activeCastBarSpellID then
			self:StopCastBar(activeCastBarSpellID, 2)
			activeCastBarSpellID = nil
		end
		castCollector = {}
		castSpellIDs = {}
		activeCast = { start = nil, units = {}, spellID = nil }
		return
	end
	local now = GetTime()
	local breathOfDecayCDFloor = wasBreathOfDecayCancelledByDreamlessWaking and 9.8 or 16.0
	if (prevBreathOfDecay == 0 or now - prevBreathOfDecay >= breathOfDecayCDFloor) and (unstableDreamAppliedTime == 0 or activeCast.start - unstableDreamAppliedTime >= 7.0) then
		activeCast.spellID = 1315237
		for trackedCastBarID in next, activeCast.units do
			castSpellIDs[trackedCastBarID] = 1315237
		end
		self:BreathOfDecay(now - activeCast.start)
	end
end

function mod:CheckUnstableDream()
	if not activeCast.start then return end
	if not getActiveCastUnit() then
		self:CancelCallback(1315237)
		if activeCastBarSpellID then
			self:StopCastBar(activeCastBarSpellID, 2)
			activeCastBarSpellID = nil
		end
		castCollector = {}
		castSpellIDs = {}
		activeCast = { start = nil, units = {}, spellID = nil }
		return
	end
	activeCast.spellID = 1270643
	for trackedCastBarID in next, activeCast.units do
		castSpellIDs[trackedCastBarID] = 1270643
	end
	local elapsed = GetTime() - activeCast.start
	self:UnstableDream(elapsed)
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, spellID, castBarID)
	if unit == "player" then
		if spellID == 1270810 and not isInUnstableDream then
			local now = GetTime()
			self:UnstableDreamApplied(now)
		end
		return
	end
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local castStart = castCollector[castBarID]
	local classifiedSpellID = castSpellIDs[castBarID]
	if activeCast.units[castBarID] or (castStart and activeCast.start == castStart) then
		self:CancelCallback(1315237)
		self:CancelCallback(1270643)
		castCollector = {}
		castSpellIDs = {}
		activeCast = { start = nil, units = {}, spellID = nil }
		activeCastBarSpellID = nil
	else
		castCollector[castBarID] = nil
		castSpellIDs[castBarID] = nil
	end

	if castStart and not classifiedSpellID then
		local castDuration = GetTime() - castStart
		if castDuration >= 4.0 then
			self:UnstableDream(castDuration)
		elseif castDuration >= 2.5 then
			self:BreathOfDecay(castDuration)
		elseif castDuration >= 1.6 then
			self:EmeraldLightning(castDuration)
		end
	end
end

function mod:UNIT_SPELLCAST_STOP(_, _, _, _, castBarID)
	clearCastEntry(castBarID)
end

function mod:UNIT_SPELLCAST_INTERRUPTED(_, _, _, _, _, castBarID)
	clearCastEntry(castBarID)
end

function mod:UnstableDreamApplied(now)
	isInUnstableDream = true
	unstableDreamAppliedTime = now
	if prevUnstableDream == 0 or now - prevUnstableDream > 15 then
		self:UnstableDream(5.0)
	else
		self:Bar(1270648, 30.0, self:GetRename(1270648))
		self:ScheduleCallback(1270648, 31.0, function() self:DreamlessWaking(1.0) end)
	end
end

function mod:UNIT_MODEL_CHANGED(_, unit)
	if self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) or UnitIsDead(unit) then return end
	local now = GetTime()
	if now - prevModelChange < 0.5 then return end
	prevModelChange = now

	if not isInUnstableDream then
		if prevDreamlessWaking > 0 and now - prevDreamlessWaking < 5 then return end
		self:UnstableDreamApplied(now)
	elseif now - unstableDreamAppliedTime >= 20 then
		isInUnstableDream = false
		self:DreamlessWaking()
	end
end

function mod:NAME_PLATE_UNIT_ADDED(_, unit)
	if self:UnitLevel(unit) == 60 and UnitCanAttack("player", unit) then
		local now = GetTime()
		if now - prevCrushingBrambles > 45 then
			self:CrushingBrambles()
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

function mod:PollRaidTargets()
	local now = GetTime()
	if activeCast.start and getActiveCastUnit() then
		polledBoss.castStart = nil
		polledBoss.castSpellID = nil
		polledBoss.checkKind = nil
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
				if polledBoss.castStart and activeCastBarSpellID then
					self:StopCastBar(activeCastBarSpellID, 2)
					activeCastBarSpellID = nil
				end
				polledBoss = {
					unit = nil,
					castBarID = nil,
					castStart = nil,
					castSpellID = nil,
					checkKind = nil,
					ignoredCastBarID = nil,
					swapStart = nil,
				}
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
						polledBoss.castSpellID, polledBoss.checkKind = classifyBossCastStart(now, 0.1)
					elseif currentCastBarID ~= polledBoss.castBarID then
						local minSwapElapsed = nil
						if polledBoss.castSpellID == 1296416 or not polledBoss.castSpellID then
							minSwapElapsed = 1.7
						elseif polledBoss.castSpellID == 1315237 then
							minSwapElapsed = 2.7
						elseif polledBoss.castSpellID == 1270643 then
							minSwapElapsed = 4.7
						end
						if minSwapElapsed and now - polledBoss.castStart >= minSwapElapsed and not polledBoss.swapStart then
							polledBoss.swapStart = now - 0.1
						end
						polledBoss.castBarID = currentCastBarID
					end
					if polledBoss.swapStart then
						local confirmElapsed = 2.25
						if polledBoss.castSpellID == 1315237 then
							confirmElapsed = 3.25
						elseif polledBoss.castSpellID == 1270643 then
							confirmElapsed = 5.25
						end
						if now - polledBoss.castStart >= confirmElapsed then
							if activeCastBarSpellID then
								self:StopCastBar(activeCastBarSpellID, 2)
								activeCastBarSpellID = nil
							end
							if not polledBoss.castSpellID then
								local prevCastDuration = polledBoss.swapStart - polledBoss.castStart
								if prevCastDuration >= 4.0 then
									self:UnstableDream(now - polledBoss.castStart)
								elseif prevCastDuration >= 2.5 then
									self:BreathOfDecay(now - polledBoss.castStart)
								elseif prevCastDuration >= 1.6 then
									self:EmeraldLightning(now - polledBoss.castStart)
								end
							end
							local newStart = polledBoss.swapStart
							local newOffset = now - newStart
							polledBoss.castStart = newStart
							polledBoss.swapStart = nil
							polledBoss.castSpellID, polledBoss.checkKind = classifyBossCastStart(now, newOffset)
						end
					end
					if not polledBoss.castSpellID and polledBoss.checkKind then
						local elapsed = now - polledBoss.castStart
						if polledBoss.checkKind == "breath" and elapsed >= 2.25 then
							local breathOfDecayCDFloor = wasBreathOfDecayCancelledByDreamlessWaking and 9.8 or 16.0
							if (prevBreathOfDecay == 0 or now - prevBreathOfDecay >= breathOfDecayCDFloor) and (unstableDreamAppliedTime == 0 or polledBoss.castStart - unstableDreamAppliedTime >= 7.0) then
								polledBoss.castSpellID = 1315237
								self:BreathOfDecay(elapsed)
							end
						elseif (polledBoss.checkKind == "unstable_short" and elapsed >= 2.25) or (polledBoss.checkKind == "unstable_long" and elapsed >= 3.25) then
							polledBoss.castSpellID = 1270643
							self:UnstableDream(elapsed)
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
					polledBoss.checkKind = nil
					polledBoss.swapStart = nil
					if activeCastBarSpellID then
						self:StopCastBar(activeCastBarSpellID, 2)
						activeCastBarSpellID = nil
					end
					if isInUnstableDream and unstableDreamAppliedTime > 0 and now - unstableDreamAppliedTime >= 26.0 and castSpellID ~= 1296416 and castDuration < 2.7 then
						wasBreathOfDecayCancelledByDreamlessWaking = true
					elseif not castSpellID then
						if castDuration >= 4.0 then
							self:UnstableDream(elapsedFromStart)
						elseif castDuration >= 2.5 then
							self:BreathOfDecay(elapsedFromStart)
						elseif castDuration >= 1.6 then
							self:EmeraldLightning(elapsedFromStart)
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

function mod:EmeraldLightning(elapsed)
	elapsed = elapsed or 0
	local now = GetTime()
	if prevEmeraldLightning > 0 and now - prevEmeraldLightning < 10 then return end
	prevEmeraldLightning = now - elapsed

	local emeraldLightningText = CL.count:format(self:GetRename(1296416), emeraldLightningCount)
	self:StopBar(emeraldLightningText)
	self:Message(1296416, "orange", emeraldLightningText)
	local remainingSeconds = 2 - elapsed
	if remainingSeconds > 0.3 then
		self:CastBar(1296416, remainingSeconds, 2)
		activeCastBarSpellID = 1296416
	end
	emeraldLightningCount = emeraldLightningCount + 1
	self:CDBar(1296416, 13.1 - elapsed, CL.count:format(self:GetRename(1296416), emeraldLightningCount))
	self:PlaySound(1296416, "info")
end

function mod:BreathOfDecay(elapsed) -- Breath
	elapsed = elapsed or 0
	local now = GetTime()
	if prevBreathOfDecay > 0 and now - prevBreathOfDecay < 9.5 then return end
	prevBreathOfDecay = now - elapsed
	wasBreathOfDecayCancelledByDreamlessWaking = false

	local breathOfDecayText = CL.count:format(self:GetRename(1315237), breathOfDecayCount)
	self:StopBar(breathOfDecayText)
	self:Message(1315237, "purple", breathOfDecayText)
	local remainingSeconds = 3 - elapsed
	if remainingSeconds > 0.3 then
		self:CastBar(1315237, remainingSeconds, 2)
		activeCastBarSpellID = 1315237
	end
	breathOfDecayCount = breathOfDecayCount + 1
	self:CDBar(1315237, 16.0 - elapsed, CL.count:format(self:GetRename(1315237), breathOfDecayCount))
	self:PlaySound(1315237, "warning")
end

function mod:CrushingBrambles() -- Adds
	prevCrushingBrambles = GetTime()
	local crushingBramblesText = CL.count:format(self:GetRename(1271000), crushingBramblesCount)
	self:StopBar(crushingBramblesText)
	self:Message(1271000, "yellow", crushingBramblesText)
	crushingBramblesCount = crushingBramblesCount + 1
	self:CDBar(1271000, {50.0, nil, 10}, CL.count:format(self:GetRename(1271000), crushingBramblesCount))
	self:PlaySound(1271000, "alert")
end

function mod:UnstableDream(elapsed)
	elapsed = elapsed or 0
	local now = GetTime()
	if prevUnstableDream > 0 and now - prevUnstableDream < 30 then return end
	prevUnstableDream = now - elapsed

	local unstableDreamText = self:GetRename(1270643)
	self:StopBar(unstableDreamText)
	self:Message(1270643, "cyan", unstableDreamText)
	local remainingSeconds = 5 - elapsed
	if remainingSeconds > 0.3 then
		self:CastBar(1270643, remainingSeconds, 2)
		activeCastBarSpellID = 1270643
	end
	unstableDreamCount = unstableDreamCount + 1

	self:Bar(1270648, 35.0 - elapsed, self:GetRename(1270648))
	self:ScheduleCallback(1270648, 36.0 - elapsed, function() self:DreamlessWaking(1.0) end)
	self:PlaySound(1270643, "long")
end

function mod:DreamlessWaking(offset) -- Weakened
	offset = offset or 0
	self:CancelCallback(1270648)
	self:CancelCallback(1315237)
	self:CancelCallback(1270643)
	isInUnstableDream = false
	if (activeCast.start and activeCast.spellID ~= 1296416) or (polledBoss.castStart and polledBoss.castSpellID ~= 1296416) then
		wasBreathOfDecayCancelledByDreamlessWaking = true
	end
	polledBoss.castStart = nil
	polledBoss.castSpellID = nil
	polledBoss.checkKind = nil
	polledBoss.swapStart = nil
	castCollector = {}
	castSpellIDs = {}
	activeCast = { start = nil, units = {}, spellID = nil }
	if activeCastBarSpellID then
		self:StopCastBar(activeCastBarSpellID, 2)
		activeCastBarSpellID = nil
	end
	local now = GetTime()
	prevDreamlessWaking = now - offset

	local dreamlessWakingText = self:GetRename(1270648)
	self:StopBar(dreamlessWakingText)
	self:Message(1270648, "green", dreamlessWakingText)
	self:Bar(1270648, 10.0 - offset, dreamlessWakingText)

	self:CDBar(1296416, 10.0 - offset, CL.count:format(self:GetRename(1296416), emeraldLightningCount))
	local remainingBreathSeconds = 10.0 - offset
	local breathOfDecayText = CL.count:format(self:GetRename(1315237), breathOfDecayCount)
	if not wasBreathOfDecayCancelledByDreamlessWaking and prevBreathOfDecay > 0 then
		local cooldownRemaining = 16.0 - (now - prevBreathOfDecay)
		if cooldownRemaining > remainingBreathSeconds then
			self:CDBar(1315237, {cooldownRemaining, 16.0}, breathOfDecayText)
		else
			self:CDBar(1315237, remainingBreathSeconds, breathOfDecayText)
		end
	else
		self:CDBar(1315237, remainingBreathSeconds, breathOfDecayText)
	end

	self:PlaySound(1270648, "info")
end
