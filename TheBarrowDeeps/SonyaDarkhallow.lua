--------------------------------------------------------------------------------
-- Module Declaration
--

local mod, CL = BigWigs:NewBoss("Sonya Darkhallow", 3052)
if not mod then return end
mod:RegisterEnableMob(259912) -- Sonya Darkhallow
mod:SetEncounterID(3490)
mod:SetAllowWin(true)

--------------------------------------------------------------------------------
-- Locals
--

local ENVELOPING_SHADOWS_CHECK_CALLBACK_ID = 1
local INTERMISSION_END_CALLBACK_ID = 2
local RAID_TARGET_POLL_CALLBACK_ID = 3
local SHADOW_BARRAGE_BACKUP_CALLBACK_ID = 4

local castCollector = {}
local castSpellIDs = {}
local activeCast = {
	start = nil,
	units = {},
	spellID = nil,
}
local activeCastBarSpellID = nil
local availableBossUnits = {}
local polledBoss = {
	unit = nil,
	castBarID = nil,
	castStart = nil,
	castSpellID = nil,
	ignoredCastBarID = nil,
}
local isInIntermission = false
local intermissionCount = 0
local shadowBarrageInIntermission = 0
local expectedShadowBarrageTime = 0
local forcefulKickCount = 1
local fanOfKnivesCount = 1
local shadowBarrageCount = 1
local markOfTheRavenCount = 1
local prevForcefulKick = 0
local prevForcefulKickStart = 0
local prevShadowStrike = 0
local prevFanOfKnives = 0
local prevEnvelopingShadows = 0
local prevShadowBarrage = 0
local nextForcefulKickTime = 0
local nextFanOfKnivesTime = 0
local prevMarkOfTheRavenTime = 0
local nextMarkOfTheRavenTime = 0

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "Sonya Darkhallow",
	["1308915_icon"] = 1308908, -- 1308915 has a gear icon (136243)
	["1295565_desc"] = 1292836, -- 1295565 has no description
	["1295565_icon"] = 1292836, -- 1295565 has a gear icon (136243)
})
mod.displayName = L.bossName

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	[1292753] = {CL.tank_knockback}, -- Forceful Kick (Tank Knockback)
	[1292387] = {CL.tank_debuff}, -- Shadow Strike (Tank Debuff)
	[1292396] = {1292396}, -- Fan of Knives
	[1292989] = {
		CL.percent:format(75, mod:SpellName(1292989)), CL.percent:format(50, mod:SpellName(1292989)), CL.percent:format(25, mod:SpellName(1292989)),
		CL.cast:format(mod:SpellName(1292989)),
		notes = {CL.messageSpecificHealth:format(75), CL.messageSpecificHealth:format(50), CL.messageSpecificHealth:format(25), CL.castTimerNote},
		original = false,
	}, -- Enveloping Shadows
	[1305053] = {1305053, CL.cast:format(mod:SpellName(1305053)), notes = {CL.generalNote, CL.castTimerNote}, original = false}, -- Shadow Barrage
	[1308915] = {CL.fixates}, -- Mark of the Raven (Fixates)
	[1295565] = {1295565}, -- Avatar of Vengeance
	[1292832] = {CL.weakened}, -- Assimilate (Weakened)
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1292387, soundOnApplied = "alert", note = CL.tank_debuff, mechanic = "snared"}, -- Shadow Strike (Tank Debuff)
	{1292396, soundOnApplied = "alert", dispel = "bleed"}, -- Fan of Knives
	{1293002, soundOnApplied = "none", tip = CL.debuffGroupAfterCastNote:format(mod:SpellName(1292989))}, -- Deepening Shadows
	{1305343, soundOnApplied = "underyou", tip = CL.debuffUnderYouNote}, -- Shadow Pool
	{1305350, soundOnApplied = "warning", mechanic = "rooted", isPlayerSource = true}, -- Trap of Night
	{1308908, soundOnApplied = "warning", note = CL.fixate, mechanic = "snared"}, -- Mark of the Raven (Fixate)
	{1310753, soundOnApplied = "alarm", tip = CL.debuffHitByCastNote:format(mod:SpellName(1308915))}, -- Mark of the Raven
})

