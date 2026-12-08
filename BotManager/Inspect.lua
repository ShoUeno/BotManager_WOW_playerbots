-- BotManager: inspeção do cliente para ler talentos e equipamento reais do bot.
-- O bridge não tem pedido de "talentos atuais"; a inspeção do próprio jogo tem.
local BG = BotManager
local L = BG.L
local Inspect = {}
BG.Inspect = Inspect

Inspect.cache = {}   -- nome (minúsculo) -> { talents = {...}, gear = {...}, class = "MAGE", at = t }

local pendingUnit, pendingName, pendingCb, pendingTimer

function Inspect.UnitFor(name)
    if BG.SameName(UnitName("target"), name) then
        return "target"
    end
    for i = 1, GetNumRaidMembers() do
        local u = "raid" .. i
        if BG.SameName(UnitName(u), name) then
            return u
        end
    end
    for i = 1, GetNumPartyMembers() do
        local u = "party" .. i
        if BG.SameName(UnitName(u), name) then
            return u
        end
    end
    return nil
end

-- Estrutura da árvore da classe, ordenada por linha/coluna (mesma ordem do build "a-b-c").
local function readTree(isInspect)
    local tree = { tabs = {} }
    for tab = 1, GetNumTalentTabs(isInspect) do
        local tabName, tabIcon, _, background = GetTalentTabInfo(tab, isInspect)
        local talents = {}
        for i = 1, GetNumTalents(tab, isInspect) do
            local name, icon, tier, column, _, maxRank = GetTalentInfo(tab, i, isInspect)
            if name then
                local prereq
                local ptier, pcol = GetTalentPrereqs(tab, i, isInspect)
                if ptier then
                    prereq = { tier = ptier, column = pcol }
                end
                -- Talent id from the link: the tooltip is built from it later, so it never depends on
                -- which unit the game has inspected last (the client keeps only one inspection).
                local link = GetTalentLink and GetTalentLink(tab, i, isInspect)
                local talentId = link and tonumber(string.match(link, "talent:(%d+)"))
                talents[#talents + 1] = {
                    clientIndex = i, name = name, icon = icon, tier = tier, column = column,
                    maxRank = maxRank, prereq = prereq, talentId = talentId,
                }
            end
        end
        table.sort(talents, function(a, b)
            if a.tier ~= b.tier then
                return a.tier < b.tier
            end
            return a.column < b.column
        end)
        -- dependência como índice na lista ordenada
        for idx, t in ipairs(talents) do
            t.index = idx
        end
        for _, t in ipairs(talents) do
            if t.prereq then
                for _, other in ipairs(talents) do
                    if other.tier == t.prereq.tier and other.column == t.prereq.column then
                        t.prereqIndex = other.index
                    end
                end
            end
        end
        tree.tabs[tab] = { name = tabName, icon = tabIcon, background = background, talents = talents }
    end
    return tree
end

local function readRanks(tree, isInspect, group)
    local ranks = {}
    for tab, tabData in ipairs(tree.tabs) do
        ranks[tab] = {}
        for idx, t in ipairs(tabData.talents) do
            local _, _, _, _, rank = GetTalentInfo(tab, t.clientIndex, isInspect, false, group)
            ranks[tab][idx] = rank or 0
        end
    end
    return ranks
end

local function finish(ok, reason)
    BG.Cancel(pendingTimer)
    local cb, name = pendingCb, pendingName
    pendingUnit, pendingName, pendingCb, pendingTimer = nil, nil, nil, nil
    if cb then
        cb(ok, reason, name and Inspect.cache[string.lower(name)])
    end
end

-- callback(ok, motivo, dados)
function Inspect.Request(name, callback)
    if pendingName then
        finish(false, "SUBSTITUIDO")
    end
    local unit = Inspect.UnitFor(name)
    if not unit then
        callback(false, L("The bot must be in your group or be your target."))
        return
    end
    if not CanInspect(unit) then
        callback(false, L("Cannot inspect right now."))
        return
    end
    if not CheckInteractDistance(unit, 1) then
        callback(false, L("Get closer to the bot (about 28 yards) to read talents and equipment."))
        return
    end
    pendingUnit, pendingName, pendingCb = unit, name, callback
    pendingTimer = BG.After(5, function()
        finish(false, L("The game did not return the inspection in time."))
    end)
    NotifyInspect(unit)
end

BG.RegisterEvent("INSPECT_TALENT_READY", function()
    if not pendingName then
        return
    end
    if not BG.SameName(UnitName(pendingUnit), pendingName) then
        finish(false, L("The target changed during the inspection."))
        return
    end
    local _, class = UnitClass(pendingUnit)
    local tree = readTree(true)
    local activeGroup = GetActiveTalentGroup(true) or 1
    local entry = {
        class = class,
        tree = tree,
        ranks = readRanks(tree, true, activeGroup),
        activeGroup = activeGroup,
        numGroups = GetNumTalentGroups(true) or 1,
        gear = {},
        level = UnitLevel(pendingUnit),
        at = GetTime(),
    }
    for slot = 1, 19 do
        entry.gear[slot] = GetInventoryItemLink(pendingUnit, slot)
    end
    Inspect.cache[string.lower(pendingName)] = entry
    if BotManagerDB and class then
        BotManagerDB.talentTrees[class] = tree
    end
    finish(true, nil)
end)

-- Estimativa dos pontos de talento. O servidor confere de verdade ao aplicar
-- (cavaleiros da morte podem ter menos, conforme as quests da área inicial).
function Inspect.PointsFor(level)
    return math.max(0, (level or 0) - 9)
end
