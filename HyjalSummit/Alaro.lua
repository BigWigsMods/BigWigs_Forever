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
local RAID_UNIT_TO_TARGET = {}
for i = 1, 40 do
	RAID_UNIT_TO_TARGET["raid" .. i] = "raid" .. i .. "target"
end

local castCollector = {}
local castSpellIDs = {}
local lunarRageDoneUnits = {}
local polledHuntressUnits = {}
local lucentBeamTrackers = {
	huntresses = {
		{ nextLucentBeamTime = 0, savedLucentBeamTime = 0, lastLucentBeamCastTime = -99, hasCastLunarRage = false, isAlive = true },
		{ nextLucentBeamTime = 0, savedLucentBeamTime = 0, lastLucentBeamCastTime = -99, hasCastLunarRage = false, isAlive = true },
	},
	firstLucentBeamWaveDone = false,
	activeLucentBeamBarText = nil,
	activeLucentBeamBarEndTime = 0,
}
local lunarRageChannel = {
	castBarID = nil,
	unit = nil,
	castBarText = nil,
	start = 0,
}
local stage2Cast = {
	start = nil,
	units = {},
	spellID = nil,
	castBarText = nil,
	savedPrismaticAfflictionTime = nil,
	prismaticAfflictionNextBarText = nil,
}
local polledBoss = {
	units = {},
	unit = nil,
	castBarID = nil,
	castStart = nil,
	castSpellID = nil,
	ignoredCastBarID = nil,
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
	prevLucentBeam = 0,
	prevLucentBeamCastStart = 0,
	prevLunarRage = 0,
	prevLunarRageChannel = 0,
	prevCyclone = 0,
	prevCycloneWasFallback = false,
	nextCycloneTargetTime = 0,
	prevPrismaticAffliction = 0,
	prismaticAfflictionWasCancelled = false,
	prevPrismaticAfflictionCancelTime = 0,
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
	[1288490] = {CL.beams}, -- Lucent Beam (Beams)
	[1306794] = {1306794}, -- Lunar Rage
	[1307882] = {1307882}, -- Debilitate
	[1293889] = {1293889}, -- Crystallize
	[1289916] = {CL.tornadoes}, -- Cyclone (Tornadoes)
	[1286043] = {CL.dispels}, -- Prismatic Affliction (Dispels)
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1300821, soundOnApplied = "alarm", soundOnAppliedDose = "alarm", dispel = "magic"}, -- Lucent Beam
	{1288558, soundOnApplied = "warning", dispel = "curse"}, -- Enfeeble
	{1290040, soundOnApplied = "none", tip = CL.postDebuffNote:format(mod:SpellName(1288558))}, -- Enfeeble (Post-Expiration)
	{1288559, soundOnApplied = "warning", dispel = "poison"}, -- Bloom
	{1288560, soundOnApplied = "warning", dispel = "disease", mechanic = "snared"}, -- Wither
	{1289941, soundOnApplied = "alarm", mechanic = "stunned", tip = CL.debuffHitByCastNote:format(mod:SpellName(1289916))}, -- Cyclonic Winds
	{1288561, soundOnApplied = "warning", note = CL.tank_debuff}, -- Faerie Fire (Elder Minderel)
	{1289452, soundOnApplied = "info", dispel = "magic"}, -- Faerie Fire (Druid of the Talon)
	{1331079, soundOnApplied = "none"}, -- Moonfire
})