function mod:GetOptions()
	return {
		"berserk",
		{1292753, "TANK_HEALER"}, -- Forceful Kick (Tank Knockback)
		{1292387, "TANK_HEALER"}, -- Shadow Strike (Tank Debuff)
		1292396, -- Fan of Knives
		{1292989, "CASTBAR"}, -- Enveloping Shadows
		{1305053, "CASTBAR"}, -- Shadow Barrage
		1308915, -- Mark of the Raven (Fixates)
		1295565, -- Avatar of Vengeance
		1292832, -- Assimilate (Weakened)
	}
end

--------------------------------------------------------------------------------
-- Initialization
--

local function isSonya(unit)
	return UnitCanAttack("player", unit) and mod:UnitLevel(unit) == -1 and not UnitIsDead(unit) and UnitPowerType(unit) == 0
end

local function pollRaidTargetsCallback()
	mod:PollRaidTargets()
end

local function checkEnvelopingShadowsCallback()
	mod:CheckEnvelopingShadows()
end

local function shadowBarrageBackupCallback()
	if isInIntermission and shadowBarrageInIntermission < 3 then
		local elapsed = GetTime() - expectedShadowBarrageTime
		mod:ShadowBarrage(elapsed > 0 and elapsed or 0)
	end
end

local function scanRaidTargets()
	availableBossUnits = {}
	local groupTargets, count = mod:GetGroupTargetList()
	for i = 1, count do
		local scanUnit = groupTargets[i]
		if isSonya(scanUnit) then
			availableBossUnits[scanUnit] = true
		end
	end
	if next(availableBossUnits) then
		mod:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
	else
		mod:CancelCallback(RAID_TARGET_POLL_CALLBACK_ID)
	end
end

function mod:OnEncounterStart()
	castCollector = {}
	castSpellIDs = {}
	activeCast = { units = {} }
	activeCastBarSpellID = nil
	availableBossUnits = {}
	polledBoss = {}
	isInIntermission = false
	intermissionCount = 0
	shadowBarrageInIntermission = 0
	expectedShadowBarrageTime = 0
	forcefulKickCount = 1
	fanOfKnivesCount = 1
	shadowBarrageCount = 1
	markOfTheRavenCount = 1
	prevForcefulKick = 0
	prevForcefulKickStart = 0
	prevShadowStrike = 0
	prevFanOfKnives = 0
	prevEnvelopingShadows = 0
	prevShadowBarrage = 0
	local now = GetTime()
	nextForcefulKickTime = now + 15.0
	nextFanOfKnivesTime = now + 20.5
	prevMarkOfTheRavenTime = 0
	nextMarkOfTheRavenTime = 0

	self:Berserk(390, true)
	self:CDBar(1292753, 15.0, CL.count:format(self:GetRename(1292753), forcefulKickCount)) -- Forceful Kick
	self:CDBar(1292396, 20.5, CL.count:format(self:GetRename(1292396), fanOfKnivesCount)) -- Fan of Knives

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
	for trackedCastBarID, unit in next, activeCast.units do
		if mod:UnitCastBarID(unit) == trackedCastBarID then
			return unit
		end
		activeCast.units[trackedCastBarID] = nil
		castCollector[trackedCastBarID] = nil
		castSpellIDs[trackedCastBarID] = nil
	end
	activeCast = { units = {} }
	return nil
end

