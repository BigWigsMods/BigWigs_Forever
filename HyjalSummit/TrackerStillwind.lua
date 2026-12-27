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
local activeCast = {
	start = nil,
	units = {},
	spellID = nil,
}
local isHowlingWindCastBarActive = false
local multiShotCount = 1
local multiShotCountInStage = 0
local freezingArrowCount = 1
local freezingArrowCountInStage = 0
local howlingWindCount = 1
local howlingWindCountInStage = 0
local pierceArmorCount = 1
local pierceArmorCountInStage = 0
local serratedBarbCount = 1
local serratedBarbCountInStage = 0
local prevMultiShot = 0
local prevMultiShotWasFallback = false
local prevMultiShotChannel = 0
local prevFreezingArrow = 0
local nextFreezingArrowTime = 0
local prevHowlingWind = 0
local prevHowlingWindWasFallback = false
local prevSerratedBarb = 0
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
	[1288972] = {CL.percent:format(15, mod:SpellName(1288972)), notes = {CL.messageSpecificHealth:format(15)}, original = false}, -- Enrage
	[1288961] = {CL.frontal_cone, CL.cast:format(CL.frontal_cone), notes = {CL.generalNote, CL.castTimerNote}, original = {1288961, CL.cast:format(mod:SpellName(1288961))}}, -- Multi-Shot (Frontal Cone)
	[1288850] = {CL.traps}, -- Freezing Arrow (Traps)
	[1285990] = {CL.winds, CL.cast:format(CL.winds), notes = {CL.generalNote, CL.castTimerNote}, original = {1285990, CL.cast:format(mod:SpellName(1285990))}}, -- Howling Wind (Winds)
	[1288908] = {CL.tank_debuff}, -- Pierce Armor (Tank Debuff)
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1294353, soundOnApplied = "alarm", mechanic = "stunned"}, -- Freezing Trap (Stun)
	{1294444, soundOnApplied = "underyou", mechanic = "snared", note = CL.pools, tip = CL.debuffUnderYouNote}, -- Freezing Trap (Pools)
	{1287976, soundOnApplied = "info", dispel = "bleed", note = CL.bleed, tip = CL.debuffPossibleAfterCastNote:format(mod:SpellName(1287976))}, -- Serrated Barb (Bleed)
	{1288908, soundOnApplied = "warning", note = CL.tank_debuff}, -- Pierce Armor (Tank Debuff)
	{1294273, soundOnApplied = "warning", soundOnAppliedDose = "warning", mechanic = "snared", note = CL.tank_debuff}, -- Chilling Blade (Tank Debuff)
})

