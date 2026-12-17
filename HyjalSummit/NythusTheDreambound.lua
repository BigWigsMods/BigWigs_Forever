--------------------------------------------------------------------------------
-- Module Declaration
--

local mod, CL = BigWigs:NewBoss("Nythus the Dreambound", 2981)
if not mod then return end
mod:RegisterEnableMob(250078) -- Nythus the Dreambound
mod:SetEncounterID(3348)
mod:SetAllowWin(true)

--------------------------------------------------------------------------------
-- Locals
--

local castCollector = {}
local castAlerted = {}
local activeCastStart = nil
local activeCastUnits = {}
local isActiveCastAlerted = nil
local activeCastSpellID = nil
local activeCastBarText = nil
local pullTime = 0
local emeraldLightningCount = 1
local breathOfDecayCount = 1
local crushingBramblesCount = 1
local unstableDreamCount = 1
local prevEmeraldLightning = 0
local prevBreathOfDecay = 0
local wasBreathCancelledByDreamlessWaking = false
local prevUnstableDream = 0
local prevDreamlessWaking = 0
local prevCrushingBrambles = 0
local prevModelChange = 0
local inUnstableDream = false
local unstableDreamAppliedTime = 0

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "Nythus the Dreambound",
})
mod.displayName = L.bossName

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	[1296416] = {1296416}, -- Emerald Lightning
	[1315237] = {CL.breath}, -- Breath of Decay (Breath)
	[1271000] = {CL.adds}, -- Crushing Brambles (Adds)
	[1270643] = {1270643}, -- Unstable Dream
	[1270648] = {CL.weakened}, -- Dreamless Waking (Weakened)
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1315237, soundOnApplied = "warning", soundOnAppliedDose = "warning", note = CL.tank_debuff}, -- Breath of Decay
	{1271000, soundOnApplied = "alert"}, -- Crushing Brambles
	{1334278, soundOnApplied = "alarm", mechanic = "stunned"}, -- Crushing Embrace
	{1270810, soundOnApplied = "info"}, -- Unstable Dream
})

function mod:GetOptions()
	return {
		{1296416, "CASTBAR"}, -- Emerald Lightning
		{1315237, "TANK_HEALER", "CASTBAR"}, -- Breath of Decay
		1271000, -- Crushing Brambles
		{1270643, "CASTBAR"}, -- Unstable Dream
		1270648, -- Dreamless Waking
	}
end

--------------------------------------------------------------------------------
-- Initialization
--

function mod:OnEncounterStart()
	castCollector = {}
	castAlerted = {}
	activeCastStart = nil
	activeCastUnits = {}
	isActiveCastAlerted = nil
	activeCastSpellID = nil
	activeCastBarText = nil
	emeraldLightningCount = 1
	breathOfDecayCount = 1
	crushingBramblesCount = 1
	unstableDreamCount = 1
	prevEmeraldLightning = 0
	prevBreathOfDecay = 0
	wasBreathCancelledByDreamlessWaking = false
	prevUnstableDream = 0
	prevDreamlessWaking = 0
	prevCrushingBrambles = 0
	prevModelChange = 0
	inUnstableDream = false
	unstableDreamAppliedTime = 0

	pullTime = GetTime()

	local emeraldLightningText = CL.count:format(self:GetRename(1296416), emeraldLightningCount)
	self:CDBar(1296416, 8.0, emeraldLightningText) -- Emerald Lightning

	local breathOfDecayText = CL.count:format(self:GetRename(1315237), breathOfDecayCount)
	self:CDBar(1315237, 12.1, breathOfDecayText) -- Breath of Decay

	local crushingBramblesText = CL.count:format(self:GetRename(1271000), crushingBramblesCount)
	self:CDBar(1271000, {30.0, nil, 10}, crushingBramblesText) -- Crushing Brambles

	local unstableDreamText = self:GetRename(1270643)
	self:CDBar(1270643, 47.1, unstableDreamText) -- Unstable Dream

	self:RegisterEvent("UNIT_SPELLCAST_START")
	self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	self:RegisterEvent("UNIT_SPELLCAST_STOP")
	self:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED")
	self:RegisterEvent("UNIT_MODEL_CHANGED")
	self:RegisterEvent("NAME_PLATE_UNIT_ADDED")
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
			castAlerted[trackedCastBarID] = nil
		end
	end
