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

local GUARD_SCAN_UNITS = {
	"target", "focus", "mouseover",
	"nameplate1", "nameplate2", "nameplate3", "nameplate4", "nameplate5", "nameplate6", "nameplate7", "nameplate8", "nameplate9", "nameplate10",
	"nameplate11", "nameplate12", "nameplate13", "nameplate14", "nameplate15", "nameplate16", "nameplate17", "nameplate18", "nameplate19", "nameplate20",
	"nameplate21", "nameplate22", "nameplate23", "nameplate24", "nameplate25", "nameplate26", "nameplate27", "nameplate28", "nameplate29", "nameplate30",
	"nameplate31", "nameplate32", "nameplate33", "nameplate34", "nameplate35", "nameplate36", "nameplate37", "nameplate38", "nameplate39", "nameplate40",
}

local bossCastCollector = {}
local bossCastHandled = {}
local activeBossCastStart = nil
local activeBossCastUnits = {}
local activeBossCastHandled = nil
local activeBossCastBarMsg = nil
local bossCastCheckTimer = nil
local guardCastCollector = {}
local guardCastHandled = {}
local guardCastTimers = {}
local activeBlastNovaUnits = {}
local activeGuardCastBarMsg = nil
local activeIgniteWeaponUnits = {}
local activeIgniteWeaponEnd = 0
local pullTime = 0
local lastStage1BossCast = 0
local stage2TargetCheckTimer = nil
local stage2TargetCheckUnit = nil
local stage2FireballSeen = false
local blastNovaAnchored = false
local flameBreathCount = 1
local wingBuffetCount = 1
local deepBreathCount = 1
local blastNovaCount = 1
local bellowingRoarCount = 1
local prevFlameBreath = 0
local prevWingBuffet = 0
local prevDeepBreath = 0
local prevBlastNova = 0
local prevBlastNovaAlert = 0
local prevIgniteWeapon = 0
local prevBellowingRoar = 0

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
	[18435] = {CL.frontal_cone}, -- Flame Breath (Frontal Cone)
	[18500] = {CL.tank_knockback}, -- Wing Buffet (Tank Knockback)
	[1297517] = {L.deep_breath}, -- Breath (Deep Breath)
	[1298428] = {1298428}, -- Blast Nova
	[1298437] = {CL.on:format(mod:SpellName(1298437), L.lair_guard), CL.cast:format(mod:SpellName(1298437)), notes = {CL.messageNote, CL.castTimerNote}, original = false}, -- Ignite Weapon
	[22686] = {CL.fear}, -- Bellowing Roar (Fear)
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
		{18435, "CASTBAR"}, -- Flame Breath
		18500, -- Wing Buffet
		-- Stage 2
		{1297517, "EMPHASIZE", "CASTBAR", "CASTBAR_COUNTDOWN"}, -- Breath
		-- Stage 3
		{22686, "CASTBAR"}, -- Bellowing Roar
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
	bossCastHandled = {}
	activeBossCastStart = nil
	activeBossCastUnits = {}
	activeBossCastHandled = nil
	activeBossCastBarMsg = nil
	bossCastCheckTimer = nil
	guardCastCollector = {}
	guardCastHandled = {}
	guardCastTimers = {}
	activeBlastNovaUnits = {}
	activeGuardCastBarMsg = nil
	activeIgniteWeaponUnits = {}
	activeIgniteWeaponEnd = 0
	local now = GetTime()
	pullTime = now
	lastStage1BossCast = now
	stage2TargetCheckTimer = nil
	stage2TargetCheckUnit = nil
	stage2FireballSeen = false
	blastNovaAnchored = false
	flameBreathCount = 1
	wingBuffetCount = 1
	deepBreathCount = 1
	blastNovaCount = 1
	bellowingRoarCount = 1
	prevFlameBreath = 0
	prevWingBuffet = 0
	prevDeepBreath = 0
	prevBlastNova = 0
	prevBlastNovaAlert = 0
	prevIgniteWeapon = 0
	prevBellowingRoar = 0

	self:SetStage(1)
	local stageText = self:GetRename("stages", 1)
	self:Message("stages", "cyan", stageText, false)
	self:PlaySound("stages", "long")

	local flameBreathText = CL.count:format(self:GetRename(18435), flameBreathCount)
	local wingBuffetText = CL.count:format(self:GetRename(18500), wingBuffetCount)
	self:CDBar(18435, 10.2, flameBreathText) -- Flame Breath
	self:CDBar(18500, 10.5, wingBuffetText) -- Wing Buffet

	self:RegisterEvent("UNIT_SPELLCAST_START")
	self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	self:RegisterEvent("UNIT_SPELLCAST_STOP")
	self:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED")
	self:RegisterEvent("UNIT_TARGET")
	self:RegisterEvent("NAME_PLATE_UNIT_ADDED")
