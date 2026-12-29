--------------------------------------------------------------------------------
-- Module Declaration
--

local mod, CL = BigWigs:NewBoss("Del'lynar Songwood", 3052)
if not mod then return end
mod:RegisterEnableMob(259911) -- Del'lynar Songwood
mod:SetEncounterID(3487)
mod:SetAllowWin(true)

--------------------------------------------------------------------------------
-- Locals
--

local RAID_TARGET_POLL_CALLBACK_ID = 1

local castCollector = {}
local activeCast = {
	start = nil,
	units = {},
	spellID = nil,
}
local isArcaneOrbCastBarActive = false
local availableBossUnits = {}
local polledBoss = {
	unit = nil,
	castBarID = nil,
	castStart = nil,
	castSpellID = nil,
	ignoredCastBarID = nil,
}
local encounterStartTime = 0
local arcaneOrbCount = 1
local runicTempestCount = 1
local inexorableAdvanceCount = 1
local prevArcaneOrb = 0
local prevInexorableAdvance = 0
local arcaneOrbInCycle = 0
local hasPendingRunicTempest = false
local lastArcaneCascadeStopTime = 0
local lastArcaneCascadeStartTime = 0
local lastPendingInexorableAdvanceYellTime = 0
local groupAuraTimes = {}
local inexorableAdvanceBarMaxTime = 42.2
local runicTempestBarMaxTime = 25.1
local isOpenPortalTriggered = false

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "Del'lynar Songwood",
	["1296945_icon"] = 1297898, -- 1296945 has a gear icon (136243)
})
mod.displayName = L.bossName

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	[1295752] = {CL.orb, CL.cast:format(CL.orb), notes = {CL.generalNote, CL.castTimerNote}, original = {1295752, CL.cast:format(mod:SpellName(1295752))}}, -- Arcane Orb (Orb)
	[1296873] = {1296873}, -- Runic Tempest
	[1296945] = {CL.teleport}, -- Inexorable Advance (Teleport)
	[1297971] = {CL.you_win or "You win", notes = {CL.timerNote}}, -- Open Portal (You win)
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1295651, soundOnApplied = "warning"}, -- Runic Tempest
	{1297904, soundOnApplied = "underyou", note = CL.pools, tip = CL.debuffUnderYouNote}, -- Overflowing Mana (Pools)
	{1298674, soundOnApplied = "info", tip = CL.debuffHitByCastNote:format(mod:SpellName(1295752))}, -- Arcane Vulnerability
	{1297966, soundOnApplied = "none", mechanic = "stunned"}, -- Time Stop
})

