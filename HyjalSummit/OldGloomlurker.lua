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

local castCollector = {}
local castSpellIDs = {}
local activeCast = {
	start = nil,
	units = {},
	spellID = nil,
}
local isBeseechCastBarActive = false
local availableBossUnits = {}
local polledBoss = {
	unit = nil,
	castBarID = nil,
	castStart = nil,
	castSpellID = nil,
	ignoredCastBarID = nil,
}
local gruesomeWailCount = 1
local beseechTheMistsCount = 1
local mournfulBlowCount = 1
local prevGruesomeWail = 0
local prevBeseechTheMists = 0
local isPrevBeseechTheMistsFallback = false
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
	[1315307] = {CL.add, CL.cast:format(CL.add), notes = {CL.generalNote, CL.castTimerNote}, original = {1315307, CL.cast:format(mod:SpellName(1315307))}}, -- Beseech the Mists (Add)
	[1306438] = {CL.tank_knockback}, -- Mournful Blow (Tank Knockback)
	[1289927] = {CL.buff_other:format(CL.add, mod:SpellName(1289927)), original = false}, -- Renewing Fog
})

--------------------------------------------------------------------------------
-- Options
--

function mod:GetOptions()
	return {
		1271848, -- Gruesome Wail
		{1315307, "CASTBAR"}, -- Beseech the Mists (Add)
		{1306438, "TANK_HEALER"}, -- Mournful Blow (Tank Knockback)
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
	availableBossUnits = {}
	local targetList, count = mod:GetGroupTargetList()
	for i = 1, count do
		local scanUnit = targetList[i]
		if UnitCanAttack("player", scanUnit) and mod:UnitLevel(scanUnit) == -1 and not UnitIsDead(scanUnit) then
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
	isBeseechCastBarActive = false
	availableBossUnits = {}
	polledBoss = {}
	gruesomeWailCount = 1
	beseechTheMistsCount = 1
	mournfulBlowCount = 1
	local now = GetTime()
	prevGruesomeWail = now
	prevBeseechTheMists = now
	isPrevBeseechTheMistsFallback = false
	prevRenewingFog = now
	prevMournfulBlowTime = 0
	nextMournfulBlowTime = now + 35.2
	nextGruesomeWailTime = now + 15.6

	self:CDBar(1271848, 15.6, CL.count:format(self:GetRename(1271848), gruesomeWailCount)) -- Gruesome Wail
	self:Bar(1315307, 30.3, CL.count:format(self:GetRename(1315307), beseechTheMistsCount)) -- Beseech the Mists
	self:Bar(1306438, 35.2, CL.count:format(self:GetRename(1306438), mournfulBlowCount)) -- Mournful Blow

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
	castCollector[castBarID] = nil
	castSpellIDs[castBarID] = nil
	activeCast.units[castBarID] = nil
	if castStart and activeCast.start == castStart then
		if getActiveCastUnit() then
			return
		end
		if isBeseechCastBarActive then
			mod:StopCastBar(1315307, 2)
			isBeseechCastBarActive = false
		end
		castCollector = {}
		castSpellIDs = {}
	end
end

local function onBossCastStart(now, offset)
	local castTime = now - offset
	if castTime - prevBeseechTheMists > 20 then
		mod:BeseechTheMists(offset)
		return 1315307
	elseif isPrevBeseechTheMistsFallback and castTime - prevBeseechTheMists < 10 then
		mod:BeseechTheMists(offset, true)
		return 1315307
	end
	return nil
end

local function onBossCastEnd(now, castDuration, offset)
	if castDuration >= 2.0 then -- Beseech the Mists (3.0s)
		if now - prevBeseechTheMists > 20 then
			mod:BeseechTheMists(offset)
		elseif isPrevBeseechTheMistsFallback and now - prevBeseechTheMists < 10 then
			mod:BeseechTheMists(offset, true)
		end
	end
end

local function scheduleMournfulBlow(targetTime, now, minRemaining)
	local remaining = targetTime - now
	if remaining > (minRemaining or 0) then
		nextMournfulBlowTime = targetTime
		mod:Bar(1306438, {remaining, 35.2}, CL.count:format(mod:GetRename(1306438), mournfulBlowCount))
		mod:ScheduleCallback(1306438, remaining, function() mod:MournfulBlow() end)
	end
end

local function checkBossTarget(bossUnit, gruesomeWailOffset, now)
	local bossTarget = bossUnit .. "target"
	if not UnitExists(bossTarget) then
		now = now or GetTime()
		if now - prevGruesomeWail > 14 then
			mod:GruesomeWail(gruesomeWailOffset)
		end
	elseif not UnitIsFriend("player", bossTarget) then
		now = now or GetTime()
		if now - prevRenewingFog > 4 then
			mod:RenewingFog()
		end
	end
end

local function resumePolledCast(castBarID, unit)
	activeCast = {
		start = polledBoss.castStart,
		units = { [castBarID] = unit },
		spellID = polledBoss.castSpellID,
	}
	castCollector = { [castBarID] = polledBoss.castStart }
	castSpellIDs = { [castBarID] = polledBoss.castSpellID }
	polledBoss.ignoredCastBarID = polledBoss.castBarID
	polledBoss.castStart = nil
	polledBoss.castSpellID = nil
end

function mod:UNIT_SPELLCAST_START(_, unit, castGUID, _, castBarID)
	if not castBarID or castCollector[castBarID] or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

	local now = GetTime()
	if not castGUID then
		if activeCast.start and now - activeCast.start < 4.0 then
			castCollector[castBarID] = activeCast.start
			castSpellIDs[castBarID] = activeCast.spellID
			activeCast.units[castBarID] = unit
		elseif polledBoss.castStart and now - polledBoss.castStart < 4.0 then
			resumePolledCast(castBarID, unit)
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
		resumePolledCast(castBarID, unit)
		return
	end
	polledBoss.castStart = nil
	polledBoss.castSpellID = nil

	activeCast = {
		start = now,
		units = { [castBarID] = unit },
	}
	isBeseechCastBarActive = false
	castCollector = { [castBarID] = now }
	castSpellIDs = {}

	local castSpellID = onBossCastStart(now, 0)
	activeCast.spellID = castSpellID
	castSpellIDs[castBarID] = castSpellID
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local castStart = castCollector[castBarID]
	if not castStart then return end
	local castSpellID = castSpellIDs[castBarID]
	activeCast = { units = {} }
	isBeseechCastBarActive = false
	castCollector = {}
	castSpellIDs = {}
	if castSpellID then return end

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
	local targetUnit = self:GetGroupUnitTarget(unit)
	if targetUnit then
		if UnitCanAttack("player", targetUnit) and self:UnitLevel(targetUnit) == -1 and not UnitIsDead(targetUnit) then
			availableBossUnits[targetUnit] = true
			if not self:HasCallback(RAID_TARGET_POLL_CALLBACK_ID) then
				self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
			end
		else
			availableBossUnits[targetUnit] = nil
		end
		return
	end

	if self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) or UnitIsDead(unit) then return end

	checkBossTarget(unit, 0.4)
