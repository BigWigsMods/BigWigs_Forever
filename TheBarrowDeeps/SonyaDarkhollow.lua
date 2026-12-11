--------------------------------------------------------------------------------
-- Module Declaration
--

local mod = BigWigs:NewBoss("Sonya Darkhollow", 3052)
if not mod then return end
--mod:RegisterEnableMob()
mod:SetEncounterID(3490)
mod:SetAllowWin(true)

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "Sonya Darkhollow",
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
