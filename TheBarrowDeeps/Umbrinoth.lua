--------------------------------------------------------------------------------
-- Module Declaration
--

local mod, CL = BigWigs:NewBoss("Umbrinoth", 3052)
if not mod then return end
mod:RegisterEnableMob(259913) -- Umbrinoth
mod:SetEncounterID(3488)
mod:SetAllowWin(true)

--------------------------------------------------------------------------------
-- Locals
--

local NETHER_TEAR_CHECK_CALLBACK_ID = 1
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
local infernalSlashCount = 1
local marksOfTheLegionCount = 1
local rainOfChaosCount = 1
local netherTearCount = 1
local prevInfernalSlash = 0
local prevRainOfChaos = 0
local prevNetherTear = 0
local nextInfernalSlashTime = 0
local nextRainOfChaosTime = 0
local prevMarksOfTheLegionTime = 0
local nextMarksOfTheLegionTime = 0

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "Umbrinoth",
})
mod.displayName = L.bossName

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	[1295903] = {CL.soak}, -- Infernal Slash (Soak)
	[1296016] = {CL.marks}, -- Marks of the Legion (Marks)
	[1295719] = {1295719}, -- Rain of Chaos
	[1295984] = {CL.portal}, -- Nether Tear (Portal)
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1295687, soundOnApplied = "info", soundOnAppliedDose = "warning", tip = CL.debuffHitByCastNote:format(mod:SpellName(1295903))}, -- Infernal Slash
	{1295704, soundOnApplied = "warning", dispel = "curse"}, -- Mark of Doom
	{1295767, soundOnApplied = "warning", dispel = "magic"}, -- Mark of Chaos
	{1295809, soundOnApplied = "underyou", tip = CL.debuffUnderYouNote}, -- Mark of Chaos
	{1295722, soundOnApplied = "underyou", tip = CL.debuffUnderYouNote}, -- Rain of Chaos
})

function mod:GetOptions()
	return {
		{1295903, "CASTBAR"}, -- Infernal Slash
		1296016, -- Marks of the Legion
		{1295719, "CASTBAR"}, -- Rain of Chaos
		{1295984, "CASTBAR"}, -- Nether Tear
	}
end

--------------------------------------------------------------------------------
-- Initialization
--

local function pollRaidTargetsCallback()
	mod:PollRaidTargets()
end

local function checkNetherTearCallback()
	mod:CheckNetherTear()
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
	infernalSlashCount = 1
	marksOfTheLegionCount = 1
	rainOfChaosCount = 1
	netherTearCount = 1
	prevInfernalSlash = 0
	prevRainOfChaos = 0
	prevNetherTear = 0
	prevMarksOfTheLegionTime = 0

	local now = GetTime()
	nextInfernalSlashTime = now + 10.0
	nextMarksOfTheLegionTime = now + 15.6
	nextRainOfChaosTime = now + 30.2

	local slashText = CL.count:format(self:GetRename(1295903), infernalSlashCount)
	self:CDBar(1295903, 10.0, slashText) -- Infernal Slash

	local marksText = CL.count:format(self:GetRename(1296016), marksOfTheLegionCount)
	self:Bar(1296016, 15.6, marksText) -- Marks of the Legion
	self:ScheduleCallbackAt(1296016, nextMarksOfTheLegionTime, function() self:MarksOfTheLegionTimer() end)

	local rainText = CL.count:format(self:GetRename(1295719), rainOfChaosCount)
	self:CDBar(1295719, 30.2, rainText) -- Rain of Chaos

	scanRaidTargets()

	self:RegisterEvent("UNIT_SPELLCAST_START")
	self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	self:RegisterEvent("UNIT_SPELLCAST_STOP")
	self:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED")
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
	local wasHandled = castHandled[castBarID] or activeCastHandled
	castCollector[castBarID] = nil
	castHandled[castBarID] = nil
	activeCastUnits[castBarID] = nil
	if castStart and activeCastStart == castStart then
		if getActiveCastUnit() then
			return
		end
		mod:CancelCallback(NETHER_TEAR_CHECK_CALLBACK_ID)
		if activeCastBarMsg then
			mod:StopCastBar(activeCastBarMsg)
			activeCastBarMsg = nil
		end
		if wasHandled == 1295903 then
			prevInfernalSlash = 0
		end
		castCollector = {}
		castHandled = {}
	end
end

