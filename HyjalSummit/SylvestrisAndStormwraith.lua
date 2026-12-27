--------------------------------------------------------------------------------
-- Module Declaration
--

local mod, CL = BigWigs:NewBoss("Sylvestris and Stormwraith", 2981)
if not mod then return end
mod:RegisterEnableMob(257638, 250071) -- Sylvestris Dusksong, Stormwraith
mod:SetEncounterID(3340)
mod:SetAllowWin(true)
mod:SetStage(1)

--------------------------------------------------------------------------------
-- Locals
--

local castCollector = {}
local castSpellIDs = {}
local activeCast = { start = nil, units = {}, spellID = nil }
local activeCastBarSpellID = nil
local chargedShotCount = 1
local ricochetCount = 1
local prevChargedShot = 0
local prevRicochet = 0
local prevChargedShotBeforeCast = nil
local activeChargedShotNextBarText = nil
local isRicochetTentative = false
local prevRicochetBeforeCast = nil
local activeRicochetNextBarText = nil
local registeredTargetUnits = {}
local stageStartTime = 0
local lastStageFlagTime = 0

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "Sylvestris and Stormwraith",
})
mod.displayName = L.bossName

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	["stages"] = {
		CL.percent:format(80, CL.stage:format(2)), CL.percent:format(60, CL.stage:format(3)),
		notes = {CL.messageSpecificHealth:format(80), CL.messageSpecificHealth:format(60)},
		original = false,
	}, -- Stages
	[1272771] = {CL.tank_hit, CL.cast:format(CL.tank_hit), notes = {CL.generalNote, CL.castTimerNote}, original = {1272771, CL.cast:format(mod:SpellName(1272771))}}, -- Charged Shot (Tank Hit)
	[1272758] = {1272758, CL.cast:format(mod:SpellName(1272758)), notes = {CL.generalNote, CL.castTimerNote}, original = false}, -- Ricochet
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1272606, soundOnApplied = "underyou", tip = CL.debuffUnderYouNote}, -- Rain of Arrows
	{1272962, soundOnApplied = "alert", mechanic = "snared"}, -- Storm Leap
	{1272973, soundOnApplied = "alert", dispel = "curse", note = CL.curse}, -- Ruination (Curse)
	{1272982, soundOnApplied = "warning", soundOnAppliedDose = "warning", dispel = "bleed", note = CL.tank_debuff}, -- Rupture (Tank Debuff)
})

function mod:GetOptions()
	return {
		"stages",
		{1272771, "TANK_HEALER", "CASTBAR"}, -- Charged Shot (Tank Hit)
		{1272758, "CASTBAR", "ME_ONLY_EMPHASIZE"}, -- Ricochet
	}
end

--------------------------------------------------------------------------------
-- Initialization
--

function mod:OnEncounterStart()
	castCollector = {}
	castSpellIDs = {}
	activeCast = { start = nil, units = {}, spellID = nil }
	activeCastBarSpellID = nil
	chargedShotCount = 1
	ricochetCount = 1
	prevChargedShot = 0
	prevRicochet = 0
	prevChargedShotBeforeCast = nil
	activeChargedShotNextBarText = nil
	isRicochetTentative = false
	prevRicochetBeforeCast = nil
	activeRicochetNextBarText = nil
	registeredTargetUnits = {}
	stageStartTime = GetTime()
	lastStageFlagTime = 0

	self:SetStage(1)

	self:CDBar(1272758, {8.1, nil, 10}, CL.count:format(self:GetRename(1272758), ricochetCount)) -- Ricochet
	self:CDBar(1272771, {10.4, nil, 10}, CL.count:format(self:GetRename(1272771), chargedShotCount)) -- Charged Shot

	self:RegisterEvent("UNIT_SPELLCAST_START")
	self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	self:RegisterEvent("UNIT_SPELLCAST_STOP")
	self:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED")
	self:RegisterEvent("UNIT_FLAGS")
	self:RegisterEvent("CHAT_MSG_MONSTER_YELL")
end

--------------------------------------------------------------------------------
-- Event Handlers
--

local function unregisterTargetUnitEvents()
	for trackedUnit in next, registeredTargetUnits do
		mod:UnregisterUnitEvent("UNIT_TARGET", trackedUnit)
		registeredTargetUnits[trackedUnit] = nil
	end
end

