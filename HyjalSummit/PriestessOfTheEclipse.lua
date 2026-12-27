--------------------------------------------------------------------------------
-- Module Declaration
--

local mod, CL = BigWigs:NewBoss("Priestess of the Eclipse", 2981)
if not mod then return end
mod:RegisterEnableMob(249787) -- Anara Chillwind
mod:SetEncounterID(3341)
mod:SetAllowWin(true)
mod:SetStage(1)

--------------------------------------------------------------------------------
-- Locals
--

local STAGE1_CALLBACK_ID = 1
local STAGE2_CALLBACK_ID = 2
local RAID_TARGET_POLL_CALLBACK_ID = 3

local castCollector = {}
local castSpellIDs = {}
local activeCast = {
	start = nil,
	units = {},
	spellID = nil,
}
local activeCastBarSpellID = nil
local isStage2ChannelStopScheduled = false
local availableBossUnits = {}
local polledBoss = {
	unit = nil,
	castBarID = nil,
	castStart = nil,
	castSpellID = nil,
	ignoredCastBarID = nil,
	swapStart = nil,
	channelStart = nil,
}
local timers = {
	isPrevLunarMarkFallback = false,
	isPrevLunarFireFallback = false,
	isPrevStarfallFallback = false,
	isPrevUmbralMarkFallback = false,
	isPrevUmbralFireFallback = false,
	stage1StartTime = 0,
	stage2StartTime = 0,
	lunarMarkCount = 1,
	lunarFireCount = 1,
	starfallCount = 1,
	astralBulwarkCount = 1,
	lunarCascadeCount = 1,
	umbralMarkCount = 1,
	umbralFireCount = 1,
	singularityCount = 1,
	lunarMarkInStage = 0,
	lunarFireInStage = 0,
	starfallInStage = 0,
	astralBulwarkInStage = 0,
	lunarCascadeInStage = 0,
	umbralMarkInStage = 0,
	umbralFireInStage = 0,
	prevLunarMark = 0,
	prevLunarFire = 0,
	prevLunarFireBeforeCast = 0,
	prevStarfall = 0,
	prevAstralBulwark = 0,
	prevLunarCascade = 0,
	prevUmbralMark = 0,
	prevUmbralFire = 0,
	prevUmbralFireBeforeCast = 0,
	prevSingularity = 0,
}

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "Priestess of the Eclipse",
})
mod.displayName = L.bossName

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	["stages"] = {CL.stage:format(1), CL.stage:format(2), original = false, notes = {CL.stage:format(1), CL.stage:format(2)}}, -- Stages
	[1271351] = {CL.marks, CL.cast:format(CL.marks), notes = {CL.generalNote, CL.castTimerNote}, original = {1271351, CL.cast:format(mod:SpellName(1271351))}}, -- Lunar Mark (Marks)
	[1270650] = {CL.tank_bomb, CL.cast:format(CL.tank_bomb), notes = {CL.generalNote, CL.castTimerNote}, original = {1270650, CL.cast:format(mod:SpellName(1270650))}}, -- Lunar Fire (Tank Bomb)
	[1286114] = {1286114, CL.cast:format(mod:SpellName(1286114)), notes = {CL.generalNote, CL.castTimerNote}, original = false}, -- Starfall
	[1271632] = {1271632, CL.cast:format(mod:SpellName(1271632)), notes = {CL.generalNote, CL.castTimerNote}, original = false}, -- Astral Bulwark
	[1288388] = {CL.knockbacks, CL.cast:format(CL.knockbacks), notes = {CL.generalNote, CL.castTimerNote}, original = {1288388, CL.cast:format(mod:SpellName(1288388))}}, -- Lunar Cascade (Knockbacks)
	[1271352] = {CL.marks, CL.cast:format(CL.marks), notes = {CL.generalNote, CL.castTimerNote}, original = {1271352, CL.cast:format(mod:SpellName(1271352))}}, -- Umbral Mark (Marks)
	[1270651] = {CL.tank_bomb, CL.cast:format(CL.tank_bomb), notes = {CL.generalNote, CL.castTimerNote}, original = {1270651, CL.cast:format(mod:SpellName(1270651))}}, -- Umbral Fire (Tank Bomb)
	[1293989] = {CL.pull_in, CL.cast:format(CL.pull_in), notes = {CL.generalNote, CL.castTimerNote}, original = {1293989, CL.cast:format(mod:SpellName(1293989))}}, -- Singularity (Pull In)
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1271351, soundOnApplied = "warning", dispel = "magic", tip = CL.debuffPossibleAfterCastNote:format(mod:SpellName(1271351))}, -- Lunar Mark
	{1271352, soundOnApplied = "warning", dispel = "magic", tip = CL.debuffPossibleAfterCastNote:format(mod:SpellName(1271352))}, -- Umbral Mark
	{1270650, soundOnApplied = "warning", dispel = "magic", note = CL.tank_debuff, tip = CL.debuffTankAfterCastNote:format(mod:SpellName(1270650))}, -- Lunar Fire (Tank Debuff)
	{1270651, soundOnApplied = "warning", dispel = "magic", note = CL.tank_debuff, tip = CL.debuffTankAfterCastNote:format(mod:SpellName(1270651))}, -- Umbral Fire (Tank Debuff)
	{1271414, soundOnApplied = "underyou", soundOnAppliedDose = "none", mechanic = "snared", note = CL.pools, tip = CL.debuffUnderYouNote}, -- Collapsing Star (Pools)
	{1294914, soundOnApplied = "underyou", soundOnAppliedDose = "none", mechanic = "snared", note = CL.pools, tip = CL.debuffUnderYouNote}, -- Umbral Collapse (Pools)
	{1293991, soundOnApplied = "alarm", note = CL.pull_in, tip = CL.debuffGroupAfterCastNote:format(mod:SpellName(1293989))}, -- Singularity (Pull In)
})

