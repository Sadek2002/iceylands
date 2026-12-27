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

-- A full watchlist can exceed the old 64 KiB transfer limit.
local MAX_BYTES = 1024 * 1024
local SIZE_ERROR = "Preset JSON exceeds 1 MiB"
local function encode(value)
    local ok, text = pcall(HttpService.JSONEncode, HttpService, value)
    if not ok then return nil, "Could not encode JSON" end
    if #text > MAX_BYTES then return nil, SIZE_ERROR end
    return text
end

function Config.snapshot(data)
    local state, err = validate(data)
    if not state then return nil, err end
    local text, reason = encode(Presets.forStorage(state))
    if not text then return nil, reason end
    return state, text
end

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
    local path = self.Path
    local stored = {}
    for name, profile in pairs(profiles) do stored[name] = Presets.forStorage(profile) end
    local text = HttpService:JSONEncode({ active = active, profiles = stored, autoExecute = self.AutoExecute == true })
    if not isfolder(Constants.Folder) then makefolder(Constants.Folder) end
    local previous = self.Revision
    local function unchanged()
        if not isfile(path) then return previous == nil end
        local current = readfile(path)
        return type(current) == "string" and current == previous
    end
    if not unchanged() then return false end
    if previous then
        writeChecked(path .. ".bak", previous)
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

local function loadStore(self, path)
    local ok, data, revision = pcall(readStore, path)
    if ok and data then return data, revision end
    local recovered, prior = pcall(readStore, path .. ".bak")
    if recovered and prior then
        self.Files = false
        self.Warning = "Recovered preset backup. Session only."
        return prior
    elseif not ok or not recovered then
        self.Files = false
        self.Warning = "Unreadable presets. Session only."
    end
end

function Config.new(userId)
    local self = newStore(Presets.Defaults())
    if not userId then return self end
    self.Path = ("%s/ui-presets-%.0f.json"):format(Constants.Folder, userId)
    self.Files = typeof(isfile) == "function" and typeof(readfile) == "function"
        and typeof(writefile) == "function" and typeof(isfolder) == "function"
        and typeof(makefolder) == "function"
    if self.Files then
        local data, revision = loadStore(self, self.Path)
        self.Revision = revision
        if data then
            self.Active = data.active
            self.AutoExecute = not self.Warning and data.autoExecute == true
            self.Profiles = data.profiles
            if self.Warning then
                for _, profile in pairs(self.Profiles) do
                    profile.CycleEnabled, profile.BalanceCycle, profile.ResumeHop = false, false, false
                    profile.AutoBuy, profile.HopEnabled, profile.SellEnabled = false, false, false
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

function Config:Select(name)
    local profile = self.Profiles[name]
    if not profile then return nil, "Preset not found" end
    local state, err = validate(profile)
    if not state then return nil, err end
    if name ~= self.Active then
        local ok, reason = commit(self, self.Profiles, name)
        if not ok then return nil, reason end
    end
    return state
end

function Config:Save(name, state, keepActive)
    name = Presets.Name(name)
    if not name then
        return false, "Invalid preset name"
    end
    local saved, err = Config.snapshot(state)
    if not saved then return false, err end
    local profiles = table.clone(self.Profiles)
    profiles[name] = saved
    return commit(self, profiles, keepActive and self.Active or name, self.Files and "Preset saved" or "Saved for this session")
end

-- Patch the saved version only. The live state may contain uncommitted rules.
local instant = {
    LowDetail = true, Motion = true, ToggleKey = true, AlertTone = true,
    ToastDuration = true, ToastSounds = true, SessionCap = true, Reserve = true,
    AutoBuy = true, HopEnabled = true, SellEnabled = true,
    SellAt = true, BuyAt = true, NoSaleMinutes = true, BalanceCycle = true,
}

