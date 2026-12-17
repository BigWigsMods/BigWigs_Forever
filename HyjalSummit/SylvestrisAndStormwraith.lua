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
local activeCastStart = nil
local activeCastUnits = {}
local activeCastSpellID = nil
local activeCastBarText = nil
local chargedShotCount = 1
local ricochetCount = 1
local prevChargedShot = 0
local prevRicochet = 0
local prevChargedShotBeforeCast = nil
local activeChargedShotNextBarText = nil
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
	["stages"] = {CL.stage:format(2), CL.stage:format(3), original = false, notes = {CL.stage:format(2), CL.stage:format(3)}}, -- Stages
	[1272771] = {CL.tank_hit}, -- Charged Shot (Tank Hit)
	[1272758] = {1272758}, -- Ricochet
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1272606, soundOnApplied = "underyou", tip = CL.debuffUnderYouNote}, -- Rain of Arrows
	{1272962, soundOnApplied = "alert"}, -- Storm Leap
	{1272973, soundOnApplied = "alert", dispel = "curse"}, -- Ruination
	{1272982, soundOnApplied = "warning", soundOnAppliedDose = "warning", note = CL.tank_debuff}, -- Rupture
})

function mod:GetOptions()
	return {
		"stages",
		{1272771, "TANK_HEALER", "CASTBAR"}, -- Charged Shot
		{1272758, "CASTBAR", "ME_ONLY_EMPHASIZE"}, -- Ricochet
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
	chargedShotCount = 1
	ricochetCount = 1
	prevChargedShot = 0
	prevRicochet = 0
	prevChargedShotBeforeCast = nil
	activeChargedShotNextBarText = nil
	stageStartTime = GetTime()
	lastStageFlagTime = 0

	self:SetStage(1)

	local ricochetText = CL.count:format(self:GetRename(1272758), ricochetCount)
	self:CDBar(1272758, {8.1, nil, 10}, ricochetText) -- Ricochet
	local chargedShotText = CL.count:format(self:GetRename(1272771), chargedShotCount)
	self:CDBar(1272771, {10.4, nil, 10}, chargedShotText) -- Charged Shot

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
	activeCastUnits[castBarID] = nil
	if castStart and activeCastStart == castStart then
		if getActiveCastUnit() then return end
		mod:CancelCallback(1272771)
		if activeCastSpellID == 1272771 and prevChargedShotBeforeCast then
			if activeChargedShotNextBarText then
				mod:StopBar(activeChargedShotNextBarText)
				activeChargedShotNextBarText = nil
			end
			prevChargedShot = prevChargedShotBeforeCast
			prevChargedShotBeforeCast = nil
			chargedShotCount = chargedShotCount - 1
		end
		castCollector = {}
		castSpellIDs = {}
		activeCastStart = nil
		activeCastUnits = {}
		activeCastSpellID = nil
		if activeCastBarText then
			mod:StopCastBar(activeCastBarText)
			activeCastBarText = nil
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
		if activeCastStart and now - activeCastStart < 4.5 then
			castCollector[castBarID] = activeCastStart
			castSpellIDs[castBarID] = activeCastSpellID
			activeCastUnits[castBarID] = unit
		end
		return
	end

	if activeCastStart then
		if now - activeCastStart < 0.8 then
			castCollector[castBarID] = activeCastStart
			castSpellIDs[castBarID] = activeCastSpellID
			activeCastUnits[castBarID] = unit
			return
		elseif activeCastSpellID and ((prevChargedShot > 0 and now - prevChargedShot < 3.9) or (prevRicochet > 0 and now - prevRicochet < 1.9)) then
			return
		end
	end

	self:CancelCallback(1272771)
	castCollector = { [castBarID] = now }
	castSpellIDs = {}
	activeCastStart = now
	activeCastUnits = { [castBarID] = unit }
	activeCastSpellID = nil
	activeCastBarText = nil
	prevChargedShotBeforeCast = nil
	activeChargedShotNextBarText = nil

	if (prevChargedShot > 0 and now - prevChargedShot < 13.8) or now - stageStartTime < 10.0 then
		castSpellIDs[castBarID] = 1272758
		activeCastSpellID = 1272758
		self:Ricochet(0, unit)
	elseif prevRicochet > 0 and now - prevRicochet < 7.9 then
		castSpellIDs[castBarID] = 1272771
		activeCastSpellID = 1272771
		self:ChargedShot(0, unit)
	else
		self:ScheduleCallback(1272771, 2.5, function() self:CheckChargedShot() end)
	end
end

function mod:CheckChargedShot()
	if not activeCastStart or activeCastSpellID then return end
	local activeUnit = getActiveCastUnit()
	if not activeUnit then
		castCollector = {}
		castSpellIDs = {}
		activeCastStart = nil
		activeCastUnits = {}
		activeCastSpellID = nil
		activeCastBarText = nil
		return
	end
	activeCastSpellID = 1272771
	for trackedCastBarID in next, activeCastUnits do
		castSpellIDs[trackedCastBarID] = 1272771
	end
	local elapsed = GetTime() - activeCastStart
	self:ChargedShot(elapsed, activeUnit)
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local castStart = castCollector[castBarID]
	local classifiedSpellID = castSpellIDs[castBarID]
	if activeCastUnits[castBarID] or (castStart and activeCastStart == castStart) then
		self:CancelCallback(1272771)
		castCollector = {}
		castSpellIDs = {}
		activeCastStart = nil
		activeCastUnits = {}
		activeCastSpellID = nil
		activeCastBarText = nil
		prevChargedShotBeforeCast = nil
		activeChargedShotNextBarText = nil
	else
		castCollector[castBarID] = nil
		castSpellIDs[castBarID] = nil
		activeCastUnits[castBarID] = nil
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

	castCollector = {}
	castSpellIDs = {}
	activeCastStart = nil
	activeCastUnits = {}
	activeCastSpellID = nil
	prevChargedShotBeforeCast = nil
	activeChargedShotNextBarText = nil
	if activeCastBarText then
		self:StopCastBar(activeCastBarText)
		activeCastBarText = nil
	end

	self:StopBar(CL.count:format(self:GetRename(1272758), ricochetCount))
	self:StopBar(CL.count:format(self:GetRename(1272771), chargedShotCount))

	local stageText = self:GetRename("stages", 1)
	self:Message("stages", "cyan", stageText, false)
	self:PlaySound("stages", "long")
end

function mod:Stage3(fromCast, transitionTime)
	self:SetStage(3)
	local now = GetTime()
	stageStartTime = fromCast and (now - 10.5) or transitionTime or now
	self:UnregisterEvent("UNIT_FLAGS")
	self:UnregisterEvent("CHAT_MSG_MONSTER_YELL")

	local stageText = self:GetRename("stages", 2)
	self:Message("stages", "cyan", stageText, false)
	self:PlaySound("stages", "long")

	if not fromCast then
		local stageElapsedSeconds = now - stageStartTime
		local ricochetText = CL.count:format(self:GetRename(1272758), ricochetCount)
		self:CDBar(1272758, {8.1 - stageElapsedSeconds, nil, 10}, ricochetText) -- Ricochet
		local chargedShotText = CL.count:format(self:GetRename(1272771), chargedShotCount)
		self:CDBar(1272771, {10.4 - stageElapsedSeconds, nil, 10}, chargedShotText) -- Charged Shot
	end
end

function mod:ChargedShot(elapsed, unit)
	elapsed = elapsed or 0
	local now = GetTime()
	if prevChargedShot > 0 and now - prevChargedShot < 12 then return end
	local savedPrev = prevChargedShot
	prevChargedShot = now - elapsed

	local msg = CL.count:format(self:GetRename(1272771), chargedShotCount)
	self:StopBar(msg)
	self:SecretTargetMessage(1272771, "purple", unit, msg)
	chargedShotCount = chargedShotCount + 1
	local nextChargedShotText = CL.count:format(self:GetRename(1272771), chargedShotCount)
	self:CDBar(1272771, {14.1 - elapsed, nil, 10}, nextChargedShotText)
	local remainingCastSeconds = 4 - elapsed
	if remainingCastSeconds > 0.3 then
		prevChargedShotBeforeCast = savedPrev
		activeCastBarText = msg
		activeChargedShotNextBarText = nextChargedShotText
		self:CastBar(1272771, remainingCastSeconds, msg)
	end
	self:PlaySound(1272771, "warning")
end

function mod:Ricochet(elapsed, unit)
	elapsed = elapsed or 0
	local now = GetTime()
	if prevRicochet > 0 and now - prevRicochet < 6 then return end
	prevRicochet = now - elapsed

	local msg = CL.count:format(self:GetRename(1272758), ricochetCount)
	self:StopBar(msg)
	self:SecretTargetMessage(1272758, "red", unit, msg)
	local remainingCastSeconds = 2 - elapsed
	if remainingCastSeconds > 0.3 then
		self:CastBar(1272758, remainingCastSeconds, msg)
		activeCastBarText = msg
	end
	ricochetCount = ricochetCount + 1
	local nextRicochetText = CL.count:format(self:GetRename(1272758), ricochetCount)
	self:CDBar(1272758, {8.1 - elapsed, nil, 10}, nextRicochetText)
	self:PlaySound(1272758, "alert")
end
