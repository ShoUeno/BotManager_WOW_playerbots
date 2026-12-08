-- Bot Manager: NPC tab. Everything here works with the NPC you target or talk to:
--  * Trainer: class AND profession trainers (bridge GET/RUN TRAINER, uses YOUR target).
--  * Vendor: you open the vendor window; the list comes from the client merchant API and the
--    bot buys by whisper "b <item link>" (the bridge has no buy request). playerbots buys from a
--    vendor within interaction range of the BOT (about 5 yards), so stand next to the vendor.
local BG = BotManager
local L = BG.L
local UI = BG.UI
local Data = BG.Data
local NPC = {}
BG.NPC = NPC

local ROW_H = 22
local ROWS = 18

local panel
NPC.mode = "help"        -- "help" | "trainer" | "vendor"
NPC.trainer = {}         -- bot (lower) -> GET TRAINER result
NPC.merchantOpen = false
local buyQueue

local function key(bot)
    return string.lower(bot or "")
end

local function coins(copper)
    if GetCoinTextureString then
        return GetCoinTextureString(copper or 0)
    end
    return tostring(copper or 0) .. "c"
end

-- After learning or buying: the bot's money, spells and skills changed.
local function refreshBotData(bot)
    BG.After(1.0, function()
        if BG.Prof then
            BG.Prof.LoadSkills(bot)
        end
        if BG.Spells and BG.Spells.list[key(bot)] then
            BG.Spells.Refresh(bot, true)
        end
        if BG.Status and BG.Status.stats[key(bot)] then
            BG.Comm.GetStats(bot, function(s)
                if s then
                    BG.Status.stats[key(bot)] = s
                    BG.Status.Draw()
                end
            end)
        end
    end)
end

