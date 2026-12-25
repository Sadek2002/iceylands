local Cards = {}

local ASSETS = "https://raw.githubusercontent.com/Sadek2002/iceylands/main/assets/"
local BLUE = 0x71DAFF
local labels = { Purchases = "Purchase confirmed", ["Item found"] = "Item found", Warnings = "Warning" }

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

local function listing(item, url, purchase)
    local card = { color = BLUE, description = item.text }
    if url then card.thumbnail = { url = url } end
    if item.unit then
        local name = tostring(item.name or item.text)
        if item.finish then name = item.finish .. " " .. name end
        local cut = utf8.offset(name, 225)
        if cut then name = name:sub(1, cut - 1) .. "…" end
        card.title = item.name and (name .. "  × " .. grouped(item.quantity)) or name
        card.fields = { price(purchase and "Total paid" or "Asking price", item.unit, item.quantity) }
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

function Cards.render(event, urls)
    local embeds = {}
    for i, item in ipairs(event.items or {}) do
        table.insert(embeds, listing(item, urls and urls[i], event.key == "Purchases"))
    end
    if #embeds == 0 then
        embeds[1] = { description = event.text, color = event.key == "Warnings" and 0xFFBD63 or BLUE }
    end
    local label = #embeds > 1 and "Matching listings" or labels[event.key]
    embeds[1].author = {
        name = (event.test and "[TEST] " or "") .. "Iceylands   •   " .. label,
        icon_url = ASSETS .. "frost-snowflake-v1.png",
    }
    local balance = event.balance and grouped(event.balance) or "Unavailable"
    if event.projected then balance ..= "  ·  estimated" end
    embeds[#embeds].footer = { text = "Current gems   " .. balance, icon_url = ASSETS .. "gem-v1.png" }
    embeds[#embeds].timestamp = event.timestamp
    return { embeds = embeds, allowed_mentions = { parse = {} } }
end

return Cards
