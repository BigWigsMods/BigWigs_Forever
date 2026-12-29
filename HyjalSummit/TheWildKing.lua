--------------------------------------------------------------------------------
-- Module Declaration
--

local mod, CL = BigWigs:NewBoss("The Wild King", 2981)
if not mod then return end
mod:RegisterEnableMob(250079) -- Valdrus Blackthorne
mod:SetEncounterID(3349)
mod:SetAllowWin(true)
mod:SetStage(1)

--------------------------------------------------------------------------------
-- Locals
--

local BEAST_FORM_END_CALLBACK_ID = 1
local STAGE2_CALLBACK_ID = 2
local ADD_SPAWN_CALLBACK_ID = 3
local CONVOKE_THE_SPIRITS_CALLBACK_ID = 4
local ASSIMILATION_CALLBACK_ID = 5

local castCollector = {}
local castAlerted = {}
local activeCast = { start = nil, units = {}, isAlerted = false }
local isInBeastForm = false
local beastFormCount = 0
local beastFormStartTime = 0
local prevBeastFormEnd = 0
local prevModelChange = 0
local isWildFormPending = false
local hasWildFormStarted = false
local savageSlamCount = 1
local prevSavageSlam = 0
local isSavageSlamCastBarActive = false
local pendingSavageSlamBarText = nil
local addSpawnCount = 0
local addSpawnTime = 0
local prevSilkenTomb = 0
local isConvokeTheSpiritsActive = false
local pendingWildSpiritSpawnTime = 0
local lastWildSpiritSpawnTime = 0
local prevFixate = 0
local prevAssimilation = 0

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "The Wild King",
	warmup_icon = "achievement_character_nightelf_male",
	human_form = "Human Form",
	human_form_desc = "Warn when the Wild King is in Human Form and show a timer until the next Human Form.",
	human_form_icon = "achievement_character_nightelf_male",
	beast_form = "Beast Form",
	beast_form_desc = "Warn when the Wild King enters a Beast Form and show a timer until the next Beast Form.",
	beast_form_icon = "Icon_petfamily_beast",
	["1269868_desc"] = 1269877, -- 1269868 has a broken description (1 damage / 0.3 sec)
	["1269048_desc"] = 1269532, -- 1269048 has a broken description (<1269532>)
})
mod.displayName = L.bossName

--------------------------------------------------------------------------------
-- Renames
--

mod:SetRenames({
	["warmup"] = {CL.active, notes = {CL.timerNote}, original = false}, -- Warmup
	["stages"] = {CL.percent:format(45, CL.stage:format(2)), notes = {CL.messageSpecificHealth:format(45)}, original = false}, -- Stages
	["human_form"] = {L.human_form, original = false}, -- Human Form
	["beast_form"] = {L.beast_form, original = false}, -- Beast Form
	[1269868] = {1269868, CL.cast:format(mod:SpellName(1269868)), notes = {CL.generalNote, CL.castTimerNote}, original = false}, -- Savage Slam
	[1269767] = {CL.tombs}, -- Silken Tomb (Tombs)
	[1269047] = {CL.spirit}, -- Convoke the Spirits (Spirit)
	[1327369] = {CL.fixate}, -- Fixate (Fixate)
	[1269150] = {1269150, CL.cast:format(mod:SpellName(1269150)), notes = {CL.generalNote, CL.castTimerNote}, original = false}, -- Wild Form
	[1269585] = {CL.fear}, -- Dreadful Screech (Fear)
	[1269048] = {CL.pools, CL.underyou:format(CL.pool), notes = {CL.timerNote, CL.messageOnYouNote}, original = {1269048, CL.underyou:format(mod:SpellName(1269048))}}, -- Assimilation (Pools)
})

--------------------------------------------------------------------------------
-- Options
--

