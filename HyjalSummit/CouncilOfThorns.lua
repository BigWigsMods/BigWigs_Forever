--------------------------------------------------------------------------------
-- Module Declaration
--

local mod, CL = BigWigs:NewBoss("Council of Thorns", 2981)
if not mod then return end
mod:RegisterEnableMob(250082, 250083, 250084, 250085) -- Elder Sendariel, Lady Starsong, Baelin Ashleaf, Mave Whisperwind
mod:SetEncounterID(3347)
mod:SetAllowWin(true)

--------------------------------------------------------------------------------
-- Locals
--

local BAELIN_STUN_CALLBACK_ID = 1
local STARSURGE_CHECK_CALLBACK_ID = 2
local RAID_TARGET_POLL_CALLBACK_ID = 3

local encounterStartTime = 0
local starsongCast = { start = nil, collector = {}, alertedByCastBarID = {}, units = {}, isAlerted = false, isCastBarActive = false }
local lastStarsurgeEnd = 0
local isStarsurgeRetrying = false
local prevStarsurgeLanded = 0
local prevStarsurgeAlert = 0
local maveUnits = {}
local sendarielUnits = {}
local otherCastCollector = {}
local otherCastSpellID = {}
local tranquilityState = {
	isCastBarActive = false,
	activeText = nil,
	castStart = nil,
	channelStart = nil,
	channelUnits = {},
	prevStart = 0,
	prevEnd = 0,
	prevWasFallback = false,
}
local prevHurricane = 0
local prevHurricaneWasFallback = false
local polledStarsong = { unit = nil, availableUnits = {}, castBarID = nil, castStart = nil, ignoredCastBarID = nil, isCastAlerted = false }
local polledMave = { unit = nil, availableUnits = {}, castBarID = nil, tranquilityStart = nil, ignoredCastBarID = nil, channelCastBarID = nil, channelStart = nil, ignoredChannelCastBarID = nil }
local polledSendariel = { unit = nil, availableUnits = {}, castBarID = nil, ignoredCastBarID = nil }
local polledUnknownBoss = { availableUnits = {}, castStart = {}, castBarID = {} }
local prevTreantPlateTime = 0
local prevTreantSpawnTime = 0
local treantSpawnCount = 0
local forceOfNatureCount = 1
local hurricaneCount = 1
local starsurgeCount = 1
local tranquilityCount = 1
local direCatFormCount = 1
local direBearFormCount = 1
local empoweringRoarCount = 1
local ripCount = 1
local tigersFuryCount = 1
local massInsectSwarmCount = 1
local barkskinCount = 1
local baelinStunCount = 1
local nextMassInsectSwarmTime = 0
local nextBarkskinTime = 0
local baelinState = "human"
local prevModelChange = 0
local prevDireCatForm = 0
local prevDireBearForm = 0
local prevBaelinStun = 0
local prevEmpoweringRoar = 0
local prevForceOfNature = 0

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "Council of Thorns",
	baelin = "Baelin", -- Baelin Ashleaf (NPC 250084)
})
mod.displayName = L.bossName

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	[1281765] = {CL.adds}, -- Force of Nature (Adds)
	[1289129] = {1289129, CL.cast:format(mod:SpellName(1289129)), notes = {CL.generalNote, CL.castTimerNote}, original = false}, -- Hurricane
	[1280472] = {1280472, CL.cast:format(mod:SpellName(1280472)), notes = {CL.generalNote, CL.castTimerNote}, original = false}, -- Starsurge
	[1280634] = {CL.kick, CL.cast:format(CL.kick), notes = {CL.generalNote, CL.castTimerNote}, original = {1280634, CL.cast:format(mod:SpellName(1280634))}}, -- Tranquility (Kick)
	[1289136] = {1289136}, -- Dire Cat Form
	[1289137] = {1289137}, -- Dire Bear Form
	[1289145] = {CL.roar}, -- Empowering Roar (Roar)
	[1289141] = {CL.bleed}, -- Rip (Bleed)
	[1289238] = {CL.enrage}, -- Tiger's Fury (Enrage)
	[1289133] = {CL.poison}, -- Mass Insect Swarm (Poison)
	[1289143] = {CL.weakened}, -- Stun (Weakened)
	[1289128] = {1289128}, -- Barkskin
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1289130, soundOnApplied = "underyou", mechanic = "snared", tip = CL.debuffUnderYouNote}, -- Hurricane
	{1289133, soundOnApplied = "alert", dispel = "poison", note = CL.poison}, -- Mass Insect Swarm (Poison)
	{1280468, soundOnApplied = "alert", dispel = "magic", note = CL.tank_debuff}, -- Moonfire (Tank Debuff)
	{1335345, soundOnApplied = "underyou", note = CL.pools, tip = CL.debuffUnderYouNote}, -- Arcane Weakness (Pools)
	{1289140, soundOnApplied = "info", dispel = "bleed", note = CL.tank_debuff}, -- Rake (Tank Debuff)
	{1289141, soundOnApplied = "warning", dispel = "bleed", mechanic = "snared", note = CL.tank_debuff}, -- Rip (Tank Debuff)
	{1289126, soundOnApplied = "none", isPlayerSource = true}, -- Emerald Weakness
	{1289131, soundOnApplied = "none", isPlayerSource = true}, -- Astral Weakness
})

function mod:GetOptions()
	return {
		1281765, -- Force of Nature (Adds)
		{1289129, "CASTBAR"}, -- Hurricane
		{1280472, "CASTBAR", "ME_ONLY_EMPHASIZE"}, -- Starsurge
		{1280634, "CASTBAR"}, -- Tranquility (Kick)
		1289136, -- Dire Cat Form
		1289137, -- Dire Bear Form
		1289145, -- Empowering Roar (Roar)
		{1289141, "TANK_HEALER"}, -- Rip (Bleed)
		1289238, -- Tiger's Fury (Enrage)
		1289133, -- Mass Insect Swarm (Poison)
		1289143, -- Stun (Weakened)
		{1289128, "OFF"}, -- Barkskin
	}
end

--------------------------------------------------------------------------------
-- Initialization
--

local function pollRaidTargetsCallback()
	mod:PollRaidTargets()
end

local function checkStarsurgeCastCallback()
	mod:CheckStarsurgeCast()
end

local function scanRaidTargets()
	polledStarsong.availableUnits = {}
	polledUnknownBoss.availableUnits = {}
	local groupTargets, count = mod:GetGroupTargetList()
	for i = 1, count do
		local scanUnit = groupTargets[i]
		if UnitCanAttack("player", scanUnit) and mod:UnitLevel(scanUnit) == -1 and not UnitIsDead(scanUnit) then
			local powerType = UnitPowerType(scanUnit)
			if powerType == 0 then
				polledStarsong.availableUnits[scanUnit] = true
			elseif powerType then
				polledUnknownBoss.availableUnits[scanUnit] = true
			end
		end
	end
	if next(polledStarsong.availableUnits) or next(polledUnknownBoss.availableUnits) then
		mod:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
	else
		mod:CancelCallback(RAID_TARGET_POLL_CALLBACK_ID)
	end