function mod:GetOptions()
	return {
		{1295752, "CASTBAR", "ME_ONLY_EMPHASIZE"}, -- Arcane Orb (Orb)
		1296873, -- Runic Tempest
		1296945, -- Inexorable Advance (Teleport)
		1297971, -- Open Portal (You win)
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
	local groupTargets, count = mod:GetGroupTargetList()
	for i = 1, count do
		local scanUnit = groupTargets[i]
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
	activeCast = { units = {} }
	isArcaneOrbCastBarActive = false
	availableBossUnits = {}
	polledBoss = {}
	encounterStartTime = GetTime()
	arcaneOrbCount = 1
	runicTempestCount = 1
	inexorableAdvanceCount = 1
	prevArcaneOrb = 0
	prevInexorableAdvance = 0
	arcaneOrbInCycle = 0
	hasPendingRunicTempest = false
	lastArcaneCascadeStopTime = 0
	lastArcaneCascadeStartTime = 0
	lastPendingInexorableAdvanceYellTime = 0
	groupAuraTimes = {}
	inexorableAdvanceBarMaxTime = 42.2
	runicTempestBarMaxTime = 25.1
	isOpenPortalTriggered = false

	self:CDBar(1295752, 18.0, CL.count:format(self:GetRename(1295752), arcaneOrbCount)) -- Arcane Orb
	self:Bar(1296873, 25.1, CL.count:format(self:GetRename(1296873), runicTempestCount)) -- Runic Tempest
	self:CDBar(1296945, 42.2, CL.count:format(self:GetRename(1296945), inexorableAdvanceCount), L["1296945_icon"]) -- Inexorable Advance

	scanRaidTargets()

	self:RegisterEvent("UNIT_SPELLCAST_START")
	self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	self:RegisterEvent("UNIT_SPELLCAST_STOP")
	self:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED")
	self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_START")
	self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_STOP")
	self:RegisterEvent("CHAT_MSG_MONSTER_YELL")
	self:RegisterEvent("UNIT_TARGET")
	self:RegisterUnitEvent("UNIT_AURA", nil, "raid1", "raid2", "raid3", "raid4", "raid5", "raid6", "raid7", "raid8", "raid9", "raid10")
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

local function clearCastEntry(castBarID)
	if not castBarID then return end
	local castStart = castCollector[castBarID]
	castCollector[castBarID] = nil
	activeCast.units[castBarID] = nil
	if castStart and activeCast.start == castStart then
		if getActiveCastUnit() then
			return
		end
		if isArcaneOrbCastBarActive then
			mod:StopCastBar(1295752, 2)
			isArcaneOrbCastBarActive = false
		end
		castCollector = {}
	end
end

local function handleBossCastStart(now, offset, unit)
	if UnitSpellTargetName(unit) ~= nil then
		local castStart = now - offset
		if prevArcaneOrb == 0 or castStart - prevArcaneOrb > 15 then
			mod:ArcaneOrb(offset, unit)
			return 1295752
		end
	else
		mod:OpenPortal(offset)
		return 1297971
	end
	return nil
end

function mod:UNIT_SPELLCAST_START(_, unit, castGUID, _, castBarID)
	if not castBarID or castCollector[castBarID] or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

	local now = GetTime()
	if not castGUID then
		if activeCast.start and now - activeCast.start < 4.5 then
			castCollector[castBarID] = activeCast.start
			activeCast.units[castBarID] = unit
		elseif polledBoss.castStart and now - polledBoss.castStart < 4.5 then
			activeCast = {
				start = polledBoss.castStart,
				units = { [castBarID] = unit },
				spellID = polledBoss.castSpellID,
			}
			castCollector = { [castBarID] = polledBoss.castStart }
			polledBoss.castStart = nil
			polledBoss.castSpellID = nil
		end
		return
	end

	if activeCast.start and now - activeCast.start < 0.8 then
		castCollector[castBarID] = activeCast.start
		activeCast.units[castBarID] = unit
		return
	end

	if polledBoss.castStart and now - polledBoss.castStart < 0.8 and polledBoss.castSpellID then
		activeCast = {
			start = polledBoss.castStart,
			units = { [castBarID] = unit },
			spellID = polledBoss.castSpellID,
		}
		castCollector = { [castBarID] = polledBoss.castStart }
		polledBoss.castStart = nil
		polledBoss.castSpellID = nil
		return
	end
	polledBoss.castStart = nil
	polledBoss.castSpellID = nil

	activeCast = {
		start = now,
		units = { [castBarID] = unit },
	}
	isArcaneOrbCastBarActive = false
	castCollector = { [castBarID] = now }

	local castSpellID = handleBossCastStart(now, 0, unit)
	activeCast.spellID = castSpellID
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	if not castCollector[castBarID] then return end
	activeCast = { units = {} }
	isArcaneOrbCastBarActive = false
	castCollector = {}
end

function mod:UNIT_SPELLCAST_STOP(_, _, _, _, castBarID)
	clearCastEntry(castBarID)
end

function mod:UNIT_SPELLCAST_INTERRUPTED(_, _, _, _, _, castBarID)
	clearCastEntry(castBarID)
end

function mod:UNIT_SPELLCAST_CHANNEL_START(_, unit)
	if self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) or UnitIsDead(unit) then return end
	local now = GetTime()
	if now - lastArcaneCascadeStartTime < 2.0 then return end
	lastArcaneCascadeStartTime = now
	if arcaneOrbInCycle == 2 and prevArcaneOrb > 0 and now - prevArcaneOrb >= 6.0 and now - prevArcaneOrb <= 9.5 and lastArcaneCascadeStopTime > 0 and now - lastArcaneCascadeStopTime >= 0.5 and now - lastArcaneCascadeStopTime <= 1.8 then
		runicTempestCount = runicTempestCount + 1
		self:CDBar(1296945, {3.8, inexorableAdvanceBarMaxTime}, CL.count:format(self:GetRename(1296945), inexorableAdvanceCount), L["1296945_icon"])
	end
