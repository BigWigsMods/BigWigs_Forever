--------------------------------------------------------------------------------
-- Module Declaration
--

local mod, CL = BigWigs:NewBoss("Time-Lost Battalion", 2981)
if not mod then return end
mod:RegisterEnableMob(250081, 250080, 261790) -- Vaelorian, Basaltus, Astraea
mod:SetEncounterID(3339)
mod:SetAllowWin(true)

--------------------------------------------------------------------------------
-- Locals
--

local ADDS_WAVE_CALLBACK_ID = 1
local BASALTUS_CAST_CALLBACK_ID = 2
local METAMORPHOSIS_CHECK_CALLBACK_ID = 3

local castCollector = {}
local castSpellIDs = {}
local prismaticAegisCastBarIDs = {}
local activeCast = {
	start = nil,
	units = {},
	spellID = nil,
	powerType = nil,
}
local pendingFelKindlingRollback = {
	isActive = false,
	prevFelKindling = 0,
	felKindlingCount = 1,
}
local activeCastBarSpellID = nil
local activeBoss = "vaelorian"
local encounterStartTime = 0
local addsCount = 1
local felKindlingCount = 1
local metamorphosisCount = 1
local boulderTossCount = 1
local avalancheWaveCount = 1
local prismaticAegisCount = 1
local prevFelKindling = 0
local prevMetamorphosis = 0
local prevBoulderToss = 0
local prevAvalancheWave = 0
local prevPrismaticAegis = 0

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "Time-Lost Battalion",
})
mod.displayName = L.bossName

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	["adds"] = {CL.adds, original = false, notes = {CL.adds}}, -- Adds
	[1290729] = {CL.dispels, CL.cast:format(CL.dispels), notes = {CL.generalNote, CL.castTimerNote}, original = {1290729, CL.cast:format(mod:SpellName(1290729))}}, -- Fel Kindling (Dispels)
	[1291019] = {1291019, CL.cast:format(mod:SpellName(1291019)), notes = {CL.generalNote, CL.castTimerNote}, original = false}, -- Metamorphosis
	[1291080] = {1291080, CL.cast:format(mod:SpellName(1291080)), notes = {CL.generalNote, CL.castTimerNote}, original = false}, -- Boulder Toss
	[1291107] = {CL.knockback, CL.cast:format(CL.knockback), notes = {CL.generalNote, CL.castTimerNote}, original = {1291107, CL.cast:format(mod:SpellName(1291107))}}, -- Avalanche Wave (Knockback)
	[1291148] = {CL.shield}, -- Prismatic Aegis (Shield)
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1290729, soundOnApplied = "alert", dispel = "magic", tip = CL.debuffPossibleAfterCastNote:format(mod:SpellName(1290729))}, -- Fel Kindling
	{1290793, soundOnApplied = "warning", note = CL.tank_debuff}, -- Chaos Brand (Tank Debuff)
	{1313148, soundOnApplied = "underyou", note = CL.pools, tip = CL.debuffUnderYouNote}, -- Fel Fire (Pools)
	{1313152, soundOnApplied = "alert", dispel = "curse"}, -- Curse of the Mountain
	{1313153, soundOnApplied = "alert", dispel = "curse", mechanic = "rooted", tip = CL.postDebuffNote:format(mod:SpellName(1313152))}, -- Curse of the Mountain
	{1291147, soundOnApplied = "warning", soundOnAppliedDose = "warning", note = CL.tank_debuff}, -- Phasic Rend (Tank Debuff)
	{1313330, soundOnApplied = "alert", soundOnAppliedDose = "alert", dispel = "magic"}, -- Arcane Bloom
	{1291383, soundOnApplied = "underyou", note = CL.pools, tip = CL.debuffUnderYouNote}, -- Arcane Bloom (Pools)
	{1294208, soundOnApplied = "info", dispel = "poison", mechanic = "snared", tip = CL.debuffHitByCastNote:format(mod:SpellName(1294189))}, -- Slow Poison
})

function mod:GetOptions()
	return {
		"adds",
		{1290729, "CASTBAR"}, -- Fel Kindling (Dispels)
		{1291019, "CASTBAR"}, -- Metamorphosis
		{1291080, "CASTBAR"}, -- Boulder Toss
		{1291107, "CASTBAR"}, -- Avalanche Wave (Knockback)
		1291148, -- Prismatic Aegis (Shield)
	}
end

--------------------------------------------------------------------------------
-- Initialization
--

