-- BotManager: aba Profissões (níveis, receitas, fabricar, treinador)
local BG = BotManager
local L = BG.L
local UI = BG.UI
local Data = BG.Data
local Prof = {}
BG.Prof = Prof

local ROW_H = 20
local ROWS = 19
local LEFT_W = 220

local panel
Prof.skills = {}     -- bot -> lista de perícias (compartilhada com a aba Status)
Prof.recipes = {}    -- bot -> skillId -> receitas
Prof.trainer = {}    -- bot -> resultado do treinador
Prof.selected = {}   -- bot -> skillId escolhido
Prof.mode = "recipes"
local craftQueue

local function key(bot)
    return string.lower(bot or "")
end

-- Profissões de coleta não têm receitas.
local GATHERING = { [182] = true, [186] = true, [393] = true, [356] = true }

-- Skill names come from the server in English; the locale translates them.
function Prof.SkillName(s)
    return L(s.name)
end

local function professionList(bot)
    local out = {}
    for _, s in ipairs(Prof.skills[key(bot)] or {}) do
        if s.category == "profession" or s.category == "secondary" then
            out[#out + 1] = s
        end
    end
    return out
end

-- ---------------------------------------------------------------------------
-- Leitura
-- ---------------------------------------------------------------------------
function Prof.LoadSkills(bot, cb)
    BG.Comm.GetSkills(bot, function(skills, err)
        if err then
            BG.SetStatus(L("Skills: %s", Data.Reason(err)), "err")
        else
            Prof.skills[key(bot)] = skills
            BG.Fire("SKILLS_UPDATED", bot)
        end
        if cb then
            cb(skills, err)
        end
    end)
end

function Prof.LoadRecipes(bot, skillId, quiet)
    if GATHERING[skillId] then
        Prof.Draw()
        return
    end
    if not quiet then
        BG.SetStatus(L("Reading recipes..."), "info")
    end
    BG.Comm.GetRecipes(bot, skillId, function(recipes, err)
        if err then
            BG.SetStatus(L("Recipes: %s", Data.Reason(err)), "err")
            return
        end
        Prof.recipes[key(bot)] = Prof.recipes[key(bot)] or {}
        Prof.recipes[key(bot)][skillId] = recipes
        if not quiet then
            BG.SetStatus(L("%d recipes.", #recipes), "ok")
        end
        Prof.Draw()
    end)
end

function Prof.Refresh(bot)
    bot = bot or BG.selectedBot
    if not bot then
        return
    end
    BG.SetStatus(L("Reading %s's professions...", bot), "info")
    Prof.LoadSkills(bot, function(skills, err)
        if err then
            return
        end
        local list = professionList(bot)
        BG.SetStatus(L("%d professions.", #list), "ok")
        local sel = Prof.selected[key(bot)]
        if not sel and list[1] then
            Prof.selected[key(bot)] = list[1].skillId
            sel = list[1].skillId
        end
        if sel then
            Prof.LoadRecipes(bot, sel)
        end
        Prof.Draw()
    end)
end

-- ---------------------------------------------------------------------------
-- Fabricar (fila: uma por vez)
-- ---------------------------------------------------------------------------
-- Fim da fila (terminou, deu erro ou foi parada): espera a última fabricação assentar
-- e relê o nível da profissão, as receitas (materiais/quantidades) e a bolsa.
local function finishCraft(q, text, kind)
    craftQueue = nil
    BG.SetStatus(text, kind)
    Prof.Draw()
    BG.After(1.0, function()
        Prof.LoadSkills(q.bot)
        Prof.LoadRecipes(q.bot, q.skillId, true)
        BG.Bags.Refresh(q.bot, true)
    end)
end

local function craftNext()
    local q = craftQueue
    if not q then
        return
    end
    if q.left <= 0 then
        finishCraft(q, L("Crafting finished: %d made.", q.done), "ok")
        return
    end
    BG.Comm.Craft(q.bot, q.skillId, q.recipe.spellId, q.recipe.itemId, function(ok, reason)
        if not craftQueue then
            return
        end
        if not ok then
            finishCraft(q, L("Crafting stopped after %d: %s", q.done, Data.Reason(reason)), "err")
            return
        end
        q.done = q.done + 1
        q.left = q.left - 1
        BG.SetStatus(L("Crafting %s... %d made, %d left.", q.label, q.done, q.left), "info")
        -- espera o tempo de lançamento antes da próxima
        local castMs = select(7, GetSpellInfo(q.recipe.spellId)) or 2000
        BG.After(math.max(1.5, castMs / 1000 + 0.8), craftNext)
    end)
end

local function recipeLabel(r)
    if r.itemId and r.itemId > 0 then
        local link = BG.ItemDisplay(r.itemId)
        if link then
            return link
        end
    end
    return (GetSpellInfo(r.spellId)) or ("#" .. r.spellId)
end

local function onRecipeClick(r)
    local bot = BG.selectedBot
    local skillId = bot and Prof.selected[key(bot)]
    if not bot or not skillId then
        return
    end
    if craftQueue then
        BG.SetStatus(L("Already crafting. Click Stop first."), "err")
        return
    end
    if skillId == Data.SKILL_ENCHANTING and (not r.itemId or r.itemId == 0) then
        BG.SetStatus(L("Enchants are applied to an item: use the Enchanting tab."), "err")
        return
    end
    if r.craftable <= 0 then
        BG.SetStatus(L("The bot has no materials for %s.", recipeLabel(r)), "err")
        return
    end
    local qty = tonumber(panel.qty:GetText()) or 1
    if IsShiftKeyDown() then
        qty = r.craftable
    end
    qty = math.max(1, math.min(qty, r.craftable))
    local label = recipeLabel(r)
    UI.Confirm(L("%s will craft %s x%d?", bot, label, qty), function()
        craftQueue = { bot = bot, skillId = skillId, recipe = r, left = qty, done = 0, label = label }
        craftNext()
        Prof.Draw()
    end)
end

-- ---------------------------------------------------------------------------
-- Treinador
-- ---------------------------------------------------------------------------
function Prof.LoadTrainer(bot)
    BG.SetStatus(L("Reading your target's trainer..."), "info")
    BG.Comm.GetTrainer(bot, function(result, err)
        if err then
            local msg = err
            if err == "NO_TRAINER_TARGET" then
                msg = L("target a trainer NPC near the bot")
            elseif err == "NO_TRAINER" then
                msg = L("your target is not a trainer")
            end
            BG.SetStatus(L("Trainer: %s", Data.Reason(msg)), "err")
            return
        end
        Prof.trainer[key(bot)] = result
        Prof.mode = "trainer"
        local total = 0
        for _, s in ipairs(result.spells) do
            total = total + s.cost
        end
        BG.SetStatus(L("%s: %d to learn, total %s.", result.name ~= "" and result.name or L("Trainer"),
            #result.spells, GetCoinTextureString and GetCoinTextureString(total) or (total .. "c")), "ok")
        Prof.Draw()
    end)
end

local function learn(bot, spellId)
    local t = Prof.trainer[key(bot)]
    if not t then
        return
    end
    BG.Comm.TrainerLearn(bot, t.entry, spellId, function(ok, reason, learned)
        if ok then
            BG.SetStatus(L("Learned %d.", learned or 0), "ok")
        else
            BG.SetStatus(L("Trainer: %s", Data.Reason(reason)), "err")
        end
        Prof.LoadTrainer(bot)
        Prof.LoadSkills(bot)
    end)
end

-- ---------------------------------------------------------------------------
-- Desaprender (comando GM do core; nem o bridge nem o playerbots têm isso)
-- ---------------------------------------------------------------------------
local function findSkill(bot, skillId)
    for _, s in ipairs(Prof.skills[key(bot)] or {}) do
        if s.skillId == skillId then
            return s
        end
    end
end

function Prof.Unlearn(bot, skillId)
    local s = findSkill(bot, skillId)
    local spell = Data.PROFESSION_STARTER[skillId]
    if not s or not spell then
        BG.SetStatus(L("Choose a profession in the list."), "err")
        return
    end
    local name = Prof.SkillName(s)
    UI.Confirm(L("%s will UNLEARN %s (%d/%d) and lose every recipe.\nThis cannot be undone. Needs a GM account (level 2 or higher).",
        bot, name, s.value, s.max), function()
        -- Sussurro para você mesmo: o servidor executa o comando; se a conta não for GM,
        -- a mensagem fica só com você (nada é dito em voz alta).
        SendChatMessage(".player unlearn " .. bot .. " " .. spell .. " all", "WHISPER", nil, UnitName("player"))
        BG.SetStatus(L("Unlearning %s...", name), "info")
        BG.After(1.5, function()
            Prof.LoadSkills(bot, function(_, err)
                if err then
                    return
                end
                if findSkill(bot, skillId) then
                    BG.SetStatus(L("%s is still there: your account must be GM (level 2 or higher).", name), "err")
                    return
                end
                if Prof.recipes[key(bot)] then
                    Prof.recipes[key(bot)][skillId] = nil
                end
                if Prof.selected[key(bot)] == skillId then
                    local list = professionList(bot)
                    Prof.selected[key(bot)] = list[1] and list[1].skillId or nil
                    if list[1] then
                        Prof.LoadRecipes(bot, list[1].skillId)
                    end
                end
                BG.SetStatus(L("%s unlearned %s.", bot, name), "ok")
                Prof.Draw()
            end)
        end)
    end)
end

-- ---------------------------------------------------------------------------
-- Desenho
-- ---------------------------------------------------------------------------
local DIFF_COLOR = {
    optimal = "|cffff8040", orange = "|cffff8040", medium = "|cffffff00", yellow = "|cffffff00",
    easy = "|cff40c040", green = "|cff40c040", trivial = "|cff808080", grey = "|cff808080", gray = "|cff808080",
}

local function matsText(r)
    local parts = {}
    for _, m in ipairs(r.materials) do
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

function Prof.Draw()
    if not panel or not panel:IsShown() then
        return
    end
    UI.missingItems = false
    local bot = BG.selectedBot
    local list = bot and professionList(bot) or {}
    local sel = bot and Prof.selected[key(bot)]

    for i, row in ipairs(panel.profRows) do
        local s = list[i]
        if s then
            row.skill = s
            row.name:SetText(Prof.SkillName(s))
            row.value:SetText(s.value .. " / " .. s.max)
            row.bar:SetMinMaxValues(0, math.max(1, s.max))
            row.bar:SetValue(s.value)
            if s.skillId == sel then row.sel:Show() else row.sel:Hide() end
            row:Show()
        else
            row.skill = nil
            row:Hide()
        end
    end
    panel.noProf:SetText((bot and Prof.skills[key(bot)] and #list == 0) and L("The bot has no professions.") or "")

    local rows = {}
    if Prof.mode == "trainer" then
        local t = bot and Prof.trainer[key(bot)]
        panel.listTitle:SetText(t and L("Trainer: %s  (click to learn)", t.name ~= "" and t.name or "?") or L("Trainer"))
        for _, s in ipairs(t and t.spells or {}) do
            rows[#rows + 1] = { kind = "trainer", data = s }
        end
        panel.learnAll:Show()
    else
        panel.learnAll:Hide()
        local recipes = bot and sel and Prof.recipes[key(bot)] and Prof.recipes[key(bot)][sel]
        local filter = string.lower(panel.search:GetText() or "")
        local onlyCraftable = panel.onlyCraftable:GetChecked()
        if GATHERING[sel or 0] then
            panel.listTitle:SetText(L("Gathering profession: no recipes."))
        else
            panel.listTitle:SetText(L("Recipes  (click: craft the quantity; Shift: the maximum)"))
        end
        for _, r in ipairs(recipes or {}) do
            local label = string.lower(recipeLabel(r))
            if (filter == "" or string.find(label, filter, 1, true)) and (not onlyCraftable or r.craftable > 0) then
                rows[#rows + 1] = { kind = "recipe", data = r }
            end
        end
        table.sort(rows, function(a, b)
            if (a.data.craftable > 0) ~= (b.data.craftable > 0) then
                return a.data.craftable > 0
            end
            return recipeLabel(a.data) < recipeLabel(b.data)
        end)
    end

    FauxScrollFrame_Update(panel.scroll, #rows, ROWS, ROW_H)
    local offset = FauxScrollFrame_GetOffset(panel.scroll)
    for i = 1, ROWS do
        local row = panel.rows[i]
        local item = rows[i + offset]
        row.item = item
        if not item then
            row:Hide()
        elseif item.kind == "recipe" then
            local r = item.data
            local _, texture = BG.ItemDisplay(r.itemId or 0)
            local _, _, spellIcon = GetSpellInfo(r.spellId)
            row.icon:SetTexture((r.itemId and r.itemId > 0) and texture or spellIcon)
            local color = DIFF_COLOR[string.lower(r.difficulty or "")] or "|cffffffff"
            row.text:SetText(string.format("%s%s|r  %s  %s", color, recipeLabel(r),
                r.craftable > 0 and ("|cffffffff(" .. r.craftable .. ")|r") or "", matsText(r)))
            row:Show()
        else
            local s = item.data
            local name, rank, icon = GetSpellInfo(s.spellId)
            row.icon:SetTexture(icon)
            row.text:SetText(string.format("%s%s %s  %s", s.canAfford and "|cffffffff" or "|cffff6666",
                name or ("#" .. s.spellId), rank or "", GetCoinTextureString and GetCoinTextureString(s.cost) or s.cost))
            row:Show()
        end
    end
    if craftQueue then
        panel.stop:Show()
    else
        panel.stop:Hide()
    end
    UI.FinishDraw(Prof.Draw)
end

local function create(p)
    panel = p
    local refresh = UI.Button(p, L("Refresh"), 90)
    refresh:SetPoint("TOPLEFT", 8, -8)
    refresh:SetScript("OnClick", function()
        Prof.mode = "recipes"
        Prof.Refresh()
    end)

    local trainer = UI.Button(p, L("My target's trainer"), 160)
    trainer:SetPoint("LEFT", refresh, "RIGHT", 4, 0)
    trainer:SetScript("OnClick", function()
        if BG.selectedBot then
            Prof.LoadTrainer(BG.selectedBot)
        end
    end)

    local recipesBtn = UI.Button(p, L("Recipes"), 90)
    recipesBtn:SetPoint("LEFT", trainer, "RIGHT", 4, 0)
    recipesBtn:SetScript("OnClick", function()
        Prof.mode = "recipes"
        Prof.Draw()
    end)

    local unlearn = UI.Button(p, L("Unlearn"), 100)
    unlearn:SetPoint("LEFT", recipesBtn, "RIGHT", 16, 0)
    unlearn:SetScript("OnClick", function()
        local bot = BG.selectedBot
        if bot then
            Prof.Unlearn(bot, Prof.selected[key(bot)])
        end
    end)
    unlearn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(L("Unlearn the selected profession"))
        GameTooltip:AddLine(L("Uses the GM command .player unlearn: needs a GM account."), 1, 1, 1, true)
        GameTooltip:Show()
    end)
    unlearn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    p.stop = UI.Button(p, L("Stop"), 70)
    p.stop:SetPoint("TOPRIGHT", -8, -8)
    p.stop:SetScript("OnClick", function()
        if craftQueue then
            finishCraft(craftQueue, L("Crafting stopped: %d made.", craftQueue.done), "info")
        end
    end)
    p.stop:Hide()

    -- profissões (esquerda)
    local left = CreateFrame("Frame", nil, p)
    left:SetPoint("TOPLEFT", 8, -40)
    left:SetWidth(LEFT_W)
    left:SetHeight(14 * 30 + 8)
    UI.Backdrop(left, 0.3)
    p.profRows = {}
    for i = 1, 14 do
        local row = CreateFrame("Button", nil, left)
        row:SetWidth(LEFT_W - 8)
        row:SetHeight(28)
        row:SetPoint("TOPLEFT", 4, -4 - (i - 1) * 30)
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        row.sel = row:CreateTexture(nil, "BACKGROUND")
        row.sel:SetAllPoints()
        row.sel:SetTexture("Interface\\QuestFrame\\UI-QuestLogTitleHighlight")
        row.sel:SetBlendMode("ADD")
        row.name = UI.Label(row, "", "GameFontNormalSmall")
        row.name:SetPoint("TOPLEFT", 4, -2)
        row.value = UI.Label(row, "", "GameFontHighlightSmall")
        row.value:SetPoint("TOPRIGHT", -4, -2)
        row.bar = CreateFrame("StatusBar", nil, row)
        row.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
        row.bar:SetStatusBarColor(0.2, 0.5, 1)
        row.bar:SetPoint("BOTTOMLEFT", 4, 3)
        row.bar:SetPoint("BOTTOMRIGHT", -4, 3)
        row.bar:SetHeight(8)
        row:SetScript("OnClick", function(self)
            local bot = BG.selectedBot
            if bot and self.skill then
                Prof.selected[key(bot)] = self.skill.skillId
                Prof.mode = "recipes"
                local cached = Prof.recipes[key(bot)] and Prof.recipes[key(bot)][self.skill.skillId]
                if cached then
                    Prof.Draw()
                else
                    Prof.LoadRecipes(bot, self.skill.skillId)
                end
                Prof.Draw()
            end
        end)
        p.profRows[i] = row
    end
    p.noProf = UI.Label(left, "", "GameFontDisableSmall")
    p.noProf:SetPoint("TOP", 0, -10)

    -- receitas / treinador (direita)
    p.listTitle = UI.Label(p, "", "GameFontNormalSmall")
    p.listTitle:SetPoint("TOPLEFT", left, "TOPRIGHT", 10, 0)

    p.search = CreateFrame("EditBox", "BotManagerProfSearch", p, "InputBoxTemplate")
    p.search:SetWidth(130)
    p.search:SetHeight(18)
    p.search:SetAutoFocus(false)
    p.search:SetPoint("TOPLEFT", left, "TOPRIGHT", 46, -16)
    p.search:SetScript("OnTextChanged", function() Prof.Draw() end)
    p.search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    local searchLabel = UI.Label(p, L("Search:"), "GameFontHighlightSmall")
    searchLabel:SetPoint("RIGHT", p.search, "LEFT", -6, 0)

    p.onlyCraftable = CreateFrame("CheckButton", nil, p, "UICheckButtonTemplate")
    p.onlyCraftable:SetWidth(20)
    p.onlyCraftable:SetHeight(20)
    p.onlyCraftable:SetPoint("LEFT", p.search, "RIGHT", 8, 0)
    p.onlyCraftable:SetScript("OnClick", function() Prof.Draw() end)
    local ocLabel = UI.Label(p, L("only what can be made"), "GameFontHighlightSmall")
    ocLabel:SetPoint("LEFT", p.onlyCraftable, "RIGHT", 2, 0)

    p.qty = CreateFrame("EditBox", "BotManagerProfQty", p, "InputBoxTemplate")
    p.qty:SetWidth(30)
    p.qty:SetHeight(18)
    p.qty:SetAutoFocus(false)
    p.qty:SetNumeric(true)
    p.qty:SetText("1")
    p.qty:SetPoint("TOPRIGHT", -12, -56)
    p.qty:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    local qtyLabel = UI.Label(p, L("Qty:"), "GameFontHighlightSmall")
    qtyLabel:SetPoint("RIGHT", p.qty, "LEFT", -6, 0)

    local box = CreateFrame("Frame", nil, p)
    box:SetPoint("TOPLEFT", left, "TOPRIGHT", 8, -38)
    box:SetPoint("BOTTOMRIGHT", -8, 8)
    UI.Backdrop(box, 0.3)
    p.scroll = CreateFrame("ScrollFrame", "BotManagerProfScroll", box, "FauxScrollFrameTemplate")
    p.scroll:SetPoint("TOPLEFT", 4, -4)
    p.scroll:SetPoint("BOTTOMRIGHT", -26, 4)
    p.scroll:SetScript("OnVerticalScroll", function(self, offset)
        FauxScrollFrame_OnVerticalScroll(self, offset, ROW_H, Prof.Draw)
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
        row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.text:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
        row.text:SetPoint("RIGHT", -4, 0)
        row.text:SetJustifyH("LEFT")
        row:SetScript("OnClick", function(self)
            local item = self.item
            if not item then
                return
            end
            if item.kind == "recipe" then
                onRecipeClick(item.data)
            elseif BG.selectedBot then
                learn(BG.selectedBot, item.data.spellId)
            end
        end)
        row:SetScript("OnEnter", function(self)
            local item = self.item
            if not item then
                return
            end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            if item.kind == "recipe" and item.data.itemId and item.data.itemId > 0 then
                GameTooltip:SetHyperlink("item:" .. item.data.itemId .. ":0:0:0:0:0:0:0")
            else
                GameTooltip:SetHyperlink("spell:" .. item.data.spellId)
            end
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        p.rows[i] = row
    end

    p.learnAll = UI.Button(p, L("Learn all"), 110)
    p.learnAll:SetPoint("RIGHT", qtyLabel, "LEFT", -12, 0)
    p.learnAll:SetScript("OnClick", function()
        if BG.selectedBot then
            learn(BG.selectedBot, "ALL")
        end
    end)
    p.learnAll:Hide()

    p:SetScript("OnShow", Prof.Draw)
end

local function onShow(bot)
    Prof.Draw()
    if not Prof.skills[key(bot)] then
        Prof.Refresh(bot)
        return
    end
    -- perícias já lidas (ex.: pela aba Status): falta escolher e ler as receitas
    local sel = Prof.selected[key(bot)]
    if not sel then
        local list = professionList(bot)
        if list[1] then
            sel = list[1].skillId
            Prof.selected[key(bot)] = sel
        end
    end
    if sel and not (Prof.recipes[key(bot)] and Prof.recipes[key(bot)][sel]) then
        Prof.LoadRecipes(bot, sel)
    end
end

BG.On("BOT_SELECTED", function()
    craftQueue = nil
    Prof.mode = "recipes"
    Prof.Draw()
end)
BG.On("SKILLS_UPDATED", function() Prof.Draw() end)

UI.RegisterTab({ key = "prof", label = "Professions", create = create, onShow = onShow })
