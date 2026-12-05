local _, CW = ...

local UI = {}
CW.UI = UI

local frame, launcher
local rows, settingRows = {}, {}
local view, offset, PAGE = "bags", 0, 8
local openedByHand = false
local confirmReset = false

local ACTION_LABEL = {auction = "Auction", vendor = "Vendor", keep = "Keep"}
local ACTION_COLOR = {
    auction = {0.38, 0.94, 0.84},
    vendor = {0.95, 0.76, 0.30},
    keep = {0.62, 0.64, 0.68},
}
local CONTEXT_TITLE = {auction = "AUCTION HOUSE", vendor = "VENDOR", mail = "MAILBOX", bags = "YOUR BAGS"}

---------------------------------------------------------------------------
-- Widgets
---------------------------------------------------------------------------

local function label(parent, font, x, y, value)
    local output = parent:CreateFontString(nil, "OVERLAY", font)
    output:SetPoint("TOPLEFT", x, y)
    output:SetJustifyH("LEFT")
    output:SetText(value or "")
    return output
end

local function fill(parent, layer, r, g, b, a)
    local texture = parent:CreateTexture(nil, layer)
    texture:SetAllPoints()
    texture:SetColorTexture(r, g, b, a)
    return texture
end

local function button(parent, x, y, width, height, title, action, font)
    local control = CreateFrame("Button", nil, parent)
    control:SetPoint("TOPLEFT", x, y)
    control:SetSize(width, height)
    control.background = fill(control, "BACKGROUND", 0.13, 0.11, 0.08, 1)
    control:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight2", "ADD")
    control:SetNormalFontObject(font or GameFontHighlightSmall)
    control:SetDisabledFontObject(GameFontDisableSmall)
    control:SetText(title or "")
    control:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    control:SetScript("OnClick", function(self, mouseButton)
        if self.action then self.action(self, mouseButton) end
    end)
    control.action = action
    return control
end