local function extendInfernalSlashBar(minRemaining, now)
	if minRemaining > 0 and nextInfernalSlashTime - now < minRemaining then
		nextInfernalSlashTime = now + minRemaining
		local slashText = CL.count:format(mod:GetRename(1295903), infernalSlashCount)
		local maxTime = infernalSlashCount == 1 and 10.0 or 16.9
		mod:CDBar(1295903, {minRemaining, maxTime}, slashText)
	end
end

local function extendMarksOfTheLegionBar(castStart, lockEnd, now)
	if nextMarksOfTheLegionTime > 0 then
		if nextMarksOfTheLegionTime >= castStart - 0.5 and nextMarksOfTheLegionTime < lockEnd then
			nextMarksOfTheLegionTime = lockEnd
			local remaining = nextMarksOfTheLegionTime - now
			if remaining > 0 then
				local marksMsg = CL.count:format(mod:GetRename(1296016), marksOfTheLegionCount)
				local maxTime = marksOfTheLegionCount == 1 and 15.6 or 40.1
				mod:Bar(1296016, {remaining, maxTime}, marksMsg)
				mod:ScheduleCallbackAt(1296016, nextMarksOfTheLegionTime, function() mod:MarksOfTheLegionTimer() end)
			end
		elseif prevMarksOfTheLegionTime > 0 and prevMarksOfTheLegionTime >= castStart - 0.5 and prevMarksOfTheLegionTime < lockEnd then
			prevMarksOfTheLegionTime = lockEnd
			nextMarksOfTheLegionTime = prevMarksOfTheLegionTime + 40.1
			local remaining = nextMarksOfTheLegionTime - now
			if remaining > 0 then
				local marksMsg = CL.count:format(mod:GetRename(1296016), marksOfTheLegionCount)
				mod:Bar(1296016, {remaining, 40.1}, marksMsg)
				mod:ScheduleCallbackAt(1296016, nextMarksOfTheLegionTime, function() mod:MarksOfTheLegionTimer() end)
			end
		end
	end
end

local function handleBossCastStart(offset, unit)
	if UnitSpellTargetName(unit) ~= nil then
		mod:InfernalSlash(offset, unit)
		return 1295903
	end
	return nil
end

function mod:UNIT_SPELLCAST_START(_, unit, castGUID, _, castBarID)
	if not castBarID or castCollector[castBarID] or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

	local now = GetTime()
	if not castGUID then
		if activeCastStart and now - activeCastStart < 4.0 then
			castCollector[castBarID] = activeCastStart
			castHandled[castBarID] = activeCastHandled
			activeCastUnits[castBarID] = unit
		elseif polledBossCastStart and now - polledBossCastStart < 4.0 then
			activeCastStart = polledBossCastStart
			activeCastUnits = { [castBarID] = unit }
			activeCastHandled = polledBossCastHandled
			castCollector = { [castBarID] = polledBossCastStart }
			castHandled = { [castBarID] = polledBossCastHandled }
			polledBossCastStart = nil
			polledBossCastHandled = nil
			if not activeCastHandled then
				local remaining = 0.75 - (now - activeCastStart)
				self:ScheduleCallback(NETHER_TEAR_CHECK_CALLBACK_ID, remaining > 0.05 and remaining or 0.05, checkNetherTearCallback)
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

	self:CancelCallback(NETHER_TEAR_CHECK_CALLBACK_ID)
	activeCastStart = now
	activeCastUnits = { [castBarID] = unit }
	activeCastHandled = nil
	activeCastBarMsg = nil
	castCollector = { [castBarID] = now }
	castHandled = {}

	local handled = handleBossCastStart(0, unit)
	if handled then
		activeCastHandled = handled
		castHandled[castBarID] = handled
	else
		self:ScheduleCallback(NETHER_TEAR_CHECK_CALLBACK_ID, 0.75, checkNetherTearCallback)
	end
end

