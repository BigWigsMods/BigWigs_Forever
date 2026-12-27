--------------------------------------------------------------------------------
-- Module Declaration
--

local mod, CL = BigWigs:NewBoss("Umbrinoth", 3052)
if not mod then return end
mod:RegisterEnableMob(259913) -- Umbrinoth
mod:SetEncounterID(3488)
mod:SetAllowWin(true)
mod:SetUsesRangeChecks(true)

--------------------------------------------------------------------------------
-- Locals
--

local UNTARGETED_CAST_CHECK_CALLBACK_ID = 1
local RAID_TARGET_POLL_CALLBACK_ID = 2

local castCollector = {}
local castSpellIDs = {}
local activeCast = {
	start = nil,
	units = {},
	spellID = nil,
}
local activeCastBarSpellID = nil
local activeChannel = {
	start = nil,
	units = {},
}
local availableBossUnits = {}
local polledBoss = {
	unit = nil,
	castBarID = nil,
	castStart = nil,
	castSpellID = nil,
	ignoredCastBarID = nil,
	ignoredChannelBarID = nil,
}
local infernalSlashCount = 1
local marksOfTheLegionCount = 1
local rainOfChaosCount = 1
local netherTearCount = 1
local prevInfernalSlash = 0
local prevRainOfChaos = 0
local prevNetherTear = 0
local prevCaveIn = 0
local prevPhaseExplosion = 0
local nextInfernalSlashTime = 0
local nextRainOfChaosTime = 0
local prevMarksOfTheLegionTime = 0
local nextMarksOfTheLegionTime = 0
local pullTime = 0
local deadGroupUnits = {}
local lastPlayerDeathTime = 0
local lastMarksOfTheLegionYellTime = 0
local isLastMarksOfTheLegionConfirmedByYell = false
local hasTriggeredMightOfTheLegion = false

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "Umbrinoth",
	fel_imps = "Fel Imps",
	enraged_felguard = "Enraged Felguard",
	felhunters = "Felhunters",
	run_away_from_boss = "Run away from boss",
	["1308537_desc"] = "Show a message when you defeat this boss to run away from the boss.\n\nThe death of a Pit Lord causes a violent tear in the twisting nether that rends outward, dealing 3,907 Fire damage to enemies within 15 yds.",
})
mod.displayName = L.bossName

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	[1295903] = {CL.soak, CL.cast:format(CL.soak), notes = {CL.generalNote, CL.castTimerNote}, original = {1295903, CL.cast:format(mod:SpellName(1295903))}}, -- Infernal Slash (Soak)
	[1296016] = {CL.marks}, -- Marks of the Legion (Marks)
	[1295719] = {CL.raid_damage, CL.cast:format(CL.raid_damage), notes = {CL.generalNote, CL.castTimerNote}, original = {1295719, CL.cast:format(mod:SpellName(1295719))}}, -- Rain of Chaos (Raid Damage)
	[1295984] = {
		CL.percent:format(80, L.fel_imps), CL.percent:format(60, L.enraged_felguard), CL.percent:format(40, L.felhunters),
		CL.cast:format(mod:SpellName(1295984)),
		notes = {CL.messageSpecificHealth:format(80), CL.messageSpecificHealth:format(60), CL.messageSpecificHealth:format(40), CL.castTimerNote},
		original = false,
	}, -- Nether Tear
	[1296425] = {CL.explosion}, -- Phase Explosion (Explosion)
	[1295981] = {CL.percent:format(20, mod:SpellName(1295981)), notes = {CL.messageSpecificHealth:format(20)}, original = false}, -- Might of the Legion
	[1295983] = {
		CL.percent:format(15, mod:SpellName(1295983)), CL.cast:format(mod:SpellName(1295983)),
		notes = {CL.messageSpecificHealth:format(15), CL.castTimerNote},
		original = false,
	}, -- Cave In
	[1308537] = {L.run_away_from_boss}, -- Fiery Remains (Run away from boss)
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1295687, soundOnApplied = "none", soundOnAppliedDose = "none", tip = CL.debuffHitByCastNote:format(mod:SpellName(1295903))}, -- Infernal Slash
	{1295704, soundOnApplied = "warning", dispel = "curse", note = CL.bomb}, -- Mark of Doom (Bomb)
	{1295767, soundOnApplied = "warning", dispel = "magic", note = CL.pools}, -- Mark of Chaos (Pools)
	{1295809, soundOnApplied = "underyou", note = CL.pools, tip = CL.debuffUnderYouNote}, -- Mark of Chaos (Pools)
	{1295722, soundOnApplied = "none", tip = CL.debuffGroupAfterCastNote:format(mod:SpellName(1295719))}, -- Rain of Chaos
	{1295983, soundOnApplied = "warning", mechanic = "stunned", tip = CL.debuffGroupAfterCastNote:format(mod:SpellName(1295983))}, -- Cave In
})