local function clearCastEntry(castBarID)
	if not castBarID then return end
	local castStart = castCollector[castBarID]
	local castSpellID = castSpellIDs[castBarID] or activeCast.spellID
	castCollector[castBarID] = nil
	castSpellIDs[castBarID] = nil
	activeCast.units[castBarID] = nil
	if castStart and activeCast.start == castStart then
		if getActiveCastUnit() then
			return
		end
		mod:CancelCallback(ENVELOPING_SHADOWS_CHECK_CALLBACK_ID)
		if activeCastBarSpellID then
			mod:StopCastBar(activeCastBarSpellID, activeCastBarSpellID == 1292989 and 4 or 2)
			activeCastBarSpellID = nil
		end
		if castSpellID == 1292753 then
			mod:StopBar(CL.count:format(mod:GetRename(1292753), forcefulKickCount))
			forcefulKickCount = forcefulKickCount - 1
			prevForcefulKick = 0
			prevForcefulKickStart = 0
			nextForcefulKickTime = GetTime() + 10.0
			local maxTime = intermissionCount == 0 and 15.6 or 20.5
			mod:CDBar(1292753, {10.0, maxTime}, CL.count:format(mod:GetRename(1292753), forcefulKickCount))
		end
		castCollector = {}
		castSpellIDs = {}
	end
end

local function extendMarkOfTheRavenBar(castStart, lockEnd, now)
	if nextMarkOfTheRavenTime > 0 then
		if nextMarkOfTheRavenTime >= castStart - 0.25 and nextMarkOfTheRavenTime < lockEnd then
			nextMarkOfTheRavenTime = lockEnd
			local remaining = nextMarkOfTheRavenTime - now
			if remaining > 0 then
				mod:Bar(1308915, {remaining, 25.46}, CL.count:format(mod:GetRename(1308915), markOfTheRavenCount), L["1308915_icon"])
				mod:ScheduleCallbackAt(1308915, nextMarkOfTheRavenTime, function() mod:MarkOfTheRavenTimer() end)
			end
		elseif prevMarkOfTheRavenTime > 0 and prevMarkOfTheRavenTime >= castStart - 0.25 and prevMarkOfTheRavenTime < lockEnd then
			prevMarkOfTheRavenTime = lockEnd
			nextMarkOfTheRavenTime = prevMarkOfTheRavenTime + 25.46
			local remaining = nextMarkOfTheRavenTime - now
			if remaining > 0 then
				mod:Bar(1308915, {remaining, 25.46}, CL.count:format(mod:GetRename(1308915), markOfTheRavenCount), L["1308915_icon"])
				mod:ScheduleCallbackAt(1308915, nextMarkOfTheRavenTime, function() mod:MarkOfTheRavenTimer() end)
			end
		end
	end
end

local function handleBossCastStart(now, offset, unit)
	local castTime = now - offset
	if UnitSpellTargetName(unit) ~= nil then
		if prevForcefulKickStart > 0 and castTime - prevForcefulKickStart < 2.5 then
			mod:ShadowStrike(offset, unit)
			return 1292387
		else
			mod:ForcefulKick(offset, unit)
			return 1292753
		end
	elseif isInIntermission then
		mod:ShadowBarrage(offset)
		return 1305053
	elseif UnitExists(unit .. "target") then
		mod:EnvelopingShadows(offset)
		return 1292989
	else
		mod:FanOfKnives(offset)
		return 1292396
	end
end

local function startIntermissionShadowBarrage(now, unit, castBarID)
	local offset = (expectedShadowBarrageTime > 0 and now > expectedShadowBarrageTime and now - expectedShadowBarrageTime < 2.8) and (now - expectedShadowBarrageTime) or 0
	activeCast = {
		start = now - offset,
		units = { [castBarID] = unit },
		spellID = 1305053,
	}
	activeCastBarSpellID = nil
	castCollector = { [castBarID] = activeCast.start }
	castSpellIDs = { [castBarID] = 1305053 }
	mod:ShadowBarrage(offset)
end

