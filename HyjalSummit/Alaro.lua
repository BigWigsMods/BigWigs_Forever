--------------------------------------------------------------------------------
-- Module Declaration
--

local mod, CL = BigWigs:NewBoss("The Restoration of Ala'ro", 2981)
if not mod then return end
mod:RegisterEnableMob(253861, 250073, 254160, 254161) -- Elder Minderel, Ala'ro, Huntress Aelandra, Huntress Sylandris
mod:SetEncounterID(3342)
mod:SetAllowWin(true)
mod:SetStage(1)

--------------------------------------------------------------------------------
-- Locals
--

local SENTINEL_WAVE_CALLBACK_ID = 1
local BIG_ADD_WAVE_CALLBACK_ID = 2
local STAGE2_CAST_CALLBACK_ID = 3
local RAID_TARGET_POLL_CALLBACK_ID = 4
local LUCENT_BEAM_EXPIRE_CALLBACK_ID = 5

local castCollector = {}
local castSpellIDs = {}
local lunarRageDoneUnits = {}
local availableHuntressUnits = {}
local availableBossUnits = {}
local lucentBeamTrackers = {
	huntresses = {
		{ cooldown = 31.55, nextLucentBeamTime = 0, lastLucentBeamCastTime = -99, hasCastLunarRage = false, isAlive = true }, -- Huntress Aelandra
		{ cooldown = 46.11, nextLucentBeamTime = 0, lastLucentBeamCastTime = -99, hasCastLunarRage = false, isAlive = true }, -- Huntress Sylandris
	},
	pendingLunarRageTimes = {},
	isFirstLucentBeamWaveDone = false,
	activeLucentBeamBarText = nil,
	activeLucentBeamBarEndTime = 0,
}
local lunarRageChannel = {
	castBarID = nil,
	unit = nil,
	isCastBarActive = false,
	start = 0,
}
local stage2Cast = {
	start = nil,
	units = {},
	spellID = nil,
	castBarSpellID = nil,
	savedPrismaticAfflictionTime = nil,
	prismaticAfflictionNextBarText = nil,
}
local polledBoss = {
	unit = nil,
	castBarID = nil,
	castStart = nil,
	castSpellID = nil,
	ignoredCastBarID = nil,
	swapStart = nil,
}
local timers = {
	pullTime = 0,
	stage2StartTime = 0,
	sentinelWaveCount = 1,
	bigAddWaveCount = 1,
	debilitateCount = 1,
	lucentBeamCount = 1,
	lunarRageCount = 1,
	crystallizeCount = 1,
	cycloneCount = 1,
	prismaticAfflictionCount = 1,
	faerieFireCount = 1,
	prevLucentBeam = 0,
	prevLucentBeamCastStart = 0,
	prevLunarRage = 0,
	prevLunarRageChannel = 0,
	prevCyclone = 0,
	isPrevCycloneFallback = false,
	nextCycloneTargetTime = 0,
	prevPrismaticAffliction = 0,
	isPrismaticAfflictionCancelled = false,
	prevPrismaticAfflictionCancelTime = 0,
	prevFaerieFire = 0,
	nextFaerieFireTime = 0,
	nextCrystallizeTime = 0,
	activeCrystallizeEndTime = 0,
}

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "The Restoration of Ala'ro",
})
mod.displayName = L.bossName

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	["stages"] = {CL.stage:format(2), original = false, notes = {CL.stage:format(2)}}, -- Stages
	["adds"] = {CL.small_adds, CL.big_add, original = false, notes = {CL.small_adds, CL.big_add}}, -- Adds
	[1288490] = {CL.beams, CL.cast:format(CL.beams), notes = {CL.generalNote, CL.castTimerNote}, original = {1288490, CL.cast:format(mod:SpellName(1288490))}}, -- Lucent Beam (Beams)
	[1306794] = {
		CL.percent:format(50, mod:SpellName(1306794)), CL.cast:format(mod:SpellName(1306794)),
		notes = {CL.messageSpecificHealth:format(50), CL.castTimerNote},
		original = false,
	}, -- Lunar Rage
	[1307882] = {1307882}, -- Debilitate
	[1293889] = {1293889, CL.cast:format(mod:SpellName(1293889)), notes = {CL.generalNote, CL.castTimerNote}, original = false}, -- Crystallize
	[1289916] = {1289916, CL.cast:format(mod:SpellName(1289916)), notes = {CL.generalNote, CL.castTimerNote}, original = false}, -- Cyclone
	[1286043] = {CL.dispels, CL.cast:format(CL.dispels), notes = {CL.generalNote, CL.castTimerNote}, original = {1286043, CL.cast:format(mod:SpellName(1286043))}}, -- Prismatic Affliction (Dispels)
	[1288561] = {CL.tank_debuff}, -- Faerie Fire (Tank Debuff)
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1300821, soundOnApplied = "alarm", soundOnAppliedDose = "alarm", dispel = "magic", tip = CL.debuffHitByCastNote:format(mod:SpellName(1288490))}, -- Lucent Beam (Beams)
	{1288558, soundOnApplied = "warning", dispel = "curse", note = CL.curse, tip = CL.debuffPossibleAfterCastNote:format(mod:SpellName(1286043))}, -- Enfeeble (Curse)
	{1290040, soundOnApplied = "none", tip = CL.postDebuffNote:format(mod:SpellName(1288558))}, -- Enfeeble (Post-Expiration)
	{1288559, soundOnApplied = "warning", dispel = "poison", note = CL.poison, tip = CL.debuffPossibleAfterCastNote:format(mod:SpellName(1286043))}, -- Bloom (Poison)
	{1288560, soundOnApplied = "warning", dispel = "disease", mechanic = "snared", note = CL.disease, tip = CL.debuffPossibleAfterCastNote:format(mod:SpellName(1286043))}, -- Wither (Disease)
	{1289941, soundOnApplied = "alarm", mechanic = "stunned", tip = CL.debuffHitByCastNote:format(mod:SpellName(1289916))}, -- Cyclonic Winds
	{1288561, soundOnApplied = "warning", note = CL.tank_debuff}, -- Faerie Fire (Tank Debuff), Elder Minderel
	{1289452, soundOnApplied = "info", dispel = "magic"}, -- Faerie Fire (Druid of the Talon)
	{1331079, soundOnApplied = "none"}, -- Moonfire
})

function mod:GetOptions()
	return {
		"stages",
		"adds",
		-- Stage 1
		{1288490, "CASTBAR"}, -- Lucent Beam (Beams)
		{1306794, "CASTBAR"}, -- Lunar Rage
		1307882, -- Debilitate
		-- Stage 2
		{1293889, "CASTBAR"}, -- Crystallize
		{1289916, "CASTBAR"}, -- Cyclone
		{1286043, "CASTBAR"}, -- Prismatic Affliction (Dispels)
		{1288561, "TANK_HEALER"}, -- Faerie Fire (Tank Debuff)
	}, {
		[1288490] = CL.stage:format(1),
		[1293889] = CL.stage:format(2),
	}
end

--------------------------------------------------------------------------------
-- Helpers
--

local function pollRaidTargetsCallback()
	mod:PollRaidTargets()
end

local updateLucentBeamBar

