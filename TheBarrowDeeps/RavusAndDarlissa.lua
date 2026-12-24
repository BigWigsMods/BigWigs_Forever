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
local activeCast = {
	start = nil,
	units = {},
}
local isPassionNovaCastBarActive = false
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
	[1293180] = {1293180, CL.cast:format(mod:SpellName(1293180)), notes = {CL.generalNote, CL.castTimerNote}, original = false}, -- Passion Nova
	[1292397] = {CL.bombs}, -- Out With a Bang (Bombs)
	[1292375] = {CL.mind_control}, -- Primal Attraction (Mind Control)
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1292397, 1292407, soundOnApplied = "warning", note = CL.bomb}, -- Out With a Bang (Bomb)
	{1292412, soundOnApplied = "underyou", tip = CL.debuffUnderYouNote}, -- Wicked Discharge
	{1292375, 1292376, soundOnApplied = "alarm", note = CL.mind_control, mechanic = "charmed"}, -- Primal Attraction (Mind Control), 1292375 first because 1292376 has no description
})

function mod:GetOptions()
	return {
		{1293180, "CASTBAR"}, -- Passion Nova
		1292397, -- Out With a Bang (Bombs)
		1292375, -- Primal Attraction (Mind Control)
	}
end

--------------------------------------------------------------------------------
-- Initialization
--

function mod:OnEncounterStart()
	castCollector = {}
	activeCast = { units = {} }
	isPassionNovaCastBarActive = false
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

	self:CDBar(1292375, 25.0, CL.count:format(self:GetRename(1292375), primalAttractionCount)) -- Primal Attraction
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
	for trackedCastBarID, unit in next, activeCast.units do
		if mod:UnitCastBarID(unit) == trackedCastBarID then
			return unit
		end
		activeCast.units[trackedCastBarID] = nil
		castCollector[trackedCastBarID] = nil
	end
	activeCast = { units = {} }
	return nil
end

local function clearCastEntry(castBarID, isSucceeded)
	if not castBarID then return end
	local castStart = castCollector[castBarID]
	local wasActiveUnit = activeCast.units[castBarID]
	castCollector[castBarID] = nil
	activeCast.units[castBarID] = nil
	if wasActiveUnit or (castStart and activeCast.start == castStart) then
		if not isSucceeded and getActiveCastUnit() then
			return
		end
		if isPassionNovaCastBarActive then
			if not isSucceeded then
				mod:StopCastBar(1293180, 2)
			end
			isPassionNovaCastBarActive = false
		end
		activeCast = { units = {} }
		castCollector = {}
	end
end

function mod:UNIT_SPELLCAST_START(_, unit, castGUID, _, castBarID)
	if not castBarID or castCollector[castBarID] or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	if not self:UnitWithinRange(unit, 30) then return end

	local now = GetTime()
	if not castGUID then
		if activeCast.start and now - activeCast.start < 2.5 then
			castCollector[castBarID] = activeCast.start
			activeCast.units[castBarID] = unit
		end
		return
	end

	if activeCast.start and now - activeCast.start < 0.8 then
		castCollector[castBarID] = activeCast.start
		activeCast.units[castBarID] = unit
		return
	end

	activeCast = { start = now, units = { [castBarID] = unit } }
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

	self:PrimalAttraction(0.1, false)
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
		if isPassionNovaCastBarActive then
			self:StopCastBar(1293180, 2)
		end
		self:Message(1293180, "orange", CL.count:format(self:GetRename(1293180), passionNovaCount - 1))
		self:CastBar(1293180, 2, 2)
		isPassionNovaCastBarActive = true
		self:PlaySound(1293180, "alert")
	end
end

function mod:OutWithABangTimer() -- Bombs
	outWithABangCount = outWithABangCount + 1
	nextOutWithABangTime = nextOutWithABangTime + 30.41
	local remaining = nextOutWithABangTime - GetTime()
	if remaining > 0 then
		self:Bar(1292397, remaining, CL.count:format(self:GetRename(1292397), outWithABangCount))
		self:ScheduleCallbackAt(1292397, nextOutWithABangTime, function() self:OutWithABangTimer() end)
	end
end

function mod:PrimalAttraction(offset, isFallback) -- Mind Control
	offset = offset or 0
	local now = GetTime()
	if prevPrimalAttraction > 0 and now - prevPrimalAttraction < 35 then return end
	prevPrimalAttraction = now - offset
	self:CancelCallback(1292375)

	if not isFallback and primalAttractionCount == 1 and outWithABangCount == 2 then
		nextOutWithABangTime = prevPrimalAttraction + 20.67
		local remaining = nextOutWithABangTime - now
		if remaining > 0 then
			local outWithABangText = CL.count:format(self:GetRename(1292397), outWithABangCount)
			self:StopBar(outWithABangText)
			self:Bar(1292397, {remaining, 30.41}, outWithABangText)
			self:ScheduleCallbackAt(1292397, nextOutWithABangTime, function() self:OutWithABangTimer() end)
		end
	end

	self:StopBar(CL.count:format(self:GetRename(1292375), primalAttractionCount))
	primalAttractionCount = primalAttractionCount + 1
	nextPrimalAttractionTime = prevPrimalAttraction + 40.15
	self:CDBar(1292375, 40.0 - offset, CL.count:format(self:GetRename(1292375), primalAttractionCount))
	self:ScheduleCallbackAt(1292375, nextPrimalAttractionTime + 2.5, function() self:PrimalAttractionFallback() end)
end

function mod:PrimalAttractionFallback() -- Mind Control
	local now = GetTime()
	local elapsed = now - nextPrimalAttractionTime
	self:PrimalAttraction(elapsed, true)
end