function mod:UNIT_SPELLCAST_START(_, unit, castGUID, _, castBarID)
	if not castBarID or castCollector[castBarID] or not isSonya(unit) then return end

	local now = GetTime()
	if not castGUID then
		if activeCast.start and now - activeCast.start < 4.0 then
			castCollector[castBarID] = activeCast.start
			castSpellIDs[castBarID] = activeCast.spellID
			activeCast.units[castBarID] = unit
		elseif polledBoss.castStart and now - polledBoss.castStart < 4.0 then
			activeCast = {
				start = polledBoss.castStart,
				units = { [castBarID] = unit },
				spellID = polledBoss.castSpellID,
			}
			castCollector = { [castBarID] = polledBoss.castStart }
			castSpellIDs = { [castBarID] = polledBoss.castSpellID }
			polledBoss.castStart = nil
			polledBoss.castSpellID = nil
			if activeCast.spellID == 1292396 then
				local remaining = 0.75 - (now - activeCast.start)
				self:ScheduleCallback(ENVELOPING_SHADOWS_CHECK_CALLBACK_ID, remaining > 0.05 and remaining or 0.05, checkEnvelopingShadowsCallback)
			end
		elseif isInIntermission and UnitSpellTargetName(unit) == nil then
			startIntermissionShadowBarrage(now, unit, castBarID)
		end
		return
	end

	if activeCast.start and now - activeCast.start < 0.8 then
		castCollector[castBarID] = activeCast.start
		castSpellIDs[castBarID] = activeCast.spellID
		activeCast.units[castBarID] = unit
		return
	end

	if polledBoss.castStart and now - polledBoss.castStart < 0.8 and polledBoss.castSpellID then
		activeCast = {
			start = polledBoss.castStart,
			units = { [castBarID] = unit },
			spellID = polledBoss.castSpellID,
		}
		castCollector = { [castBarID] = polledBoss.castStart }
		castSpellIDs = { [castBarID] = polledBoss.castSpellID }
		polledBoss.castStart = nil
		polledBoss.castSpellID = nil
		return
	end
	polledBoss.castStart = nil
	polledBoss.castSpellID = nil

	self:CancelCallback(ENVELOPING_SHADOWS_CHECK_CALLBACK_ID)
	activeCast = {
		start = now,
		units = { [castBarID] = unit },
	}
	activeCastBarSpellID = nil
	castCollector = { [castBarID] = now }
	castSpellIDs = {}

	local castSpellID = handleBossCastStart(now, 0, unit)
	activeCast.spellID = castSpellID
	castSpellIDs[castBarID] = castSpellID
	if castSpellID == 1292396 then
		self:ScheduleCallback(ENVELOPING_SHADOWS_CHECK_CALLBACK_ID, 0.75, checkEnvelopingShadowsCallback)
	end
end

function mod:CheckEnvelopingShadows()
	if not activeCast.start or activeCast.spellID ~= 1292396 then return end
	if not getActiveCastUnit() then
		if activeCastBarSpellID then
			self:StopCastBar(activeCastBarSpellID, activeCastBarSpellID == 1292989 and 4 or 2)
			activeCastBarSpellID = nil
		end
		castCollector = {}
		castSpellIDs = {}
		return
	end
	activeCast.spellID = 1292989
	for trackedCastBarID in next, activeCast.units do
		castSpellIDs[trackedCastBarID] = 1292989
	end
	local elapsed = GetTime() - activeCast.start
	self:EnvelopingShadows(elapsed)
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or not isSonya(unit) then return end
	if not castCollector[castBarID] then return end
	self:CancelCallback(ENVELOPING_SHADOWS_CHECK_CALLBACK_ID)
	activeCast = { units = {} }
	activeCastBarSpellID = nil
	castCollector = {}
	castSpellIDs = {}
end

function mod:UNIT_SPELLCAST_STOP(_, _, _, _, castBarID)
	clearCastEntry(castBarID)
end

function mod:UNIT_SPELLCAST_INTERRUPTED(_, _, _, _, _, castBarID)
	clearCastEntry(castBarID)
end

function mod:NAME_PLATE_UNIT_ADDED(_, unit)
	if not isInIntermission or not isSonya(unit) then return end
	local castBarID = self:UnitCastBarID(unit)
	if not castBarID or castCollector[castBarID] or UnitSpellTargetName(unit) ~= nil then return end

	local now = GetTime()
	if activeCast.start and now - activeCast.start < 0.8 then
		castCollector[castBarID] = activeCast.start
		castSpellIDs[castBarID] = activeCast.spellID
		activeCast.units[castBarID] = unit
		return
	end
	startIntermissionShadowBarrage(now, unit, castBarID)