local function expireMissedLucentBeam()
	if mod:GetStage() ~= 1 then return end
	local now = GetTime()
	local huntresses = lucentBeamTrackers.huntresses
	if huntresses[2].nextLucentBeamTime < huntresses[1].nextLucentBeamTime then
		huntresses[1], huntresses[2] = huntresses[2], huntresses[1]
	end
	for i = 1, 2 do
		local huntress = huntresses[i]
		if huntress.isAlive and huntress.nextLucentBeamTime > 0 and now >= huntress.nextLucentBeamTime + 4.5 then
			local isDeferredByLunarRage = false
			for j = 1, #lucentBeamTrackers.pendingLunarRageTimes do
				local lunarRageTime = lucentBeamTrackers.pendingLunarRageTimes[j]
				if lunarRageTime <= huntress.nextLucentBeamTime + 1.0 and lunarRageTime + 20.63 > huntress.nextLucentBeamTime then
					table.remove(lucentBeamTrackers.pendingLunarRageTimes, j)
					if huntress.hasCastLunarRage then
						huntresses[3 - i].hasCastLunarRage = true
					end
					huntress.hasCastLunarRage = true
					huntress.nextLucentBeamTime = lunarRageTime + 20.63
					isDeferredByLunarRage = true
					break
				end
			end
			if not isDeferredByLunarRage then
				huntress.isAlive = false
			end
		end
	end
	updateLucentBeamBar(now)
end

updateLucentBeamBar = function(now)
	mod:CancelCallback(LUCENT_BEAM_EXPIRE_CALLBACK_ID)
	local nextLucentBeamBarHuntress = nil
	local nextExpiringLucentBeamHuntress = nil
	for i = 1, 2 do
		local huntress = lucentBeamTrackers.huntresses[i]
		if huntress.isAlive and huntress.nextLucentBeamTime > 0 then
			if not nextExpiringLucentBeamHuntress or huntress.nextLucentBeamTime < nextExpiringLucentBeamHuntress.nextLucentBeamTime then
				nextExpiringLucentBeamHuntress = huntress
			end
			if huntress.nextLucentBeamTime > now + 0.2 and (huntress.nextLucentBeamTime > now + 2.8 or now - timers.prevLucentBeam >= 2.8) then
				if not nextLucentBeamBarHuntress or huntress.nextLucentBeamTime < nextLucentBeamBarHuntress.nextLucentBeamTime then
					nextLucentBeamBarHuntress = huntress
				end
			end
		end
	end
	if nextLucentBeamBarHuntress then
		local remainingSeconds = nextLucentBeamBarHuntress.nextLucentBeamTime - now
		local nextBarText = CL.count:format(mod:GetRename(1288490), timers.lucentBeamCount)
		if lucentBeamTrackers.activeLucentBeamBarText ~= nextBarText or math.abs(nextLucentBeamBarHuntress.nextLucentBeamTime - lucentBeamTrackers.activeLucentBeamBarEndTime) >= 0.25 then
			if lucentBeamTrackers.activeLucentBeamBarText then
				mod:StopBar(lucentBeamTrackers.activeLucentBeamBarText)
			end
			lucentBeamTrackers.activeLucentBeamBarText = nextBarText
			lucentBeamTrackers.activeLucentBeamBarEndTime = nextLucentBeamBarHuntress.nextLucentBeamTime
			mod:CDBar(1288490, {math.max(0.5, remainingSeconds - 0.5), remainingSeconds + 2.5}, nextBarText)
		end
	elseif lucentBeamTrackers.activeLucentBeamBarText then
		mod:StopBar(lucentBeamTrackers.activeLucentBeamBarText)
		lucentBeamTrackers.activeLucentBeamBarText = nil
		lucentBeamTrackers.activeLucentBeamBarEndTime = 0
	end
	if nextExpiringLucentBeamHuntress then
		mod:ScheduleCallbackAt(LUCENT_BEAM_EXPIRE_CALLBACK_ID, nextExpiringLucentBeamHuntress.nextLucentBeamTime + 4.55, expireMissedLucentBeam)
	end
end

local function markDeadHuntress(now)
	if mod:GetStage() ~= 1 or timers.lunarRageCount ~= 2 then return end
	local lunarRageHuntress = nil
	local lunarRageHuntressCount = 0
	for i = 1, 2 do
		local huntress = lucentBeamTrackers.huntresses[i]
		if huntress.hasCastLunarRage then
			lunarRageHuntressCount = lunarRageHuntressCount + 1
			lunarRageHuntress = huntress
		end
	end
	if lunarRageHuntressCount == 1 and lunarRageHuntress and lunarRageHuntress.isAlive then
		lunarRageHuntress.isAlive = false
		updateLucentBeamBar(now)
	end
end

local function scanRaidTargets()
	local targetList, count = mod:GetGroupTargetList()
	if mod:GetStage() == 1 then
		availableHuntressUnits = {}
		local now = GetTime()
		for i = 1, count do
			local scanUnit = targetList[i]
			if UnitCanAttack("player", scanUnit) and mod:UnitLevel(scanUnit) == -1 and UnitPowerType(scanUnit) == 0 then
				if UnitIsDead(scanUnit) then
					markDeadHuntress(now)
				else
					local initialCastBarID = mod:UnitCastBarID(scanUnit)
					availableHuntressUnits[scanUnit] = {
						castBarID = initialCastBarID,
						ignoredCastBarID = initialCastBarID,
						hasCastLunarRage = false,
					}
				end
			end
		end
		if next(availableHuntressUnits) then
			mod:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
		else
			mod:CancelCallback(RAID_TARGET_POLL_CALLBACK_ID)
		end
	else
		availableBossUnits = {}
		for i = 1, count do
			local scanUnit = targetList[i]
			if UnitCanAttack("player", scanUnit) and mod:UnitLevel(scanUnit) == -1 and not UnitIsDead(scanUnit) and UnitPowerType(scanUnit) ~= 0 then
				availableBossUnits[scanUnit] = true
			end
		end
		if next(availableBossUnits) then
			mod:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
		else
			mod:CancelCallback(RAID_TARGET_POLL_CALLBACK_ID)
		end
	end
end

local function getActiveStage2Unit()
	for trackedCastBarID, unit in next, stage2Cast.units do
		if mod:UnitCastBarID(unit) == trackedCastBarID then
			return unit
		else
			stage2Cast.units[trackedCastBarID] = nil
			castCollector[trackedCastBarID] = nil
			castSpellIDs[trackedCastBarID] = nil
		end
	end
	return nil
end

local function resetStage2CastState()
	mod:CancelCallback(STAGE2_CAST_CALLBACK_ID)
	for trackedCastBarID in next, stage2Cast.units do
		castCollector[trackedCastBarID] = nil
		castSpellIDs[trackedCastBarID] = nil
	end
	stage2Cast = { units = {} }
end

local function extendCycloneBar(minStartTime, now)
	if timers.nextCycloneTargetTime > 0 and timers.nextCycloneTargetTime < minStartTime then
		timers.nextCycloneTargetTime = minStartTime
		local remainingSeconds = minStartTime - now
		if remainingSeconds > 0 then
			local cycloneBarText = CL.count:format(mod:GetRename(1289916), timers.cycloneCount)
			mod:StopBar(cycloneBarText)
			mod:CDBar(1289916, {remainingSeconds, remainingSeconds + 3.5}, cycloneBarText)
		end
		mod:ScheduleCallbackAt(1289916, minStartTime + 6.0, function() mod:Cyclone(6.0, true) end)
	end