function mod:OnEncounterStart()
	castCollector = {}
	castSpellIDs = {}
	prismaticAegisCastBarIDs = {}
	activeCast = {
		start = nil,
		units = {},
		spellID = nil,
		powerType = nil,
	}
	pendingFelKindlingRollback = {
		isActive = false,
		prevFelKindling = 0,
		felKindlingCount = 1,
	}
	activeCastBarSpellID = nil
	activeBoss = "vaelorian"
	encounterStartTime = GetTime()
	addsCount = 1
	felKindlingCount = 1
	metamorphosisCount = 1
	boulderTossCount = 1
	avalancheWaveCount = 1
	prismaticAegisCount = 1
	prevFelKindling = 0
	prevMetamorphosis = 0
	prevBoulderToss = 0
	prevAvalancheWave = 0
	prevPrismaticAegis = 0

	self:Bar("adds", 20, CL.count:format(self:GetRename("adds", 1), addsCount), 1289449)
	self:CDBar(1290729, {10.0, nil, 15}, CL.count:format(self:GetRename(1290729), felKindlingCount)) -- Fel Kindling
	self:CDBar(1291019, {29.5, nil, 10}, CL.count:format(self:GetRename(1291019), metamorphosisCount)) -- Metamorphosis

	self:ScheduleCallback(ADDS_WAVE_CALLBACK_ID, 20, function() self:AddsWave() end)

	self:RegisterEvent("UNIT_SPELLCAST_START")
	self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	self:RegisterEvent("UNIT_SPELLCAST_STOP")
	self:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED")
	self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_START")
	self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_STOP")
	self:RegisterEvent("UNIT_FLAGS")
end

--------------------------------------------------------------------------------
-- Event Handlers
--

local function getActiveCastUnit()
	for trackedCastBarID, unit in next, activeCast.units do
		local currentCastBarID = mod:UnitCastBarID(unit)
		if currentCastBarID == trackedCastBarID then
			return unit
		else
			activeCast.units[trackedCastBarID] = nil
			castCollector[trackedCastBarID] = nil
			castSpellIDs[trackedCastBarID] = nil
		end
	end
end

local function clearCastEntry(castBarID)
	if not castBarID then return end
	local castStart = castCollector[castBarID]
	castCollector[castBarID] = nil
	castSpellIDs[castBarID] = nil
	activeCast.units[castBarID] = nil
	if castStart and activeCast.start == castStart then
		if getActiveCastUnit() then return end
		mod:CancelCallback(BASALTUS_CAST_CALLBACK_ID)
		mod:CancelCallback(METAMORPHOSIS_CHECK_CALLBACK_ID)
		castCollector = {}
		castSpellIDs = {}
		activeCast = {
			start = nil,
			units = {},
			spellID = nil,
			powerType = nil,
		}
		pendingFelKindlingRollback = {
			isActive = false,
			prevFelKindling = 0,
			felKindlingCount = 1,
		}
		if activeCastBarSpellID then
			mod:StopCastBar(activeCastBarSpellID, 2)
			activeCastBarSpellID = nil
		end
	end
end

local function stopVaelorianBars()
	mod:StopBar(CL.count:format(mod:GetRename(1290729), felKindlingCount))
	mod:StopBar(CL.count:format(mod:GetRename(1291019), metamorphosisCount))
end

local function stopBasaltusBars()
	mod:StopBar(CL.count:format(mod:GetRename(1291080), boulderTossCount))
	mod:StopBar(CL.count:format(mod:GetRename(1291107), avalancheWaveCount))
end

local function stopAstraeaBars()
	prismaticAegisCastBarIDs = {}
	mod:StopBar(CL.count:format(mod:GetRename(1291148), prismaticAegisCount))
end

function mod:UNIT_FLAGS(_, unit)
	if self:UnitLevel(unit) ~= -1 or UnitCanAttack("player", unit) then return end
	if UnitPowerType(unit) == 0 then -- Vaelorian (Mana)
		stopVaelorianBars()
	elseif activeBoss == "basaltus" then
		stopBasaltusBars()
	elseif activeBoss == "astraea" then
		stopAstraeaBars()
	end
end

