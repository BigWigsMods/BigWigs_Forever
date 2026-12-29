--------------------------------------------------------------------------------
-- Module Declaration
--

local mod, CL = BigWigs:NewBoss("Amethrax", 3052)
if not mod then return end
mod:RegisterEnableMob(259907) -- Amethrax
mod:SetEncounterID(3484)
mod:SetAllowWin(true)
mod:SetStage(1)

--------------------------------------------------------------------------------
-- Locals
--

local TRANSITION_CALLBACK_ID = 1

local castCollector = {}
local castSpellIDs = {}
local activeCast = {
	start = nil,
	units = {},
	spellID = nil,
}
local activeCastBarSpellID = nil
local registeredTargetUnits = {}
local stageStartTime = 0
local pullTime = 0
local geodePulseCount = 1
local crystalBreakerCount = 1
local prevGeodePulse = 0
local prevCrystalBreaker = 0
local prevAmethystAttunement = 0
local prevAmethystExpulsion = 0

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "Amethrax",
})
mod.displayName = L.bossName

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	[1305867] = {CL.raid_damage, CL.cast:format(CL.raid_damage), notes = {CL.generalNote, CL.castTimerNote}, original = {1305867, CL.cast:format(mod:SpellName(1305867))}}, -- Geode Pulse (Raid Damage)
	[1304518] = {CL.stage:format(2), CL.cast:format(CL.stage:format(2)), notes = {CL.generalNote, CL.castTimerNote}, original = {1304518, CL.cast:format(mod:SpellName(1304518))}}, -- Amethyst Attunement (Stage 2)
	[1322304] = {CL.tank_frontal, CL.cast:format(CL.tank_frontal), notes = {CL.generalNote, CL.castTimerNote}, original = {1322304, CL.cast:format(mod:SpellName(1322304))}}, -- Crystal Breaker (Tank Frontal)
	[1305127] = {CL.stage:format(1), CL.cast:format(CL.stage:format(1)), notes = {CL.generalNote, CL.castTimerNote}, original = {1305127, CL.cast:format(mod:SpellName(1305127))}}, -- Amethyst Expulsion (Stage 1)
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1305867, soundOnApplied = "none", tip = CL.debuffDotAfterCastNote:format(mod:SpellName(1305867))}, -- Geode Pulse
	{1306262, soundOnApplied = "underyou", note = CL.pools, tip = CL.debuffUnderYouNote}, -- Unstable Amethyst (Pools)
	{1303673, soundOnApplied = "warning", soundOnAppliedDose = "warning", note = CL.tank_debuff, tip = CL.debuffHitByCastNote:format(mod:SpellName(1322304)), isPlayerSource = true}, -- Jagged Wounds (Tank Debuff)
})