end

function mod:PollRaidTargets()
	local now = GetTime()
	if activeCast.start and getActiveCastUnit() then
		polledBoss.castStart = nil
		polledBoss.castSpellID = nil
		if polledBoss.unit and UnitCanAttack("player", polledBoss.unit) and self:UnitLevel(polledBoss.unit) == -1 and not UnitIsDead(polledBoss.unit) then
			local activeCastBarID = self:UnitCastBarID(polledBoss.unit)
			polledBoss.castBarID = activeCastBarID
			polledBoss.ignoredCastBarID = activeCastBarID
		end
	else
		local isPolledBossValid = polledBoss.unit and UnitCanAttack("player", polledBoss.unit) and self:UnitLevel(polledBoss.unit) == -1 and not UnitIsDead(polledBoss.unit)
		if not isPolledBossValid then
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
						polledBoss.castSpellID = onBossCastStart(now, 0.1)
					elseif currentCastBarID ~= polledBoss.castBarID then
						polledBoss.castBarID = currentCastBarID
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
					isBeseechCastBarActive = false
					if not castSpellID then
						onBossCastEnd(now, castDuration, elapsedFromStart)
					end
				end
			end

			checkBossTarget(polledBoss.unit, 0.5, now)
		end
	end

	if next(availableBossUnits) then
		self:ScheduleCallback(RAID_TARGET_POLL_CALLBACK_ID, 0.2, pollRaidTargetsCallback)
	end
