--------------------------------------------------------------------------------
-- Module Declaration
--

local mod, CL = BigWigs:NewBoss("Old Gloomlurker", 2981)
if not mod then return end
mod:RegisterEnableMob(250070, 265113) -- Old Gloomlurker, Foglurker
mod:SetEncounterID(3338)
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
local gruesomeWailCount = 1
local beseechTheMistsCount = 1
local mournfulBlowCount = 1
local prevGruesomeWail = 0
local prevBeseechTheMists = 0
local prevBeseechTheMistsWasFallback = false
local prevRenewingFog = 0
local prevMournfulBlowTime = 0
local nextMournfulBlowTime = 0
local nextGruesomeWailTime = 0

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "Old Gloomlurker",
})
mod.displayName = L.bossName

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	[1271848] = {1271848}, -- Gruesome Wail
	[1315307] = {CL.add}, -- Beseech the Mists (Add)
	[1306438] = {CL.tank_knockback}, -- Mournful Blow (Tank Knockback)
	[1289927] = {CL.buff_other:format(CL.add, mod:SpellName(1289927)), original = false}, -- Renewing Fog
})

--------------------------------------------------------------------------------
-- Options
--

function mod:GetOptions()
	return {
		1271848, -- Gruesome Wail
		{1315307, "CASTBAR"}, -- Beseech the Mists
		{1306438, "TANK_HEALER"}, -- Mournful Blow
		1289927, -- Renewing Fog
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
	gruesomeWailCount = 1
	beseechTheMistsCount = 1
	mournfulBlowCount = 1
	local now = GetTime()
	prevGruesomeWail = now
	prevBeseechTheMists = now
	prevBeseechTheMistsWasFallback = false
	prevRenewingFog = now
	prevMournfulBlowTime = 0
	nextMournfulBlowTime = now + 35.2
	nextGruesomeWailTime = now + 15.8

	local gruesomeWailText = CL.count:format(self:GetRename(1271848), gruesomeWailCount)
	local beseechTheMistsText = CL.count:format(self:GetRename(1315307), beseechTheMistsCount)
	local mournfulBlowText = CL.count:format(self:GetRename(1306438), mournfulBlowCount)

	self:CDBar(1271848, 15.8, gruesomeWailText) -- Gruesome Wail
	self:Bar(1315307, 30.3, beseechTheMistsText) -- Beseech the Mists
	self:Bar(1306438, 35.2, mournfulBlowText) -- Mournful Blow

	self:ScheduleCallback(1315307, 32.7, function() self:BeseechTheMists(2.4, false, true) end)
	self:ScheduleCallback(1306438, 35.2, function() self:MournfulBlow() end)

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

local function onBossCastStart(now, offset)
	local castTime = now - offset
	if castTime - prevBeseechTheMists > 20 then
		mod:BeseechTheMists(offset)
		return 1315307
	elseif prevBeseechTheMistsWasFallback and castTime - prevBeseechTheMists < 10 then
		mod:BeseechTheMists(offset, true)
		return 1315307
	end
	return nil
end

local function onBossCastEnd(now, castDuration, offset)
	if castDuration >= 2.0 then -- Beseech the Mists (3.0s)
		if now - prevBeseechTheMists > 20 then
			mod:BeseechTheMists(offset)
		elseif prevBeseechTheMistsWasFallback and now - prevBeseechTheMists < 10 then
			mod:BeseechTheMists(offset, true)
		end
	end
end

local function scheduleMournfulBlow(targetTime, now, minRemaining)
	local remaining = targetTime - now
	if remaining > (minRemaining or 0) then
		nextMournfulBlowTime = targetTime
		local mournfulBlowText = CL.count:format(mod:GetRename(1306438), mournfulBlowCount)
		mod:Bar(1306438, {remaining, 35.2}, mournfulBlowText)
		mod:ScheduleCallback(1306438, remaining, function() mod:MournfulBlow() end)
	end
end

local function checkBossTarget(bossUnit, wailOffset, now)
	local bossTarget = bossUnit .. "target"
	if not UnitExists(bossTarget) then
		now = now or GetTime()
		if now - prevGruesomeWail > 14 then
			mod:GruesomeWail(wailOffset)
		end
	elseif not UnitIsFriend("player", bossTarget) then
		now = now or GetTime()
		if now - prevRenewingFog > 4 then
			mod:RenewingFog()
		end
	end
end

function mod:UNIT_SPELLCAST_START(_, unit, castGUID, _, castBarID)
	if not castBarID or castCollector[castBarID] or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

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

	local handled = onBossCastStart(now, 0)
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

function mod:UNIT_TARGET(_, unit)
	local targetUnit = RAID_UNIT_TO_TARGET[unit]
	if targetUnit then
		if UnitCanAttack("player", targetUnit) and self:UnitLevel(targetUnit) == -1 and not UnitIsDead(targetUnit) then
			polledBossUnits[targetUnit] = true
			if not self:HasCallback(RAID_TARGET_POLL_CALLBACK_ID) then
				self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
			end
		else
			polledBossUnits[targetUnit] = nil
		end
		return
	end

	if self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) or UnitIsDead(unit) then return end

	checkBossTarget(unit, 0.4)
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
						polledBossCastHandled = onBossCastStart(now, 0.1)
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

			checkBossTarget(polledBossUnit, 0.5, now)
		end
	end

	if next(polledBossUnits) then
		self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
	end