end

local function extendFaerieFireBar(minStartTime, now)
	if timers.nextFaerieFireTime > 0 and timers.nextFaerieFireTime < minStartTime then
		timers.nextFaerieFireTime = minStartTime
		local remainingSeconds = minStartTime - now
		if remainingSeconds > 0 then
			mod:CDBar(1288561, {remainingSeconds, 30.0, 10}, CL.count:format(mod:GetRename(1288561), timers.faerieFireCount))
		end
	end
end

local function resumePolledStage2Cast(castBarID, unit, now)
	stage2Cast.start = polledBoss.castStart
	stage2Cast.spellID = polledBoss.castSpellID
	stage2Cast.units = { [castBarID] = unit }
	castCollector[castBarID] = stage2Cast.start
	castSpellIDs[castBarID] = stage2Cast.spellID
	polledBoss.ignoredCastBarID = polledBoss.castBarID
	polledBoss.castStart = nil
	polledBoss.castSpellID = nil
	polledBoss.swapStart = nil
	if not stage2Cast.spellID then
		local delay = math.max(0.05, 0.6 - (now - stage2Cast.start))
		mod:ScheduleCallback(STAGE2_CAST_CALLBACK_ID, delay, function() mod:CheckStage2Cast() end)
	end
end

local function handleLunarRageChannelStart(castBarID, unit, now, offset)
	local sinceLunarRage = now - timers.prevLunarRage
	if sinceLunarRage > 20 then
		mod:LunarRage(5.0 + offset, unit)
		sinceLunarRage = 5.0
	end
	if sinceLunarRage >= 4.0 and sinceLunarRage <= 6.5 and now - timers.prevLunarRageChannel > 3 then
		timers.prevLunarRageChannel = now
		lunarRageChannel.castBarID = castBarID
		lunarRageChannel.unit = unit
		lunarRageChannel.isCastBarActive = true
		lunarRageChannel.start = now - offset
		mod:CastBar(1306794, 15 - offset, 2)
	end
end

local function onStage2CastStart(castStart, offset, unit)
	stage2Cast.castBarSpellID = nil
	stage2Cast.savedPrismaticAfflictionTime = nil
	stage2Cast.prismaticAfflictionNextBarText = nil
	if (timers.cycloneCount == 1 and castStart - timers.stage2StartTime < 16.5) or (timers.prevPrismaticAffliction > 0 and not timers.isPrismaticAfflictionCancelled and castStart - timers.prevPrismaticAffliction < 60.0) then
		mod:Cyclone(offset, false)
		return 1289916
	elseif timers.prevCyclone > 0 and not timers.isPrevCycloneFallback and castStart - timers.prevCyclone < 41.8 then
		mod:PrismaticAffliction(offset)
		return 1286043
	elseif not UnitExists(unit .. "target") then
		mod:Cyclone(offset, false)
		return 1289916
	end
	return nil
end

local function isNearCrystallizeWindow(now)
	if timers.activeCrystallizeEndTime > now + 0.5 then
		return true
	end
	if timers.nextCrystallizeTime > now - 1.5 and timers.nextCrystallizeTime <= now + 2.0 then
		return true
	end
	return false
end

local function handlePrismaticAfflictionCancelled(now)
	if stage2Cast.prismaticAfflictionNextBarText then
		mod:StopBar(stage2Cast.prismaticAfflictionNextBarText)
		stage2Cast.prismaticAfflictionNextBarText = nil
	end
	if stage2Cast.savedPrismaticAfflictionTime ~= nil then
		timers.prevPrismaticAffliction = stage2Cast.savedPrismaticAfflictionTime
		stage2Cast.savedPrismaticAfflictionTime = nil
		timers.prismaticAfflictionCount = timers.prismaticAfflictionCount - 1
	end
	timers.isPrismaticAfflictionCancelled = true
	timers.prevPrismaticAfflictionCancelTime = now
	local retryTime = 10.0
	if timers.activeCrystallizeEndTime > now + 0.5 then
		retryTime = timers.activeCrystallizeEndTime - now
	elseif timers.nextCrystallizeTime > now - 1.5 and timers.nextCrystallizeTime <= now + 2.0 then
		retryTime = (timers.nextCrystallizeTime + 10.0) - now
	end
	mod:Bar(1286043, math.max(1.0, retryTime), CL.count:format(mod:GetRename(1286043), timers.prismaticAfflictionCount))
	extendCycloneBar(now + retryTime + 2.1, now)
end

local function clearCastEntry(castBarID, isInterrupt)
	if not castBarID then return end
	mod:CancelCallback(castBarID)
	local wasStage2Unit = stage2Cast.units[castBarID] ~= nil
	stage2Cast.units[castBarID] = nil
	castCollector[castBarID] = nil
	castSpellIDs[castBarID] = nil
	if wasStage2Unit then
		if not isInterrupt and getActiveStage2Unit() then return end
		local now = GetTime()
		if stage2Cast.castBarSpellID then
			mod:StopCastBar(stage2Cast.castBarSpellID, 2)
			stage2Cast.castBarSpellID = nil
		end
		if stage2Cast.spellID == 1286043 and stage2Cast.savedPrismaticAfflictionTime ~= nil then
			handlePrismaticAfflictionCancelled(now)
		elseif not stage2Cast.spellID and isInterrupt and isNearCrystallizeWindow(now) then
			handlePrismaticAfflictionCancelled(now)
		end
		resetStage2CastState()
	end
end

--------------------------------------------------------------------------------
-- Initialization
--