end

function mod:GruesomeWail(offset)
	offset = offset or 0
	local now = GetTime()
	prevGruesomeWail = now - offset

	local text = CL.count:format(self:GetRename(1271848), gruesomeWailCount)
	self:StopBar(text)
	self:Message(1271848, "orange", text)
	gruesomeWailCount = gruesomeWailCount + 1
	nextGruesomeWailTime = prevGruesomeWail + 15.6
	self:CDBar(1271848, 15.6 - offset, CL.count:format(self:GetRename(1271848), gruesomeWailCount))
	self:PlaySound(1271848, "alert")

	if prevGruesomeWail >= nextMournfulBlowTime - 1.2 and prevGruesomeWail <= nextMournfulBlowTime + 0.25 then
		scheduleMournfulBlow(prevGruesomeWail + 1.21, now)
	elseif prevMournfulBlowTime > 0 and prevGruesomeWail >= prevMournfulBlowTime - 1.2 and prevGruesomeWail <= prevMournfulBlowTime + 0.25 then
		scheduleMournfulBlow(prevGruesomeWail + 1.21 + 35.2, now)
	end
end

function mod:BeseechTheMists(offset, isSilent, isFallback) -- Add
	offset = offset or 0
	local now = GetTime()
	prevBeseechTheMists = now - offset
	isPrevBeseechTheMistsFallback = isFallback and true or false

	if not isSilent then
		local text = CL.count:format(self:GetRename(1315307), beseechTheMistsCount)
		self:StopBar(text)
		self:Message(1315307, "yellow", text)
		if not isFallback and offset < 2.5 then
			self:CastBar(1315307, 3 - offset, 2)
			isBeseechCastBarActive = true
		end
		beseechTheMistsCount = beseechTheMistsCount + 1
		self:PlaySound(1315307, "long")
	end

	self:Bar(1315307, 43.7 - offset, CL.count:format(self:GetRename(1315307), beseechTheMistsCount))
	self:ScheduleCallback(1315307, 47.6 - offset, function() self:BeseechTheMists(3.9, false, true) end)

	local minGruesomeWailRemaining = 3.0 - offset
	if minGruesomeWailRemaining > 0 and nextGruesomeWailTime - now < minGruesomeWailRemaining then
		nextGruesomeWailTime = now + minGruesomeWailRemaining
		self:CDBar(1271848, {minGruesomeWailRemaining, 15.6}, CL.count:format(self:GetRename(1271848), gruesomeWailCount))
	end

	if not isFallback and mournfulBlowCount == 1 then
		scheduleMournfulBlow(prevBeseechTheMists + 4.86, now, 0.1)
	end
end

function mod:MournfulBlow() -- Tank Knockback
	local now = GetTime()
	self:StopBar(CL.count:format(self:GetRename(1306438), mournfulBlowCount))
	prevMournfulBlowTime = nextMournfulBlowTime
	mournfulBlowCount = mournfulBlowCount + 1
	scheduleMournfulBlow(prevMournfulBlowTime + 35.2, now)
end

function mod:RenewingFog()
	prevRenewingFog = GetTime()
	self:Message(1289927, "red", self:GetRename(1289927))
	self:PlaySound(1289927, "warning")
end
