-- Settings.lua: Native Blizzard Settings API integration (ESC -> Options -> AddOns -> GoodStanding).
local _, GS = ...

local pcall = pcall
local tostring = tostring
local math_floor = math.floor
local str_format = string.format

local SettingsMod = {}
GS.Settings = SettingsMod

local categoryObj = nil
local categoryID = nil

local function GetSettingTbl()
    return GoodStandingDB and GoodStandingDB.settings
end

local function BuildVerticalSettings()
    local category, layout = Settings.RegisterVerticalLayoutCategory("GoodStanding")
    Settings.RegisterAddOnCategory(category)
    categoryObj = category
    categoryID = category.GetID and category:GetID() or category

    if not layout and SettingsPanel and SettingsPanel.GetLayout then
        layout = SettingsPanel:GetLayout(category)
    end

    local function AddHeader(text)
        if layout and CreateSettingsListSectionHeaderInitializer then
            layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(text))
        end
    end

    local function AddButton(name, buttonText, callback, tooltip)
        if layout and CreateSettingsButtonInitializer then
            layout:AddInitializer(CreateSettingsButtonInitializer(name, buttonText, callback, tooltip, true))
        end
    end

    -- ------------------------------------------------------------------------
    -- Notifications & Minimap
    -- ------------------------------------------------------------------------
    AddHeader("Notifications & Minimap")

    do
        local setting = Settings.RegisterAddOnSetting(
            category,
            "GoodStanding_ShowCardToast",
            "showCardToast",
            GetSettingTbl(),
            Settings.VarType and Settings.VarType.Boolean or "boolean",
            "Show 3D Commendation Card Toast",
            true
        )
        Settings.CreateCheckbox(
            category,
            setting,
            "Display a collectible 3D character Commendation Card whenever a teammate vouches for you."
        )
    end

    do
        local setting = Settings.RegisterAddOnSetting(
            category,
            "GoodStanding_PlaySound",
            "playSound",
            GetSettingTbl(),
            Settings.VarType and Settings.VarType.Boolean or "boolean",
            "Play Sound on Commendation",
            true
        )
        Settings.CreateCheckbox(
            category,
            setting,
            "Play a celebratory sound effect when a Commendation Card appears."
        )
    end

    if Settings.RegisterProxySetting then
        local minimapSetting = Settings.RegisterProxySetting(
            category,
            "GoodStanding_ShowMinimap",
            Settings.VarType and Settings.VarType.Boolean or "boolean",
            "Show Minimap Shield Icon",
            true,
            function()
                if GS.Minimap and GS.Minimap.IsShown then
                    return GS.Minimap:IsShown()
                end
                local s = GetSettingTbl()
                return not (s and s.minimap and s.minimap.hide)
            end,
            function(val)
                if GS.Minimap and GS.Minimap.SetShown then
                    GS.Minimap:SetShown(val and true or false)
                end
            end
        )
        Settings.CreateCheckbox(
            category,
            minimapSetting,
            "Show or hide the GoodStanding shield button on your minimap."
        )
    end

    if Settings.CreateSlider and Settings.CreateSliderOptions then
        local durSetting = Settings.RegisterAddOnSetting(
            category,
            "GoodStanding_CardDuration",
            "cardDuration",
            GetSettingTbl(),
            Settings.VarType and Settings.VarType.Number or "number",
            "Card Auto-Hide Duration",
            3
        )
        local options = Settings.CreateSliderOptions(1, 15, 1)
        if MinimalSliderWithSteppersMixin and MinimalSliderWithSteppersMixin.Label and options.SetLabelFormatter then
            options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(v)
                return str_format("%ds", math_floor(v + 0.5))
            end)
        end
        Settings.CreateSlider(
            category,
            durSetting,
            options,
            "Seconds a Commendation Card remains visible before fading out (pauses while hovered)."
        )
    end

    -- ------------------------------------------------------------------------
    -- Appearance
    -- ------------------------------------------------------------------------
    if Settings.RegisterProxySetting and Settings.CreateDropdown and Settings.CreateControlTextContainer then
        AddHeader("Appearance")

        local function GetSkinOptions()
            local container = Settings.CreateControlTextContainer()
            local modes = GS.Skin and GS.Skin.MODES or { "AUTO", "BLIZZARD", "DAYLIGHT", "FLAREUI", "ELVUI", "ELLESMERE", "DEFAULT" }
            local labels = GS.Skin and GS.Skin.MODE_LABELS or {}
            for i = 1, #modes do
                local key = modes[i]
                container:Add(key, labels[key] or key)
            end
            return container:GetData()
        end

        local skinSetting = Settings.RegisterProxySetting(
            category,
            "GoodStanding_SkinMode",
            Settings.VarType and Settings.VarType.String or "string",
            "Window Skin",
            "AUTO",
            function()
                local s = GetSettingTbl()
                return s and s.skinMode or "AUTO"
            end,
            function(val)
                local s = GetSettingTbl()
                if s then
                    s.skinMode = val
                end
                if GS.Skin and GS.Skin.ApplyAll then
                    GS.Skin:ApplyAll()
                end
            end
        )
        Settings.CreateDropdown(
            category,
            skinSetting,
            GetSkinOptions,
            "Choose native Blizzard frames or match an installed UI skin (Auto Detect picks automatically)."
        )
    end

    -- ------------------------------------------------------------------------
    -- Previews & Testing
    -- ------------------------------------------------------------------------
    AddHeader("Previews & Testing")

    AddButton("Preview Random Card", "Preview", function()
        if GS.CardToast then GS.CardToast:PreviewCard("") end
    end, "Display a random 3D Commendation Card Toast using your current character model.")

    AddButton("Preview Smooth & Skilled Card", "Skilled", function()
        if GS.CardToast then GS.CardToast:PreviewCard("skilled") end
    end, "Preview the Smooth & Skilled Commendation Card.")

    AddButton("Preview Helpful & Patient Card", "Helpful", function()
        if GS.CardToast then GS.CardToast:PreviewCard("helpful") end
    end, "Preview the Helpful & Patient Commendation Card.")

    AddButton("Preview Chill & Friendly Card", "Chill", function()
        if GS.CardToast then GS.CardToast:PreviewCard("chill") end
    end, "Preview the Chill & Friendly Commendation Card.")

    AddButton("Preview Great Leader Card", "Leader", function()
        if GS.CardToast then GS.CardToast:PreviewCard("leader") end
    end, "Preview the Great Leader Commendation Card.")

    AddButton("Queue All 4 Cards", "Queue All", function()
        if GS.CardToast then GS.CardToast:PreviewCard("all") end
    end, "Queue all 4 Commendation Card styles one after another.")

    AddButton("Preview End-of-Run Popup", "Test Popup", function()
        if GS.UI then GS.UI:ShowTestPopup() end
    end, "Open the End-of-Run Commendation Popup with mock PUG, guildmate, and frequent-teammate rows.")

    -- ------------------------------------------------------------------------
    -- Ledger & Maintenance
    -- ------------------------------------------------------------------------
    AddHeader("Ledger & Maintenance")

    AddButton("Open Reputation Ledger", "Open Ledger", function()
        if GS.UI then GS.UI:ToggleMainWindow() end
    end, "Open your GoodStanding Reputation Ledger (/gs).")

    AddButton("Prune Records Older Than 180 Days", "Prune Now", function()
        if GS.Database then
            local r, c = GS.Database:PruneOldRecords(GS.PRUNE_AGE_SECONDS)
            GS.Print(str_format("Pruned %d runs and %d commendations older than 180 days.", r, c))
            if GS.UI then GS.UI:RefreshMainWindow() end
        end
    end, "Remove stored dungeon and commendation records older than 180 days.")

    AddButton("Reset Frame & Card Positions", "Reset Positions", function()
        if GS.UI and GS.UI.ResetPositions then GS.UI:ResetPositions() end
        if GS.CardToast and GS.CardToast.ResetPositions then GS.CardToast:ResetPositions() end
        GS.Print("Reset all GoodStanding window and card positions.")
    end, "Restore default screen positions for the Ledger, End-of-Run popup, and Card Toast.")
