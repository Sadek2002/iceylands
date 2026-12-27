local Cards = {}

local ASSETS = "https://raw.githubusercontent.com/Sadek2002/iceylands/main/assets/"
local BLUE = 0x71DAFF
local labels = { ["Auto sell"] = "Auto sell  •  Sold", Purchases = "Purchase confirmed", ["Item found"] = "Item found", Warnings = "Warning",
    ["Hourly summary"] = "Hourly summary" }

local function grouped(value)
    local text = ("%.0f"):format(value):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return text
end

-- Keep compact prices exact, including small differences on large stacks.
local units = { { 1e12, "T" }, { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } }
local function amount(value)
    for _, unit in ipairs(units) do
        if value >= unit[1] then
            if value % (unit[1] / 1000) ~= 0 then break end
            return ("%.3f"):format(value / unit[1]):gsub("0+$", ""):gsub("%.$", "") .. unit[2]
        end
    end
    return grouped(value)
end

local function outcome(item)
    if not item.rap then return nil end
    local delta = (item.rap - item.unit) * item.quantity
    if delta == 0 then return "Break-even", "0 gems", "0.00%", 0x96ADCA end
    local profit = delta > 0
    local sign = profit and "+" or "-"
    local percent = math.abs(delta) / (item.unit * item.quantity) * 100
    local rate = if percent < 0.005 then "<0.01%" else ("%s%.2f%%"):format(sign, percent)
    return profit and "Est. profit" or "Est. loss", sign .. amount(math.abs(delta)) .. " gems",
        rate, profit and 0x57E7B8 or 0xFF97A1
end

function Cards.sample(item)
    local label, gems, rate = outcome(item)
    return ("%s\nRAP %s  •  %s  %s (%s on cost)"):format(
        item.text, amount(item.rap * item.quantity), label, gems, rate)
end

local function price(name, unit, quantity)
    local text = "**" .. amount(unit * quantity) .. "**"
    if quantity > 1 then text ..= "\n" .. amount(unit) .. " each" end
    return { name = name, value = text, inline = true }
end

local function listing(item, url, key)
    local card = { color = BLUE, description = item.text }
    if url then card.thumbnail = { url = url } end
    if item.unit then
        local name = tostring(item.name or item.text)
        if item.finish then name = item.finish .. " " .. name end
        local cut = utf8.offset(name, 225)
        if cut then name = name:sub(1, cut - 1) .. "…" end
        card.title = item.name and (name .. "  × " .. grouped(item.quantity)) or name
        if key == "Auto sell" then
            card.color = 0x57E7B8
            card.description = "Gross sale value"
            card.fields = {
                { name = "Sold for", value = "**" .. grouped(item.unit * item.quantity) .. " gems**", inline = true },
                { name = "Per item", value = amount(item.unit) .. " gems", inline = true },
            }
            if item.rap then table.insert(card.fields, price("RAP value", item.rap, item.quantity)) end
            return card
        end
        card.fields = { price(key == "Purchases" and "Total paid" or "Asking price", item.unit, item.quantity) }
        local label, gems, rate, color = outcome(item)
        if label then
            card.color = color
            card.description = ("**%s**  `%s`  ·  %s"):format(gems, rate, label)
            table.insert(card.fields, price(item.override and "Custom RAP" or "RAP value", item.rap, item.quantity))
        else
            card.description = "RAP unavailable  ·  P&L unavailable"
        end
    end
    if item.extra then card.description ..= "\n" .. item.extra end
    return card
end

local function signed(value)
    return (value > 0 and "+" or value < 0 and "-" or "") .. amount(math.abs(value))
end

local function window(at)
    return ("<t:%d:t> – <t:%d:t>"):format(at, at + 3600)
end

