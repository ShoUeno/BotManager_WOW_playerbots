-- BotManager: núcleo (namespace, utilidades, eventos, timers, dados salvos)
BotManager = BotManager or {}
local BG = BotManager

BG.version = "0.2.0"
BG.CHAT_PREFIX = "|cff33ccff[Bot Manager]|r "

-- ---------------------------------------------------------------------------
-- Language. Code text is English; BG.Locale[lang] maps English -> translation.
-- Call L() only at display time: the saved language is read on ADDON_LOADED,
-- after every file has already run.
-- ---------------------------------------------------------------------------
BG.Locale = {}
BG.LANGUAGES = { { code = "enUS", name = "English" }, { code = "ptBR", name = "Português (Brasil)" } }
local activeLocale

function BG.SetLanguage(code)
    activeLocale = BG.Locale[code]
end

function BG.L(text, ...)
    local t = activeLocale and activeLocale[text] or text
    if select("#", ...) > 0 then
        return string.format(t, ...)
    end
    return t
end

-- ---------------------------------------------------------------------------
-- Mensagens
-- ---------------------------------------------------------------------------
function BG.Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage(BG.CHAT_PREFIX .. tostring(msg))
end

function BG.Debug(...)
    if BotManagerDB and BotManagerDB.debug then
        local parts = {}
        for i = 1, select("#", ...) do
            parts[#parts + 1] = tostring((select(i, ...)))
        end
        DEFAULT_CHAT_FRAME:AddMessage("|cff888888[BG debug]|r " .. table.concat(parts, " "))
    end
end

-- ---------------------------------------------------------------------------
-- Texto
-- ---------------------------------------------------------------------------
function BG.Trim(s)
    return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Divide por um separador de 1 caractere, mantendo campos vazios.
function BG.Split(s, sep)
    local out = {}
    s = s or ""
    local start = 1
    while true do
        local i = string.find(s, sep, start, true)
        if not i then
            out[#out + 1] = string.sub(s, start)
            break
        end
        out[#out + 1] = string.sub(s, start, i - 1)
        start = i + 1
    end
    return out
end

-- Igual ao urlEncodeField do bridge: só %, ~, CR e LF são codificados.
function BG.UrlEncode(value)
    return (tostring(value or ""):gsub("([%%~\r\n])", function(ch)
        return string.format("%%%02X", string.byte(ch))
    end))
end

function BG.UrlDecode(value)
    return (tostring(value or ""):gsub("%%(%x%x)", function(hex)
        return string.char(tonumber(hex, 16))
    end))
end

function BG.SameName(a, b)
    return string.lower(tostring(a or "")) == string.lower(tostring(b or ""))
end

-- ---------------------------------------------------------------------------
-- Timers (C_Timer não existe no 3.3.5)
-- ---------------------------------------------------------------------------
local timers = {}
local timerFrame = CreateFrame("Frame")
timerFrame:SetScript("OnUpdate", function()
    if #timers == 0 then
        return
    end
    local now = GetTime()
    local i = 1
    while i <= #timers do
        local t = timers[i]
        if t.cancelled then
            table.remove(timers, i)
        elseif now >= t.at then
            table.remove(timers, i)
            local ok, err = pcall(t.fn)
            if not ok then
                geterrorhandler()(err)
            end
        else
            i = i + 1
        end
    end
end)

function BG.After(seconds, fn)
    local t = { at = GetTime() + (seconds or 0), fn = fn }
    timers[#timers + 1] = t
    return t
end

function BG.Cancel(t)
    if t then
        t.cancelled = true
    end
end

-- ---------------------------------------------------------------------------
-- Eventos e callbacks internos
-- ---------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame")
local eventHandlers = {}

function BG.RegisterEvent(event, fn)
    if not eventHandlers[event] then
        eventHandlers[event] = {}
        eventFrame:RegisterEvent(event)
    end
    table.insert(eventHandlers[event], fn)
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
    local list = eventHandlers[event]
    if not list then
        return
    end
    for i = 1, #list do
        local ok, err = pcall(list[i], ...)
        if not ok then
            geterrorhandler()(err)
        end
    end
end)

local callbacks = {}

function BG.On(name, fn)
    callbacks[name] = callbacks[name] or {}
    table.insert(callbacks[name], fn)
end

function BG.Fire(name, ...)
    local list = callbacks[name]
    if not list then
        return
    end
    for i = 1, #list do
        local ok, err = pcall(list[i], ...)
        if not ok then
            geterrorhandler()(err)
        end
    end
end

-- ---------------------------------------------------------------------------
-- Itens
-- ---------------------------------------------------------------------------
local scanTip

-- Pede ao servidor os dados de um item que o cliente ainda não conhece.
function BG.QueryItem(itemId)
    if not itemId or itemId == 0 then
        return
    end
    if GetItemInfo(itemId) then
        return
    end
    if not scanTip then
        scanTip = CreateFrame("GameTooltip", "BotManagerScanTip", UIParent, "GameTooltipTemplate")
        scanTip:SetOwner(UIParent, "ANCHOR_NONE")
    end
    scanTip:SetOwner(UIParent, "ANCHOR_NONE")
    scanTip:SetHyperlink("item:" .. itemId .. ":0:0:0:0:0:0:0")
    scanTip:Hide()
end

-- Retorna link e textura (com valor provisório se o item ainda não chegou).
-- Cor de dificuldade da receita, como na janela de profissão do jogo (o bridge manda orange/yellow/green/gray).
local DIFF_COLOR = {
    optimal = "|cffff8040", orange = "|cffff8040", medium = "|cffffff00", yellow = "|cffffff00",
    easy = "|cff40c040", green = "|cff40c040", trivial = "|cff808080", grey = "|cff808080", gray = "|cff808080",
}

function BG.DifficultyColor(difficulty)
    return DIFF_COLOR[string.lower(difficulty or "")] or "|cffffffff"
end

-- Dificuldade calculada pelo addon com os limites do DBC (BG.RecipeTrivial), mesma regra do servidor
-- ao dar ponto de skill. O bridge calcula errado (usa o skill mínimo como início do amarelo), então
-- o valor dele só é usado se a receita não estiver na tabela.
function BG.RecipeDifficulty(spellId, skillValue, fallback)
    local t = BG.RecipeTrivial and BG.RecipeTrivial[spellId]
    if not t or not skillValue then
        return fallback
    end
    local yellow, gray = t[1], t[2]
    if skillValue >= gray then
        return "gray"
    elseif skillValue >= math.floor((yellow + gray) / 2) then
        return "green"
    elseif skillValue >= yellow then
        return "yellow"
    end
    return "orange"
end

function BG.ItemDisplay(itemId)
    local name, link, quality, _, _, itemType, _, _, equipLoc, texture = GetItemInfo(itemId)
    if not name then
        BG.QueryItem(itemId)
        return nil, "Interface\\Icons\\INV_Misc_QuestionMark", nil
    end
    return link, texture, quality, itemType, equipLoc, name
end

-- ---------------------------------------------------------------------------
-- Inicialização
-- ---------------------------------------------------------------------------
BG.RegisterEvent("ADDON_LOADED", function(name)
    if name ~= "BotManager" then
        return
    end
    BotManagerDB = BotManagerDB or {}
    BotManagerDB.talentTrees = BotManagerDB.talentTrees or {}
    BotManagerDB.window = BotManagerDB.window or {}
    BotManagerDB.lang = BotManagerDB.lang or "enUS"
    BG.SetLanguage(BotManagerDB.lang)
    BG.Fire("DB_READY")
end)

SLASH_BOTMANAGER1 = "/bm"
SLASH_BOTMANAGER2 = "/botmanager"
SLASH_BOTMANAGER3 = "/bg"
SlashCmdList["BOTMANAGER"] = function(msg)
    local L = BG.L
    msg = BG.Trim(msg):lower()
    if msg == "debug" then
        BotManagerDB.debug = not BotManagerDB.debug
        BG.Print(BotManagerDB.debug and L("debug on") or L("debug off"))
        return
    end
    if msg == "options" or msg == "config" or msg == "opcoes" then
        if BG.OpenOptions then
            BG.OpenOptions()
        end
        return
    end
    if msg == "minimap" or msg == "mapa" then
        if BG.ToggleMinimapButton then
            BG.ToggleMinimapButton()
        end
        return
    end
    if BG.ToggleMain then
        BG.ToggleMain()
    end
end
