local Rap = {}
local RAPCmds

-- Use the game's own item identity, including both pet type and shiny state.
local function buildItem(class, name, finish)
    local lib = game:GetService("ReplicatedStorage").Library
    if not RAPCmds then
        local cmds = require(lib.Client.RAPCmds)
        if type(cmds) ~= "table" or type(cmds.Get) ~= "function" then return nil end
        RAPCmds = cmds
    end
    local Class = require(lib.Items[class .. "Item"])
    local item = Class(name)
    if class == "Pet" then
        local types = require(lib.Balancing.Constants).PetTypes
        local base = finish == "Shiny" and "Normal" or finish:gsub("^Shiny ", "")
        if types[base] == nil then return nil end
        item:SetType(types[base])
        if finish:find("Shiny", 1, true) then item:SetShiny(true) end
    end
    return item
end

-- Keep the constructed item only for the lifetime of this view. Read its
-- current price on every refresh, even if the first lookup had no result.
function Rap.reader(entry)
    local class, name, finish = entry.class, entry.name, entry.finish
    if not class or not name or entry.uid or entry.tier or entry.partial then return nil end
    if entry.variants then
        if #entry.variants ~= 1 then return nil end
        finish = entry.variants[1]
    end
    -- An unrestricted pet rule has no single reference price.
    if class == "Pet" and not finish then return nil end

    local item
    return function()
        if not item then
            local ok, result = pcall(buildItem, class, name, finish)
            if not ok or not result then return nil end
            item = result
        end
        local ok, price = pcall(RAPCmds.Get, item)
        if ok and type(price) == "number" and price > 0 and price <= 9007199254740991 and price % 1 == 0 then
            return price
        end
        return nil
    end
end

return Rap
