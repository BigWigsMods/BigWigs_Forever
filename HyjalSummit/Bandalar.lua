--------------------------------------------------------------------------------
-- Module Declaration
--

local mod, CL = BigWigs:NewBoss("Bandalar, Summit Guardian", 2981)
if not mod then return end
mod:RegisterEnableMob(249790) -- Bandalar, Summit Guardian
mod:SetEncounterID(3337)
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
local activeChannelCastBarIDs = {}
local activeForceOfNatureCastBarMsg = nil
local polledBossUnits = {}
local polledBossUnit = nil
local polledBossCastBarID = nil
local polledBossCastStart = nil
local polledBossCastHandled = nil
local polledBossIgnoredCastBarID = nil
local polledBossChannelStart = nil
local encounterStartTime = 0
local wildSlashCount = 1
local forceOfNatureCount = 1
local entanglingRootsCount = 1
local heavensWrathCount = 1
local prevWildSlash = 0
local nextWildSlashTime = 0
local prevForceOfNature = 0
local prevEntanglingRoots = 0
local prevHeavensWrath = 0
local prevForceOfNatureWasFallback = false
local prevEntanglingRootsWasFallback = false
local prevHeavensWrathWasFallback = false

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "Bandalar, Summit Guardian",
})
mod.displayName = L.bossName

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	[1250494] = {CL.frontal_cone}, -- Wild Slash (Frontal Cone)
	[1250316] = {1250316}, -- Force of Nature
	[1250381] = {1250381}, -- Entangling Roots
	[1250387] = {CL.bombs}, -- Heaven's Wrath (Bombs)
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1250387, soundOnApplied = "warning"}, -- Heaven's Wrath
	{1250381, soundOnApplied = "alarm", dispel = "magic", mechanic = "rooted"}, -- Entangling Roots
})

