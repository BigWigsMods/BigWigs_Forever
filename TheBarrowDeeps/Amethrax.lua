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
local activeCastStart = nil
local activeCastUnits = {}
local activeCastSpellID = nil
local activeCastBarText = nil
local stageStartTime = 0
local pullTime = 0
local geodePulseCount = 1
local crystalBreakerCount = 1
local amethystAttunementCount = 1
local amethystExpulsionCount = 1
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
	[1305867] = {CL.raid_damage}, -- Geode Pulse (Raid Damage)
	[1304518] = {1304518}, -- Amethyst Attunement
	[1322304] = {CL.frontal_cone}, -- Crystal Breaker (Frontal Cone)
	[1305127] = {1305127}, -- Amethyst Expulsion
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1305867, soundOnApplied = "none", tip = CL.debuffDotAfterCastNote:format(mod:SpellName(1305867))}, -- Geode Pulse
	{1306262, soundOnApplied = "underyou", tip = CL.debuffUnderYouNote}, -- Unstable Amethyst
	{1303673, soundOnApplied = "warning", soundOnAppliedDose = "warning", tip = CL.debuffHitByCastNote:format(mod:SpellName(1322304))}, -- Jagged Wounds
})

function mod:GetOptions()
	return {
		-- Stage 1
		{1305867, "CASTBAR"}, -- Geode Pulse
		{1304518, "CASTBAR"}, -- Amethyst Attunement
		-- Stage 2
		{1322304, "TANK_HEALER", "CASTBAR"}, -- Crystal Breaker
		{1305127, "CASTBAR"}, -- Amethyst Expulsion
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
	activeCastStart = nil
	activeCastUnits = {}
	activeCastSpellID = nil
	activeCastBarText = nil
	geodePulseCount = 1
	crystalBreakerCount = 1
	amethystAttunementCount = 1
	amethystExpulsionCount = 1
	prevGeodePulse = 0
	prevCrystalBreaker = 0
	prevAmethystAttunement = 0
	prevAmethystExpulsion = 0

	stageStartTime = GetTime()
	pullTime = stageStartTime
	self:SetStage(1)

	self:CDBar(1305867, 5.5, CL.count:format(self:GetRename(1305867), geodePulseCount)) -- Geode Pulse
	self:CDBar(1304518, 30.0, CL.count:format(self:GetRename(1304518), amethystAttunementCount)) -- Amethyst Attunement

	self:RegisterEvent("UNIT_SPELLCAST_START")
	self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	self:RegisterEvent("UNIT_SPELLCAST_STOP")
	self:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED")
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
		else
			activeCastUnits[trackedCastBarID] = nil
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
	if activeCastUnits[castBarID] or (castStart and activeCastStart == castStart) then
		activeCastUnits[castBarID] = nil
		if getActiveCastUnit() then return end
		mod:CancelCallback(TRANSITION_CALLBACK_ID)
		activeCastStart = nil
		activeCastUnits = {}
		activeCastSpellID = nil
		if activeCastBarText then
			mod:StopCastBar(activeCastBarText)
			activeCastBarText = nil
		end
	end
end

function mod:UNIT_SPELLCAST_START(_, unit, castGUID, _, castBarID)
	if not castBarID or castCollector[castBarID] or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

	local now = GetTime()
	if not castGUID then
		if activeCastStart and now - activeCastStart < 3.5 then
			castCollector[castBarID] = activeCastStart
			castSpellIDs[castBarID] = activeCastSpellID
			activeCastUnits[castBarID] = unit
		end
		return
	end

	if activeCastStart and now - activeCastStart < 0.8 then
		castCollector[castBarID] = activeCastStart
		castSpellIDs[castBarID] = activeCastSpellID
		activeCastUnits[castBarID] = unit
		return
	end

	self:CancelCallback(TRANSITION_CALLBACK_ID)
	castCollector = { [castBarID] = now }
	castSpellIDs = {}
	activeCastStart = now
	activeCastUnits = { [castBarID] = unit }
	activeCastSpellID = nil
	activeCastBarText = nil

	if self:GetStage() == 1 then
		if prevGeodePulse > 0 and now - prevGeodePulse < 11.5 and now - stageStartTime >= 25.0 then
			castSpellIDs[castBarID] = 1304518
			activeCastSpellID = 1304518
			self:AmethystAttunement(0)
		elseif (prevAmethystExpulsion == 0 and now - pullTime < 29.8) or (prevAmethystExpulsion > 0 and now - stageStartTime < 27.0) then
			castSpellIDs[castBarID] = 1305867
			activeCastSpellID = 1305867
			self:GeodePulse(0)
		else
			self:ScheduleCallback(TRANSITION_CALLBACK_ID, 2.4, function() self:CheckStageTransition() end)
		end
	else
		if prevCrystalBreaker > 0 and now - prevCrystalBreaker < 8.8 and now - stageStartTime >= 25.0 then
			castSpellIDs[castBarID] = 1305127
			activeCastSpellID = 1305127
			self:AmethystExpulsion(0)
		elseif now - stageStartTime < 27.0 or (prevAmethystExpulsion == 0 and now - pullTime < 59.8) or (prevAmethystExpulsion > 0 and now - prevAmethystExpulsion < 59.8) then
			castSpellIDs[castBarID] = 1322304
			activeCastSpellID = 1322304
			self:CrystalBreaker(0)
		else
			self:ScheduleCallback(TRANSITION_CALLBACK_ID, 1.35, function() self:CheckStageTransition() end)
		end
	end
end

function mod:UNIT_TARGET(_, unit)
	if not activeCastStart or activeCastSpellID then return end
	if self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) or UnitIsDead(unit) then return end
	if UnitExists(unit .. "target") then return end
	local elapsed = GetTime() - activeCastStart
	if elapsed < 0.30 or elapsed > 2.4 then return end
	local currentCastBarID = select(10, UnitCastingInfo(unit))
	if not currentCastBarID or not activeCastUnits[currentCastBarID] then return end

	self:CancelCallback(TRANSITION_CALLBACK_ID)
	if self:GetStage() == 1 then
		activeCastSpellID = 1304518
		for trackedCastBarID in next, activeCastUnits do
			castSpellIDs[trackedCastBarID] = 1304518
		end
		self:AmethystAttunement(elapsed)
	else
		activeCastSpellID = 1305127
		for trackedCastBarID in next, activeCastUnits do
			castSpellIDs[trackedCastBarID] = 1305127
		end
		self:AmethystExpulsion(elapsed)
	end
