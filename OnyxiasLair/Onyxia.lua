--------------------------------------------------------------------------------
-- Module Declaration
--

local mod, CL = BigWigs:NewBoss("Onyxia", 249, 1651)
if not mod then return end
mod:RegisterEnableMob(10184, 12129) -- Onyxia, Onyxian Warder
mod:SetEncounterID(1084)
mod:SetUsesRangeChecks(true)
mod:SetStage(1)

--------------------------------------------------------------------------------
-- Locals
--

local BOSS_CAST_CALLBACK_ID = 1
local STAGE2_CALLBACK_ID = 2
local RAID_TARGET_POLL_CALLBACK_ID = 3
local bossCastCollector = {}
local bossCastSpellIDs = {}
local activeBossCast = {
	startTime = nil,
	units = {},
	spellID = nil,
	castBarSpellID = nil,
}
local guardCastCollector = {}
local guardCastSpellIDs = {}
local guardLastCastStartByUnit = {}
local guardLastCastBarIDByUnit = {}
local guardPrevIgniteWeaponByUnit = {}
local guardPrevBlastNovaByUnit = {}
local activeBlastNovaUnits = {}
local isGuardCastBarActive = false
local activeIgniteWeaponUnits = {}
local activeIgniteWeaponEnd = 0
local pullTime = 0
local hasStartedFirstBlastNovaBar = false
local hasUpdatedFirstBlastNovaBar = false
local flameBreathCount = 1
local wingBuffetCount = 1
local deepBreathCount = 1
local blastNovaCount = 1
local bellowingRoarCount = 1
local prevFlameBreath = 0
local prevWingBuffet = 0
local prevFireball = 0
local prevDeepBreath = 0
local prevBlastNova = 0
local prevBlastNovaAlert = 0
local prevBlastNovaBarUpdate = 0
local prevIgniteWeapon = 0
local prevIgniteWeaponBar = 0
local prevBellowingRoar = 0
local availableBossUnits = {}
local polledBoss = {
	unit = nil,
	castBarID = nil,
	castStart = nil,
	castSpellID = nil,
	ignoredCastBarID = nil,
}
local availableGuardUnits = {}
local polledGuard = {
	unit = nil,
	castBarID = nil,
	castStart = nil,
	castSpellID = nil,
	ignoredCastBarID = nil,
	prevIgniteWeapon = 0,
	prevBlastNova = 0,
}

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	deep_breath = "Deep Breath", -- Preserving the original way it was referred to during classic
	lair_guard = "Onyxian Lair Guard", -- NPC 267197
})

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	["stages"] = {CL.stage:format(1), CL.stage:format(2), CL.stage:format(3), original = false, notes = {CL.stage:format(1), CL.stage:format(2), CL.stage:format(3)}}, -- Stages
	[18435] = {CL.frontal_cone, CL.cast:format(CL.frontal_cone), notes = {CL.generalNote, CL.castTimerNote}, original = {18435, CL.cast:format(mod:SpellName(18435))}}, -- Flame Breath (Frontal Cone)
	[18500] = {CL.tank_knockback}, -- Wing Buffet (Tank Knockback)
	[18392] = {18392}, -- Fireball
	[1297517] = {L.deep_breath, CL.cast:format(L.deep_breath), notes = {CL.generalNote, CL.castTimerNote}, original = {1297517, CL.cast:format(mod:SpellName(1297517))}}, -- Breath (Deep Breath)
	[1298428] = {1298428, CL.cast:format(mod:SpellName(1298428)), notes = {CL.generalNote, CL.castTimerNote}, original = false}, -- Blast Nova
	[1298437] = {CL.on:format(mod:SpellName(1298437), L.lair_guard), CL.cast:format(mod:SpellName(1298437)), 1298437, notes = {CL.messageNote, CL.castTimerNote, CL.timerNote}, original = false}, -- Ignite Weapon
	[22686] = {CL.fear, CL.cast:format(CL.fear), notes = {CL.generalNote, CL.castTimerNote}, original = {22686, CL.cast:format(mod:SpellName(22686))}}, -- Bellowing Roar (Fear)
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1297589, soundOnApplied = "alarm", tip = CL.debuffHitByCastNote:format(mod:SpellName(1297517))}, -- Engulfing Flames
	{22686, soundOnApplied = "none", mechanic = "fleeing"}, -- Bellowing Roar
})

function mod:GetOptions()
	return {
		"stages",
		-- Stage 1
		{18435, "CASTBAR"}, -- Flame Breath (Frontal Cone)
		18500, -- Wing Buffet (Tank Knockback)
		-- Stage 2
		{1297517, "EMPHASIZE", "CASTBAR", "CASTBAR_COUNTDOWN"}, -- Breath (Deep Breath)
		{18392, "ME_ONLY", "ME_ONLY_EMPHASIZE"}, -- Fireball
		-- Stage 3
		{22686, "CASTBAR"}, -- Bellowing Roar (Fear)
		-- Onyxian Lair Guard
		{1298428, "CASTBAR"}, -- Blast Nova
		{1298437, "CASTBAR"}, -- Ignite Weapon
	}, {
		[18435] = CL.stage:format(1),
		[1297517] = CL.stage:format(2),
		[22686] = CL.stage:format(3),
		[1298428] = L.lair_guard,
	}
end

--------------------------------------------------------------------------------
-- Initialization
--