function mod:CheckNetherTear()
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
	activeCastHandled = 1295984
	for trackedCastBarID in next, activeCastUnits do
		castHandled[trackedCastBarID] = 1295984
	end
	local elapsed = GetTime() - activeCastStart
	self:NetherTear(elapsed)
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local castStart = castCollector[castBarID]
	if not castStart then return end
	local handled = castHandled[castBarID] or activeCastHandled
	self:CancelCallback(NETHER_TEAR_CHECK_CALLBACK_ID)
	activeCastStart = nil
	activeCastUnits = {}
	activeCastHandled = nil
	activeCastBarMsg = nil
	castCollector = {}
	castHandled = {}

	if not handled then
		local castDuration = GetTime() - castStart
		if castDuration >= 1.5 then
			self:NetherTear(castDuration)
		else
			self:RainOfChaos(castDuration)
		end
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
						polledBossCastHandled = handleBossCastStart(0.1, polledBossUnit)
					elseif currentCastBarID ~= polledBossCastBarID then
						polledBossCastBarID = currentCastBarID
					end
					if not polledBossCastHandled and now - polledBossCastStart >= 0.75 then
						polledBossCastHandled = 1295984
						local elapsed = now - polledBossCastStart
						self:NetherTear(elapsed)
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
						if castDuration >= 2.2 then
							self:NetherTear(elapsedFromStart)
						elseif castDuration >= 0.2 then
							self:RainOfChaos(elapsedFromStart)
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

function mod:InfernalSlash(offset, unit)
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevInfernalSlash > 0 and castStart - prevInfernalSlash < 5 then return end
	prevInfernalSlash = castStart

	local rename = self:GetRename(1295903)
	local msg = CL.count:format(rename, infernalSlashCount)
	self:StopBar(msg)
	self:SecretTargetMessage(1295903, "purple", unit, msg)
	if offset < 1.2 then
		self:CastBar(1295903, 1.5 - offset, msg)
		activeCastBarMsg = msg
	end
	infernalSlashCount = infernalSlashCount + 1
	local nextCd = 16.9 - offset
	nextInfernalSlashTime = now + nextCd
	local nextText = CL.count:format(rename, infernalSlashCount)
	self:CDBar(1295903, nextCd, nextText)
	self:PlaySound(1295903, "warning")

	extendMarksOfTheLegionBar(castStart, castStart + 2.2, now)
end

function mod:RainOfChaos(offset)
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevRainOfChaos > 0 and castStart - prevRainOfChaos < 15 then return end
	prevRainOfChaos = castStart

	local rename = self:GetRename(1295719)
	local msg = CL.count:format(rename, rainOfChaosCount)
	self:StopBar(msg)
	self:Message(1295719, "orange", msg)
	local activeDuration = 6.5 - offset
	if activeDuration > 0.3 then
		self:CastBar(1295719, activeDuration, msg)
	end
	rainOfChaosCount = rainOfChaosCount + 1
	local nextCd = 31.5 - offset
	nextRainOfChaosTime = now + nextCd
	local nextText = CL.count:format(rename, rainOfChaosCount)
	self:CDBar(1295719, nextCd, nextText)
	self:PlaySound(1295719, "alert")

	extendInfernalSlashBar(7.2 - offset, now)
	extendMarksOfTheLegionBar(castStart, castStart + 7.2, now)
end

function mod:NetherTear(offset)
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevNetherTear > 0 and castStart - prevNetherTear < 15 then return end
	prevNetherTear = castStart

	local rename = self:GetRename(1295984)
	local msg = CL.count:format(rename, netherTearCount)
	self:Message(1295984, "cyan", msg)
	if offset < 2.5 then
		self:CastBar(1295984, 3 - offset, msg)
		activeCastBarMsg = msg
	end
	netherTearCount = netherTearCount + 1
	self:PlaySound(1295984, "long")

	extendInfernalSlashBar(3.6 - offset, now)
	local minRainRemaining = 3.6 - offset
	if minRainRemaining > 0 and nextRainOfChaosTime - now < minRainRemaining then
		nextRainOfChaosTime = now + minRainRemaining
		local rainText = CL.count:format(self:GetRename(1295719), rainOfChaosCount)
		local maxTime = rainOfChaosCount == 1 and 30.2 or 31.5
		self:CDBar(1295719, {minRainRemaining, maxTime}, rainText)
	end
	extendMarksOfTheLegionBar(castStart, castStart + 3.6, now)
end

function mod:MarksOfTheLegionTimer()
	prevMarksOfTheLegionTime = nextMarksOfTheLegionTime
	marksOfTheLegionCount = marksOfTheLegionCount + 1
	nextMarksOfTheLegionTime = prevMarksOfTheLegionTime + 40.1
	local remaining = nextMarksOfTheLegionTime - GetTime()
	if remaining > 0 then
		local marksMsg = CL.count:format(self:GetRename(1296016), marksOfTheLegionCount)
		self:Bar(1296016, remaining, marksMsg)
		self:ScheduleCallbackAt(1296016, nextMarksOfTheLegionTime, function() self:MarksOfTheLegionTimer() end)
	end
end
