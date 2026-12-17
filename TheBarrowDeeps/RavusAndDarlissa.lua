--------------------------------------------------------------------------------
-- Module Declaration
--

local mod, CL = BigWigs:NewBoss("Ravus and Darlissa", 3052)
if not mod then return end
mod:RegisterEnableMob(259905, 259906) -- Ravus, Darlissa
mod:SetEncounterID(3485)
mod:SetAllowWin(true)
mod:SetUsesRangeChecks(true)

--------------------------------------------------------------------------------
-- Locals
--

local castCollector = {}
local activeCastUnits = {}
local activeCastStart = nil
local activeCastBarText = nil
local passionNovaCount = 1
local outWithABangCount = 1
local primalAttractionCount = 1
local prevPassionNovaWave = 0
local prevPassionNovaAlert = 0
local prevPrimalAttraction = 0
local nextOutWithABangTime = 0
local nextPrimalAttractionTime = 0
local pullTime = 0

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "Ravus and Darlissa",
})
mod.displayName = L.bossName

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	[1293180] = {1293180}, -- Passion Nova
	[1292397] = {CL.bombs}, -- Out With a Bang (Bombs)
	[1292375] = {CL.pull_in}, -- Primal Attraction (Pull In)
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1292397, 1292407, soundOnApplied = "warning", note = CL.bomb}, -- Out With a Bang
	{1292412, soundOnApplied = "underyou", tip = CL.debuffUnderYouNote}, -- Wicked Discharge
	{1292375, 1292376, soundOnApplied = "alarm", note = CL.pull_in}, -- Primal Attraction (1292375 first, 1292376 has no description)
})

function mod:GetOptions()
	return {
		{1293180, "CASTBAR"}, -- Passion Nova
		1292397, -- Out With a Bang
		1292375, -- Primal Attraction
	}
end

--------------------------------------------------------------------------------
-- Initialization
--

function mod:OnEncounterStart()
	castCollector = {}
	activeCastUnits = {}
	activeCastStart = nil
	activeCastBarText = nil
	passionNovaCount = 1
	outWithABangCount = 1
	primalAttractionCount = 1
	prevPassionNovaWave = 0
	prevPassionNovaAlert = 0
	prevPrimalAttraction = 0

	local now = GetTime()
	pullTime = now
	nextOutWithABangTime = now + 15.65
	nextPrimalAttractionTime = now + 25.4

	self:CDBar(1293180, {15.4, nil, 7}, CL.count:format(self:GetRename(1293180), passionNovaCount)) -- Passion Nova

	self:Bar(1292397, 15.65, CL.count:format(self:GetRename(1292397), outWithABangCount)) -- Out With a Bang
	self:ScheduleCallbackAt(1292397, nextOutWithABangTime, function() self:OutWithABangTimer() end)

	self:CDBar(1292375, 25.2, CL.count:format(self:GetRename(1292375), primalAttractionCount)) -- Primal Attraction
	self:ScheduleCallbackAt(1292375, nextPrimalAttractionTime + 2.5, function() self:PrimalAttractionFallback() end)

	self:RegisterEvent("UNIT_SPELLCAST_START")
	self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	self:RegisterEvent("UNIT_SPELLCAST_STOP")
	self:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED")
	self:RegisterEvent("CHAT_MSG_MONSTER_YELL")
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
	end
	activeCastStart = nil
	activeCastUnits = {}
	return nil
end

local function clearCastEntry(castBarID, isSucceeded)
	if not castBarID then return end
	local castStart = castCollector[castBarID]
	local wasActiveUnit = activeCastUnits[castBarID]
	castCollector[castBarID] = nil
	activeCastUnits[castBarID] = nil
	if wasActiveUnit or (castStart and activeCastStart == castStart) then
		if not isSucceeded and getActiveCastUnit() then
			return
		end
		if activeCastBarText then
			if not isSucceeded then
				mod:StopCastBar(activeCastBarText)
			end
			activeCastBarText = nil
		end
		activeCastStart = nil
		activeCastUnits = {}
		castCollector = {}
	end
