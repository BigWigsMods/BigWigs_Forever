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
local starsongCastCollector = {}
local starsongCastHandled = {}
local starsongCastUnits = {}
local starsongCastStart = nil
local starsongCastAlerted = false
local starsongCastBarMsg = nil
local lastStarsurgeEnd = 0
local starsurgeRetrying = false
local prevStarsurgeLanded = 0
local prevStarsurgeAlert = 0
local maveUnits = {}
local sendarielUnits = {}
local otherCastCollector = {}
local otherCastHandled = {}
local tranquilityCastBarMsg = nil
local tranquilityCastStart = nil
local prevTranquilityStart = 0
local prevTranquilityEnd = 0
local prevTranquilityWasFallback = false
local prevHurricane = 0
local prevHurricaneWasFallback = false
local polledStarsongUnits = {}
local polledStarsongUnit = nil
local polledStarsongCastBarID = nil
local polledStarsongCastStart = nil
local polledStarsongCastHandled = false
local polledStarsongIgnoredCastBarID = nil
local polledMaveUnits = {}
local polledMaveUnit = nil
local polledMaveCastBarID = nil
local polledMaveTranqStart = nil
local polledMaveIgnoredCastBarID = nil
local polledSendarielUnits = {}
local polledSendarielUnit = nil
local polledSendarielCastBarID = nil
local polledSendarielIgnoredCastBarID = nil
local polledUnknownBossUnits = {}
local polledUnknownBossCastStart = {}
local polledUnknownBossCastBarID = {}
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
	polledStarsongUnits = {}
	polledUnknownBossUnits = {}
	local targetList, count = mod:GetTargetList()
	for i = 44, count do
		local scanUnit = targetList[i]
		if UnitCanAttack("player", scanUnit) and mod:UnitLevel(scanUnit) == -1 and not UnitIsDead(scanUnit) then
			local powerType = UnitPowerType(scanUnit)
			if powerType == 0 then
				polledStarsongUnits[scanUnit] = true
			elseif powerType then
				polledUnknownBossUnits[scanUnit] = true
			end
		end
	end
	if next(polledStarsongUnits) or next(polledUnknownBossUnits) then
		mod:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
	else
		mod:CancelCallback(RAID_TARGET_POLL_CALLBACK_ID)
	end
end

function mod:OnEncounterStart()
	encounterStartTime = GetTime()
	starsongCastCollector = {}
	starsongCastHandled = {}
	starsongCastUnits = {}
	starsongCastStart = nil
	starsongCastAlerted = false
	starsongCastBarMsg = nil
	lastStarsurgeEnd = 0
	starsurgeRetrying = false
	prevStarsurgeLanded = 0
	prevStarsurgeAlert = 0
	maveUnits = {}
	sendarielUnits = {}
	otherCastCollector = {}
	otherCastHandled = {}
	tranquilityCastBarMsg = nil
	tranquilityCastStart = nil
	prevTranquilityStart = 0
	prevTranquilityEnd = 0
	prevTranquilityWasFallback = false
	prevHurricane = 0
	prevHurricaneWasFallback = false
	polledStarsongUnits = {}
	polledStarsongUnit = nil
	polledStarsongCastBarID = nil
	polledStarsongCastStart = nil
	polledStarsongCastHandled = false
	polledStarsongIgnoredCastBarID = nil
	polledMaveUnits = {}
	polledMaveUnit = nil
	polledMaveCastBarID = nil
	polledMaveTranqStart = nil
	polledMaveIgnoredCastBarID = nil
	polledSendarielUnits = {}
	polledSendarielUnit = nil
	polledSendarielCastBarID = nil
	polledSendarielIgnoredCastBarID = nil
	polledUnknownBossUnits = {}
	polledUnknownBossCastStart = {}
	polledUnknownBossCastBarID = {}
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
	return starsurgeRetrying or (lastStarsurgeEnd > 0 and castTime - lastStarsurgeEnd >= 20.02)
end

