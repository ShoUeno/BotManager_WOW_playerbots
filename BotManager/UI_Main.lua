-- BotManager: janela principal, lista de bots e abas
local BG = BotManager
local L = BG.L
local UI = {}
BG.UI = UI

local WIDTH, HEIGHT = 900, 620
local LIST_WIDTH = 150

UI.tabs = {}
UI.tabOrder = {}
BG.selectedBot = nil

local frame

-- ---------------------------------------------------------------------------
-- Utilidades de interface
-- ---------------------------------------------------------------------------
function UI.Button(parent, text, width, height)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetWidth(width or 100)
    b:SetHeight(height or 22)
    b:SetText(text)
    return b
end

function UI.Label(parent, text, template)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontNormal")
    fs:SetText(text or "")
    return fs
end

function UI.Backdrop(f, alpha)
    f:SetBackdrop({
        bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    f:SetBackdropColor(0, 0, 0, alpha or 0.5)
    f:SetBackdropBorderColor(0.4, 0.4, 0.4, 1)
end

-- Botão de item (ícone, contagem, borda de qualidade).
function UI.ItemButton(parent, size)
    local b = CreateFrame("Button", nil, parent)
    b:SetWidth(size or 34)
    b:SetHeight(size or 34)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    b.count:SetPoint("BOTTOMRIGHT", -2, 2)
    b.border = b:CreateTexture(nil, "OVERLAY")
    b.border:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    b.border:SetBlendMode("ADD")
    b.border:SetPoint("CENTER")
    b.border:SetWidth((size or 34) * 1.8)
    b.border:SetHeight((size or 34) * 1.8)
    b.border:Hide()
    b.mark = b:CreateTexture(nil, "OVERLAY")
    b.mark:SetTexture("Interface\\Buttons\\CheckButtonHilight")
    b.mark:SetBlendMode("ADD")
    b.mark:SetAllPoints()
    b.mark:Hide()
    -- cadeado no canto: item soulbound do bot (o bridge manda essa informação)
    b.bound = b:CreateTexture(nil, "OVERLAY")
    b.bound:SetTexture("Interface\\LFGFrame\\UI-LFG-ICON-LOCK")
    b.bound:SetWidth(math.floor((size or 34) * 0.45))
    b.bound:SetHeight(math.floor((size or 34) * 0.45))
    b.bound:SetPoint("TOPLEFT", 1, -1)
    b.bound:Hide()
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    return b
end

-- Itens que o cliente ainda não conhece chegam do servidor depois (o 3.3.5 não
-- tem evento para isso): quem desenha chama UI.RetryLater(fn) e tenta de novo.
local retryCount = {}
function UI.RetryLater(fn)
    retryCount[fn] = (retryCount[fn] or 0) + 1
    if retryCount[fn] > 5 then
        retryCount[fn] = 0
        return
    end
    BG.After(1, fn)
end

-- Chamado no fim de um desenho: tenta de novo se faltou algum item, senão zera a contagem.
function UI.FinishDraw(fn)
    if UI.missingItems then
        UI.RetryLater(fn)
    else
        retryCount[fn] = 0
    end
    UI.missingItems = false
end
UI.missingItems = false

function UI.SetItemButton(b, itemId, count, emptyTexture, soulbound)
    b.itemId = itemId
    if b.bound then
        if soulbound and itemId and itemId ~= 0 then b.bound:Show() else b.bound:Hide() end
    end
    if not itemId or itemId == 0 then
        b.icon:SetTexture(emptyTexture or "Interface\\PaperDoll\\UI-Backpack-EmptySlot")
        b.icon:SetVertexColor(1, 1, 1)
        b.count:SetText("")
        b.border:Hide()
        return
    end
    local link, texture, quality = BG.ItemDisplay(itemId)
    if not link then
        UI.missingItems = true
    end
    b.icon:SetTexture(texture)
    b.count:SetText((count and count > 1) and count or "")
    if quality and quality >= 2 then
        local c = BG.Data.QUALITY_COLORS[quality]
        b.border:SetVertexColor(c[1], c[2], c[3])
        b.border:Show()
    else
        b.border:Hide()
    end
end

-- soulbound: true/false quando se sabe o vínculo do item do bot (o tooltip genérico do jogo
-- mostra "Binds when ..." do modelo do item, não o estado do item do bot); nil = não mostra.
function UI.ShowItemTooltip(owner, itemIdOrLink, soulbound)
    if not itemIdOrLink or itemIdOrLink == 0 then
        return
    end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    if type(itemIdOrLink) == "number" then
        GameTooltip:SetHyperlink("item:" .. itemIdOrLink .. ":0:0:0:0:0:0:0")
    else
        GameTooltip:SetHyperlink(itemIdOrLink)
    end
    if soulbound == true then
        GameTooltip:AddLine(BG.L("Soulbound to the bot (cannot be traded)"), 1, 0.5, 0.25)
    elseif soulbound == false then
        GameTooltip:AddLine(BG.L("Not soulbound (can be traded)"), 0.4, 1, 0.4)
    end
    GameTooltip:Show()
end

-- Menu de contexto (EasyMenu existe no 3.3.5).
local menuFrame = CreateFrame("Frame", "BotManagerMenu", UIParent, "UIDropDownMenuTemplate")
function UI.Menu(entries)
    EasyMenu(entries, menuFrame, "cursor", 0, 0, "MENU")
end

-- Confirmação genérica.
StaticPopupDialogs["BOTMANAGER_CONFIRM"] = {
    text = "%s",
    button1 = YES,
    button2 = NO,
    OnAccept = function(self, data)
        if data and data.fn then
            data.fn()
        end
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

function UI.Confirm(text, fn)
    local dialog = StaticPopup_Show("BOTMANAGER_CONFIRM", text)
    if dialog then
        dialog.data = { fn = fn }
    end
end

-- ---------------------------------------------------------------------------
-- Status
-- ---------------------------------------------------------------------------
function BG.SetStatus(text, kind)
    if not frame then
        return
    end
    local r, g, b = 1, 0.82, 0
    if kind == "ok" then
        r, g, b = 0.3, 1, 0.3
    elseif kind == "err" then
        r, g, b = 1, 0.3, 0.3
    elseif kind == "info" then
        r, g, b = 0.8, 0.8, 0.8
    end
    frame.status:SetTextColor(r, g, b)
    frame.status:SetText(text or "")
end

function BG.ReportResult(okText, ok, reason)
    if ok then
        BG.SetStatus(okText, "ok")
    else
        BG.SetStatus(L("Failed: %s", BG.Data.Reason(reason)), "err")
    end
end

-- ---------------------------------------------------------------------------
-- Lista de bots (membros do grupo)
-- ---------------------------------------------------------------------------
local botButtons = {}

local function groupMembers()
    local list = {}
    local me = UnitName("player")
    if GetNumRaidMembers() > 0 then
        for i = 1, GetNumRaidMembers() do
            local name = UnitName("raid" .. i)
            if name and name ~= me then
                list[#list + 1] = { name = name, unit = "raid" .. i }
            end
        end
    else
        for i = 1, GetNumPartyMembers() do
            local name = UnitName("party" .. i)
            if name then
                list[#list + 1] = { name = name, unit = "party" .. i }
            end
        end
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

function UI.GroupNames()
    local names = {}
    for _, m in ipairs(groupMembers()) do
        names[#names + 1] = m.name
    end
    return names
end

function UI.RefreshBotList()
    if not frame then
        return
    end
    local members = groupMembers()
    for i, m in ipairs(members) do
        local b = botButtons[i]
        if not b then
            b = CreateFrame("Button", nil, frame.list)
            b:SetWidth(LIST_WIDTH - 12)
            b:SetHeight(20)
            b:SetPoint("TOPLEFT", 6, -6 - (i - 1) * 21)
            b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
            b.sel = b:CreateTexture(nil, "BACKGROUND")
            b.sel:SetAllPoints()
            b.sel:SetTexture("Interface\\QuestFrame\\UI-QuestLogTitleHighlight")
            b.sel:SetBlendMode("ADD")
            b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            b.text:SetPoint("LEFT", 4, 0)
            b.text:SetJustifyH("LEFT")
            b:SetScript("OnClick", function(self)
                UI.SelectBot(self.botName)
            end)
            botButtons[i] = b
        end
        b.botName = m.name
        local _, class = UnitClass(m.unit)
        local color = class and RAID_CLASS_COLORS[class]
        local level = UnitLevel(m.unit) or 0
        b.text:SetText(string.format("%s |cff999999%d|r", m.name, level))
        if color then
            b.text:SetTextColor(color.r, color.g, color.b)
        else
            b.text:SetTextColor(1, 1, 1)
        end
        if BG.SameName(m.name, BG.selectedBot) then
            b.sel:Show()
        else
            b.sel:Hide()
        end
        b:Show()
    end
    for i = #members + 1, #botButtons do
        botButtons[i]:Hide()
    end
    if #members == 0 then
        frame.emptyList:Show()
    else
        frame.emptyList:Hide()
    end
end

function UI.SelectBot(name)
    BG.selectedBot = name
    UI.RefreshBotList()
    frame.title:SetText("Bot Manager - " .. (name or ""))
    BG.SetStatus("")
    BG.Fire("BOT_SELECTED", name)
    local tab = UI.tabs[UI.currentTab]
    if tab and tab.onShow and name then
        tab.onShow(name)
    end
end

-- ---------------------------------------------------------------------------
-- Abas
-- ---------------------------------------------------------------------------
-- def = { key, label, create = fn(panel), onShow = fn(botName) }
function UI.RegisterTab(def)
    UI.tabs[def.key] = def
    UI.tabOrder[#UI.tabOrder + 1] = def.key
end

function UI.ShowTab(key)
    UI.currentTab = key
    for _, k in ipairs(UI.tabOrder) do
        local t = UI.tabs[k]
        if t.panel then
            if k == key then
                t.panel:Show()
                t.button:LockHighlight()
            else
                t.panel:Hide()
                t.button:UnlockHighlight()
            end
        end
    end
    local t = UI.tabs[key]
    if t and t.onShow and BG.selectedBot then
        t.onShow(BG.selectedBot)
    end
end

local function createFrame()
    frame = CreateFrame("Frame", "BotManagerFrame", UIParent)
    frame:SetWidth(WIDTH)
    frame:SetHeight(HEIGHT)
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    frame:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 32, edgeSize = 32,
        insets = { left = 11, right = 12, top = 12, bottom = 11 },
    })
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        BotManagerDB.window = { point = point, relPoint = relPoint, x = x, y = y }
    end)
    local pos = BotManagerDB and BotManagerDB.window
    if pos and pos.point then
        frame:SetPoint(pos.point, UIParent, pos.relPoint, pos.x, pos.y)
    else
        frame:SetPoint("CENTER")
    end
    table.insert(UISpecialFrames, "BotManagerFrame")

    frame.title = UI.Label(frame, "Bot Manager", "GameFontNormalLarge")
    frame.title:SetPoint("TOP", 0, -18)

    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -6, -6)

    local options = UI.Button(frame, L("Options"), 80, 20)
    options:SetPoint("RIGHT", close, "LEFT", -2, 0)
    options:SetScript("OnClick", function()
        if BG.OpenOptions then
            BG.OpenOptions()
        end
    end)

    -- lista de bots
    frame.list = CreateFrame("Frame", nil, frame)
    frame.list:SetPoint("TOPLEFT", 16, -44)
    frame.list:SetPoint("BOTTOMLEFT", 16, 40)
    frame.list:SetWidth(LIST_WIDTH)
    UI.Backdrop(frame.list, 0.4)
    frame.emptyList = UI.Label(frame.list, L("No bots in your group."), "GameFontDisableSmall")
    frame.emptyList:SetPoint("TOP", 0, -12)
    frame.emptyList:SetWidth(LIST_WIDTH - 10)

    -- área das abas
    frame.content = CreateFrame("Frame", nil, frame)
    frame.content:SetPoint("TOPLEFT", frame.list, "TOPRIGHT", 8, -28)
    frame.content:SetPoint("BOTTOMRIGHT", -16, 40)
    UI.Backdrop(frame.content, 0.3)

    local prev
    for _, key in ipairs(UI.tabOrder) do
        local t = UI.tabs[key]
        t.button = UI.Button(frame, L(t.label), 94, 22)
        if prev then
            t.button:SetPoint("LEFT", prev, "RIGHT", 4, 0)
        else
            t.button:SetPoint("BOTTOMLEFT", frame.content, "TOPLEFT", 0, 4)
        end
        t.button:SetScript("OnClick", function()
            UI.ShowTab(key)
        end)
        prev = t.button
        t.panel = CreateFrame("Frame", nil, frame.content)
        t.panel:SetAllPoints()
        t.panel:Hide()
        t.create(t.panel)
    end

    frame.status = UI.Label(frame, "", "GameFontNormalSmall")
    frame.status:SetPoint("BOTTOMLEFT", 20, 18)
    frame.status:SetPoint("BOTTOMRIGHT", -20, 18)
    frame.status:SetJustifyH("LEFT")

    frame.bridge = UI.Label(frame, "", "GameFontDisableSmall")
    frame.bridge:SetPoint("TOPLEFT", 20, -20)

    frame:SetScript("OnShow", function()
        UI.RefreshBotList()
        UI.UpdateBridgeLabel()
    end)
end

function UI.UpdateBridgeLabel()
    if not frame then
        return
    end
    if BG.Comm.connected then
        frame.bridge:SetText("|cff33ff33" .. L("bridge connected") .. "|r")
    else
        frame.bridge:SetText("|cffff6666" .. L("bridge not answering") .. "|r")
    end
end

BG.On("BRIDGE_CONNECTED", function()
    UI.UpdateBridgeLabel()
end)

function BG.ToggleMain()
    if not frame then
        createFrame()
        frame:Hide()   -- frame novo nasce visível; o toggle abaixo mostra
        UI.ShowTab(UI.tabOrder[1])
    end
    if frame:IsShown() then
        frame:Hide()
    else
        frame:Show()
        if not BG.Comm.connected then
            BG.Comm.SendHello()
        end
        if not BG.selectedBot then
            local first = groupMembers()[1]
            if first then
                UI.SelectBot(first.name)
            end
        end
    end
end

BG.RegisterEvent("PARTY_MEMBERS_CHANGED", function() UI.RefreshBotList() end)
BG.RegisterEvent("RAID_ROSTER_UPDATE", function() UI.RefreshBotList() end)
