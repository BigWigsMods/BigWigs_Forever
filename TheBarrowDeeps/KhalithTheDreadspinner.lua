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
local castHandled = {}
local activeCastBarMsgs = {}
local activeStartCastBarIDByUnit = {}
local lastCastStartByUnit = {}
local activeChannelByUnit = {}
local khalithUnits = {}
local arraxUnits = {}
local dreadfulPierceCount = 1
local ruinousBlightCount = 1
local fixateCount = 1
local coiledGallowsCount = 1
local prevDreadfulPierce = 0
local prevRuinousBlight = 0
local nextRuinousBlight = 0
local prevFixate = 0
local prevCoiledGallows = 0
local arraxDead = false
local khalithDead = false
local khalithEnraged = false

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
	[1292327] = {CL.tank_hit}, -- Dreadful Pierce (Tank Hit)
	[1292328] = {CL.poison}, -- Ruinous Blight (Poison)
	[1308207] = {CL.fixate}, -- Fixate (Fixate)
	[1308194] = {1308194}, -- Coiled Gallows
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1292328, soundOnApplied = "alert", dispel = "poison"}, -- Ruinous Blight
	{1308207, soundOnApplied = "warning"}, -- Fixate
})

function mod:GetOptions()
	return {
		"berserk",
		{1292327, "TANK_HEALER", "CASTBAR"}, -- Dreadful Pierce
		1292328, -- Ruinous Blight
		{1308207, "ME_ONLY_EMPHASIZE"}, -- Fixate
		{1308194, "CASTBAR", "ME_ONLY_EMPHASIZE"}, -- Coiled Gallows
	}
end

--------------------------------------------------------------------------------
-- Initialization
--

function mod:OnEncounterStart()
	castCollector = {}
	castHandled = {}
	activeCastBarMsgs = {}
	activeStartCastBarIDByUnit = {}
	lastCastStartByUnit = {}
	activeChannelByUnit = {}
	khalithUnits = {}
	arraxUnits = {}
	dreadfulPierceCount = 1
	ruinousBlightCount = 1
	fixateCount = 1
	coiledGallowsCount = 1
	prevDreadfulPierce = 0
	prevRuinousBlight = 0
	prevFixate = 0
	prevCoiledGallows = 0
	arraxDead = false
	khalithDead = false
	khalithEnraged = false

	local now = GetTime()
	nextRuinousBlight = now + 20.55

	local pierceText = CL.count:format(self:GetRename(1292327), dreadfulPierceCount)
	self:CDBar(1292327, {10.0, nil, 10}, pierceText) -- Dreadful Pierce
	local blightText = CL.count:format(self:GetRename(1292328), ruinousBlightCount)
	self:Bar(1292328, 20.55, blightText) -- Ruinous Blight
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
	castHandled[castBarID] = nil
	local barMsg = activeCastBarMsgs[castBarID]
	if barMsg then
		activeCastBarMsgs[castBarID] = nil
		mod:StopCastBar(barMsg)
	end
end

local function resetUnitTracking(unit, checkChannel)
	lastCastStartByUnit[unit] = nil
	activeStartCastBarIDByUnit[unit] = nil
	activeChannelByUnit[unit] = nil
	khalithUnits[unit] = nil
	arraxUnits[unit] = nil
	if checkChannel and mod:UnitLevel(unit) == -1 and UnitCanAttack("player", unit) then
		local _, _, _, _, _, _, _, _, _, _, channelCastBarID = UnitChannelInfo(unit)
		if channelCastBarID then
			khalithUnits[unit] = true
			if prevFixate > 0 then
				activeChannelByUnit[unit] = prevFixate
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
	if pendingCastBarID then
		activeStartCastBarIDByUnit[unit] = nil
		clearCastEntry(pendingCastBarID)
	end
	khalithUnits[unit] = true
	arraxUnits[unit] = nil
	if (prevFixate == 0 or now - prevFixate >= 20.0) or (castStart and now - castStart <= 2.0 and now - prevFixate >= 1.0) then
		self:Fixate(unit)
	end
	if prevFixate > 0 then
		activeChannelByUnit[unit] = prevFixate
	end
end