function mod:OnEncounterStart()
	castCollector = {}
	castSpellIDs = {}
	lunarRageDoneUnits = {}
	availableHuntressUnits = {}

	local now = GetTime()
	timers = {
		pullTime = now,
		stage2StartTime = 0,
		sentinelWaveCount = 1,
		bigAddWaveCount = 1,
		debilitateCount = 1,
		lucentBeamCount = 1,
		lunarRageCount = 1,
		crystallizeCount = 1,
		cycloneCount = 1,
		prismaticAfflictionCount = 1,
		faerieFireCount = 1,
		prevLucentBeam = 0,
		prevLucentBeamCastStart = 0,
		prevLunarRage = 0,
		prevLunarRageChannel = 0,
		prevCyclone = 0,
		isPrevCycloneFallback = false,
		nextCycloneTargetTime = 0,
		prevPrismaticAffliction = 0,
		isPrismaticAfflictionCancelled = false,
		prevPrismaticAfflictionCancelTime = 0,
		prevFaerieFire = 0,
		nextFaerieFireTime = 0,
		nextCrystallizeTime = 0,
		activeCrystallizeEndTime = 0,
	}

	self:SetStage(1)

	local lucentBeamText = CL.count:format(self:GetRename(1288490), timers.lucentBeamCount)
	lucentBeamTrackers = {
		huntresses = {
			{ cooldown = 31.55, nextLucentBeamTime = now + 16.1, lastLucentBeamCastTime = -99, hasCastLunarRage = false, isAlive = true }, -- Huntress Aelandra
			{ cooldown = 46.11, nextLucentBeamTime = now + 16.1, lastLucentBeamCastTime = -99, hasCastLunarRage = false, isAlive = true }, -- Huntress Sylandris
		},
		pendingLunarRageTimes = {},
		isFirstLucentBeamWaveDone = false,
		activeLucentBeamBarText = lucentBeamText,
		activeLucentBeamBarEndTime = now + 15.5,
	}
	lunarRageChannel = { isCastBarActive = false, start = 0 }
	stage2Cast = { units = {} }
	availableBossUnits = {}
	polledBoss = {}

	self:Bar("adds", 20, CL.count:format(self:GetRename("adds", 1), timers.sentinelWaveCount), 1315286)
	self:Bar(1307882, 35, CL.count:format(self:GetRename(1307882), timers.debilitateCount)) -- Debilitate
	self:Bar("adds", 60, CL.count:format(self:GetRename("adds", 2), timers.bigAddWaveCount), 1331089)
	self:Bar(1288490, 15.5, lucentBeamText) -- Lucent Beam

	self:ScheduleCallback(SENTINEL_WAVE_CALLBACK_ID, 20, function() self:SentinelWave() end)
	self:ScheduleCallback(1307882, 35, function() self:Debilitate() end)
	self:ScheduleCallback(BIG_ADD_WAVE_CALLBACK_ID, 60, function() self:BigAddWave() end)
	self:ScheduleCallback(1288490, 18.0, function() self:LucentBeam(2.0, true) end)

	self:RegisterEvent("UNIT_SPELLCAST_START")
	self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	self:RegisterEvent("UNIT_SPELLCAST_STOP")
	self:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED")
	self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_START")
	self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_STOP")
	self:RegisterEvent("CHAT_MSG_MONSTER_YELL")
	self:RegisterEvent("UNIT_TARGET")
	self:RegisterEvent("PLAYER_TARGET_CHANGED")
	self:RegisterEvent("PLAYER_FOCUS_CHANGED")
	self:RegisterEvent("NAME_PLATE_UNIT_REMOVED")

	scanRaidTargets()
end

--------------------------------------------------------------------------------
-- Event Handlers
--

function mod:PLAYER_TARGET_CHANGED()
	lunarRageDoneUnits["target"] = nil
end

function mod:PLAYER_FOCUS_CHANGED()
	lunarRageDoneUnits["focus"] = nil
end

function mod:NAME_PLATE_UNIT_REMOVED(_, unit)
	lunarRageDoneUnits[unit] = nil
end

function mod:CHAT_MSG_MONSTER_YELL()
	local now = GetTime()
	if self:GetStage() == 1 then
		if now - timers.pullTime < 10 then return end
		self:Stage2()
	else
		if stage2Cast.start and getActiveStage2Unit() then return end
		if next(availableBossUnits) then
			self:PollRaidTargets()
			if polledBoss.castStart then return end
		end
		if now - timers.stage2StartTime < 15.0 then return end
		if now - timers.prevCyclone < 1.0 or now - timers.prevPrismaticAffliction < 1.0 then return end
		if timers.prevFaerieFire > 0 and now - timers.prevFaerieFire < 25.0 then return end
		self:FaerieFire()
	end
end

function mod:UNIT_TARGET(_, unit)
	local targetUnit = self:GetGroupUnitTarget(unit)
	if targetUnit then
		if self:GetStage() == 1 then
			if UnitCanAttack("player", targetUnit) and self:UnitLevel(targetUnit) == -1 and UnitPowerType(targetUnit) == 0 then
				if UnitIsDead(targetUnit) then
					availableHuntressUnits[targetUnit] = nil
					local now = GetTime()
					markDeadHuntress(now)
				else
					local initialCastBarID = self:UnitCastBarID(targetUnit)
					availableHuntressUnits[targetUnit] = {
						castBarID = initialCastBarID,
						ignoredCastBarID = initialCastBarID,
						hasCastLunarRage = false,
					}
					if not self:HasCallback(RAID_TARGET_POLL_CALLBACK_ID) then
						self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
					end
				end
			else
				availableHuntressUnits[targetUnit] = nil
			end
		else
			if UnitCanAttack("player", targetUnit) and self:UnitLevel(targetUnit) == -1 and not UnitIsDead(targetUnit) and UnitPowerType(targetUnit) ~= 0 then
				availableBossUnits[targetUnit] = true
				if not self:HasCallback(RAID_TARGET_POLL_CALLBACK_ID) then
					self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
				end
			else
				availableBossUnits[targetUnit] = nil
			end
		end
		return
	end

	if self:GetStage() == 2 and stage2Cast.start and not stage2Cast.spellID and unit and not UnitExists(unit .. "target") then
		local currentCastBarID = self:UnitCastBarID(unit)
		if currentCastBarID and stage2Cast.units[currentCastBarID] == unit then
			self:CancelCallback(STAGE2_CAST_CALLBACK_ID)
			stage2Cast.spellID = 1289916
			for trackedCastBarID in next, stage2Cast.units do
				castSpellIDs[trackedCastBarID] = 1289916
			end
			local now = GetTime()
			self:Cyclone(now - stage2Cast.start, false)
		end
	end
end

function mod:UNIT_SPELLCAST_START(_, unit, castGUID, _, castBarID)
	if not castBarID or castCollector[castBarID] or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

	local now = GetTime()
	local powerType = UnitPowerType(unit)
	if self:GetStage() == 1 then
		if powerType ~= 0 then return end
		local elapsed = now - timers.pullTime
		local hasSpellTarget = UnitSpellTargetName(unit) ~= nil
		if not castGUID then
			if not hasSpellTarget and timers.lunarRageCount <= 2 and not lunarRageDoneUnits[unit] and elapsed >= 18 then
				castCollector[castBarID] = now
				self:ScheduleCallback(castBarID, 1.25, function() self:CheckLunarRageCast(castBarID, unit) end)
			end
			return
		end
		castCollector[castBarID] = now
		if hasSpellTarget then
			castSpellIDs[castBarID] = 1288490
			self:LucentBeam(0, false)
		elseif timers.lunarRageCount <= 2 and not lunarRageDoneUnits[unit] and elapsed >= 18 then
			castSpellIDs[castBarID] = 1306794
			lunarRageDoneUnits[unit] = true
			self:LunarRage(0, unit)
		elseif timers.lunarRageCount <= 2 and not lunarRageDoneUnits[unit] then
			self:ScheduleCallback(castBarID, 1.25, function() self:CheckLunarRageCast(castBarID, unit) end)
		end
	else
		if powerType == 0 then return end
		if not castGUID then
			if stage2Cast.start and now - stage2Cast.start < 2.5 then
				castCollector[castBarID] = stage2Cast.start
				castSpellIDs[castBarID] = stage2Cast.spellID
				stage2Cast.units[castBarID] = unit
			elseif polledBoss.castStart and now - polledBoss.castStart < 2.5 then
				resumePolledStage2Cast(castBarID, unit, now)
			end
			return
		end
		if stage2Cast.start and now - stage2Cast.start < 1 then
			castCollector[castBarID] = stage2Cast.start
			castSpellIDs[castBarID] = stage2Cast.spellID
			stage2Cast.units[castBarID] = unit
			return
		end
		resetStage2CastState()
		if polledBoss.castStart and now - polledBoss.castStart < 1.0 then
			resumePolledStage2Cast(castBarID, unit, now)
			return
		end
		stage2Cast.start = now
		stage2Cast.units = { [castBarID] = unit }
		castCollector[castBarID] = now
		local castSpellID = onStage2CastStart(now, 0, unit)
		if castSpellID then
			stage2Cast.spellID = castSpellID
			castSpellIDs[castBarID] = castSpellID
		else
			self:ScheduleCallback(STAGE2_CAST_CALLBACK_ID, 0.6, function() self:CheckStage2Cast() end)
		end
	end
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

	local castStart = castCollector[castBarID]
	if not castStart then return end
	local castSpellID = castSpellIDs[castBarID]
	if stage2Cast.units[castBarID] then
		resetStage2CastState()
	else
		clearCastEntry(castBarID, false)
	end
	if castSpellID then return end

	local now = GetTime()
	local castDuration = now - castStart
	local powerType = UnitPowerType(unit)
	if self:GetStage() == 1 then
		if powerType ~= 0 then return end
		if castDuration >= 0.7 and castDuration < 1.3 then -- Lucent Beam (1.0s)
			self:LucentBeam(castDuration, false)
		elseif castDuration >= 4.0 and castDuration < 6.0 then -- Lunar Rage (5.0s)
			lunarRageDoneUnits[unit] = true
			self:LunarRage(castDuration, unit)
		end
	else
		if powerType == 0 then return end
		if castDuration >= 1.7 and castDuration < 2.3 then -- Cyclone (drops target) or Prismatic Affliction (2.0s)
			if not UnitExists(unit .. "target") then
				if now - timers.prevCyclone > 15 or timers.isPrevCycloneFallback then
					self:Cyclone(castDuration, false)
				end
			else
				if now - timers.prevPrismaticAffliction > 15 then
					self:PrismaticAffliction(castDuration)
				end
			end
		end
	end
