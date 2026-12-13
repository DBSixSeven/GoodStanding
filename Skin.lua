-- Skin.lua: Universal UI skinning engine (DaylightUI, FlareUI, ElvUI/AddOnSkins, EllesmereUI, Ace3/LSM, Blizzard, Default).
local _, GS = ...

local pairs = pairs
local type = type
local pcall = pcall

local Skin = {}
GS.Skin = Skin

local BACKDROP_DARK = {
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true,
    tileSize = 16,
    edgeSize = 14,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

local BACKDROP_FLAT = {
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Buttons\\WHITE8X8",
    tile = false,
    tileSize = 8,
    edgeSize = 1,
    insets = { left = 1, right = 1, top = 1, bottom = 1 },
}

local BACKDROP_BLIZZARD = {
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true,
    tileSize = 32,
    edgeSize = 24,
    insets = { left = 6, right = 6, top = 6, bottom = 6 },
}

local registered = {
    windows = {},
    panels = {},
    buttons = {},
    closeButtons = {},
    checkBoxes = {},
    scrollFrames = {},
    fontStrings = {},
}

local externalSkinners = {}

-- ============================================================================
-- Framework Detection
-- ============================================================================
local function GetDaylightAPI()
    local dui = rawget(_G, "DaylightUI")
    if type(dui) == "table" and type(dui.API) == "table" and dui.API.major == 1 then
        return dui.API, dui
    end
    return nil, nil
end

local function GetElvUI()
    local elv = rawget(_G, "ElvUI")
    if type(elv) == "table" then
        local E = elv[1]
        if type(E) == "table" and type(E.GetModule) == "function" then
            local ok, S = pcall(E.GetModule, E, "Skins", true)
            if ok and type(S) == "table" then
                return E, S
            end
            return E, nil
        end
    end
    return nil, nil
end

local function GetAddOnSkins()
    local addOnSkins = rawget(_G, "AddOnSkins")
    if type(addOnSkins) == "table" then
        local AS = addOnSkins[1] or addOnSkins
        if type(AS) == "table" and type(AS.SkinFrame) == "function" then
            return AS
        end
    end
    return nil
end

local function GetFlareUI()
    local flareUI = rawget(_G, "FlareUI")
    if type(flareUI) == "table" then
        return flareUI
    end
    local flareUIDB = rawget(_G, "FlareUIDB")
    if type(flareUIDB) == "table" then
        return flareUIDB
    end
    if C_AddOns and C_AddOns.IsAddOnLoaded then
        local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, "FlareUI")
        if ok and loaded then
            return true
        end
    end
    return nil
end

local function GetEllesmereUI()
    local ell = rawget(_G, "EllesmereUI") or rawget(_G, "Ellesmere")
    if type(ell) == "table" then
        return ell
    end
    return nil
end

local function GetLibSharedMedia()
    local libStub = rawget(_G, "LibStub")
    if type(libStub) == "function" or type(libStub) == "table" then
        local ok, lsm = pcall(function() return libStub("LibSharedMedia-3.0", true) end)
        if ok and type(lsm) == "table" then
            return lsm
        end
    end
    return nil
end

local function HasAce3()
    local libStub = rawget(_G, "LibStub")
    if type(libStub) == "function" or type(libStub) == "table" then
        local ok, ace = pcall(function() return libStub("AceGUI-3.0", true) end)
        if ok and ace then
            return true
        end
    end
    return false
end

function Skin:DetectUI()
    local api = GetDaylightAPI()
    if api then
        return "DAYLIGHT", "DaylightUI"
    end
    if GetFlareUI() then
        return "FLAREUI", "FlareUI"
    end
    local E = GetElvUI()
    if E then
        return "ELVUI", "ElvUI"
    end
    if GetAddOnSkins() then
        return "ELVUI", "AddOnSkins"
    end
    if GetEllesmereUI() then
        return "ELLESMERE", "EllesmereUI"
    end
    if HasAce3() then
        return "BLIZZARD", "Ace3 (Native)"
    end
    return "BLIZZARD", "Blizzard Native"
