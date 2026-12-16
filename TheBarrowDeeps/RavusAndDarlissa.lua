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
local activeCastBarMsg = nil
local passionNovaCount = 1
local outWithABangCount = 1
local primalAttractionCount = 1
local prevPassionNova = 0
local nextOutWithABangTime = 0
local nextPrimalAttractionTime = 0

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
	activeCastBarMsg = nil
	passionNovaCount = 1
	outWithABangCount = 1
	primalAttractionCount = 1
	prevPassionNova = 0

	local now = GetTime()
	nextOutWithABangTime = now + 15.65
	nextPrimalAttractionTime = now + 25.4

	local novaText = CL.count:format(self:GetRename(1293180), passionNovaCount)
	self:CDBar(1293180, {15.4, nil, 10}, novaText) -- Passion Nova

	local bangText = CL.count:format(self:GetRename(1292397), outWithABangCount)
	self:Bar(1292397, 15.65, bangText) -- Out With a Bang
	self:ScheduleCallbackAt(1292397, nextOutWithABangTime, function() self:OutWithABangTimer() end)

	local primalText = CL.count:format(self:GetRename(1292375), primalAttractionCount)
	self:Bar(1292375, 25.4, primalText) -- Primal Attraction
	self:ScheduleCallbackAt(1292375, nextPrimalAttractionTime, function() self:PrimalAttractionTimer() end)

	self:RegisterEvent("UNIT_SPELLCAST_START")
	self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	self:RegisterEvent("UNIT_SPELLCAST_STOP")
	self:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED")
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

local function clearCastEntry(castBarID)
	if not castBarID then return end
	local castStart = castCollector[castBarID]
	castCollector[castBarID] = nil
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
	end
end

function mod:UNIT_SPELLCAST_START(_, unit, castGUID, _, castBarID)
	if not castBarID or not castGUID or castCollector[castBarID] or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	if unit ~= "target" and not self:UnitWithinRange(unit, 35) then return end

	local now = GetTime()
	if activeCastStart and now - activeCastStart < 0.8 then
		castCollector[castBarID] = activeCastStart
		activeCastUnits[castBarID] = unit
		return
	end

	activeCastStart = now
	activeCastUnits = { [castBarID] = unit }
	castCollector = { [castBarID] = now }
	activeCastBarMsg = nil
	self:PassionNova()
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or not castCollector[castBarID] or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	activeCastStart = nil
	activeCastUnits = {}
	activeCastBarMsg = nil
	castCollector = {}
end

function mod:UNIT_SPELLCAST_STOP(_, _, _, _, castBarID)
	clearCastEntry(castBarID)
end

function mod:UNIT_SPELLCAST_INTERRUPTED(_, _, _, _, _, castBarID)
	clearCastEntry(castBarID)
end

function mod:PassionNova()
	local now = GetTime()
	if prevPassionNova > 0 and now - prevPassionNova < 0.8 then return end
	prevPassionNova = now

	local rename = self:GetRename(1293180)
	local msg = CL.count:format(rename, passionNovaCount)
	self:StopBar(msg)
	self:Message(1293180, "orange", msg)
	self:CastBar(1293180, 2, msg)
	activeCastBarMsg = msg
	passionNovaCount = passionNovaCount + 1
	local nextText = CL.count:format(rename, passionNovaCount)
	self:CDBar(1293180, {17.0, nil, 10}, nextText)
	self:PlaySound(1293180, "alert")
end

function mod:OutWithABangTimer()
	outWithABangCount = outWithABangCount + 1
	nextOutWithABangTime = nextOutWithABangTime + 30.4
	local remaining = nextOutWithABangTime - GetTime()
	if remaining > 0 then
		local msg = CL.count:format(self:GetRename(1292397), outWithABangCount)
		self:Bar(1292397, remaining, msg)
		self:ScheduleCallbackAt(1292397, nextOutWithABangTime, function() self:OutWithABangTimer() end)
	end
end

function mod:PrimalAttractionTimer()
	primalAttractionCount = primalAttractionCount + 1
	nextPrimalAttractionTime = nextPrimalAttractionTime + 40.15
	local remaining = nextPrimalAttractionTime - GetTime()
	if remaining > 0 then
		local msg = CL.count:format(self:GetRename(1292375), primalAttractionCount)
		self:Bar(1292375, remaining, msg)
		self:ScheduleCallbackAt(1292375, nextPrimalAttractionTime, function() self:PrimalAttractionTimer() end)
	end
end
