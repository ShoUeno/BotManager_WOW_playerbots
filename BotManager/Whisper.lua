-- BotManager: comandos por sussurro, só onde o bridge não cobre (ex.: desencantar).
-- Os sussurros enviados e as respostas do bot durante a janela ficam fora do chat;
-- a última resposta fica guardada para a interface mostrar.
local BG = BotManager
local Whisper = {}
BG.Whisper = Whisper

Whisper.HIDE_WINDOW = 6     -- segundos escondendo respostas do bot após um comando
Whisper.MIN_INTERVAL = 2.2  -- o playerbots descarta frase repetida em menos de 2 s

local hideUntil = {}        -- bot (minúsculo) -> GetTime() limite
local sentTexts = {}        -- textos enviados por nós (para esconder o aviso de saída)
local lastReply = {}        -- bot (minúsculo) -> { text, at }
local lastSendAt = 0

function Whisper.Send(bot, text)
    local key = string.lower(bot)
    local wait = math.max(0, Whisper.MIN_INTERVAL - (GetTime() - lastSendAt))
    lastSendAt = GetTime() + wait
    BG.After(wait, function()
        hideUntil[key] = GetTime() + Whisper.HIDE_WINDOW
        sentTexts[text] = GetTime() + Whisper.HIDE_WINDOW
        SendChatMessage(text, "WHISPER", nil, bot)
    end)
    return wait
end

function Whisper.LastReply(bot)
    return lastReply[string.lower(bot or "")]
end

local function incomingFilter(_, _, msg, author)
    local key = string.lower(string.gsub(author or "", "%-.*$", ""))
    local untilAt = hideUntil[key]
    if untilAt and GetTime() <= untilAt then
        -- o filtro roda uma vez por janela de chat: avisa só na primeira
        local prev = lastReply[key]
        if not (prev and prev.text == msg and GetTime() - prev.at < 0.2) then
            lastReply[key] = { text = msg, at = GetTime() }
            BG.Fire("WHISPER_REPLY", key, msg)
        end
        return true
    end
    return false
end

local function outgoingFilter(_, _, msg)
    local untilAt = sentTexts[msg]
    if untilAt and GetTime() <= untilAt then
        return true
    end
    return false
end

ChatFrame_AddMessageEventFilter("CHAT_MSG_WHISPER", incomingFilter)
ChatFrame_AddMessageEventFilter("CHAT_MSG_WHISPER_INFORM", outgoingFilter)