local function tooltip(owner, lines)
    owner:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        for index, line in ipairs(type(lines) == "function" and lines(self) or lines) do
            if index == 1 then GameTooltip:AddLine(line, 1, 0.82, 0) else GameTooltip:AddLine(line, 1, 1, 1, true) end
        end
        GameTooltip:Show()
    end)
    owner:SetScript("OnLeave", function(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end)
end

local function ago(stamp)
    local minutes = math.floor((time() - stamp) / 60)
    if minutes < 1 then return "just now" end
    if minutes < 60 then return minutes .. " min ago" end
    if minutes < 48 * 60 then return math.floor(minutes / 60) .. " hours ago" end
    return math.floor(minutes / 1440) .. " days ago"
end

function UI.Context()
    if CW.AH.open then return "auction" end
    if CW.Vendor.open then return "vendor" end
    if CW.Mail.open then return "mail" end
    return "bags"
end

---------------------------------------------------------------------------
-- Top section: the one big button
---------------------------------------------------------------------------

local function plural(count, word)
    return string.format("%d %s%s", count, word, count == 1 and "" or "s")
end

local function bagSummary()
    local sell, sellValue, auction, auctionValue, unpriced = 0, 0, 0, 0, 0
    for _, group in ipairs(CW.Groups()) do
        local decision = group.decision
        if decision.action == "vendor" then
            sell, sellValue = sell + 1, sellValue + (decision.vendor or 0)
        elseif decision.action == "auction" then
            auction, auctionValue = auction + 1, auctionValue + group.value
        elseif decision.needsPrice then
            unpriced = unpriced + 1
        end
    end
    return sell, sellValue, auction, auctionValue, unpriced
end

local function drawAction()
    local context = UI.Context()
    local big, first, second, status = frame.big, frame.first, frame.second, frame.status
    frame.subtitle:SetText(CONTEXT_TITLE[context])
    first:Hide()
    second:Hide()
    big:Enable()
    big.action = nil

    if context == "auction" then
        local AH = CW.AH
        if AH.state == "unsupported" then
            big:SetText("This auction house isn't supported yet")
            big:Disable()
            status:SetText("Coinwise can still sell to vendors and empty your mailbox.")
        elseif AH.state == "checking" then
            local done, total = AH.Progress()
            big:SetText(total and total > 0 and string.format("Checking prices… %d of %d", done, total) or "Checking prices…")
            big:Disable()
            status:SetText("Looking up what your items sell for. This takes a few seconds.")
        elseif AH.state == "posting" then
            big:SetText("Posting…")
            big:Disable()
            status:SetText("")
        elseif AH.state == "confirm" and AH.Pending() then
            local post = AH.Pending()
            big:SetText(string.format("Confirm %s%s for %s", post.job.name, post.count > 1 and (" x" .. post.count) or "",
                CW.Money(post.job.unit * post.count)))
            big.action = AH.ConfirmPost
            first:SetText("Skip for now")
            first.action = AH.Skip
            first:Show()
            status:SetText("The auction house wants a second click for this price. Click again to post it, or skip it.")
        elseif AH.state == "ready" and AH.Current() then
            local job = AH.Current()
            local now = CW.SlotItem(job.bag, job.slot)
            local count = now and now.stackCount or job.count
            big:SetText(string.format("Post %s%s for %s", job.name, count > 1 and (" x" .. count) or "",
                CW.Money(job.unit * count)))
            big.action = AH.PostNext
            first:SetText("Skip for now")
            first.action = AH.Skip
            first:Show()
            second:SetText("Never sell this")
            second.action = AH.NeverSell
            second:Show()
            status:SetText(AH.message or string.format("Click the big button once per auction. %s left. Posted %d.",
                plural(#AH.queue, "auction"), AH.posted))
        else
            big:SetText(AH.posted > 0 and "All done!" or "Nothing worth auctioning right now")
            big:Disable()
            first:SetText("Check prices again")
            first.action = function() CW.AH.CheckPrices(true) end
            first:Show()
            local note = AH.posted > 0 and string.format("Posted %s. Deposits paid: %s. Gold from sales arrives by mail.",
                plural(AH.posted, "auction"), CW.Money(AH.deposits)) or "Coinwise found nothing that sells for more here than at a vendor."
            if AH.failedChecks and AH.failedChecks > 0 then
                note = note .. string.format(" %d price check%s didn't answer.", AH.failedChecks, AH.failedChecks == 1 and "" or "s")
            end
            status:SetText(AH.message or note)
        end
    elseif context == "vendor" then
        if CW.Vendor.Busy() then
            big:SetText("Selling…")
            big:Disable()
        else
            local list, total = CW.Vendor.Pending(false)
            if #list > 0 then
                big:SetText(string.format("Sell %s for %s", plural(#list, "item"), CW.Money(total)))
                big.action = function() CW.Vendor.Sell(false) end
            else
                big:SetText("Nothing to sell")
                big:Disable()
            end
        end
        status:SetText(CW.Vendor.lastResult or "Everything marked Vendor below is sold. You can buy items back from the vendor's Buyback tab.")
    elseif context == "mail" then
        if CW.Mail.Busy() then
            big:SetText("Collecting…")
            big:Disable()
        else
            local count = CW.Mail.Count()
            if count > 0 then
                big:SetText(string.format("Collect all mail (%d)", count))
                big.action = CW.Mail.CollectAll
            else
                big:SetText("Nothing to collect")
                big:Disable()
            end
        end
        status:SetText(CW.Mail.lastResult or "Takes gold and items from your mail. Cash-on-delivery mail is left alone.")
    else
        big:SetText("Visit a vendor, auction house or mailbox")
        big:Disable()
        local sell, sellValue, auction, auctionValue, unpriced = bagSummary()
        local parts = {}
        if sell > 0 then parts[#parts + 1] = string.format("Vendor %s for %s.", plural(sell, "item"), CW.Money(sellValue)) end
        if auction > 0 then parts[#parts + 1] = string.format("Auction %s for about %s.", plural(auction, "item"), CW.Money(auctionValue)) end
        if unpriced > 0 then parts[#parts + 1] = string.format("%s need an auction house price check.", plural(unpriced, "item")) end
        status:SetText(#parts > 0 and table.concat(parts, " ") or "Nothing to sell right now.")
    end
end

---------------------------------------------------------------------------
-- Bag list
---------------------------------------------------------------------------

function CW.AfterChoiceChange()
    CW.Invalidate()
    local AH = CW.AH
    if AH.open and (AH.state == "ready" or AH.state == "done") then
        C_Timer.After(0.1, function() AH.CheckPrices(false) end)
    end
end

local function cycleItem(row, mouseButton)
    local group = row:GetParent().group
    if not group or not group.decision.cat then return end
    if mouseButton == "RightButton" then
        CoinwiseDB.items[group.itemID] = nil
    else
        local nextChoice = {keep = "vendor", vendor = "auction", auction = "keep"}
        CoinwiseDB.items[group.itemID] = nextChoice[group.decision.action] or "keep"
    end
    CW.AfterChoiceChange()
end

local function rowTooltip(row)
    local group = row.group
    if not group then return end
    local first = group.slots[1]
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetBagItem(first.bag, first.slot)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Coinwise: " .. (group.decision.reason or ""), 0.95, 0.76, 0.3, true)
    local prices = group.decision.prices
    if prices and prices.t > 0 then
        local text = prices.cur and ("Cheapest listing: " .. CW.Money(prices.cur) .. " each")
            or "Nobody had it listed"
        GameTooltip:AddLine(text .. " (checked " .. ago(prices.t) .. ")", 0.8, 0.8, 0.8, true)
        if prices.market and prices.days > 1 then
            GameTooltip:AddLine(string.format("Usual price: %s each (%d days of checks)", CW.Money(prices.market), prices.days), 0.8, 0.8, 0.8, true)
        end
    end
    GameTooltip:Show()
end

local function drawRows()
    local groups = CW.Groups()
    offset = math.max(0, math.min(offset, #groups - PAGE))
    for index, row in ipairs(rows) do
        local group = groups[offset + index]
        row.group = group
        row:SetShown(group ~= nil)
        if group then
            local decision = group.decision
            local info = decision.info
            row.icon:SetTexture(group.icon or (info and info.texture) or "Interface\\Icons\\INV_Misc_QuestionMark")
            local name = info and info.name or "Loading…"
            if group.count > 1 then name = name .. "  x" .. group.count end
            row.name:SetText(name)
            local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[group.quality or (info and info.quality) or 1]
            if color then row.name:SetTextColor(color.r, color.g, color.b) else row.name:SetTextColor(1, 1, 1) end
            row.reason:SetText(decision.reason or "")
            local action = decision.action
            local tint = ACTION_COLOR[action]
            row.tag:SetText(ACTION_LABEL[action] .. (decision.override and " *" or ""))
            row.tag:GetFontString():SetTextColor(tint[1], tint[2], tint[3])
            row.tag:SetEnabled(decision.cat ~= nil)
        end
    end
    frame.prev:SetEnabled(offset > 0)
    frame.next:SetEnabled(offset + PAGE < #groups)
    frame.page:SetText(#groups == 0 and "Your bags are empty." or
        string.format("%d–%d of %d", offset + 1, math.min(offset + PAGE, #groups), #groups))
end

---------------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------------

local DURATION_LABEL = {"Short", "Medium", "Long"}
local PROFIT_STEPS = {0, 1000, 5000, 10000}

local function nextIn(list, value)
    for index, entry in ipairs(list) do
        if entry == value then return list[index % #list + 1] end
    end
    return list[1]
end

local function drawSettings()
    local settings = CoinwiseDB.settings
    for _, row in ipairs(settingRows) do
        if row.category then
            row.control:SetText(CW.CHOICE_LABEL[CW.Rule(row.category.key)])
        elseif row.setting == "autoSellJunk" or row.setting == "autoOpen" then
            row.control:SetText(settings[row.setting] and "On" or "Off")
        elseif row.setting == "duration" then
            row.control:SetText(DURATION_LABEL[settings.duration] or "Medium")
        elseif row.setting == "minProfit" then
            row.control:SetText(settings.minProfit > 0 and CW.Money(settings.minProfit) or "Any amount")
        end
    end
    frame.reset:SetText(confirmReset and "Click again to confirm" or "Forget my item-by-item choices")
end

local function createSettings(pane)
    label(pane, "GameFontNormal", 16, -4, "What to do with…")
    local y = -26
    local function addRow(title, help, onClick)
        local row = CreateFrame("Frame", nil, pane)
        row:SetPoint("TOPLEFT", 0, y)
        row:SetSize(360, 26)
        row.title = label(row, "GameFontHighlight", 16, -6, title)
        row.control = button(row, 224, -1, 122, 24, "", function()
            onClick(row)
            confirmReset = false
            CW.AfterChoiceChange()
        end)
        tooltip(row.control, help)
        settingRows[#settingRows + 1] = row
        y = y - 28
        return row
    end
    for _, category in ipairs(CW.CATEGORIES) do
        local row = addRow(category.label, function()
            local choice = CW.Rule(category.key)
            return {category.label, category.help, " ", CW.CHOICE_LABEL[choice] .. ": " .. CW.CHOICE_HELP[choice], " ",
                "Click to change."}
        end, function()
            CoinwiseDB.rules[category.key] = nextIn(CW.CHOICES, CW.Rule(category.key))
        end)
        row.category = category
    end
    y = y - 6
    addRow("Sell junk when I open a vendor", {"Sell junk automatically",
        "Gray items sell as soon as you talk to a vendor."}, function()
        CoinwiseDB.settings.autoSellJunk = not CoinwiseDB.settings.autoSellJunk
    end).setting = "autoSellJunk"
    addRow("Pop up at vendors, AH & mail", {"Open automatically",
        "Coinwise opens by itself at vendors, the auction house and mailboxes."}, function()
        CoinwiseDB.settings.autoOpen = not CoinwiseDB.settings.autoOpen
    end).setting = "autoOpen"
    addRow("Auction length", {"Auction length",
        "Longer auctions have more time to sell but cost a bigger deposit."}, function()
        CoinwiseDB.settings.duration = CoinwiseDB.settings.duration % 3 + 1
    end).setting = "duration"
    addRow("Auction only if it beats vendor by", {"Minimum extra gold",
        "With Best price, an item is only auctioned if it should earn at least this much more than a vendor pays."}, function()
        CoinwiseDB.settings.minProfit = nextIn(PROFIT_STEPS, CoinwiseDB.settings.minProfit)
    end).setting = "minProfit"

    frame.reset = button(pane, 14, y - 8, 332, 24, "", function()
        if confirmReset then
            wipe(CoinwiseDB.items)
            confirmReset = false
            CW.Say("Forgot every item-by-item choice. Your settings above still apply.")
            CW.AfterChoiceChange()
        else
            confirmReset = true
            drawSettings()
        end
    end)
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------

function UI.Draw()
    if not frame or not frame:IsShown() then return end
    local settingsView = view == "settings"
    frame.main:SetShown(not settingsView)
    frame.settings:SetShown(settingsView)
    frame.settingsButton:SetText(settingsView and "Back" or "Settings")
    if settingsView then
        frame.subtitle:SetText("SETTINGS")
        drawSettings()
    else
        drawAction()
        drawRows()
    end
end

local function savePosition(target, key)
    local x, y = target:GetCenter()
    local width, height = UIParent:GetSize()
    if x and y and width > 0 and height > 0 then CoinwiseDB[key] = {x = x / width, y = y / height} end
end

local function restorePosition(target, key, fallback)
    target:ClearAllPoints()
    local position = CoinwiseDB[key]
    if type(position) == "table" and type(position.x) == "number" and type(position.y) == "number"
        and position.x >= 0 and position.x <= 1 and position.y >= 0 and position.y <= 1 then
        target:SetPoint("CENTER", UIParent, "BOTTOMLEFT", position.x * UIParent:GetWidth(), position.y * UIParent:GetHeight())
    else
        fallback()
    end
end

local function createWindow()
    frame = CreateFrame("Frame", "CoinwiseFrame", UIParent, "BackdropTemplate")
    frame:SetSize(360, 494)
    frame:SetFrameStrata("HIGH")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1})
    frame:SetBackdropColor(0.07, 0.06, 0.045, 0.97)
    frame:SetBackdropBorderColor(0.55, 0.42, 0.18, 1)
    frame:Hide()
    restorePosition(frame, "window", function() frame:SetPoint("CENTER", UIParent, "CENTER", 260, 20) end)
    tinsert(UISpecialFrames, "CoinwiseFrame")
    frame:SetScript("OnShow", function() UI.Draw() end)
    frame:SetScript("OnHide", function()
        openedByHand, view, confirmReset = false, "bags", false
    end)

    local bar = CreateFrame("Frame", nil, frame)
    bar:SetPoint("TOPLEFT", 0, 0)
    bar:SetSize(220, 56)
    bar:EnableMouse(true)
    bar:RegisterForDrag("LeftButton")
    bar:SetScript("OnDragStart", function() frame:StartMoving() end)
    bar:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        savePosition(frame, "window")
    end)
    local title = label(bar, "GameFontNormalHuge", 15, -10, "COINWISE")
    title:SetTextColor(0.95, 0.76, 0.30)
    frame.subtitle = label(bar, "GameFontHighlightSmall", 16, -36, "")
    frame.settingsButton = button(frame, 236, -12, 80, 24, "Settings", function()
        view = view == "settings" and "bags" or "settings"
        confirmReset = false
        UI.Draw()
    end)
    button(frame, 322, -12, 24, 24, "X", function() frame:Hide() end)

    -- Main view.
    local main = CreateFrame("Frame", nil, frame)
    main:SetAllPoints()
    frame.main = main
    frame.big = button(main, 14, -62, 332, 40, "", nil, GameFontNormal)
    frame.big.background:SetColorTexture(0.30, 0.22, 0.07, 1)
    frame.first = button(main, 14, -108, 162, 22, "")
    frame.second = button(main, 184, -108, 162, 22, "")
    frame.status = label(main, "GameFontHighlightSmall", 16, -136)
    frame.status:SetSize(328, 28)
    frame.status:SetJustifyV("TOP")
    frame.status:SetTextColor(0.85, 0.85, 0.8)

    local divider = main:CreateTexture(nil, "ARTWORK")
    divider:SetPoint("TOPLEFT", 14, -168)
    divider:SetSize(332, 1)
    divider:SetColorTexture(0.55, 0.42, 0.18, 0.6)
    label(main, "GameFontNormalSmall", 16, -176, "YOUR BAGS")
    local hint = label(main, "GameFontDisableSmall", 120, -177, "Click a tag to change it")
    hint:SetWidth(226)
    hint:SetJustifyH("RIGHT")

    for index = 1, PAGE do
        local row = CreateFrame("Button", nil, main)
        row:SetPoint("TOPLEFT", 14, -194 - (index - 1) * 33)
        row:SetSize(332, 30)
        fill(row, "BACKGROUND", 0.11, 0.095, 0.07, 1)
        row:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight2", "ADD")
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetPoint("TOPLEFT", 3, -3)
        row.icon:SetSize(24, 24)
        row.name = label(row, "GameFontHighlightSmall", 33, -3)
        row.name:SetWidth(210)
        row.name:SetWordWrap(false)
        row.reason = label(row, "GameFontDisableSmall", 33, -16)
        row.reason:SetWidth(210)
        row.reason:SetWordWrap(false)
        row.tag = button(row, 248, -4, 80, 22, "", cycleItem)
        row.tag.background:SetColorTexture(0.18, 0.15, 0.10, 1)
        row:SetScript("OnEnter", rowTooltip)
        row:SetScript("OnLeave", function(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)
        tooltip(row.tag, {"Change what happens", "Left-click: Keep, Vendor or Auction for this item.",
            "Right-click: go back to your settings.", "A * means you picked it yourself."})
        rows[index] = row
    end
    main:EnableMouseWheel(true)
    main:SetScript("OnMouseWheel", function(_, delta)
        offset = offset - delta
        drawRows()
    end)
    frame.prev = button(main, 14, -460, 30, 22, "<", function() offset = offset - PAGE; drawRows() end)
    frame.next = button(main, 316, -460, 30, 22, ">", function() offset = offset + PAGE; drawRows() end)
    frame.page = label(main, "GameFontHighlightSmall", 48, -465)
    frame.page:SetWidth(264)
    frame.page:SetJustifyH("CENTER")

    -- Settings view.
    local settings = CreateFrame("Frame", nil, frame)
    settings:SetPoint("TOPLEFT", 0, -58)
    settings:SetSize(360, 430)
    frame.settings = settings
    createSettings(settings)
end

---------------------------------------------------------------------------
-- Minimap button
---------------------------------------------------------------------------

local function placeLauncher()
    restorePosition(launcher, "launcher", function()
        if Minimap then
            launcher:SetPoint("CENTER", Minimap, "CENTER", -Minimap:GetWidth() * 0.49, -Minimap:GetHeight() * 0.09)
        else
            launcher:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -175, -100)
        end
    end)
end

local function createLauncher()
    launcher = CreateFrame("Button", "CoinwiseLauncher", UIParent)
    launcher:SetSize(28, 28)
    launcher:SetFrameStrata("HIGH")
    launcher:SetClampedToScreen(true)
    launcher:SetMovable(true)
    launcher:EnableMouse(true)
    launcher:RegisterForClicks("LeftButtonUp")
    launcher:RegisterForDrag("LeftButton")

    local logo = launcher:CreateTexture(nil, "ARTWORK")
    logo:SetPoint("CENTER", 0, 1)
    logo:SetSize(19, 19)
    logo:SetTexture("Interface\\Icons\\INV_Misc_Coin_01")
    local mask = launcher:CreateMaskTexture()
    mask:SetAllPoints(logo)
    mask:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    logo:AddMaskTexture(mask)
    local rim = launcher:CreateTexture(nil, "OVERLAY")
    rim:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    rim:SetSize(49, 49)
    rim:SetPoint("TOPLEFT", 0, 0)
    launcher:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")

    launcher:SetScript("OnClick", function() UI.Toggle() end)
    launcher:SetScript("OnDragStart", function(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
        self:StartMoving()
    end)
    launcher:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        savePosition(self, "launcher")
        placeLauncher()
    end)
    tooltip(launcher, {"Coinwise", "Click to see what Coinwise will sell. Drag to move."})
    placeLauncher()
end

---------------------------------------------------------------------------
-- Public
---------------------------------------------------------------------------

function UI.Init()
    if frame then return end
    createWindow()
    createLauncher()
end

function UI.Show(byHand)
    if not frame then return end
    if byHand then openedByHand = true end
    frame:Show()
    UI.Draw()
end

-- Closes the window when she leaves a vendor, auction house or mailbox,
-- unless she opened it herself.
function UI.AutoHide()
    if frame and frame:IsShown() and not openedByHand and UI.Context() == "bags" then frame:Hide() end
end

function UI.Toggle()
    if frame and frame:IsShown() then frame:Hide() else UI.Show(true) end
end

SLASH_COINWISE1 = "/coinwise"
SLASH_COINWISE2 = "/cw"
SlashCmdList.COINWISE = function(message)
    local command = (message or ""):match("^%s*(%S*)"):lower()
    if command == "" then
        UI.Toggle()
    elseif command == "resetbutton" then
        CoinwiseDB.launcher = nil
        if launcher then placeLauncher() end
    elseif command == "resetwindow" then
        CoinwiseDB.window = nil
        if frame then restorePosition(frame, "window", function() frame:SetPoint("CENTER", UIParent, "CENTER", 260, 20) end) end
    else
        CW.Say("/cw opens Coinwise. /cw resetbutton and /cw resetwindow put them back where they started.")
    end
end
