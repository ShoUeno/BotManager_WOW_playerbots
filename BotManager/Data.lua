-- BotManager: dados fixos (slots, categorias de encantamento, textos de erro)
local BG = BotManager
local L = BG.L
local Data = {}
BG.Data = Data

-- Slots de equipamento do cliente (1..19). O servidor usa o mesmo número menos 1.
Data.EQUIP_SLOTS = {
    { id = 1, key = "HeadSlot", label = "Head" },
    { id = 2, key = "NeckSlot", label = "Neck" },
    { id = 3, key = "ShoulderSlot", label = "Shoulders" },
    { id = 15, key = "BackSlot", label = "Back" },
    { id = 5, key = "ChestSlot", label = "Chest" },
    { id = 4, key = "ShirtSlot", label = "Shirt" },
    { id = 19, key = "TabardSlot", label = "Tabard" },
    { id = 9, key = "WristSlot", label = "Wrist" },
    { id = 10, key = "HandsSlot", label = "Hands" },
    { id = 6, key = "WaistSlot", label = "Waist" },
    { id = 7, key = "LegsSlot", label = "Legs" },
    { id = 8, key = "FeetSlot", label = "Feet" },
    { id = 11, key = "Finger0Slot", label = "Ring 1" },
    { id = 12, key = "Finger1Slot", label = "Ring 2" },
    { id = 13, key = "Trinket0Slot", label = "Trinket 1" },
    { id = 14, key = "Trinket1Slot", label = "Trinket 2" },
    { id = 16, key = "MainHandSlot", label = "Main Hand" },
    { id = 17, key = "SecondaryHandSlot", label = "Off Hand" },
    { id = 18, key = "RangedSlot", label = "Ranged" },
}

function Data.EmptySlotTexture(key)
    local _, texture = GetInventorySlotInfo(key)
    return texture
end

-- Posição no servidor de um item equipado (bolsa 255 = INVENTORY_SLOT_BAG_0).
Data.BAG_0 = 255
Data.BACKPACK_FIRST = 23   -- INVENTORY_SLOT_ITEM_START
Data.SKILL_ENCHANTING = 333

-- 1ª patente de cada profissão (mesma tabela do PlayerbotFactory do playerbots).
-- ".player unlearn <bot> <spell> all" tira essa magia; o core zera a perícia e todas as receitas.
Data.PROFESSION_STARTER = {
    [171] = 2259,   -- Alquimia
    [164] = 2018,   -- Ferraria
    [185] = 2550,   -- Culinária
    [333] = 7411,   -- Encantamento
    [202] = 4036,   -- Engenharia
    [129] = 3273,   -- Primeiros Socorros
    [356] = 7620,   -- Pesca
    [182] = 2366,   -- Herborismo
    [773] = 45357,  -- Escrivania
    [755] = 25229,  -- Joalheria
    [165] = 2108,   -- Couraria
    [186] = 2575,   -- Mineração
    [393] = 8613,   -- Esfolamento
    [197] = 3908,   -- Alfaiataria
}
Data.SPELL_DISENCHANT = 13262

-- Categoria do nome do encantamento ("Enchant Boots - ...") -> tipos de equipamento aceitos.
local WEAPON_1H = { INVTYPE_WEAPON = true, INVTYPE_WEAPONMAINHAND = true, INVTYPE_WEAPONOFFHAND = true, INVTYPE_2HWEAPON = true }
Data.ENCHANT_CATEGORY = {
    ["Boots"] = { INVTYPE_FEET = true },
    ["Chest"] = { INVTYPE_CHEST = true, INVTYPE_ROBE = true },
    ["Bracer"] = { INVTYPE_WRIST = true },
    ["Bracers"] = { INVTYPE_WRIST = true },
    ["Gloves"] = { INVTYPE_HAND = true },
    ["Cloak"] = { INVTYPE_CLOAK = true },
    ["Ring"] = { INVTYPE_FINGER = true },
    ["Shield"] = { INVTYPE_SHIELD = true },
    ["Weapon"] = WEAPON_1H,
    ["2H Weapon"] = { INVTYPE_2HWEAPON = true },
    ["Staff"] = { INVTYPE_2HWEAPON = true },
}
Data.WEAPON_CATEGORIES = { ["Weapon"] = true, ["2H Weapon"] = true, ["Staff"] = true }

-- Categoria a partir do nome da magia (cliente enUS).
function Data.EnchantCategory(spellId)
    local name = GetSpellInfo(spellId)
    if not name then
        return nil, nil
    end
    local cat = string.match(name, "^Enchant (.-) %- ")
    return cat, name
end

