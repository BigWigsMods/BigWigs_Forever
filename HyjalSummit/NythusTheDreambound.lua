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
local castSpellIDs = {}
local activeCast = { start = nil, units = {}, spellID = nil }
local activeCastBarSpellID = nil
local pullTime = 0
local emeraldLightningCount = 1
local breathOfDecayCount = 1
local crushingBramblesCount = 1
local unstableDreamCount = 1
local prevEmeraldLightning = 0
local prevBreathOfDecay = 0
local wasBreathOfDecayCancelledByDreamlessWaking = false
local prevUnstableDream = 0
local prevDreamlessWaking = 0
local prevCrushingBrambles = 0
local prevModelChange = 0
local isInUnstableDream = false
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
	[1296416] = {1296416, CL.cast:format(mod:SpellName(1296416)), notes = {CL.generalNote, CL.castTimerNote}, original = false}, -- Emerald Lightning
	[1315237] = {CL.breath, CL.cast:format(CL.breath), notes = {CL.generalNote, CL.castTimerNote}, original = {1315237, CL.cast:format(mod:SpellName(1315237))}}, -- Breath of Decay (Breath)
	[1271000] = {CL.adds}, -- Crushing Brambles (Adds)
	[1270643] = {1270643, CL.cast:format(mod:SpellName(1270643)), notes = {CL.generalNote, CL.castTimerNote}, original = false}, -- Unstable Dream
	[1270648] = {CL.weakened}, -- Dreamless Waking (Weakened)
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1315237, soundOnApplied = "warning", soundOnAppliedDose = "warning", note = CL.tank_debuff}, -- Breath of Decay (Tank Debuff)
	{1271000, soundOnApplied = "alert", mechanic = "rooted"}, -- Crushing Brambles
	{1334278, soundOnApplied = "alarm", mechanic = "stunned"}, -- Crushing Embrace
	{1270810, soundOnApplied = "info", isPlayerSource = true}, -- Unstable Dream
})

