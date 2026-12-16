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
local BOSS_CAST_CHECK_CALLBACK_ID = 4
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
local stage2ChannelStopScheduled = false
local polledBossUnits = {}
local polledBossUnit = nil
local polledBossCastBarID = nil
local polledBossCastStart = nil
local polledBossCastHandled = nil
local polledBossIgnoredCastBarID = nil
local polledBossChannelStart = nil
local prevLunarMarkWasFallback = false
local prevLunarFireWasFallback = false
local prevStarfallWasFallback = false
local prevUmbralMarkWasFallback = false
local prevUmbralFireWasFallback = false
local stage1StartTime = 0
local stage2StartTime = 0
local lunarMarkCount = 1
local lunarFireCount = 1
local starfallCount = 1
local astralBulwarkCount = 1
local lunarCascadeCount = 1
local umbralMarkCount = 1
local umbralFireCount = 1
local singularityCount = 1
local lunarMarkInStage = 0
local lunarFireInStage = 0
local starfallInStage = 0
local astralBulwarkInStage = 0
local lunarCascadeInStage = 0
local umbralMarkInStage = 0
local umbralFireInStage = 0
local prevLunarMark = 0
local prevLunarFire = 0
local prevLunarFireBeforeCast = 0
local prevStarfall = 0
local prevAstralBulwark = 0
local prevLunarCascade = 0
local prevUmbralMark = 0
local prevUmbralFire = 0
local prevUmbralFireBeforeCast = 0
local prevSingularity = 0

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
	[1271351] = {CL.marks}, -- Lunar Mark (Marks)
	[1270650] = {CL.tank_bomb}, -- Lunar Fire (Tank Bomb)
	[1286114] = {1286114}, -- Starfall
	[1271632] = {1271632}, -- Astral Bulwark
	[1288388] = {CL.knockbacks}, -- Lunar Cascade (Knockbacks)
	[1271352] = {CL.marks}, -- Umbral Mark (Marks)
	[1270651] = {CL.tank_bomb}, -- Umbral Fire (Tank Bomb)
	[1293989] = {CL.pull_in}, -- Singularity (Pull In)
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1271351, soundOnApplied = "warning", dispel = "magic"}, -- Lunar Mark
	{1271352, soundOnApplied = "warning", dispel = "magic"}, -- Umbral Mark
	{1270650, soundOnApplied = "warning", dispel = "magic", note = CL.tank_debuff}, -- Lunar Fire
	{1270651, soundOnApplied = "warning", dispel = "magic", note = CL.tank_debuff}, -- Umbral Fire
	{1271414, soundOnApplied = "underyou", soundOnAppliedDose = "none", mechanic = "snared"}, -- Collapsing Star
	{1294914, soundOnApplied = "underyou", soundOnAppliedDose = "none", mechanic = "snared"}, -- Umbral Collapse
	{1293991, soundOnApplied = "alarm"}, -- Singularity
})

function mod:GetOptions()
	return {
		"stages",
		-- Stage 1
		1271351, -- Lunar Mark
		{1270650, "TANK_HEALER", "ME_ONLY_EMPHASIZE"}, -- Lunar Fire
		{1286114, "CASTBAR"}, -- Starfall
		{1271632, "CASTBAR"}, -- Astral Bulwark
		{1288388, "CASTBAR"}, -- Lunar Cascade
		-- Stage 2
		1271352, -- Umbral Mark
		{1270651, "TANK_HEALER", "ME_ONLY_EMPHASIZE"}, -- Umbral Fire
		{1293989, "CASTBAR"}, -- Singularity
	}, {
		[1271351] = CL.stage:format(1),
		[1271352] = CL.stage:format(2),
	}
end

--------------------------------------------------------------------------------
-- Initialization
--

local function startStage1Timers(offset)
	local lunarFireText = CL.count:format(mod:GetRename(1270650), lunarFireCount)
	local lunarMarkText = CL.count:format(mod:GetRename(1271351), lunarMarkCount)
	local starfallText = CL.count:format(mod:GetRename(1286114), starfallCount)
	local astralBulwarkText = CL.count:format(mod:GetRename(1271632), astralBulwarkCount)

	mod:Bar(1270650, 8.4 - offset, lunarFireText) -- Lunar Fire
	mod:Bar(1271351, 12.1 - offset, lunarMarkText) -- Lunar Mark
	mod:Bar(1286114, 18.2 - offset, starfallText) -- Starfall
	mod:Bar(1271632, 60.7 - offset, astralBulwarkText) -- Astral Bulwark

	mod:ScheduleCallback(1270650, 10.4 - offset, function() mod:LunarFire(2.0, true) end)
	mod:ScheduleCallback(1271351, 14.6 - offset, function() mod:LunarMark(2.5, true) end)
	mod:ScheduleCallback(1286114, 20.7 - offset, function() mod:Starfall(2.5, true) end)
	mod:ScheduleCallback(1271632, 63.2 - offset, function() mod:AstralBulwark(2.5) end)