function mod:GetOptions()
	return {
		"stages",
		"adds",
		-- Stage 1
		{1288490, "CASTBAR"}, -- Lucent Beam
		{1306794, "CASTBAR"}, -- Lunar Rage
		1307882, -- Debilitate
		-- Stage 2
		{1293889, "CASTBAR"}, -- Crystallize
		{1289916, "CASTBAR"}, -- Cyclone
		{1286043, "CASTBAR"}, -- Prismatic Affliction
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
	for i = 1, 2 do
		local huntress = lucentBeamTrackers.huntresses[i]
		if huntress.isAlive and huntress.nextLucentBeamTime > 0 and now >= huntress.nextLucentBeamTime + 2.75 then
			huntress.isAlive = false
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
			mod:CDBar(1288490, {math.max(0.5, remainingSeconds - 0.5), remainingSeconds + 2.4}, nextBarText)
		end
	elseif lucentBeamTrackers.activeLucentBeamBarText then
		mod:StopBar(lucentBeamTrackers.activeLucentBeamBarText)
		lucentBeamTrackers.activeLucentBeamBarText = nil
		lucentBeamTrackers.activeLucentBeamBarEndTime = 0
	end
	if nextExpiringLucentBeamHuntress then
		mod:ScheduleCallbackAt(LUCENT_BEAM_EXPIRE_CALLBACK_ID, nextExpiringLucentBeamHuntress.nextLucentBeamTime + 2.8, expireMissedLucentBeam)
	end
end

local function markDeadHuntress(now)
	if mod:GetStage() ~= 1 then return end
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
	local targetList, count = mod:GetTargetList()
	if mod:GetStage() == 1 then
		polledHuntressUnits = {}
		local now = GetTime()
		for i = 44, count do
			local scanUnit = targetList[i]
			if UnitCanAttack("player", scanUnit) and mod:UnitLevel(scanUnit) == -1 and UnitPowerType(scanUnit) == 0 then
				if UnitIsDead(scanUnit) then
					markDeadHuntress(now)
				else
					local _, _, _, _, _, _, _, _, _, initialCastBarID = UnitCastingInfo(scanUnit)
					polledHuntressUnits[scanUnit] = {
						castBarID = initialCastBarID,
						ignoredCastBarID = initialCastBarID,
						hasCastLunarRage = false,
					}
				end
			end
		end
		if next(polledHuntressUnits) then
			mod:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
		else
			mod:CancelCallback(RAID_TARGET_POLL_CALLBACK_ID)
		end
	else
		polledBoss.units = {}
		for i = 44, count do
			local scanUnit = targetList[i]
			if UnitCanAttack("player", scanUnit) and mod:UnitLevel(scanUnit) == -1 and not UnitIsDead(scanUnit) and UnitPowerType(scanUnit) ~= 0 then
				polledBoss.units[scanUnit] = true
			end
		end
		if next(polledBoss.units) then
			mod:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
		else
			mod:CancelCallback(RAID_TARGET_POLL_CALLBACK_ID)
		end
	end
end

local function getActiveStage2Unit()
	for trackedCastBarID, unit in next, stage2Cast.units do
		local _, _, _, _, _, _, _, _, _, currentCastBarID = UnitCastingInfo(unit)
		if currentCastBarID == trackedCastBarID then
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
			mod:CDBar(1289916, {remainingSeconds, remainingSeconds + 2.6}, cycloneBarText)
		end
		mod:ScheduleCallbackAt(1289916, minStartTime + 4.0, function() mod:Cyclone(4.0, true) end)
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
	if not stage2Cast.spellID then
		local delay = math.max(0.05, 0.6 - (now - stage2Cast.start))
		mod:ScheduleCallback(STAGE2_CAST_CALLBACK_ID, delay, function() mod:CheckStage2Cast() end)
	end
end

local function handleLunarRageChannelStart(castBarID, unit, now, offset)
	local sinceLunarRage = now - timers.prevLunarRage
	if sinceLunarRage > 20 then
		mod:LunarRage(5.0 + offset)
		sinceLunarRage = 5.0
	end
	if sinceLunarRage >= 4.0 and sinceLunarRage <= 6.5 and now - timers.prevLunarRageChannel > 3 then
		timers.prevLunarRageChannel = now
		local msg = CL.count:format(mod:GetRename(1306794), timers.lunarRageCount - 1)
		lunarRageChannel.castBarID = castBarID
		lunarRageChannel.unit = unit
		lunarRageChannel.castBarText = msg
		lunarRageChannel.start = now - offset
		mod:CastBar(1306794, 15 - offset, msg)
	end
end

local function getStage2CastSpellID(castStart, unit)
	if timers.cycloneCount == 1 and castStart - timers.stage2StartTime < 16.5 then
		return 1289916
	elseif timers.prevPrismaticAffliction > 0 and not timers.prismaticAfflictionWasCancelled and castStart - timers.prevPrismaticAffliction < 44.0 then
		return 1289916
	elseif timers.prevCyclone > 0 and not timers.prevCycloneWasFallback and castStart - timers.prevCyclone < 19.5 then
		return 1286043
	elseif unit and not UnitExists(unit .. "target") then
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
	timers.prismaticAfflictionWasCancelled = true
	timers.prevPrismaticAfflictionCancelTime = now
	local retryTime = 10.0
	if timers.activeCrystallizeEndTime > now + 0.5 then
		retryTime = timers.activeCrystallizeEndTime - now
	elseif timers.nextCrystallizeTime > now - 1.5 and timers.nextCrystallizeTime <= now + 2.0 then
		retryTime = (timers.nextCrystallizeTime + 10.0) - now
	end
	local msg = CL.count:format(mod:GetRename(1286043), timers.prismaticAfflictionCount)
	mod:Bar(1286043, math.max(1.0, retryTime), msg)
	extendCycloneBar(now + retryTime + 3.0, now)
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
		if stage2Cast.castBarText then
			mod:StopCastBar(stage2Cast.castBarText)
			stage2Cast.castBarText = nil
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
	polledHuntressUnits = {}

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
		prevLucentBeam = 0,
		prevLucentBeamCastStart = 0,
		prevLunarRage = 0,
		prevLunarRageChannel = 0,
		prevCyclone = 0,
		prevCycloneWasFallback = false,
		nextCycloneTargetTime = 0,
		prevPrismaticAffliction = 0,
		prismaticAfflictionWasCancelled = false,
		prevPrismaticAfflictionCancelTime = 0,
		nextCrystallizeTime = 0,
		activeCrystallizeEndTime = 0,
	}

	self:SetStage(1)

	local smallAddsText = CL.count:format(self:GetRename("adds", 1), timers.sentinelWaveCount)
	local bigAddText = CL.count:format(self:GetRename("adds", 2), timers.bigAddWaveCount)
	local debilitateText = CL.count:format(self:GetRename(1307882), timers.debilitateCount)
	local lucentBeamText = CL.count:format(self:GetRename(1288490), timers.lucentBeamCount)
	lucentBeamTrackers = {
		huntresses = {
			{ nextLucentBeamTime = now + 16.1, savedLucentBeamTime = now + 16.1, lastLucentBeamCastTime = -99, hasCastLunarRage = false, isAlive = true },
			{ nextLucentBeamTime = now + 16.1, savedLucentBeamTime = now + 16.1, lastLucentBeamCastTime = -99, hasCastLunarRage = false, isAlive = true },
		},
		firstLucentBeamWaveDone = false,
		activeLucentBeamBarText = lucentBeamText,
		activeLucentBeamBarEndTime = now + 15.5,
	}
	lunarRageChannel = { start = 0 }
	stage2Cast = { units = {} }
	polledBoss = { units = {} }

	self:Bar("adds", 20, smallAddsText, 1315286)
	self:Bar(1307882, 35, debilitateText) -- Debilitate
	self:Bar("adds", 60, bigAddText, 1331089)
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
	if self:GetStage() == 1 then
		if GetTime() - timers.pullTime < 10 then return end
		self:Stage2()
	elseif not (stage2Cast.start and getActiveStage2Unit()) and next(polledBoss.units) then
		self:PollRaidTargets()
	end
