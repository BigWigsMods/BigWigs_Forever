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
local RAID_UNIT_TO_TARGET = {}
for i = 1, 40 do
	RAID_UNIT_TO_TARGET["raid" .. i] = "raid" .. i .. "target"
end

local castCollector = {}
local castSpellIDs = {}
local activeCastStart = nil
local activeCastUnits = {}
local activeCastSpellID = nil
local activeCastBarText = nil
local polledBossUnits = {}
local polledBossUnit = nil
local polledBossCastBarID = nil
local polledBossCastStart = nil
local polledBossCastSpellID = nil
local polledBossIgnoredCastBarID = nil
local encounterStartTime = 0
local arcaneOrbCount = 1
local runicTempestCount = 1
local inexorableAdvanceCount = 1
local prevArcaneOrb = 0
local prevInexorableAdvance = 0
local orbInCycle = 0
local hasPendingRunicTempest = false
local lastArcaneCascadeStopTime = 0
local lastArcaneCascadeStartTime = 0
local lastPendingAdvanceYellTime = 0
local inexorableAdvanceBarMaxTime = 45.3
local runicTempestBarMaxTime = 25.1

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "Del'lynar Songwood",
})
mod.displayName = L.bossName

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	[1295752] = {CL.orb}, -- Arcane Orb (Orb)
	[1296873] = {1296873}, -- Runic Tempest
	[1297898] = {1297898}, -- Inexorable Advance
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1295651, soundOnApplied = "warning"}, -- Runic Tempest
	{1297904, soundOnApplied = "underyou", tip = CL.debuffUnderYouNote}, -- Overflowing Mana
	{1298674, soundOnApplied = "info", tip = CL.debuffHitByCastNote:format(mod:SpellName(1295752))}, -- Arcane Vulnerability
})

function mod:GetOptions()
	return {
		{1295752, "CASTBAR", "ME_ONLY_EMPHASIZE"}, -- Arcane Orb
		1296873, -- Runic Tempest
		1297898, -- Inexorable Advance (using 1297898 for icon instead of 1296945)
	}
end

--------------------------------------------------------------------------------
-- Initialization
--

local function pollRaidTargetsCallback()
	mod:PollRaidTargets()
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
	castSpellIDs = {}
	activeCastStart = nil
	activeCastUnits = {}
	activeCastSpellID = nil
	activeCastBarText = nil
	polledBossUnits = {}
	polledBossUnit = nil
	polledBossCastBarID = nil
	polledBossCastStart = nil
	polledBossCastSpellID = nil
	polledBossIgnoredCastBarID = nil
	encounterStartTime = GetTime()
	arcaneOrbCount = 1
	runicTempestCount = 1
	inexorableAdvanceCount = 1
	prevArcaneOrb = 0
	prevInexorableAdvance = 0
	orbInCycle = 0
	hasPendingRunicTempest = false
	lastArcaneCascadeStopTime = 0
	lastArcaneCascadeStartTime = 0
	lastPendingAdvanceYellTime = 0
	inexorableAdvanceBarMaxTime = 45.3
	runicTempestBarMaxTime = 25.1

	self:CDBar(1295752, 18.2, CL.count:format(self:GetRename(1295752), arcaneOrbCount)) -- Arcane Orb
	self:Bar(1296873, 25.1, CL.count:format(self:GetRename(1296873), runicTempestCount)) -- Runic Tempest
	self:CDBar(1297898, 45.3, CL.count:format(self:GetRename(1297898), inexorableAdvanceCount)) -- Inexorable Advance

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

local function getActiveCastUnit()
	for trackedCastBarID, unit in next, activeCastUnits do
		local _, _, _, _, _, _, _, _, _, currentCastBarID = UnitCastingInfo(unit)
		if currentCastBarID == trackedCastBarID then
			return unit
		end
		activeCastUnits[trackedCastBarID] = nil
		castCollector[trackedCastBarID] = nil
		castSpellIDs[trackedCastBarID] = nil
	end
	activeCastStart = nil
	activeCastUnits = {}
	activeCastSpellID = nil
	return nil
end

local function clearCastEntry(castBarID)
	if not castBarID then return end
	local castStart = castCollector[castBarID]
	castCollector[castBarID] = nil
	castSpellIDs[castBarID] = nil
	activeCastUnits[castBarID] = nil
	if castStart and activeCastStart == castStart then
		if getActiveCastUnit() then
			return
		end
		if activeCastBarText then
			mod:StopCastBar(activeCastBarText)
			activeCastBarText = nil
		end
		castCollector = {}
		castSpellIDs = {}
	end
end

local function stopEncounterBars()
	mod:StopBar(CL.count:format(mod:GetRename(1295752), arcaneOrbCount))
	mod:StopBar(CL.count:format(mod:GetRename(1296873), runicTempestCount))
	mod:StopBar(CL.count:format(mod:GetRename(1297898), inexorableAdvanceCount))
end