mod:SetAuraData({
	{1269585, soundOnApplied = "alert", dispel = "magic", mechanic = "fleeing", note = CL.fear}, -- Dreadful Screech (Fear)
	{1269624, soundOnApplied = "alert", dispel = "poison", note = CL.poison}, -- Malignancy (Poison)
	{1269603, soundOnApplied = "warning", soundOnAppliedDose = "warning", note = CL.tank_debuff}, -- Dire Laceration (Tank Debuff)
	{1269877, soundOnApplied = "alarm", mechanic = "stunned", tip = CL.debuffHitByCastNote:format(mod:SpellName(1269868))}, -- Savage Slam
	{1269767, soundOnApplied = "warning", mechanic = "incapacitated", note = CL.tomb}, -- Silken Tomb (Tomb)
	{1327341, soundOnApplied = "info"}, -- Dreamfall
	{1327369, soundOnApplied = "warning"}, -- Fixate
	{1269532, soundOnApplied = "underyou", note = CL.pools, tip = CL.debuffUnderYouNote, isPlayerSource = true}, -- Assimilation (Pools)
})

function mod:GetOptions()
	return {
		"warmup",
		"stages",
		1269047, -- Convoke the Spirits (Spirit)
		{1327369, "ME_ONLY", "ME_ONLY_EMPHASIZE"}, -- Fixate (Fixate)
		-- Stage 1
		"human_form",
		"beast_form",
		{1269868, "CASTBAR"}, -- Savage Slam
		1269767, -- Silken Tomb (Tombs)
		-- Stage 2
		{1269150, "CASTBAR"}, -- Wild Form
		1269585, -- Dreadful Screech (Fear)
		1269048, -- Assimilation (Pools)
	}, {
		["human_form"] = CL.stage:format(1),
		[1269150] = CL.stage:format(2),
	}
end

--------------------------------------------------------------------------------
-- Initialization
--

function mod:OnEncounterStart()
	castCollector = {}
	castAlerted = {}
	activeCast = { start = nil, units = {}, isAlerted = false }
	isInBeastForm = false
	beastFormCount = 0
	beastFormStartTime = 0
	prevBeastFormEnd = 0
	prevModelChange = 0
	isWildFormPending = false
	hasWildFormStarted = false
	savageSlamCount = 1
	prevSavageSlam = 0
	isSavageSlamCastBarActive = false
	pendingSavageSlamBarText = nil
	addSpawnCount = 0
	addSpawnTime = 0
	prevSilkenTomb = 0
	isConvokeTheSpiritsActive = false
	pendingWildSpiritSpawnTime = 0
	lastWildSpiritSpawnTime = 0
	prevFixate = 0
	prevAssimilation = 0

	self:SetStage(1)
	self:StopBar(self:GetRename("warmup"))

	self:Message("human_form", "cyan", self:GetRename("human_form"), L.human_form_icon)
	self:PlaySound("human_form", "info")
	self:CDBar("beast_form", 23.1, self:GetRename("beast_form"), L.beast_form_icon)

	self:RegisterEvent("UNIT_SPELLCAST_START")
	self:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	self:RegisterEvent("UNIT_SPELLCAST_STOP")
	self:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED")
	self:RegisterEvent("UNIT_MODEL_CHANGED")
	self:RegisterEvent("NAME_PLATE_UNIT_ADDED")
end

--------------------------------------------------------------------------------
-- Event Handlers
--

function mod:Warmup() -- Called from trash module
	self:Bar("warmup", 62.8, self:GetRename("warmup"), L.warmup_icon)
end

local function getActiveCastUnit()
	for trackedCastBarID, unit in next, activeCast.units do
		local currentCastBarID = mod:UnitCastBarID(unit)
		if currentCastBarID == trackedCastBarID then
			return unit
		else
			activeCast.units[trackedCastBarID] = nil
			castCollector[trackedCastBarID] = nil
			castAlerted[trackedCastBarID] = nil
		end
	end
end

local function clearCastEntry(castBarID)
	if not castBarID then return end
	local castStart = castCollector[castBarID]
	castCollector[castBarID] = nil
	castAlerted[castBarID] = nil
	local wasActiveCast = activeCast.units[castBarID] or (castStart and activeCast.start == castStart)
	activeCast.units[castBarID] = nil
	if wasActiveCast then
		if getActiveCastUnit() then
			return
		end
		local wasUnalertedHumanFormCast = not activeCast.isAlerted and not isInBeastForm and not isWildFormPending and not hasWildFormStarted and mod:GetStage() == 1
		local cancelledCastStart = activeCast.start
		mod:CancelCallback(1269868)
		mod:CancelCallback(1269150)
		if isSavageSlamCastBarActive then
			mod:StopCastBar(1269868, 2)
			isSavageSlamCastBarActive = false
		end
		activeCast = { start = nil, units = {}, isAlerted = false }
		if wasUnalertedHumanFormCast and cancelledCastStart then
			local elapsed = GetTime() - cancelledCastStart
			if elapsed < 2.95 then
				local retryRemainingSeconds = 38.1 - elapsed
				if retryRemainingSeconds > 0.3 then
					mod:CDBar("beast_form", retryRemainingSeconds, mod:GetRename("beast_form"), L.beast_form_icon)
				end
			end
		end
	end