end

function mod:UNIT_TARGET(_, unit)
	local targetUnit = RAID_UNIT_TO_TARGET[unit]
	if targetUnit then
		if self:GetStage() == 1 then
			if UnitCanAttack("player", targetUnit) and self:UnitLevel(targetUnit) == -1 and UnitPowerType(targetUnit) == 0 then
				if UnitIsDead(targetUnit) then
					polledHuntressUnits[targetUnit] = nil
					markDeadHuntress(GetTime())
				else
					local _, _, _, _, _, _, _, _, _, initialCastBarID = UnitCastingInfo(targetUnit)
					polledHuntressUnits[targetUnit] = {
						castBarID = initialCastBarID,
						ignoredCastBarID = initialCastBarID,
						hasCastLunarRage = false,
					}
					if not self:HasCallback(RAID_TARGET_POLL_CALLBACK_ID) then
						self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
					end
				end
			else
				polledHuntressUnits[targetUnit] = nil
			end
		else
			if UnitCanAttack("player", targetUnit) and self:UnitLevel(targetUnit) == -1 and not UnitIsDead(targetUnit) and UnitPowerType(targetUnit) ~= 0 then
				polledBoss.units[targetUnit] = true
				if not self:HasCallback(RAID_TARGET_POLL_CALLBACK_ID) then
					self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
				end
			else
				polledBoss.units[targetUnit] = nil
			end
		end
		return
	end

	if self:GetStage() == 2 and stage2Cast.start and not stage2Cast.spellID and unit and not UnitExists(unit .. "target") then
		local _, _, _, _, _, _, _, _, _, currentCastBarID = UnitCastingInfo(unit)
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
		if not castGUID then
			if timers.lunarRageCount <= 2 and not lunarRageDoneUnits[unit] and elapsed >= 20 then
				castCollector[castBarID] = now
				self:ScheduleCallback(castBarID, 1.25, function() self:CheckLunarRageCast(castBarID, unit) end)
			end
			return
		end
		castCollector[castBarID] = now
		if (elapsed >= 13 and elapsed < 20) or timers.lunarRageCount > 2 or lunarRageDoneUnits[unit] then
			castSpellIDs[castBarID] = 1288490
			self:LucentBeam(0, false)
		else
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
		local spellID = getStage2CastSpellID(now, unit)
		if spellID == 1289916 then
			stage2Cast.spellID = 1289916
			castSpellIDs[castBarID] = 1289916
			self:Cyclone(0, false)
		elseif spellID == 1286043 then
			stage2Cast.spellID = 1286043
			castSpellIDs[castBarID] = 1286043
			self:PrismaticAffliction(0)
		else
			self:ScheduleCallback(STAGE2_CAST_CALLBACK_ID, 0.6, function() self:CheckStage2Cast() end)
		end
	end
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

	local castStart = castCollector[castBarID]
	if not castStart then return end
	local handledSpellID = castSpellIDs[castBarID]
	if stage2Cast.units[castBarID] then
		resetStage2CastState()
	else
		clearCastEntry(castBarID, false)
	end
	if handledSpellID then return end

	local now = GetTime()
	local castDuration = now - castStart
	local powerType = UnitPowerType(unit)
	if self:GetStage() == 1 then
		if powerType ~= 0 then return end
		if castDuration >= 0.7 and castDuration < 1.3 then -- Lucent Beam (1.0s)
			self:LucentBeam(castDuration, false)
		elseif castDuration >= 4.0 and castDuration < 6.0 then -- Lunar Rage (5.0s)
			lunarRageDoneUnits[unit] = true
			self:LunarRage(castDuration)
		end
	else
		if powerType == 0 then return end
		if castDuration >= 1.7 and castDuration < 2.3 then -- Cyclone (drops target) or Prismatic Affliction (2.0s)
			if not UnitExists(unit .. "target") then
				if now - timers.prevCyclone > 15 or timers.prevCycloneWasFallback then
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
	if self:GetStage() ~= 1 or not lunarRageChannel.castBarText then return end
	if (castBarID and castBarID == lunarRageChannel.castBarID) or (unit and unit == lunarRageChannel.unit) then
		local now = GetTime()
		if interruptedBy or (unit and UnitIsDead(unit)) then
			self:StopCastBar(lunarRageChannel.castBarText)
			lunarRageChannel = { start = 0 }
			if unit and UnitIsDead(unit) then
				markDeadHuntress(now)
			end
		elseif now - lunarRageChannel.start >= 14.2 then
			lunarRageChannel = { start = 0 }
		end
	end