end

function mod:UNIT_SPELLCAST_CHANNEL_STOP(_, unit)
	if self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) or UnitIsDead(unit) then return end
	local now = GetTime()
	if now - lastArcaneCascadeStopTime < 0.5 then return end
	lastArcaneCascadeStopTime = now
	if lastPendingInexorableAdvanceYellTime > 0 and now - lastPendingInexorableAdvanceYellTime <= 0.6 then
		lastPendingInexorableAdvanceYellTime = 0
		self:InexorableAdvance(0)
	end
end

function mod:UNIT_AURA(_, unit)
	local now = GetTime()
	local prevTime = groupAuraTimes[unit]
	if prevTime and lastArcaneCascadeStopTime > 0 and math.abs(prevTime - lastArcaneCascadeStopTime) <= 0.15 and now - lastArcaneCascadeStopTime <= 0.6 then
		return
	end
	groupAuraTimes[unit] = now
end

function mod:CHAT_MSG_MONSTER_YELL()
	local now = GetTime()
	if (activeCast.start and now - activeCast.start < 4.0) or (polledBoss.castStart and now - polledBoss.castStart < 4.0) or (prevArcaneOrb > 0 and now - prevArcaneOrb < 4.0) then return end
	if prevInexorableAdvance == 0 then
		if now - encounterStartTime < 41.5 then return end
	elseif now - prevInexorableAdvance < 55.0 then
		return
	end
	if lastArcaneCascadeStopTime > 0 and now - lastArcaneCascadeStopTime <= 0.6 then
		if now - lastArcaneCascadeStopTime > 0.25 then
			local aliveCount = 0
			local matchedCount = 0
			for groupUnit in self:IterateGroup() do
				if not self:UnitIsDeadOrGhost(groupUnit) then
					aliveCount = aliveCount + 1
					local updatedAt = groupAuraTimes[groupUnit]
					if updatedAt and math.abs(updatedAt - lastArcaneCascadeStopTime) <= 0.15 then
						matchedCount = matchedCount + 1
					end
				end
			end
			if aliveCount >= 2 and matchedCount * 5 >= aliveCount * 4 then
				return
			end
		end
		self:InexorableAdvance(now - lastArcaneCascadeStopTime)
	else
		lastPendingInexorableAdvanceYellTime = now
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
		if polledBoss.unit and UnitCanAttack("player", polledBoss.unit) and self:UnitLevel(polledBoss.unit) == -1 and not UnitIsDead(polledBoss.unit) then
			local directCastBarID = self:UnitCastBarID(polledBoss.unit)
			polledBoss.castBarID = directCastBarID
			polledBoss.ignoredCastBarID = directCastBarID
		end
	else
		local isBossValid = polledBoss.unit and UnitCanAttack("player", polledBoss.unit) and self:UnitLevel(polledBoss.unit) == -1 and not UnitIsDead(polledBoss.unit)
		if not isBossValid then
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
						polledBoss.castSpellID = handleBossCastStart(now, 0.1, polledBoss.unit)
					elseif currentCastBarID ~= polledBoss.castBarID then
						polledBoss.castBarID = currentCastBarID
					end
				end
			else
				polledBoss.ignoredCastBarID = nil
				if polledBoss.castStart then
					polledBoss.castStart = nil
					polledBoss.castBarID = nil
					polledBoss.castSpellID = nil
					isArcaneOrbCastBarActive = false
				end
			end
		end
	end

	if next(availableBossUnits) then
		self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
	end
end