end

Skin.MODES = { "AUTO", "BLIZZARD", "DAYLIGHT", "FLAREUI", "ELVUI", "ELLESMERE", "DEFAULT" }
Skin.MODE_LABELS = {
    AUTO = "Auto Detect",
    BLIZZARD = "Blizzard Native",
    DAYLIGHT = "DaylightUI",
    FLAREUI = "FlareUI",
    ELVUI = "ElvUI",
    ELLESMERE = "EllesmereUI",
    DEFAULT = "GoodStanding Dark",
}

function Skin:GetConfiguredMode()
    local mode = GoodStandingDB and GoodStandingDB.settings and GoodStandingDB.settings.skinMode or "AUTO"
    return string.upper(mode)
end

function Skin:GetActiveMode()
    local configured = self:GetConfiguredMode()
    if configured == "AUTO" then
        local detected = self:DetectUI()
        return detected
    end
    return configured
end

function Skin:GetFontPath()
    local mode = self:GetActiveMode()
    if mode == "DAYLIGHT" then
        local api = GetDaylightAPI()
        if api and api.Font then
            local ok, f = pcall(api.Font)
            if ok and type(f) == "string" and f ~= "" then
                return f
            end
        end
    elseif mode == "FLAREUI" then
        local fl = GetFlareUI()
        if type(fl) == "table" and fl.media and fl.media.font then
            return fl.media.font
        end
    elseif mode == "ELVUI" then
        local E = GetElvUI()
        if E and E.media and E.media.normFont then
            return E.media.normFont
        end
    elseif mode == "ELLESMERE" then
        local ell = GetEllesmereUI()
        if ell and ell.media and ell.media.font then
            return ell.media.font
        end
    end
    local lsm = GetLibSharedMedia()
    if lsm and lsm.Fetch then
        local ok, font = pcall(lsm.Fetch, lsm, "font", lsm.GetDefault and lsm:GetDefault("font") or "Friz Quadrata TT", true)
        if ok and type(font) == "string" and font ~= "" then
            return font
        end
    end
    return STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
end

function Skin:GetAccentColor()
    local mode = self:GetActiveMode()
    if mode == "DAYLIGHT" then
        local api = GetDaylightAPI()
        if api and api.Accent then
            local ok, r, g, b = pcall(api.Accent)
            if ok and r then
                return r, g, b
            end
        end
    elseif mode == "FLAREUI" then
        return 0.86, 0.62, 0.28
    elseif mode == "ELVUI" then
        local E = GetElvUI()
        if E and E.media and E.media.rgbvaluecolor then
            local c = E.media.rgbvaluecolor
            return c.r or c[1] or 0.9, c.g or c[2] or 0.75, c.b or c[3] or 0.25
        end
    elseif mode == "ELLESMERE" then
        return 0.35, 0.72, 0.98
    end
    return 0.88, 0.72, 0.26
end

-- ============================================================================
-- Frame Skinning Primitives
-- ============================================================================
local function ApplyDefaultBackdrop(frame, backdrop, bgR, bgG, bgB, bgA, brR, brG, brB, brA)
    if not frame or not frame.SetBackdrop then
        return
    end
    frame:SetBackdrop(backdrop)
    frame:SetBackdropColor(bgR, bgG, bgB, bgA)
    frame:SetBackdropBorderColor(brR, brG, brB, brA)
end

local function SetNativeChromeAlpha(frame, alpha)
    local keys = { "NineSlice", "Bg", "TitleBg", "TopTileStreaks", "InsetBg" }
    for i = 1, #keys do
        local part = frame[keys[i]]
        if part and part.SetAlpha then
            part:SetAlpha(alpha)
        end
    end
    if frame.Inset and frame.Inset.NineSlice and frame.Inset.NineSlice.SetAlpha then
        frame.Inset.NineSlice:SetAlpha(alpha)
    end
    if frame.Inset and frame.Inset.Bg and frame.Inset.Bg.SetAlpha then
        frame.Inset.Bg:SetAlpha(alpha)
    end