end

function mod:PollRaidTargets()
	local now = GetTime()
	if self:GetStage() == 1 then
		for scanUnit, state in next, polledHuntressUnits do
			if not UnitCanAttack("player", scanUnit) or self:UnitLevel(scanUnit) ~= -1 or UnitPowerType(scanUnit) ~= 0 then
				polledHuntressUnits[scanUnit] = nil
			elseif UnitIsDead(scanUnit) then
				if lunarRageChannel.castBarText and lunarRageChannel.unit == scanUnit then
					self:StopCastBar(lunarRageChannel.castBarText)
					lunarRageChannel = { start = 0 }
				end
				polledHuntressUnits[scanUnit] = nil
				markDeadHuntress(now)
			else
				local _, _, _, _, _, _, _, _, _, currentCastBarID = UnitCastingInfo(scanUnit)
				if currentCastBarID then
					if currentCastBarID ~= state.ignoredCastBarID then
						if not state.castStart then
							state.castStart = now - 0.1
							state.castBarID = currentCastBarID
							state.castSpellID = nil
							local elapsed = state.castStart - timers.pullTime
							if (elapsed >= 13 and elapsed < 20) or timers.lunarRageCount > 2 or state.hasCastLunarRage then
								state.castSpellID = 1288490
								self:LucentBeam(0.1, false)
							end
						elseif currentCastBarID ~= state.castBarID then
							state.castBarID = currentCastBarID
						end
						if not state.castSpellID and now - state.castStart >= 1.25 then
							state.castSpellID = 1306794
							state.hasCastLunarRage = true
							self:LunarRage(now - state.castStart)
						end
					end
				else
					state.ignoredCastBarID = nil
					if state.castStart then
						local castDuration = (now - 0.1) - state.castStart
						local handledSpellID = state.castSpellID
						state.castStart = nil
						state.castBarID = nil
						state.castSpellID = nil
						if not handledSpellID then
							if castDuration >= 0.6 and castDuration < 1.3 then
								self:LucentBeam(castDuration, false)
							elseif castDuration >= 4.0 and castDuration < 6.0 then
								state.hasCastLunarRage = true
								self:LunarRage(castDuration)
							end
						end
					end
				end

				local _, _, _, _, _, _, _, _, _, _, currentChannelBarID = UnitChannelInfo(scanUnit)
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
		if next(polledHuntressUnits) then
			self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
		end
		return
	end

	if stage2Cast.start and getActiveStage2Unit() then
		polledBoss.castStart = nil
		polledBoss.castSpellID = nil
		if polledBoss.unit and UnitCanAttack("player", polledBoss.unit) and self:UnitLevel(polledBoss.unit) == -1 and not UnitIsDead(polledBoss.unit) and UnitPowerType(polledBoss.unit) ~= 0 then
			local _, _, _, _, _, _, _, _, _, activeCastBarID = UnitCastingInfo(polledBoss.unit)
			polledBoss.castBarID = activeCastBarID
			polledBoss.ignoredCastBarID = activeCastBarID
		end
	else
		local isPolledBossValid = polledBoss.unit and UnitCanAttack("player", polledBoss.unit) and self:UnitLevel(polledBoss.unit) == -1 and not UnitIsDead(polledBoss.unit) and UnitPowerType(polledBoss.unit) ~= 0
		if not isPolledBossValid then
			if polledBoss.unit then
				polledBoss.units[polledBoss.unit] = nil
			end
			local newBossUnit = nil
			for scanUnit in next, polledBoss.units do
				if UnitCanAttack("player", scanUnit) and self:UnitLevel(scanUnit) == -1 and not UnitIsDead(scanUnit) and UnitPowerType(scanUnit) ~= 0 then
					newBossUnit = scanUnit
					break
				end
				polledBoss.units[scanUnit] = nil
			end
			if newBossUnit then
				local _, _, _, _, _, _, _, _, _, newCastBarID = UnitCastingInfo(newBossUnit)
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
				polledBoss = { units = {} }
			end
		end

		if polledBoss.unit then
			local _, _, _, _, _, _, _, _, _, currentCastBarID = UnitCastingInfo(polledBoss.unit)
			if currentCastBarID then
				if currentCastBarID ~= polledBoss.ignoredCastBarID then
					if not polledBoss.castStart then
						stage2Cast.castBarText = nil
						stage2Cast.savedPrismaticAfflictionTime = nil
						stage2Cast.prismaticAfflictionNextBarText = nil
						polledBoss.castStart = now - 0.1
						polledBoss.castBarID = currentCastBarID
						local spellID = getStage2CastSpellID(polledBoss.castStart, polledBoss.unit)
						if spellID == 1289916 then
							polledBoss.castSpellID = 1289916
							self:Cyclone(0.1, false)
						elseif spellID == 1286043 then
							polledBoss.castSpellID = 1286043
							self:PrismaticAffliction(0.1)
						else
							polledBoss.castSpellID = nil
						end
					elseif currentCastBarID ~= polledBoss.castBarID then
						polledBoss.castBarID = currentCastBarID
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
					local handledSpellID = polledBoss.castSpellID
					polledBoss.castStart = nil
					polledBoss.castBarID = nil
					polledBoss.castSpellID = nil
					if handledSpellID == 1286043 and castDuration < 1.5 and stage2Cast.savedPrismaticAfflictionTime ~= nil then
						if stage2Cast.castBarText then
							self:StopCastBar(stage2Cast.castBarText)
							stage2Cast.castBarText = nil
						end
						handlePrismaticAfflictionCancelled(now)
					elseif not handledSpellID and castDuration < 1.5 and isNearCrystallizeWindow(now) then
						handlePrismaticAfflictionCancelled(now)
					else
						stage2Cast.castBarText = nil
						stage2Cast.savedPrismaticAfflictionTime = nil
						stage2Cast.prismaticAfflictionNextBarText = nil
						if not handledSpellID and castDuration >= 1.6 and castDuration < 2.4 then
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

	if next(polledBoss.units) then
		self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
	end
