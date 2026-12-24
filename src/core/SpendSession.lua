-- Account-specific spending history. A pending record survives an interrupted call.
local Runtime = _G.IceylandsLoader
local Constants = Runtime.LoadModule("src/shared/Constants.lua")
local Wallet = Runtime.LoadModule("src/core/Wallet.lua")
local Session = {}
Session.__index = Session

local MAX_AGE = 30 * 60
local UNKNOWN = "Charge unconfirmed. Check your balance before starting a new session."
local STORAGE_ERROR = "Spending history unavailable. Check your balance and storage."
local function available()
    return typeof(isfile) == "function" and typeof(readfile) == "function"
        and typeof(writefile) == "function" and typeof(isfolder) == "function"
        and typeof(makefolder) == "function"
end

local function read(path)
    if isfile(path) then
        local text = readfile(path)
        assert(type(text) == "string")
        return text
    end
end

local function restore(self)
    local user = game:GetService("Players").LocalPlayer.UserId
    assert(Wallet.valid(user) and user > 0)
    self.user = user
    self.path = Constants.Folder .. "/session-" .. string.format("%.0f", user) .. ".json"
    self.revision = read(self.path)
    if not self.revision then
        -- The old shared counter cannot safely be assigned to any one account.
        if isfile(Constants.SessionFile) then
            self.warning = "Legacy spending history. Check your balance and start a new session."
        end
        return
    end
    local data = game:GetService("HttpService"):JSONDecode(self.revision)
    assert(data.version == 1 and data.user == user and Wallet.valid(data.spent)
        and Wallet.valid(data.pending) and Wallet.valid(data.updated) and data.updated <= os.time()
        and (data.ceiling == nil or Wallet.valid(data.ceiling)))
    if data.pending > 0 then
        self.warning = UNKNOWN
    elseif os.time() - data.updated >= MAX_AGE then
        return
    end
    self.spent, self.pending, self.ceiling = data.spent, data.pending, data.ceiling
end

function Session.new()
    local self = setmetatable({ spent = 0, pending = 0, files = available() }, Session)
    if self.files and not pcall(restore, self) then
        self.warning = STORAGE_ERROR
    end
    return self
end

local function save(self)
    local text = game:GetService("HttpService"):JSONEncode({
        version = 1, user = self.user, updated = os.time(), spent = self.spent,
        pending = self.pending, ceiling = self.ceiling,
    })
    if not isfolder(Constants.Folder) then makefolder(Constants.Folder) end
    assert(self.path and read(self.path) == self.revision, "Spending history changed")
    writefile(self.path, text)
    assert(read(self.path) == text, "Incomplete spending history")
    self.revision = text
end

function Session:checkpoint()
    if self.warning then return false end
    if self.files and not pcall(save, self) then
        self.warning = STORAGE_ERROR
        return false
    end
    return true
end

-- A server-menu transfer can skip the normal pre-hop checkpoint. Refresh only
-- when the wallet has caught up or the record could expire during the move.
function Session:prepareTransfer(maxAge)
    if not self.files or not self.revision or self.spent == 0 then return true end
    local saved = game:GetService("HttpService"):JSONDecode(self.revision)
    if saved.ceiling == self.ceiling and os.time() - saved.updated + maxAge < MAX_AGE then
        return true
    end
    return self:checkpoint()
end

function Session:reset()
    local spent, pending, ceiling = self.spent, self.pending, self.ceiling
    self.spent, self.pending, self.ceiling, self.warning = 0, 0, nil, nil
    if self:checkpoint() then return true end
    self.spent, self.pending, self.ceiling = spent, pending, ceiling
    return false, self.warning
end

-- Keep the lower projected balance until a wallet observation catches up.
function Session:balance(observed)
    if not Wallet.valid(observed) then return nil end
    if self.ceiling and observed > self.ceiling then return self.ceiling end
    self.ceiling = nil
    return observed
end

function Session:blocked(cap)
    if self.warning then return self.warning end
    if self.pending > 0 then return UNKNOWN end
    if cap ~= nil and not Wallet.valid(cap) then return "Invalid session limit." end
    if not self.files and cap and cap > 0 then
        return "A spending cap requires writable session storage."
    end
end

function Session:reserve(cost)
    self.pending = cost
    return self:checkpoint()
end

function Session:settle(confirmed, balance)
    if confirmed == nil then
        self.warning = UNKNOWN
        return false
    end
    if confirmed then
        self.spent += self.pending
        self.ceiling = balance - self.pending
    end
    self.pending = 0
    return self:checkpoint()
end

return Session