end

function mod:UNIT_SPELLCAST_STOP(_, _, _, _, castBarID)
	clearCastEntry(castBarID, false)
end

function mod:UNIT_SPELLCAST_INTERRUPTED(_, _, _, _, _, castBarID)
	clearCastEntry(castBarID, true)
end

function mod:UNIT_SPELLCAST_CHANNEL_START(_, unit, _, _, castBarID)
	if self:GetStage() ~= 1 or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) or UnitPowerType(unit) ~= 0 then return end

	lunarRageDoneUnits[unit] = true
	local now = GetTime()
	handleLunarRageChannelStart(castBarID, unit, now, 0)
end

function mod:UNIT_SPELLCAST_CHANNEL_STOP(_, unit, _, _, interruptedBy, castBarID)
	if self:GetStage() ~= 1 or not lunarRageChannel.isCastBarActive then return end
	if (castBarID and castBarID == lunarRageChannel.castBarID) or (unit and unit == lunarRageChannel.unit) then
		local now = GetTime()
		local isDead = unit and UnitIsDead(unit)
		if interruptedBy or isDead then
			self:StopCastBar(1306794, 2)
			lunarRageChannel = { isCastBarActive = false, start = 0 }
			if isDead then
				markDeadHuntress(now)
			end
		elseif now - lunarRageChannel.start >= 14.2 then
			lunarRageChannel = { isCastBarActive = false, start = 0 }
		end
	end
end

function mod:PollRaidTargets()
	local now = GetTime()
	if self:GetStage() == 1 then
		for scanUnit, state in next, availableHuntressUnits do
			if not UnitCanAttack("player", scanUnit) or self:UnitLevel(scanUnit) ~= -1 or UnitPowerType(scanUnit) ~= 0 then
				availableHuntressUnits[scanUnit] = nil
			elseif UnitIsDead(scanUnit) then
				if lunarRageChannel.isCastBarActive and lunarRageChannel.unit == scanUnit then
					self:StopCastBar(1306794, 2)
					lunarRageChannel = { isCastBarActive = false, start = 0 }
				end
				availableHuntressUnits[scanUnit] = nil
				markDeadHuntress(now)
			else
				local currentCastBarID = self:UnitCastBarID(scanUnit)
				if currentCastBarID then
					if currentCastBarID ~= state.ignoredCastBarID then
						if not state.castStart then
							state.castStart = now - 0.1
							state.castBarID = currentCastBarID
							state.castSpellID = nil
							local elapsed = state.castStart - timers.pullTime
							local hasSpellTarget = UnitSpellTargetName(scanUnit) ~= nil
							if hasSpellTarget then
								state.castSpellID = 1288490
								self:LucentBeam(0.1, false)
							elseif timers.lunarRageCount <= 2 and not state.hasCastLunarRage and elapsed >= 18 then
								state.castSpellID = 1306794
								state.hasCastLunarRage = true
								self:LunarRage(0.1, scanUnit)
							end
						elseif currentCastBarID ~= state.castBarID then
							state.castBarID = currentCastBarID
						end
						if not state.castSpellID and now - state.castStart >= 1.25 then
							state.castSpellID = 1306794
							state.hasCastLunarRage = true
							self:LunarRage(now - state.castStart, scanUnit)
						end
					end
				else
					state.ignoredCastBarID = nil
					if state.castStart then
						local castDuration = (now - 0.1) - state.castStart
						local castSpellID = state.castSpellID
						state.castStart = nil
						state.castBarID = nil
						state.castSpellID = nil
						if not castSpellID then
							if castDuration >= 0.6 and castDuration < 1.3 then
								self:LucentBeam(castDuration, false)
							elseif castDuration >= 4.0 and castDuration < 6.0 then
								state.hasCastLunarRage = true
								self:LunarRage(castDuration, scanUnit)
							end
						end
					end
				end

				local currentChannelBarID = self:UnitChannelBarID(scanUnit)
				if currentChannelBarID then
					state.hasCastLunarRage = true
					if not state.channelStart then
						state.channelStart = now - 0.1
						handleLunarRageChannelStart(nil, scanUnit, now, 0.1)
					end
				else
					state.channelStart = nil
				end
			end
		end
		if next(availableHuntressUnits) then
			self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
		end
		return
	end

	if stage2Cast.start and getActiveStage2Unit() then
		polledBoss.castStart = nil
		polledBoss.castSpellID = nil
		polledBoss.swapStart = nil
		if polledBoss.unit and UnitCanAttack("player", polledBoss.unit) and self:UnitLevel(polledBoss.unit) == -1 and not UnitIsDead(polledBoss.unit) and UnitPowerType(polledBoss.unit) ~= 0 then
			local activeCastBarID = self:UnitCastBarID(polledBoss.unit)
			polledBoss.castBarID = activeCastBarID
			polledBoss.ignoredCastBarID = activeCastBarID
		end
	else
		local isPolledBossValid = polledBoss.unit and UnitCanAttack("player", polledBoss.unit) and self:UnitLevel(polledBoss.unit) == -1 and not UnitIsDead(polledBoss.unit) and UnitPowerType(polledBoss.unit) ~= 0
		if not isPolledBossValid then
			if polledBoss.unit then
				availableBossUnits[polledBoss.unit] = nil
			end
			local newBossUnit = nil
			for scanUnit in next, availableBossUnits do
				if UnitCanAttack("player", scanUnit) and self:UnitLevel(scanUnit) == -1 and not UnitIsDead(scanUnit) and UnitPowerType(scanUnit) ~= 0 then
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
						polledBoss.castSpellID = onStage2CastStart(polledBoss.castStart, 0.1, polledBoss.unit)
					elseif currentCastBarID ~= polledBoss.castBarID then
						if now - polledBoss.castStart >= 1.7 and not polledBoss.swapStart then
							polledBoss.swapStart = now - 0.1
						end
						polledBoss.castBarID = currentCastBarID
					end
					if polledBoss.swapStart and now - polledBoss.castStart >= 2.25 then
						stage2Cast.castBarSpellID = nil
						stage2Cast.savedPrismaticAfflictionTime = nil
						stage2Cast.prismaticAfflictionNextBarText = nil
						if not polledBoss.castSpellID then
							if not UnitExists(polledBoss.unit .. "target") then
								self:Cyclone(now - polledBoss.castStart, false)
							else
								self:PrismaticAffliction(now - polledBoss.castStart)
							end
						end
						local newStart = polledBoss.swapStart
						local newOffset = now - newStart
						polledBoss.castStart = newStart
						polledBoss.swapStart = nil
						polledBoss.castSpellID = onStage2CastStart(newStart, newOffset, polledBoss.unit)
					end
					if polledBoss.castStart and not polledBoss.castSpellID then
						if not UnitExists(polledBoss.unit .. "target") then
							polledBoss.castSpellID = 1289916
							self:Cyclone(now - polledBoss.castStart, false)
						elseif now - polledBoss.castStart >= 0.60 then
							polledBoss.castSpellID = 1286043
							self:PrismaticAffliction(now - polledBoss.castStart)
						end
					end
				end
			else
				polledBoss.ignoredCastBarID = nil
				if polledBoss.castStart then
					local castDuration = (now - 0.1) - polledBoss.castStart
					local castSpellID = polledBoss.castSpellID
					polledBoss.castStart = nil
					polledBoss.castBarID = nil
					polledBoss.castSpellID = nil
					polledBoss.swapStart = nil
					if castSpellID == 1286043 and castDuration < 1.5 and stage2Cast.savedPrismaticAfflictionTime ~= nil then
						if stage2Cast.castBarSpellID then
							self:StopCastBar(stage2Cast.castBarSpellID, 2)
							stage2Cast.castBarSpellID = nil
						end
						handlePrismaticAfflictionCancelled(now)
					elseif not castSpellID and castDuration < 1.5 and isNearCrystallizeWindow(now) then
						handlePrismaticAfflictionCancelled(now)
					else
						stage2Cast.castBarSpellID = nil
						stage2Cast.savedPrismaticAfflictionTime = nil
						stage2Cast.prismaticAfflictionNextBarText = nil
						if not castSpellID and castDuration >= 1.6 and castDuration < 2.4 then
							if not UnitExists(polledBoss.unit .. "target") then
								self:Cyclone(castDuration, false)
							else
								self:PrismaticAffliction(castDuration)
							end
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

