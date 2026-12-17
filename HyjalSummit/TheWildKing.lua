--------------------------------------------------------------------------------
-- Module Declaration
--

local mod, CL = BigWigs:NewBoss("The Wild King", 2981)
if not mod then return end
mod:RegisterEnableMob(250079) -- Valdrus Blackthorne
mod:SetEncounterID(3349)
mod:SetAllowWin(true)
mod:SetStage(1)

--------------------------------------------------------------------------------
-- Locals
--

local BEAST_FORM_END_CALLBACK_ID = 1
local STAGE2_CALLBACK_ID = 2

local castCollector = {}
local castAlerted = {}
local activeCastStart = nil
local activeCastUnits = {}
local isActiveCastAlerted = nil
local inBeastForm = false
local beastFormStartTime = 0
local prevBeastFormEnd = 0
local lastStage1CastOrFormEnd = 0
local prevModelChange = 0
local wildFormPending = false
local wildFormStarted = false
local savageSlamCount = 1
local prevSavageSlam = 0
local savageSlamName = mod:SpellName(1269868)
local activeSavageSlamCastBarText = nil
local pendingSavageSlamBarText = nil

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "The Wild King",
})
mod.displayName = L.bossName

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	["stages"] = {CL.stage:format(2), original = false, notes = {CL.stage:format(2)}}, -- Stages
	[1269868] = {1269868}, -- Savage Slam
	[1269150] = {1269150}, -- Wild Form
	[1269585] = {CL.fear}, -- Dreadful Screech (Fear)
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1269585, soundOnApplied = "alert", dispel = "magic", mechanic = "fleeing"}, -- Dreadful Screech
	{1269624, soundOnApplied = "alert", dispel = "poison"}, -- Malignancy
	{1269603, soundOnApplied = "warning", soundOnAppliedDose = "warning", note = CL.tank_debuff}, -- Dire Laceration
	{1269877, soundOnApplied = "alarm", mechanic = "stunned", tip = CL.debuffHitByCastNote:format(savageSlamName)}, -- Savage Slam
	{1327341, soundOnApplied = "info"}, -- Dreamfall
	{1327369, soundOnApplied = "alarm"}, -- Fixate
	{1269532, soundOnApplied = "underyou", tip = CL.debuffUnderYouNote}, -- Assimilation
})

function mod:GetOptions()
	return {
		"stages",
		-- Stage 1
		{1269868, "CASTBAR"}, -- Savage Slam
		-- Stage 2
		{1269150, "CASTBAR"}, -- Wild Form
		1269585, -- Dreadful Screech
	}, {
		[1269868] = CL.stage:format(1),
		[1269150] = CL.stage:format(2),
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
	inBeastForm = false
	beastFormStartTime = 0
	prevBeastFormEnd = 0
	lastStage1CastOrFormEnd = 0
	prevModelChange = 0
	wildFormPending = false
	wildFormStarted = false
	savageSlamCount = 1
	prevSavageSlam = 0
	activeSavageSlamCastBarText = nil
	pendingSavageSlamBarText = nil

	self:SetStage(1)

	self:RegisterEvent("UNIT_SPELLCAST_START")
	self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	self:RegisterEvent("UNIT_SPELLCAST_STOP")
	self:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED")
	self:RegisterEvent("UNIT_MODEL_CHANGED")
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
		mod:CancelCallback(1269868)
		mod:CancelCallback(1269150)
		if activeSavageSlamCastBarText then
			mod:StopCastBar(activeSavageSlamCastBarText)
			activeSavageSlamCastBarText = nil
		end
		activeCastStart = nil
		activeCastUnits = {}
		isActiveCastAlerted = nil
	end
end

function mod:BeastFormEnded()
	inBeastForm = false
	local now = GetTime()
	prevBeastFormEnd = now
	lastStage1CastOrFormEnd = now
	if pendingSavageSlamBarText then
		self:StopBar(pendingSavageSlamBarText)
		pendingSavageSlamBarText = nil
	end
end

function mod:UNIT_MODEL_CHANGED(_, unit)
	if self:GetStage() ~= 1 or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) or UnitIsDead(unit) then return end
	local now = GetTime()
	if now - prevModelChange < 0.5 then return end
	prevModelChange = now

	if not inBeastForm then
		if wildFormStarted then
			self:Stage2()
			return
		end
		if wildFormPending then return end
		if prevBeastFormEnd > 0 and now - prevBeastFormEnd < 3 then return end
		if not UnitExists(unit.."target") then
			inBeastForm = true
			beastFormStartTime = now
			self:ScheduleCallback(BEAST_FORM_END_CALLBACK_ID, 31.0, function() self:BeastFormEnded() end)
		end
	else
		local formElapsed = now - beastFormStartTime
		self:CancelCallback(BEAST_FORM_END_CALLBACK_ID)
		inBeastForm = false
		prevBeastFormEnd = now
		lastStage1CastOrFormEnd = now
		if pendingSavageSlamBarText then
			self:StopBar(pendingSavageSlamBarText)
			pendingSavageSlamBarText = nil
		end
		if formElapsed < 29.85 then
			if activeSavageSlamCastBarText then
				self:StopCastBar(activeSavageSlamCastBarText)
				activeSavageSlamCastBarText = nil
			end
			if not wildFormPending and not wildFormStarted then
				wildFormPending = true
				local wildFormText = self:GetRename(1269150)
				self:Bar(1269150, 6.0, wildFormText)
			end
		end
	end
