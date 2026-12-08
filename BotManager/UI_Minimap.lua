-- BotManager: minimap button (click toggles the window, right-click opens options, drag to move)
local BG = BotManager
local L = BG.L

local button
local RADIUS = 80

local function settings()
    BotManagerDB.minimap = BotManagerDB.minimap or { angle = 200, hide = false }
    return BotManagerDB.minimap
end

local function place()
    local a = math.rad(settings().angle)
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * RADIUS, math.sin(a) * RADIUS)
end

local function onDragUpdate()
    local mx, my = Minimap:GetCenter()
    local cx, cy = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    cx, cy = cx / scale, cy / scale
    settings().angle = math.deg(math.atan2(cy - my, cx - mx)) % 360
    place()
end

local function create()
    button = CreateFrame("Button", "BotManagerMinimapButton", Minimap)
    button:SetWidth(31)
    button:SetHeight(31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")

    local icon = button:CreateTexture(nil, "BACKGROUND")
    icon:SetWidth(20)
    icon:SetHeight(20)
    icon:SetTexture("Interface\\Icons\\INV_Misc_Bag_08")
    icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)
    icon:SetPoint("TOPLEFT", 7, -5)

    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetWidth(53)
    border:SetHeight(53)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetPoint("TOPLEFT")

    button:SetScript("OnClick", function(_, mouseButton)
        if mouseButton == "RightButton" then
            if BG.OpenOptions then
                BG.OpenOptions()
            end
        elseif BG.ToggleMain then
            BG.ToggleMain()
        end
    end)
    button:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", onDragUpdate)
    end)
    button:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("Bot Manager")
        GameTooltip:AddLine(L("Click: open/close"), 1, 1, 1)
        GameTooltip:AddLine(L("Right-click: options"), 1, 1, 1)
        GameTooltip:AddLine(L("Drag: move around the map"), 1, 1, 1)
        GameTooltip:AddLine(L("/bm minimap: hide/show this button"), 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    place()
end

function BG.SetMinimapButtonShown(show)
    settings().hide = not show
    if show then
        button:Show()
    else
        button:Hide()
    end
end

function BG.ToggleMinimapButton()
    local s = settings()
    s.hide = not s.hide
    if s.hide then
        button:Hide()
        BG.Print(L("Minimap button hidden. Type /bm minimap to show it again."))
    else
        button:Show()
        BG.Print(L("Minimap button shown."))
    end
end

BG.On("DB_READY", function()
    create()
    if settings().hide then
        button:Hide()
    end
end)
