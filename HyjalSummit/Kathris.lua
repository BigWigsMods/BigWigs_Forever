--------------------------------------------------------------------------------
-- Module Declaration
--

local mod, CL = BigWigs:NewBoss("Kathris the Haunted", 2981)
if not mod then return end
mod:RegisterEnableMob(250077) -- Kathris
mod:SetEncounterID(3346)
mod:SetAllowWin(true)

--------------------------------------------------------------------------------
-- Locals
--

local BOSS_CAST_CHECK_CALLBACK_ID = 1
local RAID_TARGET_POLL_CALLBACK_ID = 2
local RAID_UNIT_TO_TARGET = {}
for i = 1, 40 do
	RAID_UNIT_TO_TARGET["raid" .. i] = "raid" .. i .. "target"
end

local castCollector = {}
local castHandled = {}
local activeCastStart = nil
local activeCastUnits = {}
local activeCastHandled = nil
local activeCastHasTarget = false
local activeCastBarMsg = nil
local activeChannelCastBarIDs = {}
local activeHauntCastBarMsg = nil
local polledBossUnits = {}
local polledBossUnit = nil
local polledBossCastBarID = nil
local polledBossCastStart = nil
local polledBossCastHandled = nil
local polledBossCastHasTarget = false
local polledBossIgnoredCastBarID = nil
local polledBossChannelStart = nil
local encounterStartTime = 0
local shroudingBoltCount = 1
local shriekCount = 1
local hauntCount = 1
local soulTetherCount = 1
local prevShroudingBolt = 0
local prevShriek = 0
local prevHaunt = 0
local prevSoulTether = 0
local nextShroudingBoltTime = 0
local nextShriekTime = 0
local inSoulTether = false

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "Kathris the Haunted",
})
mod.displayName = L.bossName

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	[1269404] = {CL.tank_hit}, -- Shrouding Bolt (Tank Hit)
	[1269546] = {CL.kick}, -- Shriek (Kick)
	[1269872] = {1269872}, -- Haunt
	[1270498] = {1270498}, -- Soul Tether
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1269555, 1286298, 1286299, soundOnApplied = "warning"}, -- Soul Rip
	{1289433, soundOnApplied = "underyou", tip = CL.debuffUnderYouNote}, -- Shadow Vent
	{1289435, soundOnApplied = "alarm", dispel = "curse"}, -- Tortured Mind
	{1289434, soundOnApplied = "alarm", mechanic = "charmed", tip = CL.postDebuffNote:format(mod:SpellName(1289435))}, -- Cause Insanity
	{1294620, soundOnApplied = "alarm", mechanic = "fleeing"}, -- Aura of Fear
	{1269404, soundOnApplied = "warning", soundOnAppliedDose = "warning", note = CL.tank_debuff}, -- Shrouding Bolt
	{1269546, soundOnApplied = "none", tip = CL.debuffFailureInterruptNote:format(mod:SpellName(1269546))}, -- Shriek
	{1270427, soundOnApplied = "none", soundOnAppliedDose = "none"}, -- Malady
})

function mod:GetOptions()
	return {
		{1269404, "TANK_HEALER", "CASTBAR"}, -- Shrouding Bolt
		{1269546, "CASTBAR"}, -- Shriek
		{1269872, "CASTBAR"}, -- Haunt
		{1270498, "CASTBAR"}, -- Soul Tether
	}
end

--------------------------------------------------------------------------------
-- Initialization
--

local function pollRaidTargetsCallback()
	mod:PollRaidTargets()
end

