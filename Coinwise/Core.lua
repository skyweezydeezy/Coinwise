local addonName, CW = ...

CW.ACCENT = "|cfff2c14e"

function CW.Say(message)
    print(CW.ACCENT .. "Coinwise|r  " .. message)
end

-- Values the client marks secret can't be compared or used; treat them as missing.
local function usable(value)
    return value ~= nil and not (issecretvalue and issecretvalue(value))
end
CW.Usable = usable

---------------------------------------------------------------------------
-- Money
---------------------------------------------------------------------------

function CW.Money(copper)
    copper = math.max(0, math.floor((copper or 0) + 0.5))
    local gold, silver, rest = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    local parts = {}
    if gold > 0 then parts[#parts + 1] = string.format("|cffffd700%dg|r", gold) end
    if silver > 0 then parts[#parts + 1] = string.format("|cffd8d8e0%ds|r", silver) end
    if gold == 0 and (rest > 0 or #parts == 0) then parts[#parts + 1] = string.format("|cffeda55f%dc|r", rest) end
    return table.concat(parts, " ")
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local handlers = {}
local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event, ...)
    for _, handler in ipairs(handlers[event]) do handler(event, ...) end
end)

-- Some events exist on only one client flavor; registering an unknown one is an error.
function CW.On(event, handler)
    if not handlers[event] then
        if not pcall(events.RegisterEvent, events, event) then return false end
        handlers[event] = {}
    end
    table.insert(handlers[event], handler)
    return true
end

---------------------------------------------------------------------------
-- Refresh scheduling
---------------------------------------------------------------------------

local refreshQueued, groupsDirty, groupsCache = false, true, nil
-- Counts every time bag decisions may have changed, so other addons only
-- hear about real changes (see API.lua).
CW.generation = 0

function CW.Refresh()
    if refreshQueued then return end
    refreshQueued = true
    C_Timer.After(0.05, function()
        refreshQueued = false
        if CW.UI then CW.UI.Draw() end
        if CW.NotifyListeners then CW.NotifyListeners() end
    end)
end

function CW.Invalidate()
    groupsDirty = true
    CW.generation = CW.generation + 1
    CW.Refresh()
end

---------------------------------------------------------------------------
-- Items
---------------------------------------------------------------------------

local getItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local itemCache = {}

function CW.Item(itemID)
    local cached = itemCache[itemID]
    if cached then return cached end
    local name, link, quality, itemLevel, _, itemType, subType, maxStack, equipLoc, texture,
        sellPrice, classID, subclassID, bindType = getItemInfo(itemID)
    if not name then
        if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
        return nil
    end
    cached = {
        name = name, link = link, quality = quality or 1, itemLevel = itemLevel,
        type = itemType, subType = subType, maxStack = maxStack or 1, equipLoc = equipLoc or "",
        texture = texture, sellPrice = sellPrice or 0, classID = classID, subclassID = subclassID,
        bindType = bindType,
    }
    itemCache[itemID] = cached
    return cached
end

---------------------------------------------------------------------------
-- Bags
---------------------------------------------------------------------------

local Container = C_Container or {}

function CW.NumSlots(bag)
    local count = (Container.GetContainerNumSlots or GetContainerNumSlots)(bag)
    return count or 0
end

function CW.SlotItem(bag, slot)
    if Container.GetContainerItemInfo then
        local info = Container.GetContainerItemInfo(bag, slot)
        if info and info.itemID then return info end
        return nil
    end
    local texture, count, locked, quality, _, _, link, _, noValue, itemID = GetContainerItemInfo(bag, slot)
    if not texture or not itemID then return nil end
    return {
        iconFileID = texture, stackCount = count, isLocked = locked, quality = quality,
        hyperlink = link, hasNoValue = noValue, itemID = itemID,
    }
end

function CW.UseItem(bag, slot)
    (Container.UseContainerItem or UseContainerItem)(bag, slot)
end

function CW.PickupItem(bag, slot)
    (Container.PickupContainerItem or PickupContainerItem)(bag, slot)
end

function CW.FreeSlots()
    local free = 0
    local getFree = Container.GetContainerNumFreeSlots or GetContainerNumFreeSlots
    for bag = 0, CW.LastBag() do
        local count, family = getFree(bag)
        if count and (family == 0 or family == nil) then free = free + count end
    end
    return free
end

function CW.LastBag()
    return NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
end

local boundTexts
local scanTip

local function isBoundLine(text)
    if not usable(text) then return false end
    if not boundTexts then
        boundTexts = {}
        for _, key in ipairs({"ITEM_SOULBOUND", "ITEM_ACCOUNTBOUND", "ITEM_BNETACCOUNTBOUND",
            "ITEM_ACCOUNTBOUND_UNTIL_EQUIP", "ITEM_BIND_QUEST"}) do
            if _G[key] then boundTexts[_G[key]] = true end
        end
    end
    return boundTexts[text] == true
end

local function boundByTooltip(bag, slot)
    if C_TooltipInfo and C_TooltipInfo.GetBagItem then
        local data = C_TooltipInfo.GetBagItem(bag, slot)
        for _, line in ipairs(data and data.lines or {}) do
            if isBoundLine(line.leftText) then return true end
        end
        return false
    end
    if not scanTip then
        scanTip = CreateFrame("GameTooltip", "CoinwiseScanTip", nil, "GameTooltipTemplate")
    end
    scanTip:SetOwner(WorldFrame, "ANCHOR_NONE")
    scanTip:ClearLines()
    scanTip:SetBagItem(bag, slot)
    for line = 2, math.min(scanTip:NumLines(), 6) do
        local text = _G["CoinwiseScanTipTextLeft" .. line]
        if text and isBoundLine(text:GetText()) then return true end
    end
    return false
end

-- Every occupied bag slot.
function CW.BagSlots()
    local list = {}
    for bag = 0, CW.LastBag() do
        for slot = 1, CW.NumSlots(bag) do
            local info = CW.SlotItem(bag, slot)
            if info then
                local bound = info.isBound
                if bound == nil then bound = boundByTooltip(bag, slot) end
                list[#list + 1] = {
                    bag = bag, slot = slot, itemID = info.itemID, link = info.hyperlink,
                    count = info.stackCount or 1, quality = info.quality, locked = info.isLocked,
                    bound = bound and true or false, noValue = info.hasNoValue, icon = info.iconFileID,
                }
            end
        end
    end
    return list
end

local actionOrder = {auction = 1, vendor = 2, keep = 3}

-- Bag contents grouped by item, each with Coinwise's decision attached.
function CW.Groups()
    if not groupsDirty and groupsCache then return groupsCache end
    local byKey, list = {}, {}
    for _, entry in ipairs(CW.BagSlots()) do
        local key = entry.itemID .. (entry.bound and ":b" or "")
        local group = byKey[key]
        if not group then
            group = {
                itemID = entry.itemID, link = entry.link, icon = entry.icon, quality = entry.quality,
                bound = entry.bound, noValue = entry.noValue, count = 0, slots = {},
            }
            byKey[key] = group
            list[#list + 1] = group
        end
        group.count = group.count + entry.count
        table.insert(group.slots, entry)
    end
    for _, group in ipairs(list) do
        group.decision = CW.Decide(group)
        local d = group.decision
        group.value = d.action == "auction" and (d.unit or 0) * group.count or d.vendor or 0
    end
    table.sort(list, function(a, b)
        local x, y = actionOrder[a.decision.action], actionOrder[b.decision.action]
        if x ~= y then return x < y end
        if a.value ~= b.value then return a.value > b.value end
        return a.itemID < b.itemID
    end)
    groupsCache, groupsDirty = list, false
    return list
end

---------------------------------------------------------------------------
-- Saved settings
---------------------------------------------------------------------------

local defaultSettings = {
    autoSellJunk = true,
    autoOpen = true,
    duration = 2,
    minProfit = 1000,
}

function CW.RealmKey()
    return (GetRealmName() or "?") .. "-" .. (UnitFactionGroup("player") or "Neutral")
end

CW.On("ADDON_LOADED", function(_, name)
    if name ~= addonName then return end
    if type(CoinwiseDB) ~= "table" then CoinwiseDB = {} end
    local db = CoinwiseDB
    db.rules = type(db.rules) == "table" and db.rules or {}
    db.items = type(db.items) == "table" and db.items or {}
    db.prices = type(db.prices) == "table" and db.prices or {}
    db.settings = type(db.settings) == "table" and db.settings or {}
    for key, value in pairs(defaultSettings) do
        if db.settings[key] == nil then db.settings[key] = value end
    end
    CW.ready = true
end)

CW.On("PLAYER_LOGIN", function()
    if CW.UI then CW.UI.Init() end
end)
CW.On("BAG_UPDATE_DELAYED", CW.Invalidate)
CW.On("GET_ITEM_INFO_RECEIVED", CW.Invalidate)