local function hourly(row)
    local delta = row.rap - row.priced
    local card = {
        title = "Hourly performance",
        description = window(row.hour),
        color = BLUE,
        fields = {},
    }
    local function field(label, value, wide)
        table.insert(card.fields, { name = label, value = value, inline = not wide })
    end
    local function activity(value, transactions, units)
        return ("**%s gems**\n%s %s · %s %s"):format(amount(value),
            grouped(transactions), transactions == 1 and "trade" or "trades",
            grouped(units), units == 1 and "item" or "items")
    end
    if row.realized then
        card.color = row.realized > 0 and 0x57E7B8 or row.realized < 0 and 0xFF97A1 or BLUE
        card.description ..= ("\n**%s gems**  `%+.2f%%`  ·  Realized P&L before fees"):format(
            signed(row.realized), row.realized / row.cost * 100)
    elseif row.sold > 0 then
        card.description ..= "\nRealized P&L unavailable · No matching purchase costs"
    else
        card.description ..= row.purchases == 0 and "\nNo purchases or sales this hour." or "\nNo sales this hour."
    end

    field("Bought", activity(row.spent, row.purchases, row.units))
    field("Sold", activity(row.revenue, row.sales, row.sold))
    field("Net gem flow", "**" .. signed(row.revenue - row.spent) .. " gems**\nSales minus purchases")
    if row.realized then
        field("Matched sales", ("%s of %s sold · %s revenue − %s cost"):format(
            grouped(row.matched), grouped(row.sold), amount(row.matchedRevenue), amount(row.cost)), not row.saleRank)
    end
    if row.saleRank then field("Realized profit rank", ("**#%d** of %d"):format(row.saleRank, row.saleCount)) end
    if row.sold > row.matched then
        field("Unknown cost", ("%s sold · %s gems excluded from realized P&L"):format(
            grouped(row.sold - row.matched), amount(row.revenue - row.matchedRevenue)), true)
    end
    if row.priced > 0 then
        field("Purchases at RAP", ("%s value\n%s gems (%+.2f%%) est."):format(
            amount(row.rap), signed(delta), delta / row.priced * 100))
    end
    if row.rank then field("RAP estimate rank", ("**#%d** of %d"):format(row.rank, row.count)) end
    if row.item and row.best then
        local cut = utf8.offset(row.item, 121)
        field("Best buy at RAP", (cut and row.item:sub(1, cut - 1) .. "…" or row.item) .. "  ·  " .. signed(row.best))
    end
    if row.peakHour then
        field("Best time by RAP estimate  ·  7 days", window(row.peakHour) .. "  ·  " .. signed(row.peak) .. " gems combined", true)
    end
    if row.missing > 0 then
        field("Missing RAP", ("%d of %d purchases excluded from RAP estimates."):format(row.missing, row.purchases), true)
    end
    return card
end

function Cards.render(event, urls)
    local embeds = {}
    if event.report then embeds[1] = hourly(event.report) end
    for i, item in ipairs(event.items or {}) do
        table.insert(embeds, listing(item, urls and urls[i], event.key))
    end
    if #embeds == 0 then
        embeds[1] = { description = event.text, color = event.key == "Warnings" and 0xFFBD63 or BLUE }
    end
    local label = #embeds > 1 and "Matching listings" or labels[event.key]
    if event.key == "Auto sell" and event.items and event.items[1] and event.items[1].manual then
        label = "Booth sale"
    end
    if event.account and event.hiddenAccount then
        local role = event.key == "Auto sell" and "Seller" or "Account"
        embeds[1].description ..= "\n**" .. role .. "**  ||@" .. event.account .. "||"
    end
    embeds[1].author = {
        name = (event.test and "[TEST] " or "") .. "Iceylands   •   " .. label
            .. (event.account and not event.hiddenAccount and "   •   @" .. event.account or ""),
        icon_url = ASSETS .. "frost-snowflake-v1.png",
    }
    local balance = event.balance and grouped(event.balance) or "Unavailable"
    if event.projected then balance ..= "  ·  estimated" end
    embeds[#embeds].footer = { text = "Current gems   " .. balance, icon_url = ASSETS .. "gem-v1.png" }
    embeds[#embeds].timestamp = event.timestamp
    return { embeds = embeds, allowed_mentions = { parse = {} } }
end

return Cards