local function checkBossCastCallback()
	mod:CheckBossCast()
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
	activeCastHasTarget = false
	activeCastBarMsg = nil
	activeChannelCastBarIDs = {}
	activeHauntCastBarMsg = nil
	polledBossUnits = {}
	polledBossUnit = nil
	polledBossCastBarID = nil
	polledBossCastStart = nil
	polledBossCastHandled = nil
	polledBossCastHasTarget = false
	polledBossIgnoredCastBarID = nil
	polledBossChannelStart = nil
	encounterStartTime = GetTime()
	shroudingBoltCount = 1
	shriekCount = 1
	hauntCount = 1
	soulTetherCount = 1
	prevShroudingBolt = 0
	prevShriek = 0
	prevHaunt = 0
	prevSoulTether = 0
	nextShroudingBoltTime = encounterStartTime + 4.2
	nextShriekTime = encounterStartTime + 5.2
	inSoulTether = false

	local shroudingBoltText = CL.count:format(self:GetRename(1269404), shroudingBoltCount)
	local shriekText = CL.count:format(self:GetRename(1269546), shriekCount)
	local hauntText = CL.count:format(self:GetRename(1269872), hauntCount)

	self:CDBar(1269404, {4.2, nil, 10}, shroudingBoltText) -- Shrouding Bolt
	self:CDBar(1269546, {5.2, nil, 10}, shriekText) -- Shriek
	self:CDBar(1269872, {20.0, nil, 10}, hauntText) -- Haunt

	scanRaidTargets()

	self:RegisterEvent("UNIT_SPELLCAST_START")
	self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	self:RegisterEvent("UNIT_SPELLCAST_STOP")
	self:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED")
	self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_START")
	self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_STOP")
	self:RegisterEvent("CHAT_MSG_MONSTER_YELL")
	self:RegisterEvent("UNIT_TARGET")
end

--------------------------------------------------------------------------------
-- Event Handlers
--

local function getActiveCastUnit(keepCastStart)
	for trackedCastBarID, unit in next, activeCastUnits do
		local _, _, _, _, _, _, _, _, _, currentCastBarID = UnitCastingInfo(unit)
		if currentCastBarID == trackedCastBarID then
			return unit
		end
		activeCastUnits[trackedCastBarID] = nil
		castCollector[trackedCastBarID] = nil
		castHandled[trackedCastBarID] = nil
	end
	activeCastUnits = {}
	if not keepCastStart then
		activeCastStart = nil
		activeCastHandled = nil
		activeCastHasTarget = false
	end
	return nil
end

local function clearCastEntry(castBarID, keepCastStart)
	if not castBarID then return end
	local castStart = castCollector[castBarID]
	castCollector[castBarID] = nil
	castHandled[castBarID] = nil
	activeCastUnits[castBarID] = nil
	if castStart and activeCastStart == castStart then
		if getActiveCastUnit(keepCastStart) then
			return
		end
		mod:CancelCallback(BOSS_CAST_CHECK_CALLBACK_ID)
		if activeCastBarMsg then
			mod:StopCastBar(activeCastBarMsg)
			activeCastBarMsg = nil
		end
		castCollector = {}
		castHandled = {}
	end
end

local function extendShroudingBoltBar(minRemaining, now)
	if nextShroudingBoltTime > 0 and minRemaining > 0 and nextShroudingBoltTime - now < minRemaining then
		nextShroudingBoltTime = now + minRemaining
		local shroudingBoltText = CL.count:format(mod:GetRename(1269404), shroudingBoltCount)
		mod:CDBar(1269404, {minRemaining, 16.5, 14}, shroudingBoltText)
	end
end

local function extendShriekBar(minRemaining, now)
	if nextShriekTime > 0 and minRemaining > 0 and nextShriekTime - now < minRemaining then
		nextShriekTime = now + minRemaining
		local shriekText = CL.count:format(mod:GetRename(1269546), shriekCount)
		mod:CDBar(1269546, {minRemaining, 7.2, 10}, shriekText)
	end
end

local function isSoulTetherPossible(castStart, hasTarget)
	return not hasTarget and soulTetherCount <= 3 and castStart - encounterStartTime >= 30 and (prevSoulTether == 0 or castStart - prevSoulTether >= 42)
end

