-- BotManager: aba Bolsa (bolsas exatas do bot pelo bridge + equipamento pela inspeção)
local BG = BotManager
local L = BG.L
local UI = BG.UI
local Data = BG.Data
local Bags = {}
BG.Bags = Bags

local SLOT = 32
local GAP = 3
local PER_ROW = 16
local VENDOR_CHECK = 5   -- segundos entre checagens de vendedor perto do bot
local BANK_PER_ROW = 9    -- visão do banco: bolsas e banco lado a lado, 9 por linha cada

Bags.data = {}       -- bot (minúsculo) -> resultado do GET INVENTORY_EXACT
Bags.bank = { bank = {}, guild = {} }   -- origem -> bot (minúsculo) -> { items, err, canWithdraw, remaining }
Bags.tradeWith = nil   -- bot (minúsculo) com quem a janela de troca está aberta
Bags.vendorNear = {}   -- bot (minúsculo) -> true quando o bridge achou um vendedor perto do bot
Bags.source = "bank"   -- lado direito da visão do banco: "bank" (banco do bot) ou "guild" (banco da guilda)
Bags.mode = "bags"   -- "bags" ou "bank" (bolsas e banco lado a lado)
local panel
local slotButtons = {}
local bankButtons = {}
local bagLabels = {}
local equipButtons = {}
local picked         -- item escolhido para mover: { bag, slot, itemId, count, button }

local function key(bot)
    return string.lower(bot or "")
end

local function itemAt(result, bag, slot)
    for _, it in ipairs(result.items) do
        if it.bag == bag and it.slot == slot then
            return it
        end
    end
    return nil
end

local function clearPick()
    if picked and picked.button then
        picked.button.mark:Hide()
    end
    picked = nil
end

-- ---------------------------------------------------------------------------
-- Leitura
-- ---------------------------------------------------------------------------
-- Pergunta ao bridge (sem mensagem) se há vendedor perto do bot; perto de um vendedor,
-- o clique esquerdo na bolsa vende, como no banco o clique guarda.
function Bags.CheckVendor(bot)
    bot = bot or BG.selectedBot
    if not bot then
        return
    end
    BG.Comm.CheckVendor(bot, function(near)
        if near == nil then
            return
        end
        if (Bags.vendorNear[key(bot)] or false) ~= near then
            Bags.vendorNear[key(bot)] = near
            Bags.Draw()
        end
    end)
end