end

function Skin:ApplyWindowSkin(frame, isSubPanel)
    if not frame then
        return
    end
    local mode = self:GetActiveMode()
    local isNativeTemplate = (frame.NineSlice ~= nil)

    if mode == "DAYLIGHT" then
        local api = GetDaylightAPI()
        if api and api.Skin then
            if isNativeTemplate then
                SetNativeChromeAlpha(frame, 0)
            end
            if frame.SetBackdrop then
                frame:SetBackdrop(nil)
            end
            local ok = pcall(api.Skin, frame, isSubPanel and { bgAlpha = 0.55, borderPx = 1 } or { window = true })
            if ok then
                return
            end
        end
    end

    if mode == "BLIZZARD" or mode == "FLAREUI" then
        if mode == "FLAREUI" then
            local fl = GetFlareUI()
            if type(fl) == "table" and type(fl.SkinFrame) == "function" then
                local ok = pcall(fl.SkinFrame, fl, frame, isSubPanel)
                if ok then
                    return
                end
            end
        end
        if isNativeTemplate then
            SetNativeChromeAlpha(frame, 1)
            if frame.SetBackdrop then
                frame:SetBackdrop(nil)
            end
            return
        end
        if mode == "FLAREUI" then
            if isSubPanel then
                ApplyDefaultBackdrop(frame, BACKDROP_DARK, 0.12, 0.09, 0.06, 0.90, 0.56, 0.40, 0.20, 0.85)
            else
                ApplyDefaultBackdrop(frame, BACKDROP_DARK, 0.09, 0.07, 0.05, 0.95, 0.78, 0.56, 0.28, 0.96)
            end
            return
        end
        ApplyDefaultBackdrop(frame, BACKDROP_BLIZZARD,
            0.05, 0.05, 0.06, isSubPanel and 0.80 or 0.92,
            0.85, 0.85, 0.85, 0.95)
        return
    end

    if isNativeTemplate then
        SetNativeChromeAlpha(frame, 0)
    end

    if mode == "ELVUI" then
        local E = GetElvUI()
        local AS = GetAddOnSkins()
        if frame.SetTemplate then
            pcall(frame.SetTemplate, frame, isSubPanel and "Default" or "Transparent")
            return
        elseif AS and AS.SkinFrame then
            pcall(AS.SkinFrame, AS, frame)
            return
        elseif E and E.media then
            ApplyDefaultBackdrop(frame, BACKDROP_FLAT,
                0.06, 0.06, 0.08, isSubPanel and 0.85 or 0.92,
                0.15, 0.15, 0.18, 1.0)
            return
        end
    end

    if mode == "ELLESMERE" then
        local ar, ag, ab = self:GetAccentColor()
        ApplyDefaultBackdrop(frame, BACKDROP_FLAT,
            0.05, 0.05, 0.07, isSubPanel and 0.82 or 0.94,
            isSubPanel and 0.18 or ar * 0.7,
            isSubPanel and 0.19 or ag * 0.7,
            isSubPanel and 0.23 or ab * 0.7,
            0.90)
        return
    end

    -- GoodStanding Default
    if isSubPanel then
        ApplyDefaultBackdrop(frame, BACKDROP_DARK, 0.09, 0.10, 0.13, 0.92, 0.30, 0.33, 0.40, 0.85)
    else
        ApplyDefaultBackdrop(frame, BACKDROP_DARK, 0.06, 0.07, 0.10, 0.96, 0.78, 0.64, 0.25, 0.95)
    end
end

function Skin:SkinWindow(frame, opts)
    opts = opts or {}
    if opts.isSubPanel then
        registered.panels[frame] = opts
    else
        registered.windows[frame] = opts
    end
    self:ApplyWindowSkin(frame, opts.isSubPanel)
end