end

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
	castHandled = {}
	activeCastStart = nil
	activeCastUnits = {}
	activeCastHandled = nil
	activeCastBarMsg = nil
	stage2ChannelStopScheduled = false
	polledBossUnits = {}
	polledBossUnit = nil
	polledBossCastBarID = nil
	polledBossCastStart = nil
	polledBossCastHandled = nil
	polledBossIgnoredCastBarID = nil
	polledBossChannelStart = nil
	stage1StartTime = GetTime()
	stage2StartTime = 0
	lunarMarkCount = 1
	lunarFireCount = 1
	starfallCount = 1
	astralBulwarkCount = 1
	lunarCascadeCount = 1
	umbralMarkCount = 1
	umbralFireCount = 1
	singularityCount = 1
	lunarMarkInStage = 0
	lunarFireInStage = 0
	starfallInStage = 0
	astralBulwarkInStage = 0
	lunarCascadeInStage = 0
	umbralMarkInStage = 0
	umbralFireInStage = 0
	prevLunarMark = 0
	prevLunarFire = 0
	prevLunarFireBeforeCast = 0
	prevStarfall = 0
	prevAstralBulwark = 0
	prevLunarCascade = 0
	prevUmbralMark = 0
	prevUmbralFire = 0
	prevUmbralFireBeforeCast = 0
	prevSingularity = 0
	prevLunarMarkWasFallback = false
	prevLunarFireWasFallback = false
	prevStarfallWasFallback = false
	prevUmbralMarkWasFallback = false
	prevUmbralFireWasFallback = false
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
	local handled = castHandled[castBarID] or activeCastHandled
	castCollector[castBarID] = nil
	castHandled[castBarID] = nil
	activeCastUnits[castBarID] = nil
	if castStart and activeCastStart == castStart then
		if getActiveCastUnit() then
			return
		end
		mod:CancelCallback(BOSS_CAST_CHECK_CALLBACK_ID)
		if activeCastBarMsg then
			mod:StopCastBar(activeCastBarMsg)
			activeCastBarMsg = nil
		end
		if handled == 1270650 and lunarFireInStage > 0 then
			local lunarFireText = CL.count:format(mod:GetRename(1270650), lunarFireCount)
			mod:StopBar(lunarFireText)
			mod:CancelCallback(1270650)
			lunarFireCount = lunarFireCount - 1
			lunarFireInStage = lunarFireInStage - 1
			prevLunarFire = prevLunarFireBeforeCast
		elseif handled == 1270651 and umbralFireInStage > 0 then
			local umbralFireText = CL.count:format(mod:GetRename(1270651), umbralFireCount)
			mod:StopBar(umbralFireText)
			mod:CancelCallback(1270651)
			umbralFireCount = umbralFireCount - 1
			umbralFireInStage = umbralFireInStage - 1
			prevUmbralFire = prevUmbralFireBeforeCast
		end
	end
end

local function checkOverlapStarfall()
	local castUnit = getActiveCastUnit()
	if castUnit and activeCastStart and not activeCastHandled then
		if mod:GetStage() == 1 and starfallInStage == 1 then
			local checkNow = GetTime()
			local elapsedOffset = checkNow - activeCastStart
			activeCastHandled = 1286114
			for trackedCastBarID in next, activeCastUnits do
				castHandled[trackedCastBarID] = 1286114
			end
			mod:Starfall(elapsedOffset)
		end
	elseif polledBossUnit and polledBossCastStart and not polledBossCastHandled then
		local _, _, _, _, _, _, _, _, _, currentCastBarID = UnitCastingInfo(polledBossUnit)
		if currentCastBarID and currentCastBarID == polledBossCastBarID and mod:GetStage() == 1 and starfallInStage == 1 then
			local checkNow = GetTime()
			local elapsedOffset = checkNow - polledBossCastStart
			polledBossCastHandled = 1286114
			mod:Starfall(elapsedOffset)
		end
	end
end

