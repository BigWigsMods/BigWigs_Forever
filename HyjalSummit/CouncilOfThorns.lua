--------------------------------------------------------------------------------
-- Module Declaration
--

local mod, CL = BigWigs:NewBoss("Council of Thorns", 2981)
if not mod then return end
mod:RegisterEnableMob(250082, 250083, 250084, 250085) -- Elder Sendariel, Lady Starsong, Baelin Ashleaf, Mave Whisperwind
mod:SetEncounterID(3347)
mod:SetAllowWin(true)

--------------------------------------------------------------------------------
-- Locals
--

local castCollector = {}
local longCastCheckTimers = {}
local forceOfNatureCount = 1
local hurricaneCount = 1
local starsurgeCount = 1
local tranquilityCount = 1
local direCatFormCount = 1
local direBearFormCount = 1
local empoweringRoarCount = 1
local ripCount = 1
local tigersFuryCount = 1
local baelinState = "human"
local prevModelChange = 0
local prevDireCatForm = 0
local prevDireBearForm = 0
local prevBaelinStun = 0
local prevEmpoweringRoar = 0
local prevForceOfNature = 0
local prevTranquility = 0
local prevTranquilityWasFallback = false
local lastHurricaneTime = 0
local nextHurricaneTime = 0
local prevStarsurge = 0
local prevStarsurgeAlert = 0
local activeStarsurgeCastBarID = nil
local activeStarsurgeCastStart = nil
local activeStarsurgeCastBarMsg = nil
local prevStarsurgeAlertBeforeCast = nil
local tranquilityTimer = nil
local direCatFormTimer = nil
local direBearFormTimer = nil
local baelinStunTimer = nil
local empoweringRoarTimer = nil
local ripTimer = nil
local tigersFuryTimer = nil

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "Council of Thorns",
})
mod.displayName = L.bossName

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	[1281765] = {CL.adds}, -- Force of Nature (Adds)
	[1289129] = {1289129}, -- Hurricane
	[1280472] = {1280472}, -- Starsurge
	[1280634] = {CL.kick}, -- Tranquility (Kick)
	[1289136] = {1289136}, -- Dire Cat Form
	[1289137] = {1289137}, -- Dire Bear Form
	[1289145] = {CL.roar}, -- Empowering Roar (Roar)
	[1289141] = {CL.bleed}, -- Rip (Bleed)
	[1289238] = {CL.enrage}, -- Tiger's Fury (Enrage)
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1289130, soundOnApplied = "underyou", mechanic = "snared", tip = CL.debuffUnderYouNote}, -- Hurricane
	{1289133, soundOnApplied = "alert", dispel = "poison"}, -- Mass Insect Swarm
	{1280468, soundOnApplied = "alert", dispel = "magic"}, -- Moonfire
	{1335345, soundOnApplied = "info"}, -- Arcane Weakness
	{1289140, soundOnApplied = "info", note = CL.tank_debuff}, -- Rake
	{1289141, soundOnApplied = "warning", mechanic = "snared", note = CL.tank_debuff}, -- Rip
	{1289126, soundOnApplied = "none"}, -- Emerald Weakness
	{1289131, soundOnApplied = "none"}, -- Astral Weakness
})

function mod:GetOptions()
	return {
		1281765, -- Force of Nature
		{1289129, "CASTBAR"}, -- Hurricane
		{1280472, "CASTBAR"}, -- Starsurge
		1280634, -- Tranquility
		1289136, -- Dire Cat Form
		1289137, -- Dire Bear Form
		1289145, -- Empowering Roar
		{1289141, "TANK_HEALER"}, -- Rip
		1289238, -- Tiger's Fury
	}
end

--------------------------------------------------------------------------------
-- Initialization
--