function mod:GetOptions()
	return {
		"stages",
		"berserk",
		1287976, -- Serrated Barb (Bleeds)
		1288972, -- Enrage
		-- Stage 1: Fiery Armaments
		{1288961, "CASTBAR"}, -- Multi-Shot (Frontal Cone)
		-- Stage 2: Frosted Armaments
		1288850, -- Freezing Arrow (Traps)
		{1285990, "CASTBAR"}, -- Howling Wind (Winds)
		{1288908, "TANK_HEALER"}, -- Pierce Armor (Tank Debuff)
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
	activeCast = {
		start = nil,
		units = {},
		spellID = nil,
	}
	isHowlingWindCastBarActive = false
	multiShotCount = 1
	multiShotCountInStage = 0
	freezingArrowCount = 1
	freezingArrowCountInStage = 0
	howlingWindCount = 1
	howlingWindCountInStage = 0
	pierceArmorCount = 1
	pierceArmorCountInStage = 0
	serratedBarbCount = 1
	serratedBarbCountInStage = 0
	prevMultiShot = 0
	prevMultiShotWasFallback = false
	prevMultiShotChannel = 0
	prevFreezingArrow = 0
	nextFreezingArrowTime = 0
	prevHowlingWind = 0
	prevHowlingWindWasFallback = false
	prevSerratedBarb = 0
	nextSerratedBarbTime = 0
	stageStartTime = GetTime()

	self:SetStage(1)
	self:Berserk(270, true)

	self:CDBar(1287976, 10.5, CL.count:format(self:GetRename(1287976), serratedBarbCount)) -- Serrated Barb
	self:CDBar(1288961, 10.0, CL.count:format(self:GetRename(1288961), multiShotCount)) -- Multi-Shot
	self:CDBar("stages", 45.0, self:GetRename("stages", 2), 1294274)

	self:ScheduleCallback(1288961, 14.5, function() self:MultiShot(3.6, true) end)
	self:ScheduleCallback(STAGE_CALLBACK_ID, 46.6, function() self:FrostedArmaments() end)

	self:RegisterEvent("UNIT_SPELLCAST_START")
	self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	self:RegisterEvent("UNIT_SPELLCAST_STOP")
	self:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED")
	self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_START")
	self:RegisterEvent("CHAT_MSG_MONSTER_EMOTE")
	self:RegisterEvent("CHAT_MSG_MONSTER_YELL")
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
	activeCast.units[castBarID] = nil
	if castStart and activeCast.start == castStart then
		if getActiveCastUnit() then return end
		mod:CancelCallback(HOWLING_WIND_CHECK_CALLBACK_ID)
		castCollector = {}
		castSpellIDs = {}
		activeCast = {
			start = nil,
			units = {},
			spellID = nil,
		}
		if isHowlingWindCastBarActive then
			mod:StopCastBar(1285990, 2)
			isHowlingWindCastBarActive = false
		end
	end
end

function mod:CHAT_MSG_MONSTER_EMOTE()
	self:UnregisterEvent("CHAT_MSG_MONSTER_EMOTE")
	self:Message(1288972, "red", self:GetRename(1288972))
	self:PlaySound(1288972, "long")
end

function mod:CHAT_MSG_MONSTER_YELL()
	local now = GetTime()
	if now - stageStartTime >= 44.5 then
		if self:GetStage() == 1 then
			self:FrostedArmaments()
		else
			self:FieryArmaments()
		end
	elseif self:GetStage() == 2 and howlingWindCountInStage < 2 and activeCast.start and not activeCast.spellID and now - activeCast.start < 1.0 then
		self:CancelCallback(HOWLING_WIND_CHECK_CALLBACK_ID)
		activeCast.spellID = 1285990
		for trackedCastBarID in next, activeCast.units do
			castSpellIDs[trackedCastBarID] = 1285990
		end
		self:HowlingWind(now - activeCast.start, false)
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
		end
		return
	end

	if activeCast.start and now - activeCast.start < 0.8 then
		castCollector[castBarID] = activeCast.start
		castSpellIDs[castBarID] = activeCast.spellID
		activeCast.units[castBarID] = unit
		return
	end

	self:CancelCallback(HOWLING_WIND_CHECK_CALLBACK_ID)
	castCollector = { [castBarID] = now }
	castSpellIDs = {}
	activeCast = {
		start = now,
		units = { [castBarID] = unit },
		spellID = nil,
	}
	isHowlingWindCastBarActive = false

	local stage = self:GetStage()
	local stageElapsedSeconds = now - stageStartTime
	if stage == 1 then
		local canCastMultiShot = (multiShotCountInStage == 0 and stageElapsedSeconds >= 6.5 and stageElapsedSeconds <= 15.0) or (multiShotCountInStage == 1 and now - prevMultiShot >= 19.5)
		local canCastSerratedBarb = serratedBarbCountInStage == 0 and (prevSerratedBarb == 0 or now - prevSerratedBarb >= 19.8)
		if canCastMultiShot and not canCastSerratedBarb then
			castSpellIDs[castBarID] = 1288961
			activeCast.spellID = 1288961
			self:MultiShot(0, false)
		elseif canCastSerratedBarb and not canCastMultiShot then
			castSpellIDs[castBarID] = 1287976
			activeCast.spellID = 1287976
			self:SerratedBarb(0)
		end
	else
		local canCastHowlingWind = (howlingWindCountInStage == 0 and stageElapsedSeconds >= 9.4 and stageElapsedSeconds <= 12.5)
			or (howlingWindCountInStage == 1 and now - prevHowlingWind >= 27.5 and stageElapsedSeconds >= 38.2)
		local canCastFreezingArrow = (freezingArrowCountInStage == 0 and stageElapsedSeconds >= 4.5 and stageElapsedSeconds <= 15.5)
			or (freezingArrowCountInStage == 1 and now - prevFreezingArrow >= 15.5)
			or (freezingArrowCountInStage == 2 and now - prevFreezingArrow >= 15.5 and (howlingWindCountInStage >= 2 or stageElapsedSeconds < 38.2))
		local canCastSerratedBarb = (serratedBarbCountInStage == 0 and stageElapsedSeconds >= 14.5 and stageElapsedSeconds <= 30.0)
			or (serratedBarbCountInStage == 1 and now - prevSerratedBarb >= 19.8)
		if canCastHowlingWind and not canCastFreezingArrow and not canCastSerratedBarb then
			castSpellIDs[castBarID] = 1285990
			activeCast.spellID = 1285990
			self:HowlingWind(0, false)
		elseif canCastFreezingArrow and not canCastHowlingWind and not canCastSerratedBarb then
			castSpellIDs[castBarID] = 1288850
			activeCast.spellID = 1288850
			self:FreezingArrow(0)
		elseif canCastSerratedBarb and not canCastHowlingWind and not canCastFreezingArrow then
			castSpellIDs[castBarID] = 1287976
			activeCast.spellID = 1287976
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
	if activeCast.units[castBarID] or (activeCast.start and activeCast.start == castStart) then
		self:CancelCallback(HOWLING_WIND_CHECK_CALLBACK_ID)
		castCollector = {}
		castSpellIDs = {}
		activeCast = {
			start = nil,
			units = {},
			spellID = nil,
		}
		isHowlingWindCastBarActive = false
	else
		castCollector[castBarID] = nil
		castSpellIDs[castBarID] = nil
		activeCast.units[castBarID] = nil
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
		self:CastBar(1288961, 4.0, 2)
	end
end

function mod:CheckHowlingWindCast()
	if not activeCast.start or activeCast.spellID or self:GetStage() ~= 2 then return end
	if not getActiveCastUnit() then
		castCollector = {}
		castSpellIDs = {}
		activeCast = {
			start = nil,
			units = {},
			spellID = nil,
		}
		isHowlingWindCastBarActive = false
		return
	end
	activeCast.spellID = 1285990
	for trackedCastBarID in next, activeCast.units do
		castSpellIDs[trackedCastBarID] = 1285990
	end
	local elapsed = GetTime() - activeCast.start
	self:HowlingWind(elapsed, false)
end

function mod:SerratedBarb(offset) -- Bleeds
	offset = offset or 0
	local now = GetTime()
	if now - prevSerratedBarb < 10 then return end
	prevSerratedBarb = now - offset

	local serratedBarbText = CL.count:format(self:GetRename(1287976), serratedBarbCount)
	self:StopBar(serratedBarbText)
	self:Message(1287976, "red", serratedBarbText)
	serratedBarbCount = serratedBarbCount + 1
	serratedBarbCountInStage = serratedBarbCountInStage + 1
	if self:GetStage() == 2 then
		nextSerratedBarbTime = prevSerratedBarb + 20.5
		self:CDBar(1287976, 20.5 - offset, CL.count:format(self:GetRename(1287976), serratedBarbCount))
	else
		nextSerratedBarbTime = 0
	end
	self:PlaySound(1287976, "alert")
end

function mod:MultiShot(offset, isFallback) -- Frontal Cone
	offset = offset or 0
	self:CancelCallback(1288961)
	local now = GetTime()
	if now - prevMultiShot < 10 then
		if not isFallback and prevMultiShotWasFallback then
			prevMultiShot = now - offset
			prevMultiShotWasFallback = false
			if multiShotCountInStage == 1 then
				local remainingSeconds = 20.5 - offset
				self:Bar(1288961, remainingSeconds, CL.count:format(self:GetRename(1288961), multiShotCount))
				self:ScheduleCallback(1288961, remainingSeconds + 2.5, function() self:MultiShot(2.5, true) end)
			end
		end
		return
	end
	prevMultiShot = now - offset
	prevMultiShotWasFallback = isFallback and true or false

	local multiShotText = CL.count:format(self:GetRename(1288961), multiShotCount)
	self:StopBar(multiShotText)
	self:Message(1288961, "yellow", multiShotText)
	multiShotCount = multiShotCount + 1
	multiShotCountInStage = multiShotCountInStage + 1
	if multiShotCountInStage == 1 then
		local remainingSeconds = 20.5 - offset
		self:Bar(1288961, remainingSeconds, CL.count:format(self:GetRename(1288961), multiShotCount))
		self:ScheduleCallback(1288961, remainingSeconds + 2.5, function() self:MultiShot(2.5, true) end)
	end
	self:PlaySound(1288961, "alert")
end

function mod:FieryArmaments(isFromLateCast)
	self:CancelCallback(1285990)
	self:CancelCallback(1288908)
	self:CancelCallback(HOWLING_WIND_CHECK_CALLBACK_ID)

	if isHowlingWindCastBarActive then
		self:StopCastBar(1285990, 2)
		isHowlingWindCastBarActive = false
	end
	nextFreezingArrowTime = 0

	local fieryText = self:GetRename("stages", 1)
	self:StopBar(CL.count:format(self:GetRename(1288850), freezingArrowCount))
	self:StopBar(CL.count:format(self:GetRename(1285990), howlingWindCount))
	self:StopBar(CL.count:format(self:GetRename(1288908), pierceArmorCount))
	if pierceArmorCountInStage == 1 then
		pierceArmorCount = pierceArmorCount + 1
	end
	pierceArmorCountInStage = 0
	self:StopBar(fieryText)

	self:SetStage(1)
	local now = GetTime()
	stageStartTime = isFromLateCast and (now - 12.0) or now
	multiShotCountInStage = 0
	serratedBarbCountInStage = 0
	prevHowlingWindWasFallback = false

	self:Message("stages", "cyan", fieryText, 1294270)
	self:PlaySound("stages", "long")

	local nextStageDelay = isFromLateCast and 33.0 or 45.0
	self:CDBar("stages", nextStageDelay, self:GetRename("stages", 2), 1294274)
	self:ScheduleCallback(STAGE_CALLBACK_ID, nextStageDelay + 1.6, function() self:FrostedArmaments() end)

	if not isFromLateCast then
		self:CDBar(1288961, 10.0, CL.count:format(self:GetRename(1288961), multiShotCount)) -- Multi-Shot
		self:ScheduleCallback(1288961, 14.5, function() self:MultiShot(3.6, true) end)
		if nextSerratedBarbTime > now then
			if nextSerratedBarbTime - now < 10.8 then
				nextSerratedBarbTime = now + 10.8
				self:CDBar(1287976, {10.8, 20.5}, CL.count:format(self:GetRename(1287976), serratedBarbCount))
			end
		else
			nextSerratedBarbTime = now + 10.8
			self:CDBar(1287976, 10.8, CL.count:format(self:GetRename(1287976), serratedBarbCount))
		end
	end
end

function mod:FrostedArmaments(isFromLateCast)
	self:CancelCallback(1288961)
	self:CancelCallback(HOWLING_WIND_CHECK_CALLBACK_ID)
	nextFreezingArrowTime = 0

	local frostedText = self:GetRename("stages", 2)
	self:StopBar(CL.count:format(self:GetRename(1288961), multiShotCount))
	self:StopBar(frostedText)

	self:SetStage(2)
	local now = GetTime()
	stageStartTime = isFromLateCast and (now - 8.1) or now
	freezingArrowCountInStage = 0
	howlingWindCountInStage = 0
	pierceArmorCountInStage = 0
	serratedBarbCountInStage = 0
	prevMultiShotWasFallback = false

	self:Message("stages", "cyan", frostedText, 1294274)
	self:PlaySound("stages", "long")

	local nextStageDelay = isFromLateCast and 36.9 or 45.0
	self:CDBar("stages", nextStageDelay, self:GetRename("stages", 1), 1294270)
	self:ScheduleCallback(STAGE_CALLBACK_ID, nextStageDelay + 1.6, function() self:FieryArmaments() end)

	if not isFromLateCast then
		self:CDBar(1288850, 5.6, CL.count:format(self:GetRename(1288850), freezingArrowCount)) -- Freezing Arrow

		self:CDBar(1285990, 9.8, CL.count:format(self:GetRename(1285990), howlingWindCount)) -- Howling Wind
		self:ScheduleCallback(1285990, 13.5, function() self:HowlingWind(2.6, true) end)

		self:Bar(1288908, 15.6, CL.count:format(self:GetRename(1288908), pierceArmorCount)) -- Pierce Armor
		self:ScheduleCallback(1288908, 15.6, function() self:PierceArmor() end)

		nextSerratedBarbTime = now + 15.0
		self:CDBar(1287976, 15.0, CL.count:format(self:GetRename(1287976), serratedBarbCount)) -- Serrated Barb
	end
end

function mod:FreezingArrow(offset) -- Traps
	offset = offset or 0
	local now = GetTime()
	if now - prevFreezingArrow < 10 then return end
	prevFreezingArrow = now - offset

	local freezingArrowText = CL.count:format(self:GetRename(1288850), freezingArrowCount)
	self:StopBar(freezingArrowText)
	self:Message(1288850, "cyan", freezingArrowText)
	self:PlaySound(1288850, "info")

	freezingArrowCount = freezingArrowCount + 1
	freezingArrowCountInStage = freezingArrowCountInStage + 1
	if freezingArrowCountInStage == 1 then
		self:CDBar(1288850, 16.0 - offset, CL.count:format(self:GetRename(1288850), freezingArrowCount))
	elseif freezingArrowCountInStage == 2 then
		local freezingArrowCooldown = 16.0 - offset
		nextFreezingArrowTime = now + freezingArrowCooldown
		self:CDBar(1288850, freezingArrowCooldown, CL.count:format(self:GetRename(1288850), freezingArrowCount))
	else
		nextFreezingArrowTime = 0
	end
end

function mod:HowlingWind(offset, isFallback) -- Winds
	offset = offset or 0
	self:CancelCallback(1285990)
	local now = GetTime()
	if now - prevHowlingWind < 15 then
		if not isFallback and prevHowlingWindWasFallback then
			prevHowlingWind = now - offset
			prevHowlingWindWasFallback = false
			if offset < 2.8 then
				self:CastBar(1285990, 3.0 - offset, 2)
				isHowlingWindCastBarActive = true
			end
			if howlingWindCountInStage == 1 then
				self:CDBar(1285990, 28.0 - offset, CL.count:format(self:GetRename(1285990), howlingWindCount))
				self:ScheduleCallback(1285990, 31.6 - offset, function() self:HowlingWind(2.5, true) end)
				if pierceArmorCountInStage == 0 then
					local pierceArmorDelay = 4.85 - offset
					if pierceArmorDelay > 0.2 then
						self:Bar(1288908, {pierceArmorDelay, 15.6}, CL.count:format(self:GetRename(1288908), pierceArmorCount))
						self:ScheduleCallback(1288908, pierceArmorDelay, function() self:PierceArmor() end)
					end
				end
			elseif howlingWindCountInStage == 2 then
				local postHowlingWindDelay = 3.0 - offset
				if postHowlingWindDelay > 0 and freezingArrowCountInStage == 2 and nextFreezingArrowTime > 0 and nextFreezingArrowTime - now < postHowlingWindDelay then
					nextFreezingArrowTime = now + postHowlingWindDelay
					self:CDBar(1288850, {postHowlingWindDelay, 16.0}, CL.count:format(self:GetRename(1288850), freezingArrowCount))
				end
			end
		end
		return
	end
	prevHowlingWind = now - offset
	prevHowlingWindWasFallback = isFallback and true or false

	local howlingWindText = CL.count:format(self:GetRename(1285990), howlingWindCount)
	self:StopBar(howlingWindText)
	self:Message(1285990, "orange", howlingWindText)
	if not isFallback and offset < 2.8 then
		self:CastBar(1285990, 3.0 - offset, 2)
		isHowlingWindCastBarActive = true
	end
	self:PlaySound(1285990, "warning")

	howlingWindCount = howlingWindCount + 1
	howlingWindCountInStage = howlingWindCountInStage + 1
	if howlingWindCountInStage == 1 then
		self:CDBar(1285990, 28.0 - offset, CL.count:format(self:GetRename(1285990), howlingWindCount))
		self:ScheduleCallback(1285990, 31.6 - offset, function() self:HowlingWind(2.5, true) end)
		if not isFallback and pierceArmorCountInStage == 0 then
			local pierceArmorDelay = 4.85 - offset
			if pierceArmorDelay > 0.2 then
				self:Bar(1288908, {pierceArmorDelay, 15.6}, CL.count:format(self:GetRename(1288908), pierceArmorCount))
				self:ScheduleCallback(1288908, pierceArmorDelay, function() self:PierceArmor() end)
			end
		end
	elseif howlingWindCountInStage == 2 then
		local postHowlingWindDelay = 3.0 - offset
		if postHowlingWindDelay > 0 and freezingArrowCountInStage == 2 and nextFreezingArrowTime > 0 and nextFreezingArrowTime - now < postHowlingWindDelay then
			nextFreezingArrowTime = now + postHowlingWindDelay
			self:CDBar(1288850, {postHowlingWindDelay, 16.0}, CL.count:format(self:GetRename(1288850), freezingArrowCount))
		end
	end
end

function mod:PierceArmor() -- Tank Debuff
	self:CancelCallback(1288908)
	local pierceArmorText = CL.count:format(self:GetRename(1288908), pierceArmorCount)
	self:StopBar(pierceArmorText)
	self:Message(1288908, "purple", pierceArmorText)
	self:PlaySound(1288908, "info")

	pierceArmorCount = pierceArmorCount + 1
	pierceArmorCountInStage = pierceArmorCountInStage + 1
	if pierceArmorCountInStage == 1 then
		self:CDBar(1288908, {20.5, nil, 10}, CL.count:format(self:GetRename(1288908), pierceArmorCount))
	end
end