local function getActiveCastUnit()
	for trackedCastBarID, unit in next, activeCast.units do
		local currentCastBarID = mod:UnitCastBarID(unit)
		if currentCastBarID == trackedCastBarID then
			return unit
		else
			activeCast.units[trackedCastBarID] = nil
			castCollector[trackedCastBarID] = nil
			castSpellIDs[trackedCastBarID] = nil
		end
	end
end

local function clearCastEntry(castBarID)
	if not castBarID then return end
	local castStart = castCollector[castBarID]
	castCollector[castBarID] = nil
	castSpellIDs[castBarID] = nil
	activeCast.units[castBarID] = nil
	if castStart and activeCast.start == castStart then
		if getActiveCastUnit() then return end
		mod:CancelCallback(1272771)
		unregisterTargetUnitEvents()
		if activeCast.spellID == 1272771 and prevChargedShotBeforeCast then
			if activeChargedShotNextBarText then
				mod:StopBar(activeChargedShotNextBarText)
				activeChargedShotNextBarText = nil
			end
			prevChargedShot = prevChargedShotBeforeCast
			prevChargedShotBeforeCast = nil
			chargedShotCount = chargedShotCount - 1
		elseif isRicochetTentative and prevRicochetBeforeCast then
			if activeRicochetNextBarText then
				mod:StopBar(activeRicochetNextBarText)
				activeRicochetNextBarText = nil
			end
			prevRicochet = prevRicochetBeforeCast
			prevRicochetBeforeCast = nil
			ricochetCount = ricochetCount - 1
		end
		isRicochetTentative = false
		prevRicochetBeforeCast = nil
		activeRicochetNextBarText = nil
		castCollector = {}
		castSpellIDs = {}
		activeCast = { start = nil, units = {}, spellID = nil }
		if activeCastBarSpellID then
			mod:StopCastBar(activeCastBarSpellID, 2)
			activeCastBarSpellID = nil
		end
	end
end

function mod:UNIT_FLAGS(_, unit)
	if self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) or not UnitAffectingCombat(unit) or UnitIsDead(unit) then return end
	local now = GetTime()
	if now - stageStartTime < 20 then return end
	lastStageFlagTime = now
end

function mod:CHAT_MSG_MONSTER_YELL()
	local now = GetTime()
	if lastStageFlagTime > 0 and now - lastStageFlagTime < 1.0 then
		local transitionTime = lastStageFlagTime
		lastStageFlagTime = 0
		local stage = self:GetStage()
		if stage == 1 then
			self:Stage2(transitionTime)
		elseif stage == 2 then
			self:Stage3(false, transitionTime)
		end
	end
end

function mod:UNIT_SPELLCAST_START(_, unit, castGUID, _, castBarID)
	if not castBarID or castCollector[castBarID] or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

	local now = GetTime()
	if self:GetStage() == 2 and now - stageStartTime > 20 then
		self:Stage3(true)
	end

	if not castGUID then
		if activeCast.start and now - activeCast.start < 4.5 then
			castCollector[castBarID] = activeCast.start
			castSpellIDs[castBarID] = activeCast.spellID
			activeCast.units[castBarID] = unit
			if not activeCast.spellID and now - activeCast.start < 0.6 and not registeredTargetUnits[unit] then
				registeredTargetUnits[unit] = true
				self:RegisterUnitEvent("UNIT_TARGET", nil, unit)
			end
		end
		return
	end

	if activeCast.start then
		if now - activeCast.start < 0.8 then
			castCollector[castBarID] = activeCast.start
			castSpellIDs[castBarID] = activeCast.spellID
			activeCast.units[castBarID] = unit
			if not activeCast.spellID and now - activeCast.start < 0.6 and not registeredTargetUnits[unit] then
				registeredTargetUnits[unit] = true
				self:RegisterUnitEvent("UNIT_TARGET", nil, unit)
			end
			return
		elseif activeCast.spellID and ((prevChargedShot > 0 and now - prevChargedShot < 3.9) or (prevRicochet > 0 and now - prevRicochet < 1.9)) then
			return
		end
	end

	self:CancelCallback(1272771)
	unregisterTargetUnitEvents()
	castCollector = { [castBarID] = now }
	castSpellIDs = {}
	activeCast = { start = now, units = { [castBarID] = unit }, spellID = nil }
	activeCastBarSpellID = nil
	prevChargedShotBeforeCast = nil
	activeChargedShotNextBarText = nil
	isRicochetTentative = false
	prevRicochetBeforeCast = nil
	activeRicochetNextBarText = nil

	if (prevChargedShot > 0 and now - prevChargedShot < 13.8) or now - stageStartTime < 10.0 then
		castSpellIDs[castBarID] = 1272758
		activeCast.spellID = 1272758
		self:Ricochet(0, unit)
	elseif prevRicochet > 0 and now - prevRicochet < 7.9 then
		castSpellIDs[castBarID] = 1272771
		activeCast.spellID = 1272771
		self:ChargedShot(0, unit)
	else
		registeredTargetUnits[unit] = true
		self:RegisterUnitEvent("UNIT_TARGET", nil, unit)
		self:ScheduleCallback(1272771, 2.5, function() self:CheckChargedShot() end)
	end