function mod:GetOptions()
	return {
		"stages",
		-- Stage 1
		{1271351, "CASTBAR"}, -- Lunar Mark (Marks)
		{1270650, "TANK_HEALER", "ME_ONLY_EMPHASIZE", "CASTBAR"}, -- Lunar Fire (Tank Bomb)
		{1286114, "CASTBAR"}, -- Starfall
		{1271632, "CASTBAR"}, -- Astral Bulwark
		{1288388, "CASTBAR"}, -- Lunar Cascade (Knockbacks)
		-- Stage 2
		{1271352, "CASTBAR"}, -- Umbral Mark (Marks)
		{1270651, "TANK_HEALER", "ME_ONLY_EMPHASIZE", "CASTBAR"}, -- Umbral Fire (Tank Bomb)
		{1293989, "CASTBAR"}, -- Singularity (Pull In)
	}, {
		[1271351] = CL.stage:format(1),
		[1271352] = CL.stage:format(2),
	}
end

--------------------------------------------------------------------------------
-- Initialization
--

local function startStage1Timers(offset)
	mod:Bar(1270650, 8.4 - offset, CL.count:format(mod:GetRename(1270650), timers.lunarFireCount)) -- Lunar Fire
	mod:Bar(1271351, 12.1 - offset, CL.count:format(mod:GetRename(1271351), timers.lunarMarkCount)) -- Lunar Mark
	mod:Bar(1286114, 18.2 - offset, CL.count:format(mod:GetRename(1286114), timers.starfallCount)) -- Starfall
	mod:Bar(1271632, 60.7 - offset, CL.count:format(mod:GetRename(1271632), timers.astralBulwarkCount)) -- Astral Bulwark

	mod:ScheduleCallback(1270650, 10.4 - offset, function() mod:LunarFire(2.0, true) end)
	mod:ScheduleCallback(1271351, 14.6 - offset, function() mod:LunarMark(2.5, true) end)
	mod:ScheduleCallback(1286114, 20.7 - offset, function() mod:Starfall(2.5, true) end)
	mod:ScheduleCallback(1271632, 63.2 - offset, function() mod:AstralBulwark(2.5) end)
end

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
	isStage2ChannelStopScheduled = false
	availableBossUnits = {}
	polledBoss = {}
	timers = {
		isPrevLunarMarkFallback = false,
		isPrevLunarFireFallback = false,
		isPrevStarfallFallback = false,
		isPrevUmbralMarkFallback = false,
		isPrevUmbralFireFallback = false,
		stage1StartTime = GetTime(),
		stage2StartTime = 0,
		lunarMarkCount = 1,
		lunarFireCount = 1,
		starfallCount = 1,
		astralBulwarkCount = 1,
		lunarCascadeCount = 1,
		umbralMarkCount = 1,
		umbralFireCount = 1,
		singularityCount = 1,
		lunarMarkInStage = 0,
		lunarFireInStage = 0,
		starfallInStage = 0,
		astralBulwarkInStage = 0,
		lunarCascadeInStage = 0,
		umbralMarkInStage = 0,
		umbralFireInStage = 0,
		prevLunarMark = 0,
		prevLunarFire = 0,
		prevLunarFireBeforeCast = 0,
		prevStarfall = 0,
		prevAstralBulwark = 0,
		prevLunarCascade = 0,
		prevUmbralMark = 0,
		prevUmbralFire = 0,
		prevUmbralFireBeforeCast = 0,
		prevSingularity = 0,
	}
	self:SetStage(1)

	startStage1Timers(0)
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
	local castSpellID = castSpellIDs[castBarID] or activeCast.spellID
	castCollector[castBarID] = nil
	castSpellIDs[castBarID] = nil
	activeCast.units[castBarID] = nil
	if castStart and activeCast.start == castStart then
		if getActiveCastUnit() then
			return
		end
		castCollector = {}
		castSpellIDs = {}
		if activeCastBarSpellID then
			mod:StopCastBar(activeCastBarSpellID, 2)
			activeCastBarSpellID = nil
		end
		if castSpellID == 1270650 and timers.lunarFireInStage > 0 then
			mod:StopBar(CL.count:format(mod:GetRename(1270650), timers.lunarFireCount))
			mod:CancelCallback(1270650)
			timers.lunarFireCount = timers.lunarFireCount - 1
			timers.lunarFireInStage = timers.lunarFireInStage - 1
			timers.prevLunarFire = timers.prevLunarFireBeforeCast
		elseif castSpellID == 1270651 and timers.umbralFireInStage > 0 then
			mod:StopBar(CL.count:format(mod:GetRename(1270651), timers.umbralFireCount))
			mod:CancelCallback(1270651)
			timers.umbralFireCount = timers.umbralFireCount - 1
			timers.umbralFireInStage = timers.umbralFireInStage - 1
			timers.prevUmbralFire = timers.prevUmbralFireBeforeCast
		end
	end
