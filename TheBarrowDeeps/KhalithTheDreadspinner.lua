--------------------------------------------------------------------------------
-- Module Declaration
--

local mod, CL = BigWigs:NewBoss("Khalith the Dreadspinner", 3052)
if not mod then return end
mod:RegisterEnableMob(259902, 271308) -- Khalith the Dreadspinner, Broodweaver Arrax
mod:SetEncounterID(3489)
mod:SetAllowWin(true)

--------------------------------------------------------------------------------
-- Locals
--

local castCollector = {}
local castSpellIDs = {}
local isArraxCastBarActive = false
local activeKhalithCastBarSpellID = nil
local activeStartCastBarIDByUnit = {}
local lastCastStartByUnit = {}
local activeChannelByUnit = {}
local prevFixateChannelStopByUnit = {}
local khalithUnits = {}
local arraxUnits = {}
local dreadfulPierceCount = 1
local ruinousBlightCount = 1
local fixateCount = 1
local coiledGallowsCount = 1
local pullTime = 0
local prevDreadfulPierce = 0
local prevRuinousBlight = 0
local nextRuinousBlight = 0
local prevFixate = 0
local prevFixateChannelStart = 0
local prevFixateChannelStop = 0
local prevCoiledGallows = 0
local isArraxDead = false
local isKhalithDead = false
local isKhalithEnraged = false

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "Khalith the Dreadspinner",
})
mod.displayName = L.bossName

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	[1292327] = {CL.tank_hit, CL.cast:format(CL.tank_hit), notes = {CL.generalNote, CL.castTimerNote}, original = {1292327, CL.cast:format(mod:SpellName(1292327))}}, -- Dreadful Pierce (Tank Hit)
	[1292328] = {CL.poison}, -- Ruinous Blight (Poison)
	[1308207] = {CL.fixate, CL.cast:format(CL.fixate), notes = {CL.generalNote, CL.castTimerNote}, original = {1308207, CL.cast:format(mod:SpellName(1308207))}}, -- Fixate (Fixate)
	[1308194] = {CL.web, CL.cast:format(CL.web), notes = {CL.generalNote, CL.castTimerNote}, original = {1308194, CL.cast:format(mod:SpellName(1308194))}}, -- Coiled Gallows (Web)
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1292328, soundOnApplied = "alert", dispel = "poison", note = CL.poison}, -- Ruinous Blight (Poison)
	{1308207, soundOnApplied = "warning"}, -- Fixate
})

function mod:GetOptions()
	return {
		"berserk",
		{1292327, "TANK_HEALER", "CASTBAR"}, -- Dreadful Pierce (Tank Hit)
		1292328, -- Ruinous Blight (Poison)
		{1308207, "CASTBAR", "ME_ONLY_EMPHASIZE"}, -- Fixate (Fixate)
		{1308194, "CASTBAR", "ME_ONLY_EMPHASIZE"}, -- Coiled Gallows (Web)
	}
end

--------------------------------------------------------------------------------
-- Initialization
--

function mod:OnEncounterStart()
	castCollector = {}
	castSpellIDs = {}
	isArraxCastBarActive = false
	activeKhalithCastBarSpellID = nil
	activeStartCastBarIDByUnit = {}
	lastCastStartByUnit = {}
	activeChannelByUnit = {}
	prevFixateChannelStopByUnit = {}
	khalithUnits = {}
	arraxUnits = {}
	dreadfulPierceCount = 1
	ruinousBlightCount = 1
	fixateCount = 1
	coiledGallowsCount = 1
	prevDreadfulPierce = 0
	prevRuinousBlight = 0
	prevFixate = 0
	prevFixateChannelStart = 0
	prevFixateChannelStop = 0
	prevCoiledGallows = 0
	isArraxDead = false
	isKhalithDead = false
	isKhalithEnraged = false

	local now = GetTime()
	pullTime = now
	nextRuinousBlight = now + 20.55

	self:CDBar(1292327, {10.0, nil, 10}, CL.count:format(self:GetRename(1292327), dreadfulPierceCount)) -- Dreadful Pierce
	self:Bar(1292328, 20.55, CL.count:format(self:GetRename(1292328), ruinousBlightCount)) -- Ruinous Blight
	self:ScheduleCallbackAt(1292328, nextRuinousBlight, function() self:RuinousBlightTimer() end)

	self:RegisterEvent("UNIT_SPELLCAST_START")
	self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	self:RegisterEvent("UNIT_SPELLCAST_STOP")
	self:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED")
	self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_START")
	self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_STOP")
	self:RegisterEvent("PLAYER_TARGET_CHANGED")
	self:RegisterEvent("PLAYER_FOCUS_CHANGED")
	self:RegisterEvent("NAME_PLATE_UNIT_ADDED")
	self:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
	self:RegisterEvent("UNIT_HEALTH")