end

local function BuildCanvasFallback()
    local panel = CreateFrame("Frame", nil, UIParent)
    panel.name = "GoodStanding"

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("GoodStanding")

    local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
    sub:SetText("Positive-only reputation & dungeon tracker (" .. (GS.GetFlavorLabel and GS.GetFlavorLabel() or "WoW") .. ")")

    local s = GetSettingTbl() or {}
    local cbCard = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    cbCard:SetPoint("TOPLEFT", 16, -64)
    cbCard:SetChecked(s.showCardToast ~= false)
    local lblCard = cbCard.Text or cbCard:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    lblCard:SetPoint("LEFT", cbCard, "RIGHT", 6, 0)
    lblCard:SetText("Show 3D Commendation Card Toast")
    cbCard:SetScript("OnClick", function(self)
        local st = GetSettingTbl()
        if st then st.showCardToast = self:GetChecked() and true or false end
    end)

    local cbSound = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    cbSound:SetPoint("TOPLEFT", 16, -94)
    cbSound:SetChecked(s.playSound ~= false)
    local lblSound = cbSound.Text or cbSound:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    lblSound:SetPoint("LEFT", cbSound, "RIGHT", 6, 0)
    lblSound:SetText("Play Sound on Commendation")
    cbSound:SetScript("OnClick", function(self)
        local st = GetSettingTbl()
        if st then st.playSound = self:GetChecked() and true or false end
    end)

    local btnCard = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    btnCard:SetSize(140, 24)
    btnCard:SetPoint("TOPLEFT", 16, -140)
    btnCard:SetText("Preview Card")
    btnCard:SetScript("OnClick", function()
        if GS.CardToast then GS.CardToast:PreviewCard("") end
    end)

    local btnPopup = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    btnPopup:SetSize(140, 24)
    btnPopup:SetPoint("LEFT", btnCard, "RIGHT", 10, 0)
    btnPopup:SetText("Preview Run Popup")
    btnPopup:SetScript("OnClick", function()
        if GS.UI then GS.UI:ShowTestPopup() end
    end)

    if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
        local cat = Settings.RegisterCanvasLayoutCategory(panel, "GoodStanding")
        Settings.RegisterAddOnCategory(cat)
        categoryObj = cat
        categoryID = cat.GetID and cat:GetID() or cat
    end
end

function SettingsMod:Open()
    if InCombatLockdown and InCombatLockdown() then
        GS.Print("Cannot open Blizzard Settings during combat. Wait until out of combat.")
        return
    end
    if Settings and Settings.OpenToCategory and categoryID then
        pcall(Settings.OpenToCategory, categoryID)
        return
    end
    GS.Print("Open ESC -> Options -> AddOns -> GoodStanding (version " .. tostring(GS.VERSION) .. ").")
end

function SettingsMod:Init()
    if categoryObj then
        return
    end
    if Settings and Settings.RegisterVerticalLayoutCategory and Settings.RegisterAddOnCategory and Settings.RegisterAddOnSetting and Settings.CreateCheckbox then
        local ok = pcall(BuildVerticalSettings)
        if ok and categoryObj then
            return
        end
    end
    pcall(BuildCanvasFallback)
end
