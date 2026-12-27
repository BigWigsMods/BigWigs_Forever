--------------------------------------------------------------------------------
-- Module Declaration
--

local mod, CL = BigWigs:NewBoss("Elder Tangleclaw", 3052)
if not mod then return end
mod:RegisterEnableMob(259904) -- Elder Tangleclaw
mod:SetEncounterID(3486)
mod:SetAllowWin(true)

--------------------------------------------------------------------------------
-- Locals
--

local castCollector = {}
local activeCast = {
	start = nil,
	units = {},
}
local isChainLightningCastBarActive = false
local chainLightningCount = 1
local summonTotemCount = 1
local prevChainLightning = 0
local savedChainLightningTime = 0
local prevSummonTotem = 0
local pullTime = 0

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "Elder Tangleclaw",
	["1298801_icon"] = "ability_shaman_multitotemactivation", -- 1298801 has a gear icon (136243)
})
mod.displayName = L.bossName

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	[1302131] = {1302131, CL.cast:format(mod:SpellName(1302131)), notes = {CL.generalNote, CL.castTimerNote}, original = false}, -- Chain Lightning
	[1298801] = {CL.totems}, -- Summon Totem (Totems)
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1301177, soundOnApplied = "alarm", mechanic = "incapacitated"}, -- Crushing Waters
})

function mod:GetOptions()
	return {
		{1302131, "CASTBAR", "ME_ONLY_EMPHASIZE"}, -- Chain Lightning
		1298801, -- Summon Totem (Totems)
	}
end

--------------------------------------------------------------------------------
-- Initialization
--

function mod:OnEncounterStart()
	castCollector = {}
	activeCast = { units = {} }
	isChainLightningCastBarActive = false
	chainLightningCount = 1
	summonTotemCount = 1
	prevChainLightning = 0
	savedChainLightningTime = 0
	prevSummonTotem = 0

	pullTime = GetTime()

	self:CDBar(1302131, 4.3, CL.count:format(self:GetRename(1302131), chainLightningCount)) -- Chain Lightning
	self:CDBar(1298801, 13.0, CL.count:format(self:GetRename(1298801), summonTotemCount), L["1298801_icon"]) -- Summon Totem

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
		if isChainLightningCastBarActive then
			if not isSucceeded then
				mod:StopCastBar(1302131, 2)
				mod:StopBar(CL.count:format(mod:GetRename(1302131), chainLightningCount))
				if chainLightningCount > 1 then
					chainLightningCount = chainLightningCount - 1
				end
				prevChainLightning = savedChainLightningTime
			end
			isChainLightningCastBarActive = false
		end
	end
end

function mod:UNIT_SPELLCAST_START(_, unit, castGUID, _, castBarID)
	if not castBarID or castCollector[castBarID] or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end

	local now = GetTime()
	if not castGUID then
		if activeCast.start and now - activeCast.start < 5.0 then
			castCollector[castBarID] = activeCast.start
			activeCast.units[castBarID] = unit
		end
		return
	end

	if activeCast.start and now - activeCast.start < 1 then
		castCollector[castBarID] = activeCast.start
		activeCast.units[castBarID] = unit
		return
	end

	for trackedCastBarID in next, activeCast.units do
		castCollector[trackedCastBarID] = nil
	end
	activeCast = { start = now, units = { [castBarID] = unit } }
	isChainLightningCastBarActive = false
	castCollector[castBarID] = now

	if prevChainLightning == 0 or now - prevChainLightning > 8 then
		self:ChainLightning(0, unit)
	end
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local castStart = castCollector[castBarID]
	clearCastEntry(castBarID, true)

	if castStart then
		local now = GetTime()
		if prevChainLightning == 0 or now - prevChainLightning > 8 then
			self:ChainLightning(now - castStart, unit)
		end
	end
end

function mod:UNIT_SPELLCAST_STOP(_, _, _, _, castBarID)
	clearCastEntry(castBarID)
end

function mod:UNIT_SPELLCAST_INTERRUPTED(_, _, _, _, _, castBarID)
	clearCastEntry(castBarID)
end

function mod:CHAT_MSG_MONSTER_YELL()
	local now = GetTime()
	if now - pullTime < 5 then return end

	if prevSummonTotem == 0 or now - prevSummonTotem >= 35 then
		self:SummonTotem()
	end
end

function mod:ChainLightning(offset, unit)
	offset = offset or 0
	local now = GetTime()
	if prevChainLightning > 0 and now - prevChainLightning < 8 then return end
	savedChainLightningTime = prevChainLightning
	prevChainLightning = now - offset

	local chainLightningText = CL.count:format(self:GetRename(1302131), chainLightningCount)
	self:StopBar(chainLightningText)
	self:SecretTargetMessage(1302131, "orange", unit, chainLightningText)
	local remaining = 3 - offset
	if remaining > 0.3 then
		self:CastBar(1302131, remaining, 2)
		isChainLightningCastBarActive = true
	end
	chainLightningCount = chainLightningCount + 1
	self:CDBar(1302131, 12.1 - offset, CL.count:format(self:GetRename(1302131), chainLightningCount))
	self:PlaySound(1302131, "alert")
end

function mod:SummonTotem() -- Totems
	prevSummonTotem = GetTime()

	local summonTotemText = CL.count:format(self:GetRename(1298801), summonTotemCount)
	self:StopBar(summonTotemText)
	self:Message(1298801, "yellow", summonTotemText, L["1298801_icon"])
	summonTotemCount = summonTotemCount + 1
	self:CDBar(1298801, {42.4, nil, 15}, CL.count:format(self:GetRename(1298801), summonTotemCount), L["1298801_icon"])
	self:PlaySound(1298801, "long")
end