local function onBossCastStart(now, offset, unit)
	local castTime = now - offset
	local hasSpellTarget = unit and UnitSpellTargetName(unit) ~= nil
	if mod:GetStage() == 1 then
		local elapsed = castTime - stage1StartTime
		if hasSpellTarget and lunarFireInStage < 2 and (prevLunarFire == 0 or castTime - prevLunarFire > 20) then
			mod:LunarFire(offset, false, unit)
			return 1270650
		elseif lunarCascadeInStage == 0 and astralBulwarkInStage == 1 and castTime - prevAstralBulwark >= 2.0 and castTime - prevAstralBulwark < 7.0 then
			mod:LunarCascade(offset)
			return 1288388
		elseif astralBulwarkInStage == 0 and (elapsed >= 59.9 or (starfallInStage >= 3 and lunarMarkInStage >= 3)) then
			mod:AstralBulwark(offset)
			return 1271632
		elseif not hasSpellTarget and starfallInStage == 0 and elapsed >= 16.0 and elapsed < 24.0 then
			mod:Starfall(offset)
			return 1286114
		elseif not hasSpellTarget and starfallInStage == 1 and lunarMarkInStage == 1 and castTime - prevStarfall >= 17.2 and castTime - prevLunarMark >= 20.5 then
			mod:ScheduleCallback(BOSS_CAST_CHECK_CALLBACK_ID, 1.75 - offset, checkOverlapStarfall)
			return nil
		elseif not hasSpellTarget and starfallInStage >= 1 and starfallInStage < 3 and castTime - prevStarfall >= 17.3 then
			mod:Starfall(offset)
			return 1286114
		elseif not hasSpellTarget and lunarMarkInStage == 0 and elapsed >= 10.0 and elapsed < 16.5 then
			mod:LunarMark(offset)
			return 1271351
		elseif not hasSpellTarget and lunarMarkInStage >= 1 and lunarMarkInStage < 3 and castTime - prevLunarMark >= 20.5 then
			mod:LunarMark(offset)
			return 1271351
		elseif not unit and lunarFireInStage == 0 and elapsed >= 6.0 and elapsed < 10.5 then
			mod:LunarFire(offset, false, unit)
			return 1270650
		elseif not unit and lunarFireInStage == 1 and starfallInStage >= 2 and castTime - prevLunarFire >= 29.0 and castTime - prevLunarFire < 36.0 and castTime - prevStarfall < 15.0 and castTime - prevLunarMark < 20.0 then
			mod:LunarFire(offset, false, unit)
			return 1270650
		elseif (hasSpellTarget or not unit) and prevLunarFireWasFallback and lunarFireInStage <= 2 and castTime - prevLunarFire < 4.0 then
			prevLunarFire = castTime
			prevLunarFireWasFallback = false
			if unit then
				local msg = CL.count:format(mod:GetRename(1270650), lunarFireCount - 1)
				mod:SecretTargetMessage(1270650, "purple", unit, msg)
			end
			if lunarFireInStage < 2 then
				local nextLunarFireText = CL.count:format(mod:GetRename(1270650), lunarFireCount)
				mod:Bar(1270650, {31.6 - offset, 31.6}, nextLunarFireText)
				mod:ScheduleCallback(1270650, 35.0 - offset, function() mod:LunarFire(3.4, true) end)
			end
			return 1270650
		elseif not hasSpellTarget and prevLunarMarkWasFallback and lunarMarkInStage <= 3 and castTime - prevLunarMark < 4.0 then
			prevLunarMark = castTime
			prevLunarMarkWasFallback = false
			if lunarMarkInStage < 3 then
				local cd = lunarMarkInStage == 1 and 21.9 or 24.3
				local fb = lunarMarkInStage == 1 and 27.0 or 26.5
				local nextLunarMarkText = CL.count:format(mod:GetRename(1271351), lunarMarkCount)
				mod:Bar(1271351, {cd - offset, cd}, nextLunarMarkText)
				mod:ScheduleCallback(1271351, fb - offset, function() mod:LunarMark(fb - cd, true) end)
			end
			return 1271351
		elseif not hasSpellTarget and prevStarfallWasFallback and starfallInStage <= 3 and castTime - prevStarfall < 4.0 then
			prevStarfall = castTime
			prevStarfallWasFallback = false
			if starfallInStage < 3 then
				local nextStarfallText = CL.count:format(mod:GetRename(1286114), starfallCount)
				mod:Bar(1286114, {18.2 - offset, 18.2}, nextStarfallText)
				mod:ScheduleCallback(1286114, 20.5 - offset, function() mod:Starfall(2.3, true) end)
			end
			return 1286114
		end
	else
		local elapsed = castTime - stage2StartTime
		if hasSpellTarget and umbralFireInStage < 2 and (prevUmbralFire == 0 or castTime - prevUmbralFire > 20) then
			mod:UmbralFire(offset, false, unit)
			return 1270651
		elseif not hasSpellTarget and elapsed >= 56.0 then
			mod:Singularity(offset)
			return 1293989
		elseif not hasSpellTarget and ((umbralMarkInStage == 0 and elapsed < 12.0) or (umbralMarkInStage == 1 and castTime - prevUmbralMark >= 28.0)) then
			mod:UmbralMark(offset)
			return 1271352
		elseif not unit and umbralFireInStage < 2 and castTime - prevUmbralMark >= 7.0 and castTime - prevUmbralMark < 14.0 and (prevUmbralFire == 0 or castTime - prevUmbralFire > 25.0) then
			mod:UmbralFire(offset, false, unit)
			return 1270651
		elseif not hasSpellTarget and prevUmbralMarkWasFallback and umbralMarkInStage <= 2 and castTime - prevUmbralMark < 4.0 then
			prevUmbralMark = castTime
			prevUmbralMarkWasFallback = false
			if umbralMarkInStage < 2 then
				local nextUmbralMarkText = CL.count:format(mod:GetRename(1271352), umbralMarkCount)
				mod:Bar(1271352, {31.6 - offset, 31.6}, nextUmbralMarkText)
				mod:ScheduleCallback(1271352, 33.5 - offset, function() mod:UmbralMark(1.9, true) end)
			end
			return 1271352
		elseif (hasSpellTarget or not unit) and prevUmbralFireWasFallback and umbralFireInStage <= 2 and castTime - prevUmbralFire < 4.0 then
			prevUmbralFire = castTime
			prevUmbralFireWasFallback = false
			if unit then
				local msg = CL.count:format(mod:GetRename(1270651), umbralFireCount - 1)
				mod:SecretTargetMessage(1270651, "purple", unit, msg)
			end
			if umbralFireInStage < 2 then
				local nextUmbralFireText = CL.count:format(mod:GetRename(1270651), umbralFireCount)
				mod:Bar(1270651, {31.6 - offset, 31.6}, nextUmbralFireText)
				mod:ScheduleCallback(1270651, 33.5 - offset, function() mod:UmbralFire(1.9, true) end)
			end
			return 1270651
		end
	end
	return nil