end

function mod:UNIT_SPELLCAST_START(_, unit, castGUID, _, castBarID)
	if self:GetStage() ~= 1 or not castBarID or castCollector[castBarID] or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

	local now = GetTime()
	if not castGUID then
		if activeCastStart and now - activeCastStart < 16.0 then
			castCollector[castBarID] = activeCastStart
			castAlerted[castBarID] = isActiveCastAlerted
			activeCastUnits[castBarID] = unit
		end
		return
	end

	if wildFormStarted or (prevSavageSlam > 0 and now - prevSavageSlam < 2.9) then
		return
	end

	if activeCastStart and now - activeCastStart < 1 then
		castCollector[castBarID] = activeCastStart
		castAlerted[castBarID] = isActiveCastAlerted
		activeCastUnits[castBarID] = unit
		return
	end

	local timeSinceLastStage1Activity = lastStage1CastOrFormEnd > 0 and (now - lastStage1CastOrFormEnd) or 0
	lastStage1CastOrFormEnd = now

	self:CancelCallback(1269868)
	self:CancelCallback(1269150)
	for trackedCastBarID in next, activeCastUnits do
		castCollector[trackedCastBarID] = nil
		castAlerted[trackedCastBarID] = nil
	end

	castCollector[castBarID] = now
	activeCastStart = now
	activeCastUnits = { [castBarID] = unit }
	isActiveCastAlerted = nil
	activeSavageSlamCastBarText = nil

	local spellTargetName = UnitSpellTargetName(unit)
	if wildFormPending then
		castAlerted[castBarID] = true
		isActiveCastAlerted = true
		self:WildForm(0)
	elseif spellTargetName ~= nil then
		if inBeastForm then
			self:CancelCallback(BEAST_FORM_END_CALLBACK_ID)
			self:BeastFormEnded()
		end
		castAlerted[castBarID] = true
		isActiveCastAlerted = true
	elseif not UnitExists(unit.."target") and not inBeastForm and timeSinceLastStage1Activity >= 5.2 then
		castAlerted[castBarID] = true
		isActiveCastAlerted = true
		self:WildForm(0)
	elseif UnitExists(unit.."target") and ((inBeastForm and now - beastFormStartTime >= 7.5) or (not inBeastForm and prevBeastFormEnd > 0 and now - prevBeastFormEnd < 1.5)) then
		castAlerted[castBarID] = true
		isActiveCastAlerted = true
		self:SavageSlam(0)
	else
		self:ScheduleCallback(1269868, 2.3, function() self:CheckLateSavageSlam() end)
		self:ScheduleCallback(1269150, 3.2, function() self:CheckWildForm() end)
	end
end

function mod:CheckLateSavageSlam()
	if not activeCastStart or isActiveCastAlerted or self:GetStage() ~= 1 then return end
	local activeUnit = getActiveCastUnit()
	if not activeUnit then
		self:CancelCallback(1269150)
		activeCastStart = nil
		isActiveCastAlerted = nil
		activeCastUnits = {}
		return
	end
	if self:UnitLevel(activeUnit) ~= -1 then return end

	if UnitExists(activeUnit .. "target") then
		isActiveCastAlerted = true
		for trackedCastBarID in next, activeCastUnits do
			castAlerted[trackedCastBarID] = true
		end
		self:CancelCallback(1269150)
		local elapsed = GetTime() - activeCastStart
		self:SavageSlam(elapsed)
	end
end