end

function mod:SentinelWave()
	local msg = CL.count:format(self:GetRename("adds", 1), timers.sentinelWaveCount)
	self:StopBar(msg)
	timers.sentinelWaveCount = timers.sentinelWaveCount + 1
	local nextBarText = CL.count:format(self:GetRename("adds", 1), timers.sentinelWaveCount)
	self:Bar("adds", 20, nextBarText, 1315286)
	self:ScheduleCallback(SENTINEL_WAVE_CALLBACK_ID, 20, function() self:SentinelWave() end)
end

function mod:BigAddWave()
	local msg = CL.count:format(self:GetRename("adds", 2), timers.bigAddWaveCount)
	self:StopBar(msg)
	self:Message("adds", "yellow", msg, 1331089)
	timers.bigAddWaveCount = timers.bigAddWaveCount + 1
	local nextBarText = CL.count:format(self:GetRename("adds", 2), timers.bigAddWaveCount)
	self:Bar("adds", 60, nextBarText, 1331089)
	self:ScheduleCallback(BIG_ADD_WAVE_CALLBACK_ID, 60, function() self:BigAddWave() end)
	self:PlaySound("adds", "info")
end

function mod:Debilitate()
	if self:GetStage() ~= 1 then return end
	local msg = CL.count:format(self:GetRename(1307882), timers.debilitateCount)
	self:StopBar(msg)
	self:Message(1307882, "orange", msg)
	timers.debilitateCount = timers.debilitateCount + 1
	local nextBarText = CL.count:format(self:GetRename(1307882), timers.debilitateCount)
	self:Bar(1307882, 30, nextBarText)
	self:ScheduleCallback(1307882, 30, function() self:Debilitate() end)
	self:PlaySound(1307882, "alert")