end

--------------------------------------------------------------------------------
-- Event Handlers
--

local function clearCastEntry(castBarID)
	if not castBarID then return end
	mod:CancelCallback(castBarID)
	castCollector[castBarID] = nil
	castSpellIDs[castBarID] = nil
end

local function isKhalithChanneling()
	for khalithUnit in next, khalithUnits do
		if mod:UnitChannelBarID(khalithUnit) then
			return true
		end
	end
	return false
end

local function hasOtherCastingUnit(stoppedCastBarID, spellID)
	for otherUnit, otherCastBarID in next, activeStartCastBarIDByUnit do
		if otherCastBarID ~= stoppedCastBarID and castSpellIDs[otherCastBarID] == spellID then
			if mod:UnitCastBarID(otherUnit) == otherCastBarID then
				return true
			end
		end
	end
	return false
end

local function resetUnitTracking(unit, checkChannel)
	lastCastStartByUnit[unit] = nil
	local pendingCastBarID = activeStartCastBarIDByUnit[unit]
	if pendingCastBarID then
		activeStartCastBarIDByUnit[unit] = nil
		clearCastEntry(pendingCastBarID)
	end
	activeChannelByUnit[unit] = nil
	prevFixateChannelStopByUnit[unit] = nil
	khalithUnits[unit] = nil
	arraxUnits[unit] = nil
	if checkChannel and mod:UnitLevel(unit) == -1 and UnitCanAttack("player", unit) then
		if mod:UnitChannelBarID(unit) then
			khalithUnits[unit] = true
			if prevFixateChannelStart > 0 then
				activeChannelByUnit[unit] = prevFixateChannelStart
			end
		end
	end
end

function mod:PLAYER_TARGET_CHANGED()
	resetUnitTracking("target", true)
end

function mod:PLAYER_FOCUS_CHANGED()
	resetUnitTracking("focus", true)
end

function mod:NAME_PLATE_UNIT_ADDED(_, unit)
	resetUnitTracking(unit, true)
end

function mod:NAME_PLATE_UNIT_REMOVED(_, unit)
	resetUnitTracking(unit, false)
end

