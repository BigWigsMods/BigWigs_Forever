--------------------------------------------------------------------------------
-- Module Declaration
--

local mod, CL = BigWigs:NewBoss("Tracker Stillwind", 2981)
if not mod then return end
mod:RegisterEnableMob(250074) -- Tracker Stillwind
mod:SetEncounterID(3343)
mod:SetAllowWin(true)
mod:SetStage(1)

--------------------------------------------------------------------------------
-- Locals
--

local STAGE_CALLBACK_ID = 1
local HOWLING_WIND_CHECK_CALLBACK_ID = 2

local castCollector = {}
local castSpellIDs = {}
local activeCastStart = nil
local activeCastUnits = {}
local activeCastSpellID = nil
local activeCastBarText = nil
local multiShotCount = 1
local multiShotCountInStage = 0
local freezingArrowCount = 1
local freezingArrowCountInStage = 0
local howlingWindCount = 1
local howlingWindCountInStage = 0
local pierceArmorCount = 1
local pierceArmorCountInStage = 0
local serratedBarbCount = 1
local prevMultiShot = 0
local prevMultiShotWasFallback = false
local prevMultiShotChannel = 0
local prevFreezingArrow = 0
local nextFreezingArrowTime = 0
local prevHowlingWind = 0
local prevHowlingWindWasFallback = false
local prevSerratedBarb = 0
local prevSerratedBarbStage = 1
local nextSerratedBarbTime = 0
local stageStartTime = 0

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "Tracker Stillwind",
})
mod.displayName = L.bossName

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	["stages"] = {mod:SpellName(1294270), mod:SpellName(1294274), original = false, notes = {mod:SpellName(1294270), mod:SpellName(1294274)}}, -- Fiery Armaments / Frosted Armaments
	[1287976] = {CL.bleeds}, -- Serrated Barb (Bleeds)
	[1288972] = {1288972}, -- Enrage
	[1288961] = {CL.frontal_cone}, -- Multi-Shot (Frontal Cone)
	[1288850] = {CL.traps}, -- Freezing Arrow (Traps)
	[1285990] = {CL.winds}, -- Howling Wind (Winds)
	[1288908] = {CL.tank_debuff}, -- Pierce Armor (Tank Debuff)
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1294353, soundOnApplied = "alarm", mechanic = "stunned"}, -- Freezing Trap (Stun)
	{1294444, soundOnApplied = "underyou", mechanic = "snared", tip = CL.debuffUnderYouNote}, -- Freezing Trap (Ice Patch)
	{1287976, soundOnApplied = "info", dispel = "bleed"}, -- Serrated Barb
	{1288908, soundOnApplied = "warning", note = CL.tank_debuff}, -- Pierce Armor
	{1294273, soundOnApplied = "warning", soundOnAppliedDose = "warning", mechanic = "snared", note = CL.tank_debuff}, -- Chilling Blade
	{1289375, soundOnApplied = "none", mechanic = "snared"}, -- Biting Chill
})