end

function mod:CheckLunarRageCast(castBarID, unit)
	local castStart = castCollector[castBarID]
	if not castStart or castSpellIDs[castBarID] or self:GetStage() ~= 1 then return end
	local _, _, _, _, _, _, _, _, _, currentCastBarID = UnitCastingInfo(unit)
	if currentCastBarID ~= castBarID then
		clearCastEntry(castBarID, false)
		return
	end
	castSpellIDs[castBarID] = 1306794
	lunarRageDoneUnits[unit] = true
	local now = GetTime()
	self:LunarRage(now - castStart)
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

function mod:LucentBeam(elapsedCast, isFallback)
	elapsedCast = elapsedCast or 0
	self:CancelCallback(1288490)
	local now = GetTime()
	local castStart = now - elapsedCast
	if math.abs(castStart - timers.prevLucentBeamCastStart) < 0.15 then return end
	timers.prevLucentBeamCastStart = castStart

	if not lucentBeamTrackers.firstLucentBeamWaveDone and castStart - timers.pullTime < 22 then
		lucentBeamTrackers.firstLucentBeamWaveDone = true
		for i = 1, 2 do
			local huntress = lucentBeamTrackers.huntresses[i]
			huntress.savedLucentBeamTime = huntress.nextLucentBeamTime
			huntress.nextLucentBeamTime = castStart + 31.55
			huntress.lastLucentBeamCastTime = castStart
			huntress.isAlive = true
		end
	else
		local matchedAny = false
		for i = 1, 2 do
			local huntress = lucentBeamTrackers.huntresses[i]
			if huntress.isAlive and castStart - huntress.lastLucentBeamCastTime >= 10 and math.abs(castStart - huntress.nextLucentBeamTime) < 1.5 then
				huntress.savedLucentBeamTime = huntress.nextLucentBeamTime
				huntress.nextLucentBeamTime = castStart + 31.55
				huntress.lastLucentBeamCastTime = castStart
				matchedAny = true
			end
		end
		if not matchedAny then
			local matchedHuntress = nil
			local closestTimeDifference = 9999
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
			if matchedHuntress then
				matchedHuntress.isAlive = true
				matchedHuntress.savedLucentBeamTime = matchedHuntress.nextLucentBeamTime
				matchedHuntress.nextLucentBeamTime = castStart + 31.55
				matchedHuntress.lastLucentBeamCastTime = castStart
			end
		end
	end

	if now - timers.prevLucentBeam >= 3 then
		timers.prevLucentBeam = castStart
		local msg = CL.count:format(self:GetRename(1288490), timers.lucentBeamCount)
		self:StopBar(msg)
		if lucentBeamTrackers.activeLucentBeamBarText == msg then
			lucentBeamTrackers.activeLucentBeamBarText = nil
			lucentBeamTrackers.activeLucentBeamBarEndTime = 0
		end
		self:Message(1288490, "orange", msg)
		if not isFallback and elapsedCast < 0.8 then
			self:CastBar(1288490, 1.0 - elapsedCast, msg)
		end
		timers.lucentBeamCount = timers.lucentBeamCount + 1
		updateLucentBeamBar(now)
		self:PlaySound(1288490, "alert")
	else
		updateLucentBeamBar(now)
	end
end