end

function mod:OnEncounterStart()
	encounterStartTime = GetTime()
	starsongCast = { start = nil, collector = {}, alertedByCastBarID = {}, units = {}, isAlerted = false, isCastBarActive = false }
	lastStarsurgeEnd = 0
	isStarsurgeRetrying = false
	prevStarsurgeLanded = 0
	prevStarsurgeAlert = 0
	maveUnits = {}
	sendarielUnits = {}
	otherCastCollector = {}
	otherCastSpellID = {}
	tranquilityState = {
		isCastBarActive = false,
		activeText = nil,
		castStart = nil,
		channelStart = nil,
		channelUnits = {},
		prevStart = 0,
		prevEnd = 0,
		prevWasFallback = false,
	}
	prevHurricane = 0
	prevHurricaneWasFallback = false
	polledStarsong = { unit = nil, availableUnits = {}, castBarID = nil, castStart = nil, ignoredCastBarID = nil, isCastAlerted = false }
	polledMave = { unit = nil, availableUnits = {}, castBarID = nil, tranquilityStart = nil, ignoredCastBarID = nil, channelCastBarID = nil, channelStart = nil, ignoredChannelCastBarID = nil }
	polledSendariel = { unit = nil, availableUnits = {}, castBarID = nil, ignoredCastBarID = nil }
	polledUnknownBoss = { availableUnits = {}, castStart = {}, castBarID = {} }
	prevTreantPlateTime = 0
	prevTreantSpawnTime = 0
	treantSpawnCount = 0
	forceOfNatureCount = 1
	hurricaneCount = 1
	starsurgeCount = 1
	tranquilityCount = 1
	direCatFormCount = 1
	direBearFormCount = 1
	empoweringRoarCount = 1
	ripCount = 1
	tigersFuryCount = 1
	massInsectSwarmCount = 1
	barkskinCount = 1
	baelinStunCount = 1
	baelinState = "human"
	prevModelChange = 0
	prevDireCatForm = 0
	prevDireBearForm = 0
	prevBaelinStun = 0
	prevEmpoweringRoar = 0
	prevForceOfNature = 0

	self:CDBar(1289136, 5.0, CL.count:format(self:GetRename(1289136), direCatFormCount)) -- Dire Cat Form
	self:ScheduleCallback(1289136, 6.7, function() self:DireCatForm(0.7) end)

	self:CDBar(1281765, {21.8, nil, 10}, CL.count:format(self:GetRename(1281765), forceOfNatureCount)) -- Force of Nature

	self:CDBar(1280472, {15.1, nil, 15}, CL.count:format(self:GetRename(1280472), starsurgeCount)) -- Starsurge

	self:CDBar(1280634, {20.2, nil, 10}, CL.count:format(self:GetRename(1280634), tranquilityCount)) -- Tranquility
	self:ScheduleCallback(1280634, 23.0, function() self:TranquilityEnd(false, 2.4, true) end)

	self:Bar(1289129, 30.0, CL.count:format(self:GetRename(1289129), hurricaneCount)) -- Hurricane
	self:ScheduleCallback(1289129, 32.8, function() self:Hurricane(2.5, true) end)

	self:Bar(1289145, 61.8, CL.count:format(self:GetRename(1289145), empoweringRoarCount)) -- Empowering Roar
	self:ScheduleCallback(1289145, 61.8, function() self:EmpoweringRoar() end)

	nextMassInsectSwarmTime = encounterStartTime + 46.25
	self:Bar(1289133, 46.25, CL.count:format(self:GetRename(1289133), massInsectSwarmCount)) -- Mass Insect Swarm
	self:ScheduleCallback(1289133, 46.25, function() self:MassInsectSwarm() end)

	nextBarkskinTime = encounterStartTime + 10.91
	self:Bar(1289128, 10.91, CL.count:format(self:GetRename(1289128), barkskinCount)) -- Barkskin
	self:ScheduleCallback(1289128, 10.91, function() self:Barkskin() end)

	scanRaidTargets()

	self:RegisterEvent("UNIT_SPELLCAST_START")
	self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	self:RegisterEvent("UNIT_SPELLCAST_STOP")
	self:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED")
	self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_START")
	self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_STOP")
	self:RegisterEvent("UNIT_MODEL_CHANGED")
	self:RegisterEvent("UNIT_TARGET")
	self:RegisterEvent("PLAYER_TARGET_CHANGED")
	self:RegisterEvent("PLAYER_FOCUS_CHANGED")
	self:RegisterEvent("NAME_PLATE_UNIT_ADDED")
	self:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
end

--------------------------------------------------------------------------------
-- Event Handlers
--

local function extendMassInsectSwarmBar(minRemaining, now)
	if nextMassInsectSwarmTime > now and minRemaining > 0 and nextMassInsectSwarmTime - now < minRemaining then
		nextMassInsectSwarmTime = now + minRemaining
		mod:CancelCallback(1289133)
		mod:Bar(1289133, {minRemaining, 46.16}, CL.count:format(mod:GetRename(1289133), massInsectSwarmCount))
		mod:ScheduleCallback(1289133, minRemaining, function() mod:MassInsectSwarm() end)
	end
end

local function extendBarkskinBar(minRemaining, now)
	if nextBarkskinTime > now and minRemaining > 0 and nextBarkskinTime - now < minRemaining then
		nextBarkskinTime = now + minRemaining
		mod:CancelCallback(1289128)
		mod:Bar(1289128, {minRemaining, 20.65}, CL.count:format(mod:GetRename(1289128), barkskinCount))
		mod:ScheduleCallback(1289128, minRemaining, function() mod:Barkskin() end)
	end
end

local function isStarsurgeImmediate(castTime)
	if isStarsurgeRetrying then
		return true
	end
	if lastStarsurgeEnd > 0 then
		local timeSinceLastStarsurgeEnd = castTime - lastStarsurgeEnd
		return timeSinceLastStarsurgeEnd >= 20.02 and timeSinceLastStarsurgeEnd <= 26.5
	end
	return false
end

local function getActiveStarsongUnit()
	for trackedCastBarID, unit in next, starsongCast.units do
		local currentCastBarID = mod:UnitCastBarID(unit)
		if currentCastBarID == trackedCastBarID then
			return unit
		end
		starsongCast.units[trackedCastBarID] = nil
		starsongCast.collector[trackedCastBarID] = nil
		starsongCast.alertedByCastBarID[trackedCastBarID] = nil
	end
	starsongCast.start = nil
	starsongCast.units = {}
	starsongCast.isAlerted = false
	return nil
end

