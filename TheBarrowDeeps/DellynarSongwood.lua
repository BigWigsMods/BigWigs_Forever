--------------------------------------------------------------------------------
-- Module Declaration
--

local mod = BigWigs:NewBoss("Del'lynar Songwood", 3052)
if not mod then return end
--mod:RegisterEnableMob()
mod:SetEncounterID(3487)
mod:SetAllowWin(true)

--------------------------------------------------------------------------------
-- Localization
--

local L = mod:SetDefaultLocale({
	bossName = "Del'lynar Songwood",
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
