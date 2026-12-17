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

local UNTARGETED_CAST_CHECK_CALLBACK_ID = 1
local RAID_TARGET_POLL_CALLBACK_ID = 2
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
local activeChannelStart = nil
local activeChannelUnits = {}
local polledBossUnits = {}
local polledBossUnit = nil
local polledBossCastBarID = nil
local polledBossCastStart = nil
local polledBossCastSpellID = nil
local polledBossIgnoredCastBarID = nil
local polledBossIgnoredChannelBarID = nil
local infernalSlashCount = 1
local marksOfTheLegionCount = 1
local rainOfChaosCount = 1
local netherTearCount = 1
local prevInfernalSlash = 0
local prevRainOfChaos = 0
local prevNetherTear = 0
local prevCaveIn = 0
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
	[1295983] = {1295983}, -- Cave In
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
	{1295983, soundOnApplied = "warning", mechanic = "stunned"}, -- Cave In
})

function mod:GetOptions()
	return {
		{1295903, "CASTBAR"}, -- Infernal Slash
		1296016, -- Marks of the Legion
		{1295719, "CASTBAR"}, -- Rain of Chaos
		{1295984, "CASTBAR"}, -- Nether Tear
		{1295983, "CASTBAR"}, -- Cave In
	}
end

--------------------------------------------------------------------------------
-- Initialization
--

local function pollRaidTargetsCallback()
	mod:PollRaidTargets()
end

local function checkUntargetedCastCallback()
	mod:CheckUntargetedCast()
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
	activeChannelStart = nil
	activeChannelUnits = {}
	polledBossUnits = {}
	polledBossUnit = nil
	polledBossCastBarID = nil
	polledBossCastStart = nil
	polledBossCastSpellID = nil
	polledBossIgnoredCastBarID = nil
	polledBossIgnoredChannelBarID = nil
	infernalSlashCount = 1
	marksOfTheLegionCount = 1
	rainOfChaosCount = 1
	netherTearCount = 1
	prevInfernalSlash = 0
	prevRainOfChaos = 0
	prevNetherTear = 0
	prevCaveIn = 0
	prevMarksOfTheLegionTime = 0

	local now = GetTime()
	nextInfernalSlashTime = now + 10.0
	nextMarksOfTheLegionTime = now + 15.6
	nextRainOfChaosTime = now + 30.1

	self:CDBar(1295903, 10.0, CL.count:format(self:GetRename(1295903), infernalSlashCount)) -- Infernal Slash

	self:Bar(1296016, 15.6, CL.count:format(self:GetRename(1296016), marksOfTheLegionCount)) -- Marks of the Legion
	self:ScheduleCallbackAt(1296016, nextMarksOfTheLegionTime, function() self:MarksOfTheLegionTimer() end)

	self:CDBar(1295719, 30.1, CL.count:format(self:GetRename(1295719), rainOfChaosCount)) -- Rain of Chaos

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

local function getActiveChannelUnit()
	for trackedCastBarID, unit in next, activeChannelUnits do
		local _, _, _, _, _, _, _, _, _, _, currentChannelBarID = UnitChannelInfo(unit)
		if currentChannelBarID == trackedCastBarID then
			return unit
		end
		activeChannelUnits[trackedCastBarID] = nil
	end
	activeChannelStart = nil
	activeChannelUnits = {}
	return nil
end

local function clearCastEntry(castBarID)
	if not castBarID then return end
	local castStart = castCollector[castBarID]
	local castSpellID = castSpellIDs[castBarID] or activeCastSpellID
	castCollector[castBarID] = nil
	castSpellIDs[castBarID] = nil
	activeCastUnits[castBarID] = nil
	if castStart and activeCastStart == castStart then
		if getActiveCastUnit() then
			return
		end
		mod:CancelCallback(UNTARGETED_CAST_CHECK_CALLBACK_ID)
		if activeCastBarText then
			mod:StopCastBar(activeCastBarText)
			activeCastBarText = nil
		end
		if castSpellID == 1295903 then
			prevInfernalSlash = 0
		end
		castCollector = {}
		castSpellIDs = {}
	end
end