local function clearStarsongCastEntry(castBarID, isCancelled)
	if not castBarID or not starsongCast.collector[castBarID] then return end
	local castStart = starsongCast.collector[castBarID]
	local wasCastAlerted = starsongCast.alertedByCastBarID[castBarID] or starsongCast.isAlerted
	starsongCast.collector[castBarID] = nil
	starsongCast.alertedByCastBarID[castBarID] = nil
	starsongCast.units[castBarID] = nil
	if starsongCast.start == castStart then
		if getActiveStarsongUnit() then
			return
		end
		mod:CancelCallback(STARSURGE_CHECK_CALLBACK_ID)
		if starsongCast.isCastBarActive then
			mod:StopCastBar(1280472, 2)
			starsongCast.isCastBarActive = false
		end
		if isCancelled and wasCastAlerted then
			isStarsurgeRetrying = true
			prevStarsurgeAlert = 0
		end
		starsongCast.collector = {}
		starsongCast.alertedByCastBarID = {}
		starsongCast.units = {}
		starsongCast.start = nil
		starsongCast.isAlerted = false
	end
end

local function clearOtherCastEntry(castBarID)
	if not castBarID then return end
	mod:CancelCallback(castBarID)
	otherCastCollector[castBarID] = nil
	otherCastSpellID[castBarID] = nil
end

local function startTranquilityChannel(channelStartTime, fallbackOffset, castBarDuration, endCallbackDelay)
	if tranquilityState.channelStart then return end
	if not tranquilityState.activeText then
		mod:TranquilityCast(fallbackOffset)
	end
	mod:CancelCallback(1280634)
	if tranquilityState.isCastBarActive then
		mod:StopCastBar(1280634, 2)
	end
	tranquilityState.channelStart = channelStartTime
	tranquilityState.castStart = nil
	mod:CastBar(1280634, castBarDuration, 2)
	tranquilityState.isCastBarActive = true
	mod:ScheduleCallback(1280634, endCallbackDelay, function() mod:TranquilityEnd(false, 10.5, false) end)
end

local function identifyUnknownBossCast(castTime, unit)
	if maveUnits[unit] then
		return 1280634
	end
	if sendarielUnits[unit] then
		return 1289129
	end
	local isTranquilityRecent = not tranquilityState.prevWasFallback and tranquilityState.prevStart > 0 and castTime - tranquilityState.prevStart < 3.0
	local isHurricaneRecent = not prevHurricaneWasFallback and prevHurricane > 0 and castTime - prevHurricane < 4.0
	local isTranquilityExpected = not isTranquilityRecent and (
		(tranquilityState.prevEnd == 0 and castTime - encounterStartTime >= 18.0 and castTime - encounterStartTime <= 23.0)
		or (tranquilityState.prevEnd > 0 and castTime - tranquilityState.prevEnd >= 19.0)
		or (tranquilityState.prevWasFallback and castTime - tranquilityState.prevEnd < 10.0)
	)
	local isHurricaneExpected = not isHurricaneRecent and (
		(prevHurricane == 0 and castTime - encounterStartTime >= 28.0 and castTime - encounterStartTime <= 35.0)
		or (prevHurricane > 0 and castTime - prevHurricane >= 46.5)
		or (prevHurricaneWasFallback and castTime - prevHurricane < 10.0)
	)
	if isTranquilityExpected and not isHurricaneExpected then
		maveUnits[unit] = true
		sendarielUnits[unit] = nil
		return 1280634
	elseif isHurricaneExpected and not isTranquilityExpected then
		sendarielUnits[unit] = true
		maveUnits[unit] = nil
		return 1289129
	end
	return nil
end

local function isValidPolledBoss(unit, isManaBoss)
	if not unit or not UnitCanAttack("player", unit) or mod:UnitLevel(unit) ~= -1 or UnitIsDead(unit) then
		return false
	end
	local powerType = UnitPowerType(unit)
	if not powerType then
		return false
	end
	if isManaBoss then
		return powerType == 0
	end
	return powerType ~= 0
end

local function pickPolledBossUnit(currentUnit, unitSet, isManaBoss)
	if isValidPolledBoss(currentUnit, isManaBoss) then
		return currentUnit, false
	end
	if currentUnit then
		unitSet[currentUnit] = nil
	end
	for scanUnit in next, unitSet do
		if isValidPolledBoss(scanUnit, isManaBoss) then
			return scanUnit, true
		end
		unitSet[scanUnit] = nil
	end
	return nil, true
end

local function assignPolledBossUnit(scanUnit, isMave)
	polledUnknownBoss.availableUnits[scanUnit] = nil
	polledUnknownBoss.castStart[scanUnit] = nil
	polledUnknownBoss.castBarID[scanUnit] = nil
	if isMave then
		maveUnits[scanUnit] = true
		sendarielUnits[scanUnit] = nil
		polledMave.availableUnits[scanUnit] = true
	else
		sendarielUnits[scanUnit] = true
		maveUnits[scanUnit] = nil
		polledSendariel.availableUnits[scanUnit] = true
	end
end

function mod:PLAYER_TARGET_CHANGED()
	maveUnits.target = nil
	sendarielUnits.target = nil
end

function mod:PLAYER_FOCUS_CHANGED()
	maveUnits.focus = nil
	sendarielUnits.focus = nil
end

function mod:NAME_PLATE_UNIT_REMOVED(_, unit)
	maveUnits[unit] = nil
	sendarielUnits[unit] = nil
end

function mod:UNIT_TARGET(_, unit)
	local targetUnit = self:GetGroupUnitTarget(unit)
	if not targetUnit then return end

	maveUnits[targetUnit] = nil
	sendarielUnits[targetUnit] = nil
	polledStarsong.availableUnits[targetUnit] = nil
	polledMave.availableUnits[targetUnit] = nil
	polledSendariel.availableUnits[targetUnit] = nil
	polledUnknownBoss.availableUnits[targetUnit] = nil
	polledUnknownBoss.castStart[targetUnit] = nil
	polledUnknownBoss.castBarID[targetUnit] = nil
	if polledStarsong.unit == targetUnit then
		polledStarsong.unit = nil
	end
	if polledMave.unit == targetUnit then
		polledMave.unit = nil
	end
	if polledSendariel.unit == targetUnit then
		polledSendariel.unit = nil
	end

	if UnitCanAttack("player", targetUnit) then
		local level = self:UnitLevel(targetUnit)
		if level == -1 and not UnitIsDead(targetUnit) then
			local powerType = UnitPowerType(targetUnit)
			if powerType == 0 then
				polledStarsong.availableUnits[targetUnit] = true
			elseif powerType then
				polledUnknownBoss.availableUnits[targetUnit] = true
			end
			if not self:HasCallback(RAID_TARGET_POLL_CALLBACK_ID) then
				self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
			end
		elseif level == 60 and prevForceOfNature == 0 and GetTime() - encounterStartTime < 35 then
			self:ForceOfNature(0)
		end
	end
end

