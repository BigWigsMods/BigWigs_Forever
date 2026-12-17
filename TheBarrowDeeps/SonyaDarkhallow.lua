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

local ENVELOPING_CHECK_CALLBACK_ID = 1
local INTERMISSION_END_CALLBACK_ID = 2
local RAID_TARGET_POLL_CALLBACK_ID = 3
local SHADOW_BARRAGE_BACKUP_CALLBACK_ID = 4
local RAID_UNIT_TO_TARGET = {}
for i = 1, 40 do
	RAID_UNIT_TO_TARGET["raid" .. i] = "raid" .. i .. "target"
end

local castCollector = {}
local castSpellIDs = {}
local activeCastStart = nil
local activeCastUnits = {}
local activeCastSpellID = nil
local activeCastBarText = nil
local polledBossUnits = {}
local polledBossUnit = nil
local polledBossCastBarID = nil
local polledBossCastStart = nil
local polledBossCastSpellID = nil
local polledBossIgnoredCastBarID = nil
local isInIntermission = false
local intermissionCount = 0
local shadowBarrageInIntermission = 0
local expectedShadowBarrageTime = 0
local forcefulKickCount = 1
local fanOfKnivesCount = 1
local envelopingShadowsCount = 1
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
local nextMarkOfTheRavenTime = 0

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "Sonya Darkhallow",
})
mod.displayName = L.bossName

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	[1292753] = {CL.tank_knockback}, -- Forceful Kick (Tank Knockback)
	[1292387] = {CL.tank_debuff}, -- Shadow Strike (Tank Debuff)
	[1292396] = {1292396}, -- Fan of Knives
	[1292989] = {1292989}, -- Enveloping Shadows
	[1305053] = {1305053}, -- Shadow Barrage
	[1308908] = {CL.fixates}, -- Mark of the Raven (Fixates)
	[1292836] = {1292836}, -- Avatar of Vengeance
	[1292832] = {CL.weakened}, -- Assimilate (Weakened)
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1292387, soundOnApplied = "alert", note = CL.tank_debuff, mechanic = "snared"}, -- Shadow Strike
	{1292396, soundOnApplied = "alert"}, -- Fan of Knives
	{1293002, soundOnApplied = "none", tip = CL.debuffGroupAfterCastNote:format(mod:SpellName(1292989))}, -- Deepening Shadows
	{1305343, soundOnApplied = "underyou", tip = CL.debuffUnderYouNote}, -- Shadow Pool
	{1305350, soundOnApplied = "warning", mechanic = "rooted"}, -- Trap of Night
	{1308908, soundOnApplied = "warning", note = CL.fixate, mechanic = "snared"}, -- Mark of the Raven
	{1310753, soundOnApplied = "alarm", tip = CL.debuffHitByCastNote:format(mod:SpellName(1308908))}, -- Mark of the Raven
})