function Config:SaveField(state, key)
    if not instant[key] then return false, "Use Save preset for this change." end
    local saved = table.clone(self.Profiles[self.Active])
    saved[key] = state[key]
    -- Save the manual override and its linked switches, never pending list edits.
    if key == "BalanceCycle" then
        saved.CycleEnabled = false
        saved.SellAt, saved.BuyAt, saved.NoSaleMinutes = state.SellAt, state.BuyAt, state.NoSaleMinutes
        saved.AutoBuy, saved.SellEnabled = state.AutoBuy, state.SellEnabled
        saved.HopEnabled, saved.ResumeHop = state.HopEnabled, state.ResumeHop
    elseif key == "SellEnabled" then
        saved.AutoBuy, saved.CycleEnabled, saved.BalanceCycle = state.AutoBuy, false, false
        saved.HopEnabled, saved.ResumeHop = state.HopEnabled, state.ResumeHop
    elseif key == "AutoBuy" then
        saved.CycleEnabled, saved.BalanceCycle = false, false
        if state.SellEnabled then
            saved.HopEnabled = false
            if saved.SellEnabled then saved.ResumeHop = state.ResumeHop end
        elseif state.AutoBuy and saved.SellEnabled then
            saved.SellEnabled, saved.ResumeHop = false, false
            saved.HopEnabled = state.HopEnabled
        end
    elseif key == "HopEnabled" and saved.SellEnabled then
        saved.ResumeHop = state.HopEnabled
    end
    return self:Save(self.Active, saved)
end

function Config:SaveStartup(value)
    local previous = self.AutoExecute
    self.AutoExecute = value == true
    local ok, err = commit(self, self.Profiles, self.Active)
    if not ok then self.AutoExecute = previous end
    return ok, err
end

function Config:Create(name, source, mode)
    name = Presets.Name(name)
    if not name then return nil, "Use a name of 1 to 32 bytes." end
    if self.Profiles[name] then return nil, "Name taken. Use Overwrite to replace a saved preset." end
    local state = Presets.Defaults()
    if mode == "Settings" or mode == "Full setup" then
        local copy, err = validate(source)
        if not copy then return nil, err end
        state = copy
        if mode == "Settings" then state.Items, state.SellItems, state.Single = {}, {}, nil end
    elseif mode ~= "Empty" then
        return nil, "Select a starting point."
    end
    state.AutoBuy, state.HopEnabled, state.SellEnabled = false, false, false
    state.CycleEnabled, state.BalanceCycle, state.ResumeHop = false, false, false
    local ok, message = self:Save(name, state)
    if not ok then return nil, message end
    return state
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

local function decodeTransfer(text)
    if type(text) ~= "string" then return nil, "Invalid JSON" end
    if #text > MAX_BYTES then return nil, SIZE_ERROR end
    local ok, data = pcall(HttpService.JSONDecode, HttpService, text)
    if not ok or type(data) ~= "table" then
        return nil, "Invalid JSON"
    end
    return data
end

function Config.Import(text, current)
    local data, problem = decodeTransfer(text)
    if not data then return nil, problem end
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

function Config.ExportPreset(name, state)
    local clean = Presets.Name(name)
    if not clean then return nil, "Invalid preset name" end
    local settings, err = validate(state)
    if not settings then return nil, err end
    local items = settings.Items
    settings.Items = nil
    return encode({ Name = clean, Items = items, Settings = Presets.forStorage(settings) })
end

function Config:PreviewPreset(text, current)
    local data, problem = decodeTransfer(text)
    if not data then return nil, problem end
    local name, state, err
    if data.Name == nil and data.Settings == nil then
        -- Existing flat presets and watchlist files still open in the same dialog.
        name = self.Active
        state, err = Config.Import(text, current)
    else
        name = Presets.Name(data.Name)
        if not name or type(data.Settings) ~= "table" or data.Settings.Items ~= nil
            or type(data.Items) ~= "table" then
            return nil, "Expected Name, Items and Settings"
        end
        for key in pairs(data) do
            if key ~= "Name" and key ~= "Items" and key ~= "Settings" then
                return nil, "Unexpected preset field"
            end
        end
        data.Settings.Items = data.Items
        state, err = Config.snapshot(data.Settings)
    end
    if not state then return nil, err end
    return { name = Presets.ImportName(name, self.Profiles), state = state }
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