local function extendInfernalSlashBar(minRemaining, now)
	if minRemaining > 0 and nextInfernalSlashTime - now < minRemaining then
		nextInfernalSlashTime = now + minRemaining
		local maxTime = infernalSlashCount == 1 and 10.0 or 16.9
		mod:CDBar(1295903, {minRemaining, maxTime}, CL.count:format(mod:GetRename(1295903), infernalSlashCount))
	end
end

local function extendRainOfChaosBar(minRemaining, now)
	if minRemaining > 0 and nextRainOfChaosTime - now < minRemaining then
		nextRainOfChaosTime = now + minRemaining
		local maxTime = rainOfChaosCount == 1 and 30.1 or 30.7
		mod:CDBar(1295719, {minRemaining, maxTime}, CL.count:format(mod:GetRename(1295719), rainOfChaosCount))
	end
end

local function extendMarksOfTheLegionBar(castStart, lockEnd, now)
	if nextMarksOfTheLegionTime > 0 then
		if nextMarksOfTheLegionTime >= castStart - 0.5 and nextMarksOfTheLegionTime < lockEnd then
			nextMarksOfTheLegionTime = lockEnd
			local remaining = nextMarksOfTheLegionTime - now
			if remaining > 0 then
				local maxTime = marksOfTheLegionCount == 1 and 15.6 or 40.1
				mod:Bar(1296016, {remaining, maxTime}, CL.count:format(mod:GetRename(1296016), marksOfTheLegionCount))
				mod:ScheduleCallbackAt(1296016, nextMarksOfTheLegionTime, function() mod:MarksOfTheLegionTimer() end)
			end
		elseif prevMarksOfTheLegionTime > 0 and prevMarksOfTheLegionTime >= castStart and prevMarksOfTheLegionTime < lockEnd then
			prevMarksOfTheLegionTime = lockEnd
			nextMarksOfTheLegionTime = prevMarksOfTheLegionTime + 40.1
			local remaining = nextMarksOfTheLegionTime - now
			if remaining > 0 then
				mod:Bar(1296016, {remaining, 40.1}, CL.count:format(mod:GetRename(1296016), marksOfTheLegionCount))
				mod:ScheduleCallbackAt(1296016, nextMarksOfTheLegionTime, function() mod:MarksOfTheLegionTimer() end)
			end
		end
	end
end

local function handleBossCastStart(now, offset, unit)
	if UnitSpellTargetName(unit) ~= nil then
		mod:InfernalSlash(offset, unit)
		return 1295903
	elseif now < nextRainOfChaosTime - 2.0 then
		if netherTearCount <= 3 then
			mod:NetherTear(offset)
			return 1295984
		else
			mod:CaveIn(offset)
			return 1295983
		end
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
			if not activeCastSpellID then
				local remaining = 0.75 - (now - activeCastStart)
				self:ScheduleCallback(UNTARGETED_CAST_CHECK_CALLBACK_ID, remaining > 0.05 and remaining or 0.05, checkUntargetedCastCallback)
			end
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

	self:CancelCallback(UNTARGETED_CAST_CHECK_CALLBACK_ID)
	activeCastStart = now
	activeCastUnits = { [castBarID] = unit }
	activeCastSpellID = nil
	activeCastBarText = nil
	castCollector = { [castBarID] = now }
	castSpellIDs = {}

	local castSpellID = handleBossCastStart(now, 0, unit)
	if castSpellID then
		activeCastSpellID = castSpellID
		castSpellIDs[castBarID] = castSpellID
	else
		self:ScheduleCallback(UNTARGETED_CAST_CHECK_CALLBACK_ID, 0.75, checkUntargetedCastCallback)
	end
end