local function getActiveStarsongUnit()
	for trackedCastBarID, unit in next, starsongCastUnits do
		local _, _, _, _, _, _, _, _, _, currentCastBarID = UnitCastingInfo(unit)
		if currentCastBarID == trackedCastBarID then
			return unit
		end
		starsongCastUnits[trackedCastBarID] = nil
		starsongCastCollector[trackedCastBarID] = nil
		starsongCastHandled[trackedCastBarID] = nil
	end
	starsongCastStart = nil
	starsongCastUnits = {}
	starsongCastAlerted = false
	return nil
end

local function clearStarsongCastEntry(castBarID, isCancelled)
	if not castBarID or not starsongCastCollector[castBarID] then return end
	local castStart = starsongCastCollector[castBarID]
	local wasAlerted = starsongCastHandled[castBarID] or starsongCastAlerted
	starsongCastCollector[castBarID] = nil
	starsongCastHandled[castBarID] = nil
	starsongCastUnits[castBarID] = nil
	if starsongCastStart == castStart then
		if getActiveStarsongUnit() then
			return
		end
		mod:CancelCallback(STARSURGE_CHECK_CALLBACK_ID)
		if starsongCastBarMsg then
			mod:StopCastBar(starsongCastBarMsg)
			starsongCastBarMsg = nil
		end
		if isCancelled and wasAlerted then
			starsurgeRetrying = true
			prevStarsurgeAlert = 0
		end
		starsongCastCollector = {}
		starsongCastHandled = {}
		starsongCastUnits = {}
		starsongCastStart = nil
		starsongCastAlerted = false
	end
end

local function clearOtherCastEntry(castBarID)
	if not castBarID then return end
	mod:CancelCallback(castBarID)
	otherCastCollector[castBarID] = nil
	otherCastHandled[castBarID] = nil
end

