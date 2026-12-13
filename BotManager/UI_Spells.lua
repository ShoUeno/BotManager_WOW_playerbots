-- BotManager: aba Magias (livro de magias do bot, lançar, ignorar/liberar)
local BG = BotManager
local L = BG.L
local UI = BG.UI
local Data = BG.Data
local Spells = {}
BG.Spells = Spells

local ROW_H = 22
local ROWS = 19

local panel
Spells.list = {}   -- bot -> lista { spellId, ignored }

local function key(bot)
    return string.lower(bot or "")
end

local function rankNumber(rank)
    return tonumber(string.match(rank or "", "(%d+)")) or 0
end

-- ---------------------------------------------------------------------------
-- Preferências salvas: o servidor perde a lista de ignoradas (logout,
-- maintenance, reinício). O addon guarda em BotManagerDB e reaplica.
-- ---------------------------------------------------------------------------
local RESYNC = 120          -- segundos entre conferências dos bots com preferência
local IGNORE_GAP = 0.3      -- bridge aceita 8 SPELLBOOK_IGNORE a cada 2 s
Spells.synced = {}          -- bot -> GetTime() da última conferência
Spells.syncing = {}

local function saved(bot, create)
    if not BotManagerDB then
        return nil
    end
    BotManagerDB.ignoredSpells = BotManagerDB.ignoredSpells or {}
    local realm = GetRealmName() or ""
    local byRealm = BotManagerDB.ignoredSpells[realm]
    if not byRealm and create then
        byRealm = {}
        BotManagerDB.ignoredSpells[realm] = byRealm
    end
    if not byRealm then
        return nil
    end
    local t = byRealm[key(bot)]
    if not t and create then
        t = {}
        byRealm[key(bot)] = t
    end
    return t
end

function Spells.SaveIgnored(bot, spellId, ignored)
    if ignored then
        saved(bot, true)[spellId] = GetSpellInfo(spellId) or true
    else
        local t = saved(bot)
        if t then
            t[spellId] = nil
            -- liberar uma patente libera o nome todo (o bot compara pelo nome)
            local spellName = GetSpellInfo(spellId)
            for id, n in pairs(t) do
                if spellName and (n == spellName or GetSpellInfo(id) == spellName) then
                    t[id] = nil
                end
            end
        end
    end
end

function Spells.HasSaved(bot)
    local t = saved(bot)
    return t ~= nil and next(t) ~= nil
end

