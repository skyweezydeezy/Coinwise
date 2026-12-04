local _, CW = ...

local Mail = {open = false}
CW.Mail = Mail
local job
local MAX_ATTACHMENTS = ATTACHMENTS_MAX_RECEIVE or 16

-- Mail with gold or items that can be taken (cash-on-delivery mail is left alone).
local function collectable(index)
    local _, _, _, _, money, cod, _, hasItem = GetInboxHeaderInfo(index)
    if (cod or 0) > 0 then return false end
    return (money or 0) > 0 or (hasItem and true or false), money or 0, hasItem
end

function Mail.Count()
    local count = 0
    for index = 1, GetInboxNumItems() do
        if collectable(index) then count = count + 1 end
    end
    return count
end

function Mail.Busy()
    return job ~= nil
end

local function finish(note)
    if not job then return end
    local earned = GetMoney() - job.money
    local parts = {}
    if earned > 0 then parts[#parts + 1] = "Collected " .. CW.Money(earned) .. "." end
    if job.items > 0 then parts[#parts + 1] = string.format("Took %d item%s.", job.items, job.items == 1 and "" or "s") end
    if note then parts[#parts + 1] = note end
    Mail.lastResult = #parts > 0 and table.concat(parts, " ") or "Nothing to collect."
    CW.Say(Mail.lastResult)
    job = nil
    CW.Refresh()
end

-- One mailbox action at a time: the server needs a moment between them.
function Mail.CollectAll()
    if job or not Mail.open then return end
    job = {money = GetMoney(), items = 0, bagsFull = false}
    CW.Refresh()
    local function step()
        if not job then return end
        if not Mail.open then return finish() end
        job.steps = (job.steps or 0) + 1
        if job.steps > 300 then return finish("Stopped early; open the mailbox again to continue.") end
        for index = GetInboxNumItems(), 1, -1 do
            local ok, money, hasItem = collectable(index)
            if ok then
                if money > 0 then
                    TakeInboxMoney(index)
                    return C_Timer.After(0.5, step)
                end
                if hasItem and not job.bagsFull then
                    if CW.FreeSlots() == 0 then
                        job.bagsFull = true
                    else
                        for attachment = 1, MAX_ATTACHMENTS do
                            if GetInboxItem(index, attachment) then
                                TakeInboxItem(index, attachment)
                                job.items = job.items + 1
                                return C_Timer.After(0.5, step)
                            end
                        end
                    end
                end
            end
        end
        finish(job.bagsFull and "Your bags are full, so some items are still in the mail." or nil)
    end
    step()
end

CW.On("MAIL_SHOW", function()
    Mail.open, Mail.lastResult = true, nil
    if CheckInbox then CheckInbox() end
    if CoinwiseDB.settings.autoOpen and CW.UI then CW.UI.Show() end
    CW.Refresh()
end)

CW.On("MAIL_INBOX_UPDATE", CW.Refresh)

CW.On("MAIL_CLOSED", function()
    Mail.open = false
    if CW.UI then CW.UI.AutoHide() end
    CW.Refresh()
end)