function mod:OnEncounterStart()
	castCollector = {}
	longCastCheckTimers = {}
	forceOfNatureCount = 1
	hurricaneCount = 1
	starsurgeCount = 1
	tranquilityCount = 1
	direCatFormCount = 1
	direBearFormCount = 1
	empoweringRoarCount = 1
	ripCount = 1
	tigersFuryCount = 1
	baelinState = "human"
	prevModelChange = 0
	prevDireCatForm = 0
	prevDireBearForm = 0
	prevBaelinStun = 0
	prevEmpoweringRoar = 0
	prevForceOfNature = 0
	prevTranquility = 0
	prevTranquilityWasFallback = false
	lastHurricaneTime = 0
	prevStarsurge = 0
	prevStarsurgeAlert = 0
	activeStarsurgeCastBarID = nil
	activeStarsurgeCastStart = nil
	activeStarsurgeCastBarMsg = nil
	prevStarsurgeAlertBeforeCast = nil
	tranquilityTimer = nil
	direCatFormTimer = nil
	direBearFormTimer = nil
	baelinStunTimer = nil
	empoweringRoarTimer = nil
	ripTimer = nil
	tigersFuryTimer = nil

	local now = GetTime()
	nextHurricaneTime = now + 30.3

	local catText = CL.count:format(self:GetRename(1289136), direCatFormCount)
	self:CDBar(1289136, 5.0, catText) -- Dire Cat Form
	direCatFormTimer = self:ScheduleTimer(function() self:DireCatForm(0.7) end, 6.7)

	local addsText = CL.count:format(self:GetRename(1281765), forceOfNatureCount)
	self:CDBar(1281765, 22.0, addsText) -- Force of Nature

	local starsurgeText = CL.count:format(self:GetRename(1280472), starsurgeCount)
	self:CDBar(1280472, 15.1, starsurgeText) -- Starsurge

	local tranqText = CL.count:format(self:GetRename(1280634), tranquilityCount)
	self:CDBar(1280634, 20.3, tranqText) -- Tranquility
	tranquilityTimer = self:ScheduleTimer(function() self:Tranquility(true, 2.4) end, 23.0)

	local hurricaneText = CL.count:format(self:GetRename(1289129), hurricaneCount)
	self:Bar(1289129, 30.3, hurricaneText) -- Hurricane
	self:ScheduleTimer(function() self:Hurricane() end, 30.3)

	local roarText = CL.count:format(self:GetRename(1289145), empoweringRoarCount)
	self:Bar(1289145, 60.5, roarText) -- Empowering Roar
	empoweringRoarTimer = self:ScheduleTimer(function() self:EmpoweringRoar() end, 61.8)

	self:RegisterEvent("UNIT_SPELLCAST_START")
	self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	self:RegisterEvent("UNIT_SPELLCAST_STOP")
	self:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED")
	self:RegisterEvent("UNIT_MODEL_CHANGED")
	self:RegisterEvent("NAME_PLATE_UNIT_ADDED")
end

--------------------------------------------------------------------------------
-- Event Handlers
--

local function isNearHurricane(castStart)
	if lastHurricaneTime > 0 and castStart >= lastHurricaneTime - 0.9 and castStart <= lastHurricaneTime + 1.3 then
		return true
	end
	return castStart >= nextHurricaneTime - 0.9 and castStart <= nextHurricaneTime + 1.3
end

local function clearCastEntry(castBarID, isCancelled)
	if not castBarID then return end
	if longCastCheckTimers[castBarID] then
		mod:CancelTimer(longCastCheckTimers[castBarID])
		longCastCheckTimers[castBarID] = nil
	end
	local castStart = castCollector[castBarID]
	castCollector[castBarID] = nil
	if isCancelled and (activeStarsurgeCastBarID == castBarID or (castStart and activeStarsurgeCastStart and math.abs(castStart - activeStarsurgeCastStart) < 0.05)) then
		if activeStarsurgeCastBarMsg then
			mod:StopCastBar(activeStarsurgeCastBarMsg)
			activeStarsurgeCastBarMsg = nil
		end
		activeStarsurgeCastBarID = nil
		activeStarsurgeCastStart = nil
		if prevStarsurgeAlertBeforeCast then
			prevStarsurgeAlert = prevStarsurgeAlertBeforeCast
			prevStarsurgeAlertBeforeCast = nil
		end
	end
end

function mod:UNIT_SPELLCAST_START(_, unit, castGUID, _, castBarID)
	if not castBarID or not castGUID or castCollector[castBarID] or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

	castCollector[castBarID] = GetTime()
	longCastCheckTimers[castBarID] = self:ScheduleTimer(function() self:CheckLongCast(castBarID, unit) end, 2.0)
end