end

local function clearCastEntry(castBarID)
	if not castBarID then return end
	local castStart = castCollector[castBarID]
	castCollector[castBarID] = nil
	castAlerted[castBarID] = nil
	local wasActiveCast = activeCastUnits[castBarID] or (castStart and activeCastStart == castStart)
	activeCastUnits[castBarID] = nil
	if wasActiveCast then
		if getActiveCastUnit() then
			return
		end
		mod:CancelCallback(1315237)
		mod:CancelCallback(1270643)
		activeCastStart = nil
		activeCastUnits = {}
		isActiveCastAlerted = nil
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
		if activeCastStart and now - activeCastStart < 5.5 then
			castCollector[castBarID] = activeCastStart
			castAlerted[castBarID] = isActiveCastAlerted
			activeCastUnits[castBarID] = unit
		end
		return
	end

	if (prevEmeraldLightning > 0 and now - prevEmeraldLightning < 1.9) or (prevBreathOfDecay > 0 and now - prevBreathOfDecay < 2.9) or (prevUnstableDream > 0 and now - prevUnstableDream < 4.9) then
		return
	end

	if activeCastStart and now - activeCastStart < 1 then
		castCollector[castBarID] = activeCastStart
		castAlerted[castBarID] = isActiveCastAlerted
		activeCastUnits[castBarID] = unit
		return
	end

	self:CancelCallback(1315237)
	self:CancelCallback(1270643)
	for trackedCastBarID in next, activeCastUnits do
		castCollector[trackedCastBarID] = nil
		castAlerted[trackedCastBarID] = nil
	end

	castCollector[castBarID] = now
	activeCastStart = now
	activeCastUnits = { [castBarID] = unit }
	isActiveCastAlerted = nil
	activeCastSpellID = nil
	activeCastBarText = nil

	local outsideDreamWindow = now - pullTime < 46.5 or unstableDreamCount > 1
	local isEmeraldLightningOnCD = prevEmeraldLightning > 0 and now - prevEmeraldLightning < 12.8
	local breathCDFloor = wasBreathCancelledByDreamlessWaking and 9.8 or 15.5
	local isBreathOfDecayOnCD = prevBreathOfDecay > 0 and now - prevBreathOfDecay < breathCDFloor

	if prevEmeraldLightning == 0 and prevBreathOfDecay == 0 and now - pullTime < 11.7 then
		castAlerted[castBarID] = true
		isActiveCastAlerted = true
		activeCastSpellID = 1296416
		self:EmeraldLightning(0)
	elseif outsideDreamWindow then
		if isEmeraldLightningOnCD and not isBreathOfDecayOnCD then
			castAlerted[castBarID] = true
			isActiveCastAlerted = true
			activeCastSpellID = 1315237
			self:BreathOfDecay(0)
		elseif isBreathOfDecayOnCD and not isEmeraldLightningOnCD then
			castAlerted[castBarID] = true
			isActiveCastAlerted = true
			activeCastSpellID = 1296416
			self:EmeraldLightning(0)
		else
			self:ScheduleCallback(1315237, 2.25, function() self:CheckBreath() end)
		end
	else
		if isEmeraldLightningOnCD and isBreathOfDecayOnCD then
			castAlerted[castBarID] = true
			isActiveCastAlerted = true
			activeCastSpellID = 1270643
			self:UnstableDream(0)
		elseif isBreathOfDecayOnCD then
			self:ScheduleCallback(1270643, 2.25, function() self:CheckUnstableDream() end)
		else
			self:ScheduleCallback(1270643, 3.25, function() self:CheckUnstableDream() end)
		end
	end
end

function mod:CheckBreath()
	if not activeCastStart or isActiveCastAlerted then return end
	if not getActiveCastUnit() then
		self:CancelCallback(1270643)
		if activeCastBarText then
			self:StopCastBar(activeCastBarText)
			activeCastBarText = nil
		end
		activeCastStart = nil
		isActiveCastAlerted = nil
		activeCastSpellID = nil
		activeCastUnits = {}
		return
	end
	local now = GetTime()
	local breathCDFloor = wasBreathCancelledByDreamlessWaking and 9.8 or 15.5
	if prevBreathOfDecay == 0 or now - prevBreathOfDecay >= breathCDFloor then
		isActiveCastAlerted = true
		activeCastSpellID = 1315237
		for trackedCastBarID in next, activeCastUnits do
			castAlerted[trackedCastBarID] = true
		end
		self:BreathOfDecay(now - activeCastStart)
	end