function mod:SentinelWave() -- Small Adds
	self:StopBar(CL.count:format(self:GetRename("adds", 1), timers.sentinelWaveCount))
	timers.sentinelWaveCount = timers.sentinelWaveCount + 1
	self:Bar("adds", 20, CL.count:format(self:GetRename("adds", 1), timers.sentinelWaveCount), 1315286)
	self:ScheduleCallback(SENTINEL_WAVE_CALLBACK_ID, 20, function() self:SentinelWave() end)
end

function mod:BigAddWave() -- Big Add
	local text = CL.count:format(self:GetRename("adds", 2), timers.bigAddWaveCount)
	self:StopBar(text)
	self:Message("adds", "yellow", text, 1331089)
	timers.bigAddWaveCount = timers.bigAddWaveCount + 1
	self:Bar("adds", 60, CL.count:format(self:GetRename("adds", 2), timers.bigAddWaveCount), 1331089)
	self:ScheduleCallback(BIG_ADD_WAVE_CALLBACK_ID, 60, function() self:BigAddWave() end)
	self:PlaySound("adds", "info")
end

function mod:Debilitate()
	if self:GetStage() ~= 1 then return end
	local text = CL.count:format(self:GetRename(1307882), timers.debilitateCount)
	self:StopBar(text)
	self:Message(1307882, "orange", text)
	timers.debilitateCount = timers.debilitateCount + 1
	self:Bar(1307882, 30, CL.count:format(self:GetRename(1307882), timers.debilitateCount))
	self:ScheduleCallback(1307882, 30, function() self:Debilitate() end)
	self:PlaySound(1307882, "alert")
end

function mod:CheckLunarRageCast(castBarID, unit)
	local castStart = castCollector[castBarID]
	if not castStart or castSpellIDs[castBarID] or self:GetStage() ~= 1 then return end
	if self:UnitCastBarID(unit) ~= castBarID then
		clearCastEntry(castBarID, false)
		return
	end
	castSpellIDs[castBarID] = 1306794
	lunarRageDoneUnits[unit] = true
	local now = GetTime()
	self:LunarRage(now - castStart, unit)
end

function mod:CheckStage2Cast()
	if not stage2Cast.start or stage2Cast.spellID or self:GetStage() ~= 2 then return end
	local activeUnit = getActiveStage2Unit()
	if not activeUnit then
		resetStage2CastState()
		return
	end
	local elapsed = GetTime() - stage2Cast.start
	if not UnitExists(activeUnit .. "target") then
		stage2Cast.spellID = 1289916
		for trackedCastBarID in next, stage2Cast.units do
			castSpellIDs[trackedCastBarID] = 1289916
		end
		self:Cyclone(elapsed, false)
	else
		stage2Cast.spellID = 1286043
		for trackedCastBarID in next, stage2Cast.units do
			castSpellIDs[trackedCastBarID] = 1286043
		end
		self:PrismaticAffliction(elapsed)
	end
end

