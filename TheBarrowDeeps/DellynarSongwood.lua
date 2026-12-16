--------------------------------------------------------------------------------
-- Module Declaration
--

local mod, CL = BigWigs:NewBoss("Del'lynar Songwood", 3052)
if not mod then return end
mod:RegisterEnableMob(259911) -- Del'lynar Songwood
mod:SetEncounterID(3487)
mod:SetAllowWin(true)

--------------------------------------------------------------------------------
-- Locals
--

local RAID_TARGET_POLL_CALLBACK_ID = 1
local RAID_UNIT_TO_TARGET = {}
for i = 1, 40 do
	RAID_UNIT_TO_TARGET["raid" .. i] = "raid" .. i .. "target"
end

local castCollector = {}
local castHandled = {}
local activeCastStart = nil
local activeCastUnits = {}
local activeCastHandled = nil
local activeCastBarMsg = nil
local polledBossUnits = {}
local polledBossUnit = nil
local polledBossCastBarID = nil
local polledBossCastStart = nil
local polledBossCastHandled = nil
local polledBossIgnoredCastBarID = nil
local arcaneOrbCount = 1
local runicTempestCount = 0
local inexorableAdvanceCount = 0
local prevArcaneOrb = 0

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "Del'lynar Songwood",
})
mod.displayName = L.bossName

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	[1295752] = {CL.orb}, -- Arcane Orb (Orb)
	[1296873] = {1296873}, -- Runic Tempest
	[1297898] = {1297898}, -- Inexorable Advance
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1295651, soundOnApplied = "warning"}, -- Runic Tempest
	{1297904, soundOnApplied = "underyou", tip = CL.debuffUnderYouNote}, -- Overflowing Mana
	{1298674, soundOnApplied = "info", tip = CL.debuffHitByCastNote:format(mod:SpellName(1295752))}, -- Arcane Vulnerability
})

function mod:GetOptions()
	return {
		{1295752, "CASTBAR", "ME_ONLY_EMPHASIZE"}, -- Arcane Orb
		1296873, -- Runic Tempest
		1297898, -- Inexorable Advance (using 1297898 for icon instead of 1296945)
	}
end

--------------------------------------------------------------------------------
-- Initialization
--

local function pollRaidTargetsCallback()
	mod:PollRaidTargets()
end

local function scanRaidTargets()
	polledBossUnits = {}
	local targetList, count = mod:GetTargetList()
	for i = 44, count do
		local scanUnit = targetList[i]
		if UnitCanAttack("player", scanUnit) and mod:UnitLevel(scanUnit) == -1 and not UnitIsDead(scanUnit) then
			polledBossUnits[scanUnit] = true
		end
	end
	if next(polledBossUnits) then
		mod:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
	else
		mod:CancelCallback(RAID_TARGET_POLL_CALLBACK_ID)
	end
end

function mod:OnEncounterStart()
	castCollector = {}
	castHandled = {}
	activeCastStart = nil
	activeCastUnits = {}
	activeCastHandled = nil
	activeCastBarMsg = nil
	polledBossUnits = {}
	polledBossUnit = nil
	polledBossCastBarID = nil
	polledBossCastStart = nil
	polledBossCastHandled = nil
	polledBossIgnoredCastBarID = nil
	arcaneOrbCount = 1
	runicTempestCount = 0
	inexorableAdvanceCount = 0
	prevArcaneOrb = 0

	local orbText = CL.count:format(self:GetRename(1295752), arcaneOrbCount)
	self:CDBar(1295752, 18.0, orbText) -- Arcane Orb
	local tempestText = CL.count:format(self:GetRename(1296873), 1)
	self:Bar(1296873, 25.1, tempestText) -- Runic Tempest
	local advanceText = CL.count:format(self:GetRename(1297898), 1)
	self:Bar(1297898, 46.1, advanceText) -- Inexorable Advance

	scanRaidTargets()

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
		end
		activeCastUnits[trackedCastBarID] = nil
		castCollector[trackedCastBarID] = nil
		castHandled[trackedCastBarID] = nil
	end
	activeCastStart = nil
	activeCastUnits = {}
	activeCastHandled = nil
	return nil
end

local function clearCastEntry(castBarID)
	if not castBarID then return end
	local castStart = castCollector[castBarID]
	castCollector[castBarID] = nil
	castHandled[castBarID] = nil
	activeCastUnits[castBarID] = nil
	if castStart and activeCastStart == castStart then
		if getActiveCastUnit() then
			return
		end
		if activeCastBarMsg then
			mod:StopCastBar(activeCastBarMsg)
			activeCastBarMsg = nil
		end
		castCollector = {}
		castHandled = {}
	end