function mod:CheckLongCast(castBarID, unit)
	longCastCheckTimers[castBarID] = nil
	local castStart = castCollector[castBarID]
	if not castStart then return end
	local _, _, _, _, _, _, _, _, _, currentCastBarID = UnitCastingInfo(unit)
	if currentCastBarID ~= castBarID then
		clearCastEntry(castBarID)
		return
	end
	if isNearHurricane(castStart) then
		clearCastEntry(castBarID)
		return
	end
	self:StarsurgeCast(castBarID, 2.0)
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local castStart = castCollector[castBarID]
	if activeStarsurgeCastBarID == castBarID or (castStart and activeStarsurgeCastStart and math.abs(castStart - activeStarsurgeCastStart) < 0.05) then
		activeStarsurgeCastBarID = nil
		activeStarsurgeCastStart = nil
		activeStarsurgeCastBarMsg = nil
		prevStarsurgeAlertBeforeCast = nil
	end
	clearCastEntry(castBarID)

	if not castStart or isNearHurricane(castStart) then return end
	local castDuration = GetTime() - castStart
	if castDuration >= 2.2 then
		self:StarsurgeLanded(castDuration)
	end
end

function mod:UNIT_SPELLCAST_STOP(_, _, _, _, castBarID)
	clearCastEntry(castBarID, true)
end

function mod:UNIT_SPELLCAST_INTERRUPTED(_, unit, _, _, interruptedBy, castBarID)
	clearCastEntry(castBarID, true)
	if interruptedBy and self:UnitLevel(unit) == -1 and UnitCanAttack("player", unit) then
		self:Tranquility()
	end
end

function mod:UNIT_MODEL_CHANGED(_, unit)
	if self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local now = GetTime()
	if now - prevModelChange < 0.5 then return end
	prevModelChange = now

	if baelinState == "human" then
		if prevBaelinStun == 0 or now - prevBaelinStun >= 7 then
			self:DireCatForm()
		end
	elseif baelinState == "cat" then
		if now - prevDireCatForm >= 20 then
			self:DireBearForm()
		end
	elseif baelinState == "bear" then
		if now - prevDireBearForm >= 20 then
			self:BaelinStun()
		end
	end
end

function mod:NAME_PLATE_UNIT_ADDED(_, unit)
	if self:UnitLevel(unit) == 60 and UnitCanAttack("player", unit) then
		local now = GetTime()
		if now - prevForceOfNature > 24 then
			self:ForceOfNature()
		end
	end
end

function mod:Hurricane()
	local now = GetTime()
	lastHurricaneTime = now
	nextHurricaneTime = now + 34.0

	local rename = self:GetRename(1289129)
	local msg = CL.count:format(rename, hurricaneCount)
	self:StopBar(msg)
	self:Message(1289129, "orange", msg)
	self:CastBar(1289129, 3, msg)
	self:PlaySound(1289129, "alarm")
	hurricaneCount = hurricaneCount + 1
	local nextText = CL.count:format(rename, hurricaneCount)
	self:Bar(1289129, 34.0, nextText)
	self:ScheduleTimer(function() self:Hurricane() end, 34.0)
end

function mod:StarsurgeCast(castBarID, elapsed)
	elapsed = elapsed or 0
	local now = GetTime()
	if prevStarsurgeAlert > 0 and now - prevStarsurgeAlert < 15 then return end
	prevStarsurgeAlertBeforeCast = prevStarsurgeAlert
	activeStarsurgeCastBarID = castBarID
	activeStarsurgeCastStart = castBarID and castCollector[castBarID] or (now - elapsed)
	prevStarsurgeAlert = now - elapsed

	local rename = self:GetRename(1280472)
	local msg = CL.count:format(rename, starsurgeCount)
	self:StopBar(msg)
	self:Message(1280472, "red", msg)
	local remaining = 3 - elapsed
	if remaining > 0.3 then
		self:CastBar(1280472, remaining, msg)
		activeStarsurgeCastBarMsg = msg
	end
	self:PlaySound(1280472, "alert")
end

function mod:StarsurgeLanded(elapsed)
	elapsed = elapsed or 0
	local now = GetTime()
	if prevStarsurge > 0 and now - prevStarsurge < 15 then return end
	prevStarsurge = now - elapsed

	local rename = self:GetRename(1280472)
	local msg = CL.count:format(rename, starsurgeCount)
	self:StopBar(msg)
	if prevStarsurgeAlert == 0 or now - prevStarsurgeAlert >= 5 then
		prevStarsurgeAlert = now - elapsed
		self:Message(1280472, "red", msg)
		self:PlaySound(1280472, "alert")
	end
	starsurgeCount = starsurgeCount + 1
	local nextText = CL.count:format(rename, starsurgeCount)
	self:CDBar(1280472, {23.0 - elapsed, nil, 10}, nextText)