end

function mod:CheckStageTransition()
	if not activeCastStart or activeCastSpellID then return end
	if not getActiveCastUnit() then
		if activeCastBarText then
			self:StopCastBar(activeCastBarText)
			activeCastBarText = nil
		end
		activeCastStart = nil
		activeCastSpellID = nil
		activeCastUnits = {}
		return
	end
	local elapsed = GetTime() - activeCastStart
	if self:GetStage() == 1 then
		activeCastSpellID = 1304518
		for trackedCastBarID in next, activeCastUnits do
			castSpellIDs[trackedCastBarID] = 1304518
		end
		self:AmethystAttunement(elapsed)
	else
		activeCastSpellID = 1305127
		for trackedCastBarID in next, activeCastUnits do
			castSpellIDs[trackedCastBarID] = 1305127
		end
		self:AmethystExpulsion(elapsed)
	end
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local castStart = castCollector[castBarID]
	local castSpellID = castSpellIDs[castBarID]
	if activeCastUnits[castBarID] or (castStart and activeCastStart == castStart) then
		self:CancelCallback(TRANSITION_CALLBACK_ID)
		castCollector = {}
		castSpellIDs = {}
		activeCastStart = nil
		activeCastUnits = {}
		activeCastSpellID = nil
		activeCastBarText = nil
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