end

local function onBossCastEnd(now, castStart, castDuration, elapsedOffset, unit)
	local castElapsed = castStart - stage1StartTime
	if castDuration >= 2.3 and castDuration < 2.9 then -- Starfall (2.5s)
		if now - prevStarfall > 14 then
			mod:Starfall(elapsedOffset)
		end
	elseif castDuration >= 1.8 and castDuration < 2.3 then -- Astral Bulwark or Singularity (2.0s)
		if mod:GetStage() == 1 then
			if now - prevAstralBulwark > 30 then
				mod:AstralBulwark(elapsedOffset)
			end
		elseif now - prevSingularity > 30 then
			mod:Singularity(elapsedOffset)
		end
	elseif castDuration >= 1.2 and castDuration < 1.8 then -- Lunar/Umbral Mark or Fire (1.5s)
		if mod:GetStage() == 1 then
			if lunarFireInStage < 2 and (prevLunarFire == 0 or castStart - prevLunarFire > 25) and ((lunarFireInStage == 0 and castElapsed >= 6.0 and castElapsed < 10.5) or (lunarFireInStage == 1 and starfallInStage >= 2 and castStart - prevLunarFire >= 29.0 and castStart - prevLunarFire < 36.0 and castStart - prevStarfall < 15.0 and castStart - prevLunarMark < 20.0)) then
				mod:LunarFire(elapsedOffset, false, unit)
			elseif lunarMarkInStage < 3 and (prevLunarMark == 0 or castStart - prevLunarMark > 15) and ((lunarMarkInStage == 0 and castElapsed >= 10.0 and castElapsed < 16.5) or (lunarMarkInStage >= 1 and castStart - prevLunarMark >= 20.5)) then
				mod:LunarMark(elapsedOffset)
			end
		else
			if (umbralMarkInStage == 0 and castStart - stage2StartTime < 12.0) or (umbralMarkInStage == 1 and castStart - prevUmbralMark >= 28.0) then
				mod:UmbralMark(elapsedOffset)
			elseif umbralFireInStage < 2 and castStart - prevUmbralMark >= 7.0 and castStart - prevUmbralMark < 14.0 and (prevUmbralFire == 0 or castStart - prevUmbralFire > 25.0) then
				mod:UmbralFire(elapsedOffset, false, unit)
			end
		end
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