function mod:UNIT_SPELLCAST_CHANNEL_STOP(_, unit, _, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	activeChannelByUnit[unit] = nil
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
				castHandled[castBarID] = castHandled[prevCastBarID]
				local barMsg = activeCastBarMsgs[prevCastBarID]
				if barMsg then
					activeCastBarMsgs[prevCastBarID] = nil
					activeCastBarMsgs[castBarID] = barMsg
				end
				self:CancelCallback(prevCastBarID)
			end
			activeStartCastBarIDByUnit[unit] = castBarID
			if not castHandled[castBarID] and not arraxUnits[unit] then
				local delay = (khalithUnits[unit] or (prevDreadfulPierce > 0 and now - prevDreadfulPierce < 11.5)) and 1.3 or 2.3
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
		if now - channelStart < 19.5 then
			castHandled[castBarID] = 1308194
			self:CoiledGallows(castBarID, 0, unit)
			return
		end
	end

	if arraxUnits[unit] then
		castHandled[castBarID] = 1292327
		self:DreadfulPierce(castBarID, 0, unit)
		return
	end

	local checkDelay = (khalithUnits[unit] or (prevDreadfulPierce > 0 and now - prevDreadfulPierce < 11.5)) and 1.3 or 2.3
	self:ScheduleCallback(castBarID, checkDelay, function() self:CheckCoiledGallows(castBarID, unit) end)
end

function mod:CheckCoiledGallows(castBarID, unit)
	local castStart = castCollector[castBarID]
	if not castStart or castHandled[castBarID] then return end
	local _, _, _, _, _, _, _, _, _, currentCastBarID = UnitCastingInfo(unit)
	if currentCastBarID ~= castBarID then
		if activeStartCastBarIDByUnit[unit] == castBarID then
			activeStartCastBarIDByUnit[unit] = nil
		end
		clearCastEntry(castBarID)
		return
	end
	castHandled[castBarID] = 1308194
	khalithUnits[unit] = true
	arraxUnits[unit] = nil
	local elapsed = GetTime() - castStart
	self:CoiledGallows(castBarID, elapsed, unit)
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local castStart = castCollector[castBarID]
	local handled = castHandled[castBarID]
	if castStart then
		lastCastStartByUnit[unit] = nil
		if activeStartCastBarIDByUnit[unit] == castBarID then
			activeStartCastBarIDByUnit[unit] = nil
		end
	end
	activeCastBarMsgs[castBarID] = nil
	clearCastEntry(castBarID)
	if not castStart then return end

	local now = GetTime()
	local castDuration = now - castStart
	if castDuration >= 1.1 and castDuration < 2.3 and not khalithUnits[unit] then
		arraxUnits[unit] = true
	end
	if handled then return end

	if castDuration >= 2.3 then
		khalithUnits[unit] = true
		arraxUnits[unit] = nil
		if prevCoiledGallows == 0 or castStart - prevCoiledGallows > 2 then
			self:CoiledGallows(nil, castDuration, unit)
		end
	elseif castDuration >= 1.1 then
		if prevDreadfulPierce == 0 or now - prevDreadfulPierce > 10 then
			self:DreadfulPierce(nil, castDuration, unit)
		end
	elseif castDuration >= 0.4 and castDuration < 1.0 then
		khalithUnits[unit] = true
		arraxUnits[unit] = nil
		khalithEnraged = true
		if prevCoiledGallows == 0 or castStart - prevCoiledGallows > 2 then
			self:CoiledGallows(nil, castDuration, unit)
		end
	end
end

function mod:UNIT_SPELLCAST_STOP(_, unit, _, _, castBarID)
	if castBarID and castCollector[castBarID] then
		lastCastStartByUnit[unit] = nil
		if activeStartCastBarIDByUnit[unit] == castBarID then
			activeStartCastBarIDByUnit[unit] = nil
		end
	end
	clearCastEntry(castBarID)
end

function mod:UNIT_SPELLCAST_INTERRUPTED(_, unit, _, _, _, castBarID)
	if castBarID and castCollector[castBarID] then
		lastCastStartByUnit[unit] = nil
		if activeStartCastBarIDByUnit[unit] == castBarID then
			activeStartCastBarIDByUnit[unit] = nil
		end
	end
	clearCastEntry(castBarID)
end

function mod:UNIT_HEALTH(_, unit)
	if not UnitIsDead(unit) or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	if arraxUnits[unit] and not arraxDead then
		arraxDead = true
		self:CancelCallback(1292328)
		self:CancelCallback(26662)
		local pierceText = CL.count:format(self:GetRename(1292327), dreadfulPierceCount)
		self:StopBar(pierceText)
		local blightText = CL.count:format(self:GetRename(1292328), ruinousBlightCount)
		self:StopBar(blightText)
		if not khalithDead then
			self:Berserk(9.5, 0)
			self:ScheduleCallback(1311115, 9.5, function() self:KhalithEnrage() end)
		else
			local berserkText = self:SpellName(26662)
			self:StopBerserk(berserkText)
		end
	elseif khalithUnits[unit] and not khalithDead then
		khalithDead = true
		self:CancelCallback(1311115)
		local fixateText = CL.count:format(self:GetRename(1308207), fixateCount)
		self:StopBar(fixateText)
		if not arraxDead then
			self:Berserk(9.5, 0)
			self:ScheduleCallback(26662, 9.5, function() self:ArraxBerserk() end)
		else
			local berserkText = self:SpellName(26662)
			self:StopBerserk(berserkText)
		end
	end
end

function mod:DreadfulPierce(castBarID, offset, unit)
	offset = offset or 0
	local now = GetTime()
	if prevDreadfulPierce > 0 and now - prevDreadfulPierce < 10 then return end
	local dpStart = now - offset
	prevDreadfulPierce = dpStart
	local dpEnd = offset > 0 and now or (dpStart + 2.0)

	local rename = self:GetRename(1292327)
	local msg = CL.count:format(rename, dreadfulPierceCount)
	self:StopBar(msg)
	self:SecretTargetMessage(1292327, "purple", unit, msg)
	if castBarID then
		local remaining = 2 - offset
		if remaining > 0.3 then
			self:CastBar(1292327, remaining, msg)
			activeCastBarMsgs[castBarID] = msg
		end
	end
	dreadfulPierceCount = dreadfulPierceCount + 1
	local nextText = CL.count:format(rename, dreadfulPierceCount)
	self:CDBar(1292327, {12.1 - offset, nil, 10}, nextText)
	self:PlaySound(1292327, "info")

	if not arraxDead and nextRuinousBlight > 0 then
		if nextRuinousBlight >= dpStart - 0.55 and nextRuinousBlight <= dpEnd + 0.43 then
			nextRuinousBlight = dpEnd + 0.43
			local blightRemaining = nextRuinousBlight - now
			if blightRemaining > 0 then
				local blightMsg = CL.count:format(self:GetRename(1292328), ruinousBlightCount)
				local maxTime = ruinousBlightCount == 1 and 20.55 or 25.54
				self:Bar(1292328, {blightRemaining, maxTime}, blightMsg)
				self:ScheduleCallbackAt(1292328, nextRuinousBlight, function() self:RuinousBlightTimer() end)
			end
		elseif prevRuinousBlight > 0 and prevRuinousBlight >= dpStart - 0.55 and prevRuinousBlight <= dpEnd + 0.43 then
			prevRuinousBlight = dpEnd + 0.43
			nextRuinousBlight = prevRuinousBlight + 25.54
			local blightRemaining = nextRuinousBlight - now
			if blightRemaining > 0 then
				local blightMsg = CL.count:format(self:GetRename(1292328), ruinousBlightCount)
				self:Bar(1292328, {blightRemaining, 25.54}, blightMsg)
				self:ScheduleCallbackAt(1292328, nextRuinousBlight, function() self:RuinousBlightTimer() end)
			end
		end
	end
end

function mod:RuinousBlightTimer()
	if arraxDead then return end
	prevRuinousBlight = nextRuinousBlight
	ruinousBlightCount = ruinousBlightCount + 1
	nextRuinousBlight = prevRuinousBlight + 25.54
	local remaining = nextRuinousBlight - GetTime()
	if remaining > 0 then
		local blightMsg = CL.count:format(self:GetRename(1292328), ruinousBlightCount)
		self:Bar(1292328, remaining, blightMsg)
		self:ScheduleCallbackAt(1292328, nextRuinousBlight, function() self:RuinousBlightTimer() end)
	end
end

function mod:Fixate(unit)
	prevFixate = GetTime()

	local rename = self:GetRename(1308207)
	local msg = CL.count:format(rename, fixateCount)
	self:StopBar(msg)
	self:SecretTargetMessage(1308207, "yellow", unit, msg)
	fixateCount = fixateCount + 1
	local nextText = CL.count:format(rename, fixateCount)
	self:CDBar(1308207, {21.0, nil, 10}, nextText)
	self:PlaySound(1308207, "info")
end

function mod:CoiledGallows(castBarID, offset, unit)
	offset = offset or 0
	local now = GetTime()
	local castStart = now - offset
	if prevCoiledGallows > 0 and castStart - prevCoiledGallows < 2 then return end
	prevCoiledGallows = castStart

	local fixateMsg = CL.count:format(self:GetRename(1308207), fixateCount)
	self:StopBar(fixateMsg)

	local rename = self:GetRename(1308194)
	local msg = CL.count:format(rename, coiledGallowsCount)
	self:SecretTargetMessage(1308194, "red", unit, msg)
	if castBarID then
		local castDuration = khalithEnraged and 0.67 or 4
		local remaining = castDuration - offset
		if remaining > 0.3 then
			self:CastBar(1308194, remaining, msg)
			activeCastBarMsgs[castBarID] = msg
		end
	end
	coiledGallowsCount = coiledGallowsCount + 1
	self:PlaySound(1308194, "alarm")
end

function mod:KhalithEnrage()
	if khalithDead then return end
	khalithEnraged = true
	local msg = self:SpellName(1311115)
	self:Message("berserk", "red", msg, 1311115)
	self:PlaySound("berserk", "long")
end

function mod:ArraxBerserk()
	if arraxDead then return end
	local msg = self:SpellName(26662)
	self:Message("berserk", "red", msg, 26662)
	self:PlaySound("berserk", "long")
end
