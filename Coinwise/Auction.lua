local _, CW = ...

-- Two auction house APIs exist across client flavors:
--   modern: C_AuctionHouse (search by item, PostItem/PostCommodity)
--   legacy: QueryAuctionItems / PostAuction (the original Classic auction house)
-- Coinwise uses whichever this client has.

local AH = {open = false, state = "idle", queue = {}, posted = 0, deposits = 0}
CW.AH = AH

local modern = C_AuctionHouse and C_AuctionHouse.PostItem and C_AuctionHouse.SendSearchQuery
    and ItemLocation and true or false
local legacy = not modern and QueryAuctionItems and PostAuction and true or false
AH.supported = modern or legacy

local skipped = {}
local check -- the price lookup in flight
local pending -- a post the auction house asked her to confirm
local CHECK_TIMEOUT, STALE_AFTER, THROTTLE_WAIT = 6, 30 * 60, 0.25

local function duration()
    return CoinwiseDB.settings.duration or 2
end

-- Modern auction houses only accept whole silver; anything cheaper can't be listed.
local function roundPrice(unit)
    if not unit then return nil end
    if modern then
        unit = math.floor(unit / 100) * 100
        return unit >= 100 and unit or nil
    end
    return math.max(1, math.floor(unit))
end

---------------------------------------------------------------------------
-- Price checks
---------------------------------------------------------------------------

local function finishCheck(cheapest, quantity)
    local job = check
    if not job then return end
    check = nil
    CW.RecordPrice(job.itemID, cheapest, quantity)
    C_Timer.After(0.1, job.done)
end

local function isCommodity(bag, slot)
    if not (C_AuctionHouse.GetItemCommodityStatus and Enum and Enum.ItemCommodityStatus) then return false end
    local ok, status = pcall(C_AuctionHouse.GetItemCommodityStatus, ItemLocation:CreateFromBagAndSlot(bag, slot))
    return ok and status == Enum.ItemCommodityStatus.Commodity
end

-- The key from the bag slot carries the item level, so gear is priced against the
-- same version of the item. MakeItemKey(itemID) alone would use item level 0.
local function keyFor(job)
    if C_AuctionHouse.GetItemKeyFromItem then
        local ok, key = pcall(C_AuctionHouse.GetItemKeyFromItem, ItemLocation:CreateFromBagAndSlot(job.bag, job.slot))
        if ok and key then return key end
    end
    return C_AuctionHouse.MakeItemKey(job.itemID)
end

local function sendModern(job)
    job.key = keyFor(job)
    job.commodity = isCommodity(job.bag, job.slot)
    local sorts = {}
    if Enum and Enum.AuctionHouseSortOrder then
        sorts[1] = {sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false}
    end
    local search = C_AuctionHouse.SendSellSearchQuery or C_AuctionHouse.SendSearchQuery
    return pcall(search, job.key, sorts, true)
end

-- Searches share a server throttle; a search sent while it is busy is dropped.
local function throttleReady()
    return not C_AuctionHouse.IsThrottledMessageSystemReady or C_AuctionHouse.IsThrottledMessageSystemReady()
end

local function sendLegacy(job)
    local info = CW.Item(job.itemID)
    if not info then return false end
    local function send()
        if check ~= job then return end
        if not CanSendAuctionQuery() then return C_Timer.After(0.2, send) end
        job.sent = true
        if not pcall(QueryAuctionItems, info.name, nil, nil, 0, false, -1, false, true, nil) then
            pcall(QueryAuctionItems, info.name, nil, nil, 0, false, nil, false, true, nil)
        end
    end
    send()
    return true
end

CW.On("COMMODITY_SEARCH_RESULTS_UPDATED", function(_, itemID)
    if not check or check.itemID ~= itemID then return end
    local cheapest, quantity = nil, 0
    for index = 1, C_AuctionHouse.GetNumCommoditySearchResults(itemID) or 0 do
        local row = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, index)
        if row and row.unitPrice then
            local others = (row.quantity or 0) - (row.numOwnerItems or 0)
            if others > 0 then
                quantity = quantity + others
                cheapest = cheapest and math.min(cheapest, row.unitPrice) or row.unitPrice
            end
        end
    end
    finishCheck(cheapest, quantity)