function mod:GetOptions()
	return {
		"berserk",
		{1295903, "CASTBAR"}, -- Infernal Slash (Soak)
		1296016, -- Marks of the Legion (Marks)
		{1295719, "CASTBAR"}, -- Rain of Chaos (Raid Damage)
		{1295984, "CASTBAR"}, -- Nether Tear
		1296425, -- Phase Explosion (Explosion)
		1295981, -- Might of the Legion
		{1295983, "CASTBAR"}, -- Cave In
		{1308537, "EMPHASIZE"}, -- Fiery Remains (Run away from boss)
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
	castSpellIDs = {}
	activeCast = { units = {} }
	activeCastBarSpellID = nil
	activeChannel = { units = {} }
	availableBossUnits = {}
	polledBoss = {}
	infernalSlashCount = 1
	marksOfTheLegionCount = 1
	rainOfChaosCount = 1
	netherTearCount = 1
	prevInfernalSlash = 0
	prevRainOfChaos = 0
	prevNetherTear = 0
	prevCaveIn = 0
	prevPhaseExplosion = 0
	prevMarksOfTheLegionTime = 0

	local now = GetTime()
	pullTime = now
	deadGroupUnits = {}
	for unit in self:IterateGroup() do
		if self:UnitIsDeadOrGhost(unit) then
			deadGroupUnits[unit] = true
		end
	end
	lastPlayerDeathTime = 0
	lastMarksOfTheLegionYellTime = 0
	isLastMarksOfTheLegionConfirmedByYell = false
	hasTriggeredMightOfTheLegion = false
	nextInfernalSlashTime = now + 10.0
	nextMarksOfTheLegionTime = now + 15.6
	nextRainOfChaosTime = now + 30.0

	self:Berserk(510, true)
	self:CDBar(1295903, 10.0, CL.count:format(self:GetRename(1295903), infernalSlashCount)) -- Infernal Slash

	self:Bar(1296016, 15.6, CL.count:format(self:GetRename(1296016), marksOfTheLegionCount)) -- Marks of the Legion
	self:ScheduleCallbackAt(1296016, nextMarksOfTheLegionTime, function() self:MarksOfTheLegionTimer() end)

	self:CDBar(1295719, 30.0, CL.count:format(self:GetRename(1295719), rainOfChaosCount)) -- Rain of Chaos

	scanRaidTargets()

	self:RegisterEvent("UNIT_SPELLCAST_START")
	self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	self:RegisterEvent("UNIT_SPELLCAST_STOP")
	self:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED")
	self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_START")
	self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_STOP")
	self:RegisterEvent("UNIT_TARGET")
	self:RegisterEvent("CHAT_MSG_MONSTER_YELL")
	self:RegisterEvent("UNIT_HEALTH")
end

function mod:OnWin()
	self:Message(1308537, "red", self:GetRename(1308537), nil, nil, 4) -- Stay onscreen for 4s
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

local function getActiveChannelUnit()
	for trackedCastBarID, unit in next, activeChannel.units do
		if mod:UnitChannelBarID(unit) == trackedCastBarID then
			return unit
		end
		activeChannel.units[trackedCastBarID] = nil
	end
	activeChannel = { units = {} }
	return nil
end

local function clearCastEntry(castBarID)
	if not castBarID then return end
	local castStart = castCollector[castBarID]
	local castSpellID = castSpellIDs[castBarID] or activeCast.spellID
	castCollector[castBarID] = nil
	castSpellIDs[castBarID] = nil
	activeCast.units[castBarID] = nil
	if castStart and activeCast.start == castStart then
		if getActiveCastUnit() then
			return
		end
		mod:CancelCallback(UNTARGETED_CAST_CHECK_CALLBACK_ID)
		if activeCastBarSpellID then
			mod:StopCastBar(activeCastBarSpellID, activeCastBarSpellID == 1295984 and 4 or 2)
			activeCastBarSpellID = nil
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
		local maxTime = rainOfChaosCount == 1 and 30.0 or 30.7
		mod:CDBar(1295719, {minRemaining, maxTime}, CL.count:format(mod:GetRename(1295719), rainOfChaosCount))
	end
end

local function extendMarksOfTheLegionBar(castStart, lockEnd, now)
	if nextMarksOfTheLegionTime > 0 then
		if nextMarksOfTheLegionTime >= castStart - 0.6 and nextMarksOfTheLegionTime < lockEnd then
			nextMarksOfTheLegionTime = lockEnd
			local remaining = nextMarksOfTheLegionTime - now
			if remaining > 0 then
				local maxTime = marksOfTheLegionCount == 1 and 15.6 or 40.12
				mod:Bar(1296016, {remaining, maxTime}, CL.count:format(mod:GetRename(1296016), marksOfTheLegionCount))
				mod:ScheduleCallbackAt(1296016, nextMarksOfTheLegionTime, function() mod:MarksOfTheLegionTimer() end)
			end
		elseif not isLastMarksOfTheLegionConfirmedByYell and prevMarksOfTheLegionTime > 0 and prevMarksOfTheLegionTime >= castStart - 0.4 and prevMarksOfTheLegionTime < lockEnd then
			prevMarksOfTheLegionTime = lockEnd
			nextMarksOfTheLegionTime = prevMarksOfTheLegionTime + 40.12
			local remaining = nextMarksOfTheLegionTime - now
			if remaining > 0 then
				mod:Bar(1296016, {remaining, 40.12}, CL.count:format(mod:GetRename(1296016), marksOfTheLegionCount))
				mod:ScheduleCallbackAt(1296016, nextMarksOfTheLegionTime, function() mod:MarksOfTheLegionTimer() end)
			end
		end
	end
end

local function handleBossCastStart(now, offset, unit)
	if UnitSpellTargetName(unit) ~= nil then
		mod:InfernalSlash(offset, unit)
		return 1295903
	elseif prevCaveIn > 0 then
		mod:RainOfChaos(offset)
		return 1295719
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

local function updateGroupUnitDeath(unit, now)
	if mod:UnitIsDeadOrGhost(unit) then
		if not deadGroupUnits[unit] then
			deadGroupUnits[unit] = true
			lastPlayerDeathTime = now
		end
	elseif deadGroupUnits[unit] then
		deadGroupUnits[unit] = nil
	end
end

function mod:UNIT_HEALTH(_, unit)
	if unit == "player" or unit:match("^raid%d+$") or unit:match("^party%d+$") then
		updateGroupUnitDeath(unit, GetTime())
	end
end

function mod:CHAT_MSG_MONSTER_YELL()
	local now = GetTime()
	for unit in self:IterateGroup() do
		updateGroupUnitDeath(unit, now)
	end

	if now - pullTime < 12.0 or now - pullTime >= 508.0 then return end
	if lastPlayerDeathTime > 0 and now - lastPlayerDeathTime < 1.5 then return end

	local isBossCastYell = (activeCast.start and activeCast.spellID ~= 1295903 and now - activeCast.start < 1.5)
		or (polledBoss.castStart and polledBoss.castSpellID ~= 1295903 and now - polledBoss.castStart < 1.5)
		or (prevRainOfChaos > 0 and now - prevRainOfChaos < 1.5)
		or (prevNetherTear > 0 and now - prevNetherTear < 1.5)
		or (prevCaveIn > 0 and now - prevCaveIn < 1.5)
	if not isBossCastYell and polledBoss.unit and not polledBoss.castStart then
		if self:UnitCastBarID(polledBoss.unit) and UnitSpellTargetName(polledBoss.unit) == nil then
			isBossCastYell = true
		end
	end
	if isBossCastYell then return end

	if lastMarksOfTheLegionYellTime == 0 or now - lastMarksOfTheLegionYellTime >= 38.0 then
		lastMarksOfTheLegionYellTime = now
		self:MarksOfTheLegionYell(now)
	elseif netherTearCount > 3 and not hasTriggeredMightOfTheLegion and prevCaveIn == 0 then
		self:MightOfTheLegion()
	end
end

function mod:NAME_PLATE_UNIT_ADDED(_, unit)
	if hasTriggeredMightOfTheLegion or netherTearCount <= 3 or prevCaveIn > 0 then return end
	if not UnitCanAttack("player", unit) or UnitPowerType(unit) ~= 0 then return end
	local level = self:UnitLevel(unit)
	if level == 61 or level == 62 then
		self:MightOfTheLegion()
	end
end

function mod:UNIT_SPELLCAST_START(_, unit, castGUID, _, castBarID)
	if not castBarID or not UnitCanAttack("player", unit) then return end

	local level = self:UnitLevel(unit)
	if level ~= -1 then
		if (level == 61 or level == 62) and UnitPowerType(unit) == 0 then
			if netherTearCount > 3 and not hasTriggeredMightOfTheLegion and prevCaveIn == 0 then
				self:MightOfTheLegion()
			end
			if castGUID and UnitSpellTargetName(unit) == nil and self:UnitWithinRange(unit, 10) then
				local now = GetTime()
				if now - prevPhaseExplosion > 2 then
					prevPhaseExplosion = now
					self:Message(1296425, "red", CL.near:format(self:GetRename(1296425)))
					self:PlaySound(1296425, "alarm")
				end
			end
		end
		return
	end
	if castCollector[castBarID] then return end

	local now = GetTime()
	if not castGUID then
		if activeCast.start and now - activeCast.start < 4.5 then
			castCollector[castBarID] = activeCast.start
			castSpellIDs[castBarID] = activeCast.spellID
			activeCast.units[castBarID] = unit
		elseif polledBoss.castStart and now - polledBoss.castStart < 4.5 then
			activeCast = {
				start = polledBoss.castStart,
				units = { [castBarID] = unit },
				spellID = polledBoss.castSpellID,
			}
			castCollector = { [castBarID] = polledBoss.castStart }
			castSpellIDs = { [castBarID] = polledBoss.castSpellID }
			polledBoss.castStart = nil
			polledBoss.castSpellID = nil
			if not activeCast.spellID then
				local remaining = 0.75 - (now - activeCast.start)
				self:ScheduleCallback(UNTARGETED_CAST_CHECK_CALLBACK_ID, remaining > 0.05 and remaining or 0.05, checkUntargetedCastCallback)
			end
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
		activeCast = {
			start = polledBoss.castStart,
			units = { [castBarID] = unit },
			spellID = polledBoss.castSpellID,
		}
		castCollector = { [castBarID] = polledBoss.castStart }
		castSpellIDs = { [castBarID] = polledBoss.castSpellID }
		polledBoss.castStart = nil
		polledBoss.castSpellID = nil
		return
	end
	polledBoss.castStart = nil
	polledBoss.castSpellID = nil

	self:CancelCallback(UNTARGETED_CAST_CHECK_CALLBACK_ID)
	activeCast = {
		start = now,
		units = { [castBarID] = unit },
	}
	activeCastBarSpellID = nil
	castCollector = { [castBarID] = now }
	castSpellIDs = {}

	local castSpellID = handleBossCastStart(now, 0, unit)
	if castSpellID then
		activeCast.spellID = castSpellID
		castSpellIDs[castBarID] = castSpellID
	else
		self:ScheduleCallback(UNTARGETED_CAST_CHECK_CALLBACK_ID, 0.75, checkUntargetedCastCallback)
	end
end

function mod:CheckUntargetedCast()
	if not activeCast.start or activeCast.spellID then return end
	if not getActiveCastUnit() then
		if activeCastBarSpellID then
			self:StopCastBar(activeCastBarSpellID, activeCastBarSpellID == 1295984 and 4 or 2)
			activeCastBarSpellID = nil
		end
		castCollector = {}
		castSpellIDs = {}
		return
	end
	local castSpellID = netherTearCount <= 3 and 1295984 or 1295983
	activeCast.spellID = castSpellID
	for trackedCastBarID in next, activeCast.units do
		castSpellIDs[trackedCastBarID] = castSpellID
	end
	local elapsed = GetTime() - activeCast.start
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
	local castSpellID = castSpellIDs[castBarID] or activeCast.spellID
	self:CancelCallback(UNTARGETED_CAST_CHECK_CALLBACK_ID)
	activeCast = { units = {} }
	activeCastBarSpellID = nil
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
	activeChannel.units[castBarID] = unit
	if not activeChannel.start then
		local now = GetTime()
		local offset = 0.5
		if activeCast.start and not activeCast.spellID and now - activeCast.start < 1.5 then
			offset = now - activeCast.start
		elseif polledBoss.castStart and not polledBoss.castSpellID and now - polledBoss.castStart < 1.5 then
			offset = now - polledBoss.castStart
		end
		self:CancelCallback(UNTARGETED_CAST_CHECK_CALLBACK_ID)
		activeCast = { units = {} }
		activeCastBarSpellID = nil
		castCollector = {}
		castSpellIDs = {}
		polledBoss.castStart = nil
		polledBoss.castSpellID = nil
		activeChannel.start = now - offset
		self:RainOfChaos(offset)
	end
end

function mod:UNIT_SPELLCAST_CHANNEL_STOP(_, _, _, _, _, castBarID)
	if not castBarID or not activeChannel.units[castBarID] then return end
	activeChannel.units[castBarID] = nil
	getActiveChannelUnit()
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
	if (activeCast.start and getActiveCastUnit()) or (activeChannel.start and getActiveChannelUnit()) then
		polledBoss.castStart = nil
		polledBoss.castSpellID = nil
		if polledBoss.unit and UnitCanAttack("player", polledBoss.unit) and self:UnitLevel(polledBoss.unit) == -1 and not UnitIsDead(polledBoss.unit) then
			local directCastBarID = self:UnitCastBarID(polledBoss.unit)
			polledBoss.castBarID = directCastBarID
			polledBoss.ignoredCastBarID = directCastBarID
			polledBoss.ignoredChannelBarID = self:UnitChannelBarID(polledBoss.unit)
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
				local newChannelBarID = self:UnitChannelBarID(newBossUnit)
				polledBoss.unit = newBossUnit
				if polledBoss.castStart then
					if newCastBarID then
						polledBoss.castBarID = newCastBarID
					end
				else
					polledBoss.castBarID = newCastBarID
					polledBoss.ignoredCastBarID = newCastBarID
				end
				polledBoss.ignoredChannelBarID = newChannelBarID
			else
				polledBoss = {}
			end
		end

		if polledBoss.unit then
			local currentChannelBarID = self:UnitChannelBarID(polledBoss.unit)
			if currentChannelBarID then
				if currentChannelBarID ~= polledBoss.ignoredChannelBarID then
					local offset = 0.6
					if polledBoss.castStart and not polledBoss.castSpellID and now - polledBoss.castStart < 1.5 then
						offset = now - polledBoss.castStart
					end
					polledBoss.castStart = nil
					polledBoss.castBarID = nil
					polledBoss.castSpellID = nil
					polledBoss.ignoredChannelBarID = currentChannelBarID
					self:RainOfChaos(offset)
				end
			else
				polledBoss.ignoredChannelBarID = nil
			end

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
					if not polledBoss.castSpellID and now - polledBoss.castStart >= 0.75 then
						local elapsed = now - polledBoss.castStart
						if netherTearCount <= 3 then
							polledBoss.castSpellID = 1295984
							self:NetherTear(elapsed)
						else
							polledBoss.castSpellID = 1295983
							self:CaveIn(elapsed)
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
					activeCastBarSpellID = nil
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

	if next(availableBossUnits) then
		self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
	end
end

function mod:InfernalSlash(offset, unit) -- Soak
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevInfernalSlash > 0 and castStart - prevInfernalSlash < 5 then return end
	prevInfernalSlash = castStart

	local infernalSlashText = CL.count:format(self:GetRename(1295903), infernalSlashCount)
	self:StopBar(infernalSlashText)
	self:SecretTargetMessage(1295903, "purple", unit, infernalSlashText)
	if offset < 1.2 then
		self:CastBar(1295903, 1.5 - offset, 2)
		activeCastBarSpellID = 1295903
	end
	infernalSlashCount = infernalSlashCount + 1
	local nextInfernalSlashCooldown = 16.9 - offset
	nextInfernalSlashTime = now + nextInfernalSlashCooldown
	self:CDBar(1295903, nextInfernalSlashCooldown, CL.count:format(self:GetRename(1295903), infernalSlashCount))
	self:PlaySound(1295903, "warning")

	extendMarksOfTheLegionBar(castStart, castStart + 2.4, now)
end

function mod:RainOfChaos(offset) -- Raid Damage
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevRainOfChaos > 0 and castStart - prevRainOfChaos < 15 then return end
	prevRainOfChaos = castStart

	local rainOfChaosText = CL.count:format(self:GetRename(1295719), rainOfChaosCount)
	self:StopBar(rainOfChaosText)
	self:Message(1295719, "orange", rainOfChaosText)
	local activeDuration = 6.5 - offset
	if activeDuration > 0.3 then
		self:CastBar(1295719, activeDuration, 2)
	end
	rainOfChaosCount = rainOfChaosCount + 1
	local nextRainOfChaosCooldown = 30.7 - offset
	nextRainOfChaosTime = now + nextRainOfChaosCooldown
	self:CDBar(1295719, nextRainOfChaosCooldown, CL.count:format(self:GetRename(1295719), rainOfChaosCount))
	self:PlaySound(1295719, "alert")

	extendInfernalSlashBar(6.6 - offset, now)
	extendMarksOfTheLegionBar(castStart, castStart + 7.3, now)
end

function mod:NetherTear(offset)
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevNetherTear > 0 and castStart - prevNetherTear < 15 then return end
	prevNetherTear = castStart

	self:Message(1295984, "cyan", self:GetRename(1295984, netherTearCount))
	if offset < 2.5 then
		self:CastBar(1295984, 3 - offset, 4)
		activeCastBarSpellID = 1295984
	end
	netherTearCount = netherTearCount + 1
	if netherTearCount == 4 and not hasTriggeredMightOfTheLegion then
		self:RegisterEvent("NAME_PLATE_UNIT_ADDED")
	end
	self:PlaySound(1295984, "long")

	extendInfernalSlashBar(3.1 - offset, now)
	extendRainOfChaosBar(3.6 - offset, now)
	extendMarksOfTheLegionBar(castStart, castStart + 3.65, now)
end

function mod:MightOfTheLegion()
	if hasTriggeredMightOfTheLegion then return end
	hasTriggeredMightOfTheLegion = true
	self:UnregisterEvent("NAME_PLATE_UNIT_ADDED")

	self:Message(1295981, "cyan", self:GetRename(1295981))
	self:PlaySound(1295981, "long")
end

function mod:CaveIn(offset)
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevCaveIn > 0 and castStart - prevCaveIn < 15 then return end
	prevCaveIn = castStart
	self:UnregisterEvent("NAME_PLATE_UNIT_ADDED")

	self:Message(1295983, "red", self:GetRename(1295983, 1))
	if offset < 3.5 then
		self:CastBar(1295983, 4 - offset, 2)
		activeCastBarSpellID = 1295983
	end
	self:PlaySound(1295983, "alarm")

	extendInfernalSlashBar(4.6 - offset, now)
	extendRainOfChaosBar(4.6 - offset, now)
	extendMarksOfTheLegionBar(castStart, castStart + 4.85, now)
end

function mod:MarksOfTheLegionTimer() -- Marks
	prevMarksOfTheLegionTime = nextMarksOfTheLegionTime
	isLastMarksOfTheLegionConfirmedByYell = false
	marksOfTheLegionCount = marksOfTheLegionCount + 1
	nextMarksOfTheLegionTime = prevMarksOfTheLegionTime + 40.12
	local remaining = nextMarksOfTheLegionTime - GetTime()
	if remaining > 0 then
		self:Bar(1296016, remaining, CL.count:format(self:GetRename(1296016), marksOfTheLegionCount))
		self:ScheduleCallbackAt(1296016, nextMarksOfTheLegionTime, function() self:MarksOfTheLegionTimer() end)
	end
end

function mod:MarksOfTheLegionYell(now) -- Marks
	local castTime = now - 0.12
	isLastMarksOfTheLegionConfirmedByYell = true
	if prevMarksOfTheLegionTime > 0 and castTime - prevMarksOfTheLegionTime < 15 then
		prevMarksOfTheLegionTime = castTime
		nextMarksOfTheLegionTime = castTime + 40.12
		local remaining = nextMarksOfTheLegionTime - now
		if remaining > 0 then
			self:Bar(1296016, {remaining, 40.12}, CL.count:format(self:GetRename(1296016), marksOfTheLegionCount))
			self:ScheduleCallbackAt(1296016, nextMarksOfTheLegionTime, function() self:MarksOfTheLegionTimer() end)
		end
	else
		self:StopBar(CL.count:format(self:GetRename(1296016), marksOfTheLegionCount))
		prevMarksOfTheLegionTime = castTime
		marksOfTheLegionCount = marksOfTheLegionCount + 1
		nextMarksOfTheLegionTime = castTime + 40.12
		local remaining = nextMarksOfTheLegionTime - now
		if remaining > 0 then
			self:Bar(1296016, {remaining, 40.12}, CL.count:format(self:GetRename(1296016), marksOfTheLegionCount))
			self:ScheduleCallbackAt(1296016, nextMarksOfTheLegionTime, function() self:MarksOfTheLegionTimer() end)
		end
	end
end