function mod:UNIT_SPELLCAST_START(_, unit, castGUID, _, castBarID)
	if not castBarID or castCollector[castBarID] or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

	local now = GetTime()
	if not castGUID then
		if activeCastStart and now - activeCastStart < 3.0 then
			castCollector[castBarID] = activeCastStart
			castHandled[castBarID] = activeCastHandled
			activeCastUnits[castBarID] = unit
		elseif polledBossCastStart and now - polledBossCastStart < 3.0 then
			activeCastStart = polledBossCastStart
			activeCastUnits = { [castBarID] = unit }
			activeCastHandled = polledBossCastHandled
			castCollector = { [castBarID] = polledBossCastStart }
			castHandled = { [castBarID] = polledBossCastHandled }
			polledBossCastStart = nil
			polledBossCastHandled = nil
		end
		return
	end

	if activeCastStart and now - activeCastStart < 0.8 then
		castCollector[castBarID] = activeCastStart
		castHandled[castBarID] = activeCastHandled
		activeCastUnits[castBarID] = unit
		return
	end

	if polledBossCastStart and now - polledBossCastStart < 0.8 then
		activeCastStart = polledBossCastStart
		activeCastUnits = { [castBarID] = unit }
		activeCastHandled = polledBossCastHandled
		castCollector = { [castBarID] = polledBossCastStart }
		castHandled = { [castBarID] = polledBossCastHandled }
		polledBossCastStart = nil
		polledBossCastHandled = nil
		return
	end

	self:CancelCallback(BOSS_CAST_CHECK_CALLBACK_ID)
	activeCastStart = now
	activeCastUnits = { [castBarID] = unit }
	activeCastHandled = nil
	activeCastBarMsg = nil
	castCollector = { [castBarID] = now }
	castHandled = {}
	polledBossCastStart = nil
	polledBossCastHandled = nil

	local handled = onBossCastStart(now, 0, unit)
	activeCastHandled = handled
	castHandled[castBarID] = handled
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local castStart = castCollector[castBarID]
	if not castStart then return end
	local handled = castHandled[castBarID]
	self:CancelCallback(BOSS_CAST_CHECK_CALLBACK_ID)
	activeCastStart = nil
	activeCastUnits = {}
	activeCastHandled = nil
	activeCastBarMsg = nil
	castCollector = {}
	castHandled = {}
	if handled then return end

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
	if not castBarID or castCollector[castBarID] or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

	local now = GetTime()
	castCollector[castBarID] = now
	polledBossChannelStart = nil

	if self:GetStage() == 1 and lunarCascadeInStage == 0 and now - stage1StartTime >= 60 and now - prevLunarCascade > 15 then
		castHandled[castBarID] = 1288388
		self:LunarCascade(1)
	end
end