end)

CW.On("ITEM_SEARCH_RESULTS_UPDATED", function(_, itemKey)
    if not check or not itemKey or itemKey.itemID ~= check.itemID then return end
    local cheapest, quantity = nil, 0
    for index = 1, C_AuctionHouse.GetNumItemSearchResults(itemKey) or 0 do
        local row = C_AuctionHouse.GetItemSearchResultInfo(itemKey, index)
        if row and row.buyoutAmount and row.buyoutAmount > 0 and not row.containsOwnerItem then
            quantity = quantity + (row.quantity or 1)
            cheapest = cheapest and math.min(cheapest, row.buyoutAmount) or row.buyoutAmount
        end
    end
    finishCheck(cheapest, quantity)
end)

CW.On("AUCTION_ITEM_LIST_UPDATE", function()
    if not check or not check.sent then return end
    local me = UnitName("player")
    local cheapest, quantity = nil, 0
    for index = 1, GetNumAuctionItems("list") or 0 do
        local _, _, count, _, _, _, _, _, _, buyout, _, _, _, owner, _, _, itemID = GetAuctionItemInfo("list", index)
        if itemID == check.itemID and buyout and buyout > 0 and owner ~= me then
            count = math.max(count or 1, 1)
            quantity = quantity + count
            local unit = buyout / count
            cheapest = cheapest and math.min(cheapest, unit) or unit
        end
    end
    finishCheck(cheapest, quantity)
end)

local nextCheck

local function failCheck(job)
    if check ~= job then return end
    check = nil
    AH.failedChecks = AH.failedChecks + 1
    nextCheck()
end

local function startCheck(job)
    if check ~= job or not AH.open then return end
    if modern and not throttleReady() then
        job.waited = (job.waited or 0) + THROTTLE_WAIT
        if job.waited > CHECK_TIMEOUT then return failCheck(job) end
        return C_Timer.After(THROTTLE_WAIT, function() startCheck(job) end)
    end
    local started = modern and sendModern(job) or (legacy and sendLegacy(job))
    if not started then
        check = nil
        return nextCheck()
    end
    C_Timer.After(CHECK_TIMEOUT, function() failCheck(job) end)
end

nextCheck = function()
    if not AH.open or not AH.jobs then return end
    AH.jobIndex = AH.jobIndex + 1
    local job = AH.jobs[AH.jobIndex]
    CW.Refresh()
    if not job then
        AH.jobs = nil
        return AH.BuildQueue()
    end
    check = job
    job.done = nextCheck
    startCheck(job)
end