function mod:LucentBeam(elapsedCast, isFallback) -- Beams
	elapsedCast = elapsedCast or 0
	self:CancelCallback(1288490)
	local now = GetTime()
	local castStart = now - elapsedCast
	if math.abs(castStart - timers.prevLucentBeamCastStart) < 0.15 then return end
	timers.prevLucentBeamCastStart = castStart

	if not lucentBeamTrackers.isFirstLucentBeamWaveDone and castStart - timers.pullTime < 22 then
		lucentBeamTrackers.isFirstLucentBeamWaveDone = true
		for i = 1, 2 do
			local huntress = lucentBeamTrackers.huntresses[i]
			huntress.nextLucentBeamTime = castStart + huntress.cooldown
			huntress.lastLucentBeamCastTime = castStart
			huntress.isAlive = true
		end
	else
		local matchedHuntress = nil
		local closestTimeDifference = 9999
		for i = 1, 2 do
			local huntress = lucentBeamTrackers.huntresses[i]
			if huntress.isAlive and castStart - huntress.lastLucentBeamCastTime >= 10 then
				local timeDifference = math.abs(castStart - huntress.nextLucentBeamTime)
				if timeDifference < closestTimeDifference then
					closestTimeDifference = timeDifference
					matchedHuntress = huntress
				end
			end
		end
		if not matchedHuntress or closestTimeDifference > 2.5 then
			for i = 1, #lucentBeamTrackers.pendingLunarRageTimes do
				local lunarRageTime = lucentBeamTrackers.pendingLunarRageTimes[i]
				if math.abs(castStart - (lunarRageTime + 20.63)) < 2.5 then
					for j = 1, 2 do
						local huntress = lucentBeamTrackers.huntresses[j]
						if not huntress.hasCastLunarRage and castStart - huntress.lastLucentBeamCastTime >= 10 then
							huntress.hasCastLunarRage = true
							matchedHuntress = huntress
							closestTimeDifference = 0
							table.remove(lucentBeamTrackers.pendingLunarRageTimes, i)
							break
						end
					end
					break
				end
			end
		end
		if not matchedHuntress or closestTimeDifference > 2.5 then
			for i = 1, 2 do
				local huntress = lucentBeamTrackers.huntresses[i]
				if castStart - huntress.lastLucentBeamCastTime >= 10 then
					local timeDifference = math.abs(castStart - huntress.nextLucentBeamTime)
					if timeDifference < closestTimeDifference then
						closestTimeDifference = timeDifference
						matchedHuntress = huntress
					end
				end
			end
		end
		if matchedHuntress then
			matchedHuntress.isAlive = true
			matchedHuntress.nextLucentBeamTime = castStart + matchedHuntress.cooldown
			matchedHuntress.lastLucentBeamCastTime = castStart
			local otherHuntress = matchedHuntress == lucentBeamTrackers.huntresses[1] and lucentBeamTrackers.huntresses[2] or lucentBeamTrackers.huntresses[1]
			for i = #lucentBeamTrackers.pendingLunarRageTimes, 1, -1 do
				local lunarRageTime = lucentBeamTrackers.pendingLunarRageTimes[i]
				if castStart >= lunarRageTime and castStart < lunarRageTime + 19.5 and not otherHuntress.hasCastLunarRage then
					otherHuntress.hasCastLunarRage = true
					local afterLunarRage = lunarRageTime + 20.63
					if afterLunarRage > otherHuntress.nextLucentBeamTime then
						otherHuntress.nextLucentBeamTime = afterLunarRage
					end
					table.remove(lucentBeamTrackers.pendingLunarRageTimes, i)
					break
				end
			end
		end
	end

	if now - timers.prevLucentBeam >= 3 then
		timers.prevLucentBeam = castStart
		local text = CL.count:format(self:GetRename(1288490), timers.lucentBeamCount)
		self:StopBar(text)
		if lucentBeamTrackers.activeLucentBeamBarText == text then
			lucentBeamTrackers.activeLucentBeamBarText = nil
			lucentBeamTrackers.activeLucentBeamBarEndTime = 0
		end
		self:Message(1288490, "orange", text)
		if not isFallback and elapsedCast < 0.8 then
			self:CastBar(1288490, 1.0 - elapsedCast, 2)
		end
		timers.lucentBeamCount = timers.lucentBeamCount + 1
		updateLucentBeamBar(now)
		self:PlaySound(1288490, "alert")
	else
		updateLucentBeamBar(now)
	end
end

