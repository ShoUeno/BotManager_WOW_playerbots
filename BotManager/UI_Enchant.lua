-- BotManager: aba Encantamento
--  * Encantar item do próprio bot: CRAFT_RECIPE_TARGET do bridge (posição exata).
--  * Encantar item seu: ENCHANT_TRADE do bridge, pela janela de troca.
--  * Desencantar: o bridge não tem; vai por sussurro "cast [link Disenchant] [item]",
--    um por vez, conferindo na bolsa se o item saiu.
local BG = BotManager
local L = BG.L
local UI = BG.UI
local Data = BG.Data
local Enchant = {}
BG.Enchant = Enchant

local ROW_H = 20
local LIST_ROWS = 15
local DE_ROWS = 15

local panel
Enchant.lists = {}       -- bot (minúsculo) -> resultado do GET ENCHANT_TRADE
Enchant.target = nil     -- { owner = "bot"|"me", bot, bag, slot, itemId, invSlot, label }
local deSelected = {}    -- "bag:slot" -> true
local deQueue, deRunning, deTimer

local function key(bot)
    return string.lower(bot or "")
end

-- Botões de alvo: slots que aceitam encantamento.
local ENCHANTABLE = { 15, 5, 9, 10, 8, 11, 12, 16, 17 }

-- ---------------------------------------------------------------------------
-- Dados
-- ---------------------------------------------------------------------------
function Enchant.Refresh(bot)
    bot = bot or BG.selectedBot
    if not bot then
        return
    end
    BG.SetStatus(L("Reading %s's enchants...", bot), "info")
    BG.Comm.GetEnchantTrade(bot, function(result, err)
        if err then
            BG.SetStatus(L("Enchanting: %s", Data.Reason(err)), "err")
            return
        end
        Enchant.lists[key(bot)] = result
        if result.ok then
            BG.SetStatus(L("%s: Enchanting %d/%d, %d recipes.", bot, result.skill,
                result.maxSkill, #result.entries), "ok")
        else
            BG.SetStatus(bot .. ": " .. Data.Reason(result.reason), "err")
        end
        Enchant.Draw()
    end)
    if not BG.Bags.Get(bot) then
        BG.Bags.Refresh(bot, true)
    end
end

-- Lista filtrada para o alvo atual.
local function filteredEntries()
    local bot = BG.selectedBot
    local list = bot and Enchant.lists[key(bot)]
    local out = {}
    if not list or not list.entries then
        return out
    end
    local t = Enchant.target
    for _, e in ipairs(list.entries) do
        if not t or Data.EnchantFits(e.spellId, t.itemId) then
            out[#out + 1] = e
        end
    end
    table.sort(out, function(a, b)
        local na = GetSpellInfo(a.spellId) or ""
        local nb = GetSpellInfo(b.spellId) or ""
        if (a.available > 0) ~= (b.available > 0) then
            return a.available > 0
        end
        return na < nb
    end)
    return out
end

-- ---------------------------------------------------------------------------
-- Alvo
-- ---------------------------------------------------------------------------
function Enchant.OpenForBotItem(bot, bag, slot, itemId)
    Enchant.target = { owner = "bot", bot = bot, bag = bag, slot = slot, itemId = itemId }
    UI.ShowTab("enchant")
    Enchant.Draw()
end

local function selectMyItem(invSlot)
    local link = GetInventoryItemLink("player", invSlot)
    if not link then
        return
    end
    Enchant.target = { owner = "me", invSlot = invSlot, itemId = tonumber(string.match(link, "item:(%d+)")) }
    Enchant.Draw()
end

local function selectBotEquip(invSlot)
    local bot = BG.selectedBot
    local entry = bot and BG.Inspect.cache[key(bot)]
    local link = entry and entry.gear[invSlot]
    if not link then
        BG.SetStatus(L("Read the bot's equipment first (Bags tab)."), "err")
        return
    end
    Enchant.target = { owner = "bot", bot = bot, bag = Data.BAG_0, slot = invSlot - 1,
        itemId = tonumber(string.match(link, "item:(%d+)")) }
    Enchant.Draw()
end

-- ---------------------------------------------------------------------------
-- Encantar
-- ---------------------------------------------------------------------------
local tradeWait

local function putMyItemInTrade(t)
    ClearCursor()
    PickupInventoryItem(t.invSlot)
    if not CursorHasItem() then
        return false
    end
    ClickTradeButton(7)     -- espaço "não será trocado"
    if CursorHasItem() then
        ClearCursor()
        return false
    end
    return true
end

local function enchantMine(bot, e, t)
    local function go()
        if not putMyItemInTrade(t) then
            BG.SetStatus(L("Put the item in the \"Will not be traded\" slot and click the enchant again."), "err")
            return
        end
        BG.After(0.6, function()
            BG.Comm.RunEnchantTrade(bot, e.spellId, function(ok, reason)
                if ok then
                    BG.SetStatus(L("Enchanted. Check the trade and click Trade to get the item back."), "ok")
                else
                    BG.SetStatus(L("Enchant: %s", Data.Reason(reason)), "err")
                end
            end)
        end)
    end
    if TradeFrame and TradeFrame:IsShown() then
        if not BG.SameName(UnitName("NPC"), bot) then
            BG.SetStatus(L("Close the current trade: it is not with %s.", bot), "err")
            return
        end
        local inSlot = GetTradePlayerItemLink(7)
        if inSlot and tonumber(string.match(inSlot, "item:(%d+)")) == t.itemId then
            -- o item já está no espaço 7: só encanta
            BG.Comm.RunEnchantTrade(bot, e.spellId, function(ok, reason)
                BG.ReportResult(L("Enchanted. Click Trade to get the item back."), ok, reason)
            end)
            return
        end
        go()
        return
    end
    BG.SetStatus(L("Opening trade with %s...", bot), "info")
    InitiateTrade(bot)
    BG.Cancel(tradeWait)
    tradeWait = BG.After(6, function()
        tradeWait = nil
        Enchant.pendingTrade = nil
        BG.SetStatus(L("The trade did not open (is the bot nearby?)."), "err")
    end)
    Enchant.pendingTrade = go
end

BG.RegisterEvent("TRADE_SHOW", function()
    if Enchant.pendingTrade then
        local go = Enchant.pendingTrade
        Enchant.pendingTrade = nil
        BG.Cancel(tradeWait)
        tradeWait = nil
        BG.After(0.4, go)
    end
end)

local function enchantBot(bot, e, t)
    BG.SetStatus(L("Enchanting..."), "info")
    BG.Comm.CraftOnItem(bot, Data.SKILL_ENCHANTING, e.spellId, t.bag, t.slot, t.itemId, function(ok, reason)
        BG.ReportResult(L("Enchanted."), ok, reason)
        if ok then
            BG.After(1.0, function()
                Enchant.Refresh(bot)
                BG.Bags.Refresh(bot, true)
                if t.bag == Data.BAG_0 and t.slot < 19 then
                    BG.Bags.ReadGear(bot)
                end
            end)
        end
    end)
end

local function onEnchantClick(e)
    local bot = BG.selectedBot
    local t = Enchant.target
    if not bot or not t then
        BG.SetStatus(L("First choose the item to enchant."), "err")
        return
    end
    local spellName = GetSpellInfo(e.spellId) or ("#" .. e.spellId)
    if e.available <= 0 then
        BG.SetStatus(L("%s is missing materials for %s.", bot, spellName), "err")
        return
    end
    local itemName = BG.ItemDisplay(t.itemId) or (L("item %d", t.itemId))
    local who = t.owner == "me" and L("your item") or L("%s's item", bot)
    UI.Confirm(L("%s will cast\n%s\non %s %s?", bot, spellName, who, itemName), function()
        if t.owner == "me" then
            enchantMine(bot, e, t)
        else
            enchantBot(bot, e, t)
        end
    end)
end

-- ---------------------------------------------------------------------------
-- Desencantar
-- ---------------------------------------------------------------------------
local function deCandidates(bot)
    local result = BG.Bags.Get(bot)
    local out = {}
    if not result then
        return out
    end
    for _, it in ipairs(result.items) do
        if Data.CanDisenchant(it.itemId) then
            out[#out + 1] = it
        end
    end
    table.sort(out, function(a, b)
        local _, _, qa = GetItemInfo(a.itemId)
        local _, _, qb = GetItemInfo(b.itemId)
        if (qa or 0) ~= (qb or 0) then
            return (qa or 0) < (qb or 0)
        end
        return a.itemId < b.itemId
    end)
    return out
end

local function countItem(bot, itemId)
    local result = BG.Bags.Get(bot)
    local n = 0
    for _, it in ipairs(result and result.items or {}) do
        if it.itemId == itemId then
            n = n + it.count
        end
    end
    return n
end

local function deStop(text, kind)
    deQueue, deRunning = nil, false
    BG.Cancel(deTimer)
    deTimer = nil
    if text then
        BG.SetStatus(text, kind)
    end
    Enchant.Draw()
end

local function deNext()
    if not deQueue or #deQueue.items == 0 then
        local q = deQueue
        deStop(q and L("Disenchant: %d done, %d failed.", q.done, q.failed) or nil, "ok")
        BG.Bags.Refresh(q and q.bot, true)
        return
    end
    local bot = deQueue.bot
    local it = table.remove(deQueue.items, 1)
    local link = BG.ItemDisplay(it.itemId)
    if not link then
        deQueue.failed = deQueue.failed + 1
        deNext()
        return
    end
    local before = countItem(bot, it.itemId)
    BG.SetStatus(L("Disenchanting %s (%d left)...", link, #deQueue.items), "info")
    -- O playerbots compara o nome da magia com o texto INTEIRO ("disenchant [item]" nunca bate).
    -- Com o link da magia na frente, ele tira o id do link, troca pelo nome certo e acha a magia;
    -- o item continua vindo do último link.
    local spellLink = GetSpellLink(Data.SPELL_DISENCHANT)
        or ("|cff71d5ff|Hspell:" .. Data.SPELL_DISENCHANT .. "|h[Disenchant]|h|r")
    BG.Whisper.Send(bot, "cast " .. spellLink .. " " .. link)
    -- Desencantar leva ~3 s; depois relê a bolsa e confere se o item saiu.
    deTimer = BG.After(5.5, function()
        BG.Comm.GetInventory(bot, function(result, err)
            if not deQueue then
                return
            end
            if not err then
                BG.Bags.data[key(bot)] = result
                BG.Fire("INVENTORY_UPDATED", bot, result)
            end
            if not err and countItem(bot, it.itemId) < before then
                deQueue.done = deQueue.done + 1
            else
                deQueue.failed = deQueue.failed + 1
                local reply = BG.Whisper.LastReply(bot)
                BG.Print(L("Did not disenchant %s", link) .. (reply and (": " .. reply.text) or "."))
            end
            deSelected[it.bag .. ":" .. it.slot] = nil
            deNext()
        end)
    end)
end

function Enchant.QueueDisenchant(bot, items)
    if deRunning then
        BG.SetStatus(L("A disenchant queue is already running."), "err")
        return
    end
    if #items == 0 then
        BG.SetStatus(L("No items checked."), "err")
        return
    end
    local rare, names = 0, {}
    for _, it in ipairs(items) do
        local link, _, quality = BG.ItemDisplay(it.itemId)
        if quality and quality >= 3 then
            rare = rare + 1
        end
        if #names < 8 then
            names[#names + 1] = link or (L("item %d", it.itemId))
        end
    end
    local function start()
        deQueue = { bot = bot, items = {}, done = 0, failed = 0 }
        for _, it in ipairs(items) do
            deQueue.items[#deQueue.items + 1] = it
        end
        deRunning = true
        deNext()
    end
    UI.Confirm(L("%s will disenchant %d items%s:\n%s%s", bot, #items,
        rare > 0 and (" (|cff0070dd" .. L("%d blue or purple", rare) .. "|r)") or "",
        table.concat(names, "\n"), #items > #names and "\n..." or ""), start)
end

-- ---------------------------------------------------------------------------
-- Desenho
-- ---------------------------------------------------------------------------
local function makeRow(parent, width)
    local r = CreateFrame("Button", nil, parent)
    r:SetWidth(width)
    r:SetHeight(ROW_H)
    r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetWidth(ROW_H - 2)
    r.icon:SetHeight(ROW_H - 2)
    r.icon:SetPoint("LEFT", 2, 0)
    r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.text:SetPoint("LEFT", r.icon, "RIGHT", 4, 0)
    r.text:SetPoint("RIGHT", -4, 0)
    r.text:SetJustifyH("LEFT")
    return r
end

local function materialsText(e)
    local parts = {}
    for _, m in ipairs(e.materials) do
        local name = GetItemInfo(m.itemId)
        if not name then
            BG.QueryItem(m.itemId)
            UI.missingItems = true
        end
        local color = m.available >= m.required and "|cff66ff66" or "|cffff6666"
        parts[#parts + 1] = string.format("%s%d/%d|r %s", color, m.available, m.required, name or ("#" .. m.itemId))
    end
    return table.concat(parts, ", ")
end

function Enchant.Draw()
    if not panel or not panel:IsShown() then
        return
    end
    UI.missingItems = false
    local bot = BG.selectedBot
    local list = bot and Enchant.lists[key(bot)]

    -- cabeçalho
    if list and list.ok then
        panel.skill:SetText(L("%s's Enchanting: %d/%d", bot, list.skill, list.maxSkill))
    elseif list then
        panel.skill:SetText(bot .. ": " .. Data.Reason(list.reason))
    else
        panel.skill:SetText(L("Click Refresh."))
    end

    -- alvos
    local entry = bot and BG.Inspect.cache[key(bot)]
    for _, b in ipairs(panel.mySlots) do
        local link = GetInventoryItemLink("player", b.slotId)
        b.link = link
        UI.SetItemButton(b, link and tonumber(string.match(link, "item:(%d+)")), 1, Data.EmptySlotTexture(b.slotKey))
        local t = Enchant.target
        if t and t.owner == "me" and t.invSlot == b.slotId then b.mark:Show() else b.mark:Hide() end
    end
    for _, b in ipairs(panel.botSlots) do
        local link = entry and entry.gear[b.slotId]
        b.link = link
        UI.SetItemButton(b, link and tonumber(string.match(link, "item:(%d+)")), 1, Data.EmptySlotTexture(b.slotKey))
        local t = Enchant.target
        if t and t.owner == "bot" and t.bag == Data.BAG_0 and t.slot == b.slotId - 1 then b.mark:Show() else b.mark:Hide() end
    end
    local t = Enchant.target
    if t and t.owner == "bot" and t.bot and not BG.SameName(t.bot, bot) then
        Enchant.target = nil
        t = nil
    end
    if t then
        local link = BG.ItemDisplay(t.itemId) or (L("item %d", t.itemId))
        panel.targetText:SetText(L("Target: %s", link) .. (t.owner == "me" and L("  (yours, via trade)") or L("  (the bot's)")))
    else
        panel.targetText:SetText(L("Target: choose one of your items or the bot's (or from the Bags tab)."))
    end

    -- lista de encantamentos
    local rows = filteredEntries()
    FauxScrollFrame_Update(panel.scroll, #rows, LIST_ROWS, ROW_H)
    local offset = FauxScrollFrame_GetOffset(panel.scroll)
    for i = 1, LIST_ROWS do
        local r = panel.rows[i]
        local e = rows[i + offset]
        if e then
            local name, _, icon = GetSpellInfo(e.spellId)
            r.icon:SetTexture(icon)
            local list = Enchant.lists[key(BG.selectedBot)]
            local nameColor = BG.DifficultyColor(BG.RecipeDifficulty(e.spellId, list and list.skill, e.difficulty))
            r.text:SetText(string.format("%s%s|r  %s  %s", nameColor, name or ("#" .. e.spellId),
                e.available > 0 and ("|cffffffff(" .. e.available .. ")|r") or "", materialsText(e)))
            r.entry = e
            r:Show()
        else
            r.entry = nil
            r:Hide()
        end
    end
    panel.listEmpty:SetText(#rows == 0 and (list and L("No enchant fits this target.") or "") or "")

    -- desencantar
    local cands = bot and deCandidates(bot) or {}
    FauxScrollFrame_Update(panel.deScroll, #cands, DE_ROWS, ROW_H)
    local deOffset = FauxScrollFrame_GetOffset(panel.deScroll)
    for i = 1, DE_ROWS do
        local r = panel.deRows[i]
        local it = cands[i + deOffset]
        if it then
            local link, texture = BG.ItemDisplay(it.itemId)
            r.icon:SetTexture(texture)
            r.text:SetText(link or (L("item %d", it.itemId)))
            r.item = it
            r.check:SetChecked(deSelected[it.bag .. ":" .. it.slot] and 1 or nil)
            r:Show()
        else
            r.item = nil
            r:Hide()
        end
    end
    panel.deEmpty:SetText(#cands == 0 and L("Nothing to disenchant in the bags.") or "")
    if deRunning then
        panel.deGo:SetText(L("Stop"))
    else
        panel.deGo:SetText(L("Disenchant checked"))
    end
    UI.FinishDraw(Enchant.Draw)
end

local function slotButton(parent, def, onClick)
    local b = UI.ItemButton(parent, 28)
    b.slotId, b.slotKey = def.id, def.key
    b:SetScript("OnClick", function(self) onClick(self.slotId) end)
    b:SetScript("OnEnter", function(self)
        if self.link then
            UI.ShowItemTooltip(self, self.link)
        end
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

local function create(p)
    panel = p
    local refresh = UI.Button(p, L("Refresh"), 90)
    refresh:SetPoint("TOPLEFT", 8, -8)
    refresh:SetScript("OnClick", function() Enchant.Refresh() end)

    p.skill = UI.Label(p, "", "GameFontHighlightSmall")
    p.skill:SetPoint("LEFT", refresh, "RIGHT", 10, 0)

    -- alvos
    local defs = {}
    for _, d in ipairs(Data.EQUIP_SLOTS) do
        defs[d.id] = d
    end
    local myLabel = UI.Label(p, L("My items:"), "GameFontNormalSmall")
    myLabel:SetPoint("TOPLEFT", 10, -40)
    local botLabel = UI.Label(p, L("Bot items:"), "GameFontNormalSmall")
    botLabel:SetPoint("TOPLEFT", 10, -72)
    p.mySlots, p.botSlots = {}, {}
    for i, id in ipairs(ENCHANTABLE) do
        local mb = slotButton(p, defs[id], selectMyItem)
        mb:SetPoint("TOPLEFT", 90 + (i - 1) * 31, -34)
        p.mySlots[i] = mb
        local bb = slotButton(p, defs[id], selectBotEquip)
        bb:SetPoint("TOPLEFT", 90 + (i - 1) * 31, -66)
        p.botSlots[i] = bb
    end

    p.targetText = UI.Label(p, "", "GameFontHighlight")
    p.targetText:SetPoint("TOPLEFT", 10, -102)
    p.targetText:SetPoint("RIGHT", -10, 0)
    p.targetText:SetJustifyH("LEFT")

    -- lista de encantamentos (esquerda)
    local listW = 420
    local listBox = CreateFrame("Frame", nil, p)
    listBox:SetPoint("TOPLEFT", 8, -122)
    listBox:SetWidth(listW)
    listBox:SetHeight(LIST_ROWS * ROW_H + 8)
    UI.Backdrop(listBox, 0.3)
    p.scroll = CreateFrame("ScrollFrame", "BotManagerEnchantScroll", listBox, "FauxScrollFrameTemplate")
    p.scroll:SetPoint("TOPLEFT", 4, -4)
    p.scroll:SetPoint("BOTTOMRIGHT", -26, 4)
    p.scroll:SetScript("OnVerticalScroll", function(self, offset)
        FauxScrollFrame_OnVerticalScroll(self, offset, ROW_H, Enchant.Draw)
    end)
    p.rows = {}
    for i = 1, LIST_ROWS do
        local r = makeRow(listBox, listW - 30)
        r:SetPoint("TOPLEFT", 4, -4 - (i - 1) * ROW_H)
        r:SetScript("OnClick", function(self)
            if self.entry then
                onEnchantClick(self.entry)
            end
        end)
        r:SetScript("OnEnter", function(self)
            if self.entry then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetHyperlink("spell:" .. self.entry.spellId)
                GameTooltip:Show()
            end
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        p.rows[i] = r
    end
    p.listEmpty = UI.Label(listBox, "", "GameFontDisableSmall")
    p.listEmpty:SetPoint("TOP", 0, -10)

    -- desencantar (direita)
    local deBox = CreateFrame("Frame", nil, p)
    deBox:SetPoint("TOPLEFT", listBox, "TOPRIGHT", 8, 0)
    deBox:SetPoint("BOTTOMRIGHT", -8, 34)
    UI.Backdrop(deBox, 0.3)
    local deTitle = UI.Label(p, L("Disenchant (bot bags)"), "GameFontNormalSmall")
    deTitle:SetPoint("BOTTOMLEFT", deBox, "TOPLEFT", 4, 2)
    p.deScroll = CreateFrame("ScrollFrame", "BotManagerDEScroll", deBox, "FauxScrollFrameTemplate")
    p.deScroll:SetPoint("TOPLEFT", 4, -4)
    p.deScroll:SetPoint("BOTTOMRIGHT", -26, 4)
    p.deScroll:SetScript("OnVerticalScroll", function(self, offset)
        FauxScrollFrame_OnVerticalScroll(self, offset, ROW_H, Enchant.Draw)
    end)
    p.deRows = {}
    for i = 1, DE_ROWS do
        local r = makeRow(deBox, 205)
        r:SetPoint("TOPLEFT", 22, -4 - (i - 1) * ROW_H)
        r.check = CreateFrame("CheckButton", nil, r, "UICheckButtonTemplate")
        r.check:SetWidth(20)
        r.check:SetHeight(20)
        r.check:SetPoint("RIGHT", r, "LEFT", 0, 0)
        r.check:SetScript("OnClick", function(self)
            local it = self:GetParent().item
            if it then
                deSelected[it.bag .. ":" .. it.slot] = self:GetChecked() and true or nil
            end
        end)
        r:SetScript("OnClick", function(self)
            local it = self.item
            if it and IsShiftKeyDown() then
                local link = BG.ItemDisplay(it.itemId)
                if link then ChatEdit_InsertLink(link) end
            elseif it then
                self.check:Click()
            end
        end)
        r:SetScript("OnEnter", function(self)
            if self.item then UI.ShowItemTooltip(self, self.item.itemId, self.item.soulbound) end
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        p.deRows[i] = r
    end
    p.deEmpty = UI.Label(deBox, "", "GameFontDisableSmall")
    p.deEmpty:SetPoint("TOP", 0, -10)

    p.deGo = UI.Button(p, L("Disenchant checked"), 160)
    p.deGo:SetPoint("TOPRIGHT", deBox, "BOTTOMRIGHT", 0, -4)
    p.deGo:SetScript("OnClick", function()
        local bot = BG.selectedBot
        if deRunning then
            deStop(L("Disenchant queue stopped."), "info")
            return
        end
        if not bot then
            return
        end
        local items = {}
        for _, it in ipairs(deCandidates(bot)) do
            if deSelected[it.bag .. ":" .. it.slot] then
                items[#items + 1] = it
            end
        end
        Enchant.QueueDisenchant(bot, items)
    end)

    local hint = UI.Label(p, L("Click an enchant to apply it to the target."), "GameFontDisableSmall")
    hint:SetPoint("TOPLEFT", listBox, "BOTTOMLEFT", 2, -4)

    p:SetScript("OnShow", Enchant.Draw)
end

local function onShow(bot)
    Enchant.Draw()
    if not Enchant.lists[key(bot)] then
        Enchant.Refresh(bot)
    end
end

BG.On("BOT_SELECTED", function()
    deSelected = {}
    Enchant.Draw()
end)
BG.On("INVENTORY_UPDATED", function() Enchant.Draw() end)
BG.On("INSPECT_UPDATED", function() Enchant.Draw() end)

UI.RegisterTab({ key = "enchant", label = "Enchanting", create = create, onShow = onShow })