end

function mod:GruesomeWail(offset)
	offset = offset or 0
	local now = GetTime()
	prevGruesomeWail = now - offset

	local msg = CL.count:format(self:GetRename(1271848), gruesomeWailCount)
	self:StopBar(msg)
	self:Message(1271848, "orange", msg)
	gruesomeWailCount = gruesomeWailCount + 1
	local nextGruesomeWailText = CL.count:format(self:GetRename(1271848), gruesomeWailCount)
	nextGruesomeWailTime = prevGruesomeWail + 15.8
	self:CDBar(1271848, 15.8 - offset, nextGruesomeWailText)
	self:PlaySound(1271848, "alert")

	if prevGruesomeWail >= nextMournfulBlowTime - 1.2 and prevGruesomeWail <= nextMournfulBlowTime + 0.25 then
		scheduleMournfulBlow(prevGruesomeWail + 1.21, now)
	elseif prevMournfulBlowTime > 0 and prevGruesomeWail >= prevMournfulBlowTime - 1.2 and prevGruesomeWail <= prevMournfulBlowTime + 0.25 then
		scheduleMournfulBlow(prevGruesomeWail + 1.21 + 35.2, now)
	end
end

function mod:BeseechTheMists(offset, silent, isFallback)
	offset = offset or 0
	local now = GetTime()
	prevBeseechTheMists = now - offset
	prevBeseechTheMistsWasFallback = isFallback and true or false

	if not silent then
		local msg = CL.count:format(self:GetRename(1315307), beseechTheMistsCount)
		self:StopBar(msg)
		self:Message(1315307, "yellow", msg)
		if not isFallback and offset < 2.5 then
			self:CastBar(1315307, 3 - offset, msg)
			activeCastBarMsg = msg
		end
		beseechTheMistsCount = beseechTheMistsCount + 1
		self:PlaySound(1315307, "long")
	end

	local nextBeseechTheMistsText = CL.count:format(self:GetRename(1315307), beseechTheMistsCount)
	self:Bar(1315307, 43.7 - offset, nextBeseechTheMistsText)
	self:ScheduleCallback(1315307, 47.6 - offset, function() self:BeseechTheMists(3.9, false, true) end)

	local minWailRemaining = 3.6 - offset
	if minWailRemaining > 0 and nextGruesomeWailTime - now < minWailRemaining then
		nextGruesomeWailTime = now + minWailRemaining
		local gruesomeWailText = CL.count:format(self:GetRename(1271848), gruesomeWailCount)
		self:CDBar(1271848, {minWailRemaining, 15.8}, gruesomeWailText)
	end

	if not isFallback and mournfulBlowCount == 1 then
		scheduleMournfulBlow(prevBeseechTheMists + 4.86, now, 0.1)
	end
end

function mod:MournfulBlow()
	local now = GetTime()
	local msg = CL.count:format(self:GetRename(1306438), mournfulBlowCount)
	self:StopBar(msg)
	prevMournfulBlowTime = nextMournfulBlowTime
	mournfulBlowCount = mournfulBlowCount + 1
	scheduleMournfulBlow(prevMournfulBlowTime + 35.2, now)
end

function mod:RenewingFog()
	prevRenewingFog = GetTime()
	local msg = self:GetRename(1289927)
	self:Message(1289927, "red", msg)
	self:PlaySound(1289927, "warning")
end
