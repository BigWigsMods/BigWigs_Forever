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
local activePutrefactionCastBarText = nil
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
	[1258974] = {CL.explosions}, -- Putrefaction (Explosions)
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1258971, soundOnApplied = "alert", soundOnAppliedDose = "alert", dispel = "disease"}, -- Mycosis
	{1258753, soundOnApplied = "info", soundOnAppliedDose = "info", tip = CL.postDebuffNote:format(mod:SpellName(1258971))}, -- Spore-Scarred
	{1258572, soundOnApplied = "warning", soundOnAppliedDose = "warning", note = CL.tank_debuff}, -- Rotting Breath
})

function mod:GetOptions()
	return {
		{1258572, "TANK_HEALER"}, -- Rotting Breath
		1258747, -- Mycosis
		{1258974, "CASTBAR"}, -- Putrefaction
	}
end

--------------------------------------------------------------------------------
-- Initialization
--

function mod:OnEncounterStart()
	putrefactionCount = 1
	prevPutrefaction = 0
	prevPutrefactionWasFallback = false
	activePutrefactionCastBarText = nil
	activePutrefactionCastBarIDs = {}

	local mycosisText = self:GetRename(1258747)
	local rottingBreathText = self:GetRename(1258572)
	local putrefactionText = CL.count:format(self:GetRename(1258974), putrefactionCount)

	self:CDBar(1258747, {8.1, nil, 10}, mycosisText) -- Mycosis
	self:CDBar(1258572, {14.5, nil, 4}, rottingBreathText) -- Rotting Breath
	self:CDBar(1258974, 23.2, putrefactionText) -- Putrefaction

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
			local channelCastBarID = select(11, UnitChannelInfo(scanUnit))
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

function mod:Putrefaction(offset, isFallback)
	offset = offset or 0
	local now = GetTime()
	if isFallback then
		if prevPutrefaction > 0 and now - prevPutrefaction < 20 then return end
	elseif not prevPutrefactionWasFallback and prevPutrefaction > 0 and now - prevPutrefaction < 20 then
		return
	end
	local isResyncAfterFallback = prevPutrefactionWasFallback and not isFallback and prevPutrefaction > 0 and now - prevPutrefaction < 20
	prevPutrefaction = now - offset
	prevPutrefactionWasFallback = isFallback and true or false

	local msg
	if isResyncAfterFallback then
		if activePutrefactionCastBarText then
			self:StopCastBar(activePutrefactionCastBarText)
			activePutrefactionCastBarText = nil
		end
		self:StopBar(CL.count:format(self:GetRename(1258974), putrefactionCount))
		msg = CL.count:format(self:GetRename(1258974), putrefactionCount - 1)
	else
		msg = CL.count:format(self:GetRename(1258974), putrefactionCount)
		self:StopBar(msg)
		self:Message(1258974, "red", msg)
		putrefactionCount = putrefactionCount + 1
		self:PlaySound(1258974, "warning")
	end
	local remainingCastSeconds = 8 - offset
	if remainingCastSeconds > 0.5 then
		self:CastBar(1258974, remainingCastSeconds, msg)
		activePutrefactionCastBarText = msg
	else
		activePutrefactionCastBarText = nil
	end
	local nextPutrefactionText = CL.count:format(self:GetRename(1258974), putrefactionCount)
	local putrefactionCooldown = 48.1 - offset
	self:CDBar(1258974, putrefactionCooldown, nextPutrefactionText)
	self:ScheduleCallback(1258974, putrefactionCooldown + 6.4, function() self:Putrefaction(3.5, true) end)

	-- Single anchored Mycosis bar
	local mycosisDelay = 8.7 - offset
	if mycosisDelay > 0 then
		local mycosisText = self:GetRename(1258747)
		self:StopBar(mycosisText)
		self:CDBar(1258747, {mycosisDelay, nil, 4}, mycosisText)
	end
end
