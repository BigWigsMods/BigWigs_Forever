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
local inIntermission = false
local intermissionCount = 0
local shadowBarrageInIntermission = 0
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
	inIntermission = false
	intermissionCount = 0
	shadowBarrageInIntermission = 0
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
	nextMarkOfTheRavenTime = 0

	local kickText = CL.count:format(self:GetRename(1292753), forcefulKickCount)
	self:CDBar(1292753, 15.4, kickText) -- Forceful Kick
	local fanText = CL.count:format(self:GetRename(1292396), fanOfKnivesCount)
	self:CDBar(1292396, 20.6, fanText) -- Fan of Knives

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
	local wasHandled = castHandled[castBarID] or activeCastHandled
	castCollector[castBarID] = nil
	castHandled[castBarID] = nil
	activeCastUnits[castBarID] = nil
	if castStart and activeCastStart == castStart then
		if getActiveCastUnit() then
			return
		end
		mod:CancelCallback(ENVELOPING_CHECK_CALLBACK_ID)
		if activeCastBarMsg then
			mod:StopCastBar(activeCastBarMsg)
			activeCastBarMsg = nil
		end
		if wasHandled == 1292753 then
			prevForcefulKick = 0
		end
		castCollector = {}
		castHandled = {}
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
	elseif inIntermission then
		mod:ShadowBarrage(offset)
		return 1305053
	end
	return nil
end

function mod:UNIT_SPELLCAST_START(_, unit, castGUID, _, castBarID)
	if not castBarID or castCollector[castBarID] or not isSonya(unit) then return end

	local now = GetTime()
	if not castGUID then
		if activeCastStart and now - activeCastStart < 4.0 then
			castCollector[castBarID] = activeCastStart
			castHandled[castBarID] = activeCastHandled
			activeCastUnits[castBarID] = unit
		elseif polledBossCastStart and now - polledBossCastStart < 4.0 then
			activeCastStart = polledBossCastStart
			activeCastUnits = { [castBarID] = unit }
			activeCastHandled = polledBossCastHandled
			castCollector = { [castBarID] = polledBossCastStart }
			castHandled = { [castBarID] = polledBossCastHandled }
			polledBossCastStart = nil
			polledBossCastHandled = nil
			if not activeCastHandled then
				local remaining = 0.75 - (now - activeCastStart)
				self:ScheduleCallback(ENVELOPING_CHECK_CALLBACK_ID, remaining > 0.05 and remaining or 0.05, checkEnvelopingShadowsCallback)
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
		castCollector = { [castBarID] = polledBossCastStart }
		castHandled = { [castBarID] = polledBossCastHandled }
		polledBossCastStart = nil
		polledBossCastHandled = nil
		return
	end
	polledBossCastStart = nil
	polledBossCastHandled = nil

	self:CancelCallback(ENVELOPING_CHECK_CALLBACK_ID)
	activeCastStart = now
	activeCastUnits = { [castBarID] = unit }
	activeCastHandled = nil
	activeCastBarMsg = nil
	castCollector = { [castBarID] = now }
	castHandled = {}

	local handled = handleBossCastStart(now, 0, unit)
	if handled then
		activeCastHandled = handled
		castHandled[castBarID] = handled
	else
		self:ScheduleCallback(ENVELOPING_CHECK_CALLBACK_ID, 0.75, checkEnvelopingShadowsCallback)
	end
end

function mod:CheckEnvelopingShadows()
	if not activeCastStart or activeCastHandled then return end
	if not getActiveCastUnit() then
		if activeCastBarMsg then
			self:StopCastBar(activeCastBarMsg)
			activeCastBarMsg = nil
		end
		castCollector = {}
		castHandled = {}
		return
	end
	activeCastHandled = 1292989
	for trackedCastBarID in next, activeCastUnits do
		castHandled[trackedCastBarID] = 1292989
	end
	local elapsed = GetTime() - activeCastStart
	self:EnvelopingShadows(elapsed)
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or not isSonya(unit) then return end
	local castStart = castCollector[castBarID]
	if not castStart then return end
	local handled = castHandled[castBarID] or activeCastHandled
	self:CancelCallback(ENVELOPING_CHECK_CALLBACK_ID)
	activeCastStart = nil
	activeCastUnits = {}
	activeCastHandled = nil
	activeCastBarMsg = nil
	castCollector = {}
	castHandled = {}

	if not handled then
		local castDuration = GetTime() - castStart
		if castDuration >= 1.5 then
			if inIntermission then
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
		polledBossCastHandled = nil
		if polledBossUnit and isSonya(polledBossUnit) then
			local _, _, _, _, _, _, _, _, _, nativeCastBarID = UnitCastingInfo(polledBossUnit)
			polledBossCastBarID = nativeCastBarID
			polledBossIgnoredCastBarID = nativeCastBarID
		end
	else
		local bossValid = polledBossUnit and isSonya(polledBossUnit)
		if not bossValid then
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
					if not polledBossCastHandled and now - polledBossCastStart >= 0.75 then
						polledBossCastHandled = 1292989
						local elapsed = now - polledBossCastStart
						self:EnvelopingShadows(elapsed)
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
						if castDuration >= 1.5 then
							if inIntermission then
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

	local rename = self:GetRename(1292753)
	local msg = CL.count:format(rename, forcefulKickCount)
	self:StopBar(msg)
	self:SecretTargetMessage(1292753, "purple", unit, msg)
	forcefulKickCount = forcefulKickCount + 1
	local nextCd = intermissionCount == 0 and 15.7 or 20.5
	local nextText = CL.count:format(rename, forcefulKickCount)
	self:CDBar(1292753, nextCd - offset, nextText)
	self:PlaySound(1292753, "info")