end

local function stopEncounterBars()
	local orbText = CL.count:format(mod:GetRename(1295752), arcaneOrbCount)
	mod:StopBar(orbText)
	local tempestText = CL.count:format(mod:GetRename(1296873), runicTempestCount > 0 and runicTempestCount or 1)
	mod:StopBar(tempestText)
	local advanceText = CL.count:format(mod:GetRename(1297898), inexorableAdvanceCount > 0 and inexorableAdvanceCount or 1)
	mod:StopBar(advanceText)
end

local function handleBossCastStart(now, offset, unit)
	if UnitSpellTargetName(unit) ~= nil then
		local castStart = now - offset
		if prevArcaneOrb == 0 or castStart - prevArcaneOrb > 15 then
			mod:ArcaneOrb(offset, unit)
			return 1295752
		end
	else
		stopEncounterBars()
		return 1297971
	end
	return nil
end

function mod:UNIT_SPELLCAST_START(_, unit, castGUID, _, castBarID)
	if not castBarID or castCollector[castBarID] or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

	local now = GetTime()
	if not castGUID then
		if activeCastStart and now - activeCastStart < 4.5 then
			castCollector[castBarID] = activeCastStart
			castHandled[castBarID] = activeCastHandled
			activeCastUnits[castBarID] = unit
		elseif polledBossCastStart and now - polledBossCastStart < 4.5 then
			activeCastStart = polledBossCastStart
			activeCastUnits = { [castBarID] = unit }
			activeCastHandled = polledBossCastHandled
			castCollector = { [castBarID] = polledBossCastStart }
			castHandled = { [castBarID] = polledBossCastHandled }
			polledBossCastStart = nil
			polledBossCastHandled = nil
		end
		return
	end

	if activeCastStart and now - activeCastStart < 0.8 then
		castCollector[castBarID] = activeCastStart
		castHandled[castBarID] = activeCastHandled
		activeCastUnits[castBarID] = unit
		return
	end

	if polledBossCastStart and now - polledBossCastStart < 0.8 and polledBossCastHandled then
		activeCastStart = polledBossCastStart
		activeCastUnits = { [castBarID] = unit }
		activeCastHandled = polledBossCastHandled
		castCollector = { [castBarID] = polledBossCastStart }
		castHandled = { [castBarID] = polledBossCastHandled }
		polledBossCastStart = nil
		polledBossCastHandled = nil
		return
	end
	polledBossCastStart = nil
	polledBossCastHandled = nil

	activeCastStart = now
	activeCastUnits = { [castBarID] = unit }
	activeCastHandled = nil
	activeCastBarMsg = nil
	castCollector = { [castBarID] = now }
	castHandled = {}

	local handled = handleBossCastStart(now, 0, unit)
	activeCastHandled = handled
	castHandled[castBarID] = handled
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local castStart = castCollector[castBarID]
	if not castStart then return end
	local handled = castHandled[castBarID]
	activeCastStart = nil
	activeCastUnits = {}
	activeCastHandled = nil
	activeCastBarMsg = nil
	castCollector = {}
	castHandled = {}
	if handled then return end

	local castDuration = GetTime() - castStart
	if castDuration >= 2.8 and castDuration < 4.2 and UnitSpellTargetName(unit) ~= nil then
		self:ArcaneOrb(castDuration, unit)
	end
end

function mod:UNIT_SPELLCAST_STOP(_, _, _, _, castBarID)
	clearCastEntry(castBarID)
end

function mod:UNIT_SPELLCAST_INTERRUPTED(_, _, _, _, _, castBarID)
	clearCastEntry(castBarID)
end

function mod:UNIT_TARGET(_, unit)
	local targetUnit = RAID_UNIT_TO_TARGET[unit]
	if not targetUnit then return end

	if UnitCanAttack("player", targetUnit) and self:UnitLevel(targetUnit) == -1 and not UnitIsDead(targetUnit) then
		polledBossUnits[targetUnit] = true
		if not self:HasCallback(RAID_TARGET_POLL_CALLBACK_ID) then
			self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
		end
	else
		polledBossUnits[targetUnit] = nil
	end
end