end

function mod:CheckUnstableDream()
	if not activeCastStart then return end
	if not getActiveCastUnit() then
		self:CancelCallback(1315237)
		if activeCastBarText then
			self:StopCastBar(activeCastBarText)
			activeCastBarText = nil
		end
		activeCastStart = nil
		isActiveCastAlerted = nil
		activeCastSpellID = nil
		activeCastUnits = {}
		return
	end
	isActiveCastAlerted = true
	activeCastSpellID = 1270643
	for trackedCastBarID in next, activeCastUnits do
		castAlerted[trackedCastBarID] = true
	end
	local elapsed = GetTime() - activeCastStart
	self:UnstableDream(elapsed)
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local castStart = castCollector[castBarID]
	local wasAlerted = castAlerted[castBarID]
	if activeCastUnits[castBarID] or (castStart and activeCastStart == castStart) then
		self:CancelCallback(1315237)
		self:CancelCallback(1270643)
		for trackedCastBarID in next, activeCastUnits do
			castCollector[trackedCastBarID] = nil
			castAlerted[trackedCastBarID] = nil
		end
		activeCastStart = nil
		activeCastUnits = {}
		isActiveCastAlerted = nil
		activeCastSpellID = nil
		activeCastBarText = nil
	end
	castCollector[castBarID] = nil
	castAlerted[castBarID] = nil

	if castStart and not wasAlerted then
		local castDuration = GetTime() - castStart
		if castDuration >= 4.0 then
			self:UnstableDream(castDuration)
		elseif castDuration >= 2.5 then
			self:BreathOfDecay(castDuration)
		elseif castDuration >= 1.6 then
			self:EmeraldLightning(castDuration)
		end
	end
end

function mod:UNIT_SPELLCAST_STOP(_, _, _, _, castBarID)
	clearCastEntry(castBarID)
end

function mod:UNIT_SPELLCAST_INTERRUPTED(_, _, _, _, _, castBarID)
	clearCastEntry(castBarID)
end

function mod:UNIT_MODEL_CHANGED(_, unit)
	if self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) or UnitIsDead(unit) then return end
	local now = GetTime()
	if now - prevModelChange < 0.5 then return end
	prevModelChange = now

	if not inUnstableDream then
		if prevDreamlessWaking > 0 and now - prevDreamlessWaking < 5 then return end
		inUnstableDream = true
		unstableDreamAppliedTime = now
		if prevUnstableDream == 0 or now - prevUnstableDream > 15 then
			self:UnstableDream(5.0)
		end
		local dreamlessWakingText = self:GetRename(1270648)
		self:Bar(1270648, 30.0, dreamlessWakingText)
		self:ScheduleCallback(1270648, 31.0, function() self:DreamlessWaking(1.0) end)
	elseif now - unstableDreamAppliedTime >= 20 then
		inUnstableDream = false
		self:DreamlessWaking()
	end
end

function mod:NAME_PLATE_UNIT_ADDED(_, unit)
	if self:UnitLevel(unit) == 60 and UnitCanAttack("player", unit) then
		local now = GetTime()
		if now - prevCrushingBrambles > 45 then
			self:CrushingBrambles()
		end
	end
end

function mod:EmeraldLightning(elapsed)
	elapsed = elapsed or 0
	local now = GetTime()
	if prevEmeraldLightning > 0 and now - prevEmeraldLightning < 10 then return end
	prevEmeraldLightning = now - elapsed

	local emeraldLightningText = CL.count:format(self:GetRename(1296416), emeraldLightningCount)
	self:StopBar(emeraldLightningText)
	self:Message(1296416, "orange", emeraldLightningText)
	local remainingSeconds = 2 - elapsed
	if remainingSeconds > 0.3 then
		self:CastBar(1296416, remainingSeconds, emeraldLightningText)
		activeCastBarText = emeraldLightningText
	end
	emeraldLightningCount = emeraldLightningCount + 1
	local nextEmeraldLightningText = CL.count:format(self:GetRename(1296416), emeraldLightningCount)
	self:CDBar(1296416, 13.1 - elapsed, nextEmeraldLightningText)
	self:PlaySound(1296416, "info")
