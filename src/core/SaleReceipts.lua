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

local function snapshot(state, before)
    if not state.BoothID then return end
    local previous = before and before.booth == state.BoothID and before
    local sales = state.LifetimeSales
    if sales == nil and previous then sales = previous.sales end
    if not Wallet.valid(sales) then return end
    if state.Listings == nil and previous and state.LifetimeSales ~= nil then
        return { booth = state.BoothID, sales = sales, items = previous.items, byUid = previous.byUid }
    end
    if type(state.Listings) ~= "table" then return end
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
    return { booth = state.BoothID, sales = sales, items = items, byUid = byUid }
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

-- The booth can publish quantities and proceeds separately. Keep one short
-- batch per booth, and never extend its lifetime on duplicate snapshots.
local MATCH_SECONDS = 5
local MAX_CHANGES = 100

local function reconcile(self, before, after, value, changes)
    local proceeds = after.sales - before.sales
    local hooks = self.app.Webhooks
    if not hooks or (hooks.Routes and not hooks.Routes["Auto sell"] and not hooks.Reports) then
        self.pending = nil
        return
    end
    local revision = hooks.Revision and hooks.Revision["Auto sell"]
    local now, pending = os.clock(), self.pending
    if pending and (now >= pending.expires or revision ~= pending.revision
        or pending.reports ~= hooks.Reports) then
        pending = nil
    end
    if pending then
        for _, change in ipairs(pending.changes) do
            if change.gone and (after.items[change.key] or after.byUid[change.offer.uid] ~= nil) then
                -- A row returned before payment was confirmed.
                pending = nil
                break
            end
        end
    end
    if pending and pending.proceeds > pending.value then
        -- A payment cannot belong to a listing added after that payment.
        for _, change in ipairs(changes) do
            if not pending.original[change.key] then
                pending = nil
                break
            end
        end
    end
    self.pending = pending
    if value == 0 and proceeds == 0 then return end

    -- An independently balanced update must not be blocked by an earlier
    -- manual delisting. Do not use any of its proceeds twice.
    if value ~= proceeds then
        pending = pending or {
            expires = now + MATCH_SECONDS, revision = revision, reports = hooks.Reports, original = before.items,
            value = 0, proceeds = 0, changes = {},
        }
        pending.value += value
        pending.proceeds += proceeds
        if #pending.changes + #changes > MAX_CHANGES or not Wallet.valid(pending.value) then
            self.pending = nil
            return
        end
        for _, change in ipairs(changes) do table.insert(pending.changes, change) end
        self.pending = pending
        if pending.value ~= pending.proceeds then return end
        changes = pending.changes
        self.pending = nil
    end
    for _, change in ipairs(changes) do
        if change.departure then change.departure.waitForStockChange = true end
        hooks:Sale(change.offer, self.app.Catalog)
    end
end

function SaleReceipts:observe(state)
    if type(state) ~= "table" or tostring(state.PlayerID) ~= tostring(self.app.Player.UserId) then return end
    local before, after = self.last, snapshot(state, self.last)
    self.last = after
    if not after or (before and before.booth ~= after.booth) then
        self.pending = nil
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
    local total, changes, changed = 0, {}, false
    local removals = self.app.Selling and self.app.Selling.removals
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
            local removal = removals and (removals[old.uid] or removals[key])
            if not new and removal and removal.key == key then continue end
            if not new and old.uid and after.byUid[old.uid] ~= nil then
                -- A reservation moved to another row or its identity is ambiguous.
                changed = true
                continue
            end
            local automatic = record and record.price == old.diamondCost
                and same(record.offer, old) and old.amount <= record.offer.amount
            local offer = table.clone(automatic and record.offer or old)
            offer.diamondCost, offer.amount, offer.manual = old.diamondCost, quantity, not automatic
            total += old.diamondCost * quantity
            table.insert(changes, {
                offer = offer, key = key, gone = not new, departure = record and record.departure,
            })
        end
    end
    if changed or not Wallet.valid(total) then
        self.pending = nil
        return
    end
    reconcile(self, before, after, total, changes)
end

function SaleReceipts:connect(storage)
    if self.connection then return end
    local network = storage:FindFirstChild("Network")
    local event = network and network:FindFirstChild("Booths_Broadcast")
    if not event or not event:IsA("RemoteEvent") then return end
    self.connection = event.OnClientEvent:Connect(function(player, state)
        if state == nil and player == self.app.Player then
            self.last, self.pending = nil, nil
            table.clear(self.tracked)
        else
            self:observe(state)
        end
    end)
end

function SaleReceipts:stop()
    if self.connection then self.connection:Disconnect() end
    self.connection, self.last, self.pending = nil, nil, nil
    table.clear(self.tracked)
end

return SaleReceipts