function mod:UNIT_SPELLCAST_START(_, unit, castGUID, _, castBarID)
	if not castBarID or castCollector[castBarID] or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

	local powerType = UnitPowerType(unit)
	local now = GetTime()
	if not castGUID then
		if activeCast.start and activeCast.powerType == powerType and now - activeCast.start < 4.5 then
			castCollector[castBarID] = activeCast.start
			castSpellIDs[castBarID] = activeCast.spellID
			activeCast.units[castBarID] = unit
		end
		return
	end

	if activeCast.start and activeCast.powerType == powerType then
		if now - activeCast.start < 0.8 then
			castCollector[castBarID] = activeCast.start
			castSpellIDs[castBarID] = activeCast.spellID
			activeCast.units[castBarID] = unit
			return
		elseif activeCast.spellID and ((prevMetamorphosis > 0 and now - prevMetamorphosis < 2.9)
			or (prevAvalancheWave > 0 and now - prevAvalancheWave < 3.9)
			or (prevBoulderToss > 0 and now - prevBoulderToss < 1.9)
			or (prevFelKindling > 0 and now - prevFelKindling < 1.4)) then
			return
		end
	end

	self:CancelCallback(BASALTUS_CAST_CALLBACK_ID)
	self:CancelCallback(METAMORPHOSIS_CHECK_CALLBACK_ID)
	castCollector = { [castBarID] = now }
	castSpellIDs = {}
	activeCast = {
		start = now,
		units = { [castBarID] = unit },
		spellID = nil,
		powerType = powerType,
	}
	pendingFelKindlingRollback = {
		isActive = false,
		prevFelKindling = 0,
		felKindlingCount = 1,
	}
	activeCastBarSpellID = nil

	if powerType == 0 then -- Vaelorian (Mana)
		local canCastFelKindling = (prevFelKindling == 0 or now - prevFelKindling >= 40) and (prevMetamorphosis == 0 or now - prevMetamorphosis >= 32.5)
		local canCastMetamorphosis = (prevMetamorphosis == 0 and now - encounterStartTime >= 28) or (prevMetamorphosis > 0 and now - prevMetamorphosis >= 52)
		if canCastFelKindling and not canCastMetamorphosis then
			castSpellIDs[castBarID] = 1290729
			activeCast.spellID = 1290729
			self:FelKindling(0)
		elseif canCastMetamorphosis and not canCastFelKindling then
			castSpellIDs[castBarID] = 1291019
			activeCast.spellID = 1291019
			self:Metamorphosis(0)
		elseif activeBoss ~= "vaelorian" and canCastFelKindling and canCastMetamorphosis then
			castSpellIDs[castBarID] = 1290729
			activeCast.spellID = 1290729
			pendingFelKindlingRollback = {
				isActive = true,
				prevFelKindling = prevFelKindling,
				felKindlingCount = felKindlingCount,
			}
			self:FelKindling(0)
			self:ScheduleCallback(METAMORPHOSIS_CHECK_CALLBACK_ID, 1.7, function() self:CheckMetamorphosisCast() end)
		else
			self:ScheduleCallback(METAMORPHOSIS_CHECK_CALLBACK_ID, 1.7, function() self:CheckMetamorphosisCast() end)
		end
	elseif powerType == 1 then -- Basaltus (Rage)
		local canCastBoulderToss = prevBoulderToss == 0 or now - prevBoulderToss >= 14.5
		local canCastAvalancheWave = prevAvalancheWave == 0 or now - prevAvalancheWave >= 24.5
		if canCastBoulderToss and not canCastAvalancheWave then
			castSpellIDs[castBarID] = 1291080
			activeCast.spellID = 1291080
			self:BoulderToss(0)
		elseif canCastAvalancheWave and not canCastBoulderToss then
			castSpellIDs[castBarID] = 1291107
			activeCast.spellID = 1291107
			self:AvalancheWave(0)
		else
			self:ScheduleCallback(BASALTUS_CAST_CALLBACK_ID, 0.15, function() self:CheckBasaltusCast() end)
		end
	end
end

function mod:CheckBasaltusCast()
	if not activeCast.start or activeCast.spellID then return end
	local activeUnit = getActiveCastUnit()
	if not activeUnit then
		castCollector = {}
		castSpellIDs = {}
		activeCast = {
			start = nil,
			units = {},
			spellID = nil,
			powerType = nil,
		}
		return
	end
	local elapsed = GetTime() - activeCast.start
	if not UnitExists(activeUnit .. "target") then
		activeCast.spellID = 1291080
		for trackedCastBarID in next, activeCast.units do
			castSpellIDs[trackedCastBarID] = 1291080
		end
		self:BoulderToss(elapsed)
	else
		activeCast.spellID = 1291107
		for trackedCastBarID in next, activeCast.units do
			castSpellIDs[trackedCastBarID] = 1291107
		end
		self:AvalancheWave(elapsed)
	end
end

