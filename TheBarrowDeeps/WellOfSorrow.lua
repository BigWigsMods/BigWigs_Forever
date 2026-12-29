--------------------------------------------------------------------------------
-- Module Declaration
--

local mod, CL = BigWigs:NewBoss("Well of Sorrow", 3052)
if not mod then return end
mod:RegisterEnableMob(259866) -- Well of Sorrow
mod:SetEncounterID(3483)
mod:SetAllowWin(true)

--------------------------------------------------------------------------------
-- Locals
--

local castCollector = {}
local activeCast = {
	start = nil,
	units = {},
	savedPrevPowerOverwhelming = nil,
}
local activeCastBarSpellID = nil
local pullTime = 0
local powerOverwhelmingCount = 1
local mercilessFloodCount = 1
local summonTearsCount = 1
local prevPowerOverwhelming = 0
local prevMercilessFlood = 0
local prevSummonTears = 0
local nextPowerOverwhelmingTime = 0
local nextMercilessFloodTime = 0

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "Well of Sorrow",
	["1293400_desc"] = 1293401, -- 1293400 has a broken description (<1293401>)
	["1311134_desc"] = 1293381, -- 1311134 has a broken description (0%, 0 Nature damage, 5.2 sec)
})
mod.displayName = L.bossName

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	[1311134] = {1311134, CL.cast:format(mod:SpellName(1311134)), notes = {CL.generalNote, CL.castTimerNote}, original = false}, -- Power Overwhelming
	[1293569] = {CL.raid_damage, CL.cast:format(CL.raid_damage), notes = {CL.generalNote, CL.castTimerNote}, original = {1293569, CL.cast:format(mod:SpellName(1293569))}}, -- Merciless Flood (Raid Damage)
	[1293400] = {CL.adds}, -- Summon Tears (Adds)
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1293537, soundOnApplied = "info", soundOnAppliedDose = "none", note = CL.spread, tip = CL.debuffPossibleAfterCastNote:format(mod:SpellName(1311134)), isPlayerSource = true}, -- Power Overwhelming (Spread)
})

function mod:GetOptions()
	return {
		"berserk",
		{1311134, "CASTBAR"}, -- Power Overwhelming
		{1293569, "CASTBAR"}, -- Merciless Flood (Raid Damage)
		1293400, -- Summon Tears (Adds)
	}
end

--------------------------------------------------------------------------------
-- Initialization
--

function mod:OnEncounterStart()
	castCollector = {}
	activeCast = { units = {} }
	activeCastBarSpellID = nil
	powerOverwhelmingCount = 1
	mercilessFloodCount = 1
	summonTearsCount = 1
	prevPowerOverwhelming = 0
	prevMercilessFlood = 0
	prevSummonTears = 0

	local now = GetTime()
	pullTime = now
	nextPowerOverwhelmingTime = now + 10.0
	nextMercilessFloodTime = now + 20.3

	self:Berserk(300, true)
	self:CDBar(1311134, 10.0, CL.count:format(self:GetRename(1311134), powerOverwhelmingCount)) -- Power Overwhelming
	self:CDBar(1293569, 20.3, CL.count:format(self:GetRename(1293569), mercilessFloodCount)) -- Merciless Flood
	self:CDBar(1293400, 30.0, CL.count:format(self:GetRename(1293400), summonTearsCount)) -- Summon Tears

	self:RegisterEvent("UNIT_SPELLCAST_START")
	self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	self:RegisterEvent("UNIT_SPELLCAST_STOP")
	self:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED")
	self:RegisterEvent("CHAT_MSG_MONSTER_YELL")
	self:RegisterEvent("NAME_PLATE_UNIT_ADDED")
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
		for trackedCastBarID in next, activeCast.units do
			castCollector[trackedCastBarID] = nil
		end
		activeCast = { units = {} }
		if activeCastBarSpellID then
			if not isSucceeded then
				mod:StopCastBar(activeCastBarSpellID, 2)
			end
			activeCastBarSpellID = nil
		end
	end
end

function mod:UNIT_SPELLCAST_START(_, unit, castGUID, _, castBarID)
	if not castBarID or castCollector[castBarID] or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

	local now = GetTime()
	if not castGUID then
		if activeCast.start and now - activeCast.start < 4.0 then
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

	castCollector = { [castBarID] = now }
	activeCast = { start = now, units = { [castBarID] = unit } }
	activeCastBarSpellID = nil

	if prevPowerOverwhelming > 0 and now - prevPowerOverwhelming < 29.95 then
		self:MercilessFlood()
	else
		activeCast.savedPrevPowerOverwhelming = prevPowerOverwhelming
		self:PowerOverwhelming(0)
	end
end

