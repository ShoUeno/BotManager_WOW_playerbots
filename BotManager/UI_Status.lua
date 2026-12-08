-- BotManager: aba Status (resumo do bot, perícias com nível, emblemas)
local BG = BotManager
local L = BG.L
local UI = BG.UI
local Data = BG.Data
local Status = {}
BG.Status = Status

local SKILL_ROWS = 16     -- por coluna
local EMBLEM_ROWS = 8

local panel
Status.stats = {}
Status.detail = {}
Status.emblems = {}

local function key(bot)
    return string.lower(bot or "")
end

local CATEGORY_LABEL = {
    profession = "Profession", secondary = "Secondary", class = "Class", weapon = "Weapon",
}
local CATEGORY_ORDER = { profession = 1, secondary = 2, weapon = 3, class = 4 }

local function money(g, s, c)
    return string.format("|cffffd700%dg|r |cffc7c7cf%ds|r |cffeda55f%dc|r", g or 0, s or 0, c or 0)
end

local function pctColor(p)
    if p >= 70 then
        return "|cff66ff66"
    elseif p >= 30 then
        return "|cffffff00"
    end
    return "|cffff6666"
end

function Status.Refresh(bot)
    bot = bot or BG.selectedBot
    if not bot then
        return
    end
    BG.SetStatus(L("Reading %s's status...", bot), "info")
    local pending = 4
    local failed
    local function step(err)
        if err then
            failed = failed or err
        end
        pending = pending - 1
        Status.Draw()
        if pending == 0 then
            if failed then
                BG.SetStatus(L("Status: part did not arrive (%s).", Data.Reason(failed)), "err")
            else
                BG.SetStatus(L("Status updated."), "ok")
            end
        end
    end
    BG.Comm.GetStats(bot, function(s, err)
        Status.stats[key(bot)] = s or Status.stats[key(bot)]
        step(err)
    end)
    BG.Comm.GetDetail(bot, function(d, err)
        Status.detail[key(bot)] = d or Status.detail[key(bot)]
        step(err)
    end)
    BG.Prof.LoadSkills(bot, function(_, err)
        step(err)
    end)
    BG.Comm.GetEmblems(bot, function(e, err)
        Status.emblems[key(bot)] = e or Status.emblems[key(bot)]
        step(err)
    end)
end

local function line(label, value)
    return "|cffffd100" .. L(label) .. ":|r  " .. (value or "-")
end