function mod:CheckMetamorphosisCast()
	if not activeCast.start or (activeCast.spellID and not pendingFelKindlingRollback.isActive) then return end
	if not getActiveCastUnit() then
		castCollector = {}
		castSpellIDs = {}
		activeCast = {
			start = nil,
			units = {},
			spellID = nil,
			powerType = nil,
		}
		pendingFelKindlingRollback = {
			isActive = false,
			prevFelKindling = 0,
			felKindlingCount = 1,
		}
		return
	end
	if pendingFelKindlingRollback.isActive then
		if activeCastBarSpellID == 1290729 then
			self:StopCastBar(1290729, 2)
			activeCastBarSpellID = nil
		end
		self:StopBar(CL.count:format(self:GetRename(1290729), felKindlingCount))
		prevFelKindling = pendingFelKindlingRollback.prevFelKindling
		felKindlingCount = pendingFelKindlingRollback.felKindlingCount
		pendingFelKindlingRollback = {
			isActive = false,
			prevFelKindling = 0,
			felKindlingCount = 1,
		}
	end
	activeCast.spellID = 1291019
	for trackedCastBarID in next, activeCast.units do
		castSpellIDs[trackedCastBarID] = 1291019
	end
	local elapsed = GetTime() - activeCast.start
	self:Metamorphosis(elapsed)
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local castStart = castCollector[castBarID]
	local classifiedSpellID = castSpellIDs[castBarID]
	if activeCast.units[castBarID] or (castStart and activeCast.start == castStart) then
		self:CancelCallback(BASALTUS_CAST_CALLBACK_ID)
		self:CancelCallback(METAMORPHOSIS_CHECK_CALLBACK_ID)
		castCollector = {}
		castSpellIDs = {}
		activeCast = {
			start = nil,
			units = {},
			spellID = nil,
			powerType = nil,
		}
		pendingFelKindlingRollback = {
			isActive = false,
			prevFelKindling = 0,
			felKindlingCount = 1,
		}
		activeCastBarSpellID = nil
	else
		castCollector[castBarID] = nil
		castSpellIDs[castBarID] = nil
		activeCast.units[castBarID] = nil
	end

	if castStart and not classifiedSpellID then
		local castDuration = GetTime() - castStart
		if castDuration >= 3.5 then
			self:AvalancheWave(castDuration)
		elseif castDuration >= 2.5 then
			self:Metamorphosis(castDuration)
		elseif castDuration >= 1.75 then
			self:BoulderToss(castDuration)
		elseif castDuration >= 1.2 then
			self:FelKindling(castDuration)
		end
	end
end

function mod:UNIT_SPELLCAST_STOP(_, _, _, _, castBarID)
	clearCastEntry(castBarID)
end

function mod:UNIT_SPELLCAST_INTERRUPTED(_, _, _, _, _, castBarID)
	clearCastEntry(castBarID)
end