end

function mod:UNIT_SPELLCAST_START(_, unit, castGUID, _, castBarID)
	if not castBarID or castCollector[castBarID] or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	if not self:UnitWithinRange(unit, 30) then return end

	local now = GetTime()
	if not castGUID then
		if activeCastStart and now - activeCastStart < 2.5 then
			castCollector[castBarID] = activeCastStart
			activeCastUnits[castBarID] = unit
		end
		return
	end

	if activeCastStart and now - activeCastStart < 0.8 then
		castCollector[castBarID] = activeCastStart
		activeCastUnits[castBarID] = unit
		return
	end

	activeCastStart = now
	activeCastUnits = { [castBarID] = unit }
	castCollector = { [castBarID] = now }
	self:PassionNova()
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or not castCollector[castBarID] or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	clearCastEntry(castBarID, true)
end

function mod:UNIT_SPELLCAST_STOP(_, _, _, _, castBarID)
	clearCastEntry(castBarID)
end

function mod:UNIT_SPELLCAST_INTERRUPTED(_, _, _, _, _, castBarID)
	clearCastEntry(castBarID)
end

function mod:CHAT_MSG_MONSTER_YELL()
	local now = GetTime()
	local inPrimalAttractionWindow = (prevPrimalAttraction == 0 and now - pullTime >= 24.8)
		or (prevPrimalAttraction > 0 and now - prevPrimalAttraction >= 39.5)
	if not inPrimalAttractionWindow then return end

	self:PrimalAttraction(0.1)
end

function mod:PassionNova()
	local now = GetTime()
	if prevPassionNovaWave == 0 or now - prevPassionNovaWave >= 10 then
		prevPassionNovaWave = now
		self:StopBar(CL.count:format(self:GetRename(1293180), passionNovaCount))
		passionNovaCount = passionNovaCount + 1
		self:CDBar(1293180, {17.0, nil, 8}, CL.count:format(self:GetRename(1293180), passionNovaCount))
	end
	if prevPassionNovaAlert == 0 or now - prevPassionNovaAlert >= 0.8 then
		prevPassionNovaAlert = now
		local passionNovaText = CL.count:format(self:GetRename(1293180), passionNovaCount - 1)
		if activeCastBarText then
			self:StopCastBar(activeCastBarText)
		end
		self:Message(1293180, "orange", passionNovaText)
		self:CastBar(1293180, 2, passionNovaText)
		activeCastBarText = passionNovaText
		self:PlaySound(1293180, "alert")
	end
end

function mod:OutWithABangTimer()
	outWithABangCount = outWithABangCount + 1
	nextOutWithABangTime = nextOutWithABangTime + 30.4
	local remaining = nextOutWithABangTime - GetTime()
	if remaining > 0 then
		self:Bar(1292397, remaining, CL.count:format(self:GetRename(1292397), outWithABangCount))
		self:ScheduleCallbackAt(1292397, nextOutWithABangTime, function() self:OutWithABangTimer() end)
	end
end

function mod:PrimalAttraction(offset)
	offset = offset or 0
	local now = GetTime()
	if prevPrimalAttraction > 0 and now - prevPrimalAttraction < 35 then return end
	prevPrimalAttraction = now - offset
	self:CancelCallback(1292375)

	self:StopBar(CL.count:format(self:GetRename(1292375), primalAttractionCount))
	primalAttractionCount = primalAttractionCount + 1
	nextPrimalAttractionTime = prevPrimalAttraction + 40.15
	self:CDBar(1292375, 40.0 - offset, CL.count:format(self:GetRename(1292375), primalAttractionCount))
	self:ScheduleCallbackAt(1292375, nextPrimalAttractionTime + 2.5, function() self:PrimalAttractionFallback() end)
end

function mod:PrimalAttractionFallback()
	local now = GetTime()
	local elapsed = now - nextPrimalAttractionTime
	self:PrimalAttraction(elapsed)
end