end

--------------------------------------------------------------------------------
-- Event Handlers
--

local function clearBossCastEntry(castBarID)
	if not castBarID then return end
	local castStart = bossCastCollector[castBarID]
	bossCastCollector[castBarID] = nil
	bossCastHandled[castBarID] = nil
	if activeBossCastUnits[castBarID] or (castStart and activeBossCastStart == castStart) then
		if bossCastCheckTimer then
			mod:CancelTimer(bossCastCheckTimer)
			bossCastCheckTimer = nil
		end
		if activeBossCastBarMsg then
			mod:StopCastBar(activeBossCastBarMsg)
			activeBossCastBarMsg = nil
		end
		for trackedCastBarID in next, activeBossCastUnits do
			bossCastCollector[trackedCastBarID] = nil
			bossCastHandled[trackedCastBarID] = nil
		end
		activeBossCastStart = nil
		activeBossCastUnits = {}
		activeBossCastHandled = nil
	end
end

local function getActiveBossCastUnit()
	for trackedCastBarID, unit in next, activeBossCastUnits do
		local _, _, _, _, _, _, _, _, _, currentCastBarID = UnitCastingInfo(unit)
		if currentCastBarID == trackedCastBarID then
			return unit
		end
		activeBossCastUnits[trackedCastBarID] = nil
		bossCastCollector[trackedCastBarID] = nil
		bossCastHandled[trackedCastBarID] = nil
	end
	activeBossCastStart = nil
	activeBossCastUnits = {}
	activeBossCastHandled = nil
	return nil
end

local function clearGuardCastEntry(castBarID)
	if not castBarID then return end
	if guardCastTimers[castBarID] then
		mod:CancelTimer(guardCastTimers[castBarID])
		guardCastTimers[castBarID] = nil
	end
	guardCastCollector[castBarID] = nil
	guardCastHandled[castBarID] = nil
	if activeBlastNovaUnits[castBarID] then
		activeBlastNovaUnits[castBarID] = nil
		if activeGuardCastBarMsg then
			for trackedCastBarID, unit in next, activeBlastNovaUnits do
				local _, _, _, _, _, _, _, _, _, currentCastBarID = UnitCastingInfo(unit)
				if currentCastBarID == trackedCastBarID then
					return
				end
				activeBlastNovaUnits[trackedCastBarID] = nil
			end
			mod:StopCastBar(activeGuardCastBarMsg)
			activeGuardCastBarMsg = nil
		end
	end
end

function mod:UNIT_TARGET(_, unit)
	if self:GetStage() ~= 1 or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local now = GetTime()
	if now - pullTime < 30 then return end
	if not UnitExists(unit .. "target") then
		if not stage2TargetCheckTimer then
			stage2TargetCheckUnit = unit
			stage2TargetCheckTimer = self:ScheduleTimer(function() self:CheckStage2Takeoff() end, 2.5)
		end
	elseif stage2TargetCheckTimer then
		self:CancelTimer(stage2TargetCheckTimer)
		stage2TargetCheckTimer = nil
		stage2TargetCheckUnit = nil
	end
end