function mod:OnEncounterStart()
	bossCastCollector = {}
	bossCastSpellIDs = {}
	activeBossCast = {
		startTime = nil,
		units = {},
		spellID = nil,
		castBarSpellID = nil,
	}
	guardCastCollector = {}
	guardCastSpellIDs = {}
	guardLastCastStartByUnit = {}
	guardLastCastBarIDByUnit = {}
	guardPrevIgniteWeaponByUnit = {}
	guardPrevBlastNovaByUnit = {}
	activeBlastNovaUnits = {}
	isGuardCastBarActive = false
	activeIgniteWeaponUnits = {}
	activeIgniteWeaponEnd = 0
	local now = GetTime()
	pullTime = now
	hasStartedFirstBlastNovaBar = false
	hasUpdatedFirstBlastNovaBar = false
	flameBreathCount = 1
	wingBuffetCount = 1
	deepBreathCount = 1
	blastNovaCount = 1
	bellowingRoarCount = 1
	prevFlameBreath = 0
	prevWingBuffet = 0
	prevFireball = 0
	prevDeepBreath = 0
	prevBlastNova = 0
	prevBlastNovaAlert = 0
	prevBlastNovaBarUpdate = 0
	prevIgniteWeapon = 0
	prevIgniteWeaponBar = 0
	prevBellowingRoar = 0
	availableBossUnits = {}
	polledBoss = {
		unit = nil,
		castBarID = nil,
		castStart = nil,
		castSpellID = nil,
		ignoredCastBarID = nil,
	}
	availableGuardUnits = {}
	polledGuard = {
		unit = nil,
		castBarID = nil,
		castStart = nil,
		castSpellID = nil,
		ignoredCastBarID = nil,
		prevIgniteWeapon = 0,
		prevBlastNova = 0,
	}

	self:SetStage(1)
	self:Message("stages", "cyan", self:GetRename("stages", 1), false)
	self:PlaySound("stages", "long")

	self:CDBar(18435, {10.5, nil, 10}, CL.count:format(self:GetRename(18435), flameBreathCount)) -- Flame Breath

	self:RegisterEvent("UNIT_SPELLCAST_START")
	self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	self:RegisterEvent("UNIT_SPELLCAST_STOP")
	self:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED")
	self:RegisterEvent("UNIT_TARGET")
	self:RegisterEvent("NAME_PLATE_UNIT_ADDED")
	self:RegisterEvent("CHAT_MSG_MONSTER_EMOTE")
end

--------------------------------------------------------------------------------
-- Event Handlers
--

local function getActiveBossCastUnit()
	for trackedCastBarID, unit in next, activeBossCast.units do
		if mod:UnitCastBarID(unit) == trackedCastBarID then
			return unit
		end
		activeBossCast.units[trackedCastBarID] = nil
		bossCastCollector[trackedCastBarID] = nil
		bossCastSpellIDs[trackedCastBarID] = nil
	end
	activeBossCast.startTime = nil
	activeBossCast.units = {}
	activeBossCast.spellID = nil
	return nil
end

local function clearBossCastEntry(castBarID)
	if not castBarID then return end
	local castStart = bossCastCollector[castBarID]
	bossCastCollector[castBarID] = nil
	bossCastSpellIDs[castBarID] = nil
	local wasActive = activeBossCast.units[castBarID] ~= nil
	activeBossCast.units[castBarID] = nil
	if wasActive or (castStart and activeBossCast.startTime == castStart) then
		if getActiveBossCastUnit() then
			return
		end
		mod:CancelCallback(BOSS_CAST_CALLBACK_ID)
		if activeBossCast.castBarSpellID then
			mod:StopCastBar(activeBossCast.castBarSpellID, 2)
			activeBossCast.castBarSpellID = nil
		end
		bossCastCollector = {}
		bossCastSpellIDs = {}
	end
end

local function clearGuardCastEntry(castBarID)
	if not castBarID then return end
	mod:CancelCallback(castBarID)
	guardCastCollector[castBarID] = nil
	guardCastSpellIDs[castBarID] = nil
	if activeBlastNovaUnits[castBarID] then
		activeBlastNovaUnits[castBarID] = nil
		if isGuardCastBarActive then
			for trackedCastBarID, unit in next, activeBlastNovaUnits do
				if mod:UnitCastBarID(unit) == trackedCastBarID then
					return
				end
				activeBlastNovaUnits[trackedCastBarID] = nil
			end
			mod:StopCastBar(1298428, 2)
			isGuardCastBarActive = false
		end
	end
end

local function clearGuardUnitState(unit)
	clearGuardCastEntry(guardLastCastBarIDByUnit[unit])
	guardPrevIgniteWeaponByUnit[unit] = nil
	guardPrevBlastNovaByUnit[unit] = nil
	guardLastCastStartByUnit[unit] = nil
	guardLastCastBarIDByUnit[unit] = nil
end

local function pollRaidTargetsCallback()
	mod:PollRaidTargets()
end

local function scanRaidTargets()
	availableBossUnits = {}
	availableGuardUnits = {}
	local targetList, count = mod:GetGroupTargetList()
	for i = 1, count do
		local scanUnit = targetList[i]
		if UnitCanAttack("player", scanUnit) and not UnitIsDead(scanUnit) then
			local level = mod:UnitLevel(scanUnit)
			if level == -1 then
				availableBossUnits[scanUnit] = true
			elseif level == 61 then
				availableGuardUnits[scanUnit] = true
			end
		end
	end
	if next(availableBossUnits) or next(availableGuardUnits) then
		mod:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
	else
		mod:CancelCallback(RAID_TARGET_POLL_CALLBACK_ID)
	end
end

function mod:UNIT_TARGET(_, unit)
	local stage = self:GetStage()
	if stage == 1 then
		if self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
		local now = GetTime()
		if now - pullTime < 30 then return end
		if not UnitExists(unit .. "target") then
			if not self:HasCallback(STAGE2_CALLBACK_ID) then
				self:ScheduleCallback(STAGE2_CALLBACK_ID, 2.5, function() self:CheckStage2Takeoff(unit) end)
			end
		else
			self:CancelCallback(STAGE2_CALLBACK_ID)
		end
		return
	end

	local targetUnit = self:GetGroupUnitTarget(unit)
	if not targetUnit then return end

	if targetUnit == polledGuard.unit then
		polledGuard = {
			unit = nil,
			castBarID = nil,
			castStart = nil,
			castSpellID = nil,
			ignoredCastBarID = nil,
			prevIgniteWeapon = 0,
			prevBlastNova = 0,
		}
	end

	if UnitCanAttack("player", targetUnit) and not UnitIsDead(targetUnit) then
		local level = self:UnitLevel(targetUnit)
		if level == -1 then
			availableBossUnits[targetUnit] = true
			availableGuardUnits[targetUnit] = nil
			if not self:HasCallback(RAID_TARGET_POLL_CALLBACK_ID) then
				self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
			end
		elseif level == 61 then
			availableGuardUnits[targetUnit] = true
			availableBossUnits[targetUnit] = nil
			if not self:HasCallback(RAID_TARGET_POLL_CALLBACK_ID) then
				self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
			end
		else
			availableBossUnits[targetUnit] = nil
			availableGuardUnits[targetUnit] = nil
		end
	else
		availableBossUnits[targetUnit] = nil
		availableGuardUnits[targetUnit] = nil
	end
end