function mod:UNIT_SPELLCAST_CHANNEL_STOP(_, unit, _, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	castCollector[castBarID] = nil
	castHandled[castBarID] = nil
	polledBossChannelStart = nil

	local now = GetTime()
	if self:GetStage() == 1 and not stage2ChannelStopScheduled and lunarCascadeInStage == 1 and now - prevLunarCascade >= 8 and now - prevLunarCascade < 14 then
		stage2ChannelStopScheduled = true
		self:ScheduleCallback(STAGE2_CALLBACK_ID, 1.0, function() self:StartStage2() end)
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
				if not activeCastStart then
					self:CancelCallback(BOSS_CAST_CHECK_CALLBACK_ID)
				end
				polledBossUnit = nil
				polledBossCastBarID = nil
				polledBossCastStart = nil
				polledBossCastHandled = nil
				polledBossIgnoredCastBarID = nil
				polledBossChannelStart = nil
			end
		end

		if polledBossUnit then
			local _, _, _, _, _, _, _, _, _, currentCastBarID = UnitCastingInfo(polledBossUnit)
			if currentCastBarID then
				if currentCastBarID ~= polledBossIgnoredCastBarID then
					if not polledBossCastStart then
						polledBossCastStart = now - 0.1
						polledBossCastBarID = currentCastBarID
						polledBossCastHandled = onBossCastStart(now, 0.1, polledBossUnit)
					elseif currentCastBarID ~= polledBossCastBarID then
						polledBossCastBarID = currentCastBarID
					end
				end
			else
				polledBossIgnoredCastBarID = nil
				if polledBossCastStart then
					local castDuration = (now - 0.1) - polledBossCastStart
					local elapsedFromStart = now - polledBossCastStart
					local wasHandled = polledBossCastHandled
					local castStart = polledBossCastStart
					self:CancelCallback(BOSS_CAST_CHECK_CALLBACK_ID)
					polledBossCastStart = nil
					polledBossCastBarID = nil
					polledBossCastHandled = nil
					activeCastBarMsg = nil
					if not wasHandled then
						onBossCastEnd(now, castStart, castDuration, elapsedFromStart, polledBossUnit)
					end
				end
			end

			if self:GetStage() == 1 then
				local _, _, _, _, _, _, _, _, _, _, currentChannelBarID = UnitChannelInfo(polledBossUnit)
				if currentChannelBarID then
					if not polledBossChannelStart then
						polledBossChannelStart = now - 0.1
						if lunarCascadeInStage == 0 and now - stage1StartTime >= 60 and now - prevLunarCascade > 15 then
							self:LunarCascade(1)
						end
					end
				elseif polledBossChannelStart then
					polledBossChannelStart = nil
					if not stage2ChannelStopScheduled and lunarCascadeInStage == 1 and now - prevLunarCascade >= 8 and now - prevLunarCascade < 14 then
						stage2ChannelStopScheduled = true
						self:ScheduleCallback(STAGE2_CALLBACK_ID, 0.9, function() self:StartStage2() end)
					end
				end
			else
				polledBossChannelStart = nil
			end
		end
	end

	if next(polledBossUnits) then
		self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
	end
end

function mod:LunarMark(offset, isFallback)
	offset = offset or 0
	prevLunarMark = GetTime() - offset
	prevLunarMarkWasFallback = isFallback and true or false
	self:CancelCallback(1271351)

	local msg = CL.count:format(self:GetRename(1271351), lunarMarkCount)
	self:StopBar(msg)
	self:Message(1271351, "yellow", msg)
	lunarMarkCount = lunarMarkCount + 1
	lunarMarkInStage = lunarMarkInStage + 1
	if lunarMarkInStage == 1 then
		local nextLunarMarkText = CL.count:format(self:GetRename(1271351), lunarMarkCount)
		self:Bar(1271351, 21.9 - offset, nextLunarMarkText)
		self:ScheduleCallback(1271351, 27.0 - offset, function() self:LunarMark(5.1, true) end)
		if not isFallback then
			if starfallInStage == 0 then
				local starfallText = CL.count:format(self:GetRename(1286114), starfallCount)
				self:Bar(1286114, {6.1 - offset, 18.2}, starfallText)
				self:ScheduleCallback(1286114, 8.0 - offset, function() self:Starfall(1.9, true) end)
			end
			if astralBulwarkInStage == 0 then
				local astralBulwarkText = CL.count:format(self:GetRename(1271632), astralBulwarkCount)
				self:Bar(1271632, {48.5 - offset, 60.7}, astralBulwarkText)
				self:ScheduleCallback(1271632, 50.5 - offset, function() self:AstralBulwark(2.0) end)
			end
		end
	elseif lunarMarkInStage == 2 then
		local nextLunarMarkText = CL.count:format(self:GetRename(1271351), lunarMarkCount)
		self:Bar(1271351, 24.3 - offset, nextLunarMarkText)
		self:ScheduleCallback(1271351, 26.5 - offset, function() self:LunarMark(2.2, true) end)
		if not isFallback and starfallInStage == 1 then
			local starfallText = CL.count:format(self:GetRename(1286114), starfallCount)
			self:Bar(1286114, {2.4 - offset, 18.2}, starfallText)
			self:ScheduleCallback(1286114, 4.5 - offset, function() self:Starfall(2.1, true) end)
		end
	elseif lunarMarkInStage == 3 and not isFallback and astralBulwarkInStage == 0 then
		local astralBulwarkText = CL.count:format(self:GetRename(1271632), astralBulwarkCount)
		self:Bar(1271632, {2.4 - offset, 60.7}, astralBulwarkText)
		self:ScheduleCallback(1271632, 4.5 - offset, function() self:AstralBulwark(2.1) end)
	end
	self:PlaySound(1271351, "alert")
end

function mod:LunarFire(offset, isFallback, unit)
	offset = offset or 0
	prevLunarFireBeforeCast = prevLunarFire
	prevLunarFire = GetTime() - offset
	prevLunarFireWasFallback = isFallback and true or false
	self:CancelCallback(1270650)

	local msg = CL.count:format(self:GetRename(1270650), lunarFireCount)
	self:StopBar(msg)
	self:SecretTargetMessage(1270650, "purple", unit, msg)
	lunarFireCount = lunarFireCount + 1
	lunarFireInStage = lunarFireInStage + 1
	if lunarFireInStage < 2 then
		local nextLunarFireText = CL.count:format(self:GetRename(1270650), lunarFireCount)
		self:Bar(1270650, 31.6 - offset, nextLunarFireText)
		self:ScheduleCallback(1270650, 35.0 - offset, function() self:LunarFire(3.4, true) end)
	end
	self:PlaySound(1270650, "info")
end

function mod:Starfall(offset, isFallback)
	offset = offset or 0
	prevStarfall = GetTime() - offset
	prevStarfallWasFallback = isFallback and true or false
	self:CancelCallback(1286114)

	local msg = CL.count:format(self:GetRename(1286114), starfallCount)
	self:StopBar(msg)
	self:Message(1286114, "red", msg)
	if offset < 2 then
		self:CastBar(1286114, 2.5 - offset, msg)
		activeCastBarMsg = msg
	end
	starfallCount = starfallCount + 1
	starfallInStage = starfallInStage + 1
	if starfallInStage < 3 then
		local nextStarfallText = CL.count:format(self:GetRename(1286114), starfallCount)
		self:Bar(1286114, 18.2 - offset, nextStarfallText)
		self:ScheduleCallback(1286114, 20.5 - offset, function() self:Starfall(2.3, true) end)
	end
	if not isFallback then
		if starfallInStage == 2 then
			if lunarMarkInStage == 1 then
				local lunarMarkText = CL.count:format(self:GetRename(1271351), lunarMarkCount)
				self:Bar(1271351, {3.6 - offset, 21.9}, lunarMarkText)
				self:ScheduleCallback(1271351, 5.5 - offset, function() self:LunarMark(1.9, true) end)
			end
			if lunarFireInStage == 1 and lunarMarkInStage >= 2 then
				local lunarFireText = CL.count:format(self:GetRename(1270650), lunarFireCount)
				self:Bar(1270650, {3.6 - offset, 31.6}, lunarFireText)
				self:ScheduleCallback(1270650, 6.5 - offset, function() self:LunarFire(2.9, true) end)
			end
		elseif starfallInStage == 3 and lunarMarkInStage == 2 and prevStarfall - prevLunarMark >= 18.0 and prevStarfall - stage1StartTime < 56.3 then
			local lunarMarkText = CL.count:format(self:GetRename(1271351), lunarMarkCount)
			self:Bar(1271351, {3.6 - offset, 24.3}, lunarMarkText)
		end
	end
	self:PlaySound(1286114, "alarm")
end

function mod:AstralBulwark(offset)
	offset = offset or 0
	prevAstralBulwark = GetTime() - offset
	self:CancelCallback(1271351)
	self:CancelCallback(1270650)
	self:CancelCallback(1286114)
	self:CancelCallback(1271632)
	local lunarMarkText = CL.count:format(self:GetRename(1271351), lunarMarkCount)
	local lunarFireText = CL.count:format(self:GetRename(1270650), lunarFireCount)
	local starfallText = CL.count:format(self:GetRename(1286114), starfallCount)
	self:StopBar(lunarMarkText)
	self:StopBar(lunarFireText)
	self:StopBar(starfallText)

	local msg = CL.count:format(self:GetRename(1271632), astralBulwarkCount)
	self:StopBar(msg)
	self:Message(1271632, "cyan", msg)
	if offset < 1.5 then
		self:CastBar(1271632, 2 - offset, msg)
		activeCastBarMsg = msg
	end
	astralBulwarkCount = astralBulwarkCount + 1
	astralBulwarkInStage = astralBulwarkInStage + 1

	local lunarCascadeText = CL.count:format(self:GetRename(1288388), lunarCascadeCount)
	self:Bar(1288388, 3.6 - offset, lunarCascadeText)
	self:ScheduleCallback(1288388, 5.1 - offset, function() self:LunarCascade(1.5) end)
	self:ScheduleCallback(STAGE2_CALLBACK_ID, 14.6 - offset, function() self:StartStage2() end)
	self:PlaySound(1271632, "long")
end

function mod:LunarCascade(offset)
	offset = offset or 0
	prevLunarCascade = GetTime() - offset
	self:CancelCallback(1288388)

	local msg = CL.count:format(self:GetRename(1288388), lunarCascadeCount)
	self:StopBar(msg)
	self:Message(1288388, "orange", msg)
	if offset < 9 then
		self:CastBar(1288388, 10 - offset, msg)
	end
	lunarCascadeCount = lunarCascadeCount + 1
	lunarCascadeInStage = lunarCascadeInStage + 1
	self:PlaySound(1288388, "warning")
end

function mod:StartStage2()
	if self:GetStage() == 2 then return end
	self:CancelCallback(1271632)
	self:CancelCallback(1288388)
	self:CancelCallback(STAGE2_CALLBACK_ID)
	self:CancelCallback(BOSS_CAST_CHECK_CALLBACK_ID)
	activeCastStart = nil
	activeCastUnits = {}
	activeCastHandled = nil
	activeCastBarMsg = nil
	polledBossCastStart = nil
	polledBossCastHandled = nil
	polledBossChannelStart = nil
	stage2ChannelStopScheduled = false
	umbralMarkInStage = 0
	umbralFireInStage = 0
	prevUmbralMarkWasFallback = false
	prevUmbralFireWasFallback = false
	stage2StartTime = GetTime()

	self:SetStage(2)
	local stageText = self:GetRename("stages", 2)
	self:Message("stages", "cyan", stageText, false)
	self:PlaySound("stages", "long")

	local umbralMarkText = CL.count:format(self:GetRename(1271352), umbralMarkCount)
	local umbralFireText = CL.count:format(self:GetRename(1270651), umbralFireCount)
	local singularityText = CL.count:format(self:GetRename(1293989), singularityCount)
	self:Bar(1271352, 6.0, umbralMarkText) -- Umbral Mark
	self:Bar(1270651, 15.7, umbralFireText) -- Umbral Fire
	self:Bar(1293989, 64.3, singularityText) -- Singularity
	self:ScheduleCallback(1271352, 7.5, function() self:UmbralMark(1.5, true) end)
	self:ScheduleCallback(1270651, 17.2, function() self:UmbralFire(1.5, true) end)
	self:ScheduleCallback(1293989, 65.8, function() self:Singularity(1.5) end)
end

function mod:UmbralMark(offset, isFallback)
	offset = offset or 0
	prevUmbralMark = GetTime() - offset
	prevUmbralMarkWasFallback = isFallback and true or false
	self:CancelCallback(1271352)

	local msg = CL.count:format(self:GetRename(1271352), umbralMarkCount)
	self:StopBar(msg)
	self:Message(1271352, "yellow", msg)
	umbralMarkCount = umbralMarkCount + 1
	umbralMarkInStage = umbralMarkInStage + 1
	if umbralMarkInStage < 2 then
		local nextUmbralMarkText = CL.count:format(self:GetRename(1271352), umbralMarkCount)
		self:Bar(1271352, 31.6 - offset, nextUmbralMarkText)
		self:ScheduleCallback(1271352, 33.5 - offset, function() self:UmbralMark(1.9, true) end)
	elseif not isFallback and umbralFireInStage == 1 then
		local nextUmbralFireText = CL.count:format(self:GetRename(1270651), umbralFireCount)
		self:Bar(1270651, {9.7 - offset, 31.6}, nextUmbralFireText)
		self:ScheduleCallback(1270651, 11.8 - offset, function() self:UmbralFire(2.1, true) end)
	end
	self:PlaySound(1271352, "alert")
end

function mod:UmbralFire(offset, isFallback, unit)
	offset = offset or 0
	prevUmbralFireBeforeCast = prevUmbralFire
	prevUmbralFire = GetTime() - offset
	prevUmbralFireWasFallback = isFallback and true or false
	self:CancelCallback(1270651)

	local msg = CL.count:format(self:GetRename(1270651), umbralFireCount)
	self:StopBar(msg)
	self:SecretTargetMessage(1270651, "purple", unit, msg)
	umbralFireCount = umbralFireCount + 1
	umbralFireInStage = umbralFireInStage + 1
	if umbralFireInStage < 2 then
		local nextUmbralFireText = CL.count:format(self:GetRename(1270651), umbralFireCount)
		self:Bar(1270651, 31.6 - offset, nextUmbralFireText)
		self:ScheduleCallback(1270651, 33.5 - offset, function() self:UmbralFire(1.9, true) end)
	end
	self:PlaySound(1270651, "info")
end

function mod:Singularity(offset)
	offset = offset or 0
	local now = GetTime()
	if prevSingularity > 0 and now - prevSingularity < 30 then return end
	prevSingularity = now - offset
	self:CancelCallback(1271352)
	self:CancelCallback(1270651)
	self:CancelCallback(1293989)
	self:CancelCallback(STAGE1_CALLBACK_ID)
	local umbralMarkText = CL.count:format(self:GetRename(1271352), umbralMarkCount)
	local umbralFireText = CL.count:format(self:GetRename(1270651), umbralFireCount)
	self:StopBar(umbralMarkText)
	self:StopBar(umbralFireText)

	local msg = CL.count:format(self:GetRename(1293989), singularityCount)
	self:StopBar(msg)
	self:Message(1293989, "red", msg)
	if offset < 1.5 then
		self:CastBar(1293989, 2 - offset, msg)
		activeCastBarMsg = msg
	end
	singularityCount = singularityCount + 1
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
	self:CancelCallback(BOSS_CAST_CHECK_CALLBACK_ID)
	activeCastStart = nil
	activeCastUnits = {}
	activeCastHandled = nil
	activeCastBarMsg = nil
	polledBossCastStart = nil
	polledBossCastHandled = nil
	polledBossChannelStart = nil
	stage2ChannelStopScheduled = false
	stage1StartTime = GetTime() - offset
	lunarMarkInStage = 0
	lunarFireInStage = 0
	starfallInStage = 0
	astralBulwarkInStage = 0
	lunarCascadeInStage = 0
	prevLunarMarkWasFallback = false
	prevLunarFireWasFallback = false
	prevStarfallWasFallback = false

	self:SetStage(1)
	local stageText = self:GetRename("stages", 1)
	self:Message("stages", "cyan", stageText, false)
	self:PlaySound("stages", "long")

	startStage1Timers(offset)
end
