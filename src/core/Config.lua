local HttpService = game:GetService("HttpService")
local Runtime = _G.IceylandsLoader
local Constants = Runtime.LoadModule("src/shared/Constants.lua")
local Presets = Runtime.LoadModule("src/core/Presets.lua")

local Config = {}
Config.__index = Config

local function validate(data)
    local state, err = Presets.Validate(data)
    if not state then
        return nil, err
    end
    local ok, key = pcall(function()
        return Enum.KeyCode[state.ToggleKey]
    end)
    if not ok or typeof(key) ~= "EnumItem" or state.ToggleKey == "Unknown" then
        return nil, "Invalid toggle key"
    end
    return state
end

local function readStore()
    if not isfile(Constants.ConfigFile) then
        return nil
    end
    local data = HttpService:JSONDecode(readfile(Constants.ConfigFile))
    assert(type(data) == "table" and type(data.profiles) == "table")
    assert(type(data.active) == "string" and data.profiles[data.active])
    for name, profile in pairs(data.profiles) do
        assert(Presets.Name(name) == name and profile.Items)
        data.profiles[name] = assert(validate(profile))
    end
    return data
end

function Config.new()
    local self = setmetatable({
        Active = "Default",
        Profiles = { Default = Presets.Defaults() },
        Files = typeof(isfile) == "function" and typeof(readfile) == "function"
            and typeof(writefile) == "function" and typeof(isfolder) == "function"
            and typeof(makefolder) == "function",
    }, Config)
    if self.Files then
        local ok, data = pcall(readStore)
        if not ok then
            self.Files = false
            self.Warning = "Unreadable presets. Session only."
        elseif data then
            self.Active = data.active
            self.Profiles = data.profiles
        end
    end
    return self
end

function Config:Load(name)
    if not self.Profiles[name] then
        return nil, "Preset not found"
    end
    self.Active = name
    return Presets.Validate(self.Profiles[name])
end

function Config:Save(name, state)
    name = Presets.Name(name)
    if not name then
        return false, "Invalid preset name"
    end
    local snapshot, err = validate(state)
    if not snapshot then
        return false, err
    end
    local profiles = table.clone(self.Profiles)
    profiles[name] = snapshot
    if self.Files then
        local ok = pcall(function()
            local json = HttpService:JSONEncode({ active = name, profiles = profiles })
            if not isfolder(Constants.Folder) then
                makefolder(Constants.Folder)
            end
            writefile(Constants.ConfigFile, json)
        end)
        if not ok then
            return false, "Could not write presets"
        end
    end
    self.Profiles, self.Active = profiles, name
    return true, self.Files and "Preset saved" or "Saved for this session"
end

function Config.Import(text, current)
    if #text > 65536 then
        return nil, "JSON exceeds 64 KB"
    end
    local ok, data = pcall(HttpService.JSONDecode, HttpService, text)
    if not ok or type(data) ~= "table" then
        return nil, "Invalid JSON"
    end
    if text:match("^%s*%[") then
        local copy = table.clone(current)
        copy.Items = data
        return validate(copy)
    end
    if data.Filters ~= nil then
        return Presets.ImportFilters(data, current)
    end
    if not data.Items then
        return nil, "Expected Items or an array"
    end
    return validate(data)
end

function Config.Export(state)
    local text = HttpService:JSONEncode(state)
    local copied = typeof(setclipboard) == "function" and pcall(setclipboard, text)
    return text, copied
end

return Config