-- ---------------------------------------------------------------------------
-- Trainer
-- ---------------------------------------------------------------------------
function NPC.LoadTrainer(bot)
    bot = bot or BG.selectedBot
    if not bot then
        return
    end
    BG.SetStatus(L("Reading your target's trainer..."), "info")
    BG.Comm.GetTrainer(bot, function(result, err)
        if err then
            BG.SetStatus(L("Trainer: %s", Data.Reason(err)), "err")
            return
        end
        NPC.trainer[key(bot)] = result
        NPC.mode = "trainer"
        local total = 0
        for _, s in ipairs(result.spells) do
            total = total + s.cost
        end
        if #result.spells == 0 then
            BG.SetStatus(L("%s: nothing new to learn.", result.name ~= "" and result.name or L("Trainer")), "ok")
        else
            BG.SetStatus(L("%s: %d to learn, total %s.", result.name ~= "" and result.name or L("Trainer"),
                #result.spells, coins(total)), "ok")
        end
        NPC.Draw()
    end)
end

local function learn(bot, spellId)
    local t = NPC.trainer[key(bot)]
    if not t then
        return
    end
    BG.Comm.TrainerLearn(bot, t.entry, spellId, function(ok, reason, learned, spent)
        if ok then
            BG.SetStatus(L("%s learned %d (%s).", bot, learned or 0, coins(spent)), "ok")
        else
            BG.SetStatus(L("Trainer: %s", Data.Reason(reason)), "err")
        end
        NPC.LoadTrainer(bot)
        refreshBotData(bot)
    end)
end

-- ---------------------------------------------------------------------------
-- Vendor
-- ---------------------------------------------------------------------------
local function merchantItems()
    local items = {}
    if not NPC.merchantOpen then
        return items
    end
    for i = 1, GetMerchantNumItems() do
        local name, texture, price, quantity, numAvailable, _, extendedCost = GetMerchantItemInfo(i)
        local link = GetMerchantItemLink(i)
        if name and link then
            items[#items + 1] = {
                index = i, name = name, texture = texture, price = price or 0, quantity = quantity or 1,
                numAvailable = numAvailable or -1, extendedCost = extendedCost, link = link,
            }
        end
    end
    return items
end

local function buyNext()
    local q = buyQueue
    if not q then
        return
    end
    if q.left <= 0 or q.failed then
        buyQueue = nil
        if q.failed then
            BG.SetStatus(L("Purchase stopped after %d: %s", q.done, q.failed), "err")
        else
            BG.SetStatus(L("%s bought %s x%d.", q.bot, q.link, q.done), "ok")
        end
        BG.After(1.0, function()
            BG.Bags.Refresh(q.bot, true)
        end)
        refreshBotData(q.bot)
        NPC.Draw()
        return
    end
    q.left = q.left - 1
    q.waiting = true
    BG.Whisper.Send(q.bot, "b " .. q.link)
    BG.SetStatus(L("Buying %s... %d bought, %d left.", q.link, q.done, q.left + 1), "info")
    -- the bot answers "Buying [item]" or "Nobody sells [item] nearby"; give it time, then go on
    q.timer = BG.After(BG.Whisper.MIN_INTERVAL + 1.0, function()
        if buyQueue == q and q.waiting then
            q.waiting = false
            q.failed = q.done == 0 and L("the bot did not answer (is it within ~5 yards of the vendor?)") or nil
            if q.failed then
                q.left = 0
            end
            buyNext()
        end
    end)
end

BG.On("WHISPER_REPLY", function(botKey, msg)
    local q = buyQueue
    if not q or key(q.bot) ~= botKey or not q.waiting then
        return
    end
    if string.find(msg, "^Buying ") then
        q.done = q.done + 1
    elseif string.find(msg, "^Nobody sells ") then
        q.failed = L("nobody sells it near the bot (stand next to the vendor)")
    else
        return
    end
    q.waiting = false
    BG.Cancel(q.timer)
    BG.After(0.3, buyNext)
end)

local function buy(item)
    local bot = BG.selectedBot
    if not bot then
        return
    end
    if buyQueue then
        BG.SetStatus(L("Already buying. Click Stop first."), "err")
        return
    end
    local qty = math.max(1, math.min(tonumber(panel.qty:GetText()) or 1, 20))
    local start = function()
        buyQueue = { bot = bot, link = item.link, left = qty, done = 0 }
        buyNext()
        NPC.Draw()
    end
    local total = item.price * qty
    if qty > 1 or total >= 10000 or (item.extendedCost and item.extendedCost ~= 0) then
        UI.Confirm(L("%s will buy %s x%d (%s, paid by the bot)?", bot, item.link,
            qty * item.quantity, total > 0 and coins(total) or L("tokens/honor")), start)
    else
        start()
    end
end

local function buyUseful()
    local bot = BG.selectedBot
    if not bot then
        return
    end
    UI.Confirm(L("%s will buy what playerbots considers useful from the nearby vendor (gear upgrades, ammo, consumables), with its own money?", bot),
        function()
            BG.Whisper.Send(bot, "b vendor")
            BG.SetStatus(L("%s is checking the vendor...", bot), "info")
            BG.After(BG.Whisper.MIN_INTERVAL + 3, function()
                BG.Bags.Refresh(bot, true)
                refreshBotData(bot)
                local reply = BG.Whisper.LastReply(bot)
                BG.SetStatus(reply and (bot .. ": " .. reply.text) or L("Done. Check the bot's bags."), "ok")
            end)
        end)
end

-- ---------------------------------------------------------------------------
-- Drawing
-- ---------------------------------------------------------------------------
function NPC.Draw()
    if not panel or not panel:IsShown() then
        return
    end
    UI.missingItems = false
    local bot = BG.selectedBot
    local rows = {}
    panel.learnAll:Hide()
    panel.buyUseful:Hide()
    panel.qty:Hide()
    panel.qtyLabel:Hide()
    if NPC.mode == "trainer" then
        local t = bot and NPC.trainer[key(bot)]
        panel.title:SetText(t and L("Trainer: %s  (click a spell to learn it)", t.name ~= "" and t.name or "?") or L("Trainer"))
        for _, s in ipairs(t and t.spells or {}) do
            rows[#rows + 1] = { kind = "trainer", data = s }
        end
        if #rows > 0 then
            panel.learnAll:Show()
        end
        panel.empty:SetText(t and #rows == 0 and L("Nothing new to learn here.") or "")
    elseif NPC.mode == "vendor" then
        panel.buyUseful:Show()
        panel.qty:Show()
        panel.qtyLabel:Show()
        if NPC.merchantOpen then
            panel.title:SetText(L("Vendor: %s  (click an item: the bot buys it)", UnitName("npc") or "?"))
            for _, it in ipairs(merchantItems()) do
                rows[#rows + 1] = { kind = "vendor", data = it }
            end
            panel.empty:SetText("")
        else
            panel.title:SetText(L("Vendor"))
            panel.empty:SetText(L("Talk to a vendor (open its window) with the bot next to it."))
        end
    else
        panel.title:SetText("")
        panel.empty:SetText(L("Trainer: target a class or profession trainer near the bot and click Trainer.") .. "\n\n" ..
            L("Vendor: talk to a vendor (open its window) with the bot standing next to it; the list appears here."))
    end

    FauxScrollFrame_Update(panel.scroll, #rows, ROWS, ROW_H)
    local offset = FauxScrollFrame_GetOffset(panel.scroll)
    for i = 1, ROWS do
        local row = panel.rows[i]
        local item = rows[i + offset]
        row.item = item
        if not item then
            row:Hide()
        elseif item.kind == "trainer" then
            local s = item.data
            local name, rank, icon = GetSpellInfo(s.spellId)
            row.icon:SetTexture(icon)
            row.text:SetText(string.format("%s%s|r |cffa0a0a0%s|r", s.canAfford and "|cffffffff" or "|cffff6666",
                name or ("#" .. s.spellId), rank or ""))
            row.right:SetText(s.cost > 0 and coins(s.cost) or L("free"))
            row:Show()
        else
            local it = item.data
            row.icon:SetTexture(it.texture)
            row.text:SetText(it.link .. (it.quantity > 1 and ("  |cffffffffx" .. it.quantity .. "|r") or ""))
            local price = it.price > 0 and coins(it.price) or ""
            if it.extendedCost and it.extendedCost ~= 0 then
                price = (price ~= "" and (price .. " + ") or "") .. L("tokens/honor")
            end
            row.right:SetText(price)
            row:Show()
        end
    end
    if buyQueue then
        panel.stop:Show()
    else
        panel.stop:Hide()
    end
    UI.FinishDraw(NPC.Draw)
end

local function create(p)
    panel = p
    local trainerBtn = UI.Button(p, L("Trainer"), 100)
    trainerBtn:SetPoint("TOPLEFT", 8, -8)
    trainerBtn:SetScript("OnClick", function() NPC.LoadTrainer() end)
    trainerBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(L("Trainer"))
        GameTooltip:AddLine(L("Target a class or profession trainer (the bot must be near it), then click."), 1, 1, 1, true)
        GameTooltip:Show()
    end)
    trainerBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local vendorBtn = UI.Button(p, L("Vendor"), 100)
    vendorBtn:SetPoint("LEFT", trainerBtn, "RIGHT", 4, 0)
    vendorBtn:SetScript("OnClick", function()
        NPC.mode = "vendor"
        NPC.Draw()
    end)

    p.buyUseful = UI.Button(p, L("Buy useful"), 110)
    p.buyUseful:SetPoint("LEFT", vendorBtn, "RIGHT", 16, 0)
    p.buyUseful:SetScript("OnClick", buyUseful)
    p.buyUseful:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(L("Buy useful"))
        GameTooltip:AddLine(L("playerbots picks what to buy: gear upgrades, ammo and consumables (\"b vendor\")."), 1, 1, 1, true)
        GameTooltip:Show()
    end)
    p.buyUseful:SetScript("OnLeave", function() GameTooltip:Hide() end)

    p.learnAll = UI.Button(p, L("Learn all"), 110)
    p.learnAll:SetPoint("LEFT", vendorBtn, "RIGHT", 16, 0)
    p.learnAll:SetScript("OnClick", function()
        if BG.selectedBot then
            learn(BG.selectedBot, "ALL")
        end
    end)

    p.stop = UI.Button(p, L("Stop"), 70)
    p.stop:SetPoint("TOPRIGHT", -8, -8)
    p.stop:SetScript("OnClick", function()
        if buyQueue then
            buyQueue.left = 0
        end
    end)
    p.stop:Hide()

    p.qty = CreateFrame("EditBox", "BotManagerNPCQty", p, "InputBoxTemplate")
    p.qty:SetWidth(30)
    p.qty:SetHeight(18)
    p.qty:SetAutoFocus(false)
    p.qty:SetNumeric(true)
    p.qty:SetText("1")
    p.qty:SetPoint("RIGHT", p.stop, "LEFT", -12, 0)
    p.qty:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    p.qtyLabel = UI.Label(p, L("Times:"), "GameFontHighlightSmall")
    p.qtyLabel:SetPoint("RIGHT", p.qty, "LEFT", -6, 0)

    p.title = UI.Label(p, "", "GameFontNormalSmall")
    p.title:SetPoint("TOPLEFT", 10, -40)

    local box = CreateFrame("Frame", nil, p)
    box:SetPoint("TOPLEFT", 8, -56)
    box:SetPoint("BOTTOMRIGHT", -8, 8)
    UI.Backdrop(box, 0.3)
    p.empty = UI.Label(box, "", "GameFontDisable")
    p.empty:SetPoint("TOPLEFT", 12, -12)
    p.empty:SetPoint("RIGHT", -12, 0)
    p.empty:SetJustifyH("LEFT")
    p.scroll = CreateFrame("ScrollFrame", "BotManagerNPCScroll", box, "FauxScrollFrameTemplate")
    p.scroll:SetPoint("TOPLEFT", 4, -4)
    p.scroll:SetPoint("BOTTOMRIGHT", -26, 4)
    p.scroll:SetScript("OnVerticalScroll", function(self, offset)
        FauxScrollFrame_OnVerticalScroll(self, offset, ROW_H, NPC.Draw)
    end)
    p.rows = {}
    for i = 1, ROWS do
        local row = CreateFrame("Button", nil, box)
        row:SetHeight(ROW_H)
        row:SetPoint("TOPLEFT", 4, -4 - (i - 1) * ROW_H)
        row:SetPoint("RIGHT", box, "RIGHT", -28, 0)
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetWidth(ROW_H - 2)
        row.icon:SetHeight(ROW_H - 2)
        row.icon:SetPoint("LEFT", 2, 0)
        row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
        row.text:SetJustifyH("LEFT")
        row.right = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.right:SetPoint("RIGHT", -6, 0)
        row:SetScript("OnClick", function(self)
            local item = self.item
            if not item or not BG.selectedBot then
                return
            end
            if item.kind == "trainer" then
                learn(BG.selectedBot, item.data.spellId)
            else
                buy(item.data)
            end
        end)
        row:SetScript("OnEnter", function(self)
            local item = self.item
            if not item then
                return
            end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            if item.kind == "trainer" then
                GameTooltip:SetHyperlink("spell:" .. item.data.spellId)
            else
                GameTooltip:SetMerchantItem(item.data.index)
            end
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        p.rows[i] = row
    end
    p:SetScript("OnShow", NPC.Draw)
end

local function onShow()
    if NPC.merchantOpen and NPC.mode ~= "trainer" then
        NPC.mode = "vendor"
    end
    NPC.Draw()
end

BG.RegisterEvent("MERCHANT_SHOW", function()
    NPC.merchantOpen = true
    NPC.mode = "vendor"
    NPC.Draw()
end)
BG.RegisterEvent("MERCHANT_CLOSED", function()
    NPC.merchantOpen = false
    NPC.Draw()
end)
BG.RegisterEvent("MERCHANT_UPDATE", function() NPC.Draw() end)
BG.On("BOT_SELECTED", function()
    buyQueue = nil
    if NPC.mode == "trainer" then
        NPC.mode = NPC.merchantOpen and "vendor" or "help"
    end
    NPC.Draw()
end)

UI.RegisterTab({ key = "npc", label = "NPC", create = create, onShow = onShow })