function Skin:ApplyButtonSkin(btn)
    if not btn or btn._gsCustomStyled then
        return
    end
    local mode = self:GetActiveMode()
    if mode == "ELVUI" then
        local _, S = GetElvUI()
        local AS = GetAddOnSkins()
        if not btn._gsElvSkinned then
            if S and S.HandleButton then
                pcall(S.HandleButton, S, btn)
                btn._gsElvSkinned = true
            elseif AS and AS.SkinButton then
                pcall(AS.SkinButton, AS, btn)
                btn._gsElvSkinned = true
            end
        end
    elseif mode == "ELLESMERE" and btn.SetBackdrop then
        local ar, ag, ab = self:GetAccentColor()
        ApplyDefaultBackdrop(btn, BACKDROP_FLAT, 0.10, 0.11, 0.14, 0.95, ar * 0.55, ag * 0.55, ab * 0.55, 0.85)
    end
end

function Skin:CreateButton(parent, text, width, height, onClick)
    local mode = self:GetActiveMode()
    local btn = nil

    if mode == "DAYLIGHT" then
        local api = GetDaylightAPI()
        if api and api.Button then
            local ok, duiBtn = pcall(api.Button, parent, text or "", height or 24)
            if ok and duiBtn then
                btn = duiBtn
                btn:SetSize(width or 100, height or 24)
                btn._gsDaylightNative = true
            end
        end
    end

    if not btn then
        btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
        btn:SetSize(width or 100, height or 24)
        btn:SetText(text or "")
        self:ApplyButtonSkin(btn)
    end

    if onClick then
        btn:SetScript("OnClick", onClick)
    end
    registered.buttons[btn] = true
    return btn
end

function Skin:CreateCloseButton(parent, onClick)
    local mode = self:GetActiveMode()
    local btn = nil

    if mode == "DAYLIGHT" then
        local api = GetDaylightAPI()
        if api and api.Close then
            local ok, duiClose = pcall(api.Close, parent, onClick)
            if ok and duiClose then
                btn = duiClose
                btn._gsDaylightNative = true
            end
        end
    end

    if not btn then
        btn = CreateFrame("Button", nil, parent, "UIPanelCloseButton")
        if onClick then
            btn:SetScript("OnClick", onClick)
        end
        if mode == "ELVUI" then
            local _, S = GetElvUI()
            local AS = GetAddOnSkins()
            if S and S.HandleCloseButton then
                pcall(S.HandleCloseButton, S, btn)
            elseif AS and AS.SkinCloseButton then
                pcall(AS.SkinCloseButton, AS, btn)
            end
        end
    end

    parent.CloseButton = btn
    registered.closeButtons[btn] = true
    return btn
end

function Skin:CreateCheckBox(parent, label, initialVal, onChanged)
    local mode = self:GetActiveMode()
    local cb = nil

    if mode == "DAYLIGHT" then
        local api = GetDaylightAPI()
        if api and api.Switch and api.Text then
            local ok, sw = pcall(api.Switch, parent)
            if ok and sw and sw.SetOn then
                local holder = CreateFrame("Frame", nil, parent)
                holder:SetSize(280, 24)
                sw:SetParent(holder)
                sw:ClearAllPoints()
                sw:SetPoint("LEFT", 0, 0)
                sw.SetOn(initialVal and true or false)

                local lbl = api.Text(holder, "body", "LEFT")
                lbl:SetPoint("LEFT", sw, "RIGHT", 10, 0)
                lbl:SetText(label or "")

                holder._state = initialVal and true or false
                sw:HookScript("OnClick", function()
                    holder._state = not holder._state
                    sw.SetOn(holder._state)
                    if onChanged then
                        onChanged(holder._state)
                    end
                end)
                function holder:SetChecked(val)
                    self._state = val and true or false
                    sw.SetOn(self._state)
                end
                function holder:GetChecked()
                    return self._state
                end
                registered.checkBoxes[holder] = true
                return holder
            end
        end
    end

    cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    cb:SetChecked(initialVal and true or false)

    local textFS = cb.Text or cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    textFS:SetPoint("LEFT", cb, "RIGHT", 6, 0)
    textFS:SetText(label or "")
    cb.labelText = textFS

    if mode == "ELVUI" then
        local _, S = GetElvUI()
        local AS = GetAddOnSkins()
        if S and S.HandleCheckBox then
            pcall(S.HandleCheckBox, S, cb)
        elseif AS and AS.SkinCheckBox then
            pcall(AS.SkinCheckBox, AS, cb)
        end
    end

    cb:SetScript("OnClick", function(self)
        local checked = self:GetChecked() and true or false
        if onChanged then
            onChanged(checked)
        end
    end)

    registered.checkBoxes[cb] = true
    return cb