function mod:UNIT_SPELLCAST_START(_, unit, castGUID, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

	local powerType = UnitPowerType(unit)
	local now = GetTime()
	if powerType == 0 then
		if starsongCast.collector[castBarID] then return end
		if not castGUID then
			if starsongCast.start and now - starsongCast.start < 4.5 then
				starsongCast.collector[castBarID] = starsongCast.start
				starsongCast.alertedByCastBarID[castBarID] = starsongCast.isAlerted
				starsongCast.units[castBarID] = unit
			elseif polledStarsong.castStart and now - polledStarsong.castStart < 4.5 then
				starsongCast.start = polledStarsong.castStart
				starsongCast.isAlerted = polledStarsong.isCastAlerted
				starsongCast.units = { [castBarID] = unit }
				starsongCast.collector = { [castBarID] = starsongCast.start }
				starsongCast.alertedByCastBarID = { [castBarID] = starsongCast.isAlerted }
				polledStarsong.castStart = nil
				polledStarsong.isCastAlerted = false
				if not starsongCast.isAlerted then
					local delay = math.max(0.05, 1.80 - (now - starsongCast.start))
					self:ScheduleCallback(STARSURGE_CHECK_CALLBACK_ID, delay, checkStarsurgeCastCallback)
				end
			end
			return
		end

		if starsongCast.start and now - starsongCast.start < 0.8 then
			starsongCast.collector[castBarID] = starsongCast.start
			starsongCast.alertedByCastBarID[castBarID] = starsongCast.isAlerted
			starsongCast.units[castBarID] = unit
			return
		end

		self:CancelCallback(STARSURGE_CHECK_CALLBACK_ID)
		starsongCast.start = now
		starsongCast.units = { [castBarID] = unit }
		starsongCast.isAlerted = false
		starsongCast.isCastBarActive = false
		starsongCast.collector = { [castBarID] = now }
		starsongCast.alertedByCastBarID = {}

		if polledStarsong.castStart and now - polledStarsong.castStart < 0.8 and polledStarsong.isCastAlerted then
			starsongCast.isAlerted = true
			starsongCast.alertedByCastBarID[castBarID] = true
			polledStarsong.castStart = nil
			polledStarsong.isCastAlerted = false
			return
		end
		polledStarsong.castStart = nil
		polledStarsong.isCastAlerted = false

		if isStarsurgeImmediate(now) then
			starsongCast.isAlerted = true
			starsongCast.alertedByCastBarID[castBarID] = true
			self:StarsurgeCast(0, unit)
		else
			self:ScheduleCallback(STARSURGE_CHECK_CALLBACK_ID, 1.80, checkStarsurgeCastCallback)
		end
	elseif powerType then
		if otherCastCollector[castBarID] then return end
		if UnitSpellTargetName(unit) ~= nil then
			maveUnits[unit] = true
			sendarielUnits[unit] = nil
			if castGUID then
				otherCastCollector[castBarID] = now
				otherCastSpellID[castBarID] = 0
			end
			return
		end
		if not castGUID then return end

		otherCastCollector[castBarID] = now
		local spellID = identifyUnknownBossCast(now, unit)
		if spellID == 1280634 then
			otherCastSpellID[castBarID] = 1280634
			self:TranquilityCast(0)
		elseif spellID == 1289129 then
			otherCastSpellID[castBarID] = 1289129
			self:Hurricane(0)
		else
			self:ScheduleCallback(castBarID, 1.65, function() self:CheckUnknownBossCast(castBarID, unit) end)
		end
	end
end

function mod:CheckStarsurgeCast()
	local unit = getActiveStarsongUnit()
	if not unit or starsongCast.isAlerted then return end
	starsongCast.isAlerted = true
	for trackedCastBarID in next, starsongCast.units do
		starsongCast.alertedByCastBarID[trackedCastBarID] = true
	end
	local elapsed = GetTime() - starsongCast.start
	self:StarsurgeCast(elapsed, unit)
end

function mod:CheckUnknownBossCast(castBarID, unit)
	local castStart = otherCastCollector[castBarID]
	if not castStart or otherCastSpellID[castBarID] then return end
	local currentCastBarID = self:UnitCastBarID(unit)
	if currentCastBarID ~= castBarID then
		clearOtherCastEntry(castBarID)
		return
	end
	sendarielUnits[unit] = true
	maveUnits[unit] = nil
	otherCastSpellID[castBarID] = 1289129
	local elapsed = GetTime() - castStart
	self:Hurricane(elapsed)
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	if starsongCast.collector[castBarID] then
		local now = GetTime()
		local castStart = starsongCast.collector[castBarID]
		local wasCastAlerted = starsongCast.alertedByCastBarID[castBarID] or starsongCast.isAlerted
		local castDuration = now - castStart
		self:CancelCallback(STARSURGE_CHECK_CALLBACK_ID)
		if castDuration < 2.2 then
			if starsongCast.isCastBarActive then
				self:StopCastBar(1280472, 2)
			end
			if wasCastAlerted then
				prevStarsurgeAlert = 0
				lastStarsurgeEnd = 0
				isStarsurgeRetrying = false
			end
		end
		starsongCast.collector = {}
		starsongCast.alertedByCastBarID = {}
		starsongCast.units = {}
		starsongCast.start = nil
		starsongCast.isAlerted = false
		starsongCast.isCastBarActive = false
		if castDuration >= 2.2 then
			self:StarsurgeLanded(unit, wasCastAlerted)
		end
		return
	end

	local castStart = otherCastCollector[castBarID]
	if not castStart then return end
	local detectedSpellID = otherCastSpellID[castBarID]
	clearOtherCastEntry(castBarID)
	if detectedSpellID == 1280634 then
		if not tranquilityState.channelStart then
			self:TranquilityEnd(false, 0, false)
		end
	elseif detectedSpellID == nil then
		local castDuration = GetTime() - castStart
		if castDuration >= 1.2 and castDuration < 1.8 then
			maveUnits[unit] = true
			sendarielUnits[unit] = nil
			if not tranquilityState.channelStart then
				self:TranquilityEnd(false, 0, false)
			end
		elseif castDuration >= 2.2 then
			sendarielUnits[unit] = true
			maveUnits[unit] = nil
			self:Hurricane(castDuration)
		end
	end
end

function mod:UNIT_SPELLCAST_STOP(_, _, _, _, castBarID)
	if starsongCast.collector[castBarID] then
		clearStarsongCastEntry(castBarID, true)
	elseif otherCastCollector[castBarID] then
		clearOtherCastEntry(castBarID)
	end
end

function mod:UNIT_SPELLCAST_INTERRUPTED(_, unit, _, _, interruptedBy, castBarID)
	if starsongCast.collector[castBarID] then
		clearStarsongCastEntry(castBarID, true)
	elseif otherCastCollector[castBarID] then
		clearOtherCastEntry(castBarID)
	end
	if interruptedBy and self:UnitLevel(unit) == -1 and UnitCanAttack("player", unit) then
		maveUnits[unit] = true
		sendarielUnits[unit] = nil
		self:TranquilityEnd(true, 0, false)
	end
end

function mod:UNIT_SPELLCAST_CHANNEL_START(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) or UnitPowerType(unit) == 0 then return end
	maveUnits[unit] = true
	sendarielUnits[unit] = nil
	tranquilityState.channelUnits[castBarID] = unit
	if not tranquilityState.channelStart then
		local now = GetTime()
		startTranquilityChannel(now, 1.5, 10.0, 10.5)
	end
end

function mod:UNIT_SPELLCAST_CHANNEL_STOP(_, unit, _, _, interruptedBy, castBarID)
	if not castBarID then return end
	if tranquilityState.channelUnits[castBarID] or (interruptedBy and self:UnitLevel(unit) == -1 and UnitCanAttack("player", unit) and UnitPowerType(unit) ~= 0) then
		tranquilityState.channelUnits[castBarID] = nil
		if interruptedBy then
			maveUnits[unit] = true
			sendarielUnits[unit] = nil
			self:TranquilityEnd(true, 0, false)
			return
		end
		for trackedCastBarID, trackedUnit in next, tranquilityState.channelUnits do
			local currentChannelCastBarID = self:UnitChannelBarID(trackedUnit)
			if currentChannelCastBarID == trackedCastBarID then
				return
			end
			tranquilityState.channelUnits[trackedCastBarID] = nil
		end
		if tranquilityState.channelStart then
			local channelElapsed = math.min(GetTime() - tranquilityState.channelStart, 10.0)
			if channelElapsed >= 8.0 then
				self:TranquilityEnd(false, channelElapsed, false)
			else
				self:TranquilityEnd(false, 0, false)
			end
		end
	end
end

function mod:PollRaidTargets()
	local now = GetTime()
	if starsongCast.start and getActiveStarsongUnit() then
		polledStarsong.castStart = nil
		polledStarsong.isCastAlerted = false
		if isValidPolledBoss(polledStarsong.unit, true) then
			local directCastBarID = self:UnitCastBarID(polledStarsong.unit)
			polledStarsong.castBarID = directCastBarID
			polledStarsong.ignoredCastBarID = directCastBarID
		end
	else
		local nextUnit, isSwapped = pickPolledBossUnit(polledStarsong.unit, polledStarsong.availableUnits, true)
		polledStarsong.unit = nextUnit
		if isSwapped then
			if nextUnit then
				local newCastBarID = self:UnitCastBarID(nextUnit)
				if polledStarsong.castStart then
					if newCastBarID then
						polledStarsong.castBarID = newCastBarID
					end
				else
					polledStarsong.castBarID = newCastBarID
					polledStarsong.ignoredCastBarID = newCastBarID
				end
			else
				polledStarsong.castBarID = nil
				polledStarsong.castStart = nil
				polledStarsong.isCastAlerted = false
				polledStarsong.ignoredCastBarID = nil
			end
		end

		if polledStarsong.unit then
			local currentCastBarID = self:UnitCastBarID(polledStarsong.unit)
			if currentCastBarID then
				if currentCastBarID ~= polledStarsong.ignoredCastBarID then
					if not polledStarsong.castStart then
						polledStarsong.castStart = now - 0.1
						polledStarsong.castBarID = currentCastBarID
						if isStarsurgeImmediate(polledStarsong.castStart) then
							polledStarsong.isCastAlerted = true
							self:StarsurgeCast(0.1, polledStarsong.unit)
						end
					elseif currentCastBarID ~= polledStarsong.castBarID then
						polledStarsong.castBarID = currentCastBarID
					end
					if not polledStarsong.isCastAlerted and now - polledStarsong.castStart >= 1.80 then
						polledStarsong.isCastAlerted = true
						self:StarsurgeCast(now - polledStarsong.castStart, polledStarsong.unit)
					end
				end
			else
				polledStarsong.ignoredCastBarID = nil
				if polledStarsong.castStart then
					local castDuration = (now - 0.1) - polledStarsong.castStart
					local wasCastAlerted = polledStarsong.isCastAlerted
					polledStarsong.castStart = nil
					polledStarsong.castBarID = nil
					polledStarsong.isCastAlerted = false
					if castDuration >= 2.7 then
						self:StarsurgeLanded(polledStarsong.unit, wasCastAlerted)
					elseif wasCastAlerted then
						if starsongCast.isCastBarActive then
							self:StopCastBar(1280472, 2)
							starsongCast.isCastBarActive = false
						end
						prevStarsurgeAlert = 0
						if castDuration <= 1.85 then
							lastStarsurgeEnd = 0
							isStarsurgeRetrying = false
						else
							isStarsurgeRetrying = true
						end
					end
				end
			end
		end
	end

	local nextMaveUnit, isMaveSwapped = pickPolledBossUnit(polledMave.unit, polledMave.availableUnits, false)
	polledMave.unit = nextMaveUnit
	if isMaveSwapped then
		polledMave.castBarID = nil
		polledMave.tranquilityStart = nil
		polledMave.ignoredCastBarID = nil
		polledMave.channelCastBarID = nil
		polledMave.channelStart = nil
		polledMave.ignoredChannelCastBarID = nil
		if nextMaveUnit then
			local newCastBarID = self:UnitCastBarID(nextMaveUnit)
			local newChannelCastBarID = self:UnitChannelBarID(nextMaveUnit)
			polledMave.castBarID = newCastBarID
			polledMave.ignoredCastBarID = newCastBarID
			polledMave.channelCastBarID = newChannelCastBarID
			polledMave.ignoredChannelCastBarID = newChannelCastBarID
		end
	end
	if polledMave.unit then
		local currentCastBarID = self:UnitCastBarID(polledMave.unit)
		local currentChannelCastBarID = self:UnitChannelBarID(polledMave.unit)
		if (tranquilityState.castStart or tranquilityState.channelStart) and not polledMave.tranquilityStart and not polledMave.channelStart then
			polledMave.ignoredCastBarID = currentCastBarID
			polledMave.ignoredChannelCastBarID = currentChannelCastBarID
		elseif currentChannelCastBarID then
			polledMave.castBarID = nil
			polledMave.tranquilityStart = nil
			polledMave.ignoredCastBarID = nil
			if currentChannelCastBarID ~= polledMave.ignoredChannelCastBarID and currentChannelCastBarID ~= polledMave.channelCastBarID then
				polledMave.channelCastBarID = currentChannelCastBarID
				polledMave.channelStart = now - 0.1
				startTranquilityChannel(now - 0.1, 1.6, 9.9, 10.4)
			end
		else
			polledMave.ignoredChannelCastBarID = nil
			polledMave.channelCastBarID = nil
			if polledMave.channelStart then
				local channelElapsed = math.min((now - 0.1) - polledMave.channelStart, 10.0)
				polledMave.channelStart = nil
				if channelElapsed >= 8.0 then
					self:TranquilityEnd(false, channelElapsed, false)
				else
					self:TranquilityEnd(false, 0.1, false)
				end
			end
			if currentCastBarID then
				if currentCastBarID ~= polledMave.ignoredCastBarID and currentCastBarID ~= polledMave.castBarID then
					polledMave.castBarID = currentCastBarID
					if UnitSpellTargetName(polledMave.unit) == nil then
						polledMave.tranquilityStart = now - 0.1
						self:TranquilityCast(0.1)
					end
				end
			else
				polledMave.ignoredCastBarID = nil
				polledMave.castBarID = nil
				if polledMave.tranquilityStart then
					polledMave.tranquilityStart = nil
					self:TranquilityEnd(false, 0.1, false)
				end
			end
		end
	end

	local nextSendarielUnit, isSendarielSwapped = pickPolledBossUnit(polledSendariel.unit, polledSendariel.availableUnits, false)
	polledSendariel.unit = nextSendarielUnit
	if isSendarielSwapped then
		polledSendariel.castBarID = nil
		polledSendariel.ignoredCastBarID = nil
		if nextSendarielUnit then
			local newCastBarID = self:UnitCastBarID(nextSendarielUnit)
			polledSendariel.castBarID = newCastBarID
			polledSendariel.ignoredCastBarID = newCastBarID
		end
	end
	if polledSendariel.unit then
		local currentCastBarID = self:UnitCastBarID(polledSendariel.unit)
		if currentCastBarID then
			if currentCastBarID ~= polledSendariel.ignoredCastBarID and currentCastBarID ~= polledSendariel.castBarID then
				polledSendariel.castBarID = currentCastBarID
				if UnitSpellTargetName(polledSendariel.unit) == nil then
					self:Hurricane(0.1)
				end
			end
		else
			polledSendariel.ignoredCastBarID = nil
			polledSendariel.castBarID = nil
		end
	end

	if not polledMave.unit or not polledSendariel.unit then
		for scanUnit in next, polledUnknownBoss.availableUnits do
			if not isValidPolledBoss(scanUnit, false) then
				polledUnknownBoss.availableUnits[scanUnit] = nil
				polledUnknownBoss.castStart[scanUnit] = nil
				polledUnknownBoss.castBarID[scanUnit] = nil
			else
				local currentCastBarID = self:UnitCastBarID(scanUnit)
				if currentCastBarID then
					if UnitSpellTargetName(scanUnit) ~= nil then
						assignPolledBossUnit(scanUnit, true)
						if not polledMave.unit then
							polledMave.unit = scanUnit
							polledMave.castBarID = currentCastBarID
						end
					elseif polledUnknownBoss.castBarID[scanUnit] ~= currentCastBarID then
						polledUnknownBoss.castBarID[scanUnit] = currentCastBarID
						polledUnknownBoss.castStart[scanUnit] = now - 0.1
						local spellID = identifyUnknownBossCast(now - 0.1, scanUnit)
						if spellID == 1280634 then
							assignPolledBossUnit(scanUnit, true)
							if not polledMave.unit then
								polledMave.unit = scanUnit
								polledMave.castBarID = currentCastBarID
								polledMave.tranquilityStart = now - 0.1
							end
							self:TranquilityCast(0.1)
						elseif spellID == 1289129 then
							assignPolledBossUnit(scanUnit, false)
							if not polledSendariel.unit then
								polledSendariel.unit = scanUnit
								polledSendariel.castBarID = currentCastBarID
							end
							self:Hurricane(0.1)
						end
					elseif polledUnknownBoss.castStart[scanUnit] and now - polledUnknownBoss.castStart[scanUnit] >= 1.65 then
						local elapsed = now - polledUnknownBoss.castStart[scanUnit]
						assignPolledBossUnit(scanUnit, false)
						if not polledSendariel.unit then
							polledSendariel.unit = scanUnit
							polledSendariel.castBarID = currentCastBarID
						end
						self:Hurricane(elapsed)
					end
				else
					local currentChannelCastBarID = self:UnitChannelBarID(scanUnit)
					local prevStart = polledUnknownBoss.castStart[scanUnit]
					polledUnknownBoss.castStart[scanUnit] = nil
					polledUnknownBoss.castBarID[scanUnit] = nil
					if currentChannelCastBarID then
						assignPolledBossUnit(scanUnit, true)
						if not polledMave.unit then
							polledMave.unit = scanUnit
							polledMave.channelCastBarID = currentChannelCastBarID
							polledMave.channelStart = now - 0.1
						end
						startTranquilityChannel(now - 0.1, 1.6, 9.9, 10.4)
					elseif prevStart then
						local castDuration = (now - 0.1) - prevStart
						if castDuration >= 1.1 and castDuration < 1.8 then
							assignPolledBossUnit(scanUnit, true)
							if not polledMave.unit then
								polledMave.unit = scanUnit
							end
							self:TranquilityEnd(false, 0.1, false)
						elseif castDuration >= 2.2 then
							assignPolledBossUnit(scanUnit, false)
							if not polledSendariel.unit then
								polledSendariel.unit = scanUnit
							end
							self:Hurricane(now - prevStart)
						end
					end
				end
			end
		end
	end

	if next(polledStarsong.availableUnits) or next(polledMave.availableUnits) or next(polledSendariel.availableUnits) or next(polledUnknownBoss.availableUnits) then
		self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
	end
end

function mod:UNIT_MODEL_CHANGED(_, unit)
	if self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) or UnitIsDead(unit) then return end
	local now = GetTime()
	if now - prevModelChange < 0.5 then return end
	prevModelChange = now

	if baelinState == "human" then
		if prevBaelinStun == 0 or now - prevBaelinStun >= 7 then
			self:DireCatForm()
		end
	elseif baelinState == "cat" then
		if now - prevDireCatForm >= 20 then
			self:DireBearForm()
		end
	elseif baelinState == "bear" then
		if now - prevDireBearForm >= 20 then
			self:BaelinStun()
		end
	end