function mod:ArcaneOrb(offset, unit) -- Orb
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevArcaneOrb > 0 and castStart - prevArcaneOrb < 15 then return end
	local isFirstArcaneOrbInCycle = arcaneOrbInCycle == 0 or (prevArcaneOrb > 0 and castStart - prevArcaneOrb >= 27.0)
	prevArcaneOrb = castStart

	local arcaneOrbText = CL.count:format(self:GetRename(1295752), arcaneOrbCount)
	self:StopBar(arcaneOrbText)
	self:SecretTargetMessage(1295752, "red", unit, arcaneOrbText)
	if offset < 3.0 then
		self:CastBar(1295752, 3.5 - offset, 2)
		isArcaneOrbCastBarActive = true
	end
	self:PlaySound(1295752, "warning")

	if isFirstArcaneOrbInCycle and arcaneOrbInCycle > 0 then
		inexorableAdvanceCount = inexorableAdvanceCount + 1
		if hasPendingRunicTempest then
			runicTempestCount = runicTempestCount + 1
			hasPendingRunicTempest = false
		end
	end

	arcaneOrbCount = arcaneOrbCount + 1
	if isFirstArcaneOrbInCycle then
		arcaneOrbInCycle = 1
		hasPendingRunicTempest = true
		self:CDBar(1295752, 20.2 - offset, CL.count:format(self:GetRename(1295752), arcaneOrbCount))
		self:Bar(1296873, {5.6 - offset, runicTempestBarMaxTime}, CL.count:format(self:GetRename(1296873), runicTempestCount))
		self:CDBar(1296945, {21.8 - offset, inexorableAdvanceBarMaxTime}, CL.count:format(self:GetRename(1296945), inexorableAdvanceCount), L["1296945_icon"])
	else
		arcaneOrbInCycle = 2
		if hasPendingRunicTempest then
			runicTempestCount = runicTempestCount + 1
			hasPendingRunicTempest = false
		end
		self:CDBar(1295752, 37.4 - offset, CL.count:format(self:GetRename(1295752), arcaneOrbCount))
		self:CDBar(1296945, {5.2 - offset, inexorableAdvanceBarMaxTime}, CL.count:format(self:GetRename(1296945), inexorableAdvanceCount), L["1296945_icon"])
	end
end

function mod:InexorableAdvance(offset) -- Teleport
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevInexorableAdvance > 0 and castStart - prevInexorableAdvance < 30 then return end
	prevInexorableAdvance = castStart
	lastPendingInexorableAdvanceYellTime = 0

	local hadSecondArcaneOrb = arcaneOrbInCycle >= 2
	arcaneOrbInCycle = 0
	if hasPendingRunicTempest then
		runicTempestCount = runicTempestCount + 1
		hasPendingRunicTempest = false
	end

	local inexorableAdvanceText = CL.count:format(self:GetRename(1296945), inexorableAdvanceCount)
	self:StopBar(inexorableAdvanceText)
	self:Message(1296945, "orange", inexorableAdvanceText, L["1296945_icon"])
	self:PlaySound(1296945, "long")
	inexorableAdvanceCount = inexorableAdvanceCount + 1

	local nextArcaneOrbCooldown = 31.4 - offset
	self:CDBar(1295752, hadSecondArcaneOrb and {nextArcaneOrbCooldown, 37.4} or nextArcaneOrbCooldown, CL.count:format(self:GetRename(1295752), arcaneOrbCount))
	runicTempestBarMaxTime = 38.6
	self:Bar(1296873, 38.6 - offset, CL.count:format(self:GetRename(1296873), runicTempestCount))
	inexorableAdvanceBarMaxTime = 55.6
	self:CDBar(1296945, 55.6 - offset, CL.count:format(self:GetRename(1296945), inexorableAdvanceCount), L["1296945_icon"])
end

function mod:OpenPortal(offset) -- You win
	if isOpenPortalTriggered then return end
	isOpenPortalTriggered = true
	self:StopBar(CL.count:format(self:GetRename(1295752), arcaneOrbCount))
	self:StopBar(CL.count:format(self:GetRename(1296873), runicTempestCount))
	self:StopBar(CL.count:format(self:GetRename(1296945), inexorableAdvanceCount))
	self:CDBar(1297971, 8.4 - (offset or 0), self:GetRename(1297971))
end