function mod:CheckStage2Takeoff(checkUnit)
	if self:GetStage() ~= 1 then return end

	local unitsToCheck = checkUnit and { checkUnit, "target", "focus" } or { "target", "focus" }
	local sawBossUnit = false
	for i = 1, #unitsToCheck do
		local unit = unitsToCheck[i]
		if UnitCanAttack("player", unit) and self:UnitLevel(unit) == -1 then
			sawBossUnit = true
			if UnitExists(unit .. "target") then
				return
			end
		end
	end
	if sawBossUnit then
		self:Stage2()
	end
end

function mod:NAME_PLATE_UNIT_ADDED(_, unit)
	clearGuardUnitState(unit)
	if self:GetStage() == 1 and self:UnitLevel(unit) == 61 and UnitCanAttack("player", unit) then
		self:Stage2()
	end
end

function mod:NAME_PLATE_UNIT_REMOVED(_, unit)
	clearGuardUnitState(unit)
end

function mod:PLAYER_TARGET_CHANGED()
	clearGuardUnitState("target")
end

function mod:PLAYER_FOCUS_CHANGED()
	clearGuardUnitState("focus")
end

function mod:UNIT_HEALTH(_, unit)
	if not UnitIsDead(unit) or self:UnitLevel(unit) ~= 61 or not UnitCanAttack("player", unit) then return end
	clearGuardUnitState(unit)
	local now = GetTime()
	if activeIgniteWeaponUnits[unit] then
		activeIgniteWeaponUnits[unit] = nil
		if now < activeIgniteWeaponEnd then
			local isOtherGuardAlive = false
			for trackedUnit in next, activeIgniteWeaponUnits do
				if UnitCanAttack("player", trackedUnit) and self:UnitLevel(trackedUnit) == 61 and not UnitIsDead(trackedUnit) then
					isOtherGuardAlive = true
					break
				end
				activeIgniteWeaponUnits[trackedUnit] = nil
			end
			if not isOtherGuardAlive then
				activeIgniteWeaponEnd = 0
				self:StopCastBar(1298437, 2)
			end
		else
			activeIgniteWeaponEnd = 0
			activeIgniteWeaponUnits = {}
		end
	end
	local targetList, count = self:GetTargetList()
	for i = 1, count do
		local scanUnit = targetList[i]
		if UnitCanAttack("player", scanUnit) and self:UnitLevel(scanUnit) == 61 and not UnitIsDead(scanUnit) then
			return
		end
	end
	prevBlastNova = 0
	self:StopBar(CL.count:format(self:GetRename(1298428), blastNovaCount))
	self:StopBar(self:GetRename(1298437, 3))
	if self:GetStage() == 3 then
		self:UnregisterEvent("UNIT_HEALTH")
		self:UnregisterEvent("NAME_PLATE_UNIT_REMOVED")
		self:UnregisterEvent("PLAYER_TARGET_CHANGED")
		self:UnregisterEvent("PLAYER_FOCUS_CHANGED")
		availableGuardUnits = {}
		polledGuard = {
			unit = nil,
			castBarID = nil,
			castStart = nil,
			castSpellID = nil,
			ignoredCastBarID = nil,
			prevIgniteWeapon = 0,
			prevBlastNova = 0,
		}
	end
end

function mod:UNIT_FLAGS(_, unit)
	if not activeBossCast.startTime or activeBossCast.spellID or self:GetStage() ~= 2 then return end
	if not UnitCanAttack("player", unit) or UnitIsDead(unit) or self:UnitLevel(unit) ~= -1 then return end
	local now = GetTime()
	if now - prevDeepBreath < 6 then return end
	if UnitSpellTargetName(unit) or not getActiveBossCastUnit() then return end
	self:Stage3(now - activeBossCast.startTime)
end

function mod:CHAT_MSG_MONSTER_EMOTE()
	local stage = self:GetStage()
	if stage == 1 then
		self:Stage2()
	elseif stage ~= 2 then
		return
	end

	local now = GetTime()
	if now - prevDeepBreath < 10 then return end
	prevDeepBreath = now
	self:CancelCallback(BOSS_CAST_CALLBACK_ID)
	if activeBossCast.startTime then
		activeBossCast.spellID = 1297517
		for trackedCastBarID in next, activeBossCast.units do
			bossCastSpellIDs[trackedCastBarID] = activeBossCast.spellID
		end
	end
	if polledBoss.castStart then
		polledBoss.castSpellID = 1297517
	end

	self:Message(1297517, "red", CL.count:format(self:GetRename(1297517), deepBreathCount))
	local remaining = activeBossCast.startTime and (5.0 - (now - activeBossCast.startTime)) or 4.8
	if remaining > 0.5 then
		self:CastBar(1297517, remaining, 2)
	end
	deepBreathCount = deepBreathCount + 1
	self:PlaySound(1297517, "warning")
end

