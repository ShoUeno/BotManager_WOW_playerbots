-- BotManager: aba Talentos
-- Lê os talentos reais pela inspeção, deixa planejar ponto a ponto e aplica tudo de uma vez
-- pelo TALENT_APPLY do bridge (o servidor zera, aplica e confere).
local BG = BotManager
local L = BG.L
local UI = BG.UI
local Data = BG.Data
local Talents = {}
BG.Talents = Talents

local BTN = 32
local COL_W = 46
local ROW_H = 38
local TREE_W = 4 * COL_W + 20
local MAX_TIERS = 11
local RANK_PER_TIER = 5

local panel
local treeFrames = {}
Talents.plans = {}     -- bot (minúsculo) -> ranks planejados [tab][index]
Talents.specs = {}     -- bot (minúsculo) -> resultado do TALENT_SPEC_LIST
Talents.glyphs = {}    -- bot (minúsculo) -> glifos

local function key(bot)
    return string.lower(bot or "")
end

local function copyRanks(ranks)
    local out = {}
    for tab, list in ipairs(ranks) do
        out[tab] = {}
        for i, r in ipairs(list) do
            out[tab][i] = r
        end
    end
    return out
end

local function entryFor(bot)
    return BG.Inspect.cache[key(bot)]
end

local totalPoints
-- Limite de pontos: a estimativa pelo nível, ou o que o bot já tem gasto se for maior.
local function maxPointsFor(entry)
    return math.max(BG.Inspect.PointsFor(entry.level), totalPoints(entry.ranks))
end

-- ---------------------------------------------------------------------------
-- Regras (as mesmas que o bridge confere)
-- ---------------------------------------------------------------------------
local function tabPoints(ranks, tab)
    local n = 0
    for _, r in ipairs(ranks[tab] or {}) do
        n = n + r
    end
    return n
end

function totalPoints(ranks)
    local n = 0
    for tab = 1, #ranks do
        n = n + tabPoints(ranks, tab)
    end
    return n
end

-- Devolve true se o plano é válido; senão false e o motivo.
local function validate(tree, ranks, maxPoints)
    if totalPoints(ranks) > maxPoints then
        return false, L("points above the limit")
    end
    for tab, tabData in ipairs(tree.tabs) do
        local perTier = {}
        for idx, t in ipairs(tabData.talents) do
            perTier[t.tier] = (perTier[t.tier] or 0) + (ranks[tab][idx] or 0)
        end
        for idx, t in ipairs(tabData.talents) do
            local r = ranks[tab][idx] or 0
            if r > 0 then
                local before = 0
                for tier = 1, t.tier - 1 do
                    before = before + (perTier[tier] or 0)
                end
                if before < (t.tier - 1) * RANK_PER_TIER then
                    return false, L("%s needs %d points above", t.name, (t.tier - 1) * RANK_PER_TIER)
                end
                if t.prereqIndex then
                    local p = tabData.talents[t.prereqIndex]
                    if (ranks[tab][t.prereqIndex] or 0) < p.maxRank then
                        return false, L("%s needs %s maxed", t.name, p.name)
                    end
                end
            end
        end
    end
    return true
end

local function buildString(ranks)
    local parts = {}
    for tab = 1, #ranks do
        local digits = {}
        for i, r in ipairs(ranks[tab]) do
            digits[i] = tostring(r)
        end
        parts[tab] = table.concat(digits)
    end
    return table.concat(parts, "-")
end

local function summary(ranks)
    local s = {}
    for tab = 1, #ranks do
        s[tab] = tabPoints(ranks, tab)
    end
    return table.concat(s, "/")
end

-- ---------------------------------------------------------------------------
-- Ações
-- ---------------------------------------------------------------------------
function Talents.Read(bot)
    BG.SetStatus(L("Inspecting %s...", bot), "info")
    BG.Inspect.Request(bot, function(ok, reason, entry)
        if not ok then
            BG.SetStatus(L("Talents: %s", L(tostring(reason))), "err")
            return
        end
        Talents.plans[key(bot)] = copyRanks(entry.ranks)
        BG.SetStatus(L("%s's talents read (%s).", bot, summary(entry.ranks)), "ok")
        BG.Fire("INSPECT_UPDATED", bot)
    end)
    BG.Comm.GetTalentSpecs(bot, function(result, err)
        if not err then
            Talents.specs[key(bot)] = result
            Talents.Draw()
        end
    end)
    BG.Comm.GetGlyphs(bot, function(glyphs, err)
        if not err then
            Talents.glyphs[key(bot)] = glyphs
            Talents.Draw()
        end
    end)
