local tierOrder = { "Titanic", "Huge", "Gargantuan" }
local tierLabels = { Titanic = "All Titanics", Huge = "All Huges", Gargantuan = "All Gargantuan" }
local exclusiveLevels = {}
for level, percent in ipairs({ 85, 90, 95 }) do
    local tier = "Exclusive " .. percent
    table.insert(tierOrder, tier)
    tierLabels[tier] = "All " .. percent .. "% Exclusives"
    exclusiveLevels[tier] = level
end

return {
    Name = "Iceylands",
    TierOrder = tierOrder,
    TierLabels = tierLabels,
    ExclusiveLevels = exclusiveLevels,
    Version = "V0.1",
    GuiName = "IceylandsGui",
    GameId = 3317771874,
    PlaceIds = {
        Normal = 15502339080,
        Pro = 15588442388,
    },
    Folder = "Iceylands",
    ConfigFile = "Iceylands/ui-presets.json",
    SessionFile = "Iceylands/session-spend.json",
    AssetFolder = "Iceylands/assets",
}
