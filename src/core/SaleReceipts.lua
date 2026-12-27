-- Observe local booth snapshots. A missing row on its own can be a delisting.
local Runtime = _G.IceylandsLoader
local Booths = Runtime.LoadModule("src/core/Booths.lua")
local Wallet = Runtime.LoadModule("src/core/Wallet.lua")
local SaleReceipts = {}
SaleReceipts.__index = SaleReceipts

function SaleReceipts.new(app)
    return setmetatable({ app = app, tracked = {} }, SaleReceipts)
end

function SaleReceipts:listed(offer, price, booth)
    local record = { offer = offer, price = price, booth = booth }
    self.tracked[offer.uid] = record
    return record
end

local function snapshot(state)
    if not state.BoothID or not Wallet.valid(state.LifetimeSales) or type(state.Listings) ~= "table" then return end
    local items, byUid = {}, {}
    for key, listing in pairs(state.Listings) do
        if type(listing) ~= "table" then return end
        local item = Booths.normalizeItem(listing.ItemData or listing.Item)
        if not item or not item.id or not Wallet.cost(listing.DiamondCost, item.amount) then return end
        item.diamondCost = listing.DiamondCost
        items[key] = item
        -- Multiple reservations for one stack cannot safely be replaced.
        if item.uid then
            byUid[item.uid] = if byUid[item.uid] == nil then key else false
        end
    end
    return { booth = state.BoothID, sales = state.LifetimeSales, items = items, byUid = byUid }
end

local function same(a, b)
    return a.id == b.id and a.finish == b.finish and a.tier == b.tier
        and (not a.className or not b.className or a.className == b.className)
end

-- Only replace our own unchanged listing. A smaller row can be a partial
-- sale, and a matching inventory UID alone does not establish ownership.
function SaleReceipts:replacementKey(offer, price, booth)
    local record, snapshot = self.tracked[offer.uid], self.last
    if not record or not snapshot or record.booth ~= booth or record.price ~= price
        or offer.amount <= record.offer.amount or not same(offer, record.offer) then return nil end
    local key = snapshot.byUid[offer.uid]
    if type(key) ~= "string" or key == "" then return nil end
    local item = snapshot.items[key]
    if item.amount == record.offer.amount and item.diamondCost == price and same(item, offer) then
        return key
    end
    return nil
end

function SaleReceipts:observe(state)
    if type(state) ~= "table" or tostring(state.PlayerID) ~= tostring(self.app.Player.UserId) then return end
    local before, after = self.last, snapshot(state)
    self.last = after
    if not after or (before and before.booth ~= after.booth) then
        table.clear(self.tracked)
        return
    end
    if not before then return end
    if after.sales < before.sales then
        self.last = before
        return
    end
    if after.sales > before.sales and self.app.LastSaleAt then
        self.app.LastSaleAt = os.time()
    end
    local total, sold, changed = 0, {}, false
    for key, old in pairs(before.items) do
        local new = after.items[key]
        local uid = self.tracked[old.uid] and old.uid or key
        local record = self.tracked[uid]
        if new and (not same(old, new) or old.uid ~= new.uid or old.diamondCost ~= new.diamondCost
            or new.amount > old.amount) then
            self.tracked[uid] = nil
            changed = true
            continue
        end
        if not new then
            if record then
                record.removed = true
                -- Only a unique, previously verified row can release its stack.
                -- A changed sales counter can mean inventory is still catching up.
                local unique = (old.uid == uid and before.byUid[uid] == key)
                    or (old.uid == nil and key == uid and before.byUid[uid] == nil)
                if unique and after.byUid[uid] == nil
                    and record.price == old.diamondCost and same(record.offer, old)
                    and old.amount <= record.offer.amount then
                    record.departure = {
                        key = key, booth = before.booth, amount = old.amount,
                        waitForStockChange = after.sales > before.sales,
                    }
                end
            end
            self.tracked[uid] = nil
        end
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
    if changed or total == 0 or after.sales - before.sales ~= total then return end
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
            table.clear(self.tracked)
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