end

function mod:NAME_PLATE_UNIT_ADDED(_, unit)
	maveUnits[unit] = nil
	sendarielUnits[unit] = nil
	if self:UnitLevel(unit) == 60 and UnitCanAttack("player", unit) then
		local now = GetTime()
		if prevForceOfNature == 0 and now - encounterStartTime < 35 then
			self:ForceOfNature(0)
		else
			local timeSincePrevTreant = now - prevTreantPlateTime
			prevTreantPlateTime = now
			if timeSincePrevTreant < 0.15 then
				treantSpawnCount = 0
				prevTreantSpawnTime = 0
				return
			end
			if prevTreantSpawnTime > 0 then
				local timeSincePrevSpawnStep = now - prevTreantSpawnTime
				if timeSincePrevSpawnStep >= 0.30 and timeSincePrevSpawnStep <= 0.85 then
					treantSpawnCount = treantSpawnCount + 1
				else
					treantSpawnCount = 0
				end
			end
			prevTreantSpawnTime = now
			if treantSpawnCount >= 3 and (prevForceOfNature == 0 or now - prevForceOfNature > 30) then
				self:ForceOfNature(1.5)
			end
		end
	end
end

function mod:Hurricane(offset, isFallback)
	offset = offset or 0
	local now = GetTime()
	local castTime = now - offset
	local isAfterFallback = not isFallback and prevHurricaneWasFallback and prevHurricane > 0 and castTime - prevHurricane < 10
	if not isAfterFallback and prevHurricane > 0 and castTime - prevHurricane < 20 then return end
	prevHurricane = castTime
	prevHurricaneWasFallback = isFallback and true or false

	if isAfterFallback then
		local remainingSeconds = 3 - offset
		if remainingSeconds > 0.3 then
			self:CastBar(1289129, remainingSeconds, 2)
		end
		local nextHurricaneText = CL.count:format(self:GetRename(1289129), hurricaneCount)
		self:StopBar(nextHurricaneText)
		self:Bar(1289129, {48.2 - offset, 48.2}, nextHurricaneText)
		self:ScheduleCallback(1289129, 51.1 - offset, function() self:Hurricane(2.5, true) end)
		extendBarkskinBar(3.65 - offset, now)
		return
	end

	local hurricaneText = CL.count:format(self:GetRename(1289129), hurricaneCount)
	self:StopBar(hurricaneText)
	self:Message(1289129, "orange", hurricaneText)
	local remainingSeconds = 3 - offset
	if remainingSeconds > 0.3 then
		self:CastBar(1289129, remainingSeconds, 2)
	end
	self:PlaySound(1289129, "alarm")
	hurricaneCount = hurricaneCount + 1
	self:Bar(1289129, 48.2 - offset, CL.count:format(self:GetRename(1289129), hurricaneCount))
	self:ScheduleCallback(1289129, 51.1 - offset, function() self:Hurricane(2.5, true) end)
	if not isFallback then
		extendBarkskinBar(3.65 - offset, now)
	end