end

function mod:ShadowStrike(unit)
	local now = GetTime()
	if prevShadowStrike > 0 and now - prevShadowStrike < 5 then return end
	prevShadowStrike = now

	local msg = self:GetRename(1292387)
	self:SecretTargetMessage(1292387, "purple", unit, msg)
	self:PlaySound(1292387, "alert")
end

function mod:FanOfKnives(offset)
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevFanOfKnives > 0 and castStart - prevFanOfKnives < 10 then return end
	prevFanOfKnives = castStart

	local rename = self:GetRename(1292396)
	local msg = CL.count:format(rename, fanOfKnivesCount)
	self:StopBar(msg)
	self:Message(1292396, "yellow", msg)
	fanOfKnivesCount = fanOfKnivesCount + 1
	local nextCd = intermissionCount == 0 and 20.2 or 30.2
	local nextText = CL.count:format(rename, fanOfKnivesCount)
	self:CDBar(1292396, nextCd - offset, nextText)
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
	local kickText = CL.count:format(self:GetRename(1292753), forcefulKickCount)
	self:StopBar(kickText)
	local fanText = CL.count:format(self:GetRename(1292396), fanOfKnivesCount)
	self:StopBar(fanText)
	local markText = CL.count:format(self:GetRename(1308908), markOfTheRavenCount)
	self:StopBar(markText)

	inIntermission = true
	intermissionCount = intermissionCount + 1
	shadowBarrageInIntermission = 0
	self:ScheduleCallbackAt(INTERMISSION_END_CALLBACK_ID, castStart + 26.5, function() self:IntermissionOver(castStart) end)

	local msg = CL.count:format(self:GetRename(1292989), envelopingShadowsCount)
	self:Message(1292989, "cyan", msg)
	if offset < 2.5 then
		self:CastBar(1292989, 3 - offset, msg)
		activeCastBarMsg = msg
	end
	envelopingShadowsCount = envelopingShadowsCount + 1
	local barrageText = CL.count:format(self:GetRename(1305053), shadowBarrageCount)
	self:Bar(1305053, 7.3 - offset, barrageText)
	self:PlaySound(1292989, "long")
end

function mod:ShadowBarrage(offset)
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevShadowBarrage > 0 and castStart - prevShadowBarrage < 4 then return end
	prevShadowBarrage = castStart

	shadowBarrageInIntermission = shadowBarrageInIntermission + 1
	local rename = self:GetRename(1305053)
	local msg = CL.count:format(rename, shadowBarrageCount)
	self:StopBar(msg)
	self:Message(1305053, "orange", msg)
	if offset < 2.5 then
		self:CastBar(1305053, 3 - offset, msg)
		activeCastBarMsg = msg
	end
	shadowBarrageCount = shadowBarrageCount + 1
	if shadowBarrageInIntermission < 3 then
		local nextText = CL.count:format(rename, shadowBarrageCount)
		self:Bar(1305053, 6.1 - offset, nextText)
	end
	self:PlaySound(1305053, "warning")
end

function mod:IntermissionOver(envelopingStart)
	if not inIntermission then return end
	inIntermission = false

	local now = GetTime()
	local kickText = CL.count:format(self:GetRename(1292753), forcefulKickCount)
	self:CDBar(1292753, (envelopingStart + 40.1) - now, kickText)
	local fanText = CL.count:format(self:GetRename(1292396), fanOfKnivesCount)
	self:CDBar(1292396, (envelopingStart + 45.5) - now, fanText)

	nextMarkOfTheRavenTime = envelopingStart + 36.8
	local markText = CL.count:format(self:GetRename(1308908), markOfTheRavenCount)
	self:Bar(1308908, nextMarkOfTheRavenTime - now, markText)
	self:ScheduleCallbackAt(1308908, nextMarkOfTheRavenTime, function() self:MarkOfTheRavenTimer() end)

	if intermissionCount == 3 then
		local avatarTime = envelopingStart + 30.3
		local avatarText = self:GetRename(1292836)
		self:Bar(1292836, avatarTime - now, avatarText)
		self:ScheduleCallbackAt(1292836, avatarTime, function() self:AvatarOfVengeance() end)
	end
end

function mod:MarkOfTheRavenTimer()
	if inIntermission then return end
	markOfTheRavenCount = markOfTheRavenCount + 1
	nextMarkOfTheRavenTime = nextMarkOfTheRavenTime + 25.6
	local remaining = nextMarkOfTheRavenTime - GetTime()
	if remaining > 0 then
		local markText = CL.count:format(self:GetRename(1308908), markOfTheRavenCount)
		self:Bar(1308908, remaining, markText)
		self:ScheduleCallbackAt(1308908, nextMarkOfTheRavenTime, function() self:MarkOfTheRavenTimer() end)
	end
end

function mod:AvatarOfVengeance()
	local msg = self:GetRename(1292836)
	self:Message(1292836, "cyan", msg)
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
	local msg = self:GetRename(1292832)
	self:Message(1292832, "green", msg)
	self:Bar(1292832, 10, msg)
	self:PlaySound(1292832, "info")

	if not inIntermission and nextMarkOfTheRavenTime > now + 1.0 and nextMarkOfTheRavenTime < now + 10.5 then
		nextMarkOfTheRavenTime = now + 11.5
		local markText = CL.count:format(self:GetRename(1308908), markOfTheRavenCount)
		self:Bar(1308908, 11.5, markText)
		self:ScheduleCallbackAt(1308908, nextMarkOfTheRavenTime, function() self:MarkOfTheRavenTimer() end)
	end
end