function mod:CheckStage2Takeoff()
	stage2TargetCheckTimer = nil
	local checkUnit = stage2TargetCheckUnit
	stage2TargetCheckUnit = nil
	if self:GetStage() ~= 1 then return end

	local candidates = checkUnit and { checkUnit, "target", "focus" } or { "target", "focus" }
	local sawBossUnit = false
	for i = 1, #candidates do
		local unit = candidates[i]
		if UnitExists(unit) and self:UnitLevel(unit) == -1 and UnitCanAttack("player", unit) then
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
	if self:GetStage() == 1 and self:UnitLevel(unit) == 61 and UnitCanAttack("player", unit) then
		self:Stage2()
	end
end

function mod:UNIT_HEALTH(_, unit)
	if not UnitIsDead(unit) or self:UnitLevel(unit) ~= 61 or not UnitCanAttack("player", unit) then return end
	local now = GetTime()
	if activeIgniteWeaponUnits[unit] then
		activeIgniteWeaponUnits[unit] = nil
		if now < activeIgniteWeaponEnd then
			local otherAlive = false
			for trackedUnit in next, activeIgniteWeaponUnits do
				if UnitExists(trackedUnit) and self:UnitLevel(trackedUnit) == 61 and not UnitIsDead(trackedUnit) and UnitCanAttack("player", trackedUnit) then
					otherAlive = true
					break
				end
				activeIgniteWeaponUnits[trackedUnit] = nil
			end
			if not otherAlive then
				activeIgniteWeaponEnd = 0
				self:StopBar(self:GetRename(1298437, 2))
			end
		end
	end
	for i = 1, #GUARD_SCAN_UNITS do -- XXX add a helper API to prototype
		local scanUnit = GUARD_SCAN_UNITS[i]
		if UnitExists(scanUnit) and self:UnitLevel(scanUnit) == 61 and not UnitIsDead(scanUnit) and UnitCanAttack("player", scanUnit) then
			return
		end
	end
	for groupUnit in self:IterateGroup(true) do -- XXX add a helper API to prototype without concatenation
		local scanUnit = groupUnit .. "target"
		if UnitExists(scanUnit) and self:UnitLevel(scanUnit) == 61 and not UnitIsDead(scanUnit) and UnitCanAttack("player", scanUnit) then
			return
		end
	end
	local blastNovaText = CL.count:format(self:GetRename(1298428), blastNovaCount)
	self:StopBar(blastNovaText)
end

-- TODO: Verify on a Deep Breath Transcriptor log
function mod:CHAT_MSG_RAID_BOSS_EMOTE()
	if self:GetStage() ~= 2 then return end
	self:DeepBreath(0)
end

-- TODO: Verify on a Deep Breath Transcriptor log
function mod:CHAT_MSG_MONSTER_EMOTE()
	if self:GetStage() ~= 2 then return end
	self:DeepBreath(0)
end

