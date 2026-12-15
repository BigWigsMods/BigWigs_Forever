--------------------------------------------------------------------------------
-- Module Declaration
--

local mod = BigWigs:NewBoss("Umbrinoth", 3052)
if not mod then return end
--mod:RegisterEnableMob()
mod:SetEncounterID(3488)
mod:SetAllowWin(true)

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "Umbrinoth",
})
mod.displayName = L.bossName

--------------------------------------------------------------------------------
-- Options
--

function mod:GetOptions()
	return {
	}
end

--------------------------------------------------------------------------------
-- Initialization
--

function mod:OnEncounterStart()
end