function mod:GetOptions()
	return {
		-- Stage 1
		{1305867, "CASTBAR"}, -- Geode Pulse (Raid Damage)
		{1304518, "CASTBAR"}, -- Amethyst Attunement (Stage 2)
		-- Stage 2
		{1322304, "CASTBAR"}, -- Crystal Breaker (Tank Frontal)
		{1305127, "CASTBAR"}, -- Amethyst Expulsion (Stage 1)
	}, {
		[1305867] = CL.stage:format(1),
		[1322304] = CL.stage:format(2),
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
	registeredTargetUnits = {}
	geodePulseCount = 1
	crystalBreakerCount = 1
	prevGeodePulse = 0
	prevCrystalBreaker = 0
	prevAmethystAttunement = 0
	prevAmethystExpulsion = 0

	stageStartTime = GetTime()
	pullTime = stageStartTime
	self:SetStage(1)

	self:CDBar(1305867, 5.0, CL.count:format(self:GetRename(1305867), geodePulseCount)) -- Geode Pulse
	self:CDBar(1304518, 30.0, self:GetRename(1304518)) -- Amethyst Attunement

	self:RegisterEvent("UNIT_SPELLCAST_START")
	self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	self:RegisterEvent("UNIT_SPELLCAST_STOP")
	self:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED")
end

--------------------------------------------------------------------------------
-- Event Handlers
--

local function getActiveCastUnit()
	for trackedCastBarID, unit in next, activeCast.units do
		if mod:UnitCastBarID(unit) == trackedCastBarID then
			return unit
		else
			activeCast.units[trackedCastBarID] = nil
			castCollector[trackedCastBarID] = nil
			castSpellIDs[trackedCastBarID] = nil
		end
	end
end

local function unregisterTargetUnitEvents()
	for unit in next, registeredTargetUnits do
		mod:UnregisterUnitEvent("UNIT_TARGET", unit)
		registeredTargetUnits[unit] = nil
	end
end

local function clearCastEntry(castBarID)
	if not castBarID then return end
	local castStart = castCollector[castBarID]
	castCollector[castBarID] = nil
	castSpellIDs[castBarID] = nil
	if activeCast.units[castBarID] or (castStart and activeCast.start == castStart) then
		activeCast.units[castBarID] = nil
		if getActiveCastUnit() then return end
		mod:CancelCallback(TRANSITION_CALLBACK_ID)
		unregisterTargetUnitEvents()
		activeCast = { start = nil, units = {}, spellID = nil }
		if activeCastBarSpellID then
			mod:StopCastBar(activeCastBarSpellID, 2)
			activeCastBarSpellID = nil
		end
	end
end

function mod:UNIT_SPELLCAST_START(_, unit, castGUID, _, castBarID)
	if not castBarID or castCollector[castBarID] or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

	local now = GetTime()
	if not castGUID then
		if activeCast.start and now - activeCast.start < 3.5 then
			castCollector[castBarID] = activeCast.start
			castSpellIDs[castBarID] = activeCast.spellID
			activeCast.units[castBarID] = unit
			if not activeCast.spellID and now - activeCast.start < 2.4 and not registeredTargetUnits[unit] then
				registeredTargetUnits[unit] = true
				self:RegisterUnitEvent("UNIT_TARGET", nil, unit)
			end
		end
		return
	end

	if activeCast.start and now - activeCast.start < 0.8 then
		castCollector[castBarID] = activeCast.start
		castSpellIDs[castBarID] = activeCast.spellID
		activeCast.units[castBarID] = unit
		if not activeCast.spellID and now - activeCast.start < 2.4 and not registeredTargetUnits[unit] then
			registeredTargetUnits[unit] = true
			self:RegisterUnitEvent("UNIT_TARGET", nil, unit)
		end
		return
	end

	self:CancelCallback(TRANSITION_CALLBACK_ID)
	unregisterTargetUnitEvents()
	castCollector = { [castBarID] = now }
	castSpellIDs = {}
	activeCast = { start = now, units = { [castBarID] = unit }, spellID = nil }
	activeCastBarSpellID = nil

	if self:GetStage() == 1 then
		if (prevGeodePulse > 0 and now - prevGeodePulse < 11.5 and now - stageStartTime >= 25.0) or (prevAmethystExpulsion == 0 and now - pullTime >= 30.10) or (prevAmethystExpulsion > 0 and now - stageStartTime >= 26.0) then
			castSpellIDs[castBarID] = 1304518
			activeCast.spellID = 1304518
			self:AmethystAttunement(0)
		elseif (prevAmethystExpulsion == 0 and now - pullTime < 29.0) or (prevAmethystExpulsion > 0 and now - stageStartTime < 26.0) then
			castSpellIDs[castBarID] = 1305867
			activeCast.spellID = 1305867
			self:GeodePulse(0)
		else
			registeredTargetUnits[unit] = true
			self:RegisterUnitEvent("UNIT_TARGET", nil, unit)
			self:ScheduleCallback(TRANSITION_CALLBACK_ID, 2.4, function() self:CheckStageTransition() end)
		end
	else
		if (prevCrystalBreaker > 0 and now - prevCrystalBreaker < 8.8 and now - stageStartTime >= 25.0) or now - stageStartTime >= 29.80 then
			castSpellIDs[castBarID] = 1305127
			activeCast.spellID = 1305127
			self:AmethystExpulsion(0)
		elseif now - stageStartTime < 27.0 or (prevAmethystExpulsion == 0 and now - pullTime < 59.8) or (prevAmethystExpulsion > 0 and now - prevAmethystExpulsion < 60.1) then
			castSpellIDs[castBarID] = 1322304
			activeCast.spellID = 1322304
			self:CrystalBreaker(0)
		else
			registeredTargetUnits[unit] = true
			self:RegisterUnitEvent("UNIT_TARGET", nil, unit)
			self:ScheduleCallback(TRANSITION_CALLBACK_ID, 1.35, function() self:CheckStageTransition() end)
		end
	end
end

function mod:UNIT_TARGET(_, unit)
	if not activeCast.start or activeCast.spellID then
		unregisterTargetUnitEvents()
		return
	end
	local elapsed = GetTime() - activeCast.start
	if elapsed > 2.4 then
		unregisterTargetUnitEvents()
		return
	end
	if elapsed < 0.30 then return end
	if self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) or UnitIsDead(unit) then return end
	if UnitExists(unit .. "target") then return end
	local isMatchedCastUnit = false
	for trackedCastBarID, trackedUnit in next, activeCast.units do
		if trackedUnit == unit and self:UnitCastBarID(unit) == trackedCastBarID then
			isMatchedCastUnit = true
			break
		end
	end
	if not isMatchedCastUnit then return end

	unregisterTargetUnitEvents()
	self:CancelCallback(TRANSITION_CALLBACK_ID)
	if self:GetStage() == 1 then
		activeCast.spellID = 1304518
		for trackedCastBarID in next, activeCast.units do
			castSpellIDs[trackedCastBarID] = 1304518
		end
		self:AmethystAttunement(elapsed)
	else
		activeCast.spellID = 1305127
		for trackedCastBarID in next, activeCast.units do
			castSpellIDs[trackedCastBarID] = 1305127
		end
		self:AmethystExpulsion(elapsed)
	end