function mod:LunarRage(elapsedCast)
	elapsedCast = elapsedCast or 0
	local now = GetTime()
	local castStart = now - elapsedCast
	if math.abs(castStart - timers.prevLunarRage) < 0.3 then return end
	timers.prevLunarRage = castStart

	local firstHuntress = lucentBeamTrackers.huntresses[1]
	local secondHuntress = lucentBeamTrackers.huntresses[2]
	local castingHuntress = nil
	local otherHuntress = nil
	if not firstHuntress.hasCastLunarRage and not secondHuntress.hasCastLunarRage then
		if secondHuntress.nextLucentBeamTime < firstHuntress.nextLucentBeamTime then
			castingHuntress = secondHuntress
			otherHuntress = firstHuntress
		else
			castingHuntress = firstHuntress
			otherHuntress = secondHuntress
		end
	elseif not firstHuntress.hasCastLunarRage then
		castingHuntress = firstHuntress
		otherHuntress = secondHuntress
	elseif not secondHuntress.hasCastLunarRage then
		castingHuntress = secondHuntress
		otherHuntress = firstHuntress
	end
	if castingHuntress then
		if castStart - castingHuntress.lastLucentBeamCastTime < 1.5 and castStart - otherHuntress.lastLucentBeamCastTime >= 10 then
			otherHuntress.savedLucentBeamTime = otherHuntress.nextLucentBeamTime
			otherHuntress.nextLucentBeamTime = castingHuntress.nextLucentBeamTime
			otherHuntress.lastLucentBeamCastTime = castingHuntress.lastLucentBeamCastTime
			castingHuntress.nextLucentBeamTime = castingHuntress.savedLucentBeamTime
			castingHuntress.lastLucentBeamCastTime = -99
		elseif castStart - castingHuntress.lastLucentBeamCastTime < 0.95 then
			castingHuntress.nextLucentBeamTime = castingHuntress.savedLucentBeamTime
			castingHuntress.lastLucentBeamCastTime = -99
		end
		castingHuntress.hasCastLunarRage = true
		castingHuntress.isAlive = true
		local afterLunarRage = castStart + 20.63
		if afterLunarRage > castingHuntress.nextLucentBeamTime then
			castingHuntress.nextLucentBeamTime = afterLunarRage
		end
		updateLucentBeamBar(now)
	end

	local msg = CL.count:format(self:GetRename(1306794), timers.lunarRageCount)
	self:Message(1306794, "red", msg)
	if elapsedCast < 4.5 then
		self:CastBar(1306794, 5.0 - elapsedCast, msg)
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
	self:CancelCallback(STAGE2_CAST_CALLBACK_ID)
	for castBarID in next, castCollector do
		self:CancelCallback(castBarID)
	end
	castCollector = {}
	castSpellIDs = {}
	lunarRageDoneUnits = {}
	polledHuntressUnits = {}
	stage2Cast = { units = {} }
	polledBoss = { units = {} }
	timers.prevCycloneWasFallback = false
	timers.prismaticAfflictionWasCancelled = false
	timers.prevPrismaticAfflictionCancelTime = 0
	timers.activeCrystallizeEndTime = 0

	if lucentBeamTrackers.activeLucentBeamBarText then
		self:StopBar(lucentBeamTrackers.activeLucentBeamBarText)
		lucentBeamTrackers.activeLucentBeamBarText = nil
		lucentBeamTrackers.activeLucentBeamBarEndTime = 0
	end
	if lunarRageChannel.castBarText then
		self:StopCastBar(lunarRageChannel.castBarText)
		lunarRageChannel = { start = 0 }
	end
	local debilitateText = CL.count:format(self:GetRename(1307882), timers.debilitateCount)
	self:StopBar(debilitateText)

	local now = GetTime()
	timers.stage2StartTime = now
	timers.nextCycloneTargetTime = now + 13.7
	local stageText = self:GetRename("stages", 1)
	self:Message("stages", "cyan", stageText, false)
	self:PlaySound("stages", "long")

	local crystallizeText = CL.count:format(self:GetRename(1293889), timers.crystallizeCount)
	local cycloneText = CL.count:format(self:GetRename(1289916), timers.cycloneCount)

	timers.nextCrystallizeTime = now + 3.6
	self:Bar(1293889, 3.6, crystallizeText) -- Crystallize
	self:ScheduleCallback(1293889, 3.6, function() self:Crystallize() end)

	self:Bar(1289916, 13.6, cycloneText) -- Cyclone
	self:ScheduleCallback(1289916, 16.0, function() self:Cyclone(2.4, true) end)

	scanRaidTargets()
end