function mod:GetOptions()
	return {
		{1296416, "CASTBAR"}, -- Emerald Lightning
		{1315237, "TANK_HEALER", "CASTBAR"}, -- Breath of Decay (Breath)
		1271000, -- Crushing Brambles (Adds)
		{1270643, "CASTBAR"}, -- Unstable Dream
		1270648, -- Dreamless Waking (Weakened)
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
	emeraldLightningCount = 1
	breathOfDecayCount = 1
	crushingBramblesCount = 1
	unstableDreamCount = 1
	prevEmeraldLightning = 0
	prevBreathOfDecay = 0
	wasBreathOfDecayCancelledByDreamlessWaking = false
	prevUnstableDream = 0
	prevDreamlessWaking = 0
	prevCrushingBrambles = 0
	prevModelChange = 0
	isInUnstableDream = false
	unstableDreamAppliedTime = 0

	pullTime = GetTime()

	self:CDBar(1296416, 8.0, CL.count:format(self:GetRename(1296416), emeraldLightningCount)) -- Emerald Lightning
	self:CDBar(1315237, 12.1, CL.count:format(self:GetRename(1315237), breathOfDecayCount)) -- Breath of Decay
	self:CDBar(1271000, {30.0, nil, 10}, CL.count:format(self:GetRename(1271000), crushingBramblesCount)) -- Crushing Brambles
	self:CDBar(1270643, 47.0, self:GetRename(1270643)) -- Unstable Dream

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
	local wasActiveCast = activeCast.units[castBarID] or (castStart and activeCast.start == castStart)
	activeCast.units[castBarID] = nil
	if wasActiveCast then
		if getActiveCastUnit() then
			return
		end
		mod:CancelCallback(1315237)
		mod:CancelCallback(1270643)
		if isInUnstableDream and activeCast.spellID == 1315237 then
			wasBreathOfDecayCancelledByDreamlessWaking = true
		end
		castCollector = {}
		castSpellIDs = {}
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
		if activeCast.start and now - activeCast.start < 5.5 then
			castCollector[castBarID] = activeCast.start
			castSpellIDs[castBarID] = activeCast.spellID
			activeCast.units[castBarID] = unit
		end
		return
	end

	if (prevEmeraldLightning > 0 and now - prevEmeraldLightning < 1.9) or (prevBreathOfDecay > 0 and now - prevBreathOfDecay < 2.9) or (prevUnstableDream > 0 and now - prevUnstableDream < 4.9) then
		return
	end

	if activeCast.start and now - activeCast.start < 1 then
		castCollector[castBarID] = activeCast.start
		castSpellIDs[castBarID] = activeCast.spellID
		activeCast.units[castBarID] = unit
		return
	end

	self:CancelCallback(1315237)
	self:CancelCallback(1270643)

	castCollector = { [castBarID] = now }
	castSpellIDs = {}
	activeCast = { start = now, units = { [castBarID] = unit }, spellID = nil }
	activeCastBarSpellID = nil

	local isOutsideUnstableDreamWindow = now - pullTime < 46.5 or unstableDreamCount > 1
	local isEmeraldLightningOnCD = prevEmeraldLightning > 0 and now - prevEmeraldLightning < 12.8
	local breathOfDecayCDFloor = wasBreathOfDecayCancelledByDreamlessWaking and 9.8 or 15.5
	local isBreathOfDecayOnCD = prevBreathOfDecay > 0 and now - prevBreathOfDecay < breathOfDecayCDFloor

	if prevEmeraldLightning == 0 and prevBreathOfDecay == 0 and now - pullTime < 11.7 then
		castSpellIDs[castBarID] = 1296416
		activeCast.spellID = 1296416
		self:EmeraldLightning(0)
	elseif isOutsideUnstableDreamWindow then
		if isEmeraldLightningOnCD and not isBreathOfDecayOnCD then
			castSpellIDs[castBarID] = 1315237
			activeCast.spellID = 1315237
			self:BreathOfDecay(0)
		elseif isBreathOfDecayOnCD and not isEmeraldLightningOnCD then
			castSpellIDs[castBarID] = 1296416
			activeCast.spellID = 1296416
			self:EmeraldLightning(0)
		else
			self:ScheduleCallback(1315237, 2.25, function() self:CheckBreathOfDecay() end)
		end
	else
		if isEmeraldLightningOnCD and isBreathOfDecayOnCD then
			castSpellIDs[castBarID] = 1270643
			activeCast.spellID = 1270643
			self:UnstableDream(0)
		elseif isBreathOfDecayOnCD then
			self:ScheduleCallback(1270643, 2.25, function() self:CheckUnstableDream() end)
		else
			self:ScheduleCallback(1270643, 3.25, function() self:CheckUnstableDream() end)
		end
	end
end

function mod:CheckBreathOfDecay()
	if not activeCast.start or activeCast.spellID then return end
	if not getActiveCastUnit() then
		self:CancelCallback(1270643)
		if activeCastBarSpellID then
			self:StopCastBar(activeCastBarSpellID, 2)
			activeCastBarSpellID = nil
		end
		castCollector = {}
		castSpellIDs = {}
		activeCast = { start = nil, units = {}, spellID = nil }
		return
	end
	local now = GetTime()
	local breathOfDecayCDFloor = wasBreathOfDecayCancelledByDreamlessWaking and 9.8 or 15.5
	if prevBreathOfDecay == 0 or now - prevBreathOfDecay >= breathOfDecayCDFloor then
		activeCast.spellID = 1315237
		for trackedCastBarID in next, activeCast.units do
			castSpellIDs[trackedCastBarID] = 1315237
		end
		self:BreathOfDecay(now - activeCast.start)
	end
end

function mod:CheckUnstableDream()
	if not activeCast.start then return end
	if not getActiveCastUnit() then
		self:CancelCallback(1315237)
		if activeCastBarSpellID then
			self:StopCastBar(activeCastBarSpellID, 2)
			activeCastBarSpellID = nil
		end
		castCollector = {}
		castSpellIDs = {}
		activeCast = { start = nil, units = {}, spellID = nil }
		return
	end
	activeCast.spellID = 1270643
	for trackedCastBarID in next, activeCast.units do
		castSpellIDs[trackedCastBarID] = 1270643
	end
	local elapsed = GetTime() - activeCast.start
	self:UnstableDream(elapsed)
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, spellID, castBarID)
	if unit == "player" then
		if spellID == 1270810 and not isInUnstableDream then
			local now = GetTime()
			self:UnstableDreamApplied(now)
		end
		return
	end
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local castStart = castCollector[castBarID]
	local classifiedSpellID = castSpellIDs[castBarID]
	if activeCast.units[castBarID] or (castStart and activeCast.start == castStart) then
		self:CancelCallback(1315237)
		self:CancelCallback(1270643)
		castCollector = {}
		castSpellIDs = {}
		activeCast = { start = nil, units = {}, spellID = nil }
		activeCastBarSpellID = nil
	else
		castCollector[castBarID] = nil
		castSpellIDs[castBarID] = nil
	end

	if castStart and not classifiedSpellID then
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