function mod:GetOptions()
	return {
		{1292753, "TANK_HEALER"}, -- Forceful Kick
		{1292387, "TANK_HEALER"}, -- Shadow Strike
		1292396, -- Fan of Knives
		{1292989, "CASTBAR"}, -- Enveloping Shadows
		{1305053, "CASTBAR"}, -- Shadow Barrage
		1308908, -- Mark of the Raven (using 1308908 for icon instead of 1308915)
		1292836, -- Avatar of Vengeance (using 1292836 for description instead of 1295565/1285610)
		1292832, -- Assimilate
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
	polledBossUnits = {}
	local targetList, count = mod:GetTargetList()
	for i = 44, count do
		local scanUnit = targetList[i]
		if isSonya(scanUnit) then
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
	castSpellIDs = {}
	activeCastStart = nil
	activeCastUnits = {}
	activeCastSpellID = nil
	activeCastBarText = nil
	polledBossUnits = {}
	polledBossUnit = nil
	polledBossCastBarID = nil
	polledBossCastStart = nil
	polledBossCastSpellID = nil
	polledBossIgnoredCastBarID = nil
	isInIntermission = false
	intermissionCount = 0
	shadowBarrageInIntermission = 0
	expectedShadowBarrageTime = 0
	forcefulKickCount = 1
	fanOfKnivesCount = 1
	envelopingShadowsCount = 1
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
	nextMarkOfTheRavenTime = 0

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
	for trackedCastBarID, unit in next, activeCastUnits do
		local _, _, _, _, _, _, _, _, _, currentCastBarID = UnitCastingInfo(unit)
		if currentCastBarID == trackedCastBarID then
			return unit
		end
		activeCastUnits[trackedCastBarID] = nil
		castCollector[trackedCastBarID] = nil
		castSpellIDs[trackedCastBarID] = nil
	end
	activeCastStart = nil
	activeCastUnits = {}
	activeCastSpellID = nil
	return nil
end

local function clearCastEntry(castBarID)
	if not castBarID then return end
	local castStart = castCollector[castBarID]
	local castSpellID = castSpellIDs[castBarID] or activeCastSpellID
	castCollector[castBarID] = nil
	castSpellIDs[castBarID] = nil
	activeCastUnits[castBarID] = nil
	if castStart and activeCastStart == castStart then
		if getActiveCastUnit() then
			return
		end
		mod:CancelCallback(ENVELOPING_CHECK_CALLBACK_ID)
		if activeCastBarText then
			mod:StopCastBar(activeCastBarText)
			activeCastBarText = nil
		end
		if castSpellID == 1292753 then
			prevForcefulKick = 0
		end
		castCollector = {}
		castSpellIDs = {}
	end
end

local function handleBossCastStart(now, offset, unit)
	local castTime = now - offset
	if UnitSpellTargetName(unit) ~= nil then
		if prevForcefulKickStart > 0 and castTime - prevForcefulKickStart < 2.5 then
			mod:ShadowStrike(unit)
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
	activeCastStart = now - offset
	activeCastUnits = { [castBarID] = unit }
	activeCastSpellID = 1305053
	activeCastBarText = nil
	castCollector = { [castBarID] = activeCastStart }
	castSpellIDs = { [castBarID] = 1305053 }
	mod:ShadowBarrage(offset)
end

function mod:UNIT_SPELLCAST_START(_, unit, castGUID, _, castBarID)
	if not castBarID or castCollector[castBarID] or not isSonya(unit) then return end

	local now = GetTime()
	if not castGUID then
		if activeCastStart and now - activeCastStart < 4.0 then
			castCollector[castBarID] = activeCastStart
			castSpellIDs[castBarID] = activeCastSpellID
			activeCastUnits[castBarID] = unit
		elseif polledBossCastStart and now - polledBossCastStart < 4.0 then
			activeCastStart = polledBossCastStart
			activeCastUnits = { [castBarID] = unit }
			activeCastSpellID = polledBossCastSpellID
			castCollector = { [castBarID] = polledBossCastStart }
			castSpellIDs = { [castBarID] = polledBossCastSpellID }
			polledBossCastStart = nil
			polledBossCastSpellID = nil
			if not activeCastSpellID or activeCastSpellID == 1292396 then
				local remaining = 0.75 - (now - activeCastStart)
				self:ScheduleCallback(ENVELOPING_CHECK_CALLBACK_ID, remaining > 0.05 and remaining or 0.05, checkEnvelopingShadowsCallback)
			end
		elseif isInIntermission and UnitSpellTargetName(unit) == nil then
			startIntermissionShadowBarrage(now, unit, castBarID)
		end
		return
	end

	if activeCastStart and now - activeCastStart < 0.8 then
		castCollector[castBarID] = activeCastStart
		castSpellIDs[castBarID] = activeCastSpellID
		activeCastUnits[castBarID] = unit
		return
	end

	if polledBossCastStart and now - polledBossCastStart < 0.8 and polledBossCastSpellID then
		activeCastStart = polledBossCastStart
		activeCastUnits = { [castBarID] = unit }
		activeCastSpellID = polledBossCastSpellID
		castCollector = { [castBarID] = polledBossCastStart }
		castSpellIDs = { [castBarID] = polledBossCastSpellID }
		polledBossCastStart = nil
		polledBossCastSpellID = nil
		return
	end
	polledBossCastStart = nil
	polledBossCastSpellID = nil

	self:CancelCallback(ENVELOPING_CHECK_CALLBACK_ID)
	activeCastStart = now
	activeCastUnits = { [castBarID] = unit }
	activeCastSpellID = nil
	activeCastBarText = nil
	castCollector = { [castBarID] = now }
	castSpellIDs = {}

	local castSpellID = handleBossCastStart(now, 0, unit)
	if castSpellID then
		activeCastSpellID = castSpellID
		castSpellIDs[castBarID] = castSpellID
	end
	if not castSpellID or castSpellID == 1292396 then
		self:ScheduleCallback(ENVELOPING_CHECK_CALLBACK_ID, 0.75, checkEnvelopingShadowsCallback)
	end
end

function mod:CheckEnvelopingShadows()
	if not activeCastStart or (activeCastSpellID and activeCastSpellID ~= 1292396) then return end
	if not getActiveCastUnit() then
		if activeCastBarText then
			self:StopCastBar(activeCastBarText)
			activeCastBarText = nil
		end
		castCollector = {}
		castSpellIDs = {}
		return
	end
	activeCastSpellID = 1292989
	for trackedCastBarID in next, activeCastUnits do
		castSpellIDs[trackedCastBarID] = 1292989
	end
	local elapsed = GetTime() - activeCastStart
	self:EnvelopingShadows(elapsed)
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or not isSonya(unit) then return end
	local castStart = castCollector[castBarID]
	if not castStart then return end
	local castSpellID = castSpellIDs[castBarID] or activeCastSpellID
	self:CancelCallback(ENVELOPING_CHECK_CALLBACK_ID)
	activeCastStart = nil
	activeCastUnits = {}
	activeCastSpellID = nil
	activeCastBarText = nil
	castCollector = {}
	castSpellIDs = {}

	if not castSpellID then
		local castDuration = GetTime() - castStart
		if castDuration >= 1.5 then
			if isInIntermission then
				self:ShadowBarrage(castDuration)
			else
				self:EnvelopingShadows(castDuration)
			end
		else
			self:FanOfKnives(castDuration)
		end
	end
end

function mod:UNIT_SPELLCAST_STOP(_, _, _, _, castBarID)
	clearCastEntry(castBarID)
end

function mod:UNIT_SPELLCAST_INTERRUPTED(_, _, _, _, _, castBarID)
	clearCastEntry(castBarID)
end

function mod:NAME_PLATE_UNIT_ADDED(_, unit)
	if not isInIntermission or not isSonya(unit) then return end
	local _, _, _, _, _, _, _, _, _, castBarID = UnitCastingInfo(unit)
	if not castBarID or castCollector[castBarID] or UnitSpellTargetName(unit) ~= nil then return end

	local now = GetTime()
	if activeCastStart and now - activeCastStart < 0.8 then
		castCollector[castBarID] = activeCastStart
		castSpellIDs[castBarID] = activeCastSpellID
		activeCastUnits[castBarID] = unit
		return
	end
	startIntermissionShadowBarrage(now, unit, castBarID)
end

function mod:UNIT_TARGET(_, unit)
	local targetUnit = RAID_UNIT_TO_TARGET[unit]
	if not targetUnit then return end

	if isSonya(targetUnit) then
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
		polledBossCastSpellID = nil
		if polledBossUnit and isSonya(polledBossUnit) then
			local _, _, _, _, _, _, _, _, _, directCastBarID = UnitCastingInfo(polledBossUnit)
			polledBossCastBarID = directCastBarID
			polledBossIgnoredCastBarID = directCastBarID
		end
	else
		local isBossValid = polledBossUnit and isSonya(polledBossUnit)
		if not isBossValid then
			if polledBossUnit then
				polledBossUnits[polledBossUnit] = nil
			end
			local newBossUnit = nil
			for scanUnit in next, polledBossUnits do
				if isSonya(scanUnit) then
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
				polledBossCastSpellID = nil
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
						polledBossCastSpellID = handleBossCastStart(now, 0.1, polledBossUnit)
					elseif currentCastBarID ~= polledBossCastBarID then
						polledBossCastBarID = currentCastBarID
					end
					if (not polledBossCastSpellID or polledBossCastSpellID == 1292396) and now - polledBossCastStart >= 0.75 then
						polledBossCastSpellID = 1292989
						local elapsed = now - polledBossCastStart
						self:EnvelopingShadows(elapsed)
					end
				end
			else
				polledBossIgnoredCastBarID = nil
				if polledBossCastStart then
					local castDuration = (now - 0.1) - polledBossCastStart
					local elapsedFromStart = now - polledBossCastStart
					local castSpellID = polledBossCastSpellID
					polledBossCastStart = nil
					polledBossCastBarID = nil
					polledBossCastSpellID = nil
					activeCastBarText = nil
					if not castSpellID then
						if castDuration >= 1.5 then
							if isInIntermission then
								self:ShadowBarrage(elapsedFromStart)
							elseif castDuration >= 2.2 then
								self:EnvelopingShadows(elapsedFromStart)
							end
						elseif castDuration >= 0.2 then
							self:FanOfKnives(elapsedFromStart)
						end
					end
				end
			end
		end
	end

	if next(polledBossUnits) then
		self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
	end
end

function mod:ForcefulKick(offset, unit)
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevForcefulKick > 0 and castStart - prevForcefulKick < 5 then return end
	prevForcefulKick = castStart
	prevForcefulKickStart = castStart

	local forcefulKickText = self:GetRename(1292753)
	local text = CL.count:format(forcefulKickText, forcefulKickCount)
	self:StopBar(text)
	self:SecretTargetMessage(1292753, "purple", unit, text)
	forcefulKickCount = forcefulKickCount + 1
	local nextForcefulKickCooldown = intermissionCount == 0 and 15.7 or 20.5
	nextForcefulKickTime = castStart + nextForcefulKickCooldown
	self:CDBar(1292753, nextForcefulKickCooldown - offset, CL.count:format(forcefulKickText, forcefulKickCount))
	self:PlaySound(1292753, "info")
end

function mod:ShadowStrike(unit)
	local now = GetTime()
	if prevShadowStrike > 0 and now - prevShadowStrike < 5 then return end
	prevShadowStrike = now

	self:SecretTargetMessage(1292387, "purple", unit, self:GetRename(1292387))
	self:PlaySound(1292387, "alert")
end

function mod:FanOfKnives(offset)
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevFanOfKnives > 0 and castStart - prevFanOfKnives < 10 then return end
	prevFanOfKnives = castStart

	local fanOfKnivesText = self:GetRename(1292396)
	local text = CL.count:format(fanOfKnivesText, fanOfKnivesCount)
	self:StopBar(text)
	self:Message(1292396, "yellow", text)
	fanOfKnivesCount = fanOfKnivesCount + 1
	local nextFanOfKnivesCooldown = intermissionCount == 0 and 20.2 or 30.0
	nextFanOfKnivesTime = castStart + nextFanOfKnivesCooldown
	self:CDBar(1292396, nextFanOfKnivesCooldown - offset, CL.count:format(fanOfKnivesText, fanOfKnivesCount))
	self:PlaySound(1292396, "alert")
end

function mod:EnvelopingShadows(offset)
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevEnvelopingShadows > 0 and castStart - prevEnvelopingShadows < 15 then return end
	prevEnvelopingShadows = castStart

	self:CancelCallback(1308908)
	self:CancelCallback(1292836)
	self:StopBar(CL.count:format(self:GetRename(1292753), forcefulKickCount))
	self:StopBar(CL.count:format(self:GetRename(1292396), fanOfKnivesCount))
	self:StopBar(CL.count:format(self:GetRename(1308908), markOfTheRavenCount))

	isInIntermission = true
	intermissionCount = intermissionCount + 1
	shadowBarrageInIntermission = 0
	self:RegisterEvent("NAME_PLATE_UNIT_ADDED")
	self:ScheduleCallbackAt(INTERMISSION_END_CALLBACK_ID, castStart + 26.5, function() self:IntermissionOver(castStart) end)

	local text = CL.count:format(self:GetRename(1292989), envelopingShadowsCount)
	self:Message(1292989, "cyan", text)
	if offset < 2.5 then
		self:CastBar(1292989, 3 - offset, text)
		activeCastBarText = text
	end
	envelopingShadowsCount = envelopingShadowsCount + 1
	self:Bar(1305053, 7.2 - offset, CL.count:format(self:GetRename(1305053), shadowBarrageCount))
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
	local shadowBarrageText = self:GetRename(1305053)
	local text = CL.count:format(shadowBarrageText, shadowBarrageCount)
	self:StopBar(text)
	self:Message(1305053, "orange", text)
	if offset < 2.5 then
		self:CastBar(1305053, 3 - offset, text)
		activeCastBarText = text
	end
	shadowBarrageCount = shadowBarrageCount + 1
	if shadowBarrageInIntermission < 3 then
		self:Bar(1305053, 6.0 - offset, CL.count:format(shadowBarrageText, shadowBarrageCount))
		expectedShadowBarrageTime = castStart + 6.06
		-- Backup for players facing away when Sonya teleports in mid-cast
		self:ScheduleCallbackAt(SHADOW_BARRAGE_BACKUP_CALLBACK_ID, castStart + 6.6, shadowBarrageBackupCallback)
	else
		expectedShadowBarrageTime = 0
	end
	self:PlaySound(1305053, "warning")
end

function mod:IntermissionOver(envelopingStart)
	if not isInIntermission then return end
	isInIntermission = false
	self:CancelCallback(SHADOW_BARRAGE_BACKUP_CALLBACK_ID)
	self:UnregisterEvent("NAME_PLATE_UNIT_ADDED")
	expectedShadowBarrageTime = 0

	local now = GetTime()
	nextForcefulKickTime = envelopingStart + 40.0
	self:CDBar(1292753, nextForcefulKickTime - now, CL.count:format(self:GetRename(1292753), forcefulKickCount))
	nextFanOfKnivesTime = envelopingStart + 45.5
	self:CDBar(1292396, nextFanOfKnivesTime - now, CL.count:format(self:GetRename(1292396), fanOfKnivesCount))

	nextMarkOfTheRavenTime = envelopingStart + 36.8
	self:Bar(1308908, nextMarkOfTheRavenTime - now, CL.count:format(self:GetRename(1308908), markOfTheRavenCount))
	self:ScheduleCallbackAt(1308908, nextMarkOfTheRavenTime, function() self:MarkOfTheRavenTimer() end)

	if intermissionCount == 3 then
		local avatarTime = envelopingStart + 30.0
		self:Bar(1292836, avatarTime - now, self:GetRename(1292836))
		self:ScheduleCallbackAt(1292836, avatarTime, function() self:AvatarOfVengeance() end)
	end
end

function mod:MarkOfTheRavenTimer()
	if isInIntermission then return end
	markOfTheRavenCount = markOfTheRavenCount + 1
	nextMarkOfTheRavenTime = nextMarkOfTheRavenTime + 25.5
	local remaining = nextMarkOfTheRavenTime - GetTime()
	if remaining > 0 then
		self:Bar(1308908, remaining, CL.count:format(self:GetRename(1308908), markOfTheRavenCount))
		self:ScheduleCallbackAt(1308908, nextMarkOfTheRavenTime, function() self:MarkOfTheRavenTimer() end)
	end
end

function mod:AvatarOfVengeance()
	self:Message(1292836, "cyan", self:GetRename(1292836))
	self:PlaySound(1292836, "long")
	self:RegisterEvent("UNIT_HEALTH")
end

function mod:UNIT_HEALTH(_, unit)
	if not UnitIsDead(unit) or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) or UnitPowerType(unit) ~= 0 then return end
	self:UnregisterEvent("UNIT_HEALTH")
	self:Assimilate()
end

function mod:Assimilate()
	local now = GetTime()
	local text = self:GetRename(1292832)
	self:Message(1292832, "green", text)
	self:Bar(1292832, 10, text)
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
		if nextMarkOfTheRavenTime > now + 1.0 and nextMarkOfTheRavenTime < now + 10.5 then
			nextMarkOfTheRavenTime = now + 11.5
			self:Bar(1308908, {11.5, 25.5}, CL.count:format(self:GetRename(1308908), markOfTheRavenCount))
			self:ScheduleCallbackAt(1308908, nextMarkOfTheRavenTime, function() self:MarkOfTheRavenTimer() end)
		end
	end
end