end

local function changePoint(tab, idx, delta)
    local bot = BG.selectedBot
    local entry = entryFor(bot)
    local plan = Talents.plans[key(bot)]
    if not entry or not plan then
        return
    end
    local t = entry.tree.tabs[tab].talents[idx]
    local newRank = (plan[tab][idx] or 0) + delta
    if newRank < 0 or newRank > t.maxRank then
        return
    end
    local test = copyRanks(plan)
    test[tab][idx] = newRank
    local ok, why = validate(entry.tree, test, maxPointsFor(entry))
    if not ok then
        BG.SetStatus(L("Not allowed: %s", why), "err")
        return
    end
    Talents.plans[key(bot)] = test
    BG.SetStatus("")
    Talents.Draw()
end

function Talents.Apply()
    local bot = BG.selectedBot
    local entry = entryFor(bot)
    local plan = bot and Talents.plans[key(bot)]
    if not entry or not plan then
        BG.SetStatus(L("Read the talents first."), "err")
        return
    end
    local ok, why = validate(entry.tree, plan, maxPointsFor(entry))
    if not ok then
        BG.SetStatus(L("Invalid plan: %s", why), "err")
        return
    end
    if totalPoints(plan) == 0 then
        BG.SetStatus(L("The plan is empty."), "err")
        return
    end
    local build = buildString(plan)
    UI.Confirm(L("Apply build %s to %s?\n\nThe current talents (%s) will be reset and the whole plan applied.",
        summary(plan), bot, summary(entry.ranks)), function()
        BG.SetStatus(L("Applying talents to %s...", bot), "info")
        BG.Comm.ApplyTalents(bot, build, function(applied, reason, tabs)
            if applied then
                BG.SetStatus(L("Talents applied to %s (%d/%d/%d).", bot,
                    tabs[1] or 0, tabs[2] or 0, tabs[3] or 0), "ok")
                entry.ranks = copyRanks(plan)
                BG.After(1.0, function()
                    Talents.Read(bot)
                end)
            else
                BG.SetStatus(L("Talents: %s", Data.Reason(reason)), "err")
            end
            Talents.Draw()
        end)
    end)
end