function mod:GetOptions()
	return {
		"stages",
		"berserk",
		1287976, -- Serrated Barb
		1288972, -- Enrage
		-- Stage 1: Fiery Armaments
		{1288961, "CASTBAR"}, -- Multi-Shot
		-- Stage 2: Frosted Armaments
		1288850, -- Freezing Arrow
		{1285990, "CASTBAR"}, -- Howling Wind
		{1288908, "TANK_HEALER"}, -- Pierce Armor
	}, {
		[1288961] = mod:SpellName(1294270), -- Fiery Armaments
		[1288850] = mod:SpellName(1294274), -- Frosted Armaments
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
	multiShotCount = 1
	multiShotCountInStage = 0
	freezingArrowCount = 1
	freezingArrowCountInStage = 0
	howlingWindCount = 1
	howlingWindCountInStage = 0
	pierceArmorCount = 1
	pierceArmorCountInStage = 0
	serratedBarbCount = 1
	prevMultiShot = 0
	prevMultiShotWasFallback = false
	prevMultiShotChannel = 0
	prevFreezingArrow = 0
	nextFreezingArrowTime = 0
	prevHowlingWind = 0
	prevHowlingWindWasFallback = false
	prevSerratedBarb = 0
	prevSerratedBarbStage = 1
	nextSerratedBarbTime = 0
	stageStartTime = GetTime()

	self:SetStage(1)
	self:Berserk(270)

	local serratedBarbText = CL.count:format(self:GetRename(1287976), serratedBarbCount)
	local multiShotText = CL.count:format(self:GetRename(1288961), multiShotCount)
	local frostedText = self:GetRename("stages", 2)
	self:CDBar(1287976, 5.7, serratedBarbText) -- Serrated Barb
	self:Bar(1288961, 10.9, multiShotText) -- Multi-Shot
	self:Bar("stages", 46.0, frostedText, 1294274)

	self:ScheduleCallback(1288961, 14.5, function() self:MultiShot(3.6, true) end)
	self:ScheduleCallback(STAGE_CALLBACK_ID, 46.0, function() self:FrostedArmaments() end)

	self:RegisterEvent("UNIT_SPELLCAST_START")
	self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	self:RegisterEvent("UNIT_SPELLCAST_STOP")
	self:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED")
	self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_START")
	self:RegisterEvent("CHAT_MSG_MONSTER_EMOTE")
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
		mod:CancelCallback(HOWLING_WIND_CHECK_CALLBACK_ID)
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

function mod:CHAT_MSG_MONSTER_EMOTE()
	self:UnregisterEvent("CHAT_MSG_MONSTER_EMOTE")
	local msg = self:GetRename(1288972)
	self:Message(1288972, "red", msg)
	self:PlaySound(1288972, "long")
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

	self:CancelCallback(HOWLING_WIND_CHECK_CALLBACK_ID)
	castCollector = { [castBarID] = now }
	castSpellIDs = {}
	activeCastStart = now
	activeCastUnits = { [castBarID] = unit }
	activeCastSpellID = nil
	activeCastBarText = nil

	local stage = self:GetStage()
	local stageElapsedSeconds = now - stageStartTime
	if stage == 1 then
		local canCastMultiShot = (multiShotCountInStage == 0 and stageElapsedSeconds >= 6.5 and stageElapsedSeconds <= 15.0) or (multiShotCountInStage == 1 and now - prevMultiShot >= 19.5)
		local serratedBarbMinCooldown = prevSerratedBarbStage == 2 and 19.8 or 30.0
		local canCastSerratedBarb = prevSerratedBarb == 0 or now - prevSerratedBarb >= serratedBarbMinCooldown
		if canCastMultiShot and not canCastSerratedBarb then
			castSpellIDs[castBarID] = 1288961
			activeCastSpellID = 1288961
			self:MultiShot(0, false)
		elseif canCastSerratedBarb and not canCastMultiShot then
			castSpellIDs[castBarID] = 1287976
			activeCastSpellID = 1287976
			self:SerratedBarb(0)
		end
	else
		local canCastHowlingWind = (howlingWindCountInStage == 0 and stageElapsedSeconds >= 6.5 and stageElapsedSeconds <= 14.5) or (howlingWindCountInStage == 1 and now - prevHowlingWind >= 27.5 and stageElapsedSeconds >= 34.5)
		local canCastFreezingArrow = (freezingArrowCountInStage == 0 and stageElapsedSeconds >= 2.5 and stageElapsedSeconds <= 18.0) or (freezingArrowCountInStage >= 1 and freezingArrowCountInStage < 3 and now - prevFreezingArrow >= 15.5)
		local serratedBarbMinCooldown = prevSerratedBarbStage == 1 and 30.0 or 19.8
		local canCastSerratedBarb = stageElapsedSeconds >= 11.5 and (prevSerratedBarb == 0 or now - prevSerratedBarb >= serratedBarbMinCooldown)
		if canCastHowlingWind and not canCastFreezingArrow and not canCastSerratedBarb then
			castSpellIDs[castBarID] = 1285990
			activeCastSpellID = 1285990
			self:HowlingWind(0, false)
		elseif canCastFreezingArrow and not canCastHowlingWind and not canCastSerratedBarb then
			castSpellIDs[castBarID] = 1288850
			activeCastSpellID = 1288850
			self:FreezingArrow(0)
		elseif canCastSerratedBarb and not canCastHowlingWind and not canCastFreezingArrow then
			castSpellIDs[castBarID] = 1287976
			activeCastSpellID = 1287976
			self:SerratedBarb(0)
		else
			self:ScheduleCallback(HOWLING_WIND_CHECK_CALLBACK_ID, 1.2, function() self:CheckHowlingWindCast() end)
		end
	end
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local castStart = castCollector[castBarID]
	if not castStart then return end
	local classifiedSpellID = castSpellIDs[castBarID]
	if activeCastUnits[castBarID] or (activeCastStart and activeCastStart == castStart) then
		self:CancelCallback(HOWLING_WIND_CHECK_CALLBACK_ID)
		castCollector = {}
		castSpellIDs = {}
		activeCastStart = nil
		activeCastUnits = {}
		activeCastSpellID = nil
		activeCastBarText = nil
	else
		castCollector[castBarID] = nil
		castSpellIDs[castBarID] = nil
		activeCastUnits[castBarID] = nil
	end
	if classifiedSpellID then return end

	local now = GetTime()
	local castDuration = now - castStart
	if castDuration >= 2.5 and castDuration < 3.5 then -- Howling Wind (3.0s)
		if self:GetStage() ~= 2 and now - stageStartTime > 40 then
			self:FrostedArmaments(true)
		end
		if now - prevHowlingWind > 15 or prevHowlingWindWasFallback then
			self:HowlingWind(castDuration, false)
		end
	elseif (self:GetStage() == 2 or now - stageStartTime > 40) and castDuration >= 0.8 and castDuration < 1.8 then -- Freezing Arrow (1.0s)
		if self:GetStage() ~= 2 then
			self:FrostedArmaments(true)
		end
		if now - prevFreezingArrow > 10 then
			self:FreezingArrow(castDuration)
		end
	elseif castDuration >= 0.3 and castDuration < (self:GetStage() == 1 and 1.2 or 0.8) then -- Multi-Shot wind-up (0.5s, drops target) or Serrated Barb (0.5s)
		if self:GetStage() == 1 and not UnitExists(unit.."target") then
			if now - prevMultiShot > 10 or prevMultiShotWasFallback then
				self:MultiShot(castDuration, false)
			end
		else
			if now - prevSerratedBarb > 10 then
				self:SerratedBarb(castDuration)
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

function mod:UNIT_SPELLCAST_CHANNEL_START(_, unit)
	if self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local now = GetTime()
	if self:GetStage() ~= 1 and now - stageStartTime > 40 then
		self:FieryArmaments(true)
	end

	if now - prevMultiShot > 10 then
		self:MultiShot(1.2, false)
	end
	if now - prevMultiShotChannel > 6 then
		prevMultiShotChannel = now
		local msg = CL.count:format(self:GetRename(1288961), multiShotCount - 1)
		self:CastBar(1288961, 4.0, msg)
	end
end

function mod:CheckHowlingWindCast()
	if not activeCastStart or activeCastSpellID or self:GetStage() ~= 2 then return end
	if not getActiveCastUnit() then
		castCollector = {}
		castSpellIDs = {}
		activeCastStart = nil
		activeCastUnits = {}
		activeCastSpellID = nil
		activeCastBarText = nil
		return
	end
	activeCastSpellID = 1285990
	for trackedCastBarID in next, activeCastUnits do
		castSpellIDs[trackedCastBarID] = 1285990
	end
	local elapsed = GetTime() - activeCastStart
	self:HowlingWind(elapsed, false)
end

function mod:SerratedBarb(offset)
	offset = offset or 0
	local now = GetTime()
	if now - prevSerratedBarb < 10 then return end
	prevSerratedBarb = now - offset

	local msg = CL.count:format(self:GetRename(1287976), serratedBarbCount)
	self:StopBar(msg)
	self:Message(1287976, "red", msg)
	serratedBarbCount = serratedBarbCount + 1
	local nextSerratedBarbText = CL.count:format(self:GetRename(1287976), serratedBarbCount)
	local stage = self:GetStage()
	prevSerratedBarbStage = stage
	local serratedBarbCooldown = stage == 1 and 31.5 or 20.6
	nextSerratedBarbTime = prevSerratedBarb + serratedBarbCooldown
	self:CDBar(1287976, serratedBarbCooldown - offset, nextSerratedBarbText)
	self:PlaySound(1287976, "alert")
end

function mod:MultiShot(offset, isFallback)
	offset = offset or 0
	self:CancelCallback(1288961)
	local now = GetTime()
	if now - prevMultiShot < 10 then
		if not isFallback and prevMultiShotWasFallback then
			prevMultiShot = now - offset
			prevMultiShotWasFallback = false
			if multiShotCountInStage == 1 then
				local remainingSeconds = 20.6 - offset
				local nextMultiShotText = CL.count:format(self:GetRename(1288961), multiShotCount)
				self:Bar(1288961, remainingSeconds, nextMultiShotText)
				self:ScheduleCallback(1288961, remainingSeconds + 2.5, function() self:MultiShot(2.5, true) end)
			end
		end
		return
	end
	prevMultiShot = now - offset
	prevMultiShotWasFallback = isFallback and true or false

	local msg = CL.count:format(self:GetRename(1288961), multiShotCount)
	self:StopBar(msg)
	self:Message(1288961, "yellow", msg)
	multiShotCount = multiShotCount + 1
	multiShotCountInStage = multiShotCountInStage + 1
	if multiShotCountInStage == 1 then
		local remainingSeconds = 20.6 - offset
		local nextMultiShotText = CL.count:format(self:GetRename(1288961), multiShotCount)
		self:Bar(1288961, remainingSeconds, nextMultiShotText)
		self:ScheduleCallback(1288961, remainingSeconds + 2.5, function() self:MultiShot(2.5, true) end)
	end
	self:PlaySound(1288961, "alert")
end

function mod:FieryArmaments(fromLateCast)
	self:CancelCallback(1285990)
	self:CancelCallback(1288908)
	self:CancelCallback(HOWLING_WIND_CHECK_CALLBACK_ID)

	if activeCastBarText then
		self:StopCastBar(activeCastBarText)
		activeCastBarText = nil
	end
	nextFreezingArrowTime = 0

	local freezingArrowText = CL.count:format(self:GetRename(1288850), freezingArrowCount)
	local howlingWindText = CL.count:format(self:GetRename(1285990), howlingWindCount)
	local pierceArmorText = CL.count:format(self:GetRename(1288908), pierceArmorCount)
	local serratedBarbText = CL.count:format(self:GetRename(1287976), serratedBarbCount)
	local fieryText = self:GetRename("stages", 1)
	local frostedText = self:GetRename("stages", 2)
	self:StopBar(freezingArrowText)
	self:StopBar(howlingWindText)
	self:StopBar(pierceArmorText)
	if pierceArmorCountInStage == 1 then
		pierceArmorCount = pierceArmorCount + 1
	end
	pierceArmorCountInStage = 0
	self:StopBar(fieryText)

	self:SetStage(1)
	local now = GetTime()
	stageStartTime = fromLateCast and (now - 12.0) or now
	multiShotCountInStage = 0
	prevHowlingWindWasFallback = false

	self:Message("stages", "cyan", fieryText, 1294270)
	self:PlaySound("stages", "long")

	local nextStageDelay = fromLateCast and 34.1 or 46.1
	self:Bar("stages", nextStageDelay, frostedText, 1294274)
	self:ScheduleCallback(STAGE_CALLBACK_ID, nextStageDelay, function() self:FrostedArmaments() end)

	if not fromLateCast then
		local multiShotText = CL.count:format(self:GetRename(1288961), multiShotCount)
		self:Bar(1288961, 10.9, multiShotText) -- Multi-Shot
		self:ScheduleCallback(1288961, 14.5, function() self:MultiShot(3.6, true) end)
		if prevSerratedBarb > 0 and nextSerratedBarbTime - now < 5.6 then
			local serratedBarbMaxTime = prevSerratedBarbStage == 1 and 31.5 or 20.6
			nextSerratedBarbTime = now + 5.6
			self:CDBar(1287976, {5.6, serratedBarbMaxTime}, serratedBarbText)
		end
	end
end

function mod:FrostedArmaments(fromLateCast)
	self:CancelCallback(1288961)
	self:CancelCallback(HOWLING_WIND_CHECK_CALLBACK_ID)
	nextFreezingArrowTime = 0

	local multiShotText = CL.count:format(self:GetRename(1288961), multiShotCount)
	local serratedBarbText = CL.count:format(self:GetRename(1287976), serratedBarbCount)
	local fieryText = self:GetRename("stages", 1)
	local frostedText = self:GetRename("stages", 2)
	self:StopBar(multiShotText)
	self:StopBar(frostedText)

	self:SetStage(2)
	local now = GetTime()
	stageStartTime = fromLateCast and (now - 8.1) or now
	freezingArrowCountInStage = 0
	howlingWindCountInStage = 0
	pierceArmorCountInStage = 0
	prevMultiShotWasFallback = false

	self:Message("stages", "cyan", frostedText, 1294274)
	self:PlaySound("stages", "long")

	local nextStageDelay = fromLateCast and 38.0 or 46.1
	self:Bar("stages", nextStageDelay, fieryText, 1294270)
	self:ScheduleCallback(STAGE_CALLBACK_ID, nextStageDelay, function() self:FieryArmaments() end)

	if not fromLateCast then
		local freezingArrowText = CL.count:format(self:GetRename(1288850), freezingArrowCount)
		local howlingWindText = CL.count:format(self:GetRename(1285990), howlingWindCount)
		local pierceArmorText = CL.count:format(self:GetRename(1288908), pierceArmorCount)

		self:CDBar(1288850, 5.7, freezingArrowText) -- Freezing Arrow

		self:Bar(1285990, 10.9, howlingWindText) -- Howling Wind
		self:ScheduleCallback(1285990, 13.5, function() self:HowlingWind(2.6, true) end)

		self:Bar(1288908, 15.8, pierceArmorText) -- Pierce Armor
		self:ScheduleCallback(1288908, 15.8, function() self:PierceArmor() end)

		if prevSerratedBarb > 0 and nextSerratedBarbTime - now < 15.7 then
			local serratedBarbMaxTime = prevSerratedBarbStage == 1 and 31.5 or 20.6
			nextSerratedBarbTime = now + 15.7
			self:CDBar(1287976, {15.7, serratedBarbMaxTime}, serratedBarbText)
		end
	end
end

function mod:FreezingArrow(offset)
	offset = offset or 0
	local now = GetTime()
	if now - prevFreezingArrow < 10 then return end
	prevFreezingArrow = now - offset

	local msg = CL.count:format(self:GetRename(1288850), freezingArrowCount)
	self:StopBar(msg)
	self:Message(1288850, "cyan", msg)
	self:PlaySound(1288850, "info")

	freezingArrowCount = freezingArrowCount + 1
	freezingArrowCountInStage = freezingArrowCountInStage + 1
	if freezingArrowCountInStage == 1 then
		local nextFreezingArrowText = CL.count:format(self:GetRename(1288850), freezingArrowCount)
		self:CDBar(1288850, 17.0 - offset, nextFreezingArrowText)
	elseif freezingArrowCountInStage == 2 then
		local nextFreezingArrowText = CL.count:format(self:GetRename(1288850), freezingArrowCount)
		local freezingArrowCooldown = 17.0 - offset
		nextFreezingArrowTime = now + freezingArrowCooldown
		self:CDBar(1288850, freezingArrowCooldown, nextFreezingArrowText)
	else
		nextFreezingArrowTime = 0
	end
end

function mod:HowlingWind(offset, isFallback)
	offset = offset or 0
	self:CancelCallback(1285990)
	local now = GetTime()
	if now - prevHowlingWind < 15 then
		if not isFallback and prevHowlingWindWasFallback then
			prevHowlingWind = now - offset
			prevHowlingWindWasFallback = false
			if offset < 2.8 then
				local msg = CL.count:format(self:GetRename(1285990), howlingWindCount - 1)
				self:CastBar(1285990, 3.0 - offset, msg)
				activeCastBarText = msg
			end
			if howlingWindCountInStage == 1 then
				local remainingSeconds = 29.1 - offset
				local nextHowlingWindText = CL.count:format(self:GetRename(1285990), howlingWindCount)
				self:Bar(1285990, remainingSeconds, nextHowlingWindText)
				self:ScheduleCallback(1285990, remainingSeconds + 2.5, function() self:HowlingWind(2.5, true) end)
			elseif howlingWindCountInStage == 2 then
				local postHowlingWindDelay = 3.6 - offset
				if postHowlingWindDelay > 0 and freezingArrowCountInStage == 2 and nextFreezingArrowTime > 0 and nextFreezingArrowTime - now < postHowlingWindDelay then
					local nextFreezingArrowText = CL.count:format(self:GetRename(1288850), freezingArrowCount)
					nextFreezingArrowTime = now + postHowlingWindDelay
					self:CDBar(1288850, {postHowlingWindDelay, 17.0}, nextFreezingArrowText)
				end
			end
		end
		return
	end
	prevHowlingWind = now - offset
	prevHowlingWindWasFallback = isFallback and true or false

	local msg = CL.count:format(self:GetRename(1285990), howlingWindCount)
	self:StopBar(msg)
	self:Message(1285990, "orange", msg)
	if not isFallback and offset < 2.8 then
		self:CastBar(1285990, 3.0 - offset, msg)
		activeCastBarText = msg
	end
	self:PlaySound(1285990, "warning")

	howlingWindCount = howlingWindCount + 1
	howlingWindCountInStage = howlingWindCountInStage + 1
	if howlingWindCountInStage == 1 then
		local remainingSeconds = 29.1 - offset
		local nextHowlingWindText = CL.count:format(self:GetRename(1285990), howlingWindCount)
		self:Bar(1285990, remainingSeconds, nextHowlingWindText)
		self:ScheduleCallback(1285990, remainingSeconds + 2.5, function() self:HowlingWind(2.5, true) end)
	elseif howlingWindCountInStage == 2 then
		local postHowlingWindDelay = 3.6 - offset
		if postHowlingWindDelay > 0 and freezingArrowCountInStage == 2 and nextFreezingArrowTime > 0 and nextFreezingArrowTime - now < postHowlingWindDelay then
			local nextFreezingArrowText = CL.count:format(self:GetRename(1288850), freezingArrowCount)
			nextFreezingArrowTime = now + postHowlingWindDelay
			self:CDBar(1288850, {postHowlingWindDelay, 17.0}, nextFreezingArrowText)
		end
	end
end

function mod:PierceArmor()
	self:CancelCallback(1288908)
	local msg = CL.count:format(self:GetRename(1288908), pierceArmorCount)
	self:StopBar(msg)
	self:Message(1288908, "purple", msg)
	self:PlaySound(1288908, "info")

	pierceArmorCount = pierceArmorCount + 1
	pierceArmorCountInStage = pierceArmorCountInStage + 1
	if pierceArmorCountInStage == 1 then
		local nextPierceArmorText = CL.count:format(self:GetRename(1288908), pierceArmorCount)
		self:CDBar(1288908, {20.6, nil, 10}, nextPierceArmorText)
	end
end