end

function mod:BeastFormEntered(now)
	isInBeastForm = true
	beastFormCount = beastFormCount + 1
	beastFormStartTime = now
	local beastFormText = self:GetRename("beast_form")
	self:StopBar(beastFormText)
	self:Message("beast_form", "cyan", beastFormText, L.beast_form_icon)
	self:PlaySound("beast_form", "info")
	self:Bar("human_form", 30.0, self:GetRename("human_form"), L.human_form_icon)
	self:ScheduleCallback(BEAST_FORM_END_CALLBACK_ID, 31.0, function() self:BeastFormEnded(false) end)
end

function mod:BeastFormEnded(isEarlyDrop)
	if not isInBeastForm then return end
	isInBeastForm = false
	local now = GetTime()
	prevBeastFormEnd = now
	if pendingSavageSlamBarText then
		self:StopBar(pendingSavageSlamBarText)
		pendingSavageSlamBarText = nil
	end
	local humanFormText = self:GetRename("human_form")
	self:StopBar(humanFormText)
	self:Message("human_form", "cyan", humanFormText, L.human_form_icon)
	self:PlaySound("human_form", "info")
	if not isEarlyDrop and not isWildFormPending and not hasWildFormStarted then
		local nextBeastFormRemainingSeconds = (beastFormCount % 2 == 1 and 35.1 or 43.7) - (now - beastFormStartTime)
		if nextBeastFormRemainingSeconds > 0.3 then
			self:CDBar("beast_form", nextBeastFormRemainingSeconds, self:GetRename("beast_form"), L.beast_form_icon)
		end
	end
end

function mod:NAME_PLATE_UNIT_ADDED(_, unit)
	if self:UnitLevel(unit) ~= 60 or UnitPowerType(unit) ~= 1 or not UnitCanAttack("player", unit) or UnitAffectingCombat(unit) then
		return
	end
	local now = GetTime()
	if addSpawnCount == 0 then
		addSpawnTime = now
		self:ScheduleCallback(ADD_SPAWN_CALLBACK_ID, 0.15, function() self:CheckAddSpawn() end)
	end
	addSpawnCount = addSpawnCount + 1
end

function mod:StartConvokeTheSpiritsTimer(spawnTime) -- Spirit
	lastWildSpiritSpawnTime = spawnTime
	local remainingSeconds = 8.0 - (GetTime() - spawnTime)
	if remainingSeconds <= 0.3 then
		remainingSeconds = 8.0
	end
	self:CancelCallback(CONVOKE_THE_SPIRITS_CALLBACK_ID)
	self:Bar(1269047, remainingSeconds, self:GetRename(1269047))
	self:ScheduleCallback(CONVOKE_THE_SPIRITS_CALLBACK_ID, remainingSeconds, function()
		local now = GetTime()
		self:StartConvokeTheSpiritsTimer(now)
	end)
end

function mod:CheckAddSpawn()
	local count = addSpawnCount
	local spawnTime = addSpawnTime
	addSpawnCount = 0
	addSpawnTime = 0
	if count == 0 then return end

	if count >= 2 then
		if self:GetStage() == 1 and isInBeastForm and spawnTime - prevSilkenTomb >= 10 then
			prevSilkenTomb = spawnTime
			self:Message(1269767, "yellow", self:GetRename(1269767))
			self:PlaySound(1269767, "alert")
		end
		return
	end

	if isConvokeTheSpiritsActive then
		if self:GetStage() == 1 and isInBeastForm and lastWildSpiritSpawnTime > 0 then
			local phase = (spawnTime - lastWildSpiritSpawnTime) % 8.0
			if phase >= 0.8 and phase <= 7.2 then
				return
			end
		end
		self:StartConvokeTheSpiritsTimer(spawnTime)
	elseif self:GetStage() == 2 or not isInBeastForm then
		isConvokeTheSpiritsActive = true
		self:StartConvokeTheSpiritsTimer(spawnTime)
	elseif pendingWildSpiritSpawnTime > 0 and spawnTime - pendingWildSpiritSpawnTime >= 7.5 and spawnTime - pendingWildSpiritSpawnTime <= 8.5 then
		isConvokeTheSpiritsActive = true
		self:StartConvokeTheSpiritsTimer(spawnTime)
	else
		pendingWildSpiritSpawnTime = spawnTime
	end
