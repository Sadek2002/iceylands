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
local function checkSource(object)
    local source = object.Source
    assert(not source:find("@lune/", 1, true), object.Name .. " uses a desktop module")
    assert(not source:find("IceylandsLoader", 1, true), object.Name .. " uses the global loader")
    assert(not source:find([=[["']%a:[/\]]=]), object.Name .. " includes a local drive path")
    luau.compile(source)
end
checkSource(entry)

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
    checkSource(module)
    module.Parent = entry
    for dependency in source:gmatch('Runtime%.LoadModule%("([^"]+)"%)') do
        addModule(dependency)
    end
end

addModule("src/studio/App.lua")
for _, path in ipairs({ "src/core/Scanner.lua", "src/core/Purchase.lua", "src/core/LiveCatalog.lua",
    "src/core/Plaza.lua", "src/shared/Catalog.lua", "tests/catalog.luau" }) do
    assert(not entry:FindFirstChild(path), "Unexpected Studio dependency: " .. path)
end
local bytes = roblox.serializeModel({ entry })
local restored = roblox.deserializeModel(bytes)[1]
assert(restored.Source == entry.Source)
checkSource(restored)
for _, module in ipairs(entry:GetChildren()) do
    local child = assert(restored:FindFirstChild(module.Name), module.Name)
    assert(child.Source == module.Source)
    checkSource(child)
end
return { bytes = bytes, count = #restored:GetChildren() }
