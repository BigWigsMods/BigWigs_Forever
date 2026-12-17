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
local RAID_UNIT_TO_TARGET = {}
for i = 1, 40 do
	RAID_UNIT_TO_TARGET["raid" .. i] = "raid" .. i .. "target"
end

local encounterStartTime = 0
local starsongCast = { collector = {}, alertedByCastBarID = {}, units = {}, alerted = false }
local lastStarsurgeEnd = 0
local starsurgeRetrying = false
local prevStarsurgeLanded = 0
local prevStarsurgeAlert = 0
local maveUnits = {}
local sendarielUnits = {}
local otherCastCollector = {}
local otherCastSpellID = {}
local tranquilityState = {
	castBarText = nil,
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
local polledStarsong = { units = {}, castHandled = false }
local polledMave = { units = {} }
local polledSendariel = { units = {} }
local polledUnknownBoss = { units = {}, castStart = {}, castBarID = {} }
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
})
mod.displayName = L.bossName

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	[1281765] = {CL.adds}, -- Force of Nature (Adds)
	[1289129] = {1289129}, -- Hurricane
	[1280472] = {1280472}, -- Starsurge
	[1280634] = {CL.kick}, -- Tranquility (Kick)
	[1289136] = {1289136}, -- Dire Cat Form
	[1289137] = {1289137}, -- Dire Bear Form
	[1289145] = {CL.roar}, -- Empowering Roar (Roar)
	[1289141] = {CL.bleed}, -- Rip (Bleed)
	[1289238] = {CL.enrage}, -- Tiger's Fury (Enrage)
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1289130, soundOnApplied = "underyou", mechanic = "snared", tip = CL.debuffUnderYouNote}, -- Hurricane
	{1289133, soundOnApplied = "alert", dispel = "poison"}, -- Mass Insect Swarm
	{1280468, soundOnApplied = "alert", dispel = "magic"}, -- Moonfire
	{1335345, soundOnApplied = "info"}, -- Arcane Weakness
	{1289140, soundOnApplied = "info", dispel = "bleed", note = CL.tank_debuff}, -- Rake
	{1289141, soundOnApplied = "warning", dispel = "bleed", mechanic = "snared", note = CL.tank_debuff}, -- Rip
	{1289126, soundOnApplied = "none"}, -- Emerald Weakness
	{1289131, soundOnApplied = "none"}, -- Astral Weakness
})