function mod:CheckUntargetedCast()
	if not activeCastStart or activeCastSpellID then return end
	if not getActiveCastUnit() then
		if activeCastBarText then
			self:StopCastBar(activeCastBarText)
			activeCastBarText = nil
		end
		castCollector = {}
		castSpellIDs = {}
		return
	end
	local castSpellID = netherTearCount <= 3 and 1295984 or 1295983
	activeCastSpellID = castSpellID
	for trackedCastBarID in next, activeCastUnits do
		castSpellIDs[trackedCastBarID] = castSpellID
	end
	local elapsed = GetTime() - activeCastStart
	if castSpellID == 1295984 then
		self:NetherTear(elapsed)
	else
		self:CaveIn(elapsed)
	end
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local castStart = castCollector[castBarID]
	if not castStart then return end
	local castSpellID = castSpellIDs[castBarID] or activeCastSpellID
	self:CancelCallback(UNTARGETED_CAST_CHECK_CALLBACK_ID)
	activeCastStart = nil
	activeCastUnits = {}
	activeCastSpellID = nil
	activeCastBarText = nil
	castCollector = {}
	castSpellIDs = {}

	if not castSpellID then
		local castDuration = GetTime() - castStart
		if castDuration >= 1.5 then
			if netherTearCount <= 3 then
				self:NetherTear(castDuration)
			else
				self:CaveIn(castDuration)
			end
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