function Bags.Refresh(bot, quiet)
    bot = bot or BG.selectedBot
    if not bot then
        return
    end
    if not quiet then
        BG.SetStatus(L("Reading %s's bags...", bot), "info")
    end
    BG.Comm.GetInventory(bot, function(result, err)
        if err then
            BG.SetStatus(L("Bags: %s", Data.Reason(err)), "err")
            return
        end
        Bags.data[key(bot)] = result
        for _, it in ipairs(result.items) do
            BG.QueryItem(it.itemId)
        end
        BG.Fire("INVENTORY_UPDATED", bot, result)
        if not quiet then
            BG.SetStatus(L("%s's bags: %d items.", bot, #result.items), "ok")
        end
    end)
    Bags.CheckVendor(bot)   -- depois da bolsa na fila, para não atrasá-la
end

function Bags.Get(bot)
    return Bags.data[key(bot)]
end

-- Equipamento vem da inspeção do jogo (o bridge não manda o que está vestido).
-- A falha aparece embaixo do equipamento, sem atrapalhar o status da bolsa.
Bags.gearError = {}
function Bags.ReadGear(bot)
    BG.Inspect.Request(bot, function(ok, reason)
        Bags.gearError[key(bot)] = (not ok) and tostring(reason) or nil
        BG.Fire("INSPECT_UPDATED", bot)
    end)
end

function Bags.GetBank(bot, source)
    return Bags.bank[source or Bags.source][key(bot)]
end

-- Banco do bot: o bridge só responde se o BOT estiver perto de um banqueiro.
-- Banco da guilda: a lista vem de qualquer lugar; guardar/retirar exige o bot perto do baú da guilda.
function Bags.RefreshBank(bot, quiet, source)
    bot = bot or BG.selectedBot
    source = source or Bags.source
    if not bot then
        return
    end
    local guild = source == "guild"
    if not quiet then
        BG.SetStatus(guild and L("Reading the guild bank...") or L("Reading %s's bank...", bot), "info")
    end
    BG.Comm.GetBank(bot, function(result, err)
        result.err = err
        Bags.bank[source][key(bot)] = result
        for _, it in ipairs(result.items) do
            BG.QueryItem(it.itemId)
        end
        if err then
            BG.SetStatus((guild and L("Guild bank: %s") or L("Bank: %s")):format(Data.Reason(err)), "err")
        elseif not quiet then
            if guild then
                BG.SetStatus(L("Guild bank: %d kinds of item.", #result.items), "ok")
            else
                BG.SetStatus(L("%s's bank: %d kinds of item.", bot, #result.items), "ok")
            end
        end
        Bags.Draw()
    end, guild)
end

-- Atualizar = bolsas (bridge) + equipamento (inspeção), ou bolsas + banco na visão do banco.
function Bags.RefreshAll(bot)
    bot = bot or BG.selectedBot
    if not bot then
        return
    end
    Bags.Refresh(bot)
    if Bags.mode == "bank" then
        Bags.RefreshBank(bot, true)
    else
        Bags.ReadGear(bot)
    end
end

-- ---------------------------------------------------------------------------
-- Ações
-- ---------------------------------------------------------------------------
local function afterAction(bot, okText, regear)
    return function(ok, reason)
        BG.ReportResult(okText, ok, reason)
        BG.After(0.4, function()
            Bags.Refresh(bot, true)
        end)
        if regear then
            BG.After(1.0, function()
                Bags.ReadGear(bot)
            end)
        end
    end
end

local function itemLabel(itemId)
    local link = BG.ItemDisplay(itemId)
    return link or (L("item %d", itemId))
end

-- Depois de guardar/retirar: relê bolsas e o banco usado.
local function afterBank(bot, okText, source)
    return function(ok, reason)
        BG.ReportResult(okText, ok, reason)
        BG.After(0.4, function()
            Bags.Refresh(bot, true)
            Bags.RefreshBank(bot, true, source)
        end)
    end
end

-- Guarda exatamente esta pilha (posição da bolsa) no banco do bot ou da guilda.
function Bags.Deposit(bot, it, source)
    source = source or Bags.source
    if source == "guild" then
        BG.SetStatus(L("Putting %s in the guild bank...", itemLabel(it.itemId)), "info")
        BG.Comm.RunItem("ITEM_DEPOSIT_EXACT", bot, { "GBANK_DEPOSIT", it.bag, it.slot, it.itemId, it.count },
            afterBank(bot, L("Put in the guild bank."), source))
    else
        BG.SetStatus(L("Putting %s in the bank...", itemLabel(it.itemId)), "info")
        BG.Comm.RunItem("ITEM_DEPOSIT_EXACT", bot, { "BANK_DEPOSIT", it.bag, it.slot, it.itemId, it.count },
            afterBank(bot, L("Put in the bank."), source))
    end
end

-- Retira todas as unidades deste item (o bridge agrupa o banco por item).
-- No banco da guilda, cada pilha retirada gasta uma das SUAS retiradas do dia.
function Bags.Withdraw(bot, it, source)
    source = source or Bags.source
    if source == "guild" then
        BG.SetStatus(L("Taking %s from the guild bank...", itemLabel(it.itemId)), "info")
        BG.Comm.RunItem("ITEM_ACTION", bot, { "GBANK_WITHDRAW", it.itemId, 0 },
            afterBank(bot, L("Taken from the guild bank."), source))
    else
        BG.SetStatus(L("Taking %s from the bank...", itemLabel(it.itemId)), "info")
        BG.Comm.RunItem("ITEM_ACTION", bot, { "BANK_WITHDRAW", it.itemId, 0 },
            afterBank(bot, L("Taken from the bank."), source))
    end
end

-- Coloca a pilha na troca. Se a troca ainda não está aberta, abre e espera o TRADE_SHOW
-- (o bot leva um tempo para aceitar; mandar antes dá NO_TRADE). Um NO_TRADE ainda tenta de novo 1 vez.
local pendingTrade      -- { bot, it, timer }

local function sendTradeItem(bot, it, retried)
    BG.Comm.RunItem("ITEM_TRADE", bot, { it.bag, it.slot, it.itemId, it.count }, function(ok, reason)
        if not ok and reason == "NO_TRADE" and not retried then
            BG.After(1.0, function()
                sendTradeItem(bot, it, true)
            end)
            return
        end
        afterAction(bot, L("Item placed in the trade."))(ok, reason)
    end)
end

function Bags.PutInTrade(bot, it)
    if Bags.tradeWith == key(bot) then
        sendTradeItem(bot, it)
        return
    end
    if pendingTrade then
        BG.Cancel(pendingTrade.timer)
    end
    pendingTrade = { bot = bot, it = it }
    pendingTrade.timer = BG.After(8, function()
        pendingTrade = nil
        BG.SetStatus(L("%s did not open the trade.", bot), "err")
    end)
    BG.SetStatus(L("Opening the trade with %s...", bot), "info")
    InitiateTrade(bot)
end

-- Vende a pilha inteira (clique esquerdo perto de vendedor). Épico ou melhor pede confirmação.
function Bags.Sell(bot, it)
    local function sell()
        BG.Comm.RunItem("ITEM_SELL", bot, { it.bag, it.slot, it.itemId, it.count }, function(ok, reason)
            if reason == "VENDOR_NOT_FOUND" then
                Bags.vendorNear[key(bot)] = false
            end
            afterAction(bot, L("Sold."))(ok, reason)
        end)
    end
    local _, _, quality = GetItemInfo(it.itemId)
    if quality and quality >= 4 then
        UI.Confirm(L("Sell %s (x%d)?", itemLabel(it.itemId), it.count), sell)
    else
        sell()
    end
end

function Bags.Move(bot, from, toBag, toSlot)
    local result = Bags.Get(bot)
    local dest = result and itemAt(result, toBag, toSlot)
    BG.Comm.RunItem("ITEM_MOVE", bot, {
        from.bag, from.slot, from.itemId, from.count,
        toBag, toSlot, dest and dest.itemId or 0, dest and dest.count or 0,
    }, afterAction(bot, L("Item moved.")))
end

local function itemMenu(bot, it)
    local entries = {
        { text = itemLabel(it.itemId), isTitle = true, notCheckable = true },
        { text = L("Equip"), notCheckable = true, func = function()
            BG.Comm.RunItem("ITEM_EQUIP", bot, { it.bag, it.slot, it.itemId, it.count },
                afterAction(bot, L("Equipped."), true))
        end },
        { text = L("Use"), notCheckable = true, func = function()
            BG.Comm.RunItem("ITEM_USE", bot, { it.bag, it.slot, it.itemId, it.count },
                afterAction(bot, L("Used.")))
        end },
        { text = L("Sell (needs a vendor near the bot)"), notCheckable = true, func = function()
            BG.Comm.RunItem("ITEM_SELL", bot, { it.bag, it.slot, it.itemId, it.count },
                afterAction(bot, L("Sold.")))
        end },
        { text = L("Put in the bank (banker near the bot)"), notCheckable = true, func = function()
            Bags.Deposit(bot, it, "bank")
        end },
        { text = L("Put in the guild bank (guild bank near the bot)"), notCheckable = true, func = function()
            Bags.Deposit(bot, it, "guild")
        end },
        { text = L("Put in trade with me"), notCheckable = true, func = function()
            Bags.PutInTrade(bot, it)
        end },
    }
    if BG.Enchant and Data.CanDisenchant(it.itemId) then
        entries[#entries + 1] = { text = L("Disenchant"), notCheckable = true, func = function()
            BG.Enchant.QueueDisenchant(bot, { it })
        end }
    end
    if BG.Enchant then
        entries[#entries + 1] = { text = L("Enchant this item"), notCheckable = true, func = function()
            BG.Enchant.OpenForBotItem(bot, it.bag, it.slot, it.itemId)
        end }
    end
    entries[#entries + 1] = { text = "|cffff4444" .. L("Destroy...") .. "|r", notCheckable = true, func = function()
        UI.Confirm(L("Destroy %s (x%d) from %s?\nThis cannot be undone.", itemLabel(it.itemId), it.count, bot),
            function()
                BG.Comm.RunItem("ITEM_DESTROY", bot, { it.bag, it.slot, it.itemId, it.count },
                    afterAction(bot, L("Destroyed.")))
            end)
    end }
    entries[#entries + 1] = { text = CANCEL, notCheckable = true }
    UI.Menu(entries)
end

local function onSlotClick(self, button)
    local bot = BG.selectedBot
    if not bot then
        return
    end
    local it = self.item
    if button == "RightButton" then
        clearPick()
        if it then
            itemMenu(bot, it)
        end
        return
    end
    if it and IsShiftKeyDown() then
        local link = BG.ItemDisplay(it.itemId)
        if link then
            ChatEdit_InsertLink(link)
        end
        return
    end
    if Bags.mode == "bank" then
        if it then
            Bags.Deposit(bot, it)
        end
        return
    end
    -- troca aberta com este bot: clique coloca na troca (antes do vendedor, para não vender sem querer)
    if it and not picked and Bags.tradeWith == key(bot) and not IsControlKeyDown() then
        Bags.PutInTrade(bot, it)
        return
    end
    -- perto de vendedor: clique vende; Ctrl+clique continua movendo
    if it and not picked and Bags.vendorNear[key(bot)] and not IsControlKeyDown() then
        Bags.Sell(bot, it)
        return
    end
    if picked then
        local from = picked
        clearPick()
        if from.bag == self.bag and from.slot == self.slot then
            return
        end
        Bags.Move(bot, from, self.bag, self.slot)
        return
    end
    if it then
        picked = { bag = it.bag, slot = it.slot, itemId = it.itemId, count = it.count, button = self }
        self.mark:Show()
        BG.SetStatus(L("Click the destination slot (right-click cancels)."), "info")
    end
end

local function onBankClick(self, button)
    local bot = BG.selectedBot
    local it = self.item
    if not bot or not it then
        return
    end
    if IsShiftKeyDown() then
        local link = BG.ItemDisplay(it.itemId)
        if link then
            ChatEdit_InsertLink(link)
        end
        return
    end
    if button == "RightButton" then
        UI.Menu({
            { text = itemLabel(it.itemId), isTitle = true, notCheckable = true },
            { text = Bags.source == "guild" and L("Take from the guild bank (all %d)", it.count)
                or L("Take from the bank (all %d)", it.count), notCheckable = true, func = function()
                Bags.Withdraw(bot, it)
            end },
            { text = CANCEL, notCheckable = true },
        })
        return
    end
    Bags.Withdraw(bot, it)
end

Bags._onSlotClick = onSlotClick   -- usado pelos testes

local function onEquipClick(self, button)
    local bot = BG.selectedBot
    if not bot or not self.link then
        return
    end
    local itemId = tonumber(string.match(self.link, "item:(%d+)"))
    if IsShiftKeyDown() then
        ChatEdit_InsertLink(self.link)
        return
    end
    if button ~= "RightButton" then
        return
    end
    local entries = {
        { text = self.link, isTitle = true, notCheckable = true },
        { text = L("Unequip"), notCheckable = true, func = function()
            BG.Comm.RunItem("ITEM_UNEQUIP", bot, { self.slotId - 1, itemId },
                afterAction(bot, L("Unequipped."), true))
        end },
    }
    if BG.Enchant then
        entries[#entries + 1] = { text = L("Enchant this item"), notCheckable = true, func = function()
            BG.Enchant.OpenForBotItem(bot, Data.BAG_0, self.slotId - 1, itemId)
        end }
    end
    entries[#entries + 1] = { text = CANCEL, notCheckable = true }
    UI.Menu(entries)
end

-- ---------------------------------------------------------------------------
-- Desenho
-- ---------------------------------------------------------------------------
local function getSlotButton(i)
    local b = slotButtons[i]
    if not b then
        b = UI.ItemButton(panel.bagArea, SLOT)
        b:SetScript("OnClick", onSlotClick)
        b:SetScript("OnEnter", function(self)
            if self.item then
                UI.ShowItemTooltip(self, self.item.itemId, self.item.soulbound == true)
            end
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        slotButtons[i] = b
    end
    return b
end

local function getBankButton(i)
    local b = bankButtons[i]
    if not b then
        b = UI.ItemButton(panel.bagArea, SLOT)
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b:SetScript("OnClick", onBankClick)
        b:SetScript("OnEnter", function(self)
            if self.item then
                UI.ShowItemTooltip(self, self.item.itemId, self.item.soulbound == true)
            end
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        bankButtons[i] = b
    end
    return b
end

local function getBagLabel(i)
    local l = bagLabels[i]
    if not l then
        l = UI.Label(panel.bagArea, "", "GameFontNormalSmall")
        bagLabels[i] = l
    end
    return l
end

local function bagTitle(b)
    if b.kind == "BACKPACK" then
        return L("Backpack")
    elseif b.kind == "KEYRING" then
        return L("Keyring")
    end
    local link = b.bagItemId > 0 and BG.ItemDisplay(b.bagItemId)
    return link or (L("Bag %d", b.bag - 18))
end

function Bags.Draw()
    if not panel or not panel:IsShown() then
        return
    end
    UI.missingItems = false
    local bot = BG.selectedBot
    local result = bot and Bags.Get(bot)
    local bankMode = Bags.mode == "bank"
    local perRow = bankMode and BANK_PER_ROW or PER_ROW
    local used, labelsUsed = 0, 0
    local y = 0

    local function addLabel(text, x, ly)
        labelsUsed = labelsUsed + 1
        local label = getBagLabel(labelsUsed)
        label:ClearAllPoints()
        label:SetPoint("TOPLEFT", x, -ly)
        label:SetText(text)
        label:Show()
    end

    if bankMode then
        panel.gearArea:Hide()
        panel.gearHint:Hide()
        panel.bagArea:SetPoint("TOPLEFT", panel.gearArea, "TOPLEFT", 0, 0)
        addLabel(L("Bags  (click: put in the bank)"), 0, y)
        y = y + 18
    else
        panel.gearArea:Show()
        panel.gearHint:Show()
        panel.bagArea:SetPoint("TOPLEFT", panel.gearArea, "TOPRIGHT", 16, 0)
    end

    if result then
        for _, b in ipairs(result.bags) do
            if b.kind ~= "KEYRING" and b.slotCount > 0 then
                if not bankMode then
                    addLabel(bagTitle(b), 0, y)
                    y = y + 16
                end
                for s = 0, b.slotCount - 1 do
                    local slot = b.slotStart + s
                    used = used + 1
                    local btn = getSlotButton(used)
                    -- visão do banco: todas as bolsas numa grade só (cabe na altura do painel)
                    local n = bankMode and (used - 1) or s
                    local col = n % perRow
                    local row = math.floor(n / perRow)
                    btn:ClearAllPoints()
                    btn:SetPoint("TOPLEFT", col * (SLOT + GAP), -(y + row * (SLOT + GAP)))
                    btn.bag, btn.slot = b.bag, slot
                    btn.item = itemAt(result, b.bag, slot)
                    UI.SetItemButton(btn, btn.item and btn.item.itemId, btn.item and btn.item.count, nil,
                        btn.item and btn.item.soulbound)
                    if picked and picked.bag == b.bag and picked.slot == slot then
                        picked.button = btn
                        btn.mark:Show()
                    else
                        btn.mark:Hide()
                    end
                    btn:Show()
                end
                if not bankMode then
                    y = y + (math.floor((b.slotCount - 1) / perRow) + 1) * (SLOT + GAP) + 6
                end
            end
        end
    end
    for i = used + 1, #slotButtons do
        slotButtons[i]:Hide()
    end

    -- banco (agrupado por item), à direita das bolsas
    local bankUsed = 0
    if bankMode then
        local bx = BANK_PER_ROW * (SLOT + GAP) + 20
        local guild = Bags.source == "guild"
        local bank = bot and Bags.GetBank(bot)
        local title
        if not bank then
            title = guild and L("Guild bank: click Refresh.")
                or L("Bank: click Refresh (the bot must be near a banker).")
        elseif bank.err then
            title = "|cffff6666" .. (guild and L("Guild bank:") or L("Bank:")) .. "|r " .. Data.Reason(bank.err)
        elseif #bank.items == 0 then
            title = guild and L("Guild bank: empty.") or L("Bank: empty.")
        elseif guild then
            local left
            if not bank.canWithdraw then
                left = L("no withdrawals")
            elseif bank.remaining and bank.remaining >= 0 then
                left = L("%d withdrawals left today", bank.remaining)
            else
                left = L("unlimited withdrawals")
            end
            title = L("Guild bank  (click: take out; %s)", left)
        else
            title = L("Bank  (click: take out)")
        end
        addLabel(title, bx, 0)
        local items = (bank and not bank.err) and bank.items or {}
        for i, it in ipairs(items) do
            bankUsed = i
            local btn = getBankButton(i)
            local col = (i - 1) % BANK_PER_ROW
            local row = math.floor((i - 1) / BANK_PER_ROW)
            btn:ClearAllPoints()
            btn:SetPoint("TOPLEFT", bx + col * (SLOT + GAP), -(18 + row * (SLOT + GAP)))
            btn.item = it
            UI.SetItemButton(btn, it.itemId, it.count, nil, it.soulbound)
            btn.mark:Hide()
            btn:Show()
        end
    end
    for i = bankUsed + 1, #bankButtons do
        bankButtons[i]:Hide()
    end
    panel.bankButton:SetText(bankMode and L("Bags") or L("Bank"))
    panel.hint:ClearAllPoints()
    if bankMode then
        panel.sourceButton:SetText(Bags.source == "guild" and L("Bank") or L("Guild bank"))
        panel.sourceButton:Show()
        panel.hint:SetPoint("LEFT", panel.sourceButton, "RIGHT", 10, 0)
        panel.hint:SetText(L("Click: store / take out"))
    else
        panel.sourceButton:Hide()
        panel.hint:SetPoint("LEFT", panel.bankButton, "RIGHT", 10, 0)
        if bot and Bags.tradeWith == key(bot) then
            panel.hint:SetText("|cff66ccff" .. L("Trade open:") .. "|r " .. L("click puts in the trade  |  Ctrl-click: move"))
        elseif bot and Bags.vendorNear[key(bot)] then
            panel.hint:SetText("|cff66ff66" .. L("Vendor near the bot:") .. "|r " .. L("click sells  |  Ctrl-click: move"))
        else
            panel.hint:SetText(L("Click: move  |  Right-click: actions  |  Shift: link"))
        end
    end
    for i = labelsUsed + 1, #bagLabels do
        bagLabels[i]:Hide()
    end
    panel.empty:SetText(result and "" or L("Click Refresh to read the bags."))
    panel.empty:ClearAllPoints()
    panel.empty:SetPoint("TOPLEFT", 0, bankMode and -22 or -4)

    -- equipamento
    local entry = bot and BG.Inspect.cache[key(bot)]
    for _, b in ipairs(equipButtons) do
        local link = entry and entry.gear[b.slotId]
        b.link = link
        if link then
            local itemId = tonumber(string.match(link, "item:(%d+)"))
            UI.SetItemButton(b, itemId, 1)
        else
            UI.SetItemButton(b, nil, nil, Data.EmptySlotTexture(b.slotKey))
        end
    end
    local gearErr = bot and Bags.gearError[key(bot)]
    if gearErr then
        panel.gearHint:SetText("|cffff6666" .. L("Equipment:") .. "|r " .. L(gearErr))
    elseif not entry then
        panel.gearHint:SetText(L("Equipment: click Read equipment (bot nearby)."))
    else
        panel.gearHint:SetText("")
    end
    UI.FinishDraw(Bags.Draw)
end

local function create(p)
    panel = p

    local refresh = UI.Button(p, L("Refresh"), 90)
    refresh:SetPoint("TOPLEFT", 8, -8)
    refresh:SetScript("OnClick", function() Bags.Refresh() end)

    local gear = UI.Button(p, L("Read equipment"), 120)
    gear:SetPoint("LEFT", refresh, "RIGHT", 4, 0)
    gear:SetScript("OnClick", function()
        if BG.selectedBot then
            Bags.ReadGear(BG.selectedBot)
        end
    end)

    local grey = UI.Button(p, L("Sell greys"), 110)
    grey:SetPoint("LEFT", gear, "RIGHT", 4, 0)
    grey:SetScript("OnClick", function()
        local bot = BG.selectedBot
        if bot then
            BG.Comm.RunItem("ITEM_ACTION", bot, { "SELL_GREY", 0, 0 }, afterAction(bot, L("Greys sold.")))
        end
    end)

    p.bankButton = UI.Button(p, L("Bank"), 80)
    p.bankButton:SetPoint("LEFT", grey, "RIGHT", 4, 0)
    p.bankButton:SetScript("OnClick", function()
        clearPick()
        Bags.mode = Bags.mode == "bank" and "bags" or "bank"
        local bot = BG.selectedBot
        if Bags.mode == "bank" and bot and not Bags.GetBank(bot) then
            Bags.RefreshBank(bot)
        end
        Bags.Draw()
    end)

    -- só na visão do banco: troca o lado direito entre o banco do bot e o banco da guilda
    p.sourceButton = UI.Button(p, L("Guild bank"), 100)
    p.sourceButton:SetPoint("LEFT", p.bankButton, "RIGHT", 4, 0)
    p.sourceButton:SetScript("OnClick", function()
        Bags.source = Bags.source == "guild" and "bank" or "guild"
        local bot = BG.selectedBot
        if bot and not Bags.GetBank(bot) then
            Bags.RefreshBank(bot)
        end
        Bags.Draw()
    end)
    p.sourceButton:Hide()

    p.hint = UI.Label(p, "", "GameFontDisableSmall")
    p.hint:SetPoint("LEFT", p.bankButton, "RIGHT", 10, 0)

    -- equipamento em duas colunas à esquerda
    p.gearArea = CreateFrame("Frame", nil, p)
    p.gearArea:SetPoint("TOPLEFT", 10, -40)
    p.gearArea:SetWidth(2 * (SLOT + GAP))
    p.gearArea:SetHeight(10 * (SLOT + GAP))
    for i, def in ipairs(Data.EQUIP_SLOTS) do
        local b = UI.ItemButton(p.gearArea, SLOT)
        local col = (i - 1) % 2
        local row = math.floor((i - 1) / 2)
        b:SetPoint("TOPLEFT", col * (SLOT + GAP), -row * (SLOT + GAP))
        b.slotId, b.slotKey, b.label = def.id, def.key, def.label
        b:SetScript("OnClick", onEquipClick)
        b:SetScript("OnEnter", function(self)
            if self.link then
                UI.ShowItemTooltip(self, self.link)
            else
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetText(L(self.label))
                GameTooltip:Show()
            end
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        equipButtons[#equipButtons + 1] = b
    end
    p.gearHint = UI.Label(p, "", "GameFontDisableSmall")
    p.gearHint:SetPoint("TOPLEFT", p.gearArea, "BOTTOMLEFT", 0, -4)
    p.gearHint:SetWidth(2 * (SLOT + GAP) + 40)
    p.gearHint:SetJustifyH("LEFT")

    p.bagArea = CreateFrame("Frame", nil, p)
    p.bagArea:SetPoint("TOPLEFT", p.gearArea, "TOPRIGHT", 16, 0)
    p.bagArea:SetPoint("BOTTOMRIGHT", -8, 8)

    p.empty = UI.Label(p.bagArea, "", "GameFontDisable")
    p.empty:SetPoint("TOPLEFT", 0, -4)

    p:SetScript("OnShow", Bags.Draw)

    -- o bot anda: confere o vendedor a cada 5 s enquanto a aba Bolsa está aberta
    local elapsed = 0
    p:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed >= VENDOR_CHECK and BG.selectedBot and Bags.mode == "bags" then
            elapsed = 0
            Bags.CheckVendor(BG.selectedBot)
        end
    end)
end

local function onShow(bot)
    Bags.Draw()
    if not Bags.Get(bot) then
        Bags.RefreshAll(bot)
    end
end

-- Troca com um bot: quando a janela fecha, relê a bolsa dele (itens que saíram/entraram).
local tradePartner
BG.RegisterEvent("TRADE_SHOW", function()
    tradePartner = UnitName("NPC")
    Bags.tradeWith = tradePartner and key(tradePartner) or nil
    -- item que estava esperando a troca abrir
    local p = pendingTrade
    if p and Bags.tradeWith == key(p.bot) then
        pendingTrade = nil
        BG.Cancel(p.timer)
        BG.After(0.3, function()
            sendTradeItem(p.bot, p.it)
        end)
    end
    Bags.Draw()
end)
BG.RegisterEvent("TRADE_CLOSED", function()
    local bot = tradePartner
    Bags.tradeWith = nil
    tradePartner = nil   -- TRADE_CLOSED pode vir duas vezes
    Bags.Draw()
    if bot and Bags.Get(bot) then
        BG.After(1.0, function()
            Bags.Refresh(bot, true)
        end)
    end
end)

-- Você abriu/fechou um vendedor: confere na hora se o bot também está perto de um.
BG.RegisterEvent("MERCHANT_SHOW", function()
    if BG.selectedBot then
        Bags.CheckVendor(BG.selectedBot)
    end
end)
BG.RegisterEvent("MERCHANT_CLOSED", function()
    if BG.selectedBot then
        BG.After(1.0, function()
            Bags.CheckVendor(BG.selectedBot)
        end)
    end
end)

BG.On("INVENTORY_UPDATED", function() clearPick() Bags.Draw() end)
BG.On("INSPECT_UPDATED", function() Bags.Draw() end)
BG.On("BOT_SELECTED", function() clearPick() Bags.Draw() end)

UI.RegisterTab({ key = "bags", label = "Bags", create = create, onShow = onShow })