end

function mod:UNIT_TARGET(_, unit)
	if not activeCast.start or activeCast.spellID then
		unregisterTargetUnitEvents()
		return
	end
	local now = GetTime()
	local elapsed = now - activeCast.start
	if elapsed >= 0.6 then
		unregisterTargetUnitEvents()
		return
	end
	local isMatchedCastUnit = false
	for trackedCastBarID, trackedUnit in next, activeCast.units do
		if trackedUnit == unit and self:UnitCastBarID(unit) == trackedCastBarID then
			isMatchedCastUnit = true
			break
		end
	end
	if not isMatchedCastUnit or not UnitExists(unit .. "target") then return end
	unregisterTargetUnitEvents()
	activeCast.spellID = 1272758
	for trackedCastBarID in next, activeCast.units do
		castSpellIDs[trackedCastBarID] = 1272758
	end
	isRicochetTentative = true
	self:Ricochet(elapsed, unit, true)
end

function mod:CheckChargedShot()
	unregisterTargetUnitEvents()
	if not activeCast.start or (activeCast.spellID and not isRicochetTentative) then return end
	local activeUnit = getActiveCastUnit()
	if not activeUnit then
		castCollector = {}
		castSpellIDs = {}
		activeCast = { start = nil, units = {}, spellID = nil }
		activeCastBarSpellID = nil
		isRicochetTentative = false
		prevRicochetBeforeCast = nil
		activeRicochetNextBarText = nil
		return
	end
	if isRicochetTentative then
		if activeCastBarSpellID == 1272758 then
			self:StopCastBar(1272758, 2)
			activeCastBarSpellID = nil
		end
		if activeRicochetNextBarText then
			self:StopBar(activeRicochetNextBarText)
			activeRicochetNextBarText = nil
		end
		if prevRicochetBeforeCast then
			prevRicochet = prevRicochetBeforeCast
			prevRicochetBeforeCast = nil
			ricochetCount = ricochetCount - 1
		end
		isRicochetTentative = false
	end
	activeCast.spellID = 1272771
	for trackedCastBarID in next, activeCast.units do
		castSpellIDs[trackedCastBarID] = 1272771
	end
	local elapsed = GetTime() - activeCast.start
	self:ChargedShot(elapsed, activeUnit)
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local castStart = castCollector[castBarID]
	local classifiedSpellID = castSpellIDs[castBarID]
	if activeCast.units[castBarID] or (castStart and activeCast.start == castStart) then
		self:CancelCallback(1272771)
		unregisterTargetUnitEvents()
		castCollector = {}
		castSpellIDs = {}
		activeCast = { start = nil, units = {}, spellID = nil }
		activeCastBarSpellID = nil
		prevChargedShotBeforeCast = nil
		activeChargedShotNextBarText = nil
		isRicochetTentative = false
		prevRicochetBeforeCast = nil
		activeRicochetNextBarText = nil
	else
		castCollector[castBarID] = nil
		castSpellIDs[castBarID] = nil
		activeCast.units[castBarID] = nil
	end

	if castStart and not classifiedSpellID then
		local castDuration = GetTime() - castStart
		if castDuration >= 3.2 then
			self:ChargedShot(castDuration, unit)
		elseif castDuration >= 1.5 and castDuration < 2.8 then
			self:Ricochet(castDuration, unit)
		end
	end
end

function mod:UNIT_SPELLCAST_STOP(_, _, _, _, castBarID)
	clearCastEntry(castBarID)