end

function mod:ForceOfNature()
	prevForceOfNature = GetTime()
	local rename = self:GetRename(1281765)
	local msg = CL.count:format(rename, forceOfNatureCount)
	self:StopBar(msg)
	self:Message(1281765, "yellow", msg)
	forceOfNatureCount = forceOfNatureCount + 1
	local nextText = CL.count:format(rename, forceOfNatureCount)
	self:CDBar(1281765, {25.5, nil, 10}, nextText)
	self:PlaySound(1281765, "info")
end

function mod:Tranquility(isFallback, offset)
	offset = offset or 0
	local now = GetTime()
	local isResync = not isFallback and prevTranquilityWasFallback and prevTranquility > 0 and now - prevTranquility < 10
	if not isResync and prevTranquility > 0 and now - prevTranquility < 15 then return end
	if tranquilityTimer then
		self:CancelTimer(tranquilityTimer)
		tranquilityTimer = nil
	end
	prevTranquility = now - offset
	prevTranquilityWasFallback = isFallback and true or false

	local rename = self:GetRename(1280634)
	if isResync then
		local prevMsg = CL.count:format(rename, tranquilityCount - 1)
		self:Message(1280634, "red", CL.interrupted:format(prevMsg))
		local nextText = CL.count:format(rename, tranquilityCount)
		self:StopBar(nextText)
		self:CDBar(1280634, {20.0, nil, 10}, nextText)
		tranquilityTimer = self:ScheduleTimer(function() self:Tranquility(true, 2.7) end, 24.0)
		return
	end

	local msg = CL.count:format(rename, tranquilityCount)
	self:StopBar(msg)
	if not isFallback then
		self:Message(1280634, "red", CL.interrupted:format(msg))
	end
	tranquilityCount = tranquilityCount + 1
	local nextText = CL.count:format(rename, tranquilityCount)
	if isFallback then
		self:CDBar(1280634, {20.5 - offset, nil, 10}, nextText)
		tranquilityTimer = self:ScheduleTimer(function() self:Tranquility(true, 2.7) end, 24.5 - offset)
	else
		self:CDBar(1280634, {20.0, nil, 10}, nextText)
		tranquilityTimer = self:ScheduleTimer(function() self:Tranquility(true, 2.7) end, 24.0)
	end
end

function mod:DireCatForm(offset)
	offset = offset or 0
	local now = GetTime()
	if prevDireCatForm > 0 and now - prevDireCatForm < 20 then return end
	prevDireCatForm = now - offset
	baelinState = "cat"
	if direCatFormTimer then
		self:CancelTimer(direCatFormTimer)
		direCatFormTimer = nil
	end
	if direBearFormTimer then
		self:CancelTimer(direBearFormTimer)
		direBearFormTimer = nil
	end
	if baelinStunTimer then
		self:CancelTimer(baelinStunTimer)
		baelinStunTimer = nil
	end
	if ripTimer then
		self:CancelTimer(ripTimer)
		ripTimer = nil
	end
	if tigersFuryTimer then
		self:CancelTimer(tigersFuryTimer)
		tigersFuryTimer = nil
	end

	local catRename = self:GetRename(1289136)
	local msg = CL.count:format(catRename, direCatFormCount)
	self:StopBar(msg)
	self:Message(1289136, "cyan", msg)
	direCatFormCount = direCatFormCount + 1
	local bearRename = self:GetRename(1289137)
	local nextBearText = CL.count:format(bearRename, direBearFormCount)
	self:Bar(1289137, 30.0 - offset, nextBearText)
	direBearFormTimer = self:ScheduleTimer(function() self:DireBearForm(0.8) end, 30.8 - offset)

	local ripText = CL.count:format(self:GetRename(1289141), ripCount)
	self:StopBar(ripText)
	self:Bar(1289141, 10.9 - offset, ripText)
	ripTimer = self:ScheduleTimer(function() self:Rip() end, 10.9 - offset)

	local tigersFuryText = CL.count:format(self:GetRename(1289238), tigersFuryCount)
	self:StopBar(tigersFuryText)
	self:Bar(1289238, 15.8 - offset, tigersFuryText)
	tigersFuryTimer = self:ScheduleTimer(function() self:TigersFury() end, 15.8 - offset)

	self:PlaySound(1289136, "info")
end

