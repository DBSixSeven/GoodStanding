-- Minimap.lua: Minimap button using custom GoodStanding icon.tga (LibDBIcon-1.0 compatible with standalone fallback).
local _, GS = ...

local type = type
local pcall = pcall
local math_rad = math.rad
local math_cos = math.cos
local math_sin = math.sin
local math_deg = math.deg
local math_atan2 = math.atan2

local MinimapMod = {}
GS.Minimap = MinimapMod

local standaloneBtn = nil
local libDBIcon = nil

local function BuildTooltip(tooltip)
    if not tooltip then
        return
    end
    tooltip:AddLine("|cffffd100GoodStanding|r")
    local myGUID = UnitGUID("player")
    if myGUID and GS.Database then
        local st = GS.Database:GetPlayerStats(myGUID)
        tooltip:AddLine(string.format("Runs: %d (%d with addon)", st.totalRuns, st.addonRuns), 0.90, 0.90, 0.90)
        tooltip:AddLine(string.format("Commendations: %d", st.totalCommendations), 0.35, 0.95, 0.55)
    end
    tooltip:AddLine(" ")
    tooltip:AddLine("|cff00ff00Left-Click:|r Open GoodStanding Ledger", 0.85, 0.85, 0.85)
    tooltip:AddLine("|cff00ff00Right-Click:|r Open Settings & Previews", 0.85, 0.85, 0.85)
    tooltip:AddLine("|cff00ff00Drag:|r Move Minimap Icon", 0.85, 0.85, 0.85)
end

local function OnMinimapClick(button)
    if button == "RightButton" then
        if GS.Settings and GS.Settings.Open then
            GS.Settings:Open()
        end
    else
        if GS.UI and GS.UI.ToggleMainWindow then
            GS.UI:ToggleMainWindow()
        end
    end
end

local function UpdateStandalonePosition(btn, angleDeg)
    local angle = math_rad(angleDeg or 220)
    local radius = (Minimap:GetWidth() / 2) + 6
    local x = math_cos(angle) * radius
    local y = math_sin(angle) * radius
    btn:ClearAllPoints()
    btn:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

local function CreateStandaloneButton()
    if standaloneBtn then
        return standaloneBtn
    end

    local btn = CreateFrame("Button", "LibDBIcon10_GoodStanding", Minimap)
    btn:SetSize(32, 32)
    btn:SetFrameStrata("MEDIUM")
    btn:SetFrameLevel(8)
    btn:RegisterForClicks("AnyUp")
    btn:RegisterForDrag("LeftButton")
    btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(24, 24)
    bg:SetPoint("CENTER", 0, 1)
    bg:SetColorTexture(0.05, 0.08, 0.14, 0.90)

    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetPoint("CENTER", 0, 1)
    icon:SetTexture(GS.ICON_PATH)
    icon:SetTexCoord(0.06, 0.94, 0.06, 0.94)
    btn.icon = icon

    local border = btn:CreateTexture(nil, "OVERLAY")
    border:SetSize(52, 52)
    border:SetPoint("TOPLEFT", 0, 0)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    btn:SetScript("OnClick", function(_, mouseButton)
        OnMinimapClick(mouseButton)
    end)

    btn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        BuildTooltip(GameTooltip)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    btn:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            cx = cx / scale
            cy = cy / scale
            local angle = math_deg(math_atan2(cy - my, cx - mx))
            if GoodStandingDB and GoodStandingDB.settings and GoodStandingDB.settings.minimap then
                GoodStandingDB.settings.minimap.minimapPos = angle
            end
            UpdateStandalonePosition(self, angle)
        end)
    end)
    btn:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)

    local pos = GoodStandingDB and GoodStandingDB.settings and GoodStandingDB.settings.minimap and GoodStandingDB.settings.minimap.minimapPos or 220
    UpdateStandalonePosition(btn, pos)
    standaloneBtn = btn
    return btn
end

function MinimapMod:SetShown(show)
    local hidden = not show
    if GoodStandingDB and GoodStandingDB.settings and GoodStandingDB.settings.minimap then
        GoodStandingDB.settings.minimap.hide = hidden
    end
    if libDBIcon then
        if hidden then
            libDBIcon:Hide("GoodStanding")
        else
            libDBIcon:Show("GoodStanding")
        end
    elseif standaloneBtn then
        if hidden then
            standaloneBtn:Hide()
        else
            standaloneBtn:Show()
        end
    end
end

function MinimapMod:IsShown()
    if GoodStandingDB and GoodStandingDB.settings and GoodStandingDB.settings.minimap then
        return not GoodStandingDB.settings.minimap.hide
    end
    return true
end

function MinimapMod:Toggle()
    local nextState = not self:IsShown()
    self:SetShown(nextState)
    GS.Print("Minimap icon " .. (nextState and "shown." or "hidden."))
end

function MinimapMod:Init()
    local minimapDB = GoodStandingDB and GoodStandingDB.settings and GoodStandingDB.settings.minimap or { hide = false, minimapPos = 220 }

    -- Use LibDBIcon-1.0 + LibDataBroker-1.1 if provided by another addon, else standalone button
    local libStub = rawget(_G, "LibStub")
    if type(libStub) == "function" or type(libStub) == "table" then
        local okLDB, ldb = pcall(function() return libStub("LibDataBroker-1.1", true) end)
        local okIcon, iconLib = pcall(function() return libStub("LibDBIcon-1.0", true) end)
        if okLDB and ldb and okIcon and iconLib then
            local dataObj = ldb:NewDataObject("GoodStanding", {
                type = "launcher",
                text = "GoodStanding",
                icon = GS.ICON_PATH,
                OnClick = function(_, mouseButton)
                    OnMinimapClick(mouseButton)
                end,
                OnTooltipShow = function(tooltip)
                    BuildTooltip(tooltip)
                end,
            })
            if dataObj then
                iconLib:Register("GoodStanding", dataObj, minimapDB)
                libDBIcon = iconLib
                self:SetShown(not minimapDB.hide)
                return
            end
        end
    end

    CreateStandaloneButton()
    self:SetShown(not minimapDB.hide)
end
