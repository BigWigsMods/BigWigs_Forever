--------------------------------------------------------------------------------
-- Module Declaration
--

local mod, CL = BigWigs:NewBoss("Ancient of Decay", 2981)
if not mod then return end
mod:RegisterEnableMob(250076) -- Ancient of Decay
mod:SetEncounterID(3344)
mod:SetAllowWin(true)

--------------------------------------------------------------------------------
-- Locals
--

local putrefactionCount = 1
local prevPutrefaction = 0
local prevPutrefactionWasFallback = false
local isPutrefactionCastBarActive = false
local activePutrefactionCastBarIDs = {}

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "Ancient of Decay",
})
mod.displayName = L.bossName

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	[1258572] = {CL.breath}, -- Rotting Breath (Breath)
	[1258747] = {CL.disease}, -- Mycosis (Disease)
	[1258974] = {CL.explosions, CL.cast:format(CL.explosions), notes = {CL.generalNote, CL.castTimerNote}, original = {1258974, CL.cast:format(mod:SpellName(1258974))}}, -- Putrefaction (Explosions)
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1258971, soundOnApplied = "alert", soundOnAppliedDose = "alert", dispel = "disease", note = CL.disease, isPlayerSource = true}, -- Mycosis (Disease)
	{1258753, soundOnApplied = "info", soundOnAppliedDose = "info", tip = CL.postDebuffNote:format(mod:SpellName(1258971)), isPlayerSource = true}, -- Spore-Scarred
	{1258572, soundOnApplied = "warning", soundOnAppliedDose = "warning", note = CL.tank_debuff}, -- Rotting Breath (Tank Debuff)
})

function mod:GetOptions()
	return {
		{1258572, "TANK_HEALER"}, -- Rotting Breath (Breath)
		1258747, -- Mycosis (Disease)
		{1258974, "CASTBAR"}, -- Putrefaction (Explosions)
	}
end

--------------------------------------------------------------------------------
-- Initialization
--

function mod:OnEncounterStart()
	putrefactionCount = 1
	prevPutrefaction = 0
	prevPutrefactionWasFallback = false
	isPutrefactionCastBarActive = false
	activePutrefactionCastBarIDs = {}

	self:CDBar(1258747, {8.1, nil, 10}, self:GetRename(1258747)) -- Mycosis
	self:CDBar(1258572, {14.5, nil, 4}, self:GetRename(1258572)) -- Rotting Breath
	self:CDBar(1258974, 23.2, CL.count:format(self:GetRename(1258974), putrefactionCount)) -- Putrefaction

	self:ScheduleCallback(1258974, 29.5, function() self:Putrefaction(3.4, true) end)

	self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_START")
	self:RegisterEvent("UNIT_SPELLCAST_CHANNEL_STOP")
	self:RegisterEvent("CHAT_MSG_MONSTER_YELL")
end

--------------------------------------------------------------------------------
-- Event Handlers
--

function mod:CHAT_MSG_MONSTER_YELL()
	local now = GetTime()
	if prevPutrefaction > 0 and now - prevPutrefaction < 20 then return end
	local targetList, count = self:GetTargetList()
	for i = 1, count do
		local scanUnit = targetList[i]
		if UnitCanAttack("player", scanUnit) and self:UnitLevel(scanUnit) == -1 then
			local channelCastBarID = self:UnitChannelBarID(scanUnit)
			if channelCastBarID then
				activePutrefactionCastBarIDs = { [channelCastBarID] = true }
				self:Putrefaction(0.2, false)
				return
			end
		end
	end
end

function mod:UNIT_SPELLCAST_CHANNEL_START(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local now = GetTime()
	if prevPutrefaction > 0 and now - prevPutrefaction < 20 then
		activePutrefactionCastBarIDs[castBarID] = true
		return
	end
	activePutrefactionCastBarIDs = { [castBarID] = true }
	self:Putrefaction(0, false)
end

function mod:UNIT_SPELLCAST_CHANNEL_STOP(_, unit, _, _, _, castBarID)
	if not castBarID or not activePutrefactionCastBarIDs[castBarID] then return end
	if self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	activePutrefactionCastBarIDs = {}
	if prevPutrefactionWasFallback then
		local now = GetTime()
		if prevPutrefaction > 0 and now - prevPutrefaction < 20 then
			self:Putrefaction(8.0, false)
		end
	end
end

function mod:Putrefaction(offset, isFallback) -- Explosions
	offset = offset or 0
	local now = GetTime()
	if isFallback then
		if prevPutrefaction > 0 and now - prevPutrefaction < 20 then return end
	elseif not prevPutrefactionWasFallback and prevPutrefaction > 0 and now - prevPutrefaction < 20 then
		return
	end
	local isAfterFallback = prevPutrefactionWasFallback and not isFallback and prevPutrefaction > 0 and now - prevPutrefaction < 20
	prevPutrefaction = now - offset
	prevPutrefactionWasFallback = isFallback and true or false

	if isAfterFallback then
		if isPutrefactionCastBarActive then
			self:StopCastBar(1258974, 2)
			isPutrefactionCastBarActive = false
		end
		self:StopBar(CL.count:format(self:GetRename(1258974), putrefactionCount))
	else
		local putrefactionText = CL.count:format(self:GetRename(1258974), putrefactionCount)
		self:StopBar(putrefactionText)
		self:Message(1258974, "red", putrefactionText)
		putrefactionCount = putrefactionCount + 1
		self:PlaySound(1258974, "warning")
	end
	local remainingCastSeconds = 8 - offset
	if remainingCastSeconds > 0.5 then
		self:CastBar(1258974, remainingCastSeconds, 2)
		isPutrefactionCastBarActive = true
	else
		isPutrefactionCastBarActive = false
	end
	local putrefactionCooldown = 48.1 - offset
	self:CDBar(1258974, putrefactionCooldown, CL.count:format(self:GetRename(1258974), putrefactionCount))
	self:ScheduleCallback(1258974, putrefactionCooldown + 6.4, function() self:Putrefaction(3.5, true) end)

	local mycosisDelay = 8.6 - offset
	if mycosisDelay > 0 then
		local mycosisText = self:GetRename(1258747)
		self:StopBar(mycosisText)
		self:CDBar(1258747, {mycosisDelay, nil, 4}, mycosisText)
	end

	local rottingBreathDelay = 8.0 - offset
	if rottingBreathDelay > 0 then
		local rottingBreathText = self:GetRename(1258572)
		self:StopBar(rottingBreathText)
		self:CDBar(1258572, {rottingBreathDelay, nil, 6}, rottingBreathText)
	end
end