end

function mod:CheckStageTransition()
	unregisterTargetUnitEvents()
	if not activeCast.start or activeCast.spellID then return end
	if not getActiveCastUnit() then
		activeCast = { start = nil, units = {}, spellID = nil }
		return
	end
	local elapsed = GetTime() - activeCast.start
	if self:GetStage() == 1 then
		activeCast.spellID = 1304518
		for trackedCastBarID in next, activeCast.units do
			castSpellIDs[trackedCastBarID] = 1304518
		end
		self:AmethystAttunement(elapsed)
	else
		activeCast.spellID = 1305127
		for trackedCastBarID in next, activeCast.units do
			castSpellIDs[trackedCastBarID] = 1305127
		end
		self:AmethystExpulsion(elapsed)
	end
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local castStart = castCollector[castBarID]
	local castSpellID = castSpellIDs[castBarID]
	if activeCast.units[castBarID] or (castStart and activeCast.start == castStart) then
		self:CancelCallback(TRANSITION_CALLBACK_ID)
		unregisterTargetUnitEvents()
		castCollector = {}
		castSpellIDs = {}
		activeCast = { start = nil, units = {}, spellID = nil }
		activeCastBarSpellID = nil
	else
		clearCastEntry(castBarID)
	end

	if castStart and not castSpellID then
		local now = GetTime()
		local castDuration = now - castStart
		if castDuration >= 2.2 then
			if self:GetStage() == 1 then
				self:AmethystAttunement(castDuration)
			else
				self:AmethystExpulsion(castDuration)
			end
		elseif castDuration >= 1.5 then
			if self:GetStage() == 2 then
				self:SetStage(1)
				stageStartTime = now - 9.7
			end
			if prevGeodePulse == 0 or now - prevGeodePulse > 8 then
				self:GeodePulse(castDuration)
			end
		elseif castDuration >= 0.6 then
			if self:GetStage() == 1 then
				self:SetStage(2)
				stageStartTime = now - 9.7
			end
			if prevCrystalBreaker == 0 or now - prevCrystalBreaker > 6 then
				self:CrystalBreaker(castDuration)
			end
		end
	end
end

function mod:UNIT_SPELLCAST_STOP(_, _, _, _, castBarID)
	clearCastEntry(castBarID)
end

function mod:UNIT_SPELLCAST_INTERRUPTED(_, _, _, _, _, castBarID)
	clearCastEntry(castBarID)
end