end

function mod:UNIT_TARGET(_, unit)
	local targetUnit = self:GetGroupUnitTarget(unit)
	if not targetUnit then return end

	if isSonya(targetUnit) then
		availableBossUnits[targetUnit] = true
		if not self:HasCallback(RAID_TARGET_POLL_CALLBACK_ID) then
			self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
		end
	else
		availableBossUnits[targetUnit] = nil
	end
end

function mod:PollRaidTargets()
	local now = GetTime()
	if activeCast.start and getActiveCastUnit() then
		polledBoss.castStart = nil
		polledBoss.castSpellID = nil
		if polledBoss.unit and isSonya(polledBoss.unit) then
			local directCastBarID = self:UnitCastBarID(polledBoss.unit)
			polledBoss.castBarID = directCastBarID
			polledBoss.ignoredCastBarID = directCastBarID
		end
	else
		local isBossValid = polledBoss.unit and isSonya(polledBoss.unit)
		if not isBossValid then
			if polledBoss.unit then
				availableBossUnits[polledBoss.unit] = nil
			end
			local newBossUnit = nil
			for scanUnit in next, availableBossUnits do
				if isSonya(scanUnit) then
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
				polledBoss = {}
			end
		end

		if polledBoss.unit then
			local currentCastBarID = self:UnitCastBarID(polledBoss.unit)
			if currentCastBarID then
				if currentCastBarID ~= polledBoss.ignoredCastBarID then
					if not polledBoss.castStart then
						polledBoss.castStart = now - 0.1
						polledBoss.castBarID = currentCastBarID
						polledBoss.castSpellID = handleBossCastStart(now, 0.1, polledBoss.unit)
					elseif currentCastBarID ~= polledBoss.castBarID then
						polledBoss.castBarID = currentCastBarID
					end
					if polledBoss.castSpellID == 1292396 and now - polledBoss.castStart >= 0.75 then
						polledBoss.castSpellID = 1292989
						local elapsed = now - polledBoss.castStart
						self:EnvelopingShadows(elapsed)
					end
				end
			else
				polledBoss.ignoredCastBarID = nil
				if polledBoss.castStart then
					polledBoss.castStart = nil
					polledBoss.castBarID = nil
					polledBoss.castSpellID = nil
					activeCastBarSpellID = nil
				end
			end
		end
	end

	if next(availableBossUnits) then
		self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
	end
end

function mod:ForcefulKick(offset, unit) -- Tank Knockback
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevForcefulKick > 0 and castStart - prevForcefulKick < 5 then return end
	prevForcefulKick = castStart
	prevForcefulKickStart = castStart

	local forcefulKickText = CL.count:format(self:GetRename(1292753), forcefulKickCount)
	self:StopBar(forcefulKickText)
	self:SecretTargetMessage(1292753, "purple", unit, forcefulKickText)
	forcefulKickCount = forcefulKickCount + 1
	local nextForcefulKickCooldown = intermissionCount == 0 and 15.6 or 20.5
	nextForcefulKickTime = castStart + nextForcefulKickCooldown
	self:CDBar(1292753, nextForcefulKickCooldown - offset, CL.count:format(self:GetRename(1292753), forcefulKickCount))
	self:PlaySound(1292753, "info")
end

function mod:ShadowStrike(offset, unit) -- Tank Debuff
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevShadowStrike > 0 and castStart - prevShadowStrike < 5 then return end
	prevShadowStrike = castStart

	self:SecretTargetMessage(1292387, "purple", unit, self:GetRename(1292387))
	self:PlaySound(1292387, "alert")

	extendMarkOfTheRavenBar(castStart, castStart + 2.73, now)
end