function mod:UnstableDreamApplied(now)
	isInUnstableDream = true
	unstableDreamAppliedTime = now
	if prevUnstableDream == 0 or now - prevUnstableDream > 15 then
		self:UnstableDream(5.0)
	else
		self:Bar(1270648, 30.0, self:GetRename(1270648))
		self:ScheduleCallback(1270648, 31.0, function() self:DreamlessWaking(1.0) end)
	end
end

function mod:UNIT_MODEL_CHANGED(_, unit)
	if self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) or UnitIsDead(unit) then return end
	local now = GetTime()
	if now - prevModelChange < 0.5 then return end
	prevModelChange = now

	if not isInUnstableDream then
		if prevDreamlessWaking > 0 and now - prevDreamlessWaking < 5 then return end
		self:UnstableDreamApplied(now)
	elseif now - unstableDreamAppliedTime >= 20 then
		isInUnstableDream = false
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
		self:CastBar(1296416, remainingSeconds, 2)
		activeCastBarSpellID = 1296416
	end
	emeraldLightningCount = emeraldLightningCount + 1
	self:CDBar(1296416, 13.1 - elapsed, CL.count:format(self:GetRename(1296416), emeraldLightningCount))
	self:PlaySound(1296416, "info")
end

function mod:BreathOfDecay(elapsed) -- Breath
	elapsed = elapsed or 0
	local now = GetTime()
	if prevBreathOfDecay > 0 and now - prevBreathOfDecay < 9.5 then return end
	prevBreathOfDecay = now - elapsed
	wasBreathOfDecayCancelledByDreamlessWaking = false

	local breathOfDecayText = CL.count:format(self:GetRename(1315237), breathOfDecayCount)
	self:StopBar(breathOfDecayText)
	self:Message(1315237, "purple", breathOfDecayText)
	local remainingSeconds = 3 - elapsed
	if remainingSeconds > 0.3 then
		self:CastBar(1315237, remainingSeconds, 2)
		activeCastBarSpellID = 1315237
	end
	breathOfDecayCount = breathOfDecayCount + 1
	self:CDBar(1315237, 16.0 - elapsed, CL.count:format(self:GetRename(1315237), breathOfDecayCount))
	self:PlaySound(1315237, "warning")
end

function mod:CrushingBrambles() -- Adds
	prevCrushingBrambles = GetTime()
	local crushingBramblesText = CL.count:format(self:GetRename(1271000), crushingBramblesCount)
	self:StopBar(crushingBramblesText)
	self:Message(1271000, "yellow", crushingBramblesText)
	crushingBramblesCount = crushingBramblesCount + 1
	self:CDBar(1271000, {50.0, nil, 10}, CL.count:format(self:GetRename(1271000), crushingBramblesCount))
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
		self:CastBar(1270643, remainingSeconds, 2)
		activeCastBarSpellID = 1270643
	end
	unstableDreamCount = unstableDreamCount + 1

	self:Bar(1270648, 35.0 - elapsed, self:GetRename(1270648))
	self:ScheduleCallback(1270648, 36.0 - elapsed, function() self:DreamlessWaking(1.0) end)
	self:PlaySound(1270643, "long")
end

function mod:DreamlessWaking(offset) -- Weakened
	offset = offset or 0
	self:CancelCallback(1270648)
	self:CancelCallback(1315237)
	self:CancelCallback(1270643)
	isInUnstableDream = false
	if activeCast.spellID == 1315237 then
		wasBreathOfDecayCancelledByDreamlessWaking = true
	end
	castCollector = {}
	castSpellIDs = {}
	activeCast = { start = nil, units = {}, spellID = nil }
	if activeCastBarSpellID then
		self:StopCastBar(activeCastBarSpellID, 2)
		activeCastBarSpellID = nil
	end
	local now = GetTime()
	prevDreamlessWaking = now - offset

	local dreamlessWakingText = self:GetRename(1270648)
	self:StopBar(dreamlessWakingText)
	self:Message(1270648, "green", dreamlessWakingText)
	self:Bar(1270648, 10.0 - offset, dreamlessWakingText)

	self:CDBar(1296416, 10.0 - offset, CL.count:format(self:GetRename(1296416), emeraldLightningCount))
	self:CDBar(1315237, 10.0 - offset, CL.count:format(self:GetRename(1315237), breathOfDecayCount))

	self:PlaySound(1270648, "info")
end