function mod:PollRaidTargets()
	local now = GetTime()
	if activeCastStart and getActiveCastUnit() then
		polledBossCastStart = nil
		polledBossCastHandled = nil
		if polledBossUnit and UnitCanAttack("player", polledBossUnit) and self:UnitLevel(polledBossUnit) == -1 and not UnitIsDead(polledBossUnit) then
			local _, _, _, _, _, _, _, _, _, nativeCastBarID = UnitCastingInfo(polledBossUnit)
			polledBossCastBarID = nativeCastBarID
			polledBossIgnoredCastBarID = nativeCastBarID
		end
	else
		local bossValid = polledBossUnit and UnitCanAttack("player", polledBossUnit) and self:UnitLevel(polledBossUnit) == -1 and not UnitIsDead(polledBossUnit)
		if not bossValid then
			if polledBossUnit then
				polledBossUnits[polledBossUnit] = nil
			end
			local newBossUnit = nil
			for scanUnit in next, polledBossUnits do
				if UnitCanAttack("player", scanUnit) and self:UnitLevel(scanUnit) == -1 and not UnitIsDead(scanUnit) then
					newBossUnit = scanUnit
					break
				end
				polledBossUnits[scanUnit] = nil
			end
			if newBossUnit then
				local _, _, _, _, _, _, _, _, _, newCastBarID = UnitCastingInfo(newBossUnit)
				polledBossUnit = newBossUnit
				if polledBossCastStart then
					if newCastBarID then
						polledBossCastBarID = newCastBarID
					end
				else
					polledBossCastBarID = newCastBarID
					polledBossIgnoredCastBarID = newCastBarID
				end
			else
				polledBossUnit = nil
				polledBossCastBarID = nil
				polledBossCastStart = nil
				polledBossCastHandled = nil
				polledBossIgnoredCastBarID = nil
			end
		end

		if polledBossUnit then
			local _, _, _, _, _, _, _, _, _, currentCastBarID = UnitCastingInfo(polledBossUnit)
			if currentCastBarID then
				if currentCastBarID ~= polledBossIgnoredCastBarID then
					if not polledBossCastStart then
						polledBossCastStart = now - 0.1
						polledBossCastBarID = currentCastBarID
						polledBossCastHandled = handleBossCastStart(now, 0.1, polledBossUnit)
					elseif currentCastBarID ~= polledBossCastBarID then
						polledBossCastBarID = currentCastBarID
					end
				end
			else
				polledBossIgnoredCastBarID = nil
				if polledBossCastStart then
					local castDuration = (now - 0.1) - polledBossCastStart
					local elapsedFromStart = now - polledBossCastStart
					local wasHandled = polledBossCastHandled
					polledBossCastStart = nil
					polledBossCastBarID = nil
					polledBossCastHandled = nil
					activeCastBarMsg = nil
					if not wasHandled and castDuration >= 2.8 and castDuration < 4.2 and UnitSpellTargetName(polledBossUnit) ~= nil then
						self:ArcaneOrb(elapsedFromStart, polledBossUnit)
					end
				end
			end
		end
	end

	if next(polledBossUnits) then
		self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
	end
end

function mod:ArcaneOrb(offset, unit)
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevArcaneOrb > 0 and castStart - prevArcaneOrb < 15 then return end
	local isFirstOrbInCycle = prevArcaneOrb == 0 or castStart - prevArcaneOrb >= 27.0
	prevArcaneOrb = castStart

	local orbRename = self:GetRename(1295752)
	local msg = CL.count:format(orbRename, arcaneOrbCount)
	self:StopBar(msg)
	self:SecretTargetMessage(1295752, "red", unit, msg)
	if offset < 3.0 then
		self:CastBar(1295752, 3.5 - offset, msg)
		activeCastBarMsg = msg
	end
	self:PlaySound(1295752, "warning")

	arcaneOrbCount = arcaneOrbCount + 1
	local nextOrbText = CL.count:format(orbRename, arcaneOrbCount)
	if isFirstOrbInCycle then
		self:CDBar(1295752, 20.2 - offset, nextOrbText)
		runicTempestCount = runicTempestCount + 1
		local tempestText = CL.count:format(self:GetRename(1296873), runicTempestCount)
		self:Bar(1296873, 6.1 - offset, tempestText)
		inexorableAdvanceCount = inexorableAdvanceCount + 1
		local advanceText = CL.count:format(self:GetRename(1297898), inexorableAdvanceCount)
		self:Bar(1297898, 27.9 - offset, advanceText)
	else
		self:CDBar(1295752, 34.0 - offset, nextOrbText)
		local advanceText = CL.count:format(self:GetRename(1297898), inexorableAdvanceCount)
		self:Bar(1297898, 6.1 - offset, advanceText)
	end
end