end

function mod:BreathOfDecay(elapsed)
	elapsed = elapsed or 0
	local now = GetTime()
	if prevBreathOfDecay > 0 and now - prevBreathOfDecay < 9.5 then return end
	prevBreathOfDecay = now - elapsed
	wasBreathCancelledByDreamlessWaking = false

	local breathOfDecayText = CL.count:format(self:GetRename(1315237), breathOfDecayCount)
	self:StopBar(breathOfDecayText)
	self:Message(1315237, "purple", breathOfDecayText)
	local remainingSeconds = 3 - elapsed
	if remainingSeconds > 0.3 then
		self:CastBar(1315237, remainingSeconds, breathOfDecayText)
		activeCastBarText = breathOfDecayText
	end
	breathOfDecayCount = breathOfDecayCount + 1
	local nextBreathOfDecayText = CL.count:format(self:GetRename(1315237), breathOfDecayCount)
	self:CDBar(1315237, 16.0 - elapsed, nextBreathOfDecayText)
	self:PlaySound(1315237, "warning")
end

function mod:CrushingBrambles()
	prevCrushingBrambles = GetTime()
	local crushingBramblesText = CL.count:format(self:GetRename(1271000), crushingBramblesCount)
	self:StopBar(crushingBramblesText)
	self:Message(1271000, "yellow", crushingBramblesText)
	crushingBramblesCount = crushingBramblesCount + 1
	local nextCrushingBramblesText = CL.count:format(self:GetRename(1271000), crushingBramblesCount)
	self:CDBar(1271000, {50.0, nil, 10}, nextCrushingBramblesText)
	self:PlaySound(1271000, "alert")
end

function mod:UnstableDream(elapsed)
	elapsed = elapsed or 0
	local now = GetTime()
	if prevUnstableDream > 0 and now - prevUnstableDream < 30 then return end
	prevUnstableDream = now - elapsed

	local unstableDreamText = self:GetRename(1270643)
	self:StopBar(unstableDreamText)
	self:Message(1270643, "cyan", unstableDreamText)
	local remainingSeconds = 5 - elapsed
	if remainingSeconds > 0.3 then
		self:CastBar(1270643, remainingSeconds, unstableDreamText)
		activeCastBarText = unstableDreamText
	end
	unstableDreamCount = unstableDreamCount + 1

	local dreamlessWakingText = self:GetRename(1270648)
	self:Bar(1270648, 35.0 - elapsed, dreamlessWakingText)
	self:ScheduleCallback(1270648, 36.0 - elapsed, function() self:DreamlessWaking(1.0) end)
	self:PlaySound(1270643, "long")
end

function mod:DreamlessWaking(offset)
	offset = offset or 0
	self:CancelCallback(1270648)
	self:CancelCallback(1315237)
	self:CancelCallback(1270643)
	inUnstableDream = false
	if activeCastSpellID == 1315237 then
		wasBreathCancelledByDreamlessWaking = true
	end
	for trackedCastBarID in next, activeCastUnits do
		castCollector[trackedCastBarID] = nil
		castAlerted[trackedCastBarID] = nil
	end
	activeCastStart = nil
	activeCastUnits = {}
	isActiveCastAlerted = nil
	activeCastSpellID = nil
	if activeCastBarText then
		self:StopCastBar(activeCastBarText)
		activeCastBarText = nil
	end
	local now = GetTime()
	prevDreamlessWaking = now - offset

	local dreamlessWakingText = self:GetRename(1270648)
	self:StopBar(dreamlessWakingText)
	self:Message(1270648, "green", dreamlessWakingText)
	self:Bar(1270648, 10.0 - offset, dreamlessWakingText)

	local emeraldLightningText = CL.count:format(self:GetRename(1296416), emeraldLightningCount)
	self:CDBar(1296416, 10.0 - offset, emeraldLightningText)

	local breathOfDecayText = CL.count:format(self:GetRename(1315237), breathOfDecayCount)
	self:CDBar(1315237, 10.0 - offset, breathOfDecayText)

	self:PlaySound(1270648, "info")
end
