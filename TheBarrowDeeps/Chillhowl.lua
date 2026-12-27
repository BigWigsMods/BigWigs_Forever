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
local activeCast = {
	start = nil,
	units = {},
	spellID = nil,
}
local activeCastBarSpellID = nil
local registeredTargetUnits = {}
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
	[1302770] = {1302770, CL.cast:format(mod:SpellName(1302770)), notes = {CL.generalNote, CL.castTimerNote}, original = false}, -- Snowlder Toss
	[1302882] = {CL.pull_in, CL.cast:format(CL.pull_in), notes = {CL.generalNote, CL.castTimerNote}, original = {1302882, CL.cast:format(mod:SpellName(1302882))}}, -- Frigid Squall (Pull In)
	[1304936] = {CL.smash, CL.cast:format(CL.smash), notes = {CL.generalNote, CL.castTimerNote}, original = {1304936, CL.cast:format(mod:SpellName(1304936))}}, -- Furious Smash (Smash)
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1302609, soundOnApplied = "none", soundOnAppliedDose = "none", note = CL.tank_debuff}, -- Bitter Cold (Tank Debuff)
	{1305338, soundOnApplied = "underyou", note = CL.pools, tip = CL.debuffUnderYouNote}, -- Snowdrift (Pools)
	{1311628, soundOnApplied = "none"}, -- Blizzard
})

function mod:GetOptions()
	return {
		{1302623, "TANK_HEALER"}, -- Rime Slam (Tank Hit)
		{1302770, "CASTBAR", "ME_ONLY_EMPHASIZE"}, -- Snowlder Toss
		{1302882, "CASTBAR"}, -- Frigid Squall (Pull In)
		{1304936, "CASTBAR"}, -- Furious Smash (Smash)
	}
end

--------------------------------------------------------------------------------
-- Initialization
--

function mod:OnEncounterStart()
	castCollector = {}
	castSpellIDs = {}
	activeCast = { units = {} }
	activeCastBarSpellID = nil
	registeredTargetUnits = {}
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
		mod:CancelCallback(1302770)
		unregisterTargetUnitEvents()
		activeCast = { start = nil, units = {}, spellID = nil }
		if activeCastBarSpellID then
			mod:StopCastBar(activeCastBarSpellID, 2)
			activeCastBarSpellID = nil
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
		if activeCast.start and now - activeCast.start < 2.0 then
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

	if activeCast.start and now - activeCast.start < 0.8 then
		castCollector[castBarID] = activeCast.start
		castSpellIDs[castBarID] = activeCast.spellID
		activeCast.units[castBarID] = unit
		if not activeCast.spellID and now - activeCast.start < 0.6 and not registeredTargetUnits[unit] then
			registeredTargetUnits[unit] = true
			self:RegisterUnitEvent("UNIT_TARGET", nil, unit)
		end
		return
	end

	self:CancelCallback(1302770)
	unregisterTargetUnitEvents()
	castCollector = { [castBarID] = now }
	castSpellIDs = {}
	activeCast = { start = now, units = { [castBarID] = unit }, spellID = nil }
	activeCastBarSpellID = nil

	local isNearFrigidSquallEnd = (prevFrigidSquallEnd > 0 and now - prevFrigidSquallEnd < 0.8) or (prevFrigidSquall > 0 and now - prevFrigidSquall >= 9.0 and now - prevFrigidSquall <= 10.8)
	if isNearFrigidSquallEnd and (prevFuriousSmash == 0 or now - prevFuriousSmash > 40) then
		castSpellIDs[castBarID] = 1304936
		activeCast.spellID = 1304936
		self:FuriousSmash(0)
	elseif (prevSnowlderToss == 0 and now - pullTime < 14.5) or (prevSnowlderToss > 0 and now - prevSnowlderToss < 20.0) or (prevFrigidSquall > 0 and now - prevFrigidSquall < 17.5) then
		castSpellIDs[castBarID] = 1302623
		activeCast.spellID = 1302623
		self:RimeSlam(0, unit)
	elseif prevRimeSlam > 0 and now - prevRimeSlam < 8.8 then
		castSpellIDs[castBarID] = 1302770
		activeCast.spellID = 1302770
		self:SnowlderToss(0, unit)
	else
		registeredTargetUnits[unit] = true
		self:RegisterUnitEvent("UNIT_TARGET", nil, unit)
		self:ScheduleCallback(1302770, 1.25, function() self:CheckSnowlderToss() end)
	end