function mod:GetOptions()
	return {
		1250494, -- Wild Slash
		{1250316, "CASTBAR"}, -- Force of Nature
		{1250381, "CASTBAR"}, -- Entangling Roots
		{1250387, "CASTBAR"}, -- Heaven's Wrath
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
	activeChannelCastBarIDs = {}
	activeForceOfNatureCastBarMsg = nil
	polledBossUnits = {}
	polledBossUnit = nil
	polledBossCastBarID = nil
	polledBossCastStart = nil
	polledBossCastHandled = nil
	polledBossIgnoredCastBarID = nil
	polledBossChannelStart = nil
	encounterStartTime = GetTime()
	wildSlashCount = 1
	forceOfNatureCount = 1
	entanglingRootsCount = 1
	heavensWrathCount = 1
	prevWildSlash = 0
	nextWildSlashTime = encounterStartTime + 10.3
	prevForceOfNature = 0
	prevEntanglingRoots = 0
	prevHeavensWrath = 0
	prevForceOfNatureWasFallback = false
	prevEntanglingRootsWasFallback = false
	prevHeavensWrathWasFallback = false

	local wildSlashText = CL.count:format(self:GetRename(1250494), wildSlashCount)
	local forceOfNatureText = CL.count:format(self:GetRename(1250316), forceOfNatureCount)
	local entanglingRootsText = CL.count:format(self:GetRename(1250381), entanglingRootsCount)
	local heavensWrathText = CL.count:format(self:GetRename(1250387), heavensWrathCount)

	self:CDBar(1250494, 10.3, wildSlashText) -- Wild Slash
	self:Bar(1250316, 20.6, forceOfNatureText) -- Force of Nature
	self:Bar(1250381, 45.9, entanglingRootsText) -- Entangling Roots
	self:Bar(1250387, 49.5, heavensWrathText) -- Heaven's Wrath

	self:ScheduleCallback(1250316, 22.6, function() self:ForceOfNature(2.0, false, true) end)
	self:ScheduleCallback(1250381, 47.9, function() self:EntanglingRoots(2.0, false, true) end)
	self:ScheduleCallback(1250387, 51.4, function() self:HeavensWrath(1.9, false, true) end)

	scanRaidTargets()

	self:RegisterEvent("UNIT_SPELLCAST_START")
	self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	self:RegisterEvent("UNIT_SPELLCAST_STOP")
	self:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED")
	self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_START")
	self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_STOP")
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

local function extendWildSlashBar(minRemaining, now)
	if minRemaining > 0 and nextWildSlashTime - now < minRemaining then
		nextWildSlashTime = now + minRemaining
		local wildSlashText = CL.count:format(mod:GetRename(1250494), wildSlashCount)
		mod:CDBar(1250494, {minRemaining, 16.6}, wildSlashText)
	end
end

local function onBossCastStart(now, offset, unit, isNative)
	local castTime = now - offset
	if castTime - encounterStartTime < 20.0 then
		if castTime - prevWildSlash > 10 then
			mod:WildSlash(offset)
			return 1250494
		end
		return nil
	end

	local anchor = prevForceOfNature > 0 and prevForceOfNature or (encounterStartTime + 20.6)
	local cyclePos = (castTime - anchor) % 60.7
	if cyclePos < 21.0 then
		if castTime - prevWildSlash > 10 then
			mod:WildSlash(offset)
			return 1250494
		end
	elseif cyclePos < 26.7 then
		if castTime - prevEntanglingRoots > 30 then
			mod:EntanglingRoots(offset)
			return 1250381
		elseif prevEntanglingRootsWasFallback and castTime - prevEntanglingRoots < 10 then
			mod:EntanglingRoots(offset, true)
			return 1250381
		end
	elseif (cyclePos < 29.8 or (isNative and cyclePos < 31.0 and not UnitExists(unit .. "target"))) and castTime - prevHeavensWrath > 30 then
		mod:HeavensWrath(offset)
		return 1250387
	elseif cyclePos < 31.0 and prevHeavensWrathWasFallback and castTime - prevHeavensWrath < 10 and (cyclePos < 29.8 or (isNative and not UnitExists(unit .. "target"))) then
		mod:HeavensWrath(offset, true)
		return 1250387
	else
		if castTime - prevWildSlash > 10 then
			mod:WildSlash(offset)
			return 1250494
		end
	end
	return nil
end

local function onBossCastEnd(now, castDuration, offset)
	if castDuration >= 0.6 and castDuration < 1.5 then -- Wild Slash (1.0s)
		if now - prevWildSlash > 10 then
			mod:WildSlash(offset)
		end
	elseif castDuration >= 1.5 and castDuration < 2.5 then -- Heaven's Wrath (2.0s)
		if now - prevHeavensWrath > 30 then
			mod:HeavensWrath(offset)
		elseif prevHeavensWrathWasFallback and now - prevHeavensWrath < 10 then
			mod:HeavensWrath(offset, true)
		end
	elseif castDuration >= 2.5 then -- Entangling Roots (3.0s)
		if now - prevEntanglingRoots > 30 then
			mod:EntanglingRoots(offset)
		elseif prevEntanglingRootsWasFallback and now - prevEntanglingRoots < 10 then
			mod:EntanglingRoots(offset, true)
		end
	end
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

function mod:UNIT_SPELLCAST_CHANNEL_START(_, unit, _, _, castBarID)
	if not castBarID or activeChannelCastBarIDs[castBarID] or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

	local now = GetTime()
	if now - prevForceOfNature > 30 then
		activeChannelCastBarIDs = { [castBarID] = now }
		polledBossChannelStart = nil
		self:ForceOfNature(0)
	else
		activeChannelCastBarIDs[castBarID] = now
	end
end

function mod:UNIT_SPELLCAST_CHANNEL_STOP(_, unit, _, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

	local trackedStart = activeChannelCastBarIDs[castBarID]
	activeChannelCastBarIDs[castBarID] = nil

	local now = GetTime()
	if prevForceOfNatureWasFallback and now - prevForceOfNature < 20 then
		activeChannelCastBarIDs = {}
		polledBossChannelStart = nil
		self:ForceOfNature(10, true)
	elseif trackedStart and activeForceOfNatureCastBarMsg and now - prevForceOfNature >= 8 then
		activeForceOfNatureCastBarMsg = nil
		activeChannelCastBarIDs = {}
		polledBossChannelStart = nil
	end
end

function mod:UNIT_SPELLCAST_START(_, unit, castGUID, _, castBarID)
	if not castBarID or castCollector[castBarID] or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

	local now = GetTime()
	if not castGUID then
		if activeCastStart and now - activeCastStart < 3.5 then
			castCollector[castBarID] = activeCastStart
			castHandled[castBarID] = activeCastHandled
			activeCastUnits[castBarID] = unit
		elseif polledBossCastStart and now - polledBossCastStart < 3.5 then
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

	local handled = onBossCastStart(now, 0, unit, true)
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

	local now = GetTime()
	local castDuration = now - castStart
	onBossCastEnd(now, castDuration, castDuration)
end

function mod:UNIT_SPELLCAST_STOP(_, _, _, _, castBarID)
	clearCastEntry(castBarID)
end

function mod:UNIT_SPELLCAST_INTERRUPTED(_, _, _, _, _, castBarID)
	clearCastEntry(castBarID)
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
				polledBossChannelStart = nil
			end
		end

		if polledBossUnit then
			local _, _, _, _, _, _, _, _, _, currentCastBarID = UnitCastingInfo(polledBossUnit)
			if currentCastBarID then
				if currentCastBarID ~= polledBossIgnoredCastBarID then
					if not polledBossCastStart then
						polledBossCastStart = now - 0.1
						polledBossCastBarID = currentCastBarID
						polledBossCastHandled = onBossCastStart(now, 0.1, polledBossUnit, false)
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
					if not wasHandled then
						onBossCastEnd(now, castDuration, elapsedFromStart)
					end
				end
			end

			local _, _, _, _, _, _, _, _, _, _, currentChannelBarID = UnitChannelInfo(polledBossUnit)
			if currentChannelBarID then
				if not polledBossChannelStart then
					polledBossChannelStart = now - 0.1
					if now - prevForceOfNature > 30 then
						self:ForceOfNature(0.1)
					end
				end
			elseif polledBossChannelStart then
				polledBossChannelStart = nil
				if prevForceOfNatureWasFallback and now - prevForceOfNature < 20 then
					self:ForceOfNature(10.1, true)
				elseif activeForceOfNatureCastBarMsg and now - prevForceOfNature >= 8 then
					activeForceOfNatureCastBarMsg = nil
				end
			end
		end
	end

	if next(polledBossUnits) then
		self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
	end
end

function mod:WildSlash(offset)
	offset = offset or 0
	local now = GetTime()
	prevWildSlash = now - offset
	local msg = CL.count:format(self:GetRename(1250494), wildSlashCount)
	self:StopBar(msg)
	self:Message(1250494, "purple", msg)
	wildSlashCount = wildSlashCount + 1
	local nextWildSlashText = CL.count:format(self:GetRename(1250494), wildSlashCount)
	nextWildSlashTime = prevWildSlash + 16.6
	self:CDBar(1250494, 16.6 - offset, nextWildSlashText)
	self:PlaySound(1250494, "info")
end

function mod:ForceOfNature(offset, silent, isFallback)
	offset = offset or 0
	local now = GetTime()
	prevForceOfNature = now - offset
	prevForceOfNatureWasFallback = isFallback and true or false

	if silent then
		if activeForceOfNatureCastBarMsg then
			self:StopCastBar(activeForceOfNatureCastBarMsg)
			activeForceOfNatureCastBarMsg = nil
		end
	else
		local msg = CL.count:format(self:GetRename(1250316), forceOfNatureCount)
		self:StopBar(msg)
		self:Message(1250316, "yellow", msg)
		if offset < 9 then
			self:CastBar(1250316, 10 - offset, msg)
			activeForceOfNatureCastBarMsg = msg
		end
		forceOfNatureCount = forceOfNatureCount + 1
		self:PlaySound(1250316, "long")
	end

	local nextForceOfNatureText = CL.count:format(self:GetRename(1250316), forceOfNatureCount)
	self:Bar(1250316, 60.7 - offset, nextForceOfNatureText)
	self:ScheduleCallback(1250316, 62.7 - offset, function() self:ForceOfNature(2.0, false, true) end)

	extendWildSlashBar(10.0 - offset, now)
end

function mod:EntanglingRoots(offset, silent, isFallback)
	offset = offset or 0
	local now = GetTime()
	prevEntanglingRoots = now - offset
	prevEntanglingRootsWasFallback = isFallback and true or false

	if not silent then
		local msg = CL.count:format(self:GetRename(1250381), entanglingRootsCount)
		self:StopBar(msg)
		self:Message(1250381, "orange", msg)
		if not isFallback and offset < 2.5 then
			self:CastBar(1250381, 3 - offset, msg)
			activeCastBarMsg = msg
		end
		entanglingRootsCount = entanglingRootsCount + 1
		self:PlaySound(1250381, "alert")
	end

	local nextEntanglingRootsText = CL.count:format(self:GetRename(1250381), entanglingRootsCount)
	self:Bar(1250381, 60.7 - offset, nextEntanglingRootsText)
	self:ScheduleCallback(1250381, 62.7 - offset, function() self:EntanglingRoots(2.0, false, true) end)

	if now - prevHeavensWrath > 10 then
		local heavensWrathRemaining = 3.6 - offset
		if heavensWrathRemaining > 0 then
			local heavensWrathText = CL.count:format(self:GetRename(1250387), heavensWrathCount)
			self:Bar(1250387, heavensWrathRemaining, heavensWrathText)
		end
		self:ScheduleCallback(1250387, 5.6 - offset, function() self:HeavensWrath(2.0, false, true) end)
	end

	extendWildSlashBar(5.6 - offset, now)
end

function mod:HeavensWrath(offset, silent, isFallback)
	offset = offset or 0
	local now = GetTime()
	prevHeavensWrath = now - offset
	prevHeavensWrathWasFallback = isFallback and true or false

	if not silent then
		local msg = CL.count:format(self:GetRename(1250387), heavensWrathCount)
		self:StopBar(msg)
		self:Message(1250387, "red", msg)
		if not isFallback and offset < 1.5 then
			self:CastBar(1250387, 2 - offset, msg)
			activeCastBarMsg = msg
		end
		heavensWrathCount = heavensWrathCount + 1
		self:PlaySound(1250387, "alarm")
	end

	local nextHeavensWrathText = CL.count:format(self:GetRename(1250387), heavensWrathCount)
	self:Bar(1250387, 60.7 - offset, nextHeavensWrathText)
	self:ScheduleCallback(1250387, 62.7 - offset, function() self:HeavensWrath(2.0, false, true) end)

	extendWildSlashBar(2.0 - offset, now)
end