end

function mod:UNIT_MODEL_CHANGED(_, unit)
	if self:GetStage() ~= 1 or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) or UnitIsDead(unit) then return end
	local now = GetTime()
	if now - prevModelChange < 0.5 then return end
	prevModelChange = now

	if not isInBeastForm then
		if hasWildFormStarted then
			self:Stage2()
			return
		end
		if isWildFormPending then return end
		if prevBeastFormEnd > 0 and now - prevBeastFormEnd < 3 then return end
		if not UnitExists(unit.."target") then
			self:BeastFormEntered(now)
		end
	else
		local formElapsed = now - beastFormStartTime
		local isEarlyDrop = formElapsed < 29.85
		self:CancelCallback(BEAST_FORM_END_CALLBACK_ID)
		self:BeastFormEnded(isEarlyDrop)
		if isEarlyDrop then
			if isSavageSlamCastBarActive then
				self:StopCastBar(1269868, 2)
				isSavageSlamCastBarActive = false
			end
			if not isWildFormPending and not hasWildFormStarted then
				isWildFormPending = true
				self:Bar(1269150, 6.0, self:GetRename(1269150))
			end
		end
	end
end

function mod:UNIT_SPELLCAST_START(_, unit, castGUID, _, castBarID)
	if not castBarID or castCollector[castBarID] or not UnitCanAttack("player", unit) then return end
	local unitLevel = self:UnitLevel(unit)
	if unitLevel == 60 then
		if castGUID and UnitPowerType(unit) == 1 and UnitSpellTargetName(unit) ~= nil then
			local now = GetTime()
			if now - prevFixate >= 0.15 then
				prevFixate = now
				self:SecretTargetMessage(1327369, "orange", unit)
				if not isConvokeTheSpiritsActive then
					isConvokeTheSpiritsActive = true
					if pendingWildSpiritSpawnTime > 0 and now - pendingWildSpiritSpawnTime < 4.5 then
						self:StartConvokeTheSpiritsTimer(pendingWildSpiritSpawnTime)
					else
						self:StartConvokeTheSpiritsTimer(now - 2.2)
					end
				end
			end
		end
		return
	end
	if self:GetStage() ~= 1 or unitLevel ~= -1 then return end

	local now = GetTime()
	if not castGUID then
		if activeCast.start and now - activeCast.start < 16.0 then
			castCollector[castBarID] = activeCast.start
			castAlerted[castBarID] = activeCast.isAlerted
			activeCast.units[castBarID] = unit
		end
		return
	end

	if hasWildFormStarted or (prevSavageSlam > 0 and now - prevSavageSlam < 2.9) then
		return
	end

	if activeCast.start and now - activeCast.start < 1 then
		castCollector[castBarID] = activeCast.start
		castAlerted[castBarID] = activeCast.isAlerted
		activeCast.units[castBarID] = unit
		return
	end

	self:CancelCallback(1269868)
	self:CancelCallback(1269150)

	castCollector = { [castBarID] = now }
	castAlerted = {}
	activeCast = { start = now, units = { [castBarID] = unit }, isAlerted = false }
	isSavageSlamCastBarActive = false

	local spellTargetName = UnitSpellTargetName(unit)
	if spellTargetName ~= nil then
		if isWildFormPending then
			isWildFormPending = false
			self:StopBar(self:GetRename(1269150))
		end
		if isInBeastForm then
			self:CancelCallback(BEAST_FORM_END_CALLBACK_ID)
			self:BeastFormEnded(false)
		end
		castAlerted[castBarID] = true
		activeCast.isAlerted = true
	elseif isWildFormPending or (not isInBeastForm and beastFormCount > 0 and beastFormCount % 2 == 0 and not UnitExists(unit.."target") and now - beastFormStartTime < 39.8) then
		castAlerted[castBarID] = true
		activeCast.isAlerted = true
		self:WildForm(0)
	elseif UnitExists(unit.."target") and ((isInBeastForm and now - beastFormStartTime >= 7.5) or (not isInBeastForm and prevBeastFormEnd > 0 and now - prevBeastFormEnd < 1.5)) then
		castAlerted[castBarID] = true
		activeCast.isAlerted = true
		self:SavageSlam(0)
	else
		self:ScheduleCallback(1269868, 2.3, function() self:CheckLateSavageSlam() end)
		self:ScheduleCallback(1269150, 3.2, function() self:CheckWildForm() end)
	end