function Status.Draw()
    if not panel or not panel:IsShown() then
        return
    end
    UI.missingItems = false
    local bot = BG.selectedBot
    local s = bot and Status.stats[key(bot)]
    local d = bot and Status.detail[key(bot)]

    local lines = {}
    if d then
        lines[#lines + 1] = line("Level", tostring(d.level))
        lines[#lines + 1] = line("Race / class", L(d.race) .. " " .. L(d.className))
        lines[#lines + 1] = line("Talents", table.concat(d.tabs, " / "))
        lines[#lines + 1] = line("Average item level", tostring(d.itemLevel))
    end
    if s then
        if not d then
            lines[#lines + 1] = line("Level", tostring(s.level))
        end
        lines[#lines + 1] = line("Money", money(s.gold, s.silver, s.copper))
        local free = s.bagTotal - s.bagUsed
        lines[#lines + 1] = line("Bags", L("%d / %d  (%s%d free|r)", s.bagUsed, s.bagTotal,
            free > 4 and "|cff66ff66" or "|cffff6666", free))
        lines[#lines + 1] = line("Durability", pctColor(s.durability) .. s.durability .. "%|r")
        lines[#lines + 1] = line("Level XP", s.xp .. "%")
        lines[#lines + 1] = line("Mana", s.mana .. "%")
    end
    if #lines == 0 then
        lines[1] = bot and L("Click Refresh.") or L("Select a bot.")
    end
    panel.summary:SetText(table.concat(lines, "\n"))

    -- emblemas
    local e = bot and Status.emblems[key(bot)]
    local items = e and e.items or {}
    for i = 1, EMBLEM_ROWS do
        local row = panel.emblems[i]
        local it = items[i]
        if it then
            local link, texture = BG.ItemDisplay(it.itemId)
            row.icon:SetTexture(texture)
            row.text:SetText((link or ("#" .. it.itemId)) .. "  |cffffffffx" .. it.count .. "|r")
            row.itemId = it.itemId
            row:Show()
        else
            row.itemId = nil
            row:Hide()
        end
    end
    panel.noEmblems:SetText((e and #items == 0) and L("No emblems.") or "")

    -- perícias
    local skills = {}
    for _, sk in ipairs(bot and BG.Prof.skills[key(bot)] or {}) do
        skills[#skills + 1] = sk
    end
    table.sort(skills, function(a, b)
        local oa, ob = CATEGORY_ORDER[a.category] or 9, CATEGORY_ORDER[b.category] or 9
        if oa ~= ob then
            return oa < ob
        end
        return a.name < b.name
    end)
    for i, row in ipairs(panel.skillRows) do
        local sk = skills[i]
        if sk then
            row.name:SetText(BG.Prof.SkillName(sk) .. "  |cff808080" .. L(CATEGORY_LABEL[sk.category] or sk.category) .. "|r")
            row.value:SetText(sk.value .. " / " .. sk.max)
            row.bar:SetMinMaxValues(0, math.max(1, sk.max))
            row.bar:SetValue(sk.value)
            if sk.category == "profession" or sk.category == "secondary" then
                row.bar:SetStatusBarColor(0.2, 0.5, 1)
            else
                row.bar:SetStatusBarColor(0.6, 0.6, 0.6)
            end
            row:Show()
        else
            row:Hide()
        end
    end
    UI.FinishDraw(Status.Draw)
end

local function create(p)
    panel = p
    local refresh = UI.Button(p, L("Refresh"), 90)
    refresh:SetPoint("TOPLEFT", 8, -8)
    refresh:SetScript("OnClick", function() Status.Refresh() end)

    local note = UI.Label(p, L("The server does not send attributes (strength, attack power, crit...). Inspect the bot for those."),
        "GameFontDisableSmall")
    note:SetPoint("LEFT", refresh, "RIGHT", 10, 0)

    -- resumo
    local sumBox = CreateFrame("Frame", nil, p)
    sumBox:SetPoint("TOPLEFT", 8, -40)
    sumBox:SetWidth(270)
    sumBox:SetHeight(200)
    UI.Backdrop(sumBox, 0.3)
    p.summary = sumBox:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    p.summary:SetPoint("TOPLEFT", 10, -10)
    p.summary:SetPoint("RIGHT", -10, 0)
    p.summary:SetJustifyH("LEFT")
    p.summary:SetSpacing(4)

    -- emblemas
    local emBox = CreateFrame("Frame", nil, p)
    emBox:SetPoint("TOPLEFT", sumBox, "BOTTOMLEFT", 0, -8)
    emBox:SetPoint("BOTTOM", 0, 8)
    emBox:SetWidth(270)
    UI.Backdrop(emBox, 0.3)
    local emTitle = UI.Label(emBox, L("Emblems and currencies"), "GameFontNormalSmall")
    emTitle:SetPoint("TOPLEFT", 8, -6)
    p.noEmblems = UI.Label(emBox, "", "GameFontDisableSmall")
    p.noEmblems:SetPoint("TOPLEFT", 8, -24)
    p.emblems = {}
    for i = 1, EMBLEM_ROWS do
        local row = CreateFrame("Frame", nil, emBox)
        row:SetHeight(20)
        row:SetPoint("TOPLEFT", 6, -22 - (i - 1) * 22)
        row:SetPoint("RIGHT", -6, 0)
        row:EnableMouse(true)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetWidth(18)
        row.icon:SetHeight(18)
        row.icon:SetPoint("LEFT", 0, 0)
        row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.text:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
        row:SetScript("OnEnter", function(self)
            if self.itemId then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetHyperlink("item:" .. self.itemId .. ":0:0:0:0:0:0:0")
                GameTooltip:Show()
            end
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        p.emblems[i] = row
    end

    -- perícias (duas colunas)
    local skBox = CreateFrame("Frame", nil, p)
    skBox:SetPoint("TOPLEFT", sumBox, "TOPRIGHT", 8, 0)
    skBox:SetPoint("BOTTOMRIGHT", -8, 8)
    UI.Backdrop(skBox, 0.3)
    local skTitle = UI.Label(skBox, L("Skills (professions in blue)"), "GameFontNormalSmall")
    skTitle:SetPoint("TOPLEFT", 8, -6)
    p.skillRows = {}
    for col = 0, 1 do
        for i = 1, SKILL_ROWS do
            local row = CreateFrame("Frame", nil, skBox)
            row:SetHeight(23)
            row:SetWidth(190)
            row:SetPoint("TOPLEFT", 8 + col * 200, -22 - (i - 1) * 25)
            row.name = UI.Label(row, "", "GameFontNormalSmall")
            row.name:SetPoint("TOPLEFT", 0, -2)
            row.value = UI.Label(row, "", "GameFontHighlightSmall")
            row.value:SetPoint("TOPRIGHT", 0, -2)
            row.bar = CreateFrame("StatusBar", nil, row)
            row.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
            row.bar:SetPoint("BOTTOMLEFT", 0, 3)
            row.bar:SetPoint("BOTTOMRIGHT", 0, 3)
            row.bar:SetHeight(6)
            p.skillRows[#p.skillRows + 1] = row
        end
    end
    p:SetScript("OnShow", Status.Draw)
end

local function onShow(bot)
    Status.Draw()
    if not Status.stats[key(bot)] then
        Status.Refresh(bot)
    end
end

BG.On("BOT_SELECTED", function() Status.Draw() end)
BG.On("SKILLS_UPDATED", function() Status.Draw() end)

UI.RegisterTab({ key = "status", label = "Status", create = create, onShow = onShow })