function mod:LunarRage(elapsedCast, unit)
	elapsedCast = elapsedCast or 0
	local now = GetTime()
	local castStart = now - elapsedCast
	if math.abs(castStart - timers.prevLunarRage) < 0.3 then return end
	timers.prevLunarRage = castStart

	local firstHuntress = lucentBeamTrackers.huntresses[1]
	local secondHuntress = lucentBeamTrackers.huntresses[2]
	local castingHuntress = nil
	if firstHuntress.hasCastLunarRage and not secondHuntress.hasCastLunarRage then
		castingHuntress = secondHuntress
	elseif secondHuntress.hasCastLunarRage and not firstHuntress.hasCastLunarRage then
		castingHuntress = firstHuntress
	elseif not firstHuntress.hasCastLunarRage and not secondHuntress.hasCastLunarRage then
		if firstHuntress.isAlive and not secondHuntress.isAlive then
			castingHuntress = firstHuntress
		elseif secondHuntress.isAlive and not firstHuntress.isAlive then
			castingHuntress = secondHuntress
		else
			lucentBeamTrackers.pendingLunarRageTimes[#lucentBeamTrackers.pendingLunarRageTimes + 1] = castStart
		end
	end
	if castingHuntress then
		castingHuntress.hasCastLunarRage = true
		castingHuntress.isAlive = true
		local afterLunarRage = castStart + 20.63
		if afterLunarRage > castingHuntress.nextLucentBeamTime then
			castingHuntress.nextLucentBeamTime = afterLunarRage
		end
	end
	updateLucentBeamBar(now)

	local lunarRageMessageText = self:GetRename(1306794, 1)
	local npcName = unit and self:UnitName(unit)
	self:Message(1306794, "red", npcName and CL.other:format(lunarRageMessageText, npcName) or lunarRageMessageText)
	if elapsedCast < 4.5 then
		self:CastBar(1306794, 5.0 - elapsedCast, 2)
	end
	timers.lunarRageCount = timers.lunarRageCount + 1
	self:PlaySound(1306794, "warning")
end

function mod:Stage2()
	if self:GetStage() == 2 then return end
	self:SetStage(2)
	self:UnregisterEvent("UNIT_SPELLCAST_CHANNEL_START")
	self:UnregisterEvent("UNIT_SPELLCAST_CHANNEL_STOP")
	self:UnregisterEvent("PLAYER_TARGET_CHANGED")
	self:UnregisterEvent("PLAYER_FOCUS_CHANGED")
	self:UnregisterEvent("NAME_PLATE_UNIT_REMOVED")

	self:CancelCallback(1307882)
	self:CancelCallback(1288490)
	self:CancelCallback(LUCENT_BEAM_EXPIRE_CALLBACK_ID)
	self:CancelCallback(RAID_TARGET_POLL_CALLBACK_ID)
	for castBarID in next, castCollector do
		self:CancelCallback(castBarID)
	end
	castCollector = {}
	castSpellIDs = {}
	lunarRageDoneUnits = {}
	availableHuntressUnits = {}
	stage2Cast = { units = {} }
	availableBossUnits = {}
	polledBoss = {}
	lucentBeamTrackers.pendingLunarRageTimes = {}
	timers.isPrevCycloneFallback = false
	timers.isPrismaticAfflictionCancelled = false
	timers.prevPrismaticAfflictionCancelTime = 0
	timers.activeCrystallizeEndTime = 0

	if lucentBeamTrackers.activeLucentBeamBarText then
		self:StopBar(lucentBeamTrackers.activeLucentBeamBarText)
		lucentBeamTrackers.activeLucentBeamBarText = nil
		lucentBeamTrackers.activeLucentBeamBarEndTime = 0
	end
	if lunarRageChannel.isCastBarActive then
		self:StopCastBar(1306794, 2)
		lunarRageChannel = { isCastBarActive = false, start = 0 }
	end
	self:StopBar(CL.count:format(self:GetRename(1307882), timers.debilitateCount))

	local now = GetTime()
	timers.stage2StartTime = now
	timers.nextCycloneTargetTime = now + 13.7
	self:Message("stages", "cyan", self:GetRename("stages", 1), false)
	self:PlaySound("stages", "long")

	timers.nextCrystallizeTime = now + 3.6
	self:Bar(1293889, 3.6, CL.count:format(self:GetRename(1293889), timers.crystallizeCount)) -- Crystallize
	self:ScheduleCallback(1293889, 3.6, function() self:Crystallize() end)

	self:Bar(1289916, 13.6, CL.count:format(self:GetRename(1289916), timers.cycloneCount)) -- Cyclone
	self:ScheduleCallback(1289916, 16.0, function() self:Cyclone(2.4, true) end)

	timers.nextFaerieFireTime = now + 16.9
	self:CDBar(1288561, {16.9, nil, 10}, CL.count:format(self:GetRename(1288561), timers.faerieFireCount)) -- Faerie Fire

	scanRaidTargets()
end

function mod:Crystallize()
	local now = GetTime()
	local text = CL.count:format(self:GetRename(1293889), timers.crystallizeCount)
	self:StopBar(text)
	self:Message(1293889, "cyan", text)

	local isBossStunned = timers.prevCyclone == 0 or now - timers.prevCyclone >= 3.68
	if isBossStunned then
		timers.activeCrystallizeEndTime = now + 10.0
		self:CastBar(1293889, 10, 2)
		if timers.nextCycloneTargetTime > 0 and timers.nextCycloneTargetTime <= now + 10.2 then
			local minCycloneTime = now + 10.0
			if stage2Cast.spellID == 1286043 or polledBoss.castSpellID == 1286043 or (timers.isPrismaticAfflictionCancelled and now - timers.prevPrismaticAfflictionCancelTime < 1.5) then
				minCycloneTime = now + 12.1
			end
			extendCycloneBar(minCycloneTime, now)
		end
		extendFaerieFireBar(now + 10.0, now)
	else
		timers.activeCrystallizeEndTime = 0
	end

	local nextDelay = timers.crystallizeCount == 1 and 41.4 or 45.0
	timers.crystallizeCount = timers.crystallizeCount + 1
	timers.nextCrystallizeTime = now + nextDelay
	self:Bar(1293889, nextDelay, CL.count:format(self:GetRename(1293889), timers.crystallizeCount))
	self:ScheduleCallback(1293889, nextDelay, function() self:Crystallize() end)
	self:PlaySound(1293889, "info")
end

function mod:Cyclone(elapsedCast, isFallback)
	elapsedCast = elapsedCast or 0
	self:CancelCallback(1289916)
	local now = GetTime()
	local isFallbackCorrection = now - timers.prevCyclone < 20
	if isFallbackCorrection and (isFallback or not timers.isPrevCycloneFallback) then return end
	timers.prevCyclone = now - elapsedCast
	timers.isPrevCycloneFallback = isFallback and true or false

	local text = CL.count:format(self:GetRename(1289916), isFallbackCorrection and (timers.cycloneCount - 1) or timers.cycloneCount)
	if not isFallbackCorrection then
		self:StopBar(text)
		self:Message(1289916, "yellow", text)
		timers.cycloneCount = timers.cycloneCount + 1
	end
	if not isFallback and elapsedCast < 1.8 then
		stage2Cast.castBarSpellID = 1289916
		self:CastBar(1289916, 2.0 - elapsedCast, 2)
	end
	local targetTime = timers.prevCyclone + 42.5
	local minBarDuration = 42.0 - elapsedCast
	local maxBarDuration = 45.5 - elapsedCast
	if timers.nextCrystallizeTime > 0 then
		local checkCrystallize = timers.nextCrystallizeTime
		while targetTime > checkCrystallize + 10.2 do
			checkCrystallize = checkCrystallize + 45.0
		end
		if targetTime >= checkCrystallize and targetTime <= checkCrystallize + 10.2 then
			targetTime = checkCrystallize + 10.5
			minBarDuration = (checkCrystallize + 10.0) - now
			maxBarDuration = minBarDuration + 3.5
		end
	end
	timers.nextCycloneTargetTime = targetTime
	self:CDBar(1289916, {minBarDuration, maxBarDuration}, CL.count:format(self:GetRename(1289916), timers.cycloneCount))
	self:ScheduleCallbackAt(1289916, targetTime + 6.0, function() self:Cyclone(6.0, true) end)
	if not isFallbackCorrection then
		self:PlaySound(1289916, "warning")
	end
end

function mod:PrismaticAffliction(elapsedCast) -- Dispels
	elapsedCast = elapsedCast or 0
	local now = GetTime()
	if now - timers.prevPrismaticAffliction < 15 then return end
	local savedPrevPrismaticAffliction = timers.prevPrismaticAffliction
	timers.prevPrismaticAffliction = now - elapsedCast
	timers.isPrismaticAfflictionCancelled = false

	local text = CL.count:format(self:GetRename(1286043), timers.prismaticAfflictionCount)
	self:StopBar(text)
	self:Message(1286043, "red", text)
	timers.prismaticAfflictionCount = timers.prismaticAfflictionCount + 1
	local nextBarText = CL.count:format(self:GetRename(1286043), timers.prismaticAfflictionCount)
	local targetTime = timers.prevPrismaticAffliction + 63.0
	local minBarDuration = 62.0 - elapsedCast
	local maxBarDuration = 64.5 - elapsedCast
	local isBlockedByCrystallize = false
	if timers.nextCrystallizeTime > 0 then
		local checkCrystallize = timers.nextCrystallizeTime
		while targetTime > checkCrystallize + 10.2 do
			checkCrystallize = checkCrystallize + 45.0
		end
		if targetTime >= checkCrystallize - 0.5 and targetTime <= checkCrystallize + 10.2 then
			targetTime = checkCrystallize + 10.0
			isBlockedByCrystallize = true
		end
	end
	if isBlockedByCrystallize then
		local remainingSeconds = targetTime - now
		self:CDBar(1286043, {remainingSeconds, remainingSeconds + 3.0, 12}, nextBarText)
	else
		self:CDBar(1286043, {minBarDuration, maxBarDuration, 12}, nextBarText)
	end
	if elapsedCast < 1.8 then
		stage2Cast.savedPrismaticAfflictionTime = savedPrevPrismaticAffliction
		stage2Cast.castBarSpellID = 1286043
		stage2Cast.prismaticAfflictionNextBarText = nextBarText
		self:CastBar(1286043, 2.0 - elapsedCast, 2)
	end
	extendCycloneBar(timers.prevPrismaticAffliction + 2.1, now)
	self:PlaySound(1286043, "alarm")
end

function mod:FaerieFire() -- Tank Debuff
	local now = GetTime()
	if timers.prevFaerieFire > 0 and now - timers.prevFaerieFire < 25 then return end
	timers.prevFaerieFire = now

	local text = CL.count:format(self:GetRename(1288561), timers.faerieFireCount)
	self:StopBar(text)
	self:Message(1288561, "purple", text)
	timers.faerieFireCount = timers.faerieFireCount + 1

	local targetTime = now + 30.0
	if timers.nextCrystallizeTime > 0 then
		local checkCrystallize = timers.nextCrystallizeTime
		while targetTime > checkCrystallize + 10.2 do
			checkCrystallize = checkCrystallize + 45.0
		end
		if targetTime >= checkCrystallize and targetTime <= checkCrystallize + 10.2 then
			targetTime = checkCrystallize + 10.0
		end
	end
	timers.nextFaerieFireTime = targetTime
	self:CDBar(1288561, {targetTime - now, nil, 10}, CL.count:format(self:GetRename(1288561), timers.faerieFireCount))
	self:PlaySound(1288561, "info")
end