local function handleBossCastStart(now, offset, unit, hasTarget)
	local castStart = now - offset
	if inSoulTether then
		if prevSoulTether > 0 and now - prevSoulTether >= 32.5 then
			mod:SoulTetherOver()
		else
			return nil
		end
	end

	if UnitSpellTargetName(unit) then
		mod:ShroudingBolt(offset, unit)
		return 1269404
	end

	if isSoulTetherPossible(castStart, hasTarget) then
		return nil
	end

	local hauntReady = (prevHaunt == 0 and castStart - encounterStartTime >= 19.5) or (prevHaunt > 0 and castStart - prevHaunt >= 24.8)
	local shriekReady = prevShriek == 0 or castStart - prevShriek >= 6.0
	if shriekReady and not hauntReady then
		mod:Shriek(offset)
		return 1269546
	elseif hauntReady and not shriekReady then
		mod:Haunt(offset, false)
		return 1269872
	end
	return nil
end

function mod:CHAT_MSG_MONSTER_YELL()
	if inSoulTether or soulTetherCount > 3 then return end

	local now = GetTime()
	if now - encounterStartTime < 30 or (prevSoulTether > 0 and now - prevSoulTether < 42) then return end

	if activeCastStart then
		if not activeCastHandled and not activeCastHasTarget then
			local castElapsed = now - activeCastStart
			if castElapsed >= 0 and castElapsed < 0.6 then
				self:CancelCallback(BOSS_CAST_CHECK_CALLBACK_ID)
				activeCastHandled = 1270498
				for trackedCastBarID in next, activeCastUnits do
					castHandled[trackedCastBarID] = 1270498
				end
				self:SoulTether(castElapsed)
			end
		end
		return
	end

	if polledBossCastStart then
		if not polledBossCastHandled and not polledBossCastHasTarget then
			local castElapsed = now - polledBossCastStart
			if castElapsed >= 0 and castElapsed < 0.8 then
				polledBossCastHandled = 1270498
				self:SoulTether(castElapsed)
			end
		end
		return
	end

	if polledBossUnit and UnitCanAttack("player", polledBossUnit) and self:UnitLevel(polledBossUnit) == -1 and not UnitIsDead(polledBossUnit) then
		local _, _, _, _, _, _, _, _, _, currentCastBarID = UnitCastingInfo(polledBossUnit)
		if currentCastBarID and currentCastBarID ~= polledBossIgnoredCastBarID and not UnitExists(polledBossUnit .. "target") and not UnitSpellTargetName(polledBossUnit) then
			polledBossCastStart = now - 0.08
			polledBossCastBarID = currentCastBarID
			polledBossCastHandled = 1270498
			polledBossCastHasTarget = false
			self:SoulTether(0.08)
		end
	end
end

function mod:UNIT_SPELLCAST_CHANNEL_START(_, unit, _, _, castBarID)
	if not castBarID or activeChannelCastBarIDs[castBarID] or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

	local now = GetTime()
	if inSoulTether then
		activeChannelCastBarIDs[castBarID] = true
		return
	end

	local castStart = activeCastStart
	local handled = activeCastHandled
	local hadTarget = activeCastHasTarget
	if not castStart and polledBossCastStart then
		castStart = polledBossCastStart
		handled = polledBossCastHandled
		hadTarget = polledBossCastHasTarget
	end

	if not castStart then
		if prevHaunt > 0 and now - prevHaunt < 8 then
			activeChannelCastBarIDs[castBarID] = true
		end
		return
	end

	local castDuration = now - castStart
	if handled == 1269872 then
		self:CancelCallback(BOSS_CAST_CHECK_CALLBACK_ID)
		activeCastStart = nil
		activeCastUnits = {}
		activeCastHandled = nil
		activeCastHasTarget = false
		activeCastBarMsg = nil
		castCollector = {}
		castHandled = {}
		polledBossCastStart = nil
		polledBossCastHandled = nil
		polledBossCastHasTarget = false
		polledBossChannelStart = nil
		activeChannelCastBarIDs = { [castBarID] = true }
		if activeHauntCastBarMsg then
			self:CastBar(1269872, 5, activeHauntCastBarMsg)
		end
		return
	elseif castDuration >= 2.5 and castDuration < 3.6 and isSoulTetherPossible(castStart, hadTarget) then
		self:CancelCallback(BOSS_CAST_CHECK_CALLBACK_ID)
		if activeCastBarMsg then
			self:StopCastBar(activeCastBarMsg)
			activeCastBarMsg = nil
		end
		activeCastStart = nil
		activeCastUnits = {}
		activeCastHandled = nil
		activeCastHasTarget = false
		castCollector = {}
		castHandled = {}
		polledBossCastStart = nil
		polledBossCastHandled = nil
		polledBossCastHasTarget = false
		polledBossChannelStart = nil
		activeChannelCastBarIDs = { [castBarID] = true }
		self:SoulTether(castDuration)
	elseif not handled and castDuration >= 1.15 and castDuration < 2.2 and (hadTarget or (prevSoulTether > 0 and now - prevSoulTether <= 36)) and (prevHaunt == 0 or castStart - prevHaunt >= 24.8) then
		self:CancelCallback(BOSS_CAST_CHECK_CALLBACK_ID)
		if activeCastBarMsg then
			self:StopCastBar(activeCastBarMsg)
			activeCastBarMsg = nil
		end
		activeCastStart = nil
		activeCastUnits = {}
		activeCastHandled = nil
		activeCastHasTarget = false
		castCollector = {}
		castHandled = {}
		polledBossCastStart = nil
		polledBossCastHandled = nil
		polledBossCastHasTarget = false
		polledBossChannelStart = nil
		activeChannelCastBarIDs = { [castBarID] = true }
		self:Haunt(castDuration, true)
	elseif prevHaunt > 0 and now - prevHaunt < 8 then
		activeChannelCastBarIDs[castBarID] = true
	end