function mod:UNIT_SPELLCAST_CHANNEL_START(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local now = GetTime()
	local castStart = lastCastStartByUnit[unit]
	lastCastStartByUnit[unit] = nil
	local pendingCastBarID = activeStartCastBarIDByUnit[unit]
	local wasFixateHandled = pendingCastBarID and castSpellIDs[pendingCastBarID] == 1308207
	if pendingCastBarID then
		activeStartCastBarIDByUnit[unit] = nil
		clearCastEntry(pendingCastBarID)
	end
	activeKhalithCastBarSpellID = nil
	khalithUnits[unit] = true
	arraxUnits[unit] = nil
	if not wasFixateHandled then
		if castStart and now - castStart <= 2.0 then
			if prevFixate == 0 or castStart - prevFixate >= 0.8 then
				self:Fixate(now - castStart, unit)
			end
		elseif prevFixate == 0 or now - prevFixate >= 20.0 then
			self:Fixate(isKhalithEnraged and 0.17 or 1.0, unit)
		end
	end
	prevFixateChannelStart = now
	activeChannelByUnit[unit] = now
	prevFixateChannelStopByUnit[unit] = nil
end

function mod:UNIT_SPELLCAST_CHANNEL_STOP(_, unit, _, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local now = GetTime()
	activeChannelByUnit[unit] = nil
	prevFixateChannelStopByUnit[unit] = now
	prevFixateChannelStop = now
end

function mod:UNIT_SPELLCAST_START(_, unit, castGUID, _, castBarID)
	if not castBarID or castCollector[castBarID] or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

	local now = GetTime()
	if not castGUID then
		local prevStart = lastCastStartByUnit[unit]
		if prevStart and now - prevStart < 4.5 then
			castCollector[castBarID] = prevStart
			local prevCastBarID = activeStartCastBarIDByUnit[unit]
			if prevCastBarID then
				castSpellIDs[castBarID] = castSpellIDs[prevCastBarID]
				castCollector[prevCastBarID] = nil
				castSpellIDs[prevCastBarID] = nil
				self:CancelCallback(prevCastBarID)
			end
			activeStartCastBarIDByUnit[unit] = castBarID
			if not castSpellIDs[castBarID] and not arraxUnits[unit] then
				local delay = (khalithUnits[unit] or isArraxDead or (prevDreadfulPierce > 0 and now - prevDreadfulPierce >= 2.3 and now - prevDreadfulPierce < 11.5)) and 1.3 or 2.3
				local remaining = delay - (now - prevStart)
				if remaining <= 0 then
					self:CheckCoiledGallows(castBarID, unit)
				else
					self:ScheduleCallback(castBarID, remaining, function() self:CheckCoiledGallows(castBarID, unit) end)
				end
			end
		end
		return
	end

	castCollector[castBarID] = now
	lastCastStartByUnit[unit] = now
	activeStartCastBarIDByUnit[unit] = castBarID

	local channelStart = activeChannelByUnit[unit]
	if channelStart then
		activeChannelByUnit[unit] = nil
		-- Khalith can catch a fixated player right before the 20s channel ends (up to ~19.9s) and cast Coiled Gallows without firing CHANNEL_STOP
		if now - channelStart < 20.5 then
			khalithUnits[unit] = true
			arraxUnits[unit] = nil
			castSpellIDs[castBarID] = 1308194
			self:CoiledGallows(0, unit)
			return
		end
	end

	if arraxUnits[unit] or isKhalithDead then
		arraxUnits[unit] = true
		khalithUnits[unit] = nil
		castSpellIDs[castBarID] = 1292327
		self:DreadfulPierce(0, unit)
		return
	end

	if khalithUnits[unit] and prevCoiledGallows > 0 and now - prevCoiledGallows < 0.5 then
		castSpellIDs[castBarID] = 1308194
		return
	end

	local channelStop = prevFixateChannelStopByUnit[unit]
	prevFixateChannelStopByUnit[unit] = nil
	-- Only assume Fixate on a known Khalith unit if the previous Fixate channel already stopped or ended in Coiled Gallows, so a missed channel start cannot misclassify Coiled Gallows as Fixate
	if now - pullTime < 1.5 or channelStop or (khalithUnits[unit] and (prevFixateChannelStop >= prevFixate or prevCoiledGallows >= prevFixate)) then
		khalithUnits[unit] = true
		arraxUnits[unit] = nil
		castSpellIDs[castBarID] = 1308207
		self:Fixate(0, unit)
		return
	end

	if not khalithUnits[unit] and isKhalithChanneling() then
		arraxUnits[unit] = true
		castSpellIDs[castBarID] = 1292327
		self:DreadfulPierce(0, unit)
		return
	end

	local checkDelay = (khalithUnits[unit] or isArraxDead or (prevDreadfulPierce > 0 and now - prevDreadfulPierce >= 2.3 and now - prevDreadfulPierce < 11.5)) and 1.3 or 2.3
	self:ScheduleCallback(castBarID, checkDelay, function() self:CheckCoiledGallows(castBarID, unit) end)
end

function mod:CheckCoiledGallows(castBarID, unit)
	local castStart = castCollector[castBarID]
	if not castStart or castSpellIDs[castBarID] then return end
	if self:UnitCastBarID(unit) ~= castBarID then
		if activeStartCastBarIDByUnit[unit] == castBarID then
			activeStartCastBarIDByUnit[unit] = nil
		end
		clearCastEntry(castBarID)
		return
	end
	castSpellIDs[castBarID] = 1308194
	khalithUnits[unit] = true
	arraxUnits[unit] = nil
	local elapsed = GetTime() - castStart
	self:CoiledGallows(elapsed, unit)
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local castStart = castCollector[castBarID]
	local castSpellID = castSpellIDs[castBarID]
	if castStart then
		lastCastStartByUnit[unit] = nil
		if activeStartCastBarIDByUnit[unit] == castBarID then
			activeStartCastBarIDByUnit[unit] = nil
		end
	end
	clearCastEntry(castBarID)
	if not castStart then return end

	local now = GetTime()
	if castSpellID == 1292327 then
		isArraxCastBarActive = false
	elseif castSpellID == 1308194 or castSpellID == 1308207 then
		activeKhalithCastBarSpellID = nil
		if castSpellID == 1308207 then
			prevFixateChannelStop = now
		end
	end

	local castDuration = now - castStart
	if castDuration >= 1.1 and castDuration < 2.3 and not khalithUnits[unit] then
		arraxUnits[unit] = true
	end
	if castSpellID then return end

	if castDuration >= 2.3 then
		khalithUnits[unit] = true
		arraxUnits[unit] = nil
		if prevCoiledGallows == 0 or castStart - prevCoiledGallows > 0.8 then
			self:CoiledGallows(castDuration, unit)
		end
	elseif castDuration >= 1.1 then
		if prevDreadfulPierce == 0 or now - prevDreadfulPierce > 10 then
			self:DreadfulPierce(castDuration, unit)
		end
	elseif castDuration >= 0.4 and castDuration < 1.0 then
		khalithUnits[unit] = true
		arraxUnits[unit] = nil
		isKhalithEnraged = true
		if prevCoiledGallows == 0 or castStart - prevCoiledGallows > 0.8 then
			self:CoiledGallows(castDuration, unit)
		end
	end
end

local function handleCastCancel(unit, castBarID)
	if not castBarID then return end
	local castStart = castCollector[castBarID]
	local castSpellID = castSpellIDs[castBarID]
	if castStart then
		lastCastStartByUnit[unit] = nil
		if activeStartCastBarIDByUnit[unit] == castBarID then
			activeStartCastBarIDByUnit[unit] = nil
		end
	end
	clearCastEntry(castBarID)
	if castStart and castSpellID and not hasOtherCastingUnit(castBarID, castSpellID) then
		if castSpellID == 1292327 then
			if GetTime() - castStart < 1.85 then
				prevDreadfulPierce = 0
			end
			if isArraxCastBarActive then
				mod:StopCastBar(1292327, 2)
				isArraxCastBarActive = false
			end
		elseif castSpellID == 1308194 or castSpellID == 1308207 then
			if activeKhalithCastBarSpellID then
				mod:StopCastBar(activeKhalithCastBarSpellID, 2)
				activeKhalithCastBarSpellID = nil
			end
		end
	end
end

function mod:UNIT_SPELLCAST_STOP(_, unit, _, _, castBarID)
	handleCastCancel(unit, castBarID)
end

function mod:UNIT_SPELLCAST_INTERRUPTED(_, unit, _, _, _, castBarID)
	handleCastCancel(unit, castBarID)
end

function mod:UNIT_HEALTH(_, unit)
	if not UnitIsDead(unit) or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	if arraxUnits[unit] and not isArraxDead then
		isArraxDead = true
		self:CancelCallback(1292328)
		self:CancelCallback(26662)
		if isArraxCastBarActive then
			self:StopCastBar(1292327, 2)
			isArraxCastBarActive = false
		end
		self:StopBar(CL.count:format(self:GetRename(1292327), dreadfulPierceCount))
		self:StopBar(CL.count:format(self:GetRename(1292328), ruinousBlightCount))
		if not isKhalithDead then
			self:Berserk(9.5, 0)
			self:ScheduleCallback(1311115, 9.5, function() self:KhalithEnrage() end)
		else
			self:StopBerserk(self:SpellName(26662))
		end
	elseif khalithUnits[unit] and not isKhalithDead then
		isKhalithDead = true
		self:CancelCallback(1311115)
		if activeKhalithCastBarSpellID then
			self:StopCastBar(activeKhalithCastBarSpellID, 2)
			activeKhalithCastBarSpellID = nil
		end
		self:StopBar(CL.count:format(self:GetRename(1308207), fixateCount))
		if not isArraxDead then
			self:Berserk(9.5, 0)
			self:ScheduleCallback(26662, 9.5, function() self:ArraxBerserk() end)
		else
			self:StopBerserk(self:SpellName(26662))
		end
	end
end

function mod:DreadfulPierce(offset, unit) -- Tank Hit
	offset = offset or 0
	local now = GetTime()
	if prevDreadfulPierce > 0 and now - prevDreadfulPierce < 10 then return end
	local dreadfulPierceStart = now - offset
	prevDreadfulPierce = dreadfulPierceStart
	local dreadfulPierceEnd = offset > 0 and now or (dreadfulPierceStart + 2.0)

	local dreadfulPierceText = CL.count:format(self:GetRename(1292327), dreadfulPierceCount)
	self:StopBar(dreadfulPierceText)
	self:SecretTargetMessage(1292327, "purple", unit, dreadfulPierceText)
	local remaining = 2 - offset
	if remaining > 0.3 then
		self:CastBar(1292327, remaining, 2)
		isArraxCastBarActive = true
	end
	dreadfulPierceCount = dreadfulPierceCount + 1
	self:CDBar(1292327, {12.1 - offset, nil, 10}, CL.count:format(self:GetRename(1292327), dreadfulPierceCount))
	self:PlaySound(1292327, "info")

	if not isArraxDead and nextRuinousBlight > 0 then
		local isDelayedRuinousBlight = nextRuinousBlight >= dreadfulPierceStart - 0.55 and nextRuinousBlight <= dreadfulPierceEnd + 0.43
		if not isDelayedRuinousBlight and prevRuinousBlight > 0 and prevRuinousBlight >= dreadfulPierceStart - 0.55 and prevRuinousBlight <= dreadfulPierceEnd + 0.43 then
			self:StopBar(CL.count:format(self:GetRename(1292328), ruinousBlightCount))
			ruinousBlightCount = ruinousBlightCount - 1
			prevRuinousBlight = 0
			isDelayedRuinousBlight = true
		end
		if isDelayedRuinousBlight then
			nextRuinousBlight = dreadfulPierceEnd + 0.43
			local ruinousBlightRemaining = nextRuinousBlight - now
			if ruinousBlightRemaining > 0 then
				local maxTime = ruinousBlightCount == 1 and 20.55 or 25.54
				self:Bar(1292328, {ruinousBlightRemaining, maxTime}, CL.count:format(self:GetRename(1292328), ruinousBlightCount))
				self:ScheduleCallbackAt(1292328, nextRuinousBlight, function() self:RuinousBlightTimer() end)
			end
		end
	end
end

function mod:RuinousBlightTimer() -- Poison
	if isArraxDead then return end
	prevRuinousBlight = nextRuinousBlight
	ruinousBlightCount = ruinousBlightCount + 1
	nextRuinousBlight = prevRuinousBlight + 25.54
	local remaining = nextRuinousBlight - GetTime()
	if remaining > 0 then
		self:Bar(1292328, remaining, CL.count:format(self:GetRename(1292328), ruinousBlightCount))
		self:ScheduleCallbackAt(1292328, nextRuinousBlight, function() self:RuinousBlightTimer() end)
	end
end

function mod:Fixate(offset, unit) -- Fixate
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevFixate > 0 and castStart - prevFixate < 0.8 then return end
	prevFixate = castStart

	local fixateText = CL.count:format(self:GetRename(1308207), fixateCount)
	self:StopBar(fixateText)
	self:SecretTargetMessage(1308207, "yellow", unit, fixateText)
	local castDuration = isKhalithEnraged and 0.17 or 1.0
	local remaining = castDuration - offset
	if remaining > 0.3 then
		self:CastBar(1308207, remaining, 2)
		activeKhalithCastBarSpellID = 1308207
	end
	fixateCount = fixateCount + 1
	local cooldown = isKhalithEnraged and 20.17 or 21.0
	self:CDBar(1308207, {cooldown - offset, nil, 10}, CL.count:format(self:GetRename(1308207), fixateCount))
	self:PlaySound(1308207, "info")
end

function mod:CoiledGallows(offset, unit) -- Web
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevCoiledGallows > 0 and castStart - prevCoiledGallows < 0.8 then return end
	prevCoiledGallows = castStart

	self:StopBar(CL.count:format(self:GetRename(1308207), fixateCount))

	self:SecretTargetMessage(1308194, "red", unit, CL.count:format(self:GetRename(1308194), coiledGallowsCount))
	local castDuration = isKhalithEnraged and 0.67 or 4
	local remaining = castDuration - offset
	if remaining > 0.3 then
		self:CastBar(1308194, remaining, 2)
		activeKhalithCastBarSpellID = 1308194
	end
	coiledGallowsCount = coiledGallowsCount + 1
	self:PlaySound(1308194, "alarm")
end

function mod:KhalithEnrage()
	if isKhalithDead then return end
	isKhalithEnraged = true
	self:Message("berserk", "red", self:SpellName(1311115), 1311115)
	self:PlaySound("berserk", "long")
end

function mod:ArraxBerserk()
	if isArraxDead then return end
	self:Message("berserk", "red", self:SpellName(26662), 26662)
	self:PlaySound("berserk", "long")
end