end

function mod:CheckLateSavageSlam()
	if not activeCast.start or activeCast.isAlerted or self:GetStage() ~= 1 then return end
	local activeUnit = getActiveCastUnit()
	if not activeUnit then
		self:CancelCallback(1269150)
		activeCast = { start = nil, units = {}, isAlerted = false }
		return
	end
	if self:UnitLevel(activeUnit) ~= -1 then return end

	if UnitExists(activeUnit .. "target") then
		activeCast.isAlerted = true
		for trackedCastBarID in next, activeCast.units do
			castAlerted[trackedCastBarID] = true
		end
		self:CancelCallback(1269150)
		local elapsed = GetTime() - activeCast.start
		self:SavageSlam(elapsed)
	end
end

function mod:CheckWildForm()
	if not activeCast.start or self:GetStage() ~= 1 or hasWildFormStarted then return end
	if not getActiveCastUnit() then
		self:CancelCallback(1269868)
		activeCast = { start = nil, units = {}, isAlerted = false }
		return
	end
	activeCast.isAlerted = true
	for trackedCastBarID in next, activeCast.units do
		castAlerted[trackedCastBarID] = true
	end
	local elapsed = GetTime() - activeCast.start
	self:WildForm(elapsed)
end

function mod:UNIT_SPELLCAST_SUCCEEDED(_, unit, _, _, castBarID)
	if not castBarID or self:UnitLevel(unit) ~= -1 or not UnitCanAttack("player", unit) then return end
	local now = GetTime()
	local castStart = castCollector[castBarID]
	local isCastAlerted = castAlerted[castBarID]
	if activeCast.units[castBarID] or (castStart and activeCast.start == castStart) then
		self:CancelCallback(1269868)
		self:CancelCallback(1269150)
		castCollector = {}
		castAlerted = {}
		activeCast = { start = nil, units = {}, isAlerted = false }
		isSavageSlamCastBarActive = false
	else
		castCollector[castBarID] = nil
		castAlerted[castBarID] = nil
	end

	if castStart and not isCastAlerted and self:GetStage() == 1 then
		local castDuration = now - castStart
		if castDuration >= 10.0 then
			self:WildForm(castDuration)
		elseif castDuration >= 2.5 then
			if UnitExists(unit) and UnitExists(unit.."target") then
				self:SavageSlam(castDuration)
			elseif UnitExists(unit) and not UnitExists(unit.."target") and not isInBeastForm then
				prevModelChange = now
				self:BeastFormEntered(now)
			end
		elseif castDuration >= 1.7 and castDuration < 2.3 and isInBeastForm then
			self:CancelCallback(BEAST_FORM_END_CALLBACK_ID)
			self:BeastFormEnded(false)
		end
	end
end

function mod:UNIT_SPELLCAST_STOP(_, _, _, _, castBarID)
	clearCastEntry(castBarID)
end

function mod:UNIT_SPELLCAST_INTERRUPTED(_, _, _, _, _, castBarID)
	clearCastEntry(castBarID)
end