function mod:FanOfKnives(offset)
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevFanOfKnives > 0 and castStart - prevFanOfKnives < 10 then return end
	prevFanOfKnives = castStart

	local fanOfKnivesText = CL.count:format(self:GetRename(1292396), fanOfKnivesCount)
	self:StopBar(fanOfKnivesText)
	self:Message(1292396, "yellow", fanOfKnivesText)
	fanOfKnivesCount = fanOfKnivesCount + 1
	local nextFanOfKnivesCooldown = intermissionCount == 0 and 25.1 or 30.0
	nextFanOfKnivesTime = castStart + nextFanOfKnivesCooldown
	self:CDBar(1292396, nextFanOfKnivesCooldown - offset, CL.count:format(self:GetRename(1292396), fanOfKnivesCount))
	self:PlaySound(1292396, "alert")

	extendMarkOfTheRavenBar(castStart, castStart + 2.23, now)
end

function mod:EnvelopingShadows(offset)
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevEnvelopingShadows > 0 and castStart - prevEnvelopingShadows < 15 then return end
	prevEnvelopingShadows = castStart

	self:CancelCallback(1308915)
	self:CancelCallback(1295565)
	self:StopBar(CL.count:format(self:GetRename(1292753), forcefulKickCount))
	self:StopBar(CL.count:format(self:GetRename(1292396), fanOfKnivesCount))
	self:StopBar(CL.count:format(self:GetRename(1308915), markOfTheRavenCount))
	prevMarkOfTheRavenTime = 0
	nextMarkOfTheRavenTime = 0

	isInIntermission = true
	intermissionCount = intermissionCount + 1
	shadowBarrageInIntermission = 0
	self:RegisterEvent("NAME_PLATE_UNIT_ADDED")
	self:ScheduleCallbackAt(INTERMISSION_END_CALLBACK_ID, castStart + 26.5, function() self:IntermissionOver(castStart) end)

	self:Message(1292989, "cyan", self:GetRename(1292989, intermissionCount))
	if offset < 2.5 then
		self:CastBar(1292989, 3 - offset, 4)
		activeCastBarSpellID = 1292989
	end
	self:Bar(1305053, 6.85 - offset, CL.count:format(self:GetRename(1305053), shadowBarrageCount))
	expectedShadowBarrageTime = castStart + 7.28
	-- Backup for players facing away when Sonya teleports in mid-cast
	self:ScheduleCallbackAt(SHADOW_BARRAGE_BACKUP_CALLBACK_ID, castStart + 7.8, shadowBarrageBackupCallback)
	self:PlaySound(1292989, "long")
end

function mod:ShadowBarrage(offset)
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevShadowBarrage > 0 and castStart - prevShadowBarrage < 4 then return end
	prevShadowBarrage = castStart

	self:CancelCallback(SHADOW_BARRAGE_BACKUP_CALLBACK_ID)
	shadowBarrageInIntermission = shadowBarrageInIntermission + 1
	local shadowBarrageText = CL.count:format(self:GetRename(1305053), shadowBarrageCount)
	self:StopBar(shadowBarrageText)
	self:Message(1305053, "orange", shadowBarrageText)
	if offset < 2.5 then
		self:CastBar(1305053, 3 - offset, 2)
		activeCastBarSpellID = 1305053
	end
	shadowBarrageCount = shadowBarrageCount + 1
	if shadowBarrageInIntermission < 3 then
		self:Bar(1305053, 6.0 - offset, CL.count:format(self:GetRename(1305053), shadowBarrageCount))
		expectedShadowBarrageTime = castStart + 6.06
		-- Backup for players facing away when Sonya teleports in mid-cast
		self:ScheduleCallbackAt(SHADOW_BARRAGE_BACKUP_CALLBACK_ID, castStart + 7.1, shadowBarrageBackupCallback)
	else
		expectedShadowBarrageTime = 0
	end
	self:PlaySound(1305053, "warning")
end

