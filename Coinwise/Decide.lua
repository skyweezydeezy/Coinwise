local _, CW = ...

-- What she can choose for each kind of item.
CW.CHOICES = {"auto", "keep", "vendor", "auction"}
CW.CHOICE_LABEL = {auto = "Best price", keep = "Keep", vendor = "Vendor", auction = "Auction"}
CW.CHOICE_HELP = {
    auto = "Coinwise compares the auction house with the vendor and picks whichever pays more.",
    keep = "Never sold.",
    vendor = "Always sold to vendors.",
    auction = "Always listed on the auction house when it has a price, otherwise kept.",
}

CW.CATEGORIES = {
    {key = "junk", label = "Junk (gray items)", default = "vendor",
        help = "Gray items only vendors buy."},
    {key = "materials", label = "Crafting materials", default = "auto",
        help = "Cloth, herbs, ore, leather, gems, enchanting dust and other trade goods."},
    {key = "gear", label = "Tradable gear", default = "auto",
        help = "Green or better armor and weapons that aren't soulbound."},
    {key = "whitegear", label = "Plain white gear", default = "auto",
        help = "White armor and weapons that aren't soulbound. Usually worth more at a vendor."},
    {key = "boundgear", label = "Soulbound gear in bags", default = "keep",
        help = "Armor and weapons only you can use. Vendors are the only buyers."},
    {key = "recipes", label = "Recipes & patterns", default = "auto",
        help = "Recipes, patterns, plans, formulas and schematics."},
    {key = "consumables", label = "Food, potions & scrolls", default = "keep",
        help = "Food, drink, potions, elixirs, scrolls and bandages."},
    {key = "bags", label = "Bags", default = "keep",
        help = "Spare bags and containers."},
    {key = "other", label = "Everything else", default = "keep",
        help = "Anything that doesn't fit above, such as pets, toys and odd trinkets."},
}

local categoryByKey = {}
for _, category in ipairs(CW.CATEGORIES) do categoryByKey[category.key] = category end

function CW.Rule(key)
    local choice = CoinwiseDB.rules[key]
    if choice and CW.CHOICE_LABEL[choice] then return choice end
    return categoryByKey[key] and categoryByKey[key].default or "keep"
end

-- Items Coinwise never touches, whatever the settings say.
local PROTECTED = {
    [6948] = true, -- Hearthstone
}

local CLASS = {
    consumable = 0, container = 1, weapon = 2, gem = 3, armor = 4, reagent = 5, projectile = 6,
    tradegoods = 7, enhancement = 8, recipe = 9, quiver = 11, quest = 12, key = 13,
}

function CW.Category(info, group)
    local class = info.classID
    if class == CLASS.quest or class == CLASS.key then return nil end
    if (group.quality or info.quality) == 0 then return "junk" end
    if class == CLASS.weapon or class == CLASS.armor then
        if group.bound then return "boundgear" end
        if (info.quality or 1) <= 1 then return "whitegear" end
        return "gear"
    end
    if class == CLASS.tradegoods or class == CLASS.gem or class == CLASS.enhancement then return "materials" end
    if class == CLASS.recipe then return "recipes" end
    if class == CLASS.consumable then return "consumables" end
    if class == CLASS.container then return "bags" end
    return "other"
end

-- Rough deposit before the auction house can tell us the real one.
function CW.EstimateDeposit(vendorEach, count)
    local length = CoinwiseDB.settings.duration or 2
    return math.floor((vendorEach or 0) * count * 0.15 * (length == 3 and 4 or length))
end

-- Decides what happens to one bag group: keep, vendor or auction.
function CW.Decide(group)
    local info = CW.Item(group.itemID)
    if not info then return {action = "keep", reason = "Loading item details…", vendor = 0} end
    local category
    if not PROTECTED[group.itemID] then category = CW.Category(info, group) end
    local decision = {info = info, cat = category, vendor = 0}
    local function keep(reason)
        decision.action, decision.reason = "keep", reason
        return decision
    end
    if not category then
        return keep(PROTECTED[group.itemID] and "Always kept" or "Quest or key item: always kept")
    end

    local override = CoinwiseDB.items[group.itemID]
    if override and not CW.CHOICE_LABEL[override] then override = nil end
    local choice = override or CW.Rule(category)
    decision.choice, decision.override = choice, override
    local vendorEach = info.sellPrice or 0
    local vendorTotal = vendorEach * group.count
    decision.vendor = vendorTotal
    local canVendor = vendorEach > 0 and not group.noValue
    local canAuction = not group.bound
    local why = override and "Your choice" or "Your settings"

    local function vendor(reason)
        if not canVendor then return keep("Vendors won't buy this") end
        decision.action, decision.reason = "vendor", reason
        return decision
    end

    if choice == "keep" then return keep(why .. ": keep") end
    if choice == "vendor" then return vendor(why .. ": vendor for " .. CW.Money(vendorTotal)) end

    local unit, prices
    if canAuction then unit, prices = CW.PostPrice(group.itemID, vendorEach) end
    decision.prices = prices
    local checked = prices and time() - prices.t < 24 * 3600

    if choice == "auction" then
        if not canAuction then return keep("Soulbound: can't be auctioned") end
        if not unit then
            decision.needsPrice = not checked
            return keep(checked and "Nobody is selling this, so there's no price to copy"
                or "Needs a price check at the auction house")
        end
        decision.action, decision.unit = "auction", unit
        decision.reason = string.format("%s: auction for about %s", why, CW.Money(unit * group.count))
        return decision
    end

    -- Best price.
    if not canAuction then return vendor("Soulbound: only vendors buy it, for " .. CW.Money(vendorTotal)) end
    if not unit then
        if checked then
            if (info.quality or 1) <= 1 then return vendor("Nobody sells this at auction; vendor pays " .. CW.Money(vendorTotal)) end
            return keep("Nobody sells this at auction yet, so it's kept to be safe")
        end
        decision.needsPrice = true
        return keep("Visit the auction house to check its price")
    end
    local auctionTotal = unit * group.count
    local net = auctionTotal * 0.95 - CW.EstimateDeposit(vendorEach, group.count)
    if net >= vendorTotal + (CoinwiseDB.settings.minProfit or 0) then
        decision.action, decision.unit = "auction", unit
        decision.reason = string.format("Auction about %s (vendor pays %s)", CW.Money(auctionTotal), CW.Money(vendorTotal))
        return decision
    end
    return vendor(string.format("Vendor pays %s; the auction house isn't worth it", CW.Money(vendorTotal)))
end