function mod:UNIT_SPELLCAST_START(_, unit, castGUID, _, castBarID)
	if not castBarID or not UnitCanAttack("player", unit) then return end

	local level = self:UnitLevel(unit)
	if level == -1 then
		if bossCastCollector[castBarID] then return end
		local now = GetTime()
		local stage = self:GetStage()
		local maxCastDur = stage == 2 and 5.5 or 3.0
		if not castGUID then
			if activeBossCastStart and now - activeBossCastStart < maxCastDur then
				bossCastCollector[castBarID] = activeBossCastStart
				bossCastHandled[castBarID] = activeBossCastHandled
				activeBossCastUnits[castBarID] = unit
			end
			return
		end
		if activeBossCastStart and now - activeBossCastStart < 0.8 then
			bossCastCollector[castBarID] = activeBossCastStart
			bossCastHandled[castBarID] = activeBossCastHandled
			activeBossCastUnits[castBarID] = unit
			return
		end
		local staleCastBarID = next(activeBossCastUnits)
		if staleCastBarID then
			activeBossCastBarMsg = nil
			clearBossCastEntry(staleCastBarID)
		end
		activeBossCastStart = now
		activeBossCastUnits = { [castBarID] = unit }
		activeBossCastHandled = nil
		bossCastCollector[castBarID] = now

		if stage == 1 then
			if prevWingBuffet > 0 and now - prevWingBuffet < 16.5 then
				activeBossCastHandled = 18435
				bossCastHandled[castBarID] = 18435
				self:FlameBreath(0)
			elseif prevFlameBreath > 0 and now - prevFlameBreath < 11.8 then
				activeBossCastHandled = 18500
				bossCastHandled[castBarID] = 18500
				self:WingBuffet(0)
			else
				bossCastCheckTimer = self:ScheduleTimer(function() self:CheckStage1Cast() end, 1.25)
			end
		elseif stage == 2 then
			if not stage2FireballSeen then
				self:AnchorStage2Guards(0)
			end
			bossCastCheckTimer = self:ScheduleTimer(function() self:CheckDeepBreath() end, 3.6)
		else
			if prevBellowingRoar > 0 and now - prevBellowingRoar < 11.8 then
				activeBossCastHandled = 18435
				bossCastHandled[castBarID] = 18435
				self:FlameBreath(0)
			elseif prevFlameBreath > 0 and now - prevFlameBreath < 7.0 then
				activeBossCastHandled = 22686
				bossCastHandled[castBarID] = 22686
				self:BellowingRoar(0)
			else
				bossCastCheckTimer = self:ScheduleTimer(function() self:CheckStage3Cast() end, 1.75)
			end
		end
	elseif level == 61 then
		if not castGUID or guardCastCollector[castBarID] then return end
		if self:GetStage() == 1 then
			self:Stage2()
		end
		if self:GetStage() ~= 2 then return end
		local now = GetTime()
		guardCastCollector[castBarID] = now
		guardCastTimers[castBarID] = self:ScheduleTimer(function() self:CheckGuardBlastNova(castBarID, unit) end, 2.4)
	end
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or not UnitCanAttack("player", unit) then return end

	local level = self:UnitLevel(unit)
	if level == -1 then
		local castStart = bossCastCollector[castBarID]
		if not castStart then return end
		local handled = bossCastHandled[castBarID]
		if activeBossCastUnits[castBarID] or activeBossCastStart == castStart then
			activeBossCastBarMsg = nil
		end
		clearBossCastEntry(castBarID)
		if handled then return end

		local now = GetTime()
		local castDuration = now - castStart
		local stage = self:GetStage()
		if stage == 1 then
			if castDuration >= 0.5 and castDuration < 1.35 then
				self:WingBuffet(castDuration)
			elseif castDuration >= 1.6 and castDuration < 2.6 then
				self:FlameBreath(castDuration)
			elseif castDuration >= 2.6 and now - lastStage1BossCast >= 22 and now - pullTime >= 60 then
				self:Stage2()
				self:AnchorStage2Guards(castDuration)
				if castDuration >= 4.2 and castDuration < 6.0 then
					self:DeepBreath(castDuration)
				end
			end
		elseif stage == 2 then
			if castDuration >= 1.0 and castDuration < 1.85 then
				self:Stage3(castDuration)
			elseif castDuration >= 4.2 and castDuration < 6.0 then
				self:DeepBreath(castDuration)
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
		local handled = guardCastHandled[castBarID]
		if activeBlastNovaUnits[castBarID] then
			activeGuardCastBarMsg = nil
			activeBlastNovaUnits = {}
		end
		clearGuardCastEntry(castBarID)
		if handled or self:GetStage() ~= 2 then return end

		local now = GetTime()
		local castDuration = now - castStart
		if castDuration >= 1.5 and castDuration < 2.4 then
			self:IgniteWeapon(castDuration, unit)
		elseif castDuration >= 4.2 and castDuration < 6.0 then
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
	bossCastCheckTimer = nil
	if not activeBossCastStart or activeBossCastHandled or self:GetStage() ~= 1 then return end
	if not getActiveBossCastUnit() then return end

	activeBossCastHandled = 18435
	for trackedCastBarID in next, activeBossCastUnits do
		bossCastHandled[trackedCastBarID] = activeBossCastHandled
	end
	local elapsed = GetTime() - activeBossCastStart
	self:FlameBreath(elapsed)