function mod:IntermissionOver(envelopingShadowsStart)
	if not isInIntermission then return end
	isInIntermission = false
	self:CancelCallback(SHADOW_BARRAGE_BACKUP_CALLBACK_ID)
	self:UnregisterEvent("NAME_PLATE_UNIT_ADDED")
	expectedShadowBarrageTime = 0

	local now = GetTime()
	nextForcefulKickTime = envelopingShadowsStart + 40.0
	self:CDBar(1292753, nextForcefulKickTime - now, CL.count:format(self:GetRename(1292753), forcefulKickCount))
	nextFanOfKnivesTime = envelopingShadowsStart + 45.5
	self:CDBar(1292396, nextFanOfKnivesTime - now, CL.count:format(self:GetRename(1292396), fanOfKnivesCount))

	prevMarkOfTheRavenTime = 0
	nextMarkOfTheRavenTime = envelopingShadowsStart + (intermissionCount == 3 and 36.9 or 36.7)
	self:Bar(1308915, nextMarkOfTheRavenTime - now, CL.count:format(self:GetRename(1308915), markOfTheRavenCount), L["1308915_icon"])
	self:ScheduleCallbackAt(1308915, nextMarkOfTheRavenTime, function() self:MarkOfTheRavenTimer() end)

	if intermissionCount == 3 then
		local avatarOfVengeanceTime = envelopingShadowsStart + 30.0
		self:Bar(1295565, avatarOfVengeanceTime - now, self:GetRename(1295565), L["1295565_icon"])
		self:ScheduleCallbackAt(1295565, avatarOfVengeanceTime, function() self:AvatarOfVengeance() end)
	end
end

function mod:MarkOfTheRavenTimer() -- Fixates
	if isInIntermission then return end
	prevMarkOfTheRavenTime = nextMarkOfTheRavenTime
	markOfTheRavenCount = markOfTheRavenCount + 1
	nextMarkOfTheRavenTime = prevMarkOfTheRavenTime + 25.46
	local remaining = nextMarkOfTheRavenTime - GetTime()
	if remaining > 0 then
		self:Bar(1308915, remaining, CL.count:format(self:GetRename(1308915), markOfTheRavenCount), L["1308915_icon"])
		self:ScheduleCallbackAt(1308915, nextMarkOfTheRavenTime, function() self:MarkOfTheRavenTimer() end)
	end
end

function mod:AvatarOfVengeance()
	self:Message(1295565, "cyan", self:GetRename(1295565), L["1295565_icon"])
	self:PlaySound(1295565, "long")
	self:RegisterEvent("UNIT_HEALTH")
end

function mod:UNIT_HEALTH(_, unit)
	if not UnitIsDead(unit) or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) or UnitPowerType(unit) ~= 0 then return end
	self:UnregisterEvent("UNIT_HEALTH")
	self:Assimilate()
end

function mod:Assimilate() -- Weakened
	local now = GetTime()
	local assimilateText = self:GetRename(1292832)
	self:Message(1292832, "green", assimilateText)
	self:Bar(1292832, 10, assimilateText)
	self:PlaySound(1292832, "info")

	if not isInIntermission then
		if nextForcefulKickTime - now < 10.0 then
			nextForcefulKickTime = now + 10.0
			self:CDBar(1292753, {10.0, 20.5}, CL.count:format(self:GetRename(1292753), forcefulKickCount))
		end
		if nextFanOfKnivesTime - now < 10.5 then
			nextFanOfKnivesTime = now + 10.5
			self:CDBar(1292396, {10.5, 30.0}, CL.count:format(self:GetRename(1292396), fanOfKnivesCount))
		end
		if nextMarkOfTheRavenTime > now + 1.6 and nextMarkOfTheRavenTime < now + 11.7 then
			nextMarkOfTheRavenTime = now + 11.7
			self:Bar(1308915, {11.7, 25.46}, CL.count:format(self:GetRename(1308915), markOfTheRavenCount), L["1308915_icon"])
			self:ScheduleCallbackAt(1308915, nextMarkOfTheRavenTime, function() self:MarkOfTheRavenTimer() end)
		end
	end
end
