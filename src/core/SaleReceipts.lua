-- Observe local booth snapshots. A missing row on its own can be a delisting.
local Runtime = _G.IceylandsLoader
local Booths = Runtime.LoadModule("src/core/Booths.lua")
local Wallet = Runtime.LoadModule("src/core/Wallet.lua")
local SaleReceipts = {}
SaleReceipts.__index = SaleReceipts

function SaleReceipts.new(app)
    return setmetatable({ app = app, tracked = {} }, SaleReceipts)
end

function SaleReceipts:listed(offer, price)
    self.tracked[offer.uid] = { offer = offer, price = price }
end

local function snapshot(state)
    if not state.BoothID or not Wallet.valid(state.LifetimeSales) or type(state.Listings) ~= "table" then return end
    local items = {}
    for key, listing in pairs(state.Listings) do
        if type(listing) ~= "table" then return end
        local item = Booths.normalizeItem(listing.ItemData or listing.Item)
        if not item or not item.id or not Wallet.cost(listing.DiamondCost, item.amount) then return end
        item.diamondCost = listing.DiamondCost
        items[key] = item
    end
    return { booth = state.BoothID, sales = state.LifetimeSales, items = items }
end

local function same(a, b)
    return a.id == b.id and a.finish == b.finish and a.tier == b.tier
        and (not a.className or not b.className or a.className == b.className)
end

function SaleReceipts:observe(state)
    if type(state) ~= "table" or tostring(state.PlayerID) ~= tostring(self.app.Player.UserId) then return end
    local before, after = self.last, snapshot(state)
    self.last = after
    if not after or not before or before.booth ~= after.booth then return end
    if after.sales < before.sales then
        self.last = before
        return
    end
    if after.sales > before.sales and self.app.LastSaleAt then
        self.app.LastSaleAt = os.time()
    end
    local total, sold = 0, {}
    for key, old in pairs(before.items) do
        local new = after.items[key]
        local uid = self.tracked[old.uid] and old.uid or key
        local record = self.tracked[uid]
        if new and (not same(old, new) or old.uid ~= new.uid or old.diamondCost ~= new.diamondCost
            or new.amount > old.amount) then
            self.tracked[uid] = nil
            return
        end
        if not new then self.tracked[uid] = nil end
        local quantity = old.amount - (new and new.amount or 0)
        if quantity > 0 then
            -- Include manual sales in reconciliation, but send only Auto Sell receipts.
            total += old.diamondCost * quantity
            if record and record.price == old.diamondCost and same(record.offer, old)
                and old.amount <= record.offer.amount then
                local offer = table.clone(record.offer)
                offer.diamondCost, offer.amount = old.diamondCost, quantity
                table.insert(sold, offer)
            end
        end
    end
    if total == 0 or after.sales - before.sales ~= total then return end
    for _, offer in ipairs(sold) do
        self.app.Webhooks:Sale(offer, self.app.Catalog)
    end
end

function SaleReceipts:connect(storage)
    if self.connection then return end
    local network = storage:FindFirstChild("Network")
    local event = network and network:FindFirstChild("Booths_Broadcast")
    if not event or not event:IsA("RemoteEvent") then return end
    self.connection = event.OnClientEvent:Connect(function(player, state)
        if state == nil and player == self.app.Player then
            self.last = nil
        else
            self:observe(state)
        end
    end)
end

function SaleReceipts:stop()
    if self.connection then self.connection:Disconnect() end
    self.connection, self.last = nil, nil
    table.clear(self.tracked)
end

return SaleReceipts
