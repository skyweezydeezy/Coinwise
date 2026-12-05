local _, CW = ...

-- A small public API so other addons (such as Stashwise) can show Coinwise's
-- keep / vendor / auction decision for each bag slot. It is the only global
-- Coinwise creates besides its SavedVariables, slash command and frames.
--
--   local api = CoinwiseAPI
--   if api and api.version >= 1 and api.IsReady() then
--       local d = api.GetSlotDecision(bag, slot)
--       -- d.action  "auction", "vendor" or "keep"
--       -- d.value   copper this slot's stack should earn by that action (0 for keep)
--       -- d.vendorEach, d.auctionEach   copper per item (auctionEach nil when unknown)
--       -- d.reason  one line explaining why, d.chosen true when she picked it by hand
--       -- d.needsPrice  true when an auction house visit would help
--   end
--   api.RegisterCallback(function() ... end)   -- after decisions may have changed
--   api.SetItemChoice(itemID, "keep" | "vendor" | "auction" | "auto" | nil)

local API = {version = 1}

local slotIndex, indexedFrom = {}, nil

local function slotKey(bag, slot)
    return bag * 1000 + slot
end

-- Maps each occupied slot to its item group, rebuilding only when Coinwise did.
local function index()
    local groups = CW.Groups()
    if groups ~= indexedFrom then
        slotIndex, indexedFrom = {}, groups
        for _, group in ipairs(groups) do
            for _, entry in ipairs(group.slots) do
                slotIndex[slotKey(entry.bag, entry.slot)] = {group = group, entry = entry}
            end
        end
    end
    return slotIndex
end

function API.IsReady()
    return CW.ready == true
end

function API.GetSlotDecision(bag, slot)
    if not CW.ready then return nil end
    local found = index()[slotKey(bag, slot)]
    if not found then return nil end
    local group, entry = found.group, found.entry
    local d = group.decision
    local vendorEach = d.info and d.info.sellPrice or 0
    if group.noValue then vendorEach = 0 end
    local count = entry.count or 1
    local value = 0
    if d.action == "auction" then
        value = (d.unit or 0) * count
    elseif d.action == "vendor" then
        value = vendorEach * count
    end
    return {
        action = d.action,
        value = value,
        vendorEach = vendorEach,
        auctionEach = d.unit or (d.prices and d.prices.market) or nil,
        reason = d.reason,
        chosen = d.override ~= nil,
        needsPrice = d.needsPrice and true or false,
        category = d.cat,
    }
end

function API.SetItemChoice(itemID, choice)
    if not CW.ready or type(itemID) ~= "number" then return false end
    if choice ~= nil and not CW.CHOICE_LABEL[choice] then return false end
    CoinwiseDB.items[itemID] = choice
    CW.AfterChoiceChange()
    return true
end

function API.Toggle()
    if CW.UI then CW.UI.Toggle() end
end

local listeners, notifiedAt = {}, nil

function API.RegisterCallback(callback)
    if type(callback) == "function" then listeners[#listeners + 1] = callback end
end

function CW.NotifyListeners()
    if notifiedAt == CW.generation then return end
    notifiedAt = CW.generation
    for _, callback in ipairs(listeners) do
        local ok, problem = pcall(callback)
        if not ok then geterrorhandler()(problem) end
    end
end

CoinwiseAPI = API