function mod:SavageSlam(elapsed)
	elapsed = elapsed or 0
	local now = GetTime()
	if prevSavageSlam > 0 and now - prevSavageSlam < 5 then return end
	prevSavageSlam = now - elapsed

	local savageSlamText = CL.count:format(self:GetRename(1269868), savageSlamCount)
	if pendingSavageSlamBarText then
		self:StopBar(pendingSavageSlamBarText)
		pendingSavageSlamBarText = nil
	end
	self:StopBar(savageSlamText)
	self:Message(1269868, "red", savageSlamText)
	local remainingSeconds = 3 - elapsed
	if remainingSeconds > 0.3 then
		self:CastBar(1269868, remainingSeconds, 2)
		isSavageSlamCastBarActive = true
	end
	savageSlamCount = savageSlamCount + 1
	self:PlaySound(1269868, "warning")

	if isInBeastForm and prevSavageSlam - beastFormStartTime < 22.3 then
		local nextSavageSlamRemainingSeconds = 8.3 - elapsed
		if nextSavageSlamRemainingSeconds > 0.3 then
			pendingSavageSlamBarText = CL.count:format(self:GetRename(1269868), savageSlamCount)
			self:CDBar(1269868, nextSavageSlamRemainingSeconds, pendingSavageSlamBarText)
		end
	end
end

function mod:WildForm(elapsed)
	if hasWildFormStarted then return end
	elapsed = elapsed or 0
	hasWildFormStarted = true
	isWildFormPending = false
	self:CancelCallback(BEAST_FORM_END_CALLBACK_ID)
	isInBeastForm = false
	self:StopBar(self:GetRename("human_form"))
	self:StopBar(self:GetRename("beast_form"))
	if pendingSavageSlamBarText then
		self:StopBar(pendingSavageSlamBarText)
		pendingSavageSlamBarText = nil
	end
	if isSavageSlamCastBarActive then
		self:StopCastBar(1269868, 2)
		isSavageSlamCastBarActive = false
	end

	local wildFormText = self:GetRename(1269150)
	self:StopBar(wildFormText)
	self:Message(1269150, "cyan", wildFormText)
	self:PlaySound(1269150, "long")

	local remainingSeconds = 15 - elapsed
	if remainingSeconds > 0.3 then
		self:CastBar(1269150, remainingSeconds, 2)
		self:Bar(1269585, remainingSeconds + 0.8, self:GetRename(1269585)) -- Dreadful Screech
		self:ScheduleCallback(STAGE2_CALLBACK_ID, remainingSeconds, function() self:Stage2() end)
	else
		self:Stage2()
	end
end

function mod:Stage2()
	if self:GetStage() == 2 then return end
	self:CancelCallback(STAGE2_CALLBACK_ID)
	self:SetStage(2)

	self:UnregisterEvent("UNIT_SPELLCAST_SUCCEEDED")
	self:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "AssimilationUnderYou", "player")
	self:UnregisterEvent("UNIT_SPELLCAST_STOP")
	self:UnregisterEvent("UNIT_SPELLCAST_INTERRUPTED")
	self:UnregisterEvent("UNIT_MODEL_CHANGED")

	self:Message("stages", "cyan", self:GetRename("stages", 1), 1269150)
	self:PlaySound("stages", "long")

	self:Bar(1269585, {0.8, 15.8}, self:GetRename(1269585)) -- Dreadful Screech
	self:ScheduleCallback(1269585, 0.8, function() self:DreadfulScreech() end)

	self:Bar(1269048, 10.8, self:GetRename(1269048)) -- Assimilation
	self:ScheduleCallback(ASSIMILATION_CALLBACK_ID, 10.8, function() self:AssimilationPools() end)
end

function mod:DreadfulScreech() -- Fear
	local dreadfulScreechText = self:GetRename(1269585)
	self:StopBar(dreadfulScreechText)
	self:Message(1269585, "red", dreadfulScreechText)
	self:PlaySound(1269585, "alarm")
end

function mod:AssimilationPools() -- Pools
	self:Bar(1269048, 10.0, self:GetRename(1269048)) -- Assimilation
	self:ScheduleCallback(ASSIMILATION_CALLBACK_ID, 10.0, function() self:AssimilationPools() end)
end

function mod:AssimilationUnderYou(_, _, _, spellID) -- Pool
	if spellID == 1269532 then
		local now = GetTime()
		if now - prevAssimilation > 2 then
			prevAssimilation = now
			self:PersonalMessage(1269048, false, self:GetRename(1269048, 2))
		end
	end
end