end

local function onBossCastStart(now, offset, unit)
	local castTime = now - offset
	local hasSpellTarget = UnitSpellTargetName(unit) ~= nil
	if mod:GetStage() == 1 then
		local elapsed = castTime - timers.stage1StartTime
		if hasSpellTarget and timers.lunarFireInStage < 2 and (timers.prevLunarFire == 0 or castTime - timers.prevLunarFire > 20) then
			mod:LunarFire(offset, false, unit)
			return 1270650
		elseif timers.lunarCascadeInStage == 0 and timers.astralBulwarkInStage == 1 and castTime - timers.prevAstralBulwark >= 2.0 and castTime - timers.prevAstralBulwark < 7.0 then
			mod:LunarCascade(offset)
			return 1288388
		elseif timers.astralBulwarkInStage == 0 and (elapsed >= 59.9 or (timers.starfallInStage >= 3 and timers.lunarMarkInStage >= 3)) then
			mod:AstralBulwark(offset)
			return 1271632
		elseif not hasSpellTarget and timers.starfallInStage == 0 and elapsed >= 16.0 and elapsed < 24.0 then
			mod:Starfall(offset)
			return 1286114
		elseif not hasSpellTarget and timers.starfallInStage >= 1 and timers.starfallInStage < 3 and castTime - timers.prevStarfall >= 17.3 then
			mod:Starfall(offset)
			return 1286114
		elseif not hasSpellTarget and timers.lunarMarkInStage == 0 and elapsed >= 10.0 and elapsed < 16.5 then
			mod:LunarMark(offset)
			return 1271351
		elseif not hasSpellTarget and timers.lunarMarkInStage >= 1 and timers.lunarMarkInStage < 3 and castTime - timers.prevLunarMark >= 20.5 then
			mod:LunarMark(offset)
			return 1271351
		elseif hasSpellTarget and timers.isPrevLunarFireFallback and timers.lunarFireInStage <= 2 and castTime - timers.prevLunarFire < 4.0 then
			timers.prevLunarFire = castTime
			timers.isPrevLunarFireFallback = false
			mod:SecretTargetMessage(1270650, "purple", unit, CL.count:format(mod:GetRename(1270650), timers.lunarFireCount - 1))
			if offset < 1.2 then
				mod:CastBar(1270650, 1.5 - offset, 2)
				activeCastBarSpellID = 1270650
			end
			if timers.lunarFireInStage < 2 then
				mod:Bar(1270650, {31.6 - offset, 31.6}, CL.count:format(mod:GetRename(1270650), timers.lunarFireCount))
				mod:ScheduleCallback(1270650, 35.0 - offset, function() mod:LunarFire(3.4, true) end)
			end
			return 1270650
		elseif not hasSpellTarget and timers.isPrevLunarMarkFallback and timers.lunarMarkInStage <= 3 and castTime - timers.prevLunarMark < 4.0 then
			timers.prevLunarMark = castTime
			timers.isPrevLunarMarkFallback = false
			if offset < 1.2 then
				mod:CastBar(1271351, 1.5 - offset, 2)
				activeCastBarSpellID = 1271351
			end
			if timers.lunarMarkInStage < 3 then
				local cooldownSeconds = timers.lunarMarkInStage == 1 and 21.9 or 24.3
				local fallbackSeconds = timers.lunarMarkInStage == 1 and 27.0 or 26.5
				mod:Bar(1271351, {cooldownSeconds - offset, cooldownSeconds}, CL.count:format(mod:GetRename(1271351), timers.lunarMarkCount))
				mod:ScheduleCallback(1271351, fallbackSeconds - offset, function() mod:LunarMark(fallbackSeconds - cooldownSeconds, true) end)
			end
			return 1271351
		elseif not hasSpellTarget and timers.isPrevStarfallFallback and timers.starfallInStage <= 3 and castTime - timers.prevStarfall < 4.0 then
			timers.prevStarfall = castTime
			timers.isPrevStarfallFallback = false
			if offset < 2 then
				mod:CastBar(1286114, 2.5 - offset, 2)
				activeCastBarSpellID = 1286114
			end
			if timers.starfallInStage < 3 then
				mod:Bar(1286114, {18.2 - offset, 18.2}, CL.count:format(mod:GetRename(1286114), timers.starfallCount))
				mod:ScheduleCallback(1286114, 20.5 - offset, function() mod:Starfall(2.3, true) end)
			end
			return 1286114
		end
	else
		local elapsed = castTime - timers.stage2StartTime
		if hasSpellTarget and timers.umbralFireInStage < 2 and (timers.prevUmbralFire == 0 or castTime - timers.prevUmbralFire > 20) then
			mod:UmbralFire(offset, false, unit)
			return 1270651
		elseif not hasSpellTarget and elapsed >= 56.0 then
			mod:Singularity(offset)
			return 1293989
		elseif not hasSpellTarget and ((timers.umbralMarkInStage == 0 and elapsed < 12.0) or (timers.umbralMarkInStage == 1 and castTime - timers.prevUmbralMark >= 28.0)) then
			mod:UmbralMark(offset)
			return 1271352
		elseif not hasSpellTarget and timers.isPrevUmbralMarkFallback and timers.umbralMarkInStage <= 2 and castTime - timers.prevUmbralMark < 4.0 then
			timers.prevUmbralMark = castTime
			timers.isPrevUmbralMarkFallback = false
			if offset < 1.2 then
				mod:CastBar(1271352, 1.5 - offset, 2)
				activeCastBarSpellID = 1271352
			end
			if timers.umbralMarkInStage < 2 then
				mod:Bar(1271352, {31.6 - offset, 31.6}, CL.count:format(mod:GetRename(1271352), timers.umbralMarkCount))
				mod:ScheduleCallback(1271352, 33.5 - offset, function() mod:UmbralMark(1.9, true) end)
			end
			return 1271352
		elseif hasSpellTarget and timers.isPrevUmbralFireFallback and timers.umbralFireInStage <= 2 and castTime - timers.prevUmbralFire < 4.0 then
			timers.prevUmbralFire = castTime
			timers.isPrevUmbralFireFallback = false
			mod:SecretTargetMessage(1270651, "purple", unit, CL.count:format(mod:GetRename(1270651), timers.umbralFireCount - 1))
			if offset < 1.2 then
				mod:CastBar(1270651, 1.5 - offset, 2)
				activeCastBarSpellID = 1270651
			end
			if timers.umbralFireInStage < 2 then
				mod:Bar(1270651, {31.6 - offset, 31.6}, CL.count:format(mod:GetRename(1270651), timers.umbralFireCount))
				mod:ScheduleCallback(1270651, 33.5 - offset, function() mod:UmbralFire(1.9, true) end)
			end
			return 1270651
		end
	end
	return nil