function mod:UNIT_SPELLCAST_START(_, unit, castGUID, _, castBarID)
	if not castBarID or not UnitCanAttack("player", unit) then return end

	local level = self:UnitLevel(unit)
	if level == -1 then
		if bossCastCollector[castBarID] then return end
		local now = GetTime()
		local stage = self:GetStage()
		local maxCastDuration = stage == 2 and 5.5 or 3.0
		if not castGUID then
			if activeBossCast.startTime and now - activeBossCast.startTime < maxCastDuration then
				bossCastCollector[castBarID] = activeBossCast.startTime
				bossCastSpellIDs[castBarID] = activeBossCast.spellID
				activeBossCast.units[castBarID] = unit
			end
			return
		end
		if activeBossCast.startTime and now - activeBossCast.startTime < 0.8 then
			bossCastCollector[castBarID] = activeBossCast.startTime
			bossCastSpellIDs[castBarID] = activeBossCast.spellID
			activeBossCast.units[castBarID] = unit
			return
		end
		self:CancelCallback(BOSS_CAST_CALLBACK_ID)
		activeBossCast = {
			startTime = now,
			units = { [castBarID] = unit },
			spellID = nil,
			castBarSpellID = nil,
		}
		bossCastCollector = { [castBarID] = now }
		bossCastSpellIDs = {}
		polledBoss.castStart = nil
		polledBoss.castSpellID = nil

		if stage == 1 then
			if UnitSpellTargetName(unit) then
				self:Stage2()
				activeBossCast = {
					startTime = now,
					units = { [castBarID] = unit },
					spellID = 18392,
					castBarSpellID = nil,
				}
				bossCastCollector = { [castBarID] = now }
				bossCastSpellIDs = { [castBarID] = 18392 }
				self:StartFirstBlastNovaBar(0)
				if now - prevFireball >= 1.5 then
					prevFireball = now
					self:SecretTargetMessage(18392, "yellow", unit)
				end
				return
			end
			local isWingBuffetOnCooldown = prevWingBuffet > 0 and now - prevWingBuffet < 16.0
			local isFlameBreathOnCooldown = prevFlameBreath > 0 and now - prevFlameBreath < 11.8
			if isWingBuffetOnCooldown and not isFlameBreathOnCooldown then
				activeBossCast.spellID = 18435
				bossCastSpellIDs[castBarID] = 18435
				self:FlameBreath(0)
			elseif isFlameBreathOnCooldown and not isWingBuffetOnCooldown then
				activeBossCast.spellID = 18500
				bossCastSpellIDs[castBarID] = 18500
				self:WingBuffet(0)
			else
				self:ScheduleCallback(BOSS_CAST_CALLBACK_ID, 1.15, function() self:CheckStage1Cast() end)
			end
		elseif stage == 2 then
			if not hasStartedFirstBlastNovaBar then
				self:StartFirstBlastNovaBar(0)
			end
			if now - prevDeepBreath >= 6 then
				if UnitSpellTargetName(unit) then
					activeBossCast.spellID = 18392
					bossCastSpellIDs[castBarID] = 18392
					if now - prevFireball >= 1.5 then
						prevFireball = now
						self:SecretTargetMessage(18392, "yellow", unit)
					end
				else
					-- Backup if UNIT_FLAGS does not fire (e.g., off-screen polling or event arriving before cast start)
					self:ScheduleCallback(BOSS_CAST_CALLBACK_ID, 0.45, function() self:CheckStage3Landing() end)
				end
			end
		else
			local isBellowingRoarOnCooldown = prevBellowingRoar > 0 and now - prevBellowingRoar < 11.8
			local isFlameBreathOnCooldown = prevFlameBreath > 0 and now - prevFlameBreath < 7.0
			if isBellowingRoarOnCooldown and not isFlameBreathOnCooldown then
				activeBossCast.spellID = 18435
				bossCastSpellIDs[castBarID] = 18435
				self:FlameBreath(0)
			elseif isFlameBreathOnCooldown and not isBellowingRoarOnCooldown then
				activeBossCast.spellID = 22686
				bossCastSpellIDs[castBarID] = 22686
				self:BellowingRoar(0)
			else
				self:ScheduleCallback(BOSS_CAST_CALLBACK_ID, 1.6, function() self:CheckStage3Cast() end)
			end
		end
	elseif level == 61 then
		if guardCastCollector[castBarID] then return end
		if self:GetStage() == 1 then
			self:Stage2()
		end
		local now = GetTime()
		if not castGUID then
			local prevStart = guardLastCastStartByUnit[unit]
			if prevStart and now - prevStart < 5.5 then
				local prevCastBarID = guardLastCastBarIDByUnit[unit]
				guardCastCollector[castBarID] = prevStart
				guardLastCastBarIDByUnit[unit] = castBarID
				if prevCastBarID then
					local prevSpellID = guardCastSpellIDs[prevCastBarID]
					guardCastCollector[prevCastBarID] = nil
					guardCastSpellIDs[prevCastBarID] = nil
					guardCastSpellIDs[castBarID] = prevSpellID
					if activeBlastNovaUnits[prevCastBarID] then
						activeBlastNovaUnits[prevCastBarID] = nil
						activeBlastNovaUnits[castBarID] = unit
					end
					local hadCheckCallback = self:HasCallback(prevCastBarID)
					self:CancelCallback(prevCastBarID)
					if not prevSpellID and hadCheckCallback then
						local remaining = 2.5 - (now - prevStart)
						if remaining > 0.05 then
							self:ScheduleCallback(castBarID, remaining, function() self:CheckGuardBlastNova(castBarID, unit) end)
						else
							self:CheckGuardBlastNova(castBarID, unit)
						end
					end
				end
			end
			return
		end
		guardCastCollector[castBarID] = now
		guardLastCastStartByUnit[unit] = now
		guardLastCastBarIDByUnit[unit] = castBarID
		polledGuard.castStart = nil
		polledGuard.castSpellID = nil

		local prevIgniteWeaponTime = guardPrevIgniteWeaponByUnit[unit]
		local prevBlastNovaTime = guardPrevBlastNovaByUnit[unit]
		if prevIgniteWeaponTime and now - prevIgniteWeaponTime < 21.5 then
			guardCastSpellIDs[castBarID] = 1298428
			guardPrevBlastNovaByUnit[unit] = now
			self:BlastNova(0, castBarID, unit)
		elseif not (prevBlastNovaTime and now - prevBlastNovaTime < 34.0) then
			self:ScheduleCallback(castBarID, 2.5, function() self:CheckGuardBlastNova(castBarID, unit) end)
		end
	end
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or not UnitCanAttack("player", unit) then return end

	local level = self:UnitLevel(unit)
	if level == -1 then
		local castStart = bossCastCollector[castBarID]
		if not castStart then return end
		local castSpellID = bossCastSpellIDs[castBarID]
		if activeBossCast.units[castBarID] or activeBossCast.startTime == castStart then
			self:CancelCallback(BOSS_CAST_CALLBACK_ID)
			activeBossCast = {
				startTime = nil,
				units = {},
				spellID = nil,
				castBarSpellID = nil,
			}
			bossCastCollector = {}
			bossCastSpellIDs = {}
		else
			bossCastCollector[castBarID] = nil
			bossCastSpellIDs[castBarID] = nil
		end
		if castSpellID then return end

		local now = GetTime()
		local castDuration = now - castStart
		local stage = self:GetStage()
		if stage == 1 then
			if castDuration >= 0.5 and castDuration < 1.35 then
				self:WingBuffet(castDuration)
			elseif castDuration >= 1.6 and castDuration < 2.6 then
				self:FlameBreath(castDuration)
			end
		elseif stage == 2 then
			if castDuration >= 1.0 and castDuration < 1.85 then
				self:Stage3(castDuration)
			end
		else
			if castDuration >= 1.0 and castDuration < 1.85 then
				self:BellowingRoar(castDuration)
			elseif castDuration >= 1.85 and castDuration < 2.6 then
				self:FlameBreath(castDuration)
			end
		end
	elseif level == 61 then
		local castStart = guardCastCollector[castBarID]
		if not castStart then return end
		local castSpellID = guardCastSpellIDs[castBarID]
		if activeBlastNovaUnits[castBarID] then
			isGuardCastBarActive = false
			activeBlastNovaUnits = {}
		end
		clearGuardCastEntry(castBarID)
		if castSpellID or self:GetStage() == 1 then return end

		local now = GetTime()
		local castDuration = now - castStart
		if castDuration >= 1.5 and castDuration < 2.6 then
			guardPrevIgniteWeaponByUnit[unit] = castStart
			self:IgniteWeapon(castDuration, unit)
		elseif castDuration >= 4.2 and castDuration < 6.0 then
			guardPrevBlastNovaByUnit[unit] = castStart
			self:BlastNova(castDuration, nil, unit)
		end
	end