function mod:UNIT_SPELLCAST_CHANNEL_START(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local now = GetTime()
	if not (prevFelKindling > 0 and now - prevFelKindling < 15) then
		if prevPrismaticAegis == 0 or now - prevPrismaticAegis >= 20 then
			prismaticAegisCastBarIDs = {}
		end
		prismaticAegisCastBarIDs[castBarID] = true
	end
	self:PrismaticAegis()
end

function mod:UNIT_SPELLCAST_CHANNEL_STOP(_, _, _, _, _, castBarID)
	if not castBarID or not prismaticAegisCastBarIDs[castBarID] then return end
	local now = GetTime()
	if now - prevPrismaticAegis < 0.5 then return end
	prismaticAegisCastBarIDs = {}
	if activeBoss == "astraea" then
		self:CDBar(1291148, {30.0, nil, 15}, CL.count:format(self:GetRename(1291148), prismaticAegisCount))
	end
end

function mod:AddsWave()
	local addsText = CL.count:format(self:GetRename("adds", 1), addsCount)
	self:StopBar(addsText)
	self:Message("adds", "yellow", addsText, 1289449)
	addsCount = addsCount + 1
	self:Bar("adds", 60, CL.count:format(self:GetRename("adds", 1), addsCount), 1289449)
	self:ScheduleCallback(ADDS_WAVE_CALLBACK_ID, 60, function() self:AddsWave() end)
	self:PlaySound("adds", "info")
end

function mod:FelKindling(elapsed) -- Dispels
	elapsed = elapsed or 0
	local now = GetTime()
	if prevFelKindling > 0 and now - prevFelKindling < 8 then return end
	prevFelKindling = now - elapsed
	activeBoss = "vaelorian"
	stopBasaltusBars()
	stopAstraeaBars()

	local felKindlingText = CL.count:format(self:GetRename(1290729), felKindlingCount)
	self:StopBar(felKindlingText)
	self:Message(1290729, "yellow", felKindlingText)
	local remainingCastSeconds = 1.5 - elapsed
	if remainingCastSeconds > 0.3 then
		self:CastBar(1290729, remainingCastSeconds, 2)
		activeCastBarSpellID = 1290729
	end
	felKindlingCount = felKindlingCount + 1
	self:CDBar(1290729, {41.3 - elapsed, nil, 15}, CL.count:format(self:GetRename(1290729), felKindlingCount))
	self:PlaySound(1290729, "alert")
end

function mod:Metamorphosis(elapsed)
	elapsed = elapsed or 0
	local now = GetTime()
	if prevMetamorphosis > 0 and now - prevMetamorphosis < 15 then return end
	prevMetamorphosis = now - elapsed
	activeBoss = "vaelorian"
	stopBasaltusBars()
	stopAstraeaBars()

	local metamorphosisText = CL.count:format(self:GetRename(1291019), metamorphosisCount)
	self:StopBar(metamorphosisText)
	self:Message(1291019, "red", metamorphosisText)
	local remainingCastSeconds = 3 - elapsed
	if remainingCastSeconds > 0.3 then
		self:CastBar(1291019, remainingCastSeconds, 2)
		activeCastBarSpellID = 1291019
	end
	metamorphosisCount = metamorphosisCount + 1
	self:CDBar(1291019, {53.4 - elapsed, nil, 10}, CL.count:format(self:GetRename(1291019), metamorphosisCount))
	self:CDBar(1290729, {33.1 - elapsed, nil, 12}, CL.count:format(self:GetRename(1290729), felKindlingCount))
	self:PlaySound(1291019, "long")
end

function mod:BoulderToss(elapsed)
	elapsed = elapsed or 0
	local now = GetTime()
	if prevBoulderToss > 0 and now - prevBoulderToss < 8 then return end
	prevBoulderToss = now - elapsed
	activeBoss = "basaltus"
	stopVaelorianBars()
	stopAstraeaBars()

	local boulderTossText = CL.count:format(self:GetRename(1291080), boulderTossCount)
	self:StopBar(boulderTossText)
	self:Message(1291080, "orange", boulderTossText)
	local remainingCastSeconds = 2 - elapsed
	if remainingCastSeconds > 0.3 then
		self:CastBar(1291080, remainingCastSeconds, 2)
		activeCastBarSpellID = 1291080
	end
	boulderTossCount = boulderTossCount + 1
	self:CDBar(1291080, {15.0 - elapsed, nil, 15}, CL.count:format(self:GetRename(1291080), boulderTossCount))
	self:PlaySound(1291080, "alert")
end

function mod:AvalancheWave(elapsed) -- Knockback
	elapsed = elapsed or 0
	local now = GetTime()
	if prevAvalancheWave > 0 and now - prevAvalancheWave < 15 then return end
	prevAvalancheWave = now - elapsed
	activeBoss = "basaltus"
	stopVaelorianBars()
	stopAstraeaBars()

	local avalancheWaveText = CL.count:format(self:GetRename(1291107), avalancheWaveCount)
	self:StopBar(avalancheWaveText)
	self:Message(1291107, "red", avalancheWaveText)
	local remainingCastSeconds = 4 - elapsed
	if remainingCastSeconds > 0.3 then
		self:CastBar(1291107, remainingCastSeconds, 2)
		activeCastBarSpellID = 1291107
	end
	avalancheWaveCount = avalancheWaveCount + 1
	self:CDBar(1291107, {25.1 - elapsed, nil, 15}, CL.count:format(self:GetRename(1291107), avalancheWaveCount))
	self:PlaySound(1291107, "warning")
end

function mod:PrismaticAegis() -- Shield
	local now = GetTime()
	if prevPrismaticAegis > 0 and now - prevPrismaticAegis < 20 then return end
	prevPrismaticAegis = now
	if not (prevFelKindling > 0 and now - prevFelKindling < 15) then
		activeBoss = "astraea"
		stopVaelorianBars()
		stopBasaltusBars()
	end

	local prismaticAegisText = CL.count:format(self:GetRename(1291148), prismaticAegisCount)
	self:StopBar(prismaticAegisText)
	self:Message(1291148, "cyan", prismaticAegisText)
	prismaticAegisCount = prismaticAegisCount + 1
	self:PlaySound(1291148, "info")
end