function mod:Crystallize()
	local now = GetTime()
	local msg = CL.count:format(self:GetRename(1293889), timers.crystallizeCount)
	self:StopBar(msg)
	self:Message(1293889, "cyan", msg)

	local bossStunned = timers.prevCyclone == 0 or now - timers.prevCyclone >= 3.68
	if bossStunned then
		timers.activeCrystallizeEndTime = now + 10.0
		self:CastBar(1293889, 10, msg)
		if timers.nextCycloneTargetTime > 0 and timers.nextCycloneTargetTime <= now + 10.2 then
			local minCycloneTime = now + 10.6
			if stage2Cast.spellID == 1286043 or polledBoss.castSpellID == 1286043 or (timers.prismaticAfflictionWasCancelled and now - timers.prevPrismaticAfflictionCancelTime < 1.5) then
				minCycloneTime = now + 13.0
			end
			extendCycloneBar(minCycloneTime, now)
		end
	else
		timers.activeCrystallizeEndTime = 0
	end

	local nextDelay = timers.crystallizeCount == 1 and 41.4 or 45.0
	timers.crystallizeCount = timers.crystallizeCount + 1
	local nextBarText = CL.count:format(self:GetRename(1293889), timers.crystallizeCount)
	timers.nextCrystallizeTime = now + nextDelay
	self:Bar(1293889, nextDelay, nextBarText)
	self:ScheduleCallback(1293889, nextDelay, function() self:Crystallize() end)
	self:PlaySound(1293889, "info")
end

function mod:Cyclone(elapsedCast, isFallback)
	elapsedCast = elapsedCast or 0
	self:CancelCallback(1289916)
	local now = GetTime()
	local isResync = now - timers.prevCyclone < 15
	if isResync and (isFallback or not timers.prevCycloneWasFallback) then return end
	timers.prevCyclone = now - elapsedCast
	timers.prevCycloneWasFallback = isFallback and true or false

	local msg = CL.count:format(self:GetRename(1289916), isResync and (timers.cycloneCount - 1) or timers.cycloneCount)
	if not isResync then
		self:StopBar(msg)
		self:Message(1289916, "yellow", msg)
		timers.cycloneCount = timers.cycloneCount + 1
	end
	if not isFallback and elapsedCast < 1.8 then
		stage2Cast.castBarText = msg
		self:CastBar(1289916, 2.0 - elapsedCast, msg)
	end
	local nextBarText = CL.count:format(self:GetRename(1289916), timers.cycloneCount)
	local targetTime = timers.prevCyclone + 23.0
	local minBarDuration = 22.1 - elapsedCast
	local maxBarDuration = 25.5 - elapsedCast
	if timers.nextCrystallizeTime > 0 and timers.prevCyclone + 22.1 >= timers.nextCrystallizeTime and targetTime <= timers.nextCrystallizeTime + 10.2 then
		targetTime = timers.nextCrystallizeTime + 10.6
		minBarDuration = targetTime - now
		maxBarDuration = minBarDuration + 2.6
	end
	timers.nextCycloneTargetTime = targetTime
	self:CDBar(1289916, {minBarDuration, maxBarDuration}, nextBarText)
	self:ScheduleCallbackAt(1289916, targetTime + 4.0, function() self:Cyclone(4.0, true) end)
	if not isResync then
		self:PlaySound(1289916, "warning")
	end
end

function mod:PrismaticAffliction(elapsedCast)
	elapsedCast = elapsedCast or 0
	local now = GetTime()
	if now - timers.prevPrismaticAffliction < 15 then return end
	local savedPrev = timers.prevPrismaticAffliction
	timers.prevPrismaticAffliction = now - elapsedCast
	timers.prismaticAfflictionWasCancelled = false

	local msg = CL.count:format(self:GetRename(1286043), timers.prismaticAfflictionCount)
	self:StopBar(msg)
	self:Message(1286043, "red", msg)
	timers.prismaticAfflictionCount = timers.prismaticAfflictionCount + 1
	local nextBarText = CL.count:format(self:GetRename(1286043), timers.prismaticAfflictionCount)
	local targetTime = timers.prevPrismaticAffliction + 47.3
	local barDuration = 47.3 - elapsedCast
	local blockedByCrystallize = false
	if timers.nextCrystallizeTime > 0 then
		local checkCrystallize = timers.nextCrystallizeTime
		if targetTime > checkCrystallize + 10.2 then
			checkCrystallize = checkCrystallize + 45.0
		end
		if targetTime >= checkCrystallize and targetTime <= checkCrystallize + 10.2 then
			targetTime = checkCrystallize + 10.0
			blockedByCrystallize = true
		end
	end
	if blockedByCrystallize then
		local remainingSeconds = targetTime - now
		self:CDBar(1286043, {remainingSeconds, remainingSeconds + 3.0}, nextBarText)
	else
		self:Bar(1286043, barDuration, nextBarText)
	end
	if elapsedCast < 1.8 then
		stage2Cast.savedPrismaticAfflictionTime = savedPrev
		stage2Cast.castBarText = msg
		stage2Cast.prismaticAfflictionNextBarText = nextBarText
		self:CastBar(1286043, 2.0 - elapsedCast, msg)
	end
	extendCycloneBar(timers.prevPrismaticAffliction + 3.2, now)
	self:PlaySound(1286043, "alarm")
end