function mod:CheckWildForm()
	if not activeCastStart or self:GetStage() ~= 1 or wildFormStarted then return end
	if not getActiveCastUnit() then
		self:CancelCallback(1269868)
		activeCastStart = nil
		isActiveCastAlerted = nil
		activeCastUnits = {}
		return
	end
	isActiveCastAlerted = true
	for trackedCastBarID in next, activeCastUnits do
		castAlerted[trackedCastBarID] = true
	end
	local elapsed = GetTime() - activeCastStart
	self:WildForm(elapsed)
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local now = GetTime()
	if self:GetStage() == 1 then
		lastStage1CastOrFormEnd = now
	end
	local castStart = castCollector[castBarID]
	local wasAlerted = castAlerted[castBarID]
	if activeCastUnits[castBarID] or (castStart and activeCastStart == castStart) then
		self:CancelCallback(1269868)
		self:CancelCallback(1269150)
		for trackedCastBarID in next, activeCastUnits do
			castCollector[trackedCastBarID] = nil
			castAlerted[trackedCastBarID] = nil
		end
		activeCastStart = nil
		activeCastUnits = {}
		isActiveCastAlerted = nil
		activeSavageSlamCastBarText = nil
	end
	castCollector[castBarID] = nil
	castAlerted[castBarID] = nil

	if castStart and not wasAlerted and self:GetStage() == 1 then
		local castDuration = now - castStart
		if castDuration >= 10.0 then
			self:WildForm(castDuration)
		elseif castDuration >= 2.5 then
			if UnitExists(unit) and UnitExists(unit.."target") then
				self:SavageSlam(castDuration)
			elseif UnitExists(unit) and not UnitExists(unit.."target") and not inBeastForm then
				inBeastForm = true
				beastFormStartTime = now
				prevModelChange = now
				self:ScheduleCallback(BEAST_FORM_END_CALLBACK_ID, 31.0, function() self:BeastFormEnded() end)
			end
		elseif castDuration >= 1.7 and castDuration < 2.3 and inBeastForm then
			self:CancelCallback(BEAST_FORM_END_CALLBACK_ID)
			self:BeastFormEnded()
		end
	end
end

function mod:UNIT_SPELLCAST_STOP(_, _, _, _, castBarID)
	clearCastEntry(castBarID)
end

function mod:UNIT_SPELLCAST_INTERRUPTED(_, _, _, _, _, castBarID)
	clearCastEntry(castBarID)
end

function mod:SavageSlam(elapsed)
	elapsed = elapsed or 0
	local now = GetTime()
	if prevSavageSlam > 0 and now - prevSavageSlam < 5 then return end
	prevSavageSlam = now - elapsed

	local savageSlamText = CL.count:format(self:GetRename(1269868), savageSlamCount)
	if pendingSavageSlamBarText then
		self:StopBar(pendingSavageSlamBarText)
		pendingSavageSlamBarText = nil
	end
	self:StopBar(savageSlamText)
	self:Message(1269868, "red", savageSlamText)
	local remainingSeconds = 3 - elapsed
	if remainingSeconds > 0.3 then
		self:CastBar(1269868, remainingSeconds, savageSlamText)
		activeSavageSlamCastBarText = savageSlamText
	end
	savageSlamCount = savageSlamCount + 1
	self:PlaySound(1269868, "warning")

	if inBeastForm and prevSavageSlam - beastFormStartTime < 20.0 then
		local nextSavageSlamRemainingSeconds = 7.9 - elapsed
		if nextSavageSlamRemainingSeconds > 0.3 then
			pendingSavageSlamBarText = CL.count:format(self:GetRename(1269868), savageSlamCount)
			self:CDBar(1269868, nextSavageSlamRemainingSeconds, pendingSavageSlamBarText)
		end
	end
end

function mod:WildForm(elapsed)
	if wildFormStarted then return end
	elapsed = elapsed or 0
	wildFormStarted = true
	wildFormPending = false
	self:CancelCallback(BEAST_FORM_END_CALLBACK_ID)
	inBeastForm = false
	if pendingSavageSlamBarText then
		self:StopBar(pendingSavageSlamBarText)
		pendingSavageSlamBarText = nil
	end
	if activeSavageSlamCastBarText then
		self:StopCastBar(activeSavageSlamCastBarText)
		activeSavageSlamCastBarText = nil
	end

	local wildFormText = self:GetRename(1269150)
	self:StopBar(wildFormText)
	self:Message(1269150, "cyan", wildFormText)
	self:PlaySound(1269150, "long")

	local remainingSeconds = 15 - elapsed
	if remainingSeconds > 0.3 then
		self:CastBar(1269150, remainingSeconds, wildFormText)
		local dreadfulScreechText = self:GetRename(1269585)
		self:Bar(1269585, remainingSeconds + 0.8, dreadfulScreechText) -- Dreadful Screech
		self:ScheduleCallback(STAGE2_CALLBACK_ID, remainingSeconds, function() self:Stage2() end)
	else
		self:Stage2()
	end
end

function mod:Stage2()
	if self:GetStage() == 2 then return end
	self:CancelCallback(STAGE2_CALLBACK_ID)
	self:SetStage(2)

	local stage2Text = self:GetRename("stages", 1)
	self:Message("stages", "cyan", stage2Text, 1269150)
	self:PlaySound("stages", "long")

	local dreadfulScreechText = self:GetRename(1269585)
	self:Bar(1269585, 0.8, dreadfulScreechText) -- Dreadful Screech
	self:ScheduleCallback(1269585, 0.8, function() self:DreadfulScreech() end)
end

function mod:DreadfulScreech()
	local dreadfulScreechText = self:GetRename(1269585)
	self:StopBar(dreadfulScreechText)
	self:Message(1269585, "red", dreadfulScreechText)
	self:PlaySound(1269585, "alarm")
end