local function specMenu(anchor)
    local bot = BG.selectedBot
    local specs = bot and Talents.specs[key(bot)]
    if not specs or #specs.specs == 0 then
        BG.SetStatus(L("No preset builds (read the talents first)."), "err")
        return
    end
    local active = specs.activeSpec or 1
    local entries = { { text = L("Server preset builds"), isTitle = true, notCheckable = true } }
    for _, s in ipairs(specs.specs) do
        local label = s.name .. ((s.build and s.build ~= "") and ("  |cff999999" .. s.build .. "|r") or "")
        entries[#entries + 1] = {
            text = label, notCheckable = true, hasArrow = true,
            menuList = {
                { text = L("Apply to the active spec (%d)", active), notCheckable = true, func = function()
                    UI.Confirm(L("Apply the preset build \"%s\" to %s?\nThe server picks the points for the level.",
                        s.name, bot), function()
                        BG.Comm.ApplyTalentSpec(bot, active, s.index, function(ok, reason)
                            BG.ReportResult(L("Build \"%s\" applied.", s.name), ok, reason)
                            if ok then
                                BG.After(1.0, function() Talents.Read(bot) end)
                            end
                        end)
                    end)
                    CloseDropDownMenus()
                end },
                { text = L("Apply to spec %d (dual)", active == 1 and 2 or 1), notCheckable = true, func = function()
                    local other = active == 1 and 2 or 1
                    UI.Confirm(L("Apply the preset build \"%s\" to spec %d of %s?", s.name, other, bot),
                        function()
                            BG.Comm.ApplyTalentSpec(bot, other, s.index, function(ok, reason)
                                BG.ReportResult(L("Build \"%s\" applied to spec %d.", s.name, other), ok, reason)
                            end)
                        end)
                    CloseDropDownMenus()
                end },
            },
        }
    end
    entries[#entries + 1] = { text = CANCEL, notCheckable = true }
    UI.Menu(entries)
end

-- ---------------------------------------------------------------------------
-- Desenho
-- ---------------------------------------------------------------------------
local function talentTooltip(self)
    local bot = BG.selectedBot
    local entry = entryFor(bot)
    if not entry or not self.talent then
        return
    end
    local plan = Talents.plans[key(bot)]
    local t = self.talent
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    -- Built from the talent id saved when this bot was read. Never use SetTalent(..., inspect):
    -- the game keeps only the LAST inspection, which may be another bot (wrong class text).
    if t.talentId then
        local planned = plan[self.tab][self.idx] or 0
        GameTooltip:SetHyperlink(string.format("talent:%d:%d", t.talentId, planned - 1))
    else
        GameTooltip:SetText(t.name)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(L("Plan: %d/%d   Current: %d", plan[self.tab][self.idx], t.maxRank,
        entry.ranks[self.tab][self.idx] or 0), 1, 1, 1)
    GameTooltip:AddLine(L("Click: +1   Right-click: -1"), 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

local function getTreeFrame(tab)
    local f = treeFrames[tab]
    if f then
        return f
    end
    f = CreateFrame("Frame", nil, panel.trees)
    f:SetWidth(TREE_W)
    f:SetHeight(MAX_TIERS * ROW_H + 24)
    f:SetPoint("TOPLEFT", (tab - 1) * (TREE_W + 8), 0)
    UI.Backdrop(f, 0.35)
    f.title = UI.Label(f, "", "GameFontNormal")
    f.title:SetPoint("TOP", 0, -6)
    f.buttons = {}
    treeFrames[tab] = f
    return f
end

local function getTalentButton(f, i)
    local b = f.buttons[i]
    if b then
        return b
    end
    b = CreateFrame("Button", nil, f)
    b:SetWidth(BTN)
    b:SetHeight(BTN)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.rank = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    b.rank:SetPoint("BOTTOMRIGHT", 4, -2)
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnClick", function(self, button)
        changePoint(self.tab, self.idx, button == "RightButton" and -1 or 1)
        if GameTooltip:IsOwned(self) then
            talentTooltip(self)
        end
    end)
    b:SetScript("OnEnter", talentTooltip)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.buttons[i] = b
    return b
end

function Talents.Draw()
    if not panel or not panel:IsShown() then
        return
    end
    local bot = BG.selectedBot
    local entry = bot and entryFor(bot)
    local plan = bot and Talents.plans[key(bot)]
    if entry and not plan then
        plan = copyRanks(entry.ranks)
        Talents.plans[key(bot)] = plan
    end

    if not entry then
        panel.info:SetText(L("Click Read talents (the bot must be in your group and within ~28 yards)."))
        for _, f in pairs(treeFrames) do
            f:Hide()
        end
        panel.glyphText:SetText("")
        return
    end

    local maxPoints = maxPointsFor(entry)
    local changed = buildString(plan) ~= buildString(entry.ranks)
    panel.info:SetText(L("Level %d   Points: %d / %d   Current: %s   Plan: %s%s",
        entry.level or 0, totalPoints(plan), maxPoints, summary(entry.ranks), summary(plan),
        changed and ("   |cffffd100" .. L("(not applied)") .. "|r") or ""))
    if changed then
        panel.apply:Enable()
    else
        panel.apply:Disable()
    end

    for tab, tabData in ipairs(entry.tree.tabs) do
        local f = getTreeFrame(tab)
        f.title:SetText(string.format("%s  (%d)", tabData.name or "?", tabPoints(plan, tab)))
        for idx, t in ipairs(tabData.talents) do
            local b = getTalentButton(f, idx)
            b.tab, b.idx, b.talent = tab, idx, t
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", 10 + (t.column - 1) * COL_W, -24 - (t.tier - 1) * ROW_H)
            b.icon:SetTexture(t.icon)
            local r = plan[tab][idx] or 0
            local cur = entry.ranks[tab][idx] or 0
            b.icon:SetDesaturated(r == 0 and 1 or nil)
            if r ~= cur then
                b.rank:SetTextColor(1, 0.82, 0)        -- mudou no plano
            elseif r == t.maxRank then
                b.rank:SetTextColor(1, 1, 0.3)
            elseif r > 0 then
                b.rank:SetTextColor(0.3, 1, 0.3)
            else
                b.rank:SetTextColor(0.6, 0.6, 0.6)
            end
            b.rank:SetText(r .. "/" .. t.maxRank)
            b:Show()
        end
        for i = #tabData.talents + 1, #f.buttons do
            f.buttons[i]:Hide()
        end
        f:Show()
    end

    local glyphs = Talents.glyphs[key(bot)]
    if glyphs then
        local names = {}
        for slot = 1, 6 do
            local g = glyphs[slot]
            if g and g.spellId and g.spellId > 0 then
                names[#names + 1] = (GetSpellInfo(g.spellId)) or ("#" .. g.spellId)
            end
        end
        panel.glyphText:SetText(L("Glyphs: %s", #names > 0 and table.concat(names, ", ") or L("none")))
    else
        panel.glyphText:SetText("")
    end
end

local function create(p)
    panel = p

    local read = UI.Button(p, L("Read talents"), 100)
    read:SetPoint("TOPLEFT", 8, -8)
    read:SetScript("OnClick", function()
        if BG.selectedBot then
            Talents.Read(BG.selectedBot)
        end
    end)

    local reset = UI.Button(p, L("Undo plan"), 110)
    reset:SetPoint("LEFT", read, "RIGHT", 4, 0)
    reset:SetScript("OnClick", function()
        local bot = BG.selectedBot
        local entry = bot and entryFor(bot)
        if entry then
            Talents.plans[key(bot)] = copyRanks(entry.ranks)
            Talents.Draw()
        end
    end)

    local clear = UI.Button(p, L("Clear plan"), 90)
    clear:SetPoint("LEFT", reset, "RIGHT", 4, 0)
    clear:SetScript("OnClick", function()
        local bot = BG.selectedBot
        local plan = bot and Talents.plans[key(bot)]
        if plan then
            for tab = 1, #plan do
                for i = 1, #plan[tab] do
                    plan[tab][i] = 0
                end
            end
            Talents.Draw()
        end
    end)

    local specs = UI.Button(p, L("Preset builds"), 110)
    specs:SetPoint("LEFT", clear, "RIGHT", 4, 0)
    specs:SetScript("OnClick", function(self) specMenu(self) end)

    p.apply = UI.Button(p, L("Apply"), 90)
    p.apply:SetPoint("TOPRIGHT", -8, -8)
    p.apply:SetScript("OnClick", Talents.Apply)

    p.info = UI.Label(p, "", "GameFontHighlightSmall")
    p.info:SetPoint("TOPLEFT", 10, -36)
    p.info:SetJustifyH("LEFT")

    p.glyphText = UI.Label(p, "", "GameFontDisableSmall")
    p.glyphText:SetPoint("TOPLEFT", 10, -50)
    p.glyphText:SetPoint("RIGHT", -10, 0)
    p.glyphText:SetJustifyH("LEFT")

    p.trees = CreateFrame("Frame", nil, p)
    p.trees:SetPoint("TOPLEFT", 8, -66)
    p.trees:SetPoint("BOTTOMRIGHT", -8, 4)

    p:SetScript("OnShow", Talents.Draw)
end

local function onShow(bot)
    Talents.Draw()
    if not entryFor(bot) then
        Talents.Read(bot)
    end
end

BG.On("INSPECT_UPDATED", function() Talents.Draw() end)
BG.On("BOT_SELECTED", function() Talents.Draw() end)

UI.RegisterTab({ key = "talents", label = "Talents", create = create, onShow = onShow })