end

function mod:UNIT_SPELLCAST_INTERRUPTED(_, _, _, _, _, castBarID)
	clearCastEntry(castBarID)
end

function mod:Stage2(transitionTime)
	self:SetStage(2)
	stageStartTime = transitionTime or GetTime()
	self:CancelCallback(1272771)
	unregisterTargetUnitEvents()

	castCollector = {}
	castSpellIDs = {}
	activeCast = { start = nil, units = {}, spellID = nil }
	prevChargedShotBeforeCast = nil
	activeChargedShotNextBarText = nil
	isRicochetTentative = false
	prevRicochetBeforeCast = nil
	activeRicochetNextBarText = nil
	if activeCastBarSpellID then
		self:StopCastBar(activeCastBarSpellID, 2)
		activeCastBarSpellID = nil
	end

	self:StopBar(CL.count:format(self:GetRename(1272758), ricochetCount))
	self:StopBar(CL.count:format(self:GetRename(1272771), chargedShotCount))

	self:Message("stages", "cyan", self:GetRename("stages", 1), false)
	self:PlaySound("stages", "long")
end

function mod:Stage3(isFromCast, transitionTime)
	self:SetStage(3)
	local now = GetTime()
	stageStartTime = isFromCast and (now - 10.5) or transitionTime or now
	self:UnregisterEvent("UNIT_FLAGS")
	self:UnregisterEvent("CHAT_MSG_MONSTER_YELL")

	self:Message("stages", "cyan", self:GetRename("stages", 2), false)
	self:PlaySound("stages", "long")

	if not isFromCast then
		local stageElapsedSeconds = now - stageStartTime
		self:CDBar(1272758, {8.1 - stageElapsedSeconds, nil, 10}, CL.count:format(self:GetRename(1272758), ricochetCount)) -- Ricochet
		self:CDBar(1272771, {10.4 - stageElapsedSeconds, nil, 10}, CL.count:format(self:GetRename(1272771), chargedShotCount)) -- Charged Shot
	end
end

function mod:ChargedShot(elapsed, unit) -- Tank Hit
	elapsed = elapsed or 0
	local now = GetTime()
	if prevChargedShot > 0 and now - prevChargedShot < 12 then return end
	local savedPrevChargedShot = prevChargedShot
	prevChargedShot = now - elapsed

	local chargedShotText = CL.count:format(self:GetRename(1272771), chargedShotCount)
	self:StopBar(chargedShotText)
	self:SecretTargetMessage(1272771, "purple", unit, chargedShotText)
	chargedShotCount = chargedShotCount + 1
	local nextChargedShotText = CL.count:format(self:GetRename(1272771), chargedShotCount)
	self:CDBar(1272771, {14.1 - elapsed, nil, 10}, nextChargedShotText)
	local remainingCastSeconds = 4 - elapsed
	if remainingCastSeconds > 0.3 then
		prevChargedShotBeforeCast = savedPrevChargedShot
		activeCastBarSpellID = 1272771
		activeChargedShotNextBarText = nextChargedShotText
		self:CastBar(1272771, remainingCastSeconds, 2)
	end
	self:PlaySound(1272771, "warning")
end

function mod:Ricochet(elapsed, unit, isTentative)
	elapsed = elapsed or 0
	local now = GetTime()
	if prevRicochet > 0 and now - prevRicochet < 6 then return end
	local savedPrevRicochet = prevRicochet
	prevRicochet = now - elapsed

	local ricochetText = CL.count:format(self:GetRename(1272758), ricochetCount)
	self:StopBar(ricochetText)
	self:SecretTargetMessage(1272758, "red", unit, ricochetText)
	local remainingCastSeconds = 2 - elapsed
	if remainingCastSeconds > 0.3 then
		self:CastBar(1272758, remainingCastSeconds, 2)
		activeCastBarSpellID = 1272758
	end
	ricochetCount = ricochetCount + 1
	local nextRicochetText = CL.count:format(self:GetRename(1272758), ricochetCount)
	self:CDBar(1272758, {8.1 - elapsed, nil, 10}, nextRicochetText)
	if isTentative then
		prevRicochetBeforeCast = savedPrevRicochet
		activeRicochetNextBarText = nextRicochetText
	end
	self:PlaySound(1272758, "alert")
end
