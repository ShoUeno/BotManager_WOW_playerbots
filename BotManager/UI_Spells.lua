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

UI.RegisterTab({ key = "spells", label = "Spells", create = create, onShow = onShow })