function mod:DireBearForm(offset)
	offset = offset or 0
	local now = GetTime()
	if prevDireBearForm > 0 and now - prevDireBearForm < 20 then return end
	prevDireBearForm = now - offset
	baelinState = "bear"
	if direBearFormTimer then
		self:CancelTimer(direBearFormTimer)
		direBearFormTimer = nil
	end
	if direCatFormTimer then
		self:CancelTimer(direCatFormTimer)
		direCatFormTimer = nil
	end
	if baelinStunTimer then
		self:CancelTimer(baelinStunTimer)
		baelinStunTimer = nil
	end
	if empoweringRoarTimer then
		self:CancelTimer(empoweringRoarTimer)
		empoweringRoarTimer = nil
	end
	if ripTimer then
		self:CancelTimer(ripTimer)
		ripTimer = nil
	end
	if tigersFuryTimer then
		self:CancelTimer(tigersFuryTimer)
		tigersFuryTimer = nil
	end
	self:StopBar(CL.count:format(self:GetRename(1289141), ripCount))
	self:StopBar(CL.count:format(self:GetRename(1289238), tigersFuryCount))

	local bearRename = self:GetRename(1289137)
	local msg = CL.count:format(bearRename, direBearFormCount)
	self:StopBar(msg)
	self:Message(1289137, "cyan", msg)
	direBearFormCount = direBearFormCount + 1
	local catRename = self:GetRename(1289136)
	local nextCatText = CL.count:format(catRename, direCatFormCount)
	self:CDBar(1289136, 40.0 - offset, nextCatText)
	direCatFormTimer = self:ScheduleTimer(function() self:DireCatForm(1.6) end, 42.0 - offset)
	baelinStunTimer = self:ScheduleTimer(function() self:BaelinStun(0.6) end, 30.6 - offset)

	local roarText = CL.count:format(self:GetRename(1289145), empoweringRoarCount)
	self:StopBar(roarText)
	self:Bar(1289145, 25.8 - offset, roarText)
	empoweringRoarTimer = self:ScheduleTimer(function() self:EmpoweringRoar() end, 25.8 - offset)

	self:PlaySound(1289137, "info")
end

function mod:BaelinStun(offset)
	offset = offset or 0
	local now = GetTime()
	if prevBaelinStun > 0 and now - prevBaelinStun < 20 then return end
	prevBaelinStun = now - offset
	baelinState = "human"
	if baelinStunTimer then
		self:CancelTimer(baelinStunTimer)
		baelinStunTimer = nil
	end
	if direCatFormTimer then
		self:CancelTimer(direCatFormTimer)
		direCatFormTimer = nil
	end

	local nextCatText = CL.count:format(self:GetRename(1289136), direCatFormCount)
	self:StopBar(nextCatText)
	self:CDBar(1289136, 10.0 - offset, nextCatText)
	direCatFormTimer = self:ScheduleTimer(function() self:DireCatForm(1.2) end, 11.6 - offset)
end

function mod:EmpoweringRoar()
	local now = GetTime()
	if prevEmpoweringRoar > 0 and now - prevEmpoweringRoar < 30 then return end
	prevEmpoweringRoar = now
	if empoweringRoarTimer then
		self:CancelTimer(empoweringRoarTimer)
		empoweringRoarTimer = nil
	end

	local rename = self:GetRename(1289145)
	local msg = CL.count:format(rename, empoweringRoarCount)
	self:StopBar(msg)
	self:Message(1289145, "purple", msg)
	empoweringRoarCount = empoweringRoarCount + 1
	local nextText = CL.count:format(rename, empoweringRoarCount)
	self:Bar(1289145, 70.4, nextText)
	empoweringRoarTimer = self:ScheduleTimer(function() self:EmpoweringRoar() end, 70.4)
	self:PlaySound(1289145, "long")
end

function mod:Rip()
	ripTimer = nil
	local msg = CL.count:format(self:GetRename(1289141), ripCount)
	self:StopBar(msg)
	self:Message(1289141, "purple", msg)
	ripCount = ripCount + 1
	self:PlaySound(1289141, "alert")
end

function mod:TigersFury()
	tigersFuryTimer = nil
	local msg = CL.count:format(self:GetRename(1289238), tigersFuryCount)
	self:StopBar(msg)
	self:Message(1289238, "orange", msg)
	tigersFuryCount = tigersFuryCount + 1
	self:PlaySound(1289238, "info")
end
