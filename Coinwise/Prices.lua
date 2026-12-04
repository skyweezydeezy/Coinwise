local _, CW = ...

-- Each realm and faction keeps its own record per item:
--   cur  = cheapest price per item someone else listed at the last check (nil = nobody)
--   qty  = how many others had listed
--   t    = when it was last checked
--   days = cheapest price seen on each day, for a 14-day history

local HISTORY_DAYS = 14

local function store()
    local key = CW.RealmKey()
    CoinwiseDB.prices[key] = CoinwiseDB.prices[key] or {}
    return CoinwiseDB.prices[key]
end

local function today()
    return math.floor(time() / 86400)
end

function CW.RecordPrice(itemID, cheapest, quantity)
    local records = store()
    local record = records[itemID] or {days = {}}
    local day = today()
    record.t, record.qty = time(), quantity or 0
    record.cur = cheapest and math.floor(cheapest) or nil
    if record.cur then
        record.days[day] = record.days[day] and math.min(record.days[day], record.cur) or record.cur
    end
    for stamp in pairs(record.days) do
        if stamp < day - HISTORY_DAYS then record.days[stamp] = nil end
    end
    records[itemID] = record
    CW.Invalidate()
end

function CW.PriceInfo(itemID)
    local record = store()[itemID]
    if not record then return nil end
    local values, oldest = {}, today() - HISTORY_DAYS
    for stamp, value in pairs(record.days or {}) do
        if stamp >= oldest then values[#values + 1] = value end
    end
    table.sort(values)
    local market
    if #values > 0 then
        local middle = math.floor((#values + 1) / 2)
        market = #values % 2 == 1 and values[middle] or math.floor((values[middle] + values[middle + 1]) / 2)
    end
    return {cur = record.cur, qty = record.qty or 0, t = record.t or 0, market = market, days = #values}
end

-- The price per item Coinwise would list at, or nil when it doesn't know enough.
function CW.PostPrice(itemID, vendorEach)
    local info = CW.PriceInfo(itemID)
    if not info then return nil, nil end
    local fresh = time() - info.t < 3 * 3600
    local current = fresh and info.cur or nil
    local market = info.market
    local price
    if current then
        price = current - 1
        if market and info.days >= 3 then
            -- Someone dumping far below normal: don't follow them down.
            if price < market * 0.6 then price = math.floor(market * 0.85) end
            -- Only overpriced listings left: list near the usual price instead.
            if price > market * 2 then price = math.floor(market * 1.5) end
        end
    elseif market then
        -- Nobody is selling right now, so there's room above the usual price.
        price = math.floor(market * (fresh and 1.15 or 1))
    end
    if not price then return nil, info end
    -- Never list for so little that the vendor would have been as good.
    local floor = math.ceil((vendorEach or 0) * 1.25 / 0.95)
    return math.max(price, floor, 1), info
end