end

function mod:CheckDeepBreath()
	bossCastCheckTimer = nil
	if not activeBossCastStart or activeBossCastHandled or self:GetStage() ~= 2 then return end
	if not getActiveBossCastUnit() then return end

	activeBossCastHandled = 1297517
	for trackedCastBarID in next, activeBossCastUnits do
		bossCastHandled[trackedCastBarID] = activeBossCastHandled
	end
	local elapsed = GetTime() - activeBossCastStart
	self:DeepBreath(elapsed)
end

function mod:CheckStage3Cast()
	bossCastCheckTimer = nil
	if not activeBossCastStart or activeBossCastHandled or self:GetStage() ~= 3 then return end
	if not getActiveBossCastUnit() then return end

	activeBossCastHandled = 18435
	for trackedCastBarID in next, activeBossCastUnits do
		bossCastHandled[trackedCastBarID] = activeBossCastHandled
	end
	local elapsed = GetTime() - activeBossCastStart
	self:FlameBreath(elapsed)
end

function mod:CheckGuardBlastNova(castBarID, unit)
	guardCastTimers[castBarID] = nil
	local castStart = guardCastCollector[castBarID]
	if not castStart or guardCastHandled[castBarID] or self:GetStage() ~= 2 then return end
	local _, _, _, _, _, _, _, _, _, currentCastBarID = UnitCastingInfo(unit)
	if currentCastBarID ~= castBarID then
		clearGuardCastEntry(castBarID)
		return
	end
	guardCastHandled[castBarID] = 1298428
	local elapsed = GetTime() - castStart
	self:BlastNova(elapsed, castBarID, unit)
end

function mod:Stage2()
	if self:GetStage() ~= 1 then return end
	self:SetStage(2)
	self:UnregisterEvent("UNIT_TARGET")
	self:UnregisterEvent("NAME_PLATE_UNIT_ADDED")

	if stage2TargetCheckTimer then
		self:CancelTimer(stage2TargetCheckTimer)
		stage2TargetCheckTimer = nil
		stage2TargetCheckUnit = nil
	end
	if bossCastCheckTimer then
		self:CancelTimer(bossCastCheckTimer)
		bossCastCheckTimer = nil
	end
	activeBossCastStart = nil
	activeBossCastUnits = {}
	activeBossCastHandled = nil
	activeBossCastBarMsg = nil
	bossCastCollector = {}
	bossCastHandled = {}

	local flameBreathText = CL.count:format(self:GetRename(18435), flameBreathCount)
	local wingBuffetText = CL.count:format(self:GetRename(18500), wingBuffetCount)
	self:StopBar(flameBreathText)
	self:StopBar(wingBuffetText)

	local stageText = self:GetRename("stages", 2)
	self:Message("stages", "cyan", stageText, false)
	self:PlaySound("stages", "long")

	self:RegisterEvent("UNIT_HEALTH")
	-- TODO: Verify on a Deep Breath Transcriptor log
	self:RegisterEvent("CHAT_MSG_RAID_BOSS_EMOTE")
	self:RegisterEvent("CHAT_MSG_MONSTER_EMOTE")
end

function mod:AnchorStage2Guards(elapsedCast)
	elapsedCast = elapsedCast or 0
	stage2FireballSeen = true
	if not blastNovaAnchored and blastNovaCount == 1 then
		blastNovaAnchored = true
		local novaDelay = 27.9 - elapsedCast
		if novaDelay > 0.5 then
			local novaText = CL.count:format(self:GetRename(1298428), blastNovaCount)
			self:CDBar(1298428, {novaDelay, nil, 5}, novaText)
		end
	end
end

