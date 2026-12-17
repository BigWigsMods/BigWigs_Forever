--------------------------------------------------------------------------------
-- Module Declaration
--

local mod, CL = BigWigs:NewBoss("Chillhowl", 3052)
if not mod then return end
mod:RegisterEnableMob(259867) -- Chillhowl
mod:SetEncounterID(3491)
mod:SetAllowWin(true)

--------------------------------------------------------------------------------
-- Locals
--

local castCollector = {}
local castSpellIDs = {}
local activeCastStart = nil
local activeCastUnits = {}
local activeCastSpellID = nil
local activeCastBarText = nil
local pullTime = 0
local rimeSlamCount = 1
local snowlderTossCount = 1
local frigidSquallCount = 1
local furiousSmashCount = 1
local prevRimeSlam = 0
local prevSnowlderToss = 0
local prevFrigidSquall = 0
local prevFrigidSquallEnd = 0
local prevFuriousSmash = 0

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "Chillhowl",
})
mod.displayName = L.bossName

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	[1302623] = {CL.tank_hit}, -- Rime Slam (Tank Hit)
	[1302770] = {1302770}, -- Snowlder Toss
	[1302882] = {CL.pull_in}, -- Frigid Squall (Pull In)
	[1304936] = {CL.smash}, -- Furious Smash (Smash)
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1302609, soundOnApplied = "info", soundOnAppliedDose = "none", note = CL.tank_debuff}, -- Bitter Cold
	{1305338, soundOnApplied = "underyou", tip = CL.debuffUnderYouNote}, -- Snowdrift
	{1311628, soundOnApplied = "none"}, -- Blizzard
})

