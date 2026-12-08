-- BotManager: comunicação com o mod-multibot-bridge (protocolo MBOT)
--
-- Envio:  SendAddonMessage("MBOT", "GET~TIPO~..." ou "RUN~TIPO~...")
-- Retorno: CHAT_MSG_ADDON com prefixo MBOT, "OPCODE~campo~campo..."
-- Cada pedido leva um token próprio (prefixo "BMt"); o MultiBot ignora tokens
-- que não são dele, e nós ignoramos os dele.
local BG = BotManager
local Comm = {}
BG.Comm = Comm

Comm.PREFIX = "MBOT"
Comm.PROTOCOL = "1"
Comm.MIN_INTERVAL = 0.25   -- segundos entre envios (limites do bridge são por jogador)
Comm.DEFAULT_TIMEOUT = 8

local pending = {}         -- token -> pedido
local queue = {}           -- envios aguardando a vez
local lastSendAt = 0
local seq = 0

Comm.connected = false
Comm.capabilities = {}

local function playerName()
    return UnitName("player")
end

local function channel()
    if GetNumRaidMembers() > 0 then
        return "RAID"
    elseif GetNumPartyMembers() > 0 then
        return "PARTY"
    end
    return "WHISPER"
end

local function rawSend(message)
    local ch = channel()
    BG.Debug("TX", ch, message)
    if ch == "WHISPER" then
        SendAddonMessage(Comm.PREFIX, message, ch, playerName())
    else
        SendAddonMessage(Comm.PREFIX, message, ch)
    end
    lastSendAt = GetTime()
end

local pump = CreateFrame("Frame")
pump:Hide()
pump:SetScript("OnUpdate", function(self)
    if #queue == 0 then
        self:Hide()
        return
    end
    if GetTime() - lastSendAt < Comm.MIN_INTERVAL then
        return
    end
    local item = table.remove(queue, 1)
    if item.request then
        item.request.sentAt = GetTime()
        item.request.timer = BG.After(item.request.timeout, function()
            Comm.Finish(item.request.token, "TIMEOUT")
        end)
    end
    rawSend(item.message)
end)