end

function mod:UNIT_SPELLCAST_CHANNEL_STOP(_, unit, _, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

	local now = GetTime()
	if inSoulTether then
		if now - prevSoulTether >= 30 then
			self:SoulTetherOver()
		end
	elseif activeChannelCastBarIDs[castBarID] then
		activeChannelCastBarIDs = {}
		polledBossChannelStart = nil
		if activeHauntCastBarMsg then
			self:StopCastBar(activeHauntCastBarMsg)
			activeHauntCastBarMsg = nil
		end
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
			activeCastHasTarget = polledBossCastHasTarget
			castCollector = { [castBarID] = polledBossCastStart }
			castHandled = { [castBarID] = polledBossCastHandled }
			polledBossCastStart = nil
			polledBossCastHandled = nil
			polledBossCastHasTarget = false
			if not activeCastHandled and not inSoulTether then
				local targetDelay = isSoulTetherPossible(activeCastStart, activeCastHasTarget) and 2.2 or 1.65
				local remaining = targetDelay - (now - activeCastStart)
				self:ScheduleCallback(BOSS_CAST_CHECK_CALLBACK_ID, remaining > 0.05 and remaining or 0.05, checkBossCastCallback)
			end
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
		activeCastHasTarget = polledBossCastHasTarget
		castCollector = { [castBarID] = polledBossCastStart }
		castHandled = { [castBarID] = polledBossCastHandled }
		polledBossCastStart = nil
		polledBossCastHandled = nil
		polledBossCastHasTarget = false
		return
	end
	polledBossCastStart = nil
	polledBossCastHandled = nil
	polledBossCastHasTarget = false

	self:CancelCallback(BOSS_CAST_CHECK_CALLBACK_ID)
	if activeCastBarMsg then
		self:StopCastBar(activeCastBarMsg)
		activeCastBarMsg = nil
	end
	local hasTarget = UnitExists(unit .. "target") and true or false
	activeCastStart = now
	activeCastUnits = { [castBarID] = unit }
	activeCastHandled = nil
	activeCastHasTarget = hasTarget
	castCollector = { [castBarID] = now }
	castHandled = {}

	local handled = handleBossCastStart(now, 0, unit, hasTarget)
	if handled then
		activeCastHandled = handled
		castHandled[castBarID] = handled
	elseif not inSoulTether then
		local delay = isSoulTetherPossible(now, hasTarget) and 2.2 or 1.65
		self:ScheduleCallback(BOSS_CAST_CHECK_CALLBACK_ID, delay, checkBossCastCallback)
	end
end

function mod:CheckBossCast()
	if inSoulTether or not activeCastStart or activeCastHandled then return end
	if not getActiveCastUnit(false) then
		if activeCastBarMsg then
			self:StopCastBar(activeCastBarMsg)
			activeCastBarMsg = nil
		end
		castCollector = {}
		castHandled = {}
		return
	end

	local now = GetTime()
	local elapsed = now - activeCastStart
	if isSoulTetherPossible(activeCastStart, activeCastHasTarget) then
		if elapsed >= 2.1 then
			activeCastHandled = 1270498
			for trackedCastBarID in next, activeCastUnits do
				castHandled[trackedCastBarID] = 1270498
			end
			self:SoulTether(elapsed)
		end
	else
		activeCastHandled = 1269546
		for trackedCastBarID in next, activeCastUnits do
			castHandled[trackedCastBarID] = 1269546
		end
		self:Shriek(elapsed)
	end
end

function mod:UNIT_SPELLCAST_INTERRUPTED(_, unit, _, _, interruptedBy, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local castStart = castCollector[castBarID]
	if not castStart then return end
	local handled = castHandled[castBarID] or activeCastHandled
	if interruptedBy and handled == 1269546 and activeCastBarMsg then
		local interruptedMsg = CL.interrupted:format(activeCastBarMsg)
		self:StopCastBar(activeCastBarMsg)
		activeCastBarMsg = nil
		self:Message(1269546, "red", interruptedMsg)
	end
	clearCastEntry(castBarID, false)
	if handled or not interruptedBy or inSoulTether then return end

	local castDuration = GetTime() - castStart
	if castDuration < 2.4 and (prevShriek == 0 or castStart - prevShriek >= 6.0) then
		self:Shriek(castDuration, true)
	end
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local castStart = castCollector[castBarID]
	if not castStart then return end
	local handled = castHandled[castBarID] or activeCastHandled
	self:CancelCallback(BOSS_CAST_CHECK_CALLBACK_ID)
	activeCastStart = nil
	activeCastUnits = {}
	activeCastHandled = nil
	activeCastHasTarget = false
	activeCastBarMsg = nil
	castCollector = {}
	castHandled = {}
	if handled or inSoulTether then return end

	local now = GetTime()
	local castDuration = now - castStart
	if castDuration >= 1.75 and castDuration < 2.4 then -- Shriek (2.0s)
		if prevShriek == 0 or castStart - prevShriek >= 6.0 then
			self:Shriek(castDuration)
		end
	elseif castDuration >= 1.15 and castDuration < 1.75 then -- Shrouding Bolt (1.5s)
		if prevShroudingBolt == 0 or castStart - prevShroudingBolt >= 2.0 then
			self:ShroudingBolt(castDuration, unit)
		end
	end
end

function mod:UNIT_SPELLCAST_STOP(_, _, _, _, castBarID)
	clearCastEntry(castBarID, true)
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
	if activeCastStart and getActiveCastUnit(true) then
		polledBossCastStart = nil
		polledBossCastHandled = nil
		polledBossCastHasTarget = false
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
				if polledBossCastStart and activeCastBarMsg then
					self:StopCastBar(activeCastBarMsg)
					activeCastBarMsg = nil
				end
				polledBossUnit = nil
				polledBossCastBarID = nil
				polledBossCastStart = nil
				polledBossCastHandled = nil
				polledBossCastHasTarget = false
				polledBossIgnoredCastBarID = nil
				polledBossChannelStart = nil
			end
		end

		if polledBossUnit then
			local _, _, _, _, _, _, _, _, _, currentCastBarID = UnitCastingInfo(polledBossUnit)
			local _, _, _, _, _, _, _, _, _, _, currentChannelBarID = UnitChannelInfo(polledBossUnit)
			if currentCastBarID then
				if currentCastBarID ~= polledBossIgnoredCastBarID then
					if not polledBossCastStart then
						polledBossCastStart = now - 0.1
						polledBossCastBarID = currentCastBarID
						polledBossCastHasTarget = UnitExists(polledBossUnit .. "target") and true or false
						polledBossCastHandled = handleBossCastStart(now, 0.1, polledBossUnit, polledBossCastHasTarget)
					elseif currentCastBarID ~= polledBossCastBarID then
						polledBossCastBarID = currentCastBarID
					end
					if not polledBossCastHandled and not inSoulTether then
						local elapsed = now - polledBossCastStart
						if isSoulTetherPossible(polledBossCastStart, polledBossCastHasTarget) then
							if elapsed >= 2.2 then
								polledBossCastHandled = 1270498
								self:SoulTether(elapsed)
							end
						elseif elapsed >= 1.65 then
							polledBossCastHandled = 1269546
							self:Shriek(elapsed)
						end
					end
				end
			else
				polledBossIgnoredCastBarID = nil
				if polledBossCastStart then
					local castDuration = (now - 0.1) - polledBossCastStart
					local elapsedFromStart = now - polledBossCastStart
					local wasHandled = polledBossCastHandled
					local hadTarget = polledBossCastHasTarget
					local savedCastStart = polledBossCastStart
					polledBossCastStart = nil
					polledBossCastBarID = nil
					polledBossCastHandled = nil
					polledBossCastHasTarget = false
					if currentChannelBarID then
						if activeCastBarMsg then
							self:StopCastBar(activeCastBarMsg)
							activeCastBarMsg = nil
						end
						polledBossChannelStart = now
						if wasHandled == 1269872 then
							if activeHauntCastBarMsg then
								self:CastBar(1269872, 5, activeHauntCastBarMsg)
							end
						elseif not wasHandled and not inSoulTether then
							if castDuration >= 2.5 and castDuration < 3.6 and isSoulTetherPossible(savedCastStart, hadTarget) then
								self:SoulTether(elapsedFromStart)
							elseif castDuration >= 1.15 and castDuration < 2.2 and (hadTarget or (prevSoulTether > 0 and now - prevSoulTether <= 36)) and (prevHaunt == 0 or savedCastStart - prevHaunt >= 24.8) then
								self:Haunt(elapsedFromStart, true)
							end
						end
					else
						if activeCastBarMsg then
							self:StopCastBar(activeCastBarMsg)
							activeCastBarMsg = nil
						end
						if not wasHandled and not inSoulTether and castDuration >= 1.75 and castDuration < 2.4 then
							if prevShriek == 0 or savedCastStart - prevShriek >= 6.0 then
								self:Shriek(elapsedFromStart)
							end
						end
					end
				end
			end

			if currentChannelBarID then
				if not polledBossChannelStart and inSoulTether then
					polledBossChannelStart = now
				end
			elseif polledBossChannelStart then
				polledBossChannelStart = nil
				if inSoulTether then
					if now - prevSoulTether >= 30 then
						self:SoulTetherOver()
					end
				elseif activeHauntCastBarMsg then
					self:StopCastBar(activeHauntCastBarMsg)
					activeHauntCastBarMsg = nil
				end
			end
		end
	end

	if next(polledBossUnits) then
		self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
	end
end

function mod:ShroudingBolt(offset, unit)
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevShroudingBolt > 0 and castStart - prevShroudingBolt < 2 then return end
	prevShroudingBolt = castStart

	local rename = self:GetRename(1269404)
	local msg = CL.count:format(rename, shroudingBoltCount)
	self:StopBar(msg)
	self:SecretTargetMessage(1269404, "purple", unit, msg)
	if offset < 1.2 then
		self:CastBar(1269404, 1.5 - offset, msg)
		activeCastBarMsg = msg
	end
	shroudingBoltCount = shroudingBoltCount + 1
	local nextText = CL.count:format(rename, shroudingBoltCount)
	local cd = 16.5 - offset
	nextShroudingBoltTime = now + cd
	self:CDBar(1269404, {cd, nil, 14}, nextText)
	self:PlaySound(1269404, "info")
end

function mod:Shriek(offset, interrupted)
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevShriek > 0 and castStart - prevShriek < 6.0 then return end
	prevShriek = castStart

	local rename = self:GetRename(1269546)
	local msg = CL.count:format(rename, shriekCount)
	self:StopBar(msg)
	if interrupted then
		local interruptedMsg = CL.interrupted:format(msg)
		self:Message(1269546, "red", interruptedMsg)
	else
		self:Message(1269546, "red", msg)
		if offset < 1.8 then
			self:CastBar(1269546, 2 - offset, msg)
			activeCastBarMsg = msg
		end
		self:PlaySound(1269546, "warning")
	end
	shriekCount = shriekCount + 1
	local nextText = CL.count:format(rename, shriekCount)
	local cd = 7.2 - offset
	nextShriekTime = now + cd
	self:CDBar(1269546, {cd, nil, 10}, nextText)
end

function mod:Haunt(offset, isChannelStart)
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevHaunt > 0 and castStart - prevHaunt < 20 then return end
	prevHaunt = castStart

	local rename = self:GetRename(1269872)
	local msg = CL.count:format(rename, hauntCount)
	self:StopBar(msg)
	self:Message(1269872, "orange", msg)
	activeHauntCastBarMsg = msg
	if isChannelStart then
		self:CastBar(1269872, 5, msg)
		extendShroudingBoltBar(5.0, now)
		extendShriekBar(5.0, now)
	else
		if offset < 1.2 then
			self:CastBar(1269872, 1.5 - offset, msg)
			activeCastBarMsg = msg
		end
		extendShroudingBoltBar(6.5 - offset, now)
		extendShriekBar(6.5 - offset, now)
	end
	hauntCount = hauntCount + 1
	local nextHauntText = CL.count:format(rename, hauntCount)
	self:CDBar(1269872, {26.6 - offset, nil, 12}, nextHauntText)
	self:PlaySound(1269872, "alert")
end

function mod:SoulTether(offset)
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if inSoulTether or soulTetherCount > 3 then return end
	prevSoulTether = castStart
	inSoulTether = true

	self:CancelCallback(BOSS_CAST_CHECK_CALLBACK_ID)
	if activeCastBarMsg then
		self:StopCastBar(activeCastBarMsg)
		activeCastBarMsg = nil
	end
	if activeHauntCastBarMsg then
		self:StopCastBar(activeHauntCastBarMsg)
		activeHauntCastBarMsg = nil
	end

	local shroudingBoltText = CL.count:format(self:GetRename(1269404), shroudingBoltCount)
	local shriekText = CL.count:format(self:GetRename(1269546), shriekCount)
	local hauntText = CL.count:format(self:GetRename(1269872), hauntCount)
	self:StopBar(shroudingBoltText)
	self:StopBar(shriekText)
	self:StopBar(hauntText)
	nextShroudingBoltTime = 0
	nextShriekTime = 0

	local soulTetherName = self:GetRename(1270498)
	local msg = CL.count:format(soulTetherName, soulTetherCount)
	self:StopBar(msg)
	self:Message(1270498, "cyan", msg)
	if offset < 2.5 then
		self:CastBar(1270498, 3 - offset, msg)
		activeCastBarMsg = msg
	end
	soulTetherCount = soulTetherCount + 1

	local overText = CL.over:format(soulTetherName)
	self:Bar(1270498, 33 - offset, overText)
	self:ScheduleCallback(1270498, 33.5 - offset, function() self:SoulTetherOver() end)
	self:PlaySound(1270498, "long")
end

function mod:SoulTetherOver()
	if not inSoulTether then return end
	inSoulTether = false
	self:CancelCallback(1270498)
	self:CancelCallback(BOSS_CAST_CHECK_CALLBACK_ID)
	if activeCastBarMsg then
		self:StopCastBar(activeCastBarMsg)
		activeCastBarMsg = nil
	end
	activeCastStart = nil
	activeCastUnits = {}
	activeCastHandled = nil
	activeCastHasTarget = false
	castCollector = {}
	castHandled = {}
	activeChannelCastBarIDs = {}
	polledBossChannelStart = nil

	local soulTetherName = self:GetRename(1270498)
	local overText = CL.over:format(soulTetherName)
	self:StopBar(overText)
	self:Message(1270498, "cyan", overText)
	self:PlaySound(1270498, "info")
end