end

local function onBossCastEnd(now, castStart, castDuration, elapsedOffset, unit)
	local castElapsed = castStart - timers.stage1StartTime
	if castDuration >= 2.3 and castDuration < 2.9 then -- Starfall (2.5s)
		if now - timers.prevStarfall > 14 then
			mod:Starfall(elapsedOffset)
		end
	elseif castDuration >= 1.8 and castDuration < 2.3 then -- Astral Bulwark or Singularity (2.0s)
		if mod:GetStage() == 1 then
			if now - timers.prevAstralBulwark > 30 then
				mod:AstralBulwark(elapsedOffset)
			end
		elseif now - timers.prevSingularity > 30 then
			mod:Singularity(elapsedOffset)
		end
	elseif castDuration >= 1.2 and castDuration < 1.8 then -- Lunar/Umbral Mark or Fire (1.5s)
		if mod:GetStage() == 1 then
			if timers.lunarFireInStage < 2 and (timers.prevLunarFire == 0 or castStart - timers.prevLunarFire > 25) and ((timers.lunarFireInStage == 0 and castElapsed >= 6.0 and castElapsed < 10.5) or (timers.lunarFireInStage == 1 and timers.starfallInStage >= 2 and castStart - timers.prevLunarFire >= 29.0 and castStart - timers.prevLunarFire < 36.0 and castStart - timers.prevStarfall < 15.0 and castStart - timers.prevLunarMark < 20.0)) then
				mod:LunarFire(elapsedOffset, false, unit)
			elseif timers.lunarMarkInStage < 3 and (timers.prevLunarMark == 0 or castStart - timers.prevLunarMark > 15) and ((timers.lunarMarkInStage == 0 and castElapsed >= 10.0 and castElapsed < 16.5) or (timers.lunarMarkInStage >= 1 and castStart - timers.prevLunarMark >= 20.5)) then
				mod:LunarMark(elapsedOffset)
			end
		else
			if (timers.umbralMarkInStage == 0 and castStart - timers.stage2StartTime < 12.0) or (timers.umbralMarkInStage == 1 and castStart - timers.prevUmbralMark >= 28.0) then
				mod:UmbralMark(elapsedOffset)
			elseif timers.umbralFireInStage < 2 and castStart - timers.prevUmbralMark >= 7.0 and castStart - timers.prevUmbralMark < 14.0 and (timers.prevUmbralFire == 0 or castStart - timers.prevUmbralFire > 25.0) then
				mod:UmbralFire(elapsedOffset, false, unit)
			end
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
		if activeCast.start and now - activeCast.start < 3.0 then
			castCollector[castBarID] = activeCast.start
			castSpellIDs[castBarID] = activeCast.spellID
			activeCast.units[castBarID] = unit
		elseif polledBoss.castStart and now - polledBoss.castStart < 3.0 then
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

	if polledBoss.castStart and now - polledBoss.castStart < 0.8 then
		resumePolledCast(castBarID, unit)
		return
	end

	activeCast = {
		start = now,
		units = { [castBarID] = unit },
	}
	activeCastBarSpellID = nil
	castCollector = { [castBarID] = now }
	castSpellIDs = {}
	polledBoss.castStart = nil
	polledBoss.castSpellID = nil
	polledBoss.swapStart = nil

	local castSpellID = onBossCastStart(now, 0, unit)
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
	onBossCastEnd(now, castStart, castDuration, castDuration, unit)