local function identifyUnknownBossCast(castTime, unit)
	if maveUnits[unit] then
		return 1280634
	end
	if sendarielUnits[unit] then
		return 1289129
	end
	local tranqRecent = not prevTranquilityWasFallback and prevTranquilityStart > 0 and castTime - prevTranquilityStart < 3.0
	local hurricaneRecent = not prevHurricaneWasFallback and prevHurricane > 0 and castTime - prevHurricane < 4.0
	local tranqExpected = not tranqRecent and (
		(prevTranquilityEnd == 0 and castTime - encounterStartTime >= 18.0 and castTime - encounterStartTime <= 23.0)
		or (prevTranquilityEnd > 0 and castTime - prevTranquilityEnd >= 19.0)
		or (prevTranquilityWasFallback and castTime - prevTranquilityEnd < 10.0)
	)
	local hurricaneExpected = not hurricaneRecent and (
		(prevHurricane == 0 and castTime - encounterStartTime >= 28.0 and castTime - encounterStartTime <= 35.0)
		or (prevHurricane > 0 and castTime - prevHurricane >= 32.0)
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
	polledUnknownBossUnits[scanUnit] = nil
	polledUnknownBossCastStart[scanUnit] = nil
	polledUnknownBossCastBarID[scanUnit] = nil
	if isMave then
		maveUnits[scanUnit] = true
		sendarielUnits[scanUnit] = nil
		polledMaveUnits[scanUnit] = true
	else
		sendarielUnits[scanUnit] = true
		maveUnits[scanUnit] = nil
		polledSendarielUnits[scanUnit] = true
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
	polledStarsongUnits[targetUnit] = nil
	polledMaveUnits[targetUnit] = nil
	polledSendarielUnits[targetUnit] = nil
	polledUnknownBossUnits[targetUnit] = nil
	polledUnknownBossCastStart[targetUnit] = nil
	polledUnknownBossCastBarID[targetUnit] = nil
	if polledStarsongUnit == targetUnit then
		polledStarsongUnit = nil
	end
	if polledMaveUnit == targetUnit then
		polledMaveUnit = nil
	end
	if polledSendarielUnit == targetUnit then
		polledSendarielUnit = nil
	end

	if UnitCanAttack("player", targetUnit) then
		local level = self:UnitLevel(targetUnit)
		if level == -1 and not UnitIsDead(targetUnit) then
			local powerType = UnitPowerType(targetUnit)
			if powerType == 0 then
				polledStarsongUnits[targetUnit] = true
			elseif powerType then
				polledUnknownBossUnits[targetUnit] = true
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
		if starsongCastCollector[castBarID] then return end
		if not castGUID then
			if starsongCastStart and now - starsongCastStart < 4.5 then
				starsongCastCollector[castBarID] = starsongCastStart
				starsongCastHandled[castBarID] = starsongCastAlerted
				starsongCastUnits[castBarID] = unit
			elseif polledStarsongCastStart and now - polledStarsongCastStart < 4.5 then
				starsongCastStart = polledStarsongCastStart
				starsongCastAlerted = polledStarsongCastHandled
				starsongCastUnits = { [castBarID] = unit }
				starsongCastCollector = { [castBarID] = starsongCastStart }
				starsongCastHandled = { [castBarID] = starsongCastAlerted }
				polledStarsongCastStart = nil
				polledStarsongCastHandled = false
				if not starsongCastAlerted then
					local delay = math.max(0.05, 1.80 - (now - starsongCastStart))
					self:ScheduleCallback(STARSURGE_CHECK_CALLBACK_ID, delay, checkStarsurgeCastCallback)
				end
			end
			return
		end

		if starsongCastStart and now - starsongCastStart < 0.8 then
			starsongCastCollector[castBarID] = starsongCastStart
			starsongCastHandled[castBarID] = starsongCastAlerted
			starsongCastUnits[castBarID] = unit
			return
		end

		self:CancelCallback(STARSURGE_CHECK_CALLBACK_ID)
		starsongCastStart = now
		starsongCastUnits = { [castBarID] = unit }
		starsongCastAlerted = false
		starsongCastBarMsg = nil
		starsongCastCollector = { [castBarID] = now }
		starsongCastHandled = {}

		if polledStarsongCastStart and now - polledStarsongCastStart < 0.8 and polledStarsongCastHandled then
			starsongCastAlerted = true
			starsongCastHandled[castBarID] = true
			polledStarsongCastStart = nil
			polledStarsongCastHandled = false
			return
		end
		polledStarsongCastStart = nil
		polledStarsongCastHandled = false

		if isStarsurgeImmediate(now) then
			starsongCastAlerted = true
			starsongCastHandled[castBarID] = true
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
				otherCastHandled[castBarID] = true
			end
			return
		end
		if not castGUID then return end

		otherCastCollector[castBarID] = now
		local spellID = identifyUnknownBossCast(now, unit)
		if spellID == 1280634 then
			otherCastHandled[castBarID] = 1280634
			self:TranquilityCast(0)
		elseif spellID == 1289129 then
			otherCastHandled[castBarID] = 1289129
			self:Hurricane(0)
		else
			self:ScheduleCallback(castBarID, 1.65, function() self:CheckUnknownBossCast(castBarID, unit) end)
		end
	end
end

function mod:CheckStarsurgeCast()
	local unit = getActiveStarsongUnit()
	if not unit or starsongCastAlerted then return end
	starsongCastAlerted = true
	for trackedCastBarID in next, starsongCastUnits do
		starsongCastHandled[trackedCastBarID] = true
	end
	local elapsed = GetTime() - starsongCastStart
	self:StarsurgeCast(elapsed, unit)
end

function mod:CheckUnknownBossCast(castBarID, unit)
	local castStart = otherCastCollector[castBarID]
	if not castStart or otherCastHandled[castBarID] then return end
	local _, _, _, _, _, _, _, _, _, currentCastBarID = UnitCastingInfo(unit)
	if currentCastBarID ~= castBarID then
		clearOtherCastEntry(castBarID)
		return
	end
	sendarielUnits[unit] = true
	maveUnits[unit] = nil
	otherCastHandled[castBarID] = 1289129
	local elapsed = GetTime() - castStart
	self:Hurricane(elapsed)
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	if starsongCastCollector[castBarID] then
		local now = GetTime()
		local castStart = starsongCastCollector[castBarID]
		local wasAlerted = starsongCastHandled[castBarID] or starsongCastAlerted
		local castDuration = now - castStart
		self:CancelCallback(STARSURGE_CHECK_CALLBACK_ID)
		if castDuration < 2.2 then
			if starsongCastBarMsg then
				self:StopCastBar(starsongCastBarMsg)
			end
			if wasAlerted then
				prevStarsurgeAlert = 0
			end
		end
		starsongCastCollector = {}
		starsongCastHandled = {}
		starsongCastUnits = {}
		starsongCastStart = nil
		starsongCastAlerted = false
		starsongCastBarMsg = nil
		if castDuration >= 2.2 then
			self:StarsurgeLanded(unit, wasAlerted)
		end
		return
	end

	local castStart = otherCastCollector[castBarID]
	if not castStart then return end
	local handled = otherCastHandled[castBarID]
	clearOtherCastEntry(castBarID)
	if handled == 1280634 then
		self:TranquilityEnd(false, 0, false)
	elseif handled == nil then
		local castDuration = GetTime() - castStart
		if castDuration >= 1.2 and castDuration < 1.8 then
			maveUnits[unit] = true
			sendarielUnits[unit] = nil
			self:TranquilityEnd(false, 0, false)
		elseif castDuration >= 2.2 then
			sendarielUnits[unit] = true
			maveUnits[unit] = nil
			self:Hurricane(castDuration)
		end
	end
end

function mod:UNIT_SPELLCAST_STOP(_, _, _, _, castBarID)
	if starsongCastCollector[castBarID] then
		clearStarsongCastEntry(castBarID, true)
	elseif otherCastCollector[castBarID] then
		clearOtherCastEntry(castBarID)
	end
end

function mod:UNIT_SPELLCAST_INTERRUPTED(_, unit, _, _, interruptedBy, castBarID)
	if starsongCastCollector[castBarID] then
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

function mod:PollRaidTargets()
	local now = GetTime()
	if starsongCastStart and getActiveStarsongUnit() then
		polledStarsongCastStart = nil
		polledStarsongCastHandled = false
		if isValidPolledBoss(polledStarsongUnit, true) then
			local _, _, _, _, _, _, _, _, _, nativeCastBarID = UnitCastingInfo(polledStarsongUnit)
			polledStarsongCastBarID = nativeCastBarID
			polledStarsongIgnoredCastBarID = nativeCastBarID
		end
	else
		local nextUnit, swapped = pickPolledBossUnit(polledStarsongUnit, polledStarsongUnits, true)
		polledStarsongUnit = nextUnit
		if swapped then
			if nextUnit then
				local _, _, _, _, _, _, _, _, _, newCastBarID = UnitCastingInfo(nextUnit)
				if polledStarsongCastStart then
					if newCastBarID then
						polledStarsongCastBarID = newCastBarID
					end
				else
					polledStarsongCastBarID = newCastBarID
					polledStarsongIgnoredCastBarID = newCastBarID
				end
			else
				polledStarsongCastBarID = nil
				polledStarsongCastStart = nil
				polledStarsongCastHandled = false
				polledStarsongIgnoredCastBarID = nil
			end
		end

		if polledStarsongUnit then
			local _, _, _, _, _, _, _, _, _, currentCastBarID = UnitCastingInfo(polledStarsongUnit)
			if currentCastBarID then
				if currentCastBarID ~= polledStarsongIgnoredCastBarID then
					if not polledStarsongCastStart then
						polledStarsongCastStart = now - 0.1
						polledStarsongCastBarID = currentCastBarID
						if isStarsurgeImmediate(polledStarsongCastStart) then
							polledStarsongCastHandled = true
							self:StarsurgeCast(0.1, polledStarsongUnit)
						end
					elseif currentCastBarID ~= polledStarsongCastBarID then
						polledStarsongCastBarID = currentCastBarID
					end
					if not polledStarsongCastHandled and now - polledStarsongCastStart >= 1.80 then
						polledStarsongCastHandled = true
						self:StarsurgeCast(now - polledStarsongCastStart, polledStarsongUnit)
					end
				end
			else
				polledStarsongIgnoredCastBarID = nil
				if polledStarsongCastStart then
					local castDuration = (now - 0.1) - polledStarsongCastStart
					local wasHandled = polledStarsongCastHandled
					polledStarsongCastStart = nil
					polledStarsongCastBarID = nil
					polledStarsongCastHandled = false
					if castDuration >= 2.7 then
						self:StarsurgeLanded(polledStarsongUnit, wasHandled)
					elseif wasHandled then
						if starsongCastBarMsg then
							self:StopCastBar(starsongCastBarMsg)
							starsongCastBarMsg = nil
						end
						starsurgeRetrying = true
						prevStarsurgeAlert = 0
					end
				end
			end
		end
	end

	local nextMaveUnit, maveSwapped = pickPolledBossUnit(polledMaveUnit, polledMaveUnits, false)
	polledMaveUnit = nextMaveUnit
	if maveSwapped then
		polledMaveCastBarID = nil
		polledMaveTranqStart = nil
		polledMaveIgnoredCastBarID = nil
		if nextMaveUnit then
			local _, _, _, _, _, _, _, _, _, newCastBarID = UnitCastingInfo(nextMaveUnit)
			polledMaveCastBarID = newCastBarID
			polledMaveIgnoredCastBarID = newCastBarID
		end
	end
	if polledMaveUnit then
		local _, _, _, _, _, _, _, _, _, currentCastBarID = UnitCastingInfo(polledMaveUnit)
		if tranquilityCastStart and not polledMaveTranqStart then
			polledMaveIgnoredCastBarID = currentCastBarID
		elseif currentCastBarID then
			if currentCastBarID ~= polledMaveIgnoredCastBarID and currentCastBarID ~= polledMaveCastBarID then
				polledMaveCastBarID = currentCastBarID
				if UnitSpellTargetName(polledMaveUnit) == nil then
					polledMaveTranqStart = now - 0.1
					self:TranquilityCast(0.1)
				end
			end
		else
			polledMaveIgnoredCastBarID = nil
			polledMaveCastBarID = nil
			if polledMaveTranqStart then
				polledMaveTranqStart = nil
				self:TranquilityEnd(false, 0.1, false)
			end
		end
	end

	local nextSendarielUnit, sendarielSwapped = pickPolledBossUnit(polledSendarielUnit, polledSendarielUnits, false)
	polledSendarielUnit = nextSendarielUnit
	if sendarielSwapped then
		polledSendarielCastBarID = nil
		polledSendarielIgnoredCastBarID = nil
		if nextSendarielUnit then
			local _, _, _, _, _, _, _, _, _, newCastBarID = UnitCastingInfo(nextSendarielUnit)
			polledSendarielCastBarID = newCastBarID
			polledSendarielIgnoredCastBarID = newCastBarID
		end
	end
	if polledSendarielUnit then
		local _, _, _, _, _, _, _, _, _, currentCastBarID = UnitCastingInfo(polledSendarielUnit)
		if currentCastBarID then
			if currentCastBarID ~= polledSendarielIgnoredCastBarID and currentCastBarID ~= polledSendarielCastBarID then
				polledSendarielCastBarID = currentCastBarID
				if UnitSpellTargetName(polledSendarielUnit) == nil then
					self:Hurricane(0.1)
				end
			end
		else
			polledSendarielIgnoredCastBarID = nil
			polledSendarielCastBarID = nil
		end
	end

	if not polledMaveUnit or not polledSendarielUnit then
		for scanUnit in next, polledUnknownBossUnits do
			if not isValidPolledBoss(scanUnit, false) then
				polledUnknownBossUnits[scanUnit] = nil
				polledUnknownBossCastStart[scanUnit] = nil
				polledUnknownBossCastBarID[scanUnit] = nil
			else
				local _, _, _, _, _, _, _, _, _, currentCastBarID = UnitCastingInfo(scanUnit)
				if currentCastBarID then
					if UnitSpellTargetName(scanUnit) ~= nil then
						assignPolledBossUnit(scanUnit, true)
						if not polledMaveUnit then
							polledMaveUnit = scanUnit
							polledMaveCastBarID = currentCastBarID
						end
					elseif polledUnknownBossCastBarID[scanUnit] ~= currentCastBarID then
						polledUnknownBossCastBarID[scanUnit] = currentCastBarID
						polledUnknownBossCastStart[scanUnit] = now - 0.1
						local spellID = identifyUnknownBossCast(now - 0.1, scanUnit)
						if spellID == 1280634 then
							assignPolledBossUnit(scanUnit, true)
							if not polledMaveUnit then
								polledMaveUnit = scanUnit
								polledMaveCastBarID = currentCastBarID
								polledMaveTranqStart = now - 0.1
							end
							self:TranquilityCast(0.1)
						elseif spellID == 1289129 then
							assignPolledBossUnit(scanUnit, false)
							if not polledSendarielUnit then
								polledSendarielUnit = scanUnit
								polledSendarielCastBarID = currentCastBarID
							end
							self:Hurricane(0.1)
						end
					elseif polledUnknownBossCastStart[scanUnit] and now - polledUnknownBossCastStart[scanUnit] >= 1.65 then
						local elapsed = now - polledUnknownBossCastStart[scanUnit]
						assignPolledBossUnit(scanUnit, false)
						if not polledSendarielUnit then
							polledSendarielUnit = scanUnit
							polledSendarielCastBarID = currentCastBarID
						end
						self:Hurricane(elapsed)
					end
				else
					local prevStart = polledUnknownBossCastStart[scanUnit]
					polledUnknownBossCastStart[scanUnit] = nil
					polledUnknownBossCastBarID[scanUnit] = nil
					if prevStart then
						local castDuration = (now - 0.1) - prevStart
						if castDuration >= 1.1 and castDuration < 1.8 then
							assignPolledBossUnit(scanUnit, true)
							if not polledMaveUnit then
								polledMaveUnit = scanUnit
							end
							self:TranquilityEnd(false, 0.1, false)
						elseif castDuration >= 2.2 then
							assignPolledBossUnit(scanUnit, false)
							if not polledSendarielUnit then
								polledSendarielUnit = scanUnit
							end
							self:Hurricane(now - prevStart)
						end
					end
				end
			end
		end
	end

	if next(polledStarsongUnits) or next(polledMaveUnits) or next(polledSendarielUnits) or next(polledUnknownBossUnits) then
		self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
	end
end

function mod:UNIT_MODEL_CHANGED(_, unit)
	if self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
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
			if treantSpawnCount >= 3 and (prevForceOfNature == 0 or now - prevForceOfNature > 22) then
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

	local rename = self:GetRename(1289129)
	if isResync then
		local prevMsg = CL.count:format(rename, hurricaneCount - 1)
		local remaining = 3 - offset
		if remaining > 0.3 then
			self:CastBar(1289129, remaining, prevMsg)
		end
		local nextText = CL.count:format(rename, hurricaneCount)
		self:StopBar(nextText)
		self:Bar(1289129, 34.0 - offset, nextText)
		self:ScheduleCallback(1289129, 36.5 - offset, function() self:Hurricane(2.5, true) end)
		return
	end

	local msg = CL.count:format(rename, hurricaneCount)
	self:StopBar(msg)
	self:Message(1289129, "orange", msg)
	local remaining = 3 - offset
	if remaining > 0.3 then
		self:CastBar(1289129, remaining, msg)
	end
	self:PlaySound(1289129, "alarm")
	hurricaneCount = hurricaneCount + 1
	local nextText = CL.count:format(rename, hurricaneCount)
	self:Bar(1289129, 34.0 - offset, nextText)
	self:ScheduleCallback(1289129, 36.5 - offset, function() self:Hurricane(2.5, true) end)
end

function mod:StarsurgeCast(elapsed, unit)
	elapsed = elapsed or 0
	local now = GetTime()
	if prevStarsurgeAlert > 0 and now - prevStarsurgeAlert < 2.5 then return end
	prevStarsurgeAlert = now - elapsed

	local rename = self:GetRename(1280472)
	local msg = CL.count:format(rename, starsurgeCount)
	self:StopBar(msg)
	self:SecretTargetMessage(1280472, "red", unit, msg)
	local remaining = 3 - elapsed
	if remaining > 0.3 then
		self:CastBar(1280472, remaining, msg)
		starsongCastBarMsg = msg
	end
	self:PlaySound(1280472, "alert")
end

function mod:StarsurgeLanded(unit, wasAlerted)
	local now = GetTime()
	if prevStarsurgeLanded > 0 and now - prevStarsurgeLanded < 15 then return end
	prevStarsurgeLanded = now
	lastStarsurgeEnd = now
	starsurgeRetrying = false

	local rename = self:GetRename(1280472)
	local msg = CL.count:format(rename, starsurgeCount)
	self:StopBar(msg)
	if not wasAlerted and (prevStarsurgeAlert == 0 or now - prevStarsurgeAlert >= 5) then
		prevStarsurgeAlert = now
		self:SecretTargetMessage(1280472, "red", unit, msg)
		self:PlaySound(1280472, "alert")
	end
	starsurgeCount = starsurgeCount + 1
	local nextText = CL.count:format(rename, starsurgeCount)
	self:CDBar(1280472, {20.0, nil, 10}, nextText)
end

function mod:ForceOfNature(offset)
	offset = offset or 0
	local now = GetTime()
	if prevForceOfNature > 0 and now - prevForceOfNature < 22 then return end
	prevForceOfNature = now - offset
	treantSpawnCount = 0
	prevTreantSpawnTime = 0

	local rename = self:GetRename(1281765)
	local msg = CL.count:format(rename, forceOfNatureCount)
	self:StopBar(msg)
	self:Message(1281765, "yellow", msg)
	forceOfNatureCount = forceOfNatureCount + 1
	local nextText = CL.count:format(rename, forceOfNatureCount)
	self:CDBar(1281765, {25.5 - offset, nil, 12}, nextText)
	self:PlaySound(1281765, "info")
end

function mod:TranquilityCast(offset)
	offset = offset or 0
	local now = GetTime()
	local castTime = now - offset
	local isResync = prevTranquilityWasFallback and prevTranquilityEnd > 0 and castTime - prevTranquilityEnd < 10
	if not isResync and prevTranquilityStart > 0 and castTime - prevTranquilityStart < 15 then return end
	prevTranquilityStart = castTime
	tranquilityCastStart = castTime

	local rename = self:GetRename(1280634)
	local count = isResync and (tranquilityCount - 1) or tranquilityCount
	local msg = CL.count:format(rename, count)
	self:StopBar(msg)
	self:Message(1280634, "red", msg)
	local remaining = 1.5 - offset
	if remaining > 0.2 then
		self:CastBar(1280634, remaining, msg)
		tranquilityCastBarMsg = msg
	end
	self:PlaySound(1280634, "warning")
	self:ScheduleCallback(1280634, 2.0 - offset, function() self:TranquilityEnd(false, 0.5, false) end)
end

function mod:TranquilityEnd(interrupted, offset, isFallback)
	offset = offset or 0
	local now = GetTime()
	local endTime = now - offset
	if tranquilityCastBarMsg then
		self:StopCastBar(tranquilityCastBarMsg)
		tranquilityCastBarMsg = nil
	end
	tranquilityCastStart = nil

	local isResync = not isFallback and prevTranquilityWasFallback and prevTranquilityEnd > 0 and endTime - prevTranquilityEnd < 10
	if not isResync and prevTranquilityEnd > 0 and endTime - prevTranquilityEnd < 15 then return end
	prevTranquilityEnd = endTime
	prevTranquilityWasFallback = isFallback and true or false

	local rename = self:GetRename(1280634)
	if isResync then
		if interrupted then
			local prevMsg = CL.count:format(rename, tranquilityCount - 1)
			local interruptedMsg = CL.interrupted:format(prevMsg)
			self:Message(1280634, "red", interruptedMsg)
		end
		local nextText = CL.count:format(rename, tranquilityCount)
		self:StopBar(nextText)
		self:CDBar(1280634, {20.0 - offset, nil, 10}, nextText)
		self:ScheduleCallback(1280634, 24.5 - offset, function() self:TranquilityEnd(false, 2.7, true) end)
		return
	end

	local msg = CL.count:format(rename, tranquilityCount)
	self:StopBar(msg)
	if not isFallback and interrupted then
		local interruptedMsg = CL.interrupted:format(msg)
		self:Message(1280634, "red", interruptedMsg)
	end
	if isFallback then
		prevTranquilityStart = endTime - 1.0
	end
	tranquilityCount = tranquilityCount + 1
	local nextText = CL.count:format(rename, tranquilityCount)
	local cd = isFallback and 20.5 or 20.0
	self:CDBar(1280634, {cd - offset, nil, 10}, nextText)
	self:ScheduleCallback(1280634, 24.5 - offset, function() self:TranquilityEnd(false, 2.7, true) end)
end

function mod:DireCatForm(offset)
	offset = offset or 0
	local now = GetTime()
	if prevDireCatForm > 0 and now - prevDireCatForm < 20 then return end
	prevDireCatForm = now - offset
	baelinState = "cat"
	self:CancelCallback(1289136)
	self:CancelCallback(BAELIN_STUN_CALLBACK_ID)

	local catRename = self:GetRename(1289136)
	local msg = CL.count:format(catRename, direCatFormCount)
	self:StopBar(msg)
	self:Message(1289136, "cyan", msg)
	direCatFormCount = direCatFormCount + 1
	local bearRename = self:GetRename(1289137)
	local nextBearText = CL.count:format(bearRename, direBearFormCount)
	self:Bar(1289137, 30.0 - offset, nextBearText)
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

	local bearRename = self:GetRename(1289137)
	local msg = CL.count:format(bearRename, direBearFormCount)
	self:StopBar(msg)
	self:Message(1289137, "cyan", msg)
	direBearFormCount = direBearFormCount + 1
	local catRename = self:GetRename(1289136)
	local nextCatText = CL.count:format(catRename, direCatFormCount)
	self:CDBar(1289136, 40.4 - offset, nextCatText)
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

	local rename = self:GetRename(1289145)
	local msg = CL.count:format(rename, empoweringRoarCount)
	self:StopBar(msg)
	self:Message(1289145, "purple", msg)
	empoweringRoarCount = empoweringRoarCount + 1
	local nextText = CL.count:format(rename, empoweringRoarCount)
	self:Bar(1289145, 70.4, nextText)
	self:ScheduleCallback(1289145, 70.4, function() self:EmpoweringRoar() end)
	self:PlaySound(1289145, "long")
end

function mod:Rip()
	local msg = CL.count:format(self:GetRename(1289141), ripCount)
	self:StopBar(msg)
	self:Message(1289141, "purple", msg)
	ripCount = ripCount + 1
	self:PlaySound(1289141, "alert")
end

function mod:TigersFury()
	local msg = CL.count:format(self:GetRename(1289238), tigersFuryCount)
	self:StopBar(msg)
	self:Message(1289238, "orange", msg)
	tigersFuryCount = tigersFuryCount + 1
	self:PlaySound(1289238, "info")
end