end

function mod:StarsurgeCast(elapsed, unit)
	elapsed = elapsed or 0
	local now = GetTime()
	if prevStarsurgeAlert > 0 and now - prevStarsurgeAlert < 2.5 then return end
	prevStarsurgeAlert = now - elapsed

	local starsurgeText = CL.count:format(self:GetRename(1280472), starsurgeCount)
	self:StopBar(starsurgeText)
	self:SecretTargetMessage(1280472, "red", unit, starsurgeText)
	local remainingSeconds = 3 - elapsed
	if remainingSeconds > 0.3 then
		self:CastBar(1280472, remainingSeconds, 2)
		starsongCast.isCastBarActive = true
	end
	self:PlaySound(1280472, "alert")
	extendMassInsectSwarmBar(3.5 - elapsed, now)
end

function mod:StarsurgeLanded(unit, wasCastAlerted)
	local now = GetTime()
	if prevStarsurgeLanded > 0 and now - prevStarsurgeLanded < 15 then return end
	prevStarsurgeLanded = now
	lastStarsurgeEnd = now
	isStarsurgeRetrying = false

	local starsurgeText = CL.count:format(self:GetRename(1280472), starsurgeCount)
	self:StopBar(starsurgeText)
	if not wasCastAlerted and (prevStarsurgeAlert == 0 or now - prevStarsurgeAlert >= 5) then
		prevStarsurgeAlert = now
		self:SecretTargetMessage(1280472, "red", unit, starsurgeText)
		self:PlaySound(1280472, "alert")
	end
	starsurgeCount = starsurgeCount + 1
	self:CDBar(1280472, {20.0, nil, 10}, CL.count:format(self:GetRename(1280472), starsurgeCount))
	extendMassInsectSwarmBar(0.5, now)