-- Diferença entre o que foi salvo e o que o servidor diz. Devolve a lista
-- de spellIds a ignorar no bot.
function Spells.Missing(bot, spells)
    local t = saved(bot)
    if not t or not next(t) then
        return {}
    end
    local byId, byName, nameIgnored = {}, {}, {}
    for _, s in ipairs(spells) do
        byId[s.spellId] = s
        local name = GetSpellInfo(s.spellId)
        if name then
            byName[name] = byName[name] or {}
            table.insert(byName[name], s)
            if s.ignored then
                nameIgnored[name] = true
            end
        end
    end
    local todo, queued = {}, {}
    for id, n in pairs(t) do
        local name = type(n) == "string" and n or GetSpellInfo(id)
        local s = byId[id]
        if s then
            if not s.ignored and not (name and nameIgnored[name]) and not queued[id] then
                todo[#todo + 1] = id
                queued[id] = true
                if name then nameIgnored[name] = true end
            end
        elseif name and byName[name] and not nameIgnored[name] then
            -- o bot trocou de patente: ignora a que ele tem
            local other = byName[name][1].spellId
            if not queued[other] then
                todo[#todo + 1] = other
                queued[other] = true
            end
            nameIgnored[name] = true
        end
    end
    table.sort(todo)
    return todo
end

-- Reaplica as ignoradas que o servidor perdeu.
function Spells.Sync(bot, spells)
    local todo = Spells.Missing(bot, spells)
    Spells.synced[key(bot)] = GetTime()
    if #todo == 0 or Spells.syncing[key(bot)] then
        return
    end
    Spells.syncing[key(bot)] = true
    local byId = {}
    for _, s in ipairs(spells) do
        byId[s.spellId] = s
    end
    local done, i = 0, 0
    local function nextOne()
        i = i + 1
        local id = todo[i]
        if not id then
            Spells.syncing[key(bot)] = nil
            if done > 0 then
                BG.SetStatus(L("%s: %d ignored spells restored.", bot, done), "ok")
            end
            Spells.Draw()
            return
        end
        BG.Comm.SetSpellIgnored(bot, id, "IGNORE", function(ok, _, ignored)
            if ok and ignored then
                done = done + 1
                if byId[id] then
                    byId[id].ignored = true
                end
            end
            BG.After(IGNORE_GAP, nextOne)
        end)
    end
    nextOne()
end

-- Confere em segundo plano os bots do grupo que têm preferência salva.
function Spells.CheckGroup(force)
    if not BG.Comm.connected or UnitAffectingCombat("player") then
        return
    end
    local now = GetTime()
    for _, bot in ipairs(BG.UI.GroupNames and BG.UI.GroupNames() or {}) do
        local k = key(bot)
        if Spells.HasSaved(bot) and not Spells.syncing[k]
            and (force or not Spells.synced[k] or now - Spells.synced[k] >= RESYNC) then
            Spells.synced[k] = now
            BG.Comm.GetSpellbook(bot, function(spells, err)
                if err then
                    Spells.synced[k] = nil
                    return
                end
                Spells.list[k] = spells
                Spells.Sync(bot, spells)
                Spells.Draw()
            end)
        end
    end
end

function Spells.Refresh(bot, quiet)
    bot = bot or BG.selectedBot
    if not bot then
        return
    end
    if not quiet then
        BG.SetStatus(L("Reading %s's spells...", bot), "info")
    end
    BG.Comm.GetSpellbook(bot, function(spells, err)
        if err then
            BG.SetStatus(L("Spells: %s", Data.Reason(err)), "err")
            return
        end
        Spells.list[key(bot)] = spells
        if not quiet then
            BG.SetStatus(L("%d spells.", #spells), "ok")
        end
        Spells.Draw()
        Spells.Sync(bot, spells)
    end)
end

local function visibleRows(bot)
    local spells = Spells.list[key(bot)] or {}
    local filter = string.lower(panel.search:GetText() or "")
    local onlyTop = panel.onlyTop:GetChecked()
    local onlyIgnored = panel.onlyIgnored:GetChecked()

    local rows = {}
    local best = {}   -- nome -> linha com maior patente
    for _, s in ipairs(spells) do
        local name, rank, icon = GetSpellInfo(s.spellId)
        if name and (filter == "" or string.find(string.lower(name), filter, 1, true))
            and (not onlyIgnored or s.ignored) then
            local row = { spell = s, name = name, rank = rank or "", icon = icon, rankN = rankNumber(rank) }
            if onlyTop then
                local cur = best[name]
                if not cur or row.rankN > cur.rankN then
                    best[name] = row
                end
            else
                rows[#rows + 1] = row
            end
        end
    end
    if onlyTop then
        for _, row in pairs(best) do
            rows[#rows + 1] = row
        end
    end
    table.sort(rows, function(a, b)
        if a.name ~= b.name then
            return a.name < b.name
        end
        return a.rankN > b.rankN
    end)
    return rows
end

function Spells.Draw()
    if not panel or not panel:IsShown() then
        return
    end
    local bot = BG.selectedBot
    local rows = bot and visibleRows(bot) or {}
    local all = bot and Spells.list[key(bot)]
    local ignoredCount = 0
    for _, s in ipairs(all or {}) do
        if s.ignored then
            ignoredCount = ignoredCount + 1
        end
    end
    panel.count:SetText(all and L("%d spells, %d ignored", #all, ignoredCount) or "")

    FauxScrollFrame_Update(panel.scroll, #rows, ROWS, ROW_H)
    local offset = FauxScrollFrame_GetOffset(panel.scroll)
    for i = 1, ROWS do
        local row = panel.rows[i]
        local item = rows[i + offset]
        row.item = item
        if item then
            row.icon:SetTexture(item.icon)
            row.icon:SetDesaturated(item.spell.ignored and 1 or nil)
            local color = item.spell.ignored and "|cff808080" or "|cffffffff"
            row.text:SetText(string.format("%s%s|r |cffa0a0a0%s|r", color, item.name, item.rank))
            row.state:SetText(item.spell.ignored and ("|cffff6666" .. L("ignored") .. "|r") or ("|cff66ff66" .. L("in use") .. "|r"))
            row:Show()
        else
            row:Hide()
        end
    end
end

local function cast(bot, item)
    BG.Comm.CastSpell(bot, item.spell.spellId, function(ok, reason, target)
        if ok then
            if target and target ~= "" then
                BG.SetStatus(L("%s cast %s on %s.", bot, item.name, target), "ok")
            else
                BG.SetStatus(L("%s cast %s.", bot, item.name), "ok")
            end
        else
            BG.SetStatus(item.name .. ": " .. Data.Reason(reason), "err")
        end
    end)
end

local function toggleIgnore(bot, item)
    local action = item.spell.ignored and "ALLOW" or "IGNORE"
    BG.Comm.SetSpellIgnored(bot, item.spell.spellId, action, function(ok, reason, ignored)
        if ok then
            item.spell.ignored = ignored
            Spells.SaveIgnored(bot, item.spell.spellId, ignored)
            BG.SetStatus(string.format("%s: %s.", item.name,
                ignored and L("the bot will no longer use it on its own") or L("the bot uses it again")), "ok")
            Spells.Draw()
        else
            BG.SetStatus(item.name .. ": " .. Data.Reason(reason), "err")
        end
    end)
end

local function create(p)
    panel = p
    local refresh = UI.Button(p, L("Refresh"), 90)
    refresh:SetPoint("TOPLEFT", 8, -8)
    refresh:SetScript("OnClick", function() Spells.Refresh() end)

    p.search = CreateFrame("EditBox", "BotManagerSpellSearch", p, "InputBoxTemplate")
    p.search:SetWidth(140)
    p.search:SetHeight(18)
    p.search:SetAutoFocus(false)
    p.search:SetPoint("LEFT", refresh, "RIGHT", 52, 0)
    p.search:SetScript("OnTextChanged", function() Spells.Draw() end)
    p.search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    local searchLabel = UI.Label(p, L("Search:"), "GameFontHighlightSmall")
    searchLabel:SetPoint("RIGHT", p.search, "LEFT", -6, 0)

    p.onlyTop = CreateFrame("CheckButton", nil, p, "UICheckButtonTemplate")
    p.onlyTop:SetWidth(20)
    p.onlyTop:SetHeight(20)
    p.onlyTop:SetPoint("LEFT", p.search, "RIGHT", 10, 0)
    p.onlyTop:SetChecked(true)
    p.onlyTop:SetScript("OnClick", function() Spells.Draw() end)
    local topLabel = UI.Label(p, L("highest rank only"), "GameFontHighlightSmall")
    topLabel:SetPoint("LEFT", p.onlyTop, "RIGHT", 2, 0)

    p.onlyIgnored = CreateFrame("CheckButton", nil, p, "UICheckButtonTemplate")
    p.onlyIgnored:SetWidth(20)
    p.onlyIgnored:SetHeight(20)
    p.onlyIgnored:SetPoint("LEFT", topLabel, "RIGHT", 10, 0)
    p.onlyIgnored:SetScript("OnClick", function() Spells.Draw() end)
    local ignLabel = UI.Label(p, L("ignored only"), "GameFontHighlightSmall")
    ignLabel:SetPoint("LEFT", p.onlyIgnored, "RIGHT", 2, 0)

    p.count = UI.Label(p, "", "GameFontNormalSmall")
    p.count:SetPoint("TOPRIGHT", -12, -14)

    local hint = UI.Label(p, L("Click: the bot casts the spell.  Right-click: ignore / use again (ignored = the bot does not use it on its own in combat)."),
        "GameFontDisableSmall")
    hint:SetPoint("TOPLEFT", 10, -36)

    local box = CreateFrame("Frame", nil, p)
    box:SetPoint("TOPLEFT", 8, -52)
    box:SetPoint("BOTTOMRIGHT", -8, 8)
    UI.Backdrop(box, 0.3)
    p.scroll = CreateFrame("ScrollFrame", "BotManagerSpellScroll", box, "FauxScrollFrameTemplate")
    p.scroll:SetPoint("TOPLEFT", 4, -4)
    p.scroll:SetPoint("BOTTOMRIGHT", -26, 4)
    p.scroll:SetScript("OnVerticalScroll", function(self, offset)
        FauxScrollFrame_OnVerticalScroll(self, offset, ROW_H, Spells.Draw)
    end)
    p.rows = {}
    for i = 1, ROWS do
        local row = CreateFrame("Button", nil, box)
        row:SetHeight(ROW_H)
        row:SetPoint("TOPLEFT", 4, -4 - (i - 1) * ROW_H)
        row:SetPoint("RIGHT", box, "RIGHT", -28, 0)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetWidth(ROW_H - 2)
        row.icon:SetHeight(ROW_H - 2)
        row.icon:SetPoint("LEFT", 2, 0)
        row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
        row.text:SetJustifyH("LEFT")
        row.state = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.state:SetPoint("RIGHT", -6, 0)
        row:SetScript("OnClick", function(self, button)
            local bot = BG.selectedBot
            if not bot or not self.item then
                return
            end
            if button == "RightButton" then
                toggleIgnore(bot, self.item)
            else
                cast(bot, self.item)
            end
        end)
        row:SetScript("OnEnter", function(self)
            if not self.item then
                return
            end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetHyperlink("spell:" .. self.item.spell.spellId)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        p.rows[i] = row
    end
    p:SetScript("OnShow", Spells.Draw)
end

local function onShow(bot)
    Spells.Draw()
    if not Spells.list[key(bot)] then
        Spells.Refresh(bot)
    end
end

BG.On("BOT_SELECTED", function() Spells.Draw() end)

-- Bot que sai do grupo (logout, maintenance) é conferido de novo ao voltar.
local checkTimer
local function scheduleCheck(delay, force)
    BG.Cancel(checkTimer)
    checkTimer = BG.After(delay, function()
        checkTimer = nil
        local present = {}
        for _, bot in ipairs(BG.UI.GroupNames and BG.UI.GroupNames() or {}) do
            present[key(bot)] = true
        end
        for k in pairs(Spells.synced) do
            if not present[k] then
                Spells.synced[k] = nil
            end
        end
        Spells.CheckGroup(force)
    end)
end
BG.On("BRIDGE_CONNECTED", function() scheduleCheck(3, true) end)
BG.RegisterEvent("PARTY_MEMBERS_CHANGED", function() scheduleCheck(5) end)
BG.RegisterEvent("RAID_ROSTER_UPDATE", function() scheduleCheck(5) end)
local tick = CreateFrame("Frame")
local elapsedSum = 0
tick:SetScript("OnUpdate", function(_, elapsed)
    elapsedSum = elapsedSum + elapsed
    if elapsedSum >= 30 then
        elapsedSum = 0
        Spells.CheckGroup(false)
    end
end)

UI.RegisterTab({ key = "spells", label = "Spells", create = create, onShow = onShow })