end

function mod:UNIT_SPELLCAST_STOP(_, _, _, _, castBarID)
	clearBossCastEntry(castBarID)
	clearGuardCastEntry(castBarID)
end

function mod:UNIT_SPELLCAST_INTERRUPTED(_, _, _, _, _, castBarID)
	clearBossCastEntry(castBarID)
	clearGuardCastEntry(castBarID)
end

function mod:CheckStage1Cast()
	if not activeBossCast.startTime or activeBossCast.spellID or self:GetStage() ~= 1 then return end
	if not getActiveBossCastUnit() then return end

	activeBossCast.spellID = 18435
	for trackedCastBarID in next, activeBossCast.units do
		bossCastSpellIDs[trackedCastBarID] = activeBossCast.spellID
	end
	local elapsed = GetTime() - activeBossCast.startTime
	self:FlameBreath(elapsed)
end

function mod:CheckStage3Landing()
	if not activeBossCast.startTime or activeBossCast.spellID or self:GetStage() ~= 2 then return end
	local unit = getActiveBossCastUnit()
	if not unit then return end

	local now = GetTime()
	if now - prevDeepBreath < 6 then return end
	if UnitSpellTargetName(unit) then
		activeBossCast.spellID = 18392
		for trackedCastBarID in next, activeBossCast.units do
			bossCastSpellIDs[trackedCastBarID] = activeBossCast.spellID
		end
		if now - prevFireball >= 1.5 then
			prevFireball = now
			self:SecretTargetMessage(18392, "yellow", unit)
		end
		return
	end

	local elapsed = now - activeBossCast.startTime
	self:Stage3(elapsed)
end

function mod:CheckStage3Cast()
	if not activeBossCast.startTime or activeBossCast.spellID or self:GetStage() ~= 3 then return end
	if not getActiveBossCastUnit() then return end

	activeBossCast.spellID = 18435
	for trackedCastBarID in next, activeBossCast.units do
		bossCastSpellIDs[trackedCastBarID] = activeBossCast.spellID
	end
	local elapsed = GetTime() - activeBossCast.startTime
	self:FlameBreath(elapsed)
end

function mod:CheckGuardBlastNova(castBarID, unit)
	local castStart = guardCastCollector[castBarID]
	if not castStart or guardCastSpellIDs[castBarID] or self:GetStage() == 1 then return end
	if self:UnitCastBarID(unit) ~= castBarID then
		clearGuardCastEntry(castBarID)
		return
	end
	guardCastSpellIDs[castBarID] = 1298428
	guardPrevBlastNovaByUnit[unit] = castStart
	local elapsed = GetTime() - castStart
	self:BlastNova(elapsed, castBarID, unit)
end