-- Looks up the current price of every bag item that might be worth auctioning.
function AH.CheckPrices(force)
    if not AH.open or not AH.supported or AH.jobs then return end
    local jobs = {}
    for _, group in ipairs(CW.Groups()) do
        local decision = group.decision
        if decision.cat and not group.bound and (decision.choice == "auto" or decision.choice == "auction") then
            local prices = CW.PriceInfo(group.itemID)
            if force or not prices or time() - prices.t > STALE_AFTER then
                local first = group.slots[1]
                jobs[#jobs + 1] = {itemID = group.itemID, bag = first.bag, slot = first.slot}
            end
        end
    end
    AH.jobs, AH.jobIndex, AH.failedChecks = jobs, 0, 0
    AH.state = "checking"
    nextCheck()
end

function AH.Progress()
    if not AH.jobs then return nil end
    return math.min(AH.jobIndex, #AH.jobs), #AH.jobs
end

---------------------------------------------------------------------------
-- Posting
---------------------------------------------------------------------------

function AH.BuildQueue()
    local queue = {}
    for _, group in ipairs(CW.Groups()) do
        local decision = group.decision
        local unit = decision.action == "auction" and roundPrice(decision.unit)
        if unit and not skipped[group.itemID] then
            for _, entry in ipairs(group.slots) do
                if not entry.locked then
                    queue[#queue + 1] = {
                        itemID = group.itemID, bag = entry.bag, slot = entry.slot, count = entry.count,
                        unit = unit, name = decision.info.name, link = decision.info.link,
                    }
                end
            end
        end
    end
    AH.queue = queue
    AH.state = #queue > 0 and "ready" or "done"
    CW.Refresh()
end

function AH.Current()
    return (AH.state == "ready" or AH.state == "confirm") and AH.queue[1] or nil
end

local function dropItem(itemID)
    pending = nil
    for index = #AH.queue, 1, -1 do
        if AH.queue[index].itemID == itemID then table.remove(AH.queue, index) end
    end
    AH.state = #AH.queue > 0 and "ready" or "done"
    CW.Refresh()
end

function AH.Skip()
    local job = AH.Current()
    if not job then return end
    skipped[job.itemID] = true
    dropItem(job.itemID)
end

function AH.NeverSell()
    local job = AH.Current()
    if not job then return end
    CoinwiseDB.items[job.itemID] = "keep"
    CW.Say((job.link or job.name) .. " will always be kept. Change it in the bag list any time.")
    dropItem(job.itemID)
    CW.Invalidate()
end

local function legacyDeposit(count, bid, buyout)
    if CalculateAuctionDeposit then
        local ok, value = pcall(CalculateAuctionDeposit, duration(), count, 1)
        if ok and type(value) == "number" then return value end
    end
    if GetAuctionDeposit then
        local ok, value = pcall(GetAuctionDeposit, duration(), bid, buyout, count, 1)
        if ok and type(value) == "number" then return value end
    end
    return nil
end

-- PostItem and PostCommodity return true when the auction house wants the post
-- confirmed (for example, a price far from the going rate). Nothing is listed until
-- the matching Confirm call is made with the same arguments, so hand that back.
local function postModern(job, count)
    local location = ItemLocation:CreateFromBagAndSlot(job.bag, job.slot)
    local length = duration()
    if isCommodity(job.bag, job.slot) then
        local deposit = C_AuctionHouse.CalculateCommodityDeposit(job.itemID, length, count)
        if deposit and deposit > GetMoney() then return false, "You don't have enough gold for the deposit." end
        if C_AuctionHouse.PostCommodity(location, length, count, job.unit) then
            return true, deposit, function() C_AuctionHouse.ConfirmPostCommodity(location, length, count, job.unit) end
        end
        return true, deposit
    end
    local deposit = C_AuctionHouse.CalculateItemDeposit(location, length, count)
    if deposit and deposit > GetMoney() then return false, "You don't have enough gold for the deposit." end
    if C_AuctionHouse.PostItem(location, length, count, nil, job.unit) then
        return true, deposit, function() C_AuctionHouse.ConfirmPostItem(location, length, count, nil, job.unit) end
    end
    return true, deposit
end

local function postLegacy(job, count)
    ClearCursor()
    CW.PickupItem(job.bag, job.slot)
    ClickAuctionSellItemButton()
    ClearCursor()
    if not GetAuctionSellItemInfo() then return false, "The auction house didn't accept the item." end
    local buyout = job.unit * count
    local bid = math.max(1, math.floor(buyout * 0.95))
    local deposit = legacyDeposit(count, bid, buyout)
    if deposit and deposit > GetMoney() then
        ClickAuctionSellItemButton()
        CW.PickupItem(job.bag, job.slot)
        return false, "You don't have enough gold for the deposit."
    end
    PostAuction(bid, buyout, duration(), count, 1)
    return true, deposit
end

local function legacyPutBack(job)
    if legacy and GetAuctionSellItemInfo() then
        ClearCursor()
        ClickAuctionSellItemButton()
        CW.PickupItem(job.bag, job.slot)
        ClearCursor()
    end
end

-- Waits for the posted item to leave her bags, then moves on to the next one.
local function awaitPost(job, count, deposit)
    AH.state, AH.message = "posting", nil
    local function settle(final)
        if AH.state ~= "posting" then return end
        local still = CW.SlotItem(job.bag, job.slot)
        local waiting = (legacy and GetAuctionSellItemInfo())
            or (still and still.itemID == job.itemID and (still.stackCount or 1) == count)
        if waiting and not final then return C_Timer.After(2, function() settle(true) end) end
        table.remove(AH.queue, 1)
        if waiting then
            legacyPutBack(job)
            skipped[job.itemID] = true
            AH.message = (job.link or job.name) .. " didn't post. Skipped for now."
        else
            AH.posted = AH.posted + 1
            AH.deposits = AH.deposits + (deposit or 0)
        end
        AH.state = #AH.queue > 0 and "ready" or "done"
        CW.Refresh()
    end
    C_Timer.After(1, function() settle(false) end)
    CW.Refresh()
end

local function slotStillHolds(job)
    local now = CW.SlotItem(job.bag, job.slot)
    if not now or now.itemID ~= job.itemID or now.isLocked then return nil end
    return now
end

-- Called from her click: Blizzard only allows posting from a real click.
function AH.PostNext()
    if AH.state ~= "ready" then return end
    local job = AH.Current()
    if not job then return end
    local now = slotStillHolds(job)
    if not now then
        table.remove(AH.queue, 1)
        AH.state = #AH.queue > 0 and "ready" or "done"
        return CW.Refresh()
    end
    local count = now.stackCount or job.count
    local ok, result, deposit, confirm = pcall(modern and postModern or postLegacy, job, count)
    if not ok or not result then
        AH.message = (ok and deposit) or "Couldn't post that item."
        if not ok then legacyPutBack(job) end
        return CW.Refresh()
    end
    if confirm then
        pending = {job = job, count = count, deposit = deposit, confirm = confirm}
        AH.state, AH.message = "confirm", nil
        return CW.Refresh()
    end
    awaitPost(job, count, deposit)
end

function AH.Pending()
    return AH.state == "confirm" and pending or nil
end

-- Her second click, when the auction house asked to confirm the price.
function AH.ConfirmPost()
    local post = pending
    if AH.state ~= "confirm" or not post or AH.queue[1] ~= post.job then return end
    pending = nil
    if not slotStillHolds(post.job) or not pcall(post.confirm) then
        table.remove(AH.queue, 1)
        AH.state = #AH.queue > 0 and "ready" or "done"
        AH.message = (post.job.link or post.job.name) .. " didn't post."
        return CW.Refresh()
    end
    awaitPost(post.job, post.count, post.deposit)
end

---------------------------------------------------------------------------
-- Open and close
---------------------------------------------------------------------------

CW.On("AUCTION_HOUSE_SHOW", function()
    AH.open, AH.posted, AH.deposits, AH.message = true, 0, 0, nil
    wipe(skipped)
    if CoinwiseDB.settings.autoOpen and CW.UI then CW.UI.Show() end
    if not AH.supported then
        AH.state = "unsupported"
        return CW.Refresh()
    end
    -- Give the auction house a moment to finish opening before searching.
    C_Timer.After(0.5, function() AH.CheckPrices(false) end)
    CW.Refresh()
end)

CW.On("AUCTION_HOUSE_CLOSED", function()
    if not AH.open then return end
    AH.open, AH.state, AH.jobs, AH.queue = false, "idle", nil, {}
    check, pending = nil, nil
    if AH.posted > 0 then
        CW.Say(string.format("Posted %d auction%s. Deposits paid: %s. Sold items' gold arrives in your mailbox.",
            AH.posted, AH.posted == 1 and "" or "s", CW.Money(AH.deposits)))
    end
    if CW.UI then CW.UI.AutoHide() end
    CW.Refresh()
end)