function mod:GeodePulse(offset)
	offset = offset or 0
	local now = GetTime()
	if prevGeodePulse > 0 and now - prevGeodePulse < 8 then return end
	prevGeodePulse = now - offset

	local geodePulseText = CL.count:format(self:GetRename(1305867), geodePulseCount)
	self:StopBar(geodePulseText)
	self:Message(1305867, "orange", geodePulseText)
	local remaining = 1.9 - offset
	if remaining > 0.3 then
		self:CastBar(1305867, remaining, geodePulseText)
		activeCastBarText = geodePulseText
	end
	geodePulseCount = geodePulseCount + 1
	self:CDBar(1305867, {12.1 - offset, nil, 10}, CL.count:format(self:GetRename(1305867), geodePulseCount))
	self:PlaySound(1305867, "alert")
end

function mod:AmethystAttunement(offset)
	offset = offset or 0
	local now = GetTime()
	if prevAmethystAttunement > 0 and now - prevAmethystAttunement < 40 then return end
	prevAmethystAttunement = now - offset
	stageStartTime = prevAmethystAttunement
	self:SetStage(2)

	self:StopBar(CL.count:format(self:GetRename(1305867), geodePulseCount))

	local amethystAttunementText = CL.count:format(self:GetRename(1304518), amethystAttunementCount)
	self:StopBar(amethystAttunementText)
	self:Message(1304518, "cyan", amethystAttunementText)
	local remaining = 3 - offset
	if remaining > 0.3 then
		self:CastBar(1304518, remaining, amethystAttunementText)
		activeCastBarText = amethystAttunementText
	end
	amethystAttunementCount = amethystAttunementCount + 1

	self:CDBar(1322304, {8.8 - offset, nil, 10}, CL.count:format(self:GetRename(1322304), crystalBreakerCount))
	local amethystExpulsionCooldown = prevAmethystExpulsion > 0 and math.max(26.7 - offset, (prevAmethystExpulsion + 60.2) - now) or math.max(26.7 - offset, (pullTime + 60.2) - now)
	self:CDBar(1305127, amethystExpulsionCooldown, CL.count:format(self:GetRename(1305127), amethystExpulsionCount))
	self:PlaySound(1304518, "long")
end

function mod:CrystalBreaker(offset)
	offset = offset or 0
	local now = GetTime()
	if prevCrystalBreaker > 0 and now - prevCrystalBreaker < 6 then return end
	prevCrystalBreaker = now - offset

	local crystalBreakerText = CL.count:format(self:GetRename(1322304), crystalBreakerCount)
	self:StopBar(crystalBreakerText)
	self:Message(1322304, "purple", crystalBreakerText)
	local remaining = 1 - offset
	if remaining > 0.3 then
		self:CastBar(1322304, remaining, crystalBreakerText)
		activeCastBarText = crystalBreakerText
	end
	crystalBreakerCount = crystalBreakerCount + 1
	self:CDBar(1322304, {9.2 - offset, nil, 10}, CL.count:format(self:GetRename(1322304), crystalBreakerCount))
	self:PlaySound(1322304, "warning")
end

function mod:AmethystExpulsion(offset)
	offset = offset or 0
	local now = GetTime()
	if prevAmethystExpulsion > 0 and now - prevAmethystExpulsion < 40 then return end
	prevAmethystExpulsion = now - offset
	stageStartTime = prevAmethystExpulsion
	self:SetStage(1)

	self:StopBar(CL.count:format(self:GetRename(1322304), crystalBreakerCount))

	local amethystExpulsionText = CL.count:format(self:GetRename(1305127), amethystExpulsionCount)
	self:StopBar(amethystExpulsionText)
	self:Message(1305127, "cyan", amethystExpulsionText)
	local remaining = 3 - offset
	if remaining > 0.3 then
		self:CastBar(1305127, remaining, amethystExpulsionText)
		activeCastBarText = amethystExpulsionText
	end
	amethystExpulsionCount = amethystExpulsionCount + 1

	self:CDBar(1305867, {8.6 - offset, nil, 10}, CL.count:format(self:GetRename(1305867), geodePulseCount))
	local amethystAttunementCooldown = prevAmethystAttunement > 0 and math.max(29.9 - offset, (prevAmethystAttunement + 60.2) - now) or (30.3 - offset)
	self:CDBar(1304518, amethystAttunementCooldown, CL.count:format(self:GetRename(1304518), amethystAttunementCount))
	self:PlaySound(1305127, "long")
end