function mod:PollRaidTargets()
	local stage = self:GetStage()
	if stage ~= 2 and stage ~= 3 then return end

	local now = GetTime()

	-- Boss (level -1) off-screen polling for Stage 2 and Stage 3
	if activeBossCast.startTime and getActiveBossCastUnit() then
		polledBoss.castStart = nil
		polledBoss.castSpellID = nil
		if polledBoss.unit and UnitCanAttack("player", polledBoss.unit) and self:UnitLevel(polledBoss.unit) == -1 and not UnitIsDead(polledBoss.unit) then
			local directCastBarID = self:UnitCastBarID(polledBoss.unit)
			polledBoss.castBarID = directCastBarID
			polledBoss.ignoredCastBarID = directCastBarID
		end
	else
		local isBossUnitValid = polledBoss.unit and UnitCanAttack("player", polledBoss.unit) and self:UnitLevel(polledBoss.unit) == -1 and not UnitIsDead(polledBoss.unit)
		if not isBossUnitValid then
			if polledBoss.unit then
				availableBossUnits[polledBoss.unit] = nil
			end
			local newBossUnit = nil
			for scanUnit in next, availableBossUnits do
				if UnitCanAttack("player", scanUnit) and self:UnitLevel(scanUnit) == -1 and not UnitIsDead(scanUnit) then
					newBossUnit = scanUnit
					break
				end
				availableBossUnits[scanUnit] = nil
			end
			if newBossUnit then
				local newCastBarID = self:UnitCastBarID(newBossUnit)
				polledBoss.unit = newBossUnit
				if polledBoss.castStart then
					if newCastBarID then
						polledBoss.castBarID = newCastBarID
					end
				else
					polledBoss.castBarID = newCastBarID
					polledBoss.ignoredCastBarID = newCastBarID
				end
			else
				polledBoss = {
					unit = nil,
					castBarID = nil,
					castStart = nil,
					castSpellID = nil,
					ignoredCastBarID = nil,
				}
			end
		end

		if polledBoss.unit then
			local currentCastBarID = self:UnitCastBarID(polledBoss.unit)
			if currentCastBarID then
				if currentCastBarID ~= polledBoss.ignoredCastBarID then
					if not polledBoss.castStart then
						local estimatedStart = now - 0.1
						polledBoss.castStart = estimatedStart
						polledBoss.castBarID = currentCastBarID
						polledBoss.castSpellID = nil
						if stage == 2 then
							if not hasStartedFirstBlastNovaBar then
								self:StartFirstBlastNovaBar(0.1)
							end
							if now - prevDeepBreath >= 6 and UnitSpellTargetName(polledBoss.unit) then
								polledBoss.castSpellID = 18392
								if now - prevFireball >= 1.5 then
									prevFireball = now
									self:SecretTargetMessage(18392, "yellow", polledBoss.unit)
								end
							end
						else
							local isBellowingRoarOnCooldown = prevBellowingRoar > 0 and estimatedStart - prevBellowingRoar < 11.8
							local isFlameBreathOnCooldown = prevFlameBreath > 0 and estimatedStart - prevFlameBreath < 7.0
							if isBellowingRoarOnCooldown and not isFlameBreathOnCooldown then
								polledBoss.castSpellID = 18435
								self:FlameBreath(0.1)
							elseif isFlameBreathOnCooldown and not isBellowingRoarOnCooldown then
								polledBoss.castSpellID = 22686
								self:BellowingRoar(0.1)
							end
						end
					else
						if currentCastBarID ~= polledBoss.castBarID then
							if stage == 2 and polledBoss.castSpellID ~= 1297517 and now - prevDeepBreath >= 6 and now - polledBoss.castStart >= 2.8 then
								polledBoss.castStart = now - 0.1
								polledBoss.castBarID = currentCastBarID
								polledBoss.castSpellID = nil
								polledBoss.ignoredCastBarID = nil
								if UnitSpellTargetName(polledBoss.unit) then
									polledBoss.castSpellID = 18392
									if now - prevFireball >= 1.5 then
										prevFireball = now
										self:SecretTargetMessage(18392, "yellow", polledBoss.unit)
									end
								end
							else
								polledBoss.castBarID = currentCastBarID
							end
						end
						if not polledBoss.castSpellID then
							local elapsed = now - polledBoss.castStart
							if stage == 2 then
								if now - prevDeepBreath >= 6 then
									if UnitSpellTargetName(polledBoss.unit) then
										polledBoss.castSpellID = 18392
										if now - prevFireball >= 1.5 then
											prevFireball = now
											self:SecretTargetMessage(18392, "yellow", polledBoss.unit)
										end
									elseif elapsed >= 0.45 then
										self:Stage3(elapsed)
										return
									end
								end
							elseif elapsed >= 1.7 then
								polledBoss.castSpellID = 18435
								self:FlameBreath(elapsed)
							end
						end
					end
				end
			else
				polledBoss.ignoredCastBarID = nil
				if polledBoss.castStart then
					local castDuration = (now - 0.1) - polledBoss.castStart
					local elapsedFromStart = now - polledBoss.castStart
					local castSpellID = polledBoss.castSpellID
					polledBoss.castStart = nil
					polledBoss.castBarID = nil
					polledBoss.castSpellID = nil
					if not castSpellID then
						if stage == 2 then
							if now - prevDeepBreath >= 6 and castDuration >= 1.0 and castDuration < 1.75 then
								self:Stage3(elapsedFromStart)
								return
							end
						else
							if castDuration >= 1.0 and castDuration < 1.75 then
								self:BellowingRoar(elapsedFromStart)
							elseif castDuration >= 1.75 and castDuration < 2.6 then
								self:FlameBreath(elapsedFromStart)
							end
						end
					end
				end
			end
		end
	end

	-- Onyxian Lair Guard (level 61) off-screen polling for Stage 2 (and any survivors in Stage 3)
	if next(guardCastCollector) or polledGuard.unit or next(availableGuardUnits) then
		for trackedCastBarID, castStart in next, guardCastCollector do
			if now - castStart > 6 then
				clearGuardCastEntry(trackedCastBarID)
			end
		end
		if next(guardCastCollector) then
			polledGuard.castStart = nil
			polledGuard.castSpellID = nil
			if polledGuard.unit and UnitCanAttack("player", polledGuard.unit) and self:UnitLevel(polledGuard.unit) == 61 and not UnitIsDead(polledGuard.unit) then
				local directGuardCastBarID = self:UnitCastBarID(polledGuard.unit)
				polledGuard.castBarID = directGuardCastBarID
				polledGuard.ignoredCastBarID = directGuardCastBarID
			end
		else
			local isGuardUnitValid = polledGuard.unit and UnitCanAttack("player", polledGuard.unit) and self:UnitLevel(polledGuard.unit) == 61 and not UnitIsDead(polledGuard.unit)
			if not isGuardUnitValid then
				if polledGuard.unit then
					availableGuardUnits[polledGuard.unit] = nil
				end
				polledGuard = {
					unit = nil,
					castBarID = nil,
					castStart = nil,
					castSpellID = nil,
					ignoredCastBarID = nil,
					prevIgniteWeapon = 0,
					prevBlastNova = 0,
				}
				for scanUnit in next, availableGuardUnits do
					if UnitCanAttack("player", scanUnit) and self:UnitLevel(scanUnit) == 61 and not UnitIsDead(scanUnit) then
						polledGuard.unit = scanUnit
						local newGuardCastBarID = self:UnitCastBarID(scanUnit)
						polledGuard.castBarID = newGuardCastBarID
						polledGuard.ignoredCastBarID = newGuardCastBarID
						break
					end
					availableGuardUnits[scanUnit] = nil
				end
			end
			if polledGuard.unit then
				local currentGuardCastBarID = self:UnitCastBarID(polledGuard.unit)
				if currentGuardCastBarID then
					if currentGuardCastBarID ~= polledGuard.ignoredCastBarID then
						if not polledGuard.castStart then
							local estimatedStart = now - 0.1
							polledGuard.castStart = estimatedStart
							polledGuard.castBarID = currentGuardCastBarID
							polledGuard.castSpellID = nil
							if polledGuard.prevIgniteWeapon > 0 and estimatedStart - polledGuard.prevIgniteWeapon < 21.5 then
								polledGuard.castSpellID = 1298428
								polledGuard.prevBlastNova = estimatedStart
								self:BlastNova(0.1, nil, polledGuard.unit)
							end
						else
							if currentGuardCastBarID ~= polledGuard.castBarID then
								polledGuard.castBarID = currentGuardCastBarID
							end
							if not polledGuard.castSpellID then
								local elapsed = now - polledGuard.castStart
								if elapsed >= 2.6 and not (polledGuard.prevBlastNova > 0 and polledGuard.castStart - polledGuard.prevBlastNova < 34.0) then
									polledGuard.castSpellID = 1298428
									polledGuard.prevBlastNova = polledGuard.castStart
									self:BlastNova(elapsed, nil, polledGuard.unit)
								end
							end
						end
					end
				else
					polledGuard.ignoredCastBarID = nil
					if polledGuard.castStart then
						local castStart = polledGuard.castStart
						local castDuration = (now - 0.1) - castStart
						local elapsedFromStart = now - castStart
						local castSpellID = polledGuard.castSpellID
						polledGuard.castStart = nil
						polledGuard.castBarID = nil
						polledGuard.castSpellID = nil
						if not castSpellID then
							if castDuration >= 1.5 and castDuration < 2.65 then
								polledGuard.prevIgniteWeapon = castStart
								self:IgniteWeapon(elapsedFromStart, polledGuard.unit)
							elseif castDuration >= 4.2 and castDuration < 6.0 then
								polledGuard.prevBlastNova = castStart
								self:BlastNova(elapsedFromStart, nil, polledGuard.unit)
							end
						end
					end
				end
			end
		end
	end
	if polledBoss.unit or next(availableBossUnits) or polledGuard.unit or next(availableGuardUnits) then
		self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
	end