function mod:GetOptions()
	return {
		{1302623, "TANK_HEALER"}, -- Rime Slam
		{1302770, "CASTBAR"}, -- Snowlder Toss
		{1302882, "CASTBAR"}, -- Frigid Squall
		{1304936, "CASTBAR"}, -- Furious Smash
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
	rimeSlamCount = 1
	snowlderTossCount = 1
	frigidSquallCount = 1
	furiousSmashCount = 1
	prevRimeSlam = 0
	prevSnowlderToss = 0
	prevFrigidSquall = 0
	prevFrigidSquallEnd = 0
	prevFuriousSmash = 0

	pullTime = GetTime()

	self:CDBar(1302623, 8.0, CL.count:format(self:GetRename(1302623), rimeSlamCount)) -- Rime Slam
	self:CDBar(1302770, 15.1, CL.count:format(self:GetRename(1302770), snowlderTossCount)) -- Snowlder Toss
	self:CDBar(1302882, 30.4, CL.count:format(self:GetRename(1302882), frigidSquallCount)) -- Frigid Squall

	self:RegisterEvent("UNIT_SPELLCAST_START")
	self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	self:RegisterEvent("UNIT_SPELLCAST_STOP")
	self:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED")
	self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_START")
	self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_STOP")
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
		mod:CancelCallback(1302770)
		activeCastStart = nil
		activeCastUnits = {}
		activeCastSpellID = nil
		if activeCastBarText then
			mod:StopCastBar(activeCastBarText)
			activeCastBarText = nil
		end
	end
end

function mod:UNIT_SPELLCAST_CHANNEL_START(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local now = GetTime()
	if prevFrigidSquall > 0 and now - prevFrigidSquall < 40 then return end
	self:FrigidSquall()
end

function mod:UNIT_SPELLCAST_CHANNEL_STOP(_, unit, _, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local now = GetTime()
	if prevFrigidSquall > 0 and now - prevFrigidSquall >= 8.5 and (prevFrigidSquallEnd == 0 or now - prevFrigidSquallEnd > 40) then
		prevFrigidSquallEnd = now
	end
end

function mod:UNIT_SPELLCAST_START(_, unit, castGUID, _, castBarID)
	if not castBarID or castCollector[castBarID] or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

	local now = GetTime()
	if not castGUID then
		if activeCastStart and now - activeCastStart < 2.0 then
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

	self:CancelCallback(1302770)
	castCollector = { [castBarID] = now }
	castSpellIDs = {}
	activeCastStart = now
	activeCastUnits = { [castBarID] = unit }
	activeCastSpellID = nil
	activeCastBarText = nil

	local isNearFrigidSquallEnd = (prevFrigidSquallEnd > 0 and now - prevFrigidSquallEnd < 0.8) or (prevFrigidSquall > 0 and now - prevFrigidSquall >= 9.0 and now - prevFrigidSquall <= 10.8)
	if isNearFrigidSquallEnd and (prevFuriousSmash == 0 or now - prevFuriousSmash > 40) then
		castSpellIDs[castBarID] = 1304936
		activeCastSpellID = 1304936
		self:FuriousSmash(0)
	elseif (prevSnowlderToss == 0 and now - pullTime < 14.5) or (prevSnowlderToss > 0 and now - prevSnowlderToss < 20.0) or (prevFrigidSquall > 0 and now - prevFrigidSquall < 17.5) then
		castSpellIDs[castBarID] = 1302623
		activeCastSpellID = 1302623
		self:RimeSlam(0, unit)
	elseif prevRimeSlam > 0 and now - prevRimeSlam < 8.8 then
		castSpellIDs[castBarID] = 1302770
		activeCastSpellID = 1302770
		self:SnowlderToss(0)
	else
		self:ScheduleCallback(1302770, 1.25, function() self:CheckSnowlderToss() end)
	end
end

function mod:CheckSnowlderToss()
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
	activeCastSpellID = 1302770
	for trackedCastBarID in next, activeCastUnits do
		castSpellIDs[trackedCastBarID] = 1302770
	end
	local elapsed = GetTime() - activeCastStart
	self:SnowlderToss(elapsed)
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local castStart = castCollector[castBarID]
	local castSpellID = castSpellIDs[castBarID]
	if activeCastUnits[castBarID] or (castStart and activeCastStart == castStart) then
		self:CancelCallback(1302770)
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
		if castDuration >= 1.25 then
			if prevSnowlderToss == 0 or now - prevSnowlderToss > 15 then
				self:SnowlderToss(castDuration)
			end
		else
			if prevRimeSlam == 0 or now - prevRimeSlam > 6 then
				self:RimeSlam(castDuration, unit)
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

function mod:RimeSlam(offset, unit)
	offset = offset or 0
	local now = GetTime()
	if prevRimeSlam > 0 and now - prevRimeSlam < 6 then return end
	prevRimeSlam = now - offset

	local rimeSlamText = CL.count:format(self:GetRename(1302623), rimeSlamCount)
	self:StopBar(rimeSlamText)
	self:SecretTargetMessage(1302623, "purple", unit, rimeSlamText)
	rimeSlamCount = rimeSlamCount + 1
	self:CDBar(1302623, 9.0 - offset, CL.count:format(self:GetRename(1302623), rimeSlamCount))
	self:PlaySound(1302623, "info")
end

function mod:SnowlderToss(offset)
	offset = offset or 0
	local now = GetTime()
	if prevSnowlderToss > 0 and now - prevSnowlderToss < 15 then return end
	prevSnowlderToss = now - offset

	local snowlderTossText = CL.count:format(self:GetRename(1302770), snowlderTossCount)
	self:StopBar(snowlderTossText)
	self:Message(1302770, "orange", snowlderTossText)
	local remaining = 1.5 - offset
	if remaining > 0.3 then
		self:CastBar(1302770, remaining, snowlderTossText)
		activeCastBarText = snowlderTossText
	end
	snowlderTossCount = snowlderTossCount + 1
	self:CDBar(1302770, 20.5 - offset, CL.count:format(self:GetRename(1302770), snowlderTossCount))
	self:PlaySound(1302770, "alert")
end

function mod:FrigidSquall()
	prevFrigidSquall = GetTime()

	self:CDBar(1302623, 11.2, CL.count:format(self:GetRename(1302623), rimeSlamCount))
	self:CDBar(1302770, 18.0, CL.count:format(self:GetRename(1302770), snowlderTossCount))

	local frigidSquallText = CL.count:format(self:GetRename(1302882), frigidSquallCount)
	self:StopBar(frigidSquallText)
	self:Message(1302882, "cyan", frigidSquallText)
	self:CastBar(1302882, 10, frigidSquallText)

	self:Bar(1304936, 10, CL.count:format(self:GetRename(1304936), furiousSmashCount))

	frigidSquallCount = frigidSquallCount + 1
	self:CDBar(1302882, 50.0, CL.count:format(self:GetRename(1302882), frigidSquallCount))
	self:PlaySound(1302882, "long")
end

function mod:FuriousSmash(offset)
	offset = offset or 0
	local now = GetTime()
	if prevFuriousSmash > 0 and now - prevFuriousSmash < 40 then return end
	prevFuriousSmash = now - offset

	local furiousSmashText = CL.count:format(self:GetRename(1304936), furiousSmashCount)
	self:StopBar(furiousSmashText)
	self:Message(1304936, "red", furiousSmashText)
	local remaining = 1 - offset
	if remaining > 0.3 then
		self:CastBar(1304936, remaining, furiousSmashText)
		activeCastBarText = furiousSmashText
	end
	furiousSmashCount = furiousSmashCount + 1
	self:PlaySound(1304936, "alarm")
end
