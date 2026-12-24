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

local MAX_BYTES = 65536
local function encode(value)
    local ok, text = pcall(HttpService.JSONEncode, HttpService, value)
    if not ok then return nil, "Could not encode JSON" end
    if #text > MAX_BYTES then return nil, "JSON exceeds 64 KB" end
    return text
end

function Config.snapshot(data)
    local state, err = validate(data)
    if not state then return nil, err end
    local text, reason = encode(state)
    if not text then return nil, reason end
    return state, text
end

local path = Constants.ConfigFile
local backup = path .. ".bak"

local function decodeStore(text)
    local data = HttpService:JSONDecode(text)
    assert(type(data) == "table" and type(data.profiles) == "table")
    assert(type(data.active) == "string" and data.profiles[data.active])
    for name, profile in pairs(data.profiles) do
        assert(Presets.Name(name) == name and profile.Items)
        data.profiles[name] = assert(validate(profile))
    end
    return data
end

local function readStore(file)
    if isfile(file) then
        local text = readfile(file)
        return decodeStore(text), text
    end
end

local function writeChecked(file, text)
    writefile(file, text)
    assert(readfile(file) == text, "Incomplete preset write")
end

-- Only bytes validated on load or verified after our own write are trusted.
local function persist(self, profiles, active)
    local text = HttpService:JSONEncode({ active = active, profiles = profiles })
    if not isfolder(Constants.Folder) then makefolder(Constants.Folder) end
    local previous = self.Revision
    local function unchanged()
        if not isfile(path) then return previous == nil end
        local current = readfile(path)
        return type(current) == "string" and current == previous
    end
    if not unchanged() then return false end
    if previous then
        writeChecked(backup, previous)
        if not unchanged() then return false end
    end
    local ok, err = pcall(writeChecked, path, text)
    if not ok then
        if previous then
            pcall(function()
                local current = readfile(path)
                if type(current) == "string" and text:sub(1, #current) == current then
                    writeChecked(path, previous)
                end
            end)
        end
        error(err, 0)
    end
    self.Revision = text
    return true
end

local function commit(self, profiles, active, message)
    if self.Files then
        if self.Writing then return false, "A preset write is in progress" end
        self.Writing = true
        local ok, saved = pcall(persist, self, profiles, active)
        self.Writing = false
        if not ok then return false, "Could not write presets" end
        if not saved then return false, "Presets changed on disk. Reload before saving." end
    end
    self.Profiles, self.Active = profiles, active
    return true, message
end

local function newStore(defaults)
    return setmetatable({
        Active = "Default",
        Profiles = { Default = defaults },
        Files = false,
    }, Config)
end

function Config.preview()
    return newStore(Presets.Defaults())
end

function Config.new()
    local self = newStore(Presets.Defaults())
    self.Files = typeof(isfile) == "function" and typeof(readfile) == "function"
        and typeof(writefile) == "function" and typeof(isfolder) == "function"
        and typeof(makefolder) == "function"
    if self.Files then
        local ok, data, revision = pcall(readStore, path)
        self.Revision = revision
        if not ok or not data then
            local recovered, prior = pcall(readStore, backup)
            if recovered and prior then
                data = prior
                self.Files = false
                self.Warning = "Recovered preset backup. Session only."
            elseif not ok or not recovered then
                self.Files = false
                self.Warning = "Unreadable presets. Session only."
                data = nil
            end
        end
        if data then
            self.Active = data.active
            self.Profiles = data.profiles
            if self.Warning then
                for _, profile in pairs(self.Profiles) do
                    profile.AutoBuy, profile.HopEnabled = false, false
                end
            end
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
    local saved, err = Config.snapshot(state)
    if not saved then return false, err end
    local profiles = table.clone(self.Profiles)
    profiles[name] = saved
    return commit(self, profiles, name, self.Files and "Preset saved" or "Saved for this session")
end

function Config:Rename(old, new)
    old = Presets.Name(old)
    new = Presets.Name(new)
    if not new then
        return false, "Invalid preset name"
    end
    if not old or not self.Profiles[old] then
        return false, "Preset not found"
    end
    if self.Profiles[new] then
        return false, "A preset with that name already exists"
    end
    local profiles = table.clone(self.Profiles)
    profiles[new] = profiles[old]
    profiles[old] = nil
    return commit(self, profiles, self.Active == old and new or self.Active, new)
end

-- Delete a stored preset. The active preset cannot be deleted.
function Config:Delete(name)
    name = Presets.Name(name)
    if not name or not self.Profiles[name] then
        return false, "Preset not found"
    end
    if self.Active == name then
        return false, "Load another preset before deleting this one"
    end
    local profiles = table.clone(self.Profiles)
    profiles[name] = nil
    return commit(self, profiles, self.Active, "Preset deleted")
end

-- Copy a stored preset under a fresh name. Returns the new name.
function Config:Duplicate(name, copyName)
    name = Presets.Name(name)
    if not name or not self.Profiles[name] then
        return false, "Preset not found"
    end
    if copyName == nil then copyName = Presets.CopyName(name, self.Profiles) end
    copyName = Presets.Name(copyName)
    if not copyName then return false, "Invalid preset name" end
    if self.Profiles[copyName] then
        return false, "A preset with that name already exists"
    end
    local profiles = table.clone(self.Profiles)
    local copy, err = Config.snapshot(self.Profiles[name])
    if not copy then return false, err end
    profiles[copyName] = copy
    return commit(self, profiles, self.Active, copyName)
end

function Config.Import(text, current)
    if type(text) ~= "string" then return nil, "Invalid JSON" end
    if #text > MAX_BYTES then
        return nil, "JSON exceeds 64 KB"
    end
    local ok, data = pcall(HttpService.JSONDecode, HttpService, text)
    if not ok or type(data) ~= "table" then
        return nil, "Invalid JSON"
    end
    if text:match("^%s*%[") then
        local copy = table.clone(current)
        copy.Items = data
        data = copy
    elseif data.Filters ~= nil then
        local converted, err = Presets.ImportFilters(data, current)
        if not converted then return nil, err end
        data = converted
    elseif not data.Items then
        return nil, "Expected Items or an array"
    end
    local state, result = Config.snapshot(data)
    if not state then return nil, result end
    return state
end

function Config.Export(state)
    if type(state) ~= "table" then return nil, false, "Invalid preset" end
    local text, err
    if state.Items ~= nil then
        local saved, result = Config.snapshot(state)
        if not saved then return nil, false, result end
        text = result
    else
        local items, reason = Presets.Items(state)
        if not items then return nil, false, reason end
        if #items == 0 then
            text = "[]"
        else
            text, err = encode(items)
        end
    end
    if not text then return nil, false, err end
    local copied = typeof(setclipboard) == "function" and pcall(setclipboard, text)
    return text, copied
end

return Config