end

function mod:Stage2()
	if self:GetStage() ~= 1 then return end
	self:SetStage(2)

	self:CancelCallback(STAGE2_CALLBACK_ID)
	self:CancelCallback(BOSS_CAST_CALLBACK_ID)
	if activeBossCast.castBarSpellID then
		self:StopCastBar(activeBossCast.castBarSpellID, 2)
	end
	activeBossCast = {
		startTime = nil,
		units = {},
		spellID = nil,
		castBarSpellID = nil,
	}
	bossCastCollector = {}
	bossCastSpellIDs = {}
	polledBoss = {
		unit = nil,
		castBarID = nil,
		castStart = nil,
		castSpellID = nil,
		ignoredCastBarID = nil,
	}
	polledGuard = {
		unit = nil,
		castBarID = nil,
		castStart = nil,
		castSpellID = nil,
		ignoredCastBarID = nil,
		prevIgniteWeapon = 0,
		prevBlastNova = 0,
	}

	self:StopBar(CL.count:format(self:GetRename(18435), flameBreathCount))

	self:Message("stages", "cyan", self:GetRename("stages", 2), false)
	self:PlaySound("stages", "long")

	self:RegisterEvent("UNIT_FLAGS")
	self:RegisterEvent("UNIT_HEALTH")
	self:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
	self:RegisterEvent("PLAYER_TARGET_CHANGED")
	self:RegisterEvent("PLAYER_FOCUS_CHANGED")
	scanRaidTargets()
end

function mod:StartFirstBlastNovaBar(elapsedCast)
	elapsedCast = elapsedCast or 0
	if not hasStartedFirstBlastNovaBar and blastNovaCount == 1 then
		hasStartedFirstBlastNovaBar = true
		local blastNovaDelay = 26.6 - elapsedCast
		if blastNovaDelay > 0.5 then
			self:CDBar(1298428, {blastNovaDelay, nil, 5}, CL.count:format(self:GetRename(1298428), blastNovaCount))
		end
	end
end

function mod:Stage3(elapsedCast)
	if self:GetStage() == 3 then return end
	elapsedCast = elapsedCast or 0
	self:SetStage(3)
	self:UnregisterEvent("NAME_PLATE_UNIT_ADDED")
	self:UnregisterEvent("CHAT_MSG_MONSTER_EMOTE")
	self:UnregisterEvent("UNIT_FLAGS")

	self:CancelCallback(STAGE2_CALLBACK_ID)
	self:CancelCallback(BOSS_CAST_CALLBACK_ID)
	if activeBossCast.castBarSpellID then
		self:StopCastBar(activeBossCast.castBarSpellID, 2)
	end
	activeBossCast = {
		startTime = nil,
		units = {},
		spellID = nil,
		castBarSpellID = nil,
	}
	bossCastCollector = {}
	bossCastSpellIDs = {}
	polledBoss = {
		unit = nil,
		castBarID = nil,
		castStart = nil,
		castSpellID = nil,
		ignoredCastBarID = nil,
	}

	local hasLivingGuard = next(guardCastCollector) ~= nil
	if not hasLivingGuard then
		local targetList, count = self:GetTargetList()
		for i = 1, count do
			local scanUnit = targetList[i]
			if UnitCanAttack("player", scanUnit) and self:UnitLevel(scanUnit) == 61 and not UnitIsDead(scanUnit) then
				hasLivingGuard = true
				break
			end
		end
	end
	if not hasLivingGuard then
		self:UnregisterEvent("UNIT_HEALTH")
		self:UnregisterEvent("NAME_PLATE_UNIT_REMOVED")
		self:UnregisterEvent("PLAYER_TARGET_CHANGED")
		self:UnregisterEvent("PLAYER_FOCUS_CHANGED")
		for castBarID in next, guardCastCollector do
			self:CancelCallback(castBarID)
		end
		guardCastCollector = {}
		guardCastSpellIDs = {}
		guardLastCastStartByUnit = {}
		guardLastCastBarIDByUnit = {}
		guardPrevIgniteWeaponByUnit = {}
		guardPrevBlastNovaByUnit = {}
		if isGuardCastBarActive then
			self:StopCastBar(1298428, 2)
			isGuardCastBarActive = false
		end
		if GetTime() < activeIgniteWeaponEnd then
			self:StopCastBar(1298437, 2)
		end
		activeBlastNovaUnits = {}
		activeIgniteWeaponUnits = {}
		activeIgniteWeaponEnd = 0
		availableGuardUnits = {}
		polledGuard = {
			unit = nil,
			castBarID = nil,
			castStart = nil,
			castSpellID = nil,
			ignoredCastBarID = nil,
			prevIgniteWeapon = 0,
			prevBlastNova = 0,
		}

		self:StopBar(CL.count:format(self:GetRename(1298428), blastNovaCount))
		self:StopBar(self:GetRename(1298437, 3))
	end

	self:StopBar(CL.count:format(self:GetRename(18435), flameBreathCount))

	prevFlameBreath = 0

	self:Message("stages", "cyan", self:GetRename("stages", 3), false)
	self:PlaySound("stages", "long")

	self:BellowingRoar(elapsedCast)
	scanRaidTargets()
end