-- O encantamento serve para este item? (o servidor valida de novo)
function Data.EnchantFits(spellId, itemId)
    local cat = Data.EnchantCategory(spellId)
    if not cat or not Data.ENCHANT_CATEGORY[cat] then
        return false
    end
    local itemName, _, _, _, _, _, _, _, equipLoc = GetItemInfo(itemId)
    if not itemName then
        return false
    end
    if string.find(itemName, "Armor Vellum", 1, true) then
        return not Data.WEAPON_CATEGORIES[cat]
    end
    if string.find(itemName, "Weapon Vellum", 1, true) then
        return Data.WEAPON_CATEGORIES[cat] == true
    end
    return Data.ENCHANT_CATEGORY[cat][equipLoc] == true
end

-- Pode ser desencantado? (verde a roxo, arma ou armadura)
function Data.CanDisenchant(itemId)
    local name, _, quality, _, _, itemType = GetItemInfo(itemId)
    if not name then
        return false
    end
    return quality and quality >= 2 and quality <= 4 and (itemType == "Armor" or itemType == "Weapon")
end

-- Reasons returned by the bridge (English; translated by Data.Reason).
Data.REASONS = {
    TIMEOUT = "the server did not answer",
    NO_BOT = "bot not found (it must be online and on the same map)",
    FORBIDDEN = "no permission over this bot",
    RATE_LIMIT = "too many requests, try again",
    BOT_DEAD = "the bot is dead",
    BOT_NOT_IN_WORLD = "the bot is not in the world",
    BOT_UNAVAILABLE = "the bot is not available",
    SOURCE_STALE = "the item moved; refresh the bags",
    DEST_STALE = "the destination changed; refresh the bags",
    TARGET_STALE = "the item moved; refresh the bags",
    MISSING_TARGET_ITEM = "the item is no longer there",
    PARTIAL_STACK_UNSUPPORTED = "stacks cannot be split",
    SAME_POSITION = "same position",
    NO_MATERIALS = "the bot is missing materials",
    MISSING_TOOLS = "missing tool (enchanting rod)",
    UNKNOWN_RECIPE = "the bot does not know this recipe",
    REQUIRES_SPELL_FOCUS = "the bot must be next to the required object (forge, anvil, fire)",
    NOT_ITEM_TARGET_RECIPE = "this recipe is not applied to an item",
    INVALID_BUILD = "invalid talent build for this bot",
    VERIFY_FAILED = "the server applied it, but the result did not match",
    BANKER_NOT_FOUND = "no banker near the bot",
    BANK_FULL = "the bot's bank is full",
    BAGS_FULL = "the bot's bags are full",
    ITEM_NOT_FOUND = "item not found",
    VENDOR_NOT_FOUND = "no vendor near the bot",
    NONEMPTY_BAG = "empty the bag first",
    QUEST_ITEM = "quest items cannot be sold",
    KEY_ITEM = "keys cannot be sold",
    HEARTHSTONE = "the hearthstone cannot be sold",
    NO_SELL_PRICE = "the vendor does not buy this item",
    BAD_POSITION = "invalid position; refresh the bags",
    BOT_NOT_IN_GUILD = "the bot is not in a guild",
    NOT_IN_SAME_GUILD = "the bot is not in your guild",
    GUILD_BANK_NOT_FOUND = "no guild bank near the bot",
    GUILD_BANK_FULL = "the guild bank is full",
    NO_GUILD_BANK_RIGHTS = "no guild bank rights (or no withdrawals left today)",
    DUPLICATE = "request already in progress",
    NO_TRADE = "the trade window with the bot is not open",
    WRONG_TRADER = "the open trade is with someone else",
    ALREADY_IN_TRADE = "the item is already in the trade",
    NOT_TRADABLE = "this item cannot be traded",
    WRONG_BINDING = "the item is bound to the bot",
    TRADE_FULL = "the trade is full (6 items)",
    TRADE_REJECTED = "the server refused to put the item in the trade",
    BAD_TARGET = "this enchant does not fit this item",
    IN_COMBAT = "the bot is in combat",
    MOVING = "the bot is moving",
    NOT_STANDING = "the bot must be standing",
    NOT_ENCHANTER = "the bot is not an enchanter",
    SPEC_NOT_FOUND = "preset build not found",
    DUAL_SPEC_LEVEL = "level too low for the second spec",
    BAD_VERSION = "protocol version differs from the server",
    NO_TRAINER_TARGET = "target a trainer NPC near the bot",
    NO_TRAINER = "your target is not a trainer",
    TRAINER_CHANGED = "your target changed; click Trainer again",
    INVALID_TRAINER = "this trainer does not teach this bot (wrong class or profession)",
    TOO_EXPENSIVE = "the bot does not have enough money",
    NO_MATCHING_SPELL = "the trainer does not offer that spell to this bot anymore",
    NO_SPELL = "spell not found",
    UNKNOWN_GET = "the server does not know this request",
    UNKNOWN_RUN = "the server does not know this request",
}

function Data.Reason(code)
    if not code or code == "" then
        return L("failed")
    end
    return L(Data.REASONS[code] or code)
end

Data.QUALITY_COLORS = {}
for q = 0, 7 do
    local r, g, b = GetItemQualityColor(q)
    Data.QUALITY_COLORS[q] = { r, g, b }
end
