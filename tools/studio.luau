-- Build an offline LocalScript with its modules as children.
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
local luau = require("@lune/luau")

local entry = roblox.Instance.new("LocalScript")
entry.Name = "Iceylands"
entry.Source = [[
if not game:GetService("RunService"):IsStudio() then
    return
end

local function loadModule(path)
    return require(script:FindFirstChild(path))
end

loadModule("src/studio/App.lua").Start()
]]
luau.compile(entry.Source)

local function addModule(path)
    if entry:FindFirstChild(path) then
        return
    end
    local source = fs.readFile(path)
    local module = roblox.Instance.new("ModuleScript")
    module.Name = path
    module.Source = source:gsub("local Runtime = _G%.IceylandsLoader", [[local Runtime = {
    LoadModule = function(path)
        return require(script.Parent:FindFirstChild(path))
    end,
}]])
    luau.compile(module.Source)
    module.Parent = entry
    for dependency in source:gmatch('Runtime%.LoadModule%("([^"]+)"%)') do
        addModule(dependency)
    end
end

addModule("src/studio/App.lua")
for _, path in ipairs({ "src/core/Scanner.lua", "src/core/Purchase.lua", "src/core/LiveCatalog.lua",
    "src/shared/Catalog.lua", "tests/catalog.luau" }) do
    assert(not entry:FindFirstChild(path), "Unexpected Studio dependency: " .. path)
end
local output = "Iceylands/Iceylands.rbxm"
if not fs.isDir("Iceylands") then
    fs.writeDir("Iceylands")
end
local bytes = roblox.serializeModel({ entry })
local restored = roblox.deserializeModel(bytes)[1]
for _, module in ipairs(entry:GetChildren()) do
    assert(restored:FindFirstChild(module.Name).Source == module.Source)
end
fs.writeFile(output, bytes)
print("Verified", #restored:GetChildren(), "modules in", output)