end

function mod:UNIT_TARGET(_, unit)
	if not activeCast.start or activeCast.spellID then
		unregisterTargetUnitEvents()
		return
	end
	local elapsed = GetTime() - activeCast.start
	if elapsed > 0.6 then
		unregisterTargetUnitEvents()
		return
	end
	if elapsed < 0.15 then return end
	local isMatchedCastUnit = false
	for trackedCastBarID, trackedUnit in next, activeCast.units do
		if trackedUnit == unit and self:UnitCastBarID(unit) == trackedCastBarID then
			isMatchedCastUnit = true
			break
		end
	end
	if not isMatchedCastUnit or not UnitExists(unit .. "target") then return end
	self:CancelCallback(1302770)
	unregisterTargetUnitEvents()
	activeCast.spellID = 1302770
	for trackedCastBarID in next, activeCast.units do
		castSpellIDs[trackedCastBarID] = 1302770
	end
	self:SnowlderToss(elapsed, unit)
end

function mod:CheckSnowlderToss()
	unregisterTargetUnitEvents()
	if not activeCast.start or activeCast.spellID then return end
	local unit = getActiveCastUnit()
	if not unit then
		activeCast = { start = nil, units = {}, spellID = nil }
		return
	end
	activeCast.spellID = 1302770
	for trackedCastBarID in next, activeCast.units do
		castSpellIDs[trackedCastBarID] = 1302770
	end
	local elapsed = GetTime() - activeCast.start
	self:SnowlderToss(elapsed, unit)
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local castStart = castCollector[castBarID]
	local castSpellID = castSpellIDs[castBarID]
	local isActiveCast = activeCast.units[castBarID] or (castStart and activeCast.start == castStart)
	if isActiveCast then
		self:CancelCallback(1302770)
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
		if castDuration >= 1.25 then
			if prevSnowlderToss == 0 or now - prevSnowlderToss > 15 then
				self:SnowlderToss(castDuration, unit)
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

function mod:RimeSlam(offset, unit) -- Tank Hit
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

function mod:SnowlderToss(offset, unit)
	offset = offset or 0
	local now = GetTime()
	if prevSnowlderToss > 0 and now - prevSnowlderToss < 15 then return end
	prevSnowlderToss = now - offset

	local snowlderTossText = CL.count:format(self:GetRename(1302770), snowlderTossCount)
	self:StopBar(snowlderTossText)
	self:SecretTargetMessage(1302770, "orange", unit, snowlderTossText)
	local remaining = 1.5 - offset
	if remaining > 0.3 then
		self:CastBar(1302770, remaining, 2)
		activeCastBarSpellID = 1302770
	end
	snowlderTossCount = snowlderTossCount + 1
	self:CDBar(1302770, 20.5 - offset, CL.count:format(self:GetRename(1302770), snowlderTossCount))
	self:PlaySound(1302770, "alert")
end

function mod:FrigidSquall() -- Pull In
	prevFrigidSquall = GetTime()

	self:CDBar(1302623, 11.2, CL.count:format(self:GetRename(1302623), rimeSlamCount))
	self:CDBar(1302770, 18.0, CL.count:format(self:GetRename(1302770), snowlderTossCount))

	local frigidSquallText = CL.count:format(self:GetRename(1302882), frigidSquallCount)
	self:StopBar(frigidSquallText)
	self:Message(1302882, "cyan", frigidSquallText)
	self:CastBar(1302882, 10, 2)

	self:Bar(1304936, 10, CL.count:format(self:GetRename(1304936), furiousSmashCount))

	frigidSquallCount = frigidSquallCount + 1
	self:CDBar(1302882, 50.0, CL.count:format(self:GetRename(1302882), frigidSquallCount))
	self:PlaySound(1302882, "long")
end

function mod:FuriousSmash(offset) -- Smash
	offset = offset or 0
	local now = GetTime()
	if prevFuriousSmash > 0 and now - prevFuriousSmash < 40 then return end
	prevFuriousSmash = now - offset

	local furiousSmashText = CL.count:format(self:GetRename(1304936), furiousSmashCount)
	self:StopBar(furiousSmashText)
	self:Message(1304936, "red", furiousSmashText)
	local remaining = 1 - offset
	if remaining > 0.3 then
		self:CastBar(1304936, remaining, 2)
		activeCastBarSpellID = 1304936
	end
	furiousSmashCount = furiousSmashCount + 1
	self:PlaySound(1304936, "alarm")
end
