local _, CW = ...

local Vendor = {open = false}
CW.Vendor = Vendor
local job

-- Bag slots Coinwise would sell to a vendor right now.
function Vendor.Pending(junkOnly)
    local list, total = {}, 0
    for _, group in ipairs(CW.Groups()) do
        local decision = group.decision
        if decision.action == "vendor" and (not junkOnly or decision.cat == "junk") then
            for _, entry in ipairs(group.slots) do
                if not entry.locked then
                    list[#list + 1] = entry
                    total = total + (decision.info.sellPrice or 0) * entry.count
                end
            end
        end
    end
    return list, total
end

function Vendor.Busy()
    return job ~= nil
end

local function merchantOpen()
    return Vendor.open and (not MerchantFrame or MerchantFrame:IsShown())
end

local function finish()
    if not job then return end
    local finished = job
    job = nil
    C_Timer.After(0.6, function()
        local earned = GetMoney() - finished.money
        if finished.sold > 0 then
            Vendor.lastResult = string.format("Sold %d item%s for %s.", finished.sold,
                finished.sold == 1 and "" or "s", CW.Money(math.max(earned, 0)))
            CW.Say(Vendor.lastResult)
        end
        CW.Invalidate()
    end)
    CW.Refresh()
end

-- Sells one slot every few frames, and stops as soon as the merchant closes so a
-- click never turns into "use item".
function Vendor.Sell(junkOnly)
    if job or not merchantOpen() then return end
    local list = Vendor.Pending(junkOnly)
    if #list == 0 then return end
    job = {list = list, index = 0, sold = 0, money = GetMoney()}
    CW.Refresh()
    local function step()
        if not job then return end
        if not merchantOpen() then return finish() end
        job.index = job.index + 1
        local entry = job.list[job.index]
        if not entry then return finish() end
        local now = CW.SlotItem(entry.bag, entry.slot)
        if now and now.itemID == entry.itemID and not now.isLocked then
            CW.UseItem(entry.bag, entry.slot)
            job.sold = job.sold + 1
        end
        C_Timer.After(0.15, step)
    end
    step()
end

CW.On("MERCHANT_SHOW", function()
    Vendor.open, Vendor.lastResult = true, nil
    if CoinwiseDB.settings.autoOpen and CW.UI then CW.UI.Show() end
    if CoinwiseDB.settings.autoSellJunk then
        C_Timer.After(0.3, function() Vendor.Sell(true) end)
    end
    CW.Refresh()
end)

CW.On("MERCHANT_CLOSED", function()
    Vendor.open = false
    if CW.UI then CW.UI.AutoHide() end
    CW.Refresh()
end)