end

function mod:UNIT_SPELLCAST_STOP(_, _, _, _, castBarID)
	clearCastEntry(castBarID)
end

function mod:UNIT_SPELLCAST_INTERRUPTED(_, _, _, _, _, castBarID)
	clearCastEntry(castBarID)
end

function mod:UNIT_SPELLCAST_CHANNEL_START(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

	local now = GetTime()
	polledBoss.channelStart = nil

	if self:GetStage() == 1 and timers.lunarCascadeInStage == 0 and now - timers.stage1StartTime >= 60 and now - timers.prevLunarCascade > 15 then
		self:LunarCascade(1)
	end
end

function mod:UNIT_SPELLCAST_CHANNEL_STOP(_, unit, _, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	polledBoss.channelStart = nil

	local now = GetTime()
	if self:GetStage() == 1 and not isStage2ChannelStopScheduled and timers.lunarCascadeInStage == 1 and now - timers.prevLunarCascade >= 8 and now - timers.prevLunarCascade < 14 then
		isStage2ChannelStopScheduled = true
		self:ScheduleCallback(STAGE2_CALLBACK_ID, 1.0, function() self:StartStage2() end)
	end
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
						polledBoss.castSpellID = onBossCastStart(now, 0.1, polledBoss.unit)
					elseif currentCastBarID ~= polledBoss.castBarID then
						local minSwapElapsed = nil
						if polledBoss.castSpellID == 1270650 or polledBoss.castSpellID == 1271351 or polledBoss.castSpellID == 1271352 or polledBoss.castSpellID == 1270651 or not polledBoss.castSpellID then
							minSwapElapsed = 1.2
						elseif polledBoss.castSpellID == 1271632 or polledBoss.castSpellID == 1293989 then
							minSwapElapsed = 1.7
						elseif polledBoss.castSpellID == 1286114 then
							minSwapElapsed = 2.2
						end
						if minSwapElapsed and now - polledBoss.castStart >= minSwapElapsed and not polledBoss.swapStart then
							polledBoss.swapStart = now - 0.1
						end
						polledBoss.castBarID = currentCastBarID
					end
					if polledBoss.swapStart then
						local confirmElapsed = 2.75
						if polledBoss.castSpellID == 1270650 or polledBoss.castSpellID == 1271351 or polledBoss.castSpellID == 1271352 or polledBoss.castSpellID == 1270651 then
							confirmElapsed = 1.75
						elseif polledBoss.castSpellID == 1271632 or polledBoss.castSpellID == 1293989 then
							confirmElapsed = 2.25
						end
						if now - polledBoss.castStart >= confirmElapsed then
							activeCastBarSpellID = nil
							if not polledBoss.castSpellID then
								onBossCastEnd(now, polledBoss.castStart, polledBoss.swapStart - polledBoss.castStart, now - polledBoss.castStart, polledBoss.unit)
							end
							local newStart = polledBoss.swapStart
							local newOffset = now - newStart
							polledBoss.castStart = newStart
							polledBoss.swapStart = nil
							polledBoss.castSpellID = onBossCastStart(now, newOffset, polledBoss.unit)
						end
					end
				end
			else
				polledBoss.ignoredCastBarID = nil
				if polledBoss.castStart then
					local castDuration = (now - 0.1) - polledBoss.castStart
					local elapsedFromStart = now - polledBoss.castStart
					local castSpellID = polledBoss.castSpellID
					local castStart = polledBoss.castStart
					polledBoss.castStart = nil
					polledBoss.castBarID = nil
					polledBoss.castSpellID = nil
					polledBoss.swapStart = nil
					activeCastBarSpellID = nil
					if not castSpellID then
						onBossCastEnd(now, castStart, castDuration, elapsedFromStart, polledBoss.unit)
					end
				end
			end

			if self:GetStage() == 1 then
				local currentChannelBarID = self:UnitChannelBarID(polledBoss.unit)
				if currentChannelBarID then
					if not polledBoss.channelStart then
						polledBoss.channelStart = now - 0.1
						if timers.lunarCascadeInStage == 0 and now - timers.stage1StartTime >= 60 and now - timers.prevLunarCascade > 15 then
							self:LunarCascade(1)
						end
					end
				elseif polledBoss.channelStart then
					polledBoss.channelStart = nil
					if not isStage2ChannelStopScheduled and timers.lunarCascadeInStage == 1 and now - timers.prevLunarCascade >= 8 and now - timers.prevLunarCascade < 14 then
						isStage2ChannelStopScheduled = true
						self:ScheduleCallback(STAGE2_CALLBACK_ID, 0.9, function() self:StartStage2() end)
					end
				end
			else
				polledBoss.channelStart = nil
			end
		end
	end

	if next(availableBossUnits) then
		self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
	end
end

function mod:LunarMark(offset, isFallback) -- Marks
	offset = offset or 0
	timers.prevLunarMark = GetTime() - offset
	timers.isPrevLunarMarkFallback = isFallback and true or false
	self:CancelCallback(1271351)

	local text = CL.count:format(self:GetRename(1271351), timers.lunarMarkCount)
	self:StopBar(text)
	self:Message(1271351, "yellow", text)
	if not isFallback and offset < 1.2 then
		self:CastBar(1271351, 1.5 - offset, 2)
		activeCastBarSpellID = 1271351
	end
	timers.lunarMarkCount = timers.lunarMarkCount + 1
	timers.lunarMarkInStage = timers.lunarMarkInStage + 1
	if timers.lunarMarkInStage == 1 then
		self:Bar(1271351, 21.9 - offset, CL.count:format(self:GetRename(1271351), timers.lunarMarkCount))
		self:ScheduleCallback(1271351, 27.0 - offset, function() self:LunarMark(5.1, true) end)
		if not isFallback then
			if timers.starfallInStage == 0 then
				self:Bar(1286114, {6.1 - offset, 18.2}, CL.count:format(self:GetRename(1286114), timers.starfallCount))
				self:ScheduleCallback(1286114, 8.0 - offset, function() self:Starfall(1.9, true) end)
			end
			if timers.astralBulwarkInStage == 0 then
				self:Bar(1271632, {48.5 - offset, 60.7}, CL.count:format(self:GetRename(1271632), timers.astralBulwarkCount))
				self:ScheduleCallback(1271632, 51.0 - offset, function() self:AstralBulwark(2.5) end)
			end
		end
	elseif timers.lunarMarkInStage == 2 then
		self:Bar(1271351, 24.3 - offset, CL.count:format(self:GetRename(1271351), timers.lunarMarkCount))
		self:ScheduleCallback(1271351, 26.5 - offset, function() self:LunarMark(2.2, true) end)
		if not isFallback and timers.starfallInStage == 1 then
			self:Bar(1286114, {2.4 - offset, 18.2}, CL.count:format(self:GetRename(1286114), timers.starfallCount))
			self:ScheduleCallback(1286114, 4.5 - offset, function() self:Starfall(2.1, true) end)
		end
	elseif timers.lunarMarkInStage == 3 and not isFallback and timers.astralBulwarkInStage == 0 then
		self:Bar(1271632, {2.4 - offset, 60.7}, CL.count:format(self:GetRename(1271632), timers.astralBulwarkCount))
		self:ScheduleCallback(1271632, 5.5 - offset, function() self:AstralBulwark(3.1) end)
	end
	self:PlaySound(1271351, "alert")
end

function mod:LunarFire(offset, isFallback, unit) -- Tank Bomb
	offset = offset or 0
	timers.prevLunarFireBeforeCast = timers.prevLunarFire
	timers.prevLunarFire = GetTime() - offset
	timers.isPrevLunarFireFallback = isFallback and true or false
	self:CancelCallback(1270650)

	local text = CL.count:format(self:GetRename(1270650), timers.lunarFireCount)
	self:StopBar(text)
	self:SecretTargetMessage(1270650, "purple", unit, text)
	if not isFallback and offset < 1.2 then
		self:CastBar(1270650, 1.5 - offset, 2)
		activeCastBarSpellID = 1270650
	end
	timers.lunarFireCount = timers.lunarFireCount + 1
	timers.lunarFireInStage = timers.lunarFireInStage + 1
	if timers.lunarFireInStage < 2 then
		self:Bar(1270650, 31.6 - offset, CL.count:format(self:GetRename(1270650), timers.lunarFireCount))
		self:ScheduleCallback(1270650, 35.0 - offset, function() self:LunarFire(3.4, true) end)
	end
	self:PlaySound(1270650, "info")
end

function mod:Starfall(offset, isFallback)
	offset = offset or 0
	timers.prevStarfall = GetTime() - offset
	timers.isPrevStarfallFallback = isFallback and true or false
	self:CancelCallback(1286114)

	local text = CL.count:format(self:GetRename(1286114), timers.starfallCount)
	self:StopBar(text)
	self:Message(1286114, "red", text)
	if not isFallback and offset < 2 then
		self:CastBar(1286114, 2.5 - offset, 2)
		activeCastBarSpellID = 1286114
	end
	timers.starfallCount = timers.starfallCount + 1
	timers.starfallInStage = timers.starfallInStage + 1
	if timers.starfallInStage < 3 then
		self:Bar(1286114, 18.2 - offset, CL.count:format(self:GetRename(1286114), timers.starfallCount))
		self:ScheduleCallback(1286114, 20.5 - offset, function() self:Starfall(2.3, true) end)
	end
	if not isFallback then
		if timers.starfallInStage == 2 then
			if timers.lunarMarkInStage == 1 then
				self:Bar(1271351, {3.6 - offset, 21.9}, CL.count:format(self:GetRename(1271351), timers.lunarMarkCount))
				self:ScheduleCallback(1271351, 5.5 - offset, function() self:LunarMark(1.9, true) end)
			end
			if timers.lunarFireInStage == 1 and timers.lunarMarkInStage >= 2 then
				self:Bar(1270650, {3.6 - offset, 31.6}, CL.count:format(self:GetRename(1270650), timers.lunarFireCount))
				self:ScheduleCallback(1270650, 6.5 - offset, function() self:LunarFire(2.9, true) end)
			end
		elseif timers.starfallInStage == 3 and timers.lunarMarkInStage == 2 and timers.prevStarfall - timers.prevLunarMark >= 18.0 and timers.prevStarfall - timers.stage1StartTime < 56.3 then
			self:Bar(1271351, {3.6 - offset, 24.3}, CL.count:format(self:GetRename(1271351), timers.lunarMarkCount))
		end
	end
	self:PlaySound(1286114, "alarm")
end

function mod:AstralBulwark(offset)
	offset = offset or 0
	timers.prevAstralBulwark = GetTime() - offset
	self:CancelCallback(1271351)
	self:CancelCallback(1270650)
	self:CancelCallback(1286114)
	self:CancelCallback(1271632)
	self:StopBar(CL.count:format(self:GetRename(1271351), timers.lunarMarkCount))
	self:StopBar(CL.count:format(self:GetRename(1270650), timers.lunarFireCount))
	self:StopBar(CL.count:format(self:GetRename(1286114), timers.starfallCount))

	local text = CL.count:format(self:GetRename(1271632), timers.astralBulwarkCount)
	self:StopBar(text)
	self:Message(1271632, "cyan", text)
	if offset < 1.5 then
		self:CastBar(1271632, 2 - offset, 2)
		activeCastBarSpellID = 1271632
	end
	timers.astralBulwarkCount = timers.astralBulwarkCount + 1
	timers.astralBulwarkInStage = timers.astralBulwarkInStage + 1

	self:Bar(1288388, 3.6 - offset, CL.count:format(self:GetRename(1288388), timers.lunarCascadeCount))
	self:ScheduleCallback(1288388, 5.1 - offset, function() self:LunarCascade(1.5) end)
	self:ScheduleCallback(STAGE2_CALLBACK_ID, 14.6 - offset, function() self:StartStage2() end)
	self:PlaySound(1271632, "long")
end

function mod:LunarCascade(offset) -- Knockbacks
	offset = offset or 0
	timers.prevLunarCascade = GetTime() - offset
	self:CancelCallback(1288388)

	local text = CL.count:format(self:GetRename(1288388), timers.lunarCascadeCount)
	self:StopBar(text)
	self:Message(1288388, "orange", text)
	if offset < 9 then
		self:CastBar(1288388, 10 - offset, 2)
	end
	timers.lunarCascadeCount = timers.lunarCascadeCount + 1
	timers.lunarCascadeInStage = timers.lunarCascadeInStage + 1
	self:PlaySound(1288388, "warning")
end

function mod:StartStage2()
	if self:GetStage() == 2 then return end
	self:CancelCallback(1271632)
	self:CancelCallback(1288388)
	self:CancelCallback(STAGE2_CALLBACK_ID)
	activeCast = { units = {} }
	castCollector = {}
	castSpellIDs = {}
	activeCastBarSpellID = nil
	polledBoss.castStart = nil
	polledBoss.castSpellID = nil
	polledBoss.swapStart = nil
	polledBoss.channelStart = nil
	isStage2ChannelStopScheduled = false
	timers.umbralMarkInStage = 0
	timers.umbralFireInStage = 0
	timers.isPrevUmbralMarkFallback = false
	timers.isPrevUmbralFireFallback = false
	timers.stage2StartTime = GetTime()

	self:SetStage(2)
	self:Message("stages", "cyan", self:GetRename("stages", 2), false)
	self:PlaySound("stages", "long")

	self:Bar(1271352, 6.0, CL.count:format(self:GetRename(1271352), timers.umbralMarkCount)) -- Umbral Mark
	self:Bar(1270651, 15.7, CL.count:format(self:GetRename(1270651), timers.umbralFireCount)) -- Umbral Fire
	self:Bar(1293989, 64.3, CL.count:format(self:GetRename(1293989), timers.singularityCount)) -- Singularity
	self:ScheduleCallback(1271352, 7.5, function() self:UmbralMark(1.5, true) end)
	self:ScheduleCallback(1270651, 17.2, function() self:UmbralFire(1.5, true) end)
	self:ScheduleCallback(1293989, 65.8, function() self:Singularity(1.5) end)
end

function mod:UmbralMark(offset, isFallback) -- Marks
	offset = offset or 0
	timers.prevUmbralMark = GetTime() - offset
	timers.isPrevUmbralMarkFallback = isFallback and true or false
	self:CancelCallback(1271352)

	local text = CL.count:format(self:GetRename(1271352), timers.umbralMarkCount)
	self:StopBar(text)
	self:Message(1271352, "yellow", text)
	if not isFallback and offset < 1.2 then
		self:CastBar(1271352, 1.5 - offset, 2)
		activeCastBarSpellID = 1271352
	end
	timers.umbralMarkCount = timers.umbralMarkCount + 1
	timers.umbralMarkInStage = timers.umbralMarkInStage + 1
	if timers.umbralMarkInStage < 2 then
		self:Bar(1271352, 31.6 - offset, CL.count:format(self:GetRename(1271352), timers.umbralMarkCount))
		self:ScheduleCallback(1271352, 33.5 - offset, function() self:UmbralMark(1.9, true) end)
	elseif not isFallback and timers.umbralFireInStage == 1 and timers.isPrevUmbralFireFallback then
		self:Bar(1270651, {9.7 - offset, 31.6}, CL.count:format(self:GetRename(1270651), timers.umbralFireCount))
		self:ScheduleCallback(1270651, 11.8 - offset, function() self:UmbralFire(2.1, true) end)
	end
	self:PlaySound(1271352, "alert")
end

function mod:UmbralFire(offset, isFallback, unit) -- Tank Bomb
	offset = offset or 0
	timers.prevUmbralFireBeforeCast = timers.prevUmbralFire
	timers.prevUmbralFire = GetTime() - offset
	timers.isPrevUmbralFireFallback = isFallback and true or false
	self:CancelCallback(1270651)

	local text = CL.count:format(self:GetRename(1270651), timers.umbralFireCount)
	self:StopBar(text)
	self:SecretTargetMessage(1270651, "purple", unit, text)
	if not isFallback and offset < 1.2 then
		self:CastBar(1270651, 1.5 - offset, 2)
		activeCastBarSpellID = 1270651
	end
	timers.umbralFireCount = timers.umbralFireCount + 1
	timers.umbralFireInStage = timers.umbralFireInStage + 1
	if timers.umbralFireInStage < 2 then
		self:Bar(1270651, 31.6 - offset, CL.count:format(self:GetRename(1270651), timers.umbralFireCount))
		self:ScheduleCallback(1270651, 33.5 - offset, function() self:UmbralFire(1.9, true) end)
	end
	self:PlaySound(1270651, "info")
end

function mod:Singularity(offset) -- Pull In
	offset = offset or 0
	local now = GetTime()
	if timers.prevSingularity > 0 and now - timers.prevSingularity < 30 then return end
	timers.prevSingularity = now - offset
	self:CancelCallback(1271352)
	self:CancelCallback(1270651)
	self:CancelCallback(1293989)
	self:CancelCallback(STAGE1_CALLBACK_ID)
	self:StopBar(CL.count:format(self:GetRename(1271352), timers.umbralMarkCount))
	self:StopBar(CL.count:format(self:GetRename(1270651), timers.umbralFireCount))

	local text = CL.count:format(self:GetRename(1293989), timers.singularityCount)
	self:StopBar(text)
	self:Message(1293989, "red", text)
	if offset < 1.5 then
		self:CastBar(1293989, 2 - offset, 2)
		activeCastBarSpellID = 1293989
	end
	timers.singularityCount = timers.singularityCount + 1
	self:PlaySound(1293989, "warning")

	local stage1Delay = 2.4 - offset
	if stage1Delay > 0.05 then
		self:ScheduleCallback(STAGE1_CALLBACK_ID, stage1Delay, function() self:StartStage1(0) end)
	else
		self:StartStage1(-stage1Delay)
	end
end

function mod:StartStage1(offset)
	if self:GetStage() == 1 then return end
	offset = offset or 0
	self:CancelCallback(STAGE1_CALLBACK_ID)
	activeCast = { units = {} }
	castCollector = {}
	castSpellIDs = {}
	activeCastBarSpellID = nil
	polledBoss.castStart = nil
	polledBoss.castSpellID = nil
	polledBoss.swapStart = nil
	polledBoss.channelStart = nil
	isStage2ChannelStopScheduled = false
	timers.stage1StartTime = GetTime() - offset
	timers.lunarMarkInStage = 0
	timers.lunarFireInStage = 0
	timers.starfallInStage = 0
	timers.astralBulwarkInStage = 0
	timers.lunarCascadeInStage = 0
	timers.isPrevLunarMarkFallback = false
	timers.isPrevLunarFireFallback = false
	timers.isPrevStarfallFallback = false

	self:SetStage(1)
	self:Message("stages", "cyan", self:GetRename("stages", 1), false)
	self:PlaySound("stages", "long")

	startStage1Timers(offset)
end
