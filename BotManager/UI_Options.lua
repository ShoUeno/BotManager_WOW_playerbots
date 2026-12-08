-- Bot Manager: options panel (Interface > AddOns > Bot Manager).
-- Widgets are built on first show, so they use the language loaded from the saved settings.
local BG = BotManager
local L = BG.L

local panel = CreateFrame("Frame", "BotManagerOptionsPanel", UIParent)
panel.name = "Bot Manager"
panel:Hide()

local langButtons = {}
panel.langButtons = langButtons
local minimapCheck, debugCheck

local function check(parent, label, onClick)
    local c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    c:SetWidth(24)
    c:SetHeight(24)
    c.label = c:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    c.label:SetPoint("LEFT", c, "RIGHT", 4, 0)
    c.label:SetText(label)
    c:SetScript("OnClick", onClick)
    return c
end

StaticPopupDialogs["BOTMANAGER_RELOAD"] = {
    text = "%s",
    button1 = YES,
    button2 = NO,
    OnAccept = function() ReloadUI() end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

local function refresh()
    for _, b in ipairs(langButtons) do
        b:SetChecked(BotManagerDB.lang == b.code)
    end
    minimapCheck:SetChecked(not (BotManagerDB.minimap and BotManagerDB.minimap.hide))
    debugCheck:SetChecked(BotManagerDB.debug and true or false)
end

local function setLanguage(code)
    if BotManagerDB.lang ~= code then
        BotManagerDB.lang = code
        -- The new language is shown in the question already; the UI changes after the reload.
        BG.SetLanguage(code)
        StaticPopup_Show("BOTMANAGER_RELOAD", L("The language changes after reloading the interface. Reload now?"))
    end
    refresh()
end

local function build()
    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("Bot Manager " .. BG.version)

    local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    sub:SetText(L("Manage mod-playerbots bots: bags, talents, professions, spells and enchanting."))

    local langTitle = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    langTitle:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -24)
    langTitle:SetText(L("Language"))

    local prev = langTitle
    for _, lang in ipairs(BG.LANGUAGES) do
        local b = check(panel, lang.name, function(self)
            setLanguage(self.code)
        end)
        b.code = lang.code
        b:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -6)
        langButtons[#langButtons + 1] = b
        prev = b
    end

    local reload = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    reload:SetWidth(120)
    reload:SetHeight(22)
    reload:SetText(L("Reload UI"))
    reload:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 4, -6)
    reload:SetScript("OnClick", function() ReloadUI() end)

    local genTitle = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    genTitle:SetPoint("TOPLEFT", reload, "BOTTOMLEFT", -4, -20)
    genTitle:SetText(L("General"))

    minimapCheck = check(panel, L("Show minimap button"), function(self)
        if BG.SetMinimapButtonShown then
            BG.SetMinimapButtonShown(self:GetChecked() and true or false)
        end
    end)
    minimapCheck:SetPoint("TOPLEFT", genTitle, "BOTTOMLEFT", 0, -6)

    debugCheck = check(panel, L("Debug messages (shows what is exchanged with the server)"), function(self)
        BotManagerDB.debug = self:GetChecked() and true or false
    end)
    debugCheck:SetPoint("TOPLEFT", minimapCheck, "BOTTOMLEFT", 0, -4)

    local cmds = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    cmds:SetPoint("TOPLEFT", debugCheck, "BOTTOMLEFT", 0, -20)
    cmds:SetJustifyH("LEFT")
    cmds:SetText(L("Commands: /bm (open), /bm options, /bm minimap, /bm debug"))
end

panel:SetScript("OnShow", function(self)
    if not self.built then
        self.built = true
        build()
    end
    refresh()
end)

InterfaceOptions_AddCategory(panel)

function BG.OpenOptions()
    -- 3.3.5 often opens the wrong page on the first call; calling twice is the usual fix.
    InterfaceOptionsFrame_OpenToCategory(panel)
    InterfaceOptionsFrame_OpenToCategory(panel)
end