local function enqueue(message, request)
    queue[#queue + 1] = { message = message, request = request }
    pump:Show()
end

function Comm.NewToken()
    seq = seq + 1
    return string.format("BMt%d-%d", seq, math.floor(GetTime() * 1000) % 1000000)
end

-- opts: { done = { OPCODE = true, ... }, onLine = fn(opcode, fields, req),
--         onDone = fn(req, errorReason), timeout = n }
-- build(token) devolve a mensagem completa a enviar.
function Comm.Request(build, opts)
    local token = Comm.NewToken()
    local req = {
        token = token,
        done = opts.done or {},
        onLine = opts.onLine,
        onDone = opts.onDone,
        timeout = opts.timeout or Comm.DEFAULT_TIMEOUT,
        lines = {},
        data = opts.data or {},
    }
    pending[token] = req
    enqueue(build(token), req)
    return token
end

function Comm.Finish(token, errorReason)
    local req = pending[token]
    if not req then
        return
    end
    pending[token] = nil
    BG.Cancel(req.timer)
    if req.onDone then
        local ok, err = pcall(req.onDone, req, errorReason)
        if not ok then
            geterrorhandler()(err)
        end
    end
end

function Comm.SendHello()
    enqueue("HELLO~" .. Comm.PROTOCOL)
end

-- ---------------------------------------------------------------------------
-- Recepção
-- ---------------------------------------------------------------------------
local function findOwnToken(fields)
    for i = 1, #fields do
        local f = fields[i]
        if pending[f] then
            return f
        end
    end
    return nil
end

local capsBuffer

local function handleControl(opcode, fields)
    if opcode == "HELLO_ACK" then
        Comm.connected = true
        Comm.server = fields[2]
        BG.Fire("BRIDGE_CONNECTED")
        return true
    elseif opcode == "CAPS_BEGIN" then
        capsBuffer = {}
        return true
    elseif opcode == "CAPS" then
        for i = 1, #fields do
            for cap in string.gmatch(fields[i], "[%w_]+") do
                (capsBuffer or Comm.capabilities)[cap] = true
            end
        end
        return true
    elseif opcode == "CAPS_END" then
        if capsBuffer then
            Comm.capabilities = capsBuffer
            capsBuffer = nil
        end
        return true
    end
    return false
end

BG.RegisterEvent("CHAT_MSG_ADDON", function(prefix, message, distribution, sender)
    if prefix ~= Comm.PREFIX then
        return
    end
    local who = string.gsub(sender or "", "%-.*$", "")
    if not BG.SameName(who, playerName()) then
        return
    end
    local fields = BG.Split(message or "", "~")
    local opcode = table.remove(fields, 1)
    if handleControl(opcode, fields) then
        return
    end

    local token = findOwnToken(fields)
    if not token then
        Comm.HandleNamed(opcode, fields)
        return
    end
    BG.Debug("RX", opcode, message)
    local req = pending[token]

    if opcode == "ERR" then
        -- ERR~opcode~requestType~token~reason
        Comm.Finish(token, BG.UrlDecode(fields[4] or "ERR"))
        return
    end

    req.lines[#req.lines + 1] = { opcode = opcode, fields = fields }
    if req.onLine then
        local ok, err = pcall(req.onLine, opcode, fields, req)
        if not ok then
            geterrorhandler()(err)
        end
    end
    if req.done[opcode] then
        Comm.Finish(token, nil)
    end
end)

BG.RegisterEvent("PLAYER_ENTERING_WORLD", function()
    BG.After(3, Comm.SendHello)
end)

-- ---------------------------------------------------------------------------
-- Pedidos usados pelo addon
-- ---------------------------------------------------------------------------
local E = BG.UrlEncode
local D = BG.UrlDecode

-- Inventário exato. onDone(result, err): result = { bags = {...}, items = {...} }
function Comm.GetInventory(bot, onDone)
    return Comm.Request(function(token)
        return "GET~INVENTORY_EXACT~" .. bot .. "~" .. token
    end, {
        done = { INV_EXACT_END = true },
        onDone = function(req, err)
            local result = { bags = {}, items = {}, bot = bot }
            for _, line in ipairs(req.lines) do
                local f = line.fields
                if line.opcode == "INV_BAG" then
                    -- bot~token~kind~bag~slotStart~slotCount~bagItemId
                    result.bags[#result.bags + 1] = {
                        kind = f[3], bag = tonumber(f[4]), slotStart = tonumber(f[5]),
                        slotCount = tonumber(f[6]) or 0, bagItemId = tonumber(f[7]) or 0,
                    }
                elseif line.opcode == "INV_ITEM_LOC" then
                    -- bot~token~bag~slot~itemId~count~soulbound
                    result.items[#result.items + 1] = {
                        bag = tonumber(f[3]), slot = tonumber(f[4]), itemId = tonumber(f[5]),
                        count = tonumber(f[6]) or 1, soulbound = f[7] == "1",
                    }
                elseif line.opcode == "INV_EXACT_ERROR" then
                    err = err or f[3]
                end
            end
            onDone(result, err)
        end,
    })
end

-- Ações de item com resultado "bot~token~OK|ERR~motivo~...".
local itemReply = {
    ITEM_MOVE = "INVENTORY_ITEM_MOVE",
    ITEM_EQUIP = "INVENTORY_ITEM_EQUIP",
    ITEM_UNEQUIP = "INVENTORY_ITEM_UNEQUIP",
    ITEM_DESTROY = "INVENTORY_ITEM_DESTROY",
    ITEM_USE = "INVENTORY_ITEM_USE",
    ITEM_SELL = "INVENTORY_ITEM_SELL",
    ITEM_TRADE = "INVENTORY_ITEM_TRADE",
    ITEM_ACTION = "INVENTORY_ITEM_ACTION",
    ITEM_DEPOSIT_EXACT = "ITEM_DEPOSIT_EXACT",
}

-- Posição do OK/ERR na resposta: quase todas são bot~token~OK~motivo;
-- INVENTORY_ITEM_ACTION é bot~token~ação~itemId~OK~motivo~movidos.
local statusIndex = { INVENTORY_ITEM_ACTION = 5 }

local function resultOf(req, replyOpcode)
    local i = statusIndex[replyOpcode] or 3
    for _, line in ipairs(req.lines) do
        if line.opcode == replyOpcode then
            local f = line.fields
            return f[i] == "OK", D(f[i + 1] or "")
        end
    end
    return false, nil
end

-- args: lista de valores após o token
function Comm.RunItem(kind, bot, args, onDone)
    local reply = itemReply[kind]
    return Comm.Request(function(token)
        local parts = { "RUN", kind, bot, token }
        for _, v in ipairs(args) do
            parts[#parts + 1] = tostring(v)
        end
        return table.concat(parts, "~")
    end, {
        done = { [reply] = true },
        onDone = function(req, err)
            local ok, reason = resultOf(req, reply)
            if onDone then
                onDone(ok and not err, err or reason)
            end
        end,
    })
end

-- Banco do bot (guild = false: precisa de um banqueiro perto do BOT) ou banco da guilda (guild = true:
-- listar funciona de qualquer lugar). O bridge manda agrupado por item:
-- BANK_ITEM / GBANK_ITEM = bot~token~link ("|c..|Hitem:ID:..|h[Nome]|h|rxN (soulbound)").
-- GBANK_RIGHTS = bot~token~podeRetirar(0/1)~retiradasRestantes (-1 = sem limite).
-- onDone(result, err): result = { items = { { itemId, count, soulbound }, ... }, canWithdraw, remaining }
function Comm.GetBank(bot, onDone, guild)
    local kind = guild and "GBANK" or "BANK"
    return Comm.Request(function(token)
        return "GET~" .. kind .. "~" .. bot .. "~" .. token
    end, {
        done = { [kind .. "_END"] = true },
        onDone = function(req, err)
            local items = {}
            local result = { items = items }
            for _, line in ipairs(req.lines) do
                local f = line.fields
                if line.opcode == kind .. "_RIGHTS" then
                    result.canWithdraw = f[3] == "1"
                    result.remaining = tonumber(f[4])
                elseif line.opcode == kind .. "_ITEM" then
                    local text = D(f[3] or "")
                    local itemId = tonumber(string.match(text, "item:(%d+)"))
                    if itemId then
                        items[#items + 1] = {
                            itemId = itemId,
                            count = tonumber(string.match(text, "|h|rx(%d+)")) or 1,
                            soulbound = string.find(text, "(soulbound)", 1, true) ~= nil,
                        }
                    end
                elseif line.opcode == kind .. "_ERROR" then
                    err = err or D(f[3] or "")
                end
            end
            onDone(result, err)
        end,
    })
end

-- O bot está perto de um vendedor? Usa a lista de recompra do bridge, que responde
-- BUYBACK_END = bot~token~OK|ERR~motivo~quantidade (ERR VENDOR_NOT_FOUND quando não há vendedor).
-- onDone(near): true/false; nil quando não deu para saber (erro, tempo esgotado).
function Comm.CheckVendor(bot, onDone)
    return Comm.Request(function(token)
        return "GET~BUYBACK~" .. bot .. "~" .. token
    end, {
        done = { BUYBACK_END = true },
        onDone = function(req, err)
            local near
            for _, line in ipairs(req.lines) do
                if line.opcode == "BUYBACK_END" then
                    local f = line.fields
                    if f[3] == "OK" then
                        near = true
                    elseif D(f[4] or "") == "VENDOR_NOT_FOUND" then
                        near = false
                    end
                end
            end
            if err then
                near = nil
            end
            onDone(near)
        end,
    })
end

-- Builds prontos da classe e spec atual.
function Comm.GetTalentSpecs(bot, onDone)
    return Comm.Request(function(token)
        return "GET~TALENT_SPEC_LIST~" .. bot .. "~" .. token
    end, {
        done = { TALENT_SPEC_END = true },
        onDone = function(req, err)
            local result = { specs = {} }
            for _, line in ipairs(req.lines) do
                local f = line.fields
                if line.opcode == "TALENT_SPEC_CURRENT" then
                    -- bot~token~activeSpec~t1~t2~t3
                    result.activeSpec = tonumber(f[3])
                    result.tabs = { tonumber(f[4]) or 0, tonumber(f[5]) or 0, tonumber(f[6]) or 0 }
                elseif line.opcode == "TALENT_SPEC_ITEM" then
                    -- bot~token~index~name~build
                    result.specs[#result.specs + 1] = { index = tonumber(f[3]), name = D(f[4]), build = f[5] }
                end
            end
            onDone(result, err)
        end,
    })
end

-- Aplica um build "a-b-c" (um dígito por talento, ordem linha/coluna). Zera os talentos antes.
function Comm.ApplyTalents(bot, build, onDone)
    return Comm.Request(function(token)
        return "RUN~TALENT_APPLY~" .. token .. "~" .. E(bot) .. "~" .. build
    end, {
        done = { TALENT_APPLY_RESULT = true },
        timeout = 12,
        onDone = function(req, err)
            for _, line in ipairs(req.lines) do
                if line.opcode == "TALENT_APPLY_RESULT" then
                    -- token~bot~status~reason~t1~t2~t3
                    local f = line.fields
                    onDone(f[3] == "OK", D(f[4] or ""), { tonumber(f[5]), tonumber(f[6]), tonumber(f[7]) })
                    return
                end
            end
            onDone(false, err or "SEM_RESPOSTA")
        end,
    })
end

-- Aplica um build pronto do servidor (ele escolhe os pontos pelo nível) na spec 1 ou 2.
function Comm.ApplyTalentSpec(bot, slot, specIndex, onDone)
    return Comm.Request(function(token)
        return "RUN~TALENT_SPEC_APPLY~" .. token .. "~" .. E(bot) .. "~" .. slot .. "~" .. specIndex
    end, {
        done = { TALENT_SPEC_APPLY_RESULT = true },
        timeout = 12,
        onDone = function(req, err)
            for _, line in ipairs(req.lines) do
                if line.opcode == "TALENT_SPEC_APPLY_RESULT" then
                    local f = line.fields
                    onDone(f[3] == "OK", D(f[4] or ""))
                    return
                end
            end
            onDone(false, err or "SEM_RESPOSTA")
        end,
    })
end

function Comm.GetGlyphs(bot, onDone)
    return Comm.Request(function(token)
        return "GET~GLYPHS~" .. bot .. "~" .. token
    end, {
        done = { GLYPHS_END = true },
        onDone = function(req, err)
            local glyphs = {}
            for _, line in ipairs(req.lines) do
                if line.opcode == "GLYPHS_ITEM" then
                    -- bot~token~slot~itemId~glyphId~spellId
                    local f = line.fields
                    glyphs[tonumber(f[3]) or 0] = {
                        itemId = tonumber(f[4]) or 0, glyphId = tonumber(f[5]) or 0, spellId = tonumber(f[6]) or 0,
                    }
                end
            end
            onDone(glyphs, err)
        end,
    })
end

-- Receitas de uma profissão (333 = Encantamento).
function Comm.GetRecipes(bot, skillId, onDone)
    return Comm.Request(function(token)
        return "GET~PROFESSION_RECIPES~" .. bot .. "~" .. skillId .. "~" .. token
    end, {
        done = { PROFESSION_RECIPES_END = true },
        timeout = 10,
        onDone = function(req, err)
            local recipes = {}
            for _, line in ipairs(req.lines) do
                if line.opcode == "PROFESSION_RECIPES_ITEM" then
                    -- bot~token~skill~spellId~itemId~difficulty~craftable~materials(id:req:have;...)
                    local f = line.fields
                    local mats = {}
                    for id, need, have in string.gmatch(D(f[8] or ""), "(%d+):(%d+):(%d+)") do
                        mats[#mats + 1] = { itemId = tonumber(id), required = tonumber(need), available = tonumber(have) }
                    end
                    local itemId = tonumber(f[5]) or 0
                    -- Sem item e sem material = o feitiço da própria profissão (ex.: "Tailoring"), não é receita.
                    if itemId > 0 or #mats > 0 then
                        recipes[#recipes + 1] = {
                            spellId = tonumber(f[4]), itemId = itemId, difficulty = D(f[6] or ""),
                            craftable = tonumber(f[7]) or 0, materials = mats,
                        }
                    end
                end
            end
            onDone(recipes, err)
        end,
    })
end

-- Encantar item do próprio bot (bolsa ou equipado), posição exata.
function Comm.CraftOnItem(bot, skillId, spellId, bag, slot, itemId, onDone)
    return Comm.Request(function(token)
        return table.concat({ "RUN", "CRAFT_RECIPE_TARGET", token, E(bot), skillId, spellId, bag, slot, itemId }, "~")
    end, {
        done = { CRAFT_RECIPE_TARGET_RESULT = true },
        timeout = 10,
        onDone = function(req, err)
            for _, line in ipairs(req.lines) do
                if line.opcode == "CRAFT_RECIPE_TARGET_RESULT" then
                    -- token~bot~OK|ERR~reason~...
                    local f = line.fields
                    onDone(f[3] == "OK", D(f[4] or ""))
                    return
                end
            end
            onDone(false, err or "SEM_RESPOSTA")
        end,
    })
end

-- Encantamentos que o bot pode fazer pela janela de troca.
function Comm.GetEnchantTrade(bot, onDone)
    return Comm.Request(function(token)
        return "GET~ENCHANT_TRADE~" .. bot .. "~" .. token
    end, {
        done = { ENCHANT_TRADE_END = true },
        timeout = 10,
        onDone = function(req, err)
            local result = { entries = {}, byId = {} }
            for _, line in ipairs(req.lines) do
                local f = line.fields
                if line.opcode == "ENCHANT_TRADE_BEGIN" then
                    -- bot~token~OK|ERR~reason~skill~maxSkill
                    result.ok = f[3] == "OK"
                    result.reason = D(f[4] or "")
                    result.skill = tonumber(f[5]) or 0
                    result.maxSkill = tonumber(f[6]) or 0
                elseif line.opcode == "ENCHANT_TRADE_ITEM" then
                    -- bot~token~spellId~difficulty~available~hasTools~materialCount
                    local e = {
                        spellId = tonumber(f[3]), difficulty = D(f[4] or ""), available = tonumber(f[5]) or 0,
                        hasTools = f[6] == "1", materials = {},
                    }
                    result.entries[#result.entries + 1] = e
                    result.byId[e.spellId] = e
                elseif line.opcode == "ENCHANT_TRADE_MATERIAL" then
                    -- bot~token~spellId~index~itemId~required~available
                    local e = result.byId[tonumber(f[3])]
                    if e then
                        e.materials[#e.materials + 1] = {
                            itemId = tonumber(f[5]), required = tonumber(f[6]) or 0, available = tonumber(f[7]) or 0,
                        }
                    end
                end
            end
            onDone(result, err)
        end,
    })
end

function Comm.RunEnchantTrade(bot, spellId, onDone)
    return Comm.Request(function(token)
        return "RUN~ENCHANT_TRADE~" .. bot .. "~" .. token .. "~" .. spellId
    end, {
        done = { ENCHANT_TRADE_RESULT = true },
        timeout = 10,
        onDone = function(req, err)
            for _, line in ipairs(req.lines) do
                if line.opcode == "ENCHANT_TRADE_RESULT" then
                    -- bot~token~spellId~OK|ERR~reason~accepted
                    local f = line.fields
                    onDone(f[4] == "OK", D(f[5] or ""))
                    return
                end
            end
            onDone(false, err or "SEM_RESPOSTA")
        end,
    })
end

-- ---------------------------------------------------------------------------
-- Respostas sem token (STATS, DETAIL): casadas pelo nome do bot no 1º campo.
-- ---------------------------------------------------------------------------
local named = {}   -- opcode -> { [bot minúsculo] = { cb, timer } }

function Comm.HandleNamed(opcode, fields)
    local waiters = named[opcode]
    if not waiters then
        return
    end
    local botKey = string.lower(D(fields[1] or ""))
    local w = waiters[botKey]
    if not w then
        return
    end
    waiters[botKey] = nil
    BG.Cancel(w.timer)
    w.cb(fields, nil)
end

local function requestNamed(opcode, message, bot, cb)
    named[opcode] = named[opcode] or {}
    local botKey = string.lower(bot)
    local w = { cb = cb }
    named[opcode][botKey] = w
    w.timer = BG.After(Comm.DEFAULT_TIMEOUT, function()
        if named[opcode][botKey] == w then
            named[opcode][botKey] = nil
            cb(nil, "TIMEOUT")
        end
    end)
    enqueue(message)
end

-- Resumo: nível, dinheiro, bolsas, durabilidade, XP, mana.
function Comm.GetStats(bot, onDone)
    requestNamed("STATS", "GET~STATS~" .. bot, bot, function(f, err)
        if err then
            return onDone(nil, err)
        end
        -- nome~nível~ouro~prata~cobre~bolsaUsada~bolsaTotal~durab%~xp%~mana%
        onDone({
            level = tonumber(f[2]) or 0, gold = tonumber(f[3]) or 0, silver = tonumber(f[4]) or 0,
            copper = tonumber(f[5]) or 0, bagUsed = tonumber(f[6]) or 0, bagTotal = tonumber(f[7]) or 0,
            durability = tonumber(f[8]) or 0, xp = tonumber(f[9]) or 0, mana = tonumber(f[10]) or 0,
        }, nil)
    end)
end

-- Raça, classe, pontos por árvore e nível médio de item.
function Comm.GetDetail(bot, onDone)
    requestNamed("DETAIL", "GET~DETAIL~" .. bot, bot, function(f, err)
        if err then
            return onDone(nil, err)
        end
        -- nome~raça~gênero~classe~nível~t1~t2~t3~ilvl
        onDone({
            race = D(f[2] or ""), gender = D(f[3] or ""), className = D(f[4] or ""), level = tonumber(f[5]) or 0,
            tabs = { tonumber(f[6]) or 0, tonumber(f[7]) or 0, tonumber(f[8]) or 0 }, itemLevel = tonumber(f[9]) or 0,
        }, nil)
    end)
end

-- Perícias: classe, profissões, secundárias e armas, com valor atual e máximo.
function Comm.GetSkills(bot, onDone)
    return Comm.Request(function(token)
        return "GET~BOT_SKILLS~" .. bot .. "~" .. token
    end, {
        done = { BOT_SKILLS_END = true },
        onDone = function(req, err)
            local skills = {}
            for _, line in ipairs(req.lines) do
                if line.opcode == "BOT_SKILLS_ITEM" then
                    -- bot~token~categoria~skillId~chave~nome~valor~máximo
                    local f = line.fields
                    skills[#skills + 1] = {
                        category = D(f[3] or ""), skillId = tonumber(f[4]) or 0, key = D(f[5] or ""),
                        name = D(f[6] or ""), value = tonumber(f[7]) or 0, max = tonumber(f[8]) or 0,
                    }
                end
            end
            onDone(skills, err)
        end,
    })
end

-- Moedas e emblemas.
function Comm.GetEmblems(bot, onDone)
    return Comm.Request(function(token)
        return "GET~BOT_EMBLEMS~" .. bot .. "~" .. token
    end, {
        done = { BOT_EMBLEMS_END = true },
        onDone = function(req, err)
            local result = { items = {} }
            for _, line in ipairs(req.lines) do
                local f = line.fields
                if line.opcode == "BOT_EMBLEMS_MONEY" then
                    result.money = tonumber(f[3]) or 0
                elseif line.opcode == "BOT_EMBLEM_ITEM" then
                    result.items[#result.items + 1] = { itemId = tonumber(f[3]), count = tonumber(f[4]) or 0 }
                end
            end
            onDone(result, err)
        end,
    })
end

-- Livro de magias (sem as de profissão). ignored = o bot não usa essa magia sozinho.
function Comm.GetSpellbook(bot, onDone)
    return Comm.Request(function(token)
        return "GET~SPELLBOOK~" .. bot .. "~" .. token
    end, {
        done = { SB_END = true },
        timeout = 10,
        onDone = function(req, err)
            local spells = {}
            for _, line in ipairs(req.lines) do
                if line.opcode == "SB_ITEM" then
                    -- bot~token~spellId~ignorada
                    local f = line.fields
                    spells[#spells + 1] = { spellId = tonumber(f[3]), ignored = f[4] == "1" }
                end
            end
            onDone(spells, err)
        end,
    })
end

function Comm.CastSpell(bot, spellId, onDone)
    return Comm.Request(function(token)
        return "RUN~SPELLBOOK_CAST~" .. E(bot) .. "~" .. token .. "~" .. spellId
    end, {
        done = { SPELLBOOK_CAST_ACK = true },
        onDone = function(req, err)
            for _, line in ipairs(req.lines) do
                if line.opcode == "SPELLBOOK_CAST_ACK" then
                    -- token~spellId~OK|ERR~alvo~motivo
                    local f = line.fields
                    onDone(f[3] == "OK", D(f[5] or ""), D(f[4] or ""))
                    return
                end
            end
            onDone(false, err or "SEM_RESPOSTA")
        end,
    })
end

-- action = "IGNORE" ou "ALLOW"
function Comm.SetSpellIgnored(bot, spellId, action, onDone)
    return Comm.Request(function(token)
        return "RUN~SPELLBOOK_IGNORE~" .. E(bot) .. "~" .. token .. "~" .. spellId .. "~" .. action
    end, {
        done = { SPELLBOOK_IGNORE_ACK = true },
        onDone = function(req, err)
            for _, line in ipairs(req.lines) do
                if line.opcode == "SPELLBOOK_IGNORE_ACK" then
                    -- token~spellId~ação~OK|ERR~ignorada~motivo
                    local f = line.fields
                    onDone(f[4] == "OK", D(f[6] or ""), f[5] == "1")
                    return
                end
            end
            onDone(false, err or "SEM_RESPOSTA")
        end,
    })
end

-- Fabricar uma vez (receitas que não miram item).
function Comm.Craft(bot, skillId, spellId, itemId, onDone)
    return Comm.Request(function(token)
        return table.concat({ "RUN", "CRAFT_RECIPE", bot, token, skillId, spellId, itemId or 0 }, "~")
    end, {
        done = { PROFESSION_RECIPE_CRAFT = true },
        onDone = function(req, err)
            for _, line in ipairs(req.lines) do
                if line.opcode == "PROFESSION_RECIPE_CRAFT" then
                    -- bot~token~skill~spell~item~OK|ERR~motivo
                    local f = line.fields
                    onDone(f[6] == "OK", D(f[7] or ""))
                    return
                end
            end
            onDone(false, err or "SEM_RESPOSTA")
        end,
    })
end

-- Treinador: usa o NPC que VOCÊ tem como alvo.
function Comm.GetTrainer(bot, onDone)
    return Comm.Request(function(token)
        return "GET~TRAINER~" .. bot .. "~" .. token
    end, {
        done = { TRAINER_END = true, TRAINER_ERROR = true },
        onDone = function(req, err)
            local result = { spells = {} }
            for _, line in ipairs(req.lines) do
                local f = line.fields
                if line.opcode == "TRAINER_BEGIN" then
                    -- bot~token~npcEntry~npcNome
                    result.entry = tonumber(f[3]) or 0
                    result.name = D(f[4] or "")
                elseif line.opcode == "TRAINER_ITEM" then
                    -- bot~token~npcEntry~spellId~custo~podePagar
                    result.spells[#result.spells + 1] = {
                        spellId = tonumber(f[4]), cost = tonumber(f[5]) or 0, canAfford = f[6] == "1",
                    }
                elseif line.opcode == "TRAINER_ERROR" then
                    err = err or D(f[4] or "")
                end
            end
            onDone(result, err)
        end,
    })
end

-- spellId numérico ou "ALL"
function Comm.TrainerLearn(bot, trainerEntry, spellId, onDone)
    return Comm.Request(function(token)
        return "RUN~TRAINER_LEARN~" .. bot .. "~" .. token .. "~" .. trainerEntry .. "~" .. spellId
    end, {
        done = { TRAINER_LEARN = true },
        timeout = 12,
        onDone = function(req, err)
            for _, line in ipairs(req.lines) do
                if line.opcode == "TRAINER_LEARN" then
                    -- bot~token~npcEntry~spell~OK|ERR~motivo~aprendidas~gasto
                    local f = line.fields
                    onDone(f[5] == "OK", D(f[6] or ""), tonumber(f[7]) or 0, tonumber(f[8]) or 0)
                    return
                end
            end
            onDone(false, err or "SEM_RESPOSTA")
        end,
    })
end