function mod:CHAT_MSG_MONSTER_YELL()
	local now = GetTime()
	local inPowerOverwhelmingWindow = (prevPowerOverwhelming == 0 and now - pullTime >= 9.5 and now - pullTime <= 12.5)
		or (prevPowerOverwhelming > 0 and now - prevPowerOverwhelming >= 29.5)
	if not inPowerOverwhelmingWindow then return end

	self:PowerOverwhelming(0.2)
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local castStart = activeCast.start
	local savedPrevPowerOverwhelming = activeCast.savedPrevPowerOverwhelming
	local castBarSpellID = activeCastBarSpellID
	local isActiveCast = castStart and (activeCast.units[castBarID] or castCollector[castBarID] == castStart)
	clearCastEntry(castBarID, true)
	if isActiveCast and savedPrevPowerOverwhelming then
		local now = GetTime()
		local castDuration = now - castStart
		if castDuration < 2.5 then
			-- Roll back if a delayed Merciless Flood (>= 29.95s after Power Overwhelming) finished in 2.0s
			prevPowerOverwhelming = savedPrevPowerOverwhelming
			nextPowerOverwhelmingTime = prevPowerOverwhelming + 30.0
			self:StopBar(CL.count:format(self:GetRename(1311134), powerOverwhelmingCount))
			powerOverwhelmingCount = powerOverwhelmingCount - 1
			if castBarSpellID then
				self:StopCastBar(castBarSpellID, 2)
			end
			prevMercilessFlood = castStart
			self:StopBar(CL.count:format(self:GetRename(1293569), mercilessFloodCount))
			mercilessFloodCount = mercilessFloodCount + 1
			local mercilessFloodRemaining = 22.6 - castDuration
			nextMercilessFloodTime = now + mercilessFloodRemaining
			self:CDBar(1293569, {mercilessFloodRemaining, 22.6}, CL.count:format(self:GetRename(1293569), mercilessFloodCount))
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
	local unitLevel = self:UnitLevel(unit)
	if unitLevel and unitLevel >= 61 and UnitCanAttack("player", unit) then
		local now = GetTime()
		if prevSummonTears == 0 or now - prevSummonTears > 30 then
			self:SummonTears()
		end
	end
end

function mod:PowerOverwhelming(offset)
	offset = offset or 0
	local now = GetTime()
	if prevPowerOverwhelming > 0 and now - prevPowerOverwhelming < 20 then return end
	prevPowerOverwhelming = now - offset

	local powerOverwhelmingText = CL.count:format(self:GetRename(1311134), powerOverwhelmingCount)
	self:StopBar(powerOverwhelmingText)
	self:Message(1311134, "red", powerOverwhelmingText)
	local remaining = 3 - offset
	if remaining > 0.3 then
		self:CastBar(1311134, remaining, 2)
		activeCastBarSpellID = 1311134
	end
	powerOverwhelmingCount = powerOverwhelmingCount + 1
	local powerOverwhelmingRemaining = 30.0 - offset
	nextPowerOverwhelmingTime = now + powerOverwhelmingRemaining
	self:CDBar(1311134, powerOverwhelmingRemaining, CL.count:format(self:GetRename(1311134), powerOverwhelmingCount))
	local minMercilessFloodRemaining = 3.0 - offset
	if minMercilessFloodRemaining > 0 and nextMercilessFloodTime - now < minMercilessFloodRemaining then
		nextMercilessFloodTime = now + minMercilessFloodRemaining
		local maxTime = mercilessFloodCount == 1 and 20.3 or 22.6
		self:CDBar(1293569, {minMercilessFloodRemaining, maxTime}, CL.count:format(self:GetRename(1293569), mercilessFloodCount))
	end
	self:PlaySound(1311134, "warning")
end

function mod:MercilessFlood() -- Raid Damage
	local now = GetTime()
	if prevMercilessFlood > 0 and now - prevMercilessFlood < 18 then return end
	prevMercilessFlood = now

	local mercilessFloodText = CL.count:format(self:GetRename(1293569), mercilessFloodCount)
	self:StopBar(mercilessFloodText)
	self:Message(1293569, "orange", mercilessFloodText)
	self:CastBar(1293569, 2, 2)
	activeCastBarSpellID = 1293569
	mercilessFloodCount = mercilessFloodCount + 1
	nextMercilessFloodTime = now + 22.6
	self:CDBar(1293569, 22.6, CL.count:format(self:GetRename(1293569), mercilessFloodCount))
	if nextPowerOverwhelmingTime - now < 2.0 then
		nextPowerOverwhelmingTime = now + 2.0
		local maxTime = powerOverwhelmingCount == 1 and 10.0 or 30.0
		self:CDBar(1311134, {2.0, maxTime}, CL.count:format(self:GetRename(1311134), powerOverwhelmingCount))
	end
	self:PlaySound(1293569, "alert")
end

function mod:SummonTears() -- Adds
	prevSummonTears = GetTime()

	local summonTearsText = CL.count:format(self:GetRename(1293400), summonTearsCount)
	self:StopBar(summonTearsText)
	self:Message(1293400, "yellow", summonTearsText)
	summonTearsCount = summonTearsCount + 1
	self:CDBar(1293400, 39.3, CL.count:format(self:GetRename(1293400), summonTearsCount))
	self:PlaySound(1293400, "long")
end