function mod:Stage3(elapsedCast)
	if self:GetStage() == 3 then return end
	elapsedCast = elapsedCast or 0
	self:SetStage(3)
	self:UnregisterEvent("UNIT_TARGET")
	self:UnregisterEvent("NAME_PLATE_UNIT_ADDED")
	self:UnregisterEvent("UNIT_HEALTH")
	self:UnregisterEvent("CHAT_MSG_RAID_BOSS_EMOTE")
	self:UnregisterEvent("CHAT_MSG_MONSTER_EMOTE")

	if stage2TargetCheckTimer then
		self:CancelTimer(stage2TargetCheckTimer)
		stage2TargetCheckTimer = nil
		stage2TargetCheckUnit = nil
	end
	if bossCastCheckTimer then
		self:CancelTimer(bossCastCheckTimer)
		bossCastCheckTimer = nil
	end
	for _, timer in next, guardCastTimers do
		self:CancelTimer(timer)
	end
	guardCastTimers = {}
	guardCastCollector = {}
	guardCastHandled = {}
	if activeBossCastBarMsg then
		self:StopCastBar(activeBossCastBarMsg)
		activeBossCastBarMsg = nil
	end
	if activeGuardCastBarMsg then
		self:StopCastBar(activeGuardCastBarMsg)
		activeGuardCastBarMsg = nil
	end
	activeBlastNovaUnits = {}
	activeIgniteWeaponUnits = {}
	activeIgniteWeaponEnd = 0
	activeBossCastStart = nil
	activeBossCastUnits = {}
	activeBossCastHandled = nil
	bossCastCollector = {}
	bossCastHandled = {}

	local blastNovaText = CL.count:format(self:GetRename(1298428), blastNovaCount)
	local wingBuffetText = CL.count:format(self:GetRename(18500), wingBuffetCount)
	local stage1FlameBreathText = CL.count:format(self:GetRename(18435), flameBreathCount)
	self:StopBar(blastNovaText)
	self:StopBar(wingBuffetText)
	self:StopBar(stage1FlameBreathText)

	prevFlameBreath = 0

	local stageText = self:GetRename("stages", 3)
	self:Message("stages", "cyan", stageText, false)
	self:PlaySound("stages", "long")

	local flameBreathText = CL.count:format(self:GetRename(18435), flameBreathCount)
	self:CDBar(18435, 6.1 - elapsedCast, flameBreathText) -- Flame Breath

	self:BellowingRoar(elapsedCast)
end

function mod:FlameBreath(elapsedCast)
	elapsedCast = elapsedCast or 0
	local now = GetTime()
	if now - prevFlameBreath < 5 then return end
	prevFlameBreath = now - elapsedCast
	if self:GetStage() == 1 then
		lastStage1BossCast = now
	end

	local msg = CL.count:format(self:GetRename(18435), flameBreathCount)
	self:StopBar(msg)
	self:Message(18435, "orange", msg)
	if elapsedCast < 1.5 then
		activeBossCastBarMsg = msg
		self:CastBar(18435, 2.0 - elapsedCast, msg)
	end
	flameBreathCount = flameBreathCount + 1
	local cd = self:GetStage() == 1 and 12.1 or 7.3
	local nextText = CL.count:format(self:GetRename(18435), flameBreathCount)
	self:CDBar(18435, cd - elapsedCast, nextText)
	self:PlaySound(18435, "alert")
end

function mod:WingBuffet(elapsedCast)
	elapsedCast = elapsedCast or 0
	local now = GetTime()
	if now - prevWingBuffet < 5 then return end
	prevWingBuffet = now - elapsedCast
	lastStage1BossCast = now

	local msg = CL.count:format(self:GetRename(18500), wingBuffetCount)
	self:StopBar(msg)
	self:Message(18500, "purple", msg)
	wingBuffetCount = wingBuffetCount + 1
	local nextText = CL.count:format(self:GetRename(18500), wingBuffetCount)
	self:CDBar(18500, 17.0 - elapsedCast, nextText)
	self:PlaySound(18500, "info")