function mod:GeodePulse(offset) -- Raid Damage
	offset = offset or 0
	local now = GetTime()
	if prevGeodePulse > 0 and now - prevGeodePulse < 8 then return end
	prevGeodePulse = now - offset

	local geodePulseText = CL.count:format(self:GetRename(1305867), geodePulseCount)
	self:StopBar(geodePulseText)
	self:Message(1305867, "orange", geodePulseText)
	local remaining = 1.9 - offset
	if remaining > 0.3 then
		self:CastBar(1305867, remaining, 2)
		activeCastBarSpellID = 1305867
	end
	geodePulseCount = geodePulseCount + 1
	self:CDBar(1305867, {12.0 - offset, nil, 10}, CL.count:format(self:GetRename(1305867), geodePulseCount))
	self:PlaySound(1305867, "alert")
end

function mod:AmethystAttunement(offset) -- Stage 2
	offset = offset or 0
	local now = GetTime()
	if prevAmethystAttunement > 0 and now - prevAmethystAttunement < 40 then return end
	prevAmethystAttunement = now - offset
	stageStartTime = prevAmethystAttunement
	self:SetStage(2)

	self:StopBar(CL.count:format(self:GetRename(1305867), geodePulseCount))

	local amethystAttunementText = self:GetRename(1304518)
	self:StopBar(amethystAttunementText)
	self:Message(1304518, "cyan", amethystAttunementText)
	local remaining = 3 - offset
	if remaining > 0.3 then
		self:CastBar(1304518, remaining, 2)
		activeCastBarSpellID = 1304518
	end

	self:CDBar(1322304, {8.8 - offset, nil, 10}, CL.count:format(self:GetRename(1322304), crystalBreakerCount))
	local amethystExpulsionCooldown = prevAmethystExpulsion > 0 and math.max(27.8 - offset, (prevAmethystExpulsion + 60.5) - now) or math.max(27.8 - offset, (pullTime + 60.2) - now)
	self:CDBar(1305127, amethystExpulsionCooldown, self:GetRename(1305127))
	self:PlaySound(1304518, "long")
end

function mod:CrystalBreaker(offset) -- Tank Frontal
	offset = offset or 0
	local now = GetTime()
	if prevCrystalBreaker > 0 and now - prevCrystalBreaker < 6 then return end
	prevCrystalBreaker = now - offset

	local crystalBreakerText = CL.count:format(self:GetRename(1322304), crystalBreakerCount)
	self:StopBar(crystalBreakerText)
	self:Message(1322304, "purple", crystalBreakerText)
	local remaining = 1 - offset
	if remaining > 0.3 then
		self:CastBar(1322304, remaining, 2)
		activeCastBarSpellID = 1322304
	end
	crystalBreakerCount = crystalBreakerCount + 1
	self:CDBar(1322304, {9.2 - offset, nil, 10}, CL.count:format(self:GetRename(1322304), crystalBreakerCount))
	self:PlaySound(1322304, "warning")
end

function mod:AmethystExpulsion(offset) -- Stage 1
	offset = offset or 0
	local now = GetTime()
	if prevAmethystExpulsion > 0 and now - prevAmethystExpulsion < 40 then return end
	prevAmethystExpulsion = now - offset
	stageStartTime = prevAmethystExpulsion
	self:SetStage(1)

	self:StopBar(CL.count:format(self:GetRename(1322304), crystalBreakerCount))

	local amethystExpulsionText = self:GetRename(1305127)
	self:StopBar(amethystExpulsionText)
	self:Message(1305127, "cyan", amethystExpulsionText)
	local remaining = 3 - offset
	if remaining > 0.3 then
		self:CastBar(1305127, remaining, 2)
		activeCastBarSpellID = 1305127
	end

	self:CDBar(1305867, {8.6 - offset, nil, 10}, CL.count:format(self:GetRename(1305867), geodePulseCount))
	local amethystAttunementCooldown = prevAmethystAttunement > 0 and math.max(29.9 - offset, (prevAmethystAttunement + 60.5) - now) or (30.3 - offset)
	self:CDBar(1304518, amethystAttunementCooldown, self:GetRename(1304518))
	self:PlaySound(1305127, "long")
end