end

function Skin:SkinScrollFrame(scrollFrame)
    if not scrollFrame then
        return
    end
    registered.scrollFrames[scrollFrame] = true
    local mode = self:GetActiveMode()

    if mode == "DAYLIGHT" then
        local api = GetDaylightAPI()
        if api and api.Scroll and not scrollFrame._gsDuiScroll then
            local ok, bar = pcall(api.Scroll, scrollFrame)
            if ok and bar then
                scrollFrame._gsDuiScroll = bar
                if scrollFrame.ScrollBar then
                    scrollFrame.ScrollBar:Hide()
                    scrollFrame.ScrollBar.Show = function() end
                end
                return bar
            end
        end
    elseif mode == "ELVUI" then
        local _, S = GetElvUI()
        local AS = GetAddOnSkins()
        if scrollFrame.ScrollBar then
            if S and S.HandleScrollBar then
                pcall(S.HandleScrollBar, S, scrollFrame.ScrollBar)
            elseif AS and AS.SkinScrollBar then
                pcall(AS.SkinScrollBar, AS, scrollFrame.ScrollBar)
            end
        end
    end
    return nil
end

function Skin:ApplyFont(fs, size, flags)
    if not fs or not fs.SetFont then
        return
    end
    local fontPath = self:GetFontPath()
    if fontPath then
        pcall(fs.SetFont, fs, fontPath, size or 12, flags or "")
    end
    registered.fontStrings[fs] = { size = size or 12, flags = flags or "" }
end

function Skin:ApplyGlow(frame, on, r, g, b)
    if not frame then
        return
    end
    local api = GetDaylightAPI()
    if api and api.GlowAround and self:GetActiveMode() == "DAYLIGHT" then
        pcall(api.GlowAround, frame, on, {
            r = r,
            g = g,
            b = b,
            inset = -3,
            thick = 2,
        })
    end
end

-- ============================================================================
-- Global Skinner Re-application & External API
-- ============================================================================
function Skin:ApplyAll()
    for frame, opts in pairs(registered.windows) do
        self:ApplyWindowSkin(frame, opts.isSubPanel)
    end
    for frame, opts in pairs(registered.panels) do
        self:ApplyWindowSkin(frame, opts.isSubPanel)
    end
    for btn in pairs(registered.buttons) do
        self:ApplyButtonSkin(btn)
    end
    for _, fn in pairs(externalSkinners) do
        pcall(fn, registered, self:GetActiveMode())
    end
end

function Skin:RegisterExternalSkinner(name, fn)
    if type(name) == "string" and type(fn) == "function" then
        externalSkinners[name] = fn
        pcall(fn, registered, self:GetActiveMode())
    end
end

function Skin:Init()
    local _, dui = GetDaylightAPI()
    if dui and type(dui.On) == "function" then
        pcall(dui.On, "StyleChanged", function()
            Skin:ApplyAll()
        end)
    end
end

-- Expose public global hook point for ElvUI / EllesmereUI / AddOnSkins / Ace3 skin plugins
_G.GoodStandingSkinAPI = {
    GetFrames = function()
        return registered
    end,
    RegisterSkinner = function(name, fn)
        Skin:RegisterExternalSkinner(name, fn)
    end,
    ApplyAll = function()
        Skin:ApplyAll()
    end,
    GetDetectedUI = function()
        return Skin:DetectUI()
    end,
}