end

function mod:DeepBreath(elapsedCast)
	elapsedCast = elapsedCast or 0
	local now = GetTime()
	if now - prevDeepBreath < 10 then return end
	prevDeepBreath = now - elapsedCast

	local msg = CL.count:format(self:GetRename(1297517), deepBreathCount)
	self:Message(1297517, "red", msg)
	if elapsedCast < 4.5 then
		if elapsedCast > 0 then
			activeBossCastBarMsg = msg
		end
		self:CastBar(1297517, 5.0 - elapsedCast, msg)
	end
	deepBreathCount = deepBreathCount + 1
	self:PlaySound(1297517, "warning")
end

function mod:BlastNova(elapsedCast, castBarID, unit)
	elapsedCast = elapsedCast or 0
	local now = GetTime()
	if now - prevBlastNova >= 10 then
		prevBlastNova = now - elapsedCast
		blastNovaAnchored = true

		local msg = CL.count:format(self:GetRename(1298428), blastNovaCount)
		self:StopBar(msg)
		local nextDelay = blastNovaCount == 1 and 41.3 or 46.1
		blastNovaCount = blastNovaCount + 1
		local nextText = CL.count:format(self:GetRename(1298428), blastNovaCount)
		self:CDBar(1298428, {nextDelay - elapsedCast, nil, 10}, nextText)
	end
	if unit and (unit == "target" or self:UnitWithinRange(unit, 20)) then
		if now - prevBlastNovaAlert >= 10 then
			prevBlastNovaAlert = now - elapsedCast
			local msg = CL.count:format(self:GetRename(1298428), blastNovaCount - 1)
			self:Message(1298428, "red", msg)
			if elapsedCast < 4.5 then
				activeGuardCastBarMsg = msg
				activeBlastNovaUnits = castBarID and { [castBarID] = unit } or {}
				self:CastBar(1298428, 5.0 - elapsedCast, msg)
			end
			self:PlaySound(1298428, "alarm")
		elseif castBarID and activeGuardCastBarMsg then
			activeBlastNovaUnits[castBarID] = unit
		end
	end
end

function mod:IgniteWeapon(elapsedCast, unit)
	elapsedCast = elapsedCast or 0
	if not blastNovaAnchored and blastNovaCount == 1 then
		blastNovaAnchored = true
		local novaText = CL.count:format(self:GetRename(1298428), blastNovaCount)
		self:CDBar(1298428, {19.4 - elapsedCast, nil, 5}, novaText)
	end
	if not unit or (unit ~= "target" and not self:UnitWithinRange(unit, 20)) then return end
	local now = GetTime()
	if now - prevIgniteWeapon < 10 then
		if now - prevIgniteWeapon < 2 and now < activeIgniteWeaponEnd then
			activeIgniteWeaponUnits[unit] = true
		end
		return
	end
	prevIgniteWeapon = now
	activeIgniteWeaponEnd = now + 10
	activeIgniteWeaponUnits = { [unit] = true }

	self:Message(1298437, "yellow", self:GetRename(1298437, 1))
	self:CastBar(1298437, 10, 2)
	self:PlaySound(1298437, "info")
end

function mod:BellowingRoar(elapsedCast)
	elapsedCast = elapsedCast or 0
	local now = GetTime()
	if now - prevBellowingRoar < 5 then return end
	prevBellowingRoar = now - elapsedCast

	local msg = CL.count:format(self:GetRename(22686), bellowingRoarCount)
	self:StopBar(msg)
	self:Message(22686, "yellow", msg)
	if elapsedCast < 1.2 then
		activeBossCastBarMsg = msg
		self:CastBar(22686, 1.5 - elapsedCast, msg)
	end
	bellowingRoarCount = bellowingRoarCount + 1
	local nextText = CL.count:format(self:GetRename(22686), bellowingRoarCount)
	self:CDBar(22686, 12.1 - elapsedCast, nextText)
	self:PlaySound(22686, "info")
end