end

function mod:ForceOfNature(offset) -- Adds
	offset = offset or 0
	local now = GetTime()
	if prevForceOfNature > 0 and now - prevForceOfNature < 30 then return end
	prevForceOfNature = now - offset
	treantSpawnCount = 0
	prevTreantSpawnTime = 0

	local forceOfNatureText = CL.count:format(self:GetRename(1281765), forceOfNatureCount)
	self:StopBar(forceOfNatureText)
	self:Message(1281765, "yellow", forceOfNatureText)
	forceOfNatureCount = forceOfNatureCount + 1
	self:CDBar(1281765, {35.1 - offset, nil, 12}, CL.count:format(self:GetRename(1281765), forceOfNatureCount))
	self:PlaySound(1281765, "info")
end

function mod:TranquilityCast(offset) -- Kick
	offset = offset or 0
	local now = GetTime()
	local castTime = now - offset
	local isAfterFallback = tranquilityState.prevWasFallback and tranquilityState.prevEnd > 0 and castTime - tranquilityState.prevEnd < 10
	if not isAfterFallback and tranquilityState.prevStart > 0 and castTime - tranquilityState.prevStart < 15 then return end
	tranquilityState.prevStart = castTime
	tranquilityState.castStart = castTime

	local count = isAfterFallback and (tranquilityCount - 1) or tranquilityCount
	local tranquilityText = CL.count:format(self:GetRename(1280634), count)
	tranquilityState.activeText = tranquilityText
	self:StopBar(tranquilityText)
	self:Message(1280634, "red", tranquilityText)
	local remainingSeconds = 1.5 - offset
	if remainingSeconds > 0.2 then
		self:CastBar(1280634, remainingSeconds, 2)
		tranquilityState.isCastBarActive = true
	end
	self:PlaySound(1280634, "warning")
	self:ScheduleCallback(1280634, 2.0 - offset, function() self:TranquilityEnd(false, 0.5, false) end)
end

function mod:TranquilityEnd(isInterrupted, offset, isFallback) -- Kick
	offset = offset or 0
	local now = GetTime()
	local endTime = now - offset
	self:CancelCallback(1280634)
	if tranquilityState.isCastBarActive then
		self:StopCastBar(1280634, 2)
		tranquilityState.isCastBarActive = false
	end
	tranquilityState.activeText = nil
	tranquilityState.castStart = nil
	tranquilityState.channelStart = nil
	tranquilityState.channelUnits = {}

	local isAfterFallback = not isFallback and tranquilityState.prevWasFallback and tranquilityState.prevEnd > 0 and endTime - tranquilityState.prevEnd < 10
	if not isAfterFallback and tranquilityState.prevEnd > 0 and endTime - tranquilityState.prevEnd < 15 then return end
	tranquilityState.prevEnd = endTime
	tranquilityState.prevWasFallback = isFallback and true or false

	if isAfterFallback then
		if isInterrupted then
			self:Message(1280634, "red", CL.interrupted:format(CL.count:format(self:GetRename(1280634), tranquilityCount - 1)))
		end
		local nextTranquilityText = CL.count:format(self:GetRename(1280634), tranquilityCount)
		self:StopBar(nextTranquilityText)
		local nextDelay = math.max(0.5, 20.0 - offset)
		self:CDBar(1280634, {nextDelay, 20.0, 10}, nextTranquilityText)
		self:ScheduleCallback(1280634, math.max(5.0, 24.5 - offset), function() self:TranquilityEnd(false, 2.7, true) end)
		return
	end

	local tranquilityText = CL.count:format(self:GetRename(1280634), tranquilityCount)
	self:StopBar(tranquilityText)
	if not isFallback and isInterrupted then
		self:Message(1280634, "red", CL.interrupted:format(tranquilityText))
	end
	if isFallback then
		tranquilityState.prevStart = endTime - 1.0
	end
	tranquilityCount = tranquilityCount + 1
	local cd = isFallback and 20.5 or 20.0
	local nextDelay = math.max(0.5, cd - offset)
	self:CDBar(1280634, {nextDelay, cd, 10}, CL.count:format(self:GetRename(1280634), tranquilityCount))
	self:ScheduleCallback(1280634, math.max(5.0, 24.5 - offset), function() self:TranquilityEnd(false, 2.7, true) end)