function mod:UNIT_SPELLCAST_CHANNEL_START(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	activeChannelUnits[castBarID] = unit
	if not activeChannelStart then
		local now = GetTime()
		local offset = 0.5
		if activeCastStart and not activeCastSpellID and now - activeCastStart < 1.5 then
			offset = now - activeCastStart
		elseif polledBossCastStart and not polledBossCastSpellID and now - polledBossCastStart < 1.5 then
			offset = now - polledBossCastStart
		end
		self:CancelCallback(UNTARGETED_CAST_CHECK_CALLBACK_ID)
		activeCastStart = nil
		activeCastUnits = {}
		activeCastSpellID = nil
		activeCastBarText = nil
		castCollector = {}
		castSpellIDs = {}
		polledBossCastStart = nil
		polledBossCastSpellID = nil
		activeChannelStart = now - offset
		self:RainOfChaos(offset)
	end
end

function mod:UNIT_SPELLCAST_CHANNEL_STOP(_, _, _, _, _, castBarID)
	if not castBarID or not activeChannelUnits[castBarID] then return end
	activeChannelUnits[castBarID] = nil
	getActiveChannelUnit()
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
	if (activeCastStart and getActiveCastUnit()) or (activeChannelStart and getActiveChannelUnit()) then
		polledBossCastStart = nil
		polledBossCastSpellID = nil
		if polledBossUnit and UnitCanAttack("player", polledBossUnit) and self:UnitLevel(polledBossUnit) == -1 and not UnitIsDead(polledBossUnit) then
			local _, _, _, _, _, _, _, _, _, directCastBarID = UnitCastingInfo(polledBossUnit)
			polledBossCastBarID = directCastBarID
			polledBossIgnoredCastBarID = directCastBarID
			local _, _, _, _, _, _, _, _, _, _, directChannelBarID = UnitChannelInfo(polledBossUnit)
			polledBossIgnoredChannelBarID = directChannelBarID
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
				local _, _, _, _, _, _, _, _, _, _, newChannelBarID = UnitChannelInfo(newBossUnit)
				polledBossUnit = newBossUnit
				if polledBossCastStart then
					if newCastBarID then
						polledBossCastBarID = newCastBarID
					end
				else
					polledBossCastBarID = newCastBarID
					polledBossIgnoredCastBarID = newCastBarID
				end
				polledBossIgnoredChannelBarID = newChannelBarID
			else
				polledBossUnit = nil
				polledBossCastBarID = nil
				polledBossCastStart = nil
				polledBossCastSpellID = nil
				polledBossIgnoredCastBarID = nil
				polledBossIgnoredChannelBarID = nil
			end
		end

		if polledBossUnit then
			local _, _, _, _, _, _, _, _, _, _, currentChannelBarID = UnitChannelInfo(polledBossUnit)
			if currentChannelBarID then
				if currentChannelBarID ~= polledBossIgnoredChannelBarID then
					local offset = 0.6
					if polledBossCastStart and not polledBossCastSpellID and now - polledBossCastStart < 1.5 then
						offset = now - polledBossCastStart
					end
					polledBossCastStart = nil
					polledBossCastBarID = nil
					polledBossCastSpellID = nil
					polledBossIgnoredChannelBarID = currentChannelBarID
					self:RainOfChaos(offset)
				end
			else
				polledBossIgnoredChannelBarID = nil
			end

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
					if not polledBossCastSpellID and now - polledBossCastStart >= 0.75 then
						local elapsed = now - polledBossCastStart
						if netherTearCount <= 3 then
							polledBossCastSpellID = 1295984
							self:NetherTear(elapsed)
						else
							polledBossCastSpellID = 1295983
							self:CaveIn(elapsed)
						end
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
					if not castSpellID then
						if castDuration >= 2.2 then
							if netherTearCount <= 3 then
								self:NetherTear(elapsedFromStart)
							else
								self:CaveIn(elapsedFromStart)
							end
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

	local infernalSlashText = self:GetRename(1295903)
	local text = CL.count:format(infernalSlashText, infernalSlashCount)
	self:StopBar(text)
	self:SecretTargetMessage(1295903, "purple", unit, text)
	if offset < 1.2 then
		self:CastBar(1295903, 1.5 - offset, text)
		activeCastBarText = text
	end
	infernalSlashCount = infernalSlashCount + 1
	local nextInfernalSlashCooldown = 16.9 - offset
	nextInfernalSlashTime = now + nextInfernalSlashCooldown
	self:CDBar(1295903, nextInfernalSlashCooldown, CL.count:format(infernalSlashText, infernalSlashCount))
	self:PlaySound(1295903, "warning")

	extendMarksOfTheLegionBar(castStart, castStart + 2.2, now)
end

function mod:RainOfChaos(offset)
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevRainOfChaos > 0 and castStart - prevRainOfChaos < 15 then return end
	prevRainOfChaos = castStart

	local rainOfChaosText = self:GetRename(1295719)
	local text = CL.count:format(rainOfChaosText, rainOfChaosCount)
	self:StopBar(text)
	self:Message(1295719, "orange", text)
	local activeDuration = 6.5 - offset
	if activeDuration > 0.3 then
		self:CastBar(1295719, activeDuration, text)
	end
	rainOfChaosCount = rainOfChaosCount + 1
	local nextRainOfChaosCooldown = 30.7 - offset
	nextRainOfChaosTime = now + nextRainOfChaosCooldown
	self:CDBar(1295719, nextRainOfChaosCooldown, CL.count:format(rainOfChaosText, rainOfChaosCount))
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

	local text = CL.count:format(self:GetRename(1295984), netherTearCount)
	self:Message(1295984, "cyan", text)
	if offset < 2.5 then
		self:CastBar(1295984, 3 - offset, text)
		activeCastBarText = text
	end
	netherTearCount = netherTearCount + 1
	self:PlaySound(1295984, "long")

	extendInfernalSlashBar(3.6 - offset, now)
	extendRainOfChaosBar(3.6 - offset, now)
	extendMarksOfTheLegionBar(castStart, castStart + 3.6, now)
end

function mod:CaveIn(offset)
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevCaveIn > 0 and castStart - prevCaveIn < 15 then return end
	prevCaveIn = castStart

	local text = self:GetRename(1295983)
	self:Message(1295983, "red", text)
	if offset < 3.5 then
		self:CastBar(1295983, 4 - offset, text)
		activeCastBarText = text
	end
	self:PlaySound(1295983, "alarm")

	extendInfernalSlashBar(4.6 - offset, now)
	extendRainOfChaosBar(4.6 - offset, now)
	extendMarksOfTheLegionBar(castStart, castStart + 4.6, now)
end

function mod:MarksOfTheLegionTimer()
	prevMarksOfTheLegionTime = nextMarksOfTheLegionTime
	marksOfTheLegionCount = marksOfTheLegionCount + 1
	nextMarksOfTheLegionTime = prevMarksOfTheLegionTime + 40.1
	local remaining = nextMarksOfTheLegionTime - GetTime()
	if remaining > 0 then
		self:Bar(1296016, remaining, CL.count:format(self:GetRename(1296016), marksOfTheLegionCount))
		self:ScheduleCallbackAt(1296016, nextMarksOfTheLegionTime, function() self:MarksOfTheLegionTimer() end)
	end
end