function mod:GetOptions()
	return {
		1281765, -- Force of Nature
		{1289129, "CASTBAR"}, -- Hurricane
		{1280472, "CASTBAR", "ME_ONLY_EMPHASIZE"}, -- Starsurge
		{1280634, "CASTBAR"}, -- Tranquility
		1289136, -- Dire Cat Form
		1289137, -- Dire Bear Form
		1289145, -- Empowering Roar
		{1289141, "TANK_HEALER"}, -- Rip
		1289238, -- Tiger's Fury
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
	polledStarsong.units = {}
	polledUnknownBoss.units = {}
	local targetList, count = mod:GetTargetList()
	for i = 44, count do
		local scanUnit = targetList[i]
		if UnitCanAttack("player", scanUnit) and mod:UnitLevel(scanUnit) == -1 and not UnitIsDead(scanUnit) then
			local powerType = UnitPowerType(scanUnit)
			if powerType == 0 then
				polledStarsong.units[scanUnit] = true
			elseif powerType then
				polledUnknownBoss.units[scanUnit] = true
			end
		end
	end
	if next(polledStarsong.units) or next(polledUnknownBoss.units) then
		mod:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
	else
		mod:CancelCallback(RAID_TARGET_POLL_CALLBACK_ID)
	end
end

function mod:OnEncounterStart()
	encounterStartTime = GetTime()
	starsongCast = { collector = {}, alertedByCastBarID = {}, units = {}, alerted = false }
	lastStarsurgeEnd = 0
	starsurgeRetrying = false
	prevStarsurgeLanded = 0
	prevStarsurgeAlert = 0
	maveUnits = {}
	sendarielUnits = {}
	otherCastCollector = {}
	otherCastSpellID = {}
	tranquilityState = {
		castBarText = nil,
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
	polledStarsong = { units = {}, castHandled = false }
	polledMave = { units = {} }
	polledSendariel = { units = {} }
	polledUnknownBoss = { units = {}, castStart = {}, castBarID = {} }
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
	baelinState = "human"
	prevModelChange = 0
	prevDireCatForm = 0
	prevDireBearForm = 0
	prevBaelinStun = 0
	prevEmpoweringRoar = 0
	prevForceOfNature = 0

	local catText = CL.count:format(self:GetRename(1289136), direCatFormCount)
	self:CDBar(1289136, 5.0, catText) -- Dire Cat Form
	self:ScheduleCallback(1289136, 6.7, function() self:DireCatForm(0.7) end)

	local addsText = CL.count:format(self:GetRename(1281765), forceOfNatureCount)
	self:CDBar(1281765, {22.0, nil, 10}, addsText) -- Force of Nature

	local starsurgeText = CL.count:format(self:GetRename(1280472), starsurgeCount)
	self:CDBar(1280472, {15.1, nil, 15}, starsurgeText) -- Starsurge

	local tranqText = CL.count:format(self:GetRename(1280634), tranquilityCount)
	self:CDBar(1280634, {20.3, nil, 10}, tranqText) -- Tranquility
	self:ScheduleCallback(1280634, 23.0, function() self:TranquilityEnd(false, 2.4, true) end)

	local hurricaneText = CL.count:format(self:GetRename(1289129), hurricaneCount)
	self:Bar(1289129, 30.3, hurricaneText) -- Hurricane
	self:ScheduleCallback(1289129, 32.8, function() self:Hurricane(2.5, true) end)

	local roarText = CL.count:format(self:GetRename(1289145), empoweringRoarCount)
	self:Bar(1289145, 61.8, roarText) -- Empowering Roar
	self:ScheduleCallback(1289145, 61.8, function() self:EmpoweringRoar() end)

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

local function isStarsurgeImmediate(castTime)
	if starsurgeRetrying then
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
		local _, _, _, _, _, _, _, _, _, currentCastBarID = UnitCastingInfo(unit)
		if currentCastBarID == trackedCastBarID then
			return unit
		end
		starsongCast.units[trackedCastBarID] = nil
		starsongCast.collector[trackedCastBarID] = nil
		starsongCast.alertedByCastBarID[trackedCastBarID] = nil
	end
	starsongCast.start = nil
	starsongCast.units = {}
	starsongCast.alerted = false
	return nil
end

local function clearStarsongCastEntry(castBarID, isCancelled)
	if not castBarID or not starsongCast.collector[castBarID] then return end
	local castStart = starsongCast.collector[castBarID]
	local wasAlerted = starsongCast.alertedByCastBarID[castBarID] or starsongCast.alerted
	starsongCast.collector[castBarID] = nil
	starsongCast.alertedByCastBarID[castBarID] = nil
	starsongCast.units[castBarID] = nil
	if starsongCast.start == castStart then
		if getActiveStarsongUnit() then
			return
		end
		mod:CancelCallback(STARSURGE_CHECK_CALLBACK_ID)
		if starsongCast.barText then
			mod:StopCastBar(starsongCast.barText)
			starsongCast.barText = nil
		end
		if isCancelled and wasAlerted then
			starsurgeRetrying = true
			prevStarsurgeAlert = 0
		end
		starsongCast.collector = {}
		starsongCast.alertedByCastBarID = {}
		starsongCast.units = {}
		starsongCast.start = nil
		starsongCast.alerted = false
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
	if tranquilityState.castBarText then
		mod:StopCastBar(tranquilityState.castBarText)
	end
	tranquilityState.channelStart = channelStartTime
	tranquilityState.castStart = nil
	local tranquilityText = tranquilityState.activeText or CL.count:format(mod:GetRename(1280634), tranquilityCount)
	mod:CastBar(1280634, castBarDuration, tranquilityText)
	tranquilityState.castBarText = tranquilityText
	mod:ScheduleCallback(1280634, endCallbackDelay, function() mod:TranquilityEnd(false, 10.5, false) end)
end

local function identifyUnknownBossCast(castTime, unit)
	if maveUnits[unit] then
		return 1280634
	end
	if sendarielUnits[unit] then
		return 1289129
	end
	local tranqRecent = not tranquilityState.prevWasFallback and tranquilityState.prevStart > 0 and castTime - tranquilityState.prevStart < 3.0
	local hurricaneRecent = not prevHurricaneWasFallback and prevHurricane > 0 and castTime - prevHurricane < 4.0
	local tranqExpected = not tranqRecent and (
		(tranquilityState.prevEnd == 0 and castTime - encounterStartTime >= 18.0 and castTime - encounterStartTime <= 23.0)
		or (tranquilityState.prevEnd > 0 and castTime - tranquilityState.prevEnd >= 19.0)
		or (tranquilityState.prevWasFallback and castTime - tranquilityState.prevEnd < 10.0)
	)
	local hurricaneExpected = not hurricaneRecent and (
		(prevHurricane == 0 and castTime - encounterStartTime >= 28.0 and castTime - encounterStartTime <= 35.0)
		or (prevHurricane > 0 and castTime - prevHurricane >= 46.5)
		or (prevHurricaneWasFallback and castTime - prevHurricane < 10.0)
	)
	if tranqExpected and not hurricaneExpected then
		maveUnits[unit] = true
		sendarielUnits[unit] = nil
		return 1280634
	elseif hurricaneExpected and not tranqExpected then
		sendarielUnits[unit] = true
		maveUnits[unit] = nil
		return 1289129
	end
	return nil
end

local function isValidPolledBoss(unit, wantMana)
	if not unit or not UnitCanAttack("player", unit) or mod:UnitLevel(unit) ~= -1 or UnitIsDead(unit) then
		return false
	end
	local powerType = UnitPowerType(unit)
	if not powerType then
		return false
	end
	if wantMana then
		return powerType == 0
	end
	return powerType ~= 0
end

local function pickPolledBossUnit(currentUnit, unitSet, wantMana)
	if isValidPolledBoss(currentUnit, wantMana) then
		return currentUnit, false
	end
	if currentUnit then
		unitSet[currentUnit] = nil
	end
	for scanUnit in next, unitSet do
		if isValidPolledBoss(scanUnit, wantMana) then
			return scanUnit, true
		end
		unitSet[scanUnit] = nil
	end
	return nil, true
end

local function assignPolledBossUnit(scanUnit, isMave)
	polledUnknownBoss.units[scanUnit] = nil
	polledUnknownBoss.castStart[scanUnit] = nil
	polledUnknownBoss.castBarID[scanUnit] = nil
	if isMave then
		maveUnits[scanUnit] = true
		sendarielUnits[scanUnit] = nil
		polledMave.units[scanUnit] = true
	else
		sendarielUnits[scanUnit] = true
		maveUnits[scanUnit] = nil
		polledSendariel.units[scanUnit] = true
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
	local targetUnit = RAID_UNIT_TO_TARGET[unit]
	if not targetUnit then return end

	maveUnits[targetUnit] = nil
	sendarielUnits[targetUnit] = nil
	polledStarsong.units[targetUnit] = nil
	polledMave.units[targetUnit] = nil
	polledSendariel.units[targetUnit] = nil
	polledUnknownBoss.units[targetUnit] = nil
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
				polledStarsong.units[targetUnit] = true
			elseif powerType then
				polledUnknownBoss.units[targetUnit] = true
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
				starsongCast.alertedByCastBarID[castBarID] = starsongCast.alerted
				starsongCast.units[castBarID] = unit
			elseif polledStarsong.castStart and now - polledStarsong.castStart < 4.5 then
				starsongCast.start = polledStarsong.castStart
				starsongCast.alerted = polledStarsong.castHandled
				starsongCast.units = { [castBarID] = unit }
				starsongCast.collector = { [castBarID] = starsongCast.start }
				starsongCast.alertedByCastBarID = { [castBarID] = starsongCast.alerted }
				polledStarsong.castStart = nil
				polledStarsong.castHandled = false
				if not starsongCast.alerted then
					local delay = math.max(0.05, 1.80 - (now - starsongCast.start))
					self:ScheduleCallback(STARSURGE_CHECK_CALLBACK_ID, delay, checkStarsurgeCastCallback)
				end
			end
			return
		end

		if starsongCast.start and now - starsongCast.start < 0.8 then
			starsongCast.collector[castBarID] = starsongCast.start
			starsongCast.alertedByCastBarID[castBarID] = starsongCast.alerted
			starsongCast.units[castBarID] = unit
			return
		end

		self:CancelCallback(STARSURGE_CHECK_CALLBACK_ID)
		starsongCast.start = now
		starsongCast.units = { [castBarID] = unit }
		starsongCast.alerted = false
		starsongCast.barText = nil
		starsongCast.collector = { [castBarID] = now }
		starsongCast.alertedByCastBarID = {}

		if polledStarsong.castStart and now - polledStarsong.castStart < 0.8 and polledStarsong.castHandled then
			starsongCast.alerted = true
			starsongCast.alertedByCastBarID[castBarID] = true
			polledStarsong.castStart = nil
			polledStarsong.castHandled = false
			return
		end
		polledStarsong.castStart = nil
		polledStarsong.castHandled = false

		if isStarsurgeImmediate(now) then
			starsongCast.alerted = true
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
	if not unit or starsongCast.alerted then return end
	starsongCast.alerted = true
	for trackedCastBarID in next, starsongCast.units do
		starsongCast.alertedByCastBarID[trackedCastBarID] = true
	end
	local elapsed = GetTime() - starsongCast.start
	self:StarsurgeCast(elapsed, unit)
end

function mod:CheckUnknownBossCast(castBarID, unit)
	local castStart = otherCastCollector[castBarID]
	if not castStart or otherCastSpellID[castBarID] then return end
	local _, _, _, _, _, _, _, _, _, currentCastBarID = UnitCastingInfo(unit)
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
		local wasAlerted = starsongCast.alertedByCastBarID[castBarID] or starsongCast.alerted
		local castDuration = now - castStart
		self:CancelCallback(STARSURGE_CHECK_CALLBACK_ID)
		if castDuration < 2.2 then
			if starsongCast.barText then
				self:StopCastBar(starsongCast.barText)
			end
			if wasAlerted then
				prevStarsurgeAlert = 0
				lastStarsurgeEnd = 0
				starsurgeRetrying = false
			end
		end
		starsongCast.collector = {}
		starsongCast.alertedByCastBarID = {}
		starsongCast.units = {}
		starsongCast.start = nil
		starsongCast.alerted = false
		starsongCast.barText = nil
		if castDuration >= 2.2 then
			self:StarsurgeLanded(unit, wasAlerted)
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
			local _, _, _, _, _, _, _, _, _, _, currentChannelCastBarID = UnitChannelInfo(trackedUnit)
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
		polledStarsong.castHandled = false
		if isValidPolledBoss(polledStarsong.unit, true) then
			local _, _, _, _, _, _, _, _, _, directCastBarID = UnitCastingInfo(polledStarsong.unit)
			polledStarsong.castBarID = directCastBarID
			polledStarsong.ignoredCastBarID = directCastBarID
		end
	else
		local nextUnit, swapped = pickPolledBossUnit(polledStarsong.unit, polledStarsong.units, true)
		polledStarsong.unit = nextUnit
		if swapped then
			if nextUnit then
				local _, _, _, _, _, _, _, _, _, newCastBarID = UnitCastingInfo(nextUnit)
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
				polledStarsong.castHandled = false
				polledStarsong.ignoredCastBarID = nil
			end
		end

		if polledStarsong.unit then
			local _, _, _, _, _, _, _, _, _, currentCastBarID = UnitCastingInfo(polledStarsong.unit)
			if currentCastBarID then
				if currentCastBarID ~= polledStarsong.ignoredCastBarID then
					if not polledStarsong.castStart then
						polledStarsong.castStart = now - 0.1
						polledStarsong.castBarID = currentCastBarID
						if isStarsurgeImmediate(polledStarsong.castStart) then
							polledStarsong.castHandled = true
							self:StarsurgeCast(0.1, polledStarsong.unit)
						end
					elseif currentCastBarID ~= polledStarsong.castBarID then
						polledStarsong.castBarID = currentCastBarID
					end
					if not polledStarsong.castHandled and now - polledStarsong.castStart >= 1.80 then
						polledStarsong.castHandled = true
						self:StarsurgeCast(now - polledStarsong.castStart, polledStarsong.unit)
					end
				end
			else
				polledStarsong.ignoredCastBarID = nil
				if polledStarsong.castStart then
					local castDuration = (now - 0.1) - polledStarsong.castStart
					local wasHandled = polledStarsong.castHandled
					polledStarsong.castStart = nil
					polledStarsong.castBarID = nil
					polledStarsong.castHandled = false
					if castDuration >= 2.7 then
						self:StarsurgeLanded(polledStarsong.unit, wasHandled)
					elseif wasHandled then
						if starsongCast.barText then
							self:StopCastBar(starsongCast.barText)
							starsongCast.barText = nil
						end
						prevStarsurgeAlert = 0
						if castDuration <= 1.85 then
							lastStarsurgeEnd = 0
							starsurgeRetrying = false
						else
							starsurgeRetrying = true
						end
					end
				end
			end
		end
	end

	local nextMaveUnit, maveSwapped = pickPolledBossUnit(polledMave.unit, polledMave.units, false)
	polledMave.unit = nextMaveUnit
	if maveSwapped then
		polledMave.castBarID = nil
		polledMave.tranqStart = nil
		polledMave.ignoredCastBarID = nil
		polledMave.channelCastBarID = nil
		polledMave.channelStart = nil
		polledMave.ignoredChannelCastBarID = nil
		if nextMaveUnit then
			local _, _, _, _, _, _, _, _, _, newCastBarID = UnitCastingInfo(nextMaveUnit)
			local _, _, _, _, _, _, _, _, _, _, newChannelCastBarID = UnitChannelInfo(nextMaveUnit)
			polledMave.castBarID = newCastBarID
			polledMave.ignoredCastBarID = newCastBarID
			polledMave.channelCastBarID = newChannelCastBarID
			polledMave.ignoredChannelCastBarID = newChannelCastBarID
		end
	end
	if polledMave.unit then
		local _, _, _, _, _, _, _, _, _, currentCastBarID = UnitCastingInfo(polledMave.unit)
		local _, _, _, _, _, _, _, _, _, _, currentChannelCastBarID = UnitChannelInfo(polledMave.unit)
		if (tranquilityState.castStart or tranquilityState.channelStart) and not polledMave.tranqStart and not polledMave.channelStart then
			polledMave.ignoredCastBarID = currentCastBarID
			polledMave.ignoredChannelCastBarID = currentChannelCastBarID
		elseif currentChannelCastBarID then
			polledMave.castBarID = nil
			polledMave.tranqStart = nil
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
						polledMave.tranqStart = now - 0.1
						self:TranquilityCast(0.1)
					end
				end
			else
				polledMave.ignoredCastBarID = nil
				polledMave.castBarID = nil
				if polledMave.tranqStart then
					polledMave.tranqStart = nil
					self:TranquilityEnd(false, 0.1, false)
				end
			end
		end
	end

	local nextSendarielUnit, sendarielSwapped = pickPolledBossUnit(polledSendariel.unit, polledSendariel.units, false)
	polledSendariel.unit = nextSendarielUnit
	if sendarielSwapped then
		polledSendariel.castBarID = nil
		polledSendariel.ignoredCastBarID = nil
		if nextSendarielUnit then
			local _, _, _, _, _, _, _, _, _, newCastBarID = UnitCastingInfo(nextSendarielUnit)
			polledSendariel.castBarID = newCastBarID
			polledSendariel.ignoredCastBarID = newCastBarID
		end
	end
	if polledSendariel.unit then
		local _, _, _, _, _, _, _, _, _, currentCastBarID = UnitCastingInfo(polledSendariel.unit)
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
		for scanUnit in next, polledUnknownBoss.units do
			if not isValidPolledBoss(scanUnit, false) then
				polledUnknownBoss.units[scanUnit] = nil
				polledUnknownBoss.castStart[scanUnit] = nil
				polledUnknownBoss.castBarID[scanUnit] = nil
			else
				local _, _, _, _, _, _, _, _, _, currentCastBarID = UnitCastingInfo(scanUnit)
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
								polledMave.tranqStart = now - 0.1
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
					local _, _, _, _, _, _, _, _, _, _, currentChannelCastBarID = UnitChannelInfo(scanUnit)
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

	if next(polledStarsong.units) or next(polledMave.units) or next(polledSendariel.units) or next(polledUnknownBoss.units) then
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
	local isResync = not isFallback and prevHurricaneWasFallback and prevHurricane > 0 and castTime - prevHurricane < 10
	if not isResync and prevHurricane > 0 and castTime - prevHurricane < 20 then return end
	prevHurricane = castTime
	prevHurricaneWasFallback = isFallback and true or false

	if isResync then
		local prevHurricaneText = CL.count:format(self:GetRename(1289129), hurricaneCount - 1)
		local remainingSeconds = 3 - offset
		if remainingSeconds > 0.3 then
			self:CastBar(1289129, remainingSeconds, prevHurricaneText)
		end
		local nextHurricaneText = CL.count:format(self:GetRename(1289129), hurricaneCount)
		self:StopBar(nextHurricaneText)
		self:Bar(1289129, {48.6 - offset, 48.6}, nextHurricaneText)
		self:ScheduleCallback(1289129, 51.1 - offset, function() self:Hurricane(2.5, true) end)
		return
	end

	local hurricaneText = CL.count:format(self:GetRename(1289129), hurricaneCount)
	self:StopBar(hurricaneText)
	self:Message(1289129, "orange", hurricaneText)
	local remainingSeconds = 3 - offset
	if remainingSeconds > 0.3 then
		self:CastBar(1289129, remainingSeconds, hurricaneText)
	end
	self:PlaySound(1289129, "alarm")
	hurricaneCount = hurricaneCount + 1
	local nextHurricaneText = CL.count:format(self:GetRename(1289129), hurricaneCount)
	self:Bar(1289129, 48.6 - offset, nextHurricaneText)
	self:ScheduleCallback(1289129, 51.1 - offset, function() self:Hurricane(2.5, true) end)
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
		self:CastBar(1280472, remainingSeconds, starsurgeText)
		starsongCast.barText = starsurgeText
	end
	self:PlaySound(1280472, "alert")
end

function mod:StarsurgeLanded(unit, wasAlerted)
	local now = GetTime()
	if prevStarsurgeLanded > 0 and now - prevStarsurgeLanded < 15 then return end
	prevStarsurgeLanded = now
	lastStarsurgeEnd = now
	starsurgeRetrying = false

	local starsurgeText = CL.count:format(self:GetRename(1280472), starsurgeCount)
	self:StopBar(starsurgeText)
	if not wasAlerted and (prevStarsurgeAlert == 0 or now - prevStarsurgeAlert >= 5) then
		prevStarsurgeAlert = now
		self:SecretTargetMessage(1280472, "red", unit, starsurgeText)
		self:PlaySound(1280472, "alert")
	end
	starsurgeCount = starsurgeCount + 1
	local nextStarsurgeText = CL.count:format(self:GetRename(1280472), starsurgeCount)
	self:CDBar(1280472, {20.0, nil, 10}, nextStarsurgeText)
end

function mod:ForceOfNature(offset)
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
	local nextForceOfNatureText = CL.count:format(self:GetRename(1281765), forceOfNatureCount)
	self:CDBar(1281765, {35.1 - offset, nil, 12}, nextForceOfNatureText)
	self:PlaySound(1281765, "info")
end

function mod:TranquilityCast(offset)
	offset = offset or 0
	local now = GetTime()
	local castTime = now - offset
	local isResync = tranquilityState.prevWasFallback and tranquilityState.prevEnd > 0 and castTime - tranquilityState.prevEnd < 10
	if not isResync and tranquilityState.prevStart > 0 and castTime - tranquilityState.prevStart < 15 then return end
	tranquilityState.prevStart = castTime
	tranquilityState.castStart = castTime

	local count = isResync and (tranquilityCount - 1) or tranquilityCount
	local tranquilityText = CL.count:format(self:GetRename(1280634), count)
	tranquilityState.activeText = tranquilityText
	self:StopBar(tranquilityText)
	self:Message(1280634, "red", tranquilityText)
	local remainingSeconds = 1.5 - offset
	if remainingSeconds > 0.2 then
		self:CastBar(1280634, remainingSeconds, tranquilityText)
		tranquilityState.castBarText = tranquilityText
	end
	self:PlaySound(1280634, "warning")
	self:ScheduleCallback(1280634, 2.0 - offset, function() self:TranquilityEnd(false, 0.5, false) end)
end

function mod:TranquilityEnd(interrupted, offset, isFallback)
	offset = offset or 0
	local now = GetTime()
	local endTime = now - offset
	self:CancelCallback(1280634)
	if tranquilityState.castBarText then
		self:StopCastBar(tranquilityState.castBarText)
		tranquilityState.castBarText = nil
	end
	tranquilityState.activeText = nil
	tranquilityState.castStart = nil
	tranquilityState.channelStart = nil
	tranquilityState.channelUnits = {}

	local isResync = not isFallback and tranquilityState.prevWasFallback and tranquilityState.prevEnd > 0 and endTime - tranquilityState.prevEnd < 10
	if not isResync and tranquilityState.prevEnd > 0 and endTime - tranquilityState.prevEnd < 15 then return end
	tranquilityState.prevEnd = endTime
	tranquilityState.prevWasFallback = isFallback and true or false

	if isResync then
		if interrupted then
			local prevTranquilityText = CL.count:format(self:GetRename(1280634), tranquilityCount - 1)
			local interruptedTranquilityText = CL.interrupted:format(prevTranquilityText)
			self:Message(1280634, "red", interruptedTranquilityText)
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
	if not isFallback and interrupted then
		local interruptedTranquilityText = CL.interrupted:format(tranquilityText)
		self:Message(1280634, "red", interruptedTranquilityText)
	end
	if isFallback then
		tranquilityState.prevStart = endTime - 1.0
	end
	tranquilityCount = tranquilityCount + 1
	local nextTranquilityText = CL.count:format(self:GetRename(1280634), tranquilityCount)
	local cd = isFallback and 20.5 or 20.0
	local nextDelay = math.max(0.5, cd - offset)
	self:CDBar(1280634, {nextDelay, cd, 10}, nextTranquilityText)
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
	self:Message(1289136, "cyan", direCatFormText)
	direCatFormCount = direCatFormCount + 1
	local nextDireBearFormText = CL.count:format(self:GetRename(1289137), direBearFormCount)
	self:Bar(1289137, 30.0 - offset, nextDireBearFormText)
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
	local ripText = CL.count:format(self:GetRename(1289141), ripCount)
	local tigersFuryText = CL.count:format(self:GetRename(1289238), tigersFuryCount)
	self:StopBar(ripText)
	self:StopBar(tigersFuryText)

	local direBearFormText = CL.count:format(self:GetRename(1289137), direBearFormCount)
	self:StopBar(direBearFormText)
	self:Message(1289137, "cyan", direBearFormText)
	direBearFormCount = direBearFormCount + 1
	local nextDireCatFormText = CL.count:format(self:GetRename(1289136), direCatFormCount)
	self:CDBar(1289136, 40.4 - offset, nextDireCatFormText)
	self:ScheduleCallback(1289136, 42.0 - offset, function() self:DireCatForm(1.6) end)
	self:ScheduleCallback(BAELIN_STUN_CALLBACK_ID, 30.6 - offset, function() self:BaelinStun(0.6) end)

	local roarText = CL.count:format(self:GetRename(1289145), empoweringRoarCount)
	self:StopBar(roarText)
	self:Bar(1289145, 25.8 - offset, roarText)
	self:ScheduleCallback(1289145, 25.8 - offset, function() self:EmpoweringRoar() end)

	self:PlaySound(1289137, "info")
end

function mod:BaelinStun(offset)
	offset = offset or 0
	local now = GetTime()
	if prevBaelinStun > 0 and now - prevBaelinStun < 20 then return end
	prevBaelinStun = now - offset
	baelinState = "human"
	self:CancelCallback(BAELIN_STUN_CALLBACK_ID)

	local nextCatText = CL.count:format(self:GetRename(1289136), direCatFormCount)
	self:StopBar(nextCatText)
	self:CDBar(1289136, 10.4 - offset, nextCatText)
	self:ScheduleCallback(1289136, 11.6 - offset, function() self:DireCatForm(1.2) end)
end

function mod:EmpoweringRoar()
	local now = GetTime()
	if prevEmpoweringRoar > 0 and now - prevEmpoweringRoar < 30 then return end
	prevEmpoweringRoar = now

	local empoweringRoarText = CL.count:format(self:GetRename(1289145), empoweringRoarCount)
	self:StopBar(empoweringRoarText)
	self:Message(1289145, "purple", empoweringRoarText)
	empoweringRoarCount = empoweringRoarCount + 1
	local nextEmpoweringRoarText = CL.count:format(self:GetRename(1289145), empoweringRoarCount)
	self:Bar(1289145, 70.4, nextEmpoweringRoarText)
	self:ScheduleCallback(1289145, 70.4, function() self:EmpoweringRoar() end)
	self:PlaySound(1289145, "long")
end

function mod:Rip()
	local ripText = CL.count:format(self:GetRename(1289141), ripCount)
	self:StopBar(ripText)
	self:Message(1289141, "purple", ripText)
	ripCount = ripCount + 1
	self:PlaySound(1289141, "alert")
end

function mod:TigersFury()
	local tigersFuryText = CL.count:format(self:GetRename(1289238), tigersFuryCount)
	self:StopBar(tigersFuryText)
	self:Message(1289238, "orange", tigersFuryText)
	tigersFuryCount = tigersFuryCount + 1
	self:PlaySound(1289238, "info")
end