end

function mod:DireCatForm(offset)
	offset = offset or 0
	local now = GetTime()
	if prevDireCatForm > 0 and now - prevDireCatForm < 20 then return end
	prevDireCatForm = now - offset
	baelinState = "cat"
	self:CancelCallback(1289136)
	self:CancelCallback(BAELIN_STUN_CALLBACK_ID)

	local direCatFormText = CL.count:format(self:GetRename(1289136), direCatFormCount)
	self:StopBar(direCatFormText)
	if baelinStunCount > 1 then
		self:StopBar(CL.count:format(self:GetRename(1289143), baelinStunCount - 1))
	end
	self:Message(1289136, "cyan", direCatFormText)
	direCatFormCount = direCatFormCount + 1
	self:Bar(1289137, 30.0 - offset, CL.count:format(self:GetRename(1289137), direBearFormCount))
	self:ScheduleCallback(1289137, 30.8 - offset, function() self:DireBearForm(0.8) end)

	local ripText = CL.count:format(self:GetRename(1289141), ripCount)
	self:StopBar(ripText)
	self:Bar(1289141, 10.9 - offset, ripText)
	self:ScheduleCallback(1289141, 10.9 - offset, function() self:Rip() end)

	local tigersFuryText = CL.count:format(self:GetRename(1289238), tigersFuryCount)
	self:StopBar(tigersFuryText)
	self:Bar(1289238, 15.8 - offset, tigersFuryText)
	self:ScheduleCallback(1289238, 15.8 - offset, function() self:TigersFury() end)

	self:PlaySound(1289136, "info")
end

function mod:DireBearForm(offset)
	offset = offset or 0
	local now = GetTime()
	if prevDireBearForm > 0 and now - prevDireBearForm < 20 then return end
	prevDireBearForm = now - offset
	baelinState = "bear"
	self:CancelCallback(1289137)
	self:CancelCallback(1289141)
	self:CancelCallback(1289238)
	self:StopBar(CL.count:format(self:GetRename(1289141), ripCount))
	self:StopBar(CL.count:format(self:GetRename(1289238), tigersFuryCount))

	local direBearFormText = CL.count:format(self:GetRename(1289137), direBearFormCount)
	self:StopBar(direBearFormText)
	self:Message(1289137, "cyan", direBearFormText)
	direBearFormCount = direBearFormCount + 1
	self:CDBar(1289136, 40.0 - offset, CL.count:format(self:GetRename(1289136), direCatFormCount))
	self:ScheduleCallback(1289136, 42.0 - offset, function() self:DireCatForm(1.6) end)
	self:ScheduleCallback(BAELIN_STUN_CALLBACK_ID, 30.6 - offset, function() self:BaelinStun(0.6) end)

	local empoweringRoarText = CL.count:format(self:GetRename(1289145), empoweringRoarCount)
	self:StopBar(empoweringRoarText)
	self:Bar(1289145, 25.8 - offset, empoweringRoarText)
	self:ScheduleCallback(1289145, 25.8 - offset, function() self:EmpoweringRoar() end)

	self:PlaySound(1289137, "info")
end

function mod:BaelinStun(offset) -- Weakened
	offset = offset or 0
	local now = GetTime()
	if prevBaelinStun > 0 and now - prevBaelinStun < 20 then return end
	prevBaelinStun = now - offset
	baelinState = "human"
	self:CancelCallback(BAELIN_STUN_CALLBACK_ID)

	local weakenedText = CL.count:format(self:GetRename(1289143), baelinStunCount)
	self:Message(1289143, "green", CL.other:format(weakenedText, L.baelin))
	self:Bar(1289143, 10.0 - offset, weakenedText)
	baelinStunCount = baelinStunCount + 1
	self:PlaySound(1289143, "info")

	local nextDireCatFormText = CL.count:format(self:GetRename(1289136), direCatFormCount)
	self:StopBar(nextDireCatFormText)
	self:CDBar(1289136, 10.0 - offset, nextDireCatFormText)
	self:ScheduleCallback(1289136, 11.6 - offset, function() self:DireCatForm(1.2) end)
end

function mod:EmpoweringRoar() -- Roar
	local now = GetTime()
	if prevEmpoweringRoar > 0 and now - prevEmpoweringRoar < 30 then return end
	prevEmpoweringRoar = now

	local empoweringRoarText = CL.count:format(self:GetRename(1289145), empoweringRoarCount)
	self:StopBar(empoweringRoarText)
	self:Message(1289145, "purple", empoweringRoarText)
	empoweringRoarCount = empoweringRoarCount + 1
	self:Bar(1289145, 70.4, CL.count:format(self:GetRename(1289145), empoweringRoarCount))
	self:ScheduleCallback(1289145, 70.4, function() self:EmpoweringRoar() end)
	self:PlaySound(1289145, "long")
end

function mod:Rip() -- Bleed
	local ripText = CL.count:format(self:GetRename(1289141), ripCount)
	self:StopBar(ripText)
	self:Message(1289141, "purple", ripText)
	ripCount = ripCount + 1
	self:PlaySound(1289141, "alert")
end

function mod:TigersFury() -- Enrage
	local tigersFuryText = CL.count:format(self:GetRename(1289238), tigersFuryCount)
	self:StopBar(tigersFuryText)
	self:Message(1289238, "orange", tigersFuryText)
	tigersFuryCount = tigersFuryCount + 1
	self:PlaySound(1289238, "info")
end

function mod:MassInsectSwarm() -- Poison
	local now = GetTime()
	local massInsectSwarmText = CL.count:format(self:GetRename(1289133), massInsectSwarmCount)
	self:StopBar(massInsectSwarmText)
	self:Message(1289133, "yellow", massInsectSwarmText)
	massInsectSwarmCount = massInsectSwarmCount + 1
	nextMassInsectSwarmTime = now + 46.16
	self:Bar(1289133, 46.16, CL.count:format(self:GetRename(1289133), massInsectSwarmCount))
	self:ScheduleCallback(1289133, 46.16, function() self:MassInsectSwarm() end)
	self:PlaySound(1289133, "info")
end

function mod:Barkskin()
	local now = GetTime()
	local barkskinText = CL.count:format(self:GetRename(1289128), barkskinCount)
	self:StopBar(barkskinText)
	self:Message(1289128, "cyan", barkskinText)
	barkskinCount = barkskinCount + 1
	nextBarkskinTime = now + 20.65
	self:Bar(1289128, 20.65, CL.count:format(self:GetRename(1289128), barkskinCount))
	self:ScheduleCallback(1289128, 20.65, function() self:Barkskin() end)
	self:PlaySound(1289128, "info")
end