function mod:FlameBreath(elapsedCast) -- Frontal Cone
	elapsedCast = elapsedCast or 0
	local now = GetTime()
	if now - prevFlameBreath < 5 then return end
	prevFlameBreath = now - elapsedCast
	if polledBoss.unit and not polledBoss.castStart and UnitCanAttack("player", polledBoss.unit) and self:UnitLevel(polledBoss.unit) == -1 then
		local currentCastBarID = self:UnitCastBarID(polledBoss.unit)
		if currentCastBarID then
			polledBoss.castBarID = currentCastBarID
			polledBoss.ignoredCastBarID = currentCastBarID
		end
	end
	local isStage1 = self:GetStage() == 1

	local flameBreathText = CL.count:format(self:GetRename(18435), flameBreathCount)
	if isStage1 then
		self:StopBar(flameBreathText)
	end
	self:Message(18435, "orange", flameBreathText)
	if elapsedCast < 1.5 then
		activeBossCast.castBarSpellID = 18435
		self:CastBar(18435, 2.0 - elapsedCast, 2)
	end
	flameBreathCount = flameBreathCount + 1
	if isStage1 then
		self:CDBar(18435, {12.1 - elapsedCast, nil, 10}, CL.count:format(self:GetRename(18435), flameBreathCount))
	end
	self:PlaySound(18435, "alert")
end

function mod:WingBuffet(elapsedCast) -- Tank Knockback
	elapsedCast = elapsedCast or 0
	local now = GetTime()
	if now - prevWingBuffet < 5 then return end
	prevWingBuffet = now - elapsedCast

	self:Message(18500, "purple", CL.count:format(self:GetRename(18500), wingBuffetCount))
	wingBuffetCount = wingBuffetCount + 1
	self:PlaySound(18500, "info")
end

function mod:BlastNova(elapsedCast, castBarID, unit)
	elapsedCast = elapsedCast or 0
	local now = GetTime()
	local castStart = now - elapsedCast
	if prevBlastNova == 0 or castStart - prevBlastNova >= 20 then
		prevBlastNova = castStart
		hasStartedFirstBlastNovaBar = true
		hasUpdatedFirstBlastNovaBar = true

		self:StopBar(CL.count:format(self:GetRename(1298428), blastNovaCount))
		self:StopBar(self:GetRename(1298437, 3))
		local nextDelay = blastNovaCount == 1 and 40.4 or 35.1
		blastNovaCount = blastNovaCount + 1
		self:CDBar(1298428, {nextDelay - elapsedCast, nil, 15}, CL.count:format(self:GetRename(1298428), blastNovaCount))
	end
	if unit and (unit == "target" or self:UnitWithinRange(unit, 20)) then
		if prevBlastNovaAlert == 0 or castStart - prevBlastNovaAlert >= 1.0 then
			prevBlastNovaAlert = castStart
			self:Message(1298428, "red", CL.count:format(self:GetRename(1298428), blastNovaCount - 1))
			if elapsedCast < 4.5 then
				if isGuardCastBarActive then
					self:StopCastBar(1298428, 2)
				end
				isGuardCastBarActive = true
				activeBlastNovaUnits = castBarID and { [castBarID] = unit } or {}
				self:CastBar(1298428, 5.0 - elapsedCast, 2)
			end
			self:PlaySound(1298428, "alarm")
		elseif castBarID and isGuardCastBarActive then
			activeBlastNovaUnits[castBarID] = unit
		end
	end
end

function mod:IgniteWeapon(elapsedCast, unit)
	elapsedCast = elapsedCast or 0
	local now = GetTime()
	local castStart = now - elapsedCast
	if not hasUpdatedFirstBlastNovaBar and prevBlastNova == 0 then
		local maxTime = hasStartedFirstBlastNovaBar and 26.6 or nil
		hasStartedFirstBlastNovaBar = true
		hasUpdatedFirstBlastNovaBar = true
		self:CDBar(1298428, {19.2 - elapsedCast, maxTime, 5}, CL.count:format(self:GetRename(1298428), blastNovaCount))
	elseif prevBlastNova > 0 then
		local sinceBlastNova = castStart - prevBlastNova
		if sinceBlastNova >= 24 and now - prevBlastNovaBarUpdate >= 10 then
			prevBlastNovaBarUpdate = now
			self:StopBar(self:GetRename(1298437, 3))
			local maxTime = blastNovaCount == 2 and 40.4 or 46.1
			self:CDBar(1298428, {10.1 - elapsedCast, maxTime, 5}, CL.count:format(self:GetRename(1298428), blastNovaCount))
		elseif blastNovaCount >= 3 and sinceBlastNova >= 9.5 and sinceBlastNova < 24 and now - prevIgniteWeaponBar >= 10 then
			prevIgniteWeaponBar = now
			self:CDBar(1298437, {22.2 - elapsedCast, nil, 5}, self:GetRename(1298437, 3))
		end
	end
	if not unit or (unit ~= "target" and not self:UnitWithinRange(unit, 20)) then return end
	if now - prevIgniteWeapon < 2 then
		if now < activeIgniteWeaponEnd then
			activeIgniteWeaponUnits[unit] = true
		end
		return
	end
	prevIgniteWeapon = now
	if now >= activeIgniteWeaponEnd then
		activeIgniteWeaponUnits = { [unit] = true }
	else
		activeIgniteWeaponUnits[unit] = true
	end
	activeIgniteWeaponEnd = now + 10

	self:Message(1298437, "yellow", self:GetRename(1298437, 1))
	self:CastBar(1298437, 10, 2)
	self:PlaySound(1298437, "info")
end

function mod:BellowingRoar(elapsedCast) -- Fear
	elapsedCast = elapsedCast or 0
	local now = GetTime()
	if now - prevBellowingRoar < 5 then return end
	prevBellowingRoar = now - elapsedCast
	if polledBoss.unit and not polledBoss.castStart and UnitCanAttack("player", polledBoss.unit) and self:UnitLevel(polledBoss.unit) == -1 then
		local currentCastBarID = self:UnitCastBarID(polledBoss.unit)
		if currentCastBarID then
			polledBoss.castBarID = currentCastBarID
			polledBoss.ignoredCastBarID = currentCastBarID
		end
	end

	self:Message(22686, "yellow", CL.count:format(self:GetRename(22686), bellowingRoarCount))
	if elapsedCast < 1.2 then
		activeBossCast.castBarSpellID = 22686
		self:CastBar(22686, 1.5 - elapsedCast, 2)
	end
	bellowingRoarCount = bellowingRoarCount + 1
	self:PlaySound(22686, "info")
end