local function handleBossCastStart(now, offset, unit)
	if UnitSpellTargetName(unit) ~= nil then
		local castStart = now - offset
		if prevArcaneOrb == 0 or castStart - prevArcaneOrb > 15 then
			mod:ArcaneOrb(offset, unit)
			return 1295752
		end
	else
		stopEncounterBars()
		return 1297971
	end
	return nil
end

function mod:UNIT_SPELLCAST_START(_, unit, castGUID, _, castBarID)
	if not castBarID or castCollector[castBarID] or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

	local now = GetTime()
	if not castGUID then
		if activeCastStart and now - activeCastStart < 4.5 then
			castCollector[castBarID] = activeCastStart
			castSpellIDs[castBarID] = activeCastSpellID
			activeCastUnits[castBarID] = unit
		elseif polledBossCastStart and now - polledBossCastStart < 4.5 then
			activeCastStart = polledBossCastStart
			activeCastUnits = { [castBarID] = unit }
			activeCastSpellID = polledBossCastSpellID
			castCollector = { [castBarID] = polledBossCastStart }
			castSpellIDs = { [castBarID] = polledBossCastSpellID }
			polledBossCastStart = nil
			polledBossCastSpellID = nil
		end
		return
	end

	if activeCastStart and now - activeCastStart < 0.8 then
		castCollector[castBarID] = activeCastStart
		castSpellIDs[castBarID] = activeCastSpellID
		activeCastUnits[castBarID] = unit
		return
	end

	if polledBossCastStart and now - polledBossCastStart < 0.8 and polledBossCastSpellID then
		activeCastStart = polledBossCastStart
		activeCastUnits = { [castBarID] = unit }
		activeCastSpellID = polledBossCastSpellID
		castCollector = { [castBarID] = polledBossCastStart }
		castSpellIDs = { [castBarID] = polledBossCastSpellID }
		polledBossCastStart = nil
		polledBossCastSpellID = nil
		return
	end
	polledBossCastStart = nil
	polledBossCastSpellID = nil

	activeCastStart = now
	activeCastUnits = { [castBarID] = unit }
	activeCastSpellID = nil
	activeCastBarText = nil
	castCollector = { [castBarID] = now }
	castSpellIDs = {}

	local castSpellID = handleBossCastStart(now, 0, unit)
	activeCastSpellID = castSpellID
	castSpellIDs[castBarID] = castSpellID
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local castStart = castCollector[castBarID]
	if not castStart then return end
	local castSpellID = castSpellIDs[castBarID]
	activeCastStart = nil
	activeCastUnits = {}
	activeCastSpellID = nil
	activeCastBarText = nil
	castCollector = {}
	castSpellIDs = {}
	if castSpellID then return end

	local castDuration = GetTime() - castStart
	if castDuration >= 2.8 and castDuration < 4.2 and UnitSpellTargetName(unit) ~= nil then
		self:ArcaneOrb(castDuration, unit)
	end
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
	if orbInCycle == 2 and prevArcaneOrb > 0 and now - prevArcaneOrb >= 6.0 and now - prevArcaneOrb <= 9.5 and lastArcaneCascadeStopTime > 0 and now - lastArcaneCascadeStopTime >= 0.5 and now - lastArcaneCascadeStopTime <= 1.8 then
		runicTempestCount = runicTempestCount + 1
		self:Bar(1297898, {5.0, inexorableAdvanceBarMaxTime}, CL.count:format(self:GetRename(1297898), inexorableAdvanceCount))
	end
end

function mod:UNIT_SPELLCAST_CHANNEL_STOP(_, unit)
	if self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) or UnitIsDead(unit) then return end
	local now = GetTime()
	if now - lastArcaneCascadeStopTime < 2.0 then return end
	lastArcaneCascadeStopTime = now
	if lastPendingAdvanceYellTime > 0 and now - lastPendingAdvanceYellTime <= 0.6 then
		lastPendingAdvanceYellTime = 0
		self:InexorableAdvance(0)
	end
end

