-- Fallback for plazas that keep empty stands outside the occupied booth list.
-- Cache only matching signs. Their text, visibility and ownership can change.
local BoothSigns = {}
local REFRESH_SECONDS = 12

local function unclaimed(label)
    local text = label.Text
    if label.RichText then text = text:gsub("<[^>]+>", "") end
    return text:lower():match("^%s*unclaimed%s+booth%s*$") ~= nil
end

local function signs(cache, world, now)
    if cache.labels and now < cache.expires then return cache.labels end
    local labels = {}
    for _, node in ipairs(world:GetDescendants()) do
        if (node:IsA("TextLabel") or node:IsA("TextButton")) and unclaimed(node) then
            table.insert(labels, node)
        end
    end
    cache.labels, cache.expires = labels, now + REFRESH_SECONDS
    return labels
end

local function stand(label, world, vacant)
    if not label:IsDescendantOf(world) or not unclaimed(label) then return nil end
    local gui = label
    while gui and gui:IsA("GuiObject") do
        if not gui.Visible then return nil end
        gui = gui.Parent
    end
    if not gui or not (gui:IsA("SurfaceGui") or gui:IsA("BillboardGui")) or not gui.Enabled then return nil end
    local part = gui.Adornee or gui.Parent
    if part and part:IsA("Attachment") then part = part.Parent end
    if not part or not part:IsA("BasePart") or not part:IsDescendantOf(world) then return nil, true end

    -- Only a booth sign can provide a position. Never use a player name,
    -- a chat bubble or a sign on an already occupied model.
    local model = part:FindFirstAncestorOfClass("Model")
    local node = part
    while node and node ~= world do
        if not vacant(node:GetAttribute("Owner")) then return nil end
        if node:IsA("Model") and node:FindFirstChildOfClass("Humanoid") then return nil end
        node = node.Parent
    end
    local spot = model and model:FindFirstChild("Interact")
    if spot and spot:IsA("BasePart") and (spot.Position - part.Position).Magnitude <= 12 then
        if vacant(spot:GetAttribute("Owner")) then return spot end
        return nil
    end
    if gui.Name == "BoothBottom" or part.Name == "Booth" or part.Name == "Interact"
        or (part.Name == "Info" and model and model:FindFirstChild("Table")) then
        return part
    end
    return nil, true
end

function BoothSigns.nearest(cache, world, origin, vacant, now, attempted)
    local best, distance, sign
    local seen, count, unmatched = {}, 0, 0
    for _, label in ipairs(signs(cache, world, now)) do
        local part, unresolved = stand(label, world, vacant)
        if unresolved then unmatched += 1 end
        if part and not seen[part] then
            seen[part], count = true, count + 1
            if attempted and attempted[part] then continue end
            local d = (part.Position - origin.Position).Magnitude
            if not distance or d < distance then
                best, distance, sign = part, d, label
            end
        end
    end
    if best then
        return best, count, function()
            return stand(sign, world, vacant) == best
        end
    end
    return nil, unmatched
end

return BoothSigns
