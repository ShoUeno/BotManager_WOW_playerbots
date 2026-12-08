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

Bags.data = {}       -- bot (minúsculo) -> resultado do GET INVENTORY_EXACT
local panel
local slotButtons = {}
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

-- Atualizar = bolsas (bridge) + equipamento (inspeção).
function Bags.RefreshAll(bot)
    bot = bot or BG.selectedBot
    if not bot then
        return
    end
    Bags.Refresh(bot)
    Bags.ReadGear(bot)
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
        { text = L("Put in trade with me"), notCheckable = true, func = function()
            if not (TradeFrame and TradeFrame:IsShown()) then
                InitiateTrade(bot)
            end
            BG.After(0.8, function()
                BG.Comm.RunItem("ITEM_TRADE", bot, { it.bag, it.slot, it.itemId, it.count },
                    afterAction(bot, L("Item placed in the trade.")))
            end)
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
                UI.ShowItemTooltip(self, self.item.itemId)
            end
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        slotButtons[i] = b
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
    local used, labelsUsed = 0, 0
    local y = 0
    if result then
        for _, b in ipairs(result.bags) do
            if b.kind ~= "KEYRING" and b.slotCount > 0 then
                labelsUsed = labelsUsed + 1
                local label = getBagLabel(labelsUsed)
                label:ClearAllPoints()
                label:SetPoint("TOPLEFT", 0, -y)
                label:SetText(bagTitle(b))
                label:Show()
                y = y + 16
                for s = 0, b.slotCount - 1 do
                    local slot = b.slotStart + s
                    used = used + 1
                    local btn = getSlotButton(used)
                    local col = s % PER_ROW
                    local row = math.floor(s / PER_ROW)
                    btn:ClearAllPoints()
                    btn:SetPoint("TOPLEFT", col * (SLOT + GAP), -(y + row * (SLOT + GAP)))
                    btn.bag, btn.slot = b.bag, slot
                    btn.item = itemAt(result, b.bag, slot)
                    UI.SetItemButton(btn, btn.item and btn.item.itemId, btn.item and btn.item.count)
                    if picked and picked.bag == b.bag and picked.slot == slot then
                        picked.button = btn
                        btn.mark:Show()
                    else
                        btn.mark:Hide()
                    end
                    btn:Show()
                end
                y = y + (math.floor((b.slotCount - 1) / PER_ROW) + 1) * (SLOT + GAP) + 6
            end
        end
    end
    for i = used + 1, #slotButtons do
        slotButtons[i]:Hide()
    end
    for i = labelsUsed + 1, #bagLabels do
        bagLabels[i]:Hide()
    end
    panel.empty:SetText(result and "" or L("Click Refresh to read the bags."))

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

    local hint = UI.Label(p, L("Click: move  |  Right-click: actions  |  Shift: link"), "GameFontDisableSmall")
    hint:SetPoint("LEFT", grey, "RIGHT", 10, 0)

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
end)
BG.RegisterEvent("TRADE_CLOSED", function()
    local bot = tradePartner
    tradePartner = nil   -- TRADE_CLOSED pode vir duas vezes
    if bot and Bags.Get(bot) then
        BG.After(1.0, function()
            Bags.Refresh(bot, true)
        end)
    end
end)

BG.On("INVENTORY_UPDATED", function() clearPick() Bags.Draw() end)
BG.On("INSPECT_UPDATED", function() Bags.Draw() end)
BG.On("BOT_SELECTED", function() clearPick() Bags.Draw() end)

UI.RegisterTab({ key = "bags", label = "Bags", create = create, onShow = onShow })