function mod:CHAT_MSG_MONSTER_YELL()
	local now = GetTime()
	if (activeCastStart and now - activeCastStart < 4.0) or (polledBossCastStart and now - polledBossCastStart < 4.0) or (prevArcaneOrb > 0 and now - prevArcaneOrb < 4.0) then return end
	if prevInexorableAdvance == 0 then
		if now - encounterStartTime < 38 then return end
	elseif now - prevInexorableAdvance < 45 then
		return
	end
	if lastArcaneCascadeStopTime > 0 and now - lastArcaneCascadeStopTime <= 0.6 then
		self:InexorableAdvance(now - lastArcaneCascadeStopTime)
	else
		lastPendingAdvanceYellTime = now
	end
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
		polledBossCastSpellID = nil
		if polledBossUnit and UnitCanAttack("player", polledBossUnit) and self:UnitLevel(polledBossUnit) == -1 and not UnitIsDead(polledBossUnit) then
			local _, _, _, _, _, _, _, _, _, directCastBarID = UnitCastingInfo(polledBossUnit)
			polledBossCastBarID = directCastBarID
			polledBossIgnoredCastBarID = directCastBarID
		end
	else
		local isBossValid = polledBossUnit and UnitCanAttack("player", polledBossUnit) and self:UnitLevel(polledBossUnit) == -1 and not UnitIsDead(polledBossUnit)
		if not isBossValid then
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
				polledBossUnit = nil
				polledBossCastBarID = nil
				polledBossCastStart = nil
				polledBossCastSpellID = nil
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
						polledBossCastSpellID = handleBossCastStart(now, 0.1, polledBossUnit)
					elseif currentCastBarID ~= polledBossCastBarID then
						polledBossCastBarID = currentCastBarID
					end
				end
			else
				polledBossIgnoredCastBarID = nil
				if polledBossCastStart then
					local castDuration = (now - 0.1) - polledBossCastStart
					local elapsedFromStart = now - polledBossCastStart
					local castSpellID = polledBossCastSpellID
					polledBossCastStart = nil
					polledBossCastBarID = nil
					polledBossCastSpellID = nil
					activeCastBarText = nil
					if not castSpellID and castDuration >= 2.8 and castDuration < 4.2 and UnitSpellTargetName(polledBossUnit) ~= nil then
						self:ArcaneOrb(elapsedFromStart, polledBossUnit)
					end
				end
			end
		end
	end

	if next(polledBossUnits) then
		self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
	end
end

function mod:ArcaneOrb(offset, unit)
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevArcaneOrb > 0 and castStart - prevArcaneOrb < 15 then return end
	local isFirstOrbInCycle = orbInCycle == 0 or (prevArcaneOrb > 0 and castStart - prevArcaneOrb >= 27.0)
	prevArcaneOrb = castStart

	local arcaneOrbText = self:GetRename(1295752)
	local text = CL.count:format(arcaneOrbText, arcaneOrbCount)
	self:StopBar(text)
	self:SecretTargetMessage(1295752, "red", unit, text)
	if offset < 3.0 then
		self:CastBar(1295752, 3.5 - offset, text)
		activeCastBarText = text
	end
	self:PlaySound(1295752, "warning")

	if isFirstOrbInCycle and orbInCycle > 0 then
		inexorableAdvanceCount = inexorableAdvanceCount + 1
		if hasPendingRunicTempest then
			runicTempestCount = runicTempestCount + 1
			hasPendingRunicTempest = false
		end
	end

	arcaneOrbCount = arcaneOrbCount + 1
	local nextArcaneOrbText = CL.count:format(arcaneOrbText, arcaneOrbCount)
	if isFirstOrbInCycle then
		orbInCycle = 1
		hasPendingRunicTempest = true
		self:CDBar(1295752, 20.2 - offset, nextArcaneOrbText)
		self:Bar(1296873, {6.0 - offset, runicTempestBarMaxTime}, CL.count:format(self:GetRename(1296873), runicTempestCount))
		self:CDBar(1297898, {26.6 - offset, inexorableAdvanceBarMaxTime}, CL.count:format(self:GetRename(1297898), inexorableAdvanceCount))
	else
		orbInCycle = 2
		if hasPendingRunicTempest then
			runicTempestCount = runicTempestCount + 1
			hasPendingRunicTempest = false
		end
		self:CDBar(1295752, 37.4 - offset, nextArcaneOrbText)
		self:Bar(1297898, {6.0 - offset, inexorableAdvanceBarMaxTime}, CL.count:format(self:GetRename(1297898), inexorableAdvanceCount))
	end
end

function mod:InexorableAdvance(offset)
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevInexorableAdvance > 0 and castStart - prevInexorableAdvance < 30 then return end
	prevInexorableAdvance = castStart
	lastPendingAdvanceYellTime = 0

	local hadSecondOrb = orbInCycle >= 2
	orbInCycle = 0
	if hasPendingRunicTempest then
		runicTempestCount = runicTempestCount + 1
		hasPendingRunicTempest = false
	end

	local inexorableAdvanceText = self:GetRename(1297898)
	local text = CL.count:format(inexorableAdvanceText, inexorableAdvanceCount)
	self:StopBar(text)
	self:Message(1297898, "orange", text)
	self:PlaySound(1297898, "long")
	inexorableAdvanceCount = inexorableAdvanceCount + 1

	local nextArcaneOrbCooldown = 31.4 - offset
	self:CDBar(1295752, hadSecondOrb and {nextArcaneOrbCooldown, 37.4} or nextArcaneOrbCooldown, CL.count:format(self:GetRename(1295752), arcaneOrbCount))
	runicTempestBarMaxTime = 38.6
	self:Bar(1296873, 38.6 - offset, CL.count:format(self:GetRename(1296873), runicTempestCount))
	inexorableAdvanceBarMaxTime = 55.6
	self:CDBar(1297898, 55.6 - offset, CL.count:format(inexorableAdvanceText, inexorableAdvanceCount))
end
