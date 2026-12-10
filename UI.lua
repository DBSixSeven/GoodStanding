-- UI.lua: Native Blizzard FrameXML End-of-Run Commendation Popup & Reputation Ledger.
local _, GS = ...

local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local tostring = tostring
local math_ceil = math.ceil
local math_max = math.max
local math_min = math.min
local str_format = string.format
local tbl_insert = table.insert

local UI = {}
GS.UI = UI

local POPUP_TIMEOUT_SECONDS = 60

local popupFrame = nil
local mainFrame = nil
local currentRunContext = nil
local isTestPopup = false
local autoHideRemaining = POPUP_TIMEOUT_SECONDS
local lastTimerSec = -1
local lastTimerPaused = nil
local rowVotes = {}

-- ============================================================================
-- Native Window & Layout Helpers
-- ============================================================================
local function SaveFramePos(frame, key)
    if not GoodStandingDB or not GoodStandingDB.settings then
        return
    end
    local point, _, relPoint, x, y = frame:GetPoint(1)
    if point then
        GoodStandingDB.settings[key] = { point = point, relPoint = relPoint, x = x, y = y }
    end
end

local function RestoreFramePos(frame, key, defaultPoint, defaultX, defaultY)
    local pos = GoodStandingDB and GoodStandingDB.settings and GoodStandingDB.settings[key]
    frame:ClearAllPoints()
    if pos and pos.point then
        frame:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x or 0, pos.y or 0)
    else
        frame:SetPoint(defaultPoint, UIParent, defaultPoint, defaultX, defaultY)
    end
end

local function CreateNativeWindow(globalName, width, height, titleText)
    local activeMode = GS.Skin and GS.Skin:GetActiveMode() or "BLIZZARD"
    local f
    if activeMode == "DAYLIGHT" then
        f = CreateFrame("Frame", globalName, UIParent)
    else
        local ok, nativeFrame = pcall(CreateFrame, "Frame", globalName, UIParent, "BasicFrameTemplateWithInset")
        if ok and nativeFrame then
            f = nativeFrame
        else
            f = GS.CreateBackdropFrame("Frame", globalName, UIParent)
        end
    end

    f:SetSize(width, height)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)

    if activeMode == "DAYLIGHT" then
        local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        title:SetPoint("TOPLEFT", 14, -10)
        title:SetText(titleText)
        f.TitleText = title

        local closeBtn = GS.Skin:CreateCloseButton(f, function() f:Hide() end)
        closeBtn:ClearAllPoints()
        closeBtn:SetPoint("TOPRIGHT", -8, -8)
        f.CloseButton = closeBtn
    else
        if f.SetTitle then
            f:SetTitle(titleText)
        elseif f.TitleText then
            f.TitleText:SetText(titleText)
        else
            local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            title:SetPoint("TOP", 0, -8)
            title:SetText(titleText)
            f.TitleText = title
        end

        if not f.CloseButton then
            local closeBtn = GS.Skin and GS.Skin:CreateCloseButton(f, function() f:Hide() end)
                or CreateFrame("Button", nil, f, "UIPanelCloseButton")
            closeBtn:ClearAllPoints()
            closeBtn:SetPoint("TOPRIGHT", -4, -4)
            f.CloseButton = closeBtn
        end
    end

    -- Explicit safe content container inside title bar (34px) and footer bar (42px)
    local contentFrame = CreateFrame("Frame", nil, f)
    contentFrame:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -34)
    contentFrame:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 42)
    f.ContentFrame = contentFrame

    -- Subtle 1px footer separator line
    local footerDivider = f:CreateTexture(nil, "ARTWORK")
    footerDivider:SetHeight(1)
    footerDivider:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 10, 38)
    footerDivider:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 38)
    footerDivider:SetColorTexture(1, 1, 1, 0.14)
    f.FooterDivider = footerDivider

    if GS.Skin then
        GS.Skin:SkinWindow(f, { isSubPanel = false })
    end

    return f
end

local function AttachRowStripe(row, index)
    local bg = row:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(row)
    if index % 2 == 1 then
        bg:SetColorTexture(1, 1, 1, 0.05)
    else
        bg:SetColorTexture(0, 0, 0, 0.14)
    end
    row.stripeBg = bg
end

local function ShortReasonBadge(reasonCode)
    if reasonCode == "SAME_GUILD" then
        return "Same Guild"
    elseif reasonCode == "FREQUENT_TEAMMATE" then
        return "Frequent Teammate"
    elseif reasonCode == "GUILD_RUN" then
        return "Guild Run"
    elseif reasonCode == "SAME_DUNGEON" then
        return "Already Rated"
    elseif reasonCode == "COOLDOWN" then
        return "14d Cooldown"
    end
    return "Ineligible"
end

-- ============================================================================
-- End-of-Run Commendation Popup (Native Chrome + UIPanelButtonTemplate)
-- ============================================================================
local function CreatePopupFrame()
    if popupFrame then
        return popupFrame
    end

    local f = CreateNativeWindow(nil, 476, 354, "GoodStanding — Run Complete")
    f:SetFrameStrata("DIALOG")
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SaveFramePos(self, "popupPos")
    end)
    f:Hide()
    RestoreFramePos(f, "popupPos", "TOP", 0, -90)

    local contentParent = f.ContentFrame

    local subtitle = contentParent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    subtitle:SetPoint("TOPLEFT", 8, -4)
    subtitle:SetPoint("RIGHT", -8, 0)
    subtitle:SetJustifyH("LEFT")
    f.subtitleText = subtitle

    local banner = contentParent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    banner:SetPoint("TOPLEFT", 8, -20)
    banner:SetPoint("RIGHT", -8, 0)
    banner:SetJustifyH("LEFT")
    f.bannerText = banner

    f.rows = {}
    for i = 1, 4 do
        local row = CreateFrame("Frame", nil, contentParent)
        row:SetSize(440, 54)
        row:SetPoint("TOPLEFT", 6, -40 - (i - 1) * 58)
        row:EnableMouse(true)
        AttachRowStripe(row, i)

        local icon = row:CreateTexture(nil, "ARTWORK")
        icon:SetSize(28, 28)
        icon:SetPoint("LEFT", 8, 5)
        icon:SetTexture("Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES")
        row.classIcon = icon

        local nameText = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        nameText:SetPoint("TOPLEFT", icon, "TOPRIGHT", 8, 2)
        nameText:SetWidth(134)
        nameText:SetJustifyH("LEFT")
        row.nameText = nameText

        local subText = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        subText:SetPoint("TOPLEFT", nameText, "BOTTOMLEFT", 0, -2)
        subText:SetWidth(134)
        subText:SetJustifyH("LEFT")
        row.subText = subText

        local lockText = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        lockText:SetPoint("BOTTOMLEFT", 8, 3)
        lockText:SetTextColor(0.95, 0.55, 0.30)
        row.lockText = lockText

        row.buttons = {}
        for tIdx, tagKey in ipairs(GS.TAGS) do
            local tagInfo = GS.TAG_INFO[tagKey]
            local btn = GS.Skin and GS.Skin:CreateButton(row, tagInfo.short, 62, 24)
                or CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
            btn:SetSize(62, 24)
            btn:SetPoint("LEFT", 174 + (tIdx - 1) * 66, 0)
            btn:SetText(tagInfo.short)
            btn.tagKey = tagKey

            btn:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                if row.ineligibleReason then
                    GameTooltip:AddLine("Commendation Locked", 1.0, 0.45, 0.35)
                    GameTooltip:AddLine(row.ineligibleReason, 0.9, 0.9, 0.9, true)
                else
                    local c = tagInfo.color
                    GameTooltip:AddLine(tagInfo.label, c[1], c[2], c[3])
                    GameTooltip:AddLine(tagInfo.desc, 0.9, 0.9, 0.9, true)
                end
                GameTooltip:Show()
            end)
            btn:SetScript("OnLeave", function()
                GameTooltip:Hide()
            end)
            btn:SetScript("OnClick", function()
                if not row.targetGUID or row.ineligibleReason or rowVotes[row.targetGUID] then
                    return
                end
                UI:HandlePopupVote(row, tagKey)
            end)

            row.buttons[tIdx] = btn
        end

        row:SetScript("OnEnter", function(self)
            if self.ineligibleReason then
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:AddLine("Commendation Locked", 1.0, 0.45, 0.35)
                GameTooltip:AddLine(self.ineligibleReason, 0.95, 0.95, 0.95, true)
                GameTooltip:Show()
            end
        end)
        row:SetScript("OnLeave", function()
            GameTooltip:Hide()
        end)

        f.rows[i] = row
    end

    local timerText = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    timerText:SetPoint("BOTTOMLEFT", 12, 12)
    f.timerText = timerText

    local hintText = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hintText:SetPoint("BOTTOMRIGHT", -12, 12)
    hintText:SetText("Positive-only PUG commendations")

    f:SetScript("OnShow", function()
        lastTimerSec = -1
        lastTimerPaused = nil
    end)

    f:SetScript("OnUpdate", function(self, elapsed)
        if not self:IsShown() then
            return
        end
        local paused = GS.IsMouseOver(self)
        if not paused then
            autoHideRemaining = autoHideRemaining - elapsed
            if autoHideRemaining <= 0 then
                self:Hide()
                return
            end
        end
        local sec = math_ceil(autoHideRemaining)
        if sec ~= lastTimerSec or paused ~= lastTimerPaused then
            lastTimerSec = sec
            lastTimerPaused = paused
            if paused then
                self.timerText:SetText(str_format("Auto-hide paused (%ds)", sec))
            else
                self.timerText:SetText(str_format("Auto-hides in %ds (hover to pause)", sec))
            end
        end
    end)

    popupFrame = f
    return f
end

function UI:HandlePopupVote(row, tagKey)
    if not currentRunContext or not row.targetGUID then
        return
    end
    local myGUID, _, _, _, myGuild = GS.GetPlayerInfo()
    local giverGUID = currentRunContext.mockGiverGUID or myGUID
    local giverGuild = currentRunContext.mockGiverGuild
    if giverGuild == nil and not isTestPopup then
        giverGuild = myGuild
    end

    local record = {
        giverGUID = giverGUID,
        receiverGUID = row.targetGUID,
        giverGuild = giverGuild,
        receiverGuild = row.targetGuild,
        runId = currentRunContext.runId,
        instanceID = currentRunContext.instanceID,
        tag = tagKey,
        timestamp = GS.GetTimestamp(),
    }

    if not isTestPopup then
        local ok, resultOrCode, reasonText = GS.Database:AddCommendation(record, false)
        if not ok then
            row.ineligibleReason = reasonText or "Commendation rejected."
            row.lockText:SetText(ShortReasonBadge(resultOrCode))
            GS.Print(row.ineligibleReason)
            return
        end
        if GS.Sync and GS.Sync.BroadcastCommendation then
            GS.Sync:BroadcastCommendation(resultOrCode)
        end
        self:RefreshMainWindow()
    else
        GS.Print(str_format("[Test Mode] Commended %s as %s.", row.targetName or "Player", GS.TAG_INFO[tagKey].label))
    end

    rowVotes[row.targetGUID] = tagKey
    for _, btn in ipairs(row.buttons) do
        if btn.tagKey == tagKey then
            btn:Disable()
            btn:SetAlpha(1.0)
            btn:SetText("*" .. GS.TAG_INFO[tagKey].short .. "*")
        else
            btn:Disable()
            btn:SetAlpha(0.35)
        end
    end
end

function UI:ShowCommendationPopup(runRecord, memberSnapshots, testMode)
    local f = CreatePopupFrame()
    currentRunContext = runRecord
    isTestPopup = testMode and true or false
    rowVotes = {}
    autoHideRemaining = POPUP_TIMEOUT_SECONDS
    lastTimerSec = -1
    lastTimerPaused = nil

    local myGUID, _, _, _, myGuild = GS.GetPlayerInfo()
    local giverGUID = runRecord.mockGiverGUID or myGUID
    local giverGuild = runRecord.mockGiverGuild
    if giverGuild == nil and not isTestPopup then
        giverGuild = myGuild
    end

    local instTitle = runRecord.instanceName or ("Instance #" .. tostring(runRecord.instanceID))
    if isTestPopup then
        f.subtitleText:SetText(instTitle .. " |cffffd100(Mock Test Mode)|r")
    else
        f.subtitleText:SetText(instTitle .. str_format(" | %d party members", #(runRecord.memberGUIDs or {})))
    end

    local _, distinctGuilds = GS.Database:EvaluateGuildDiversity(runRecord.memberGUIDs, runRecord.memberGuilds)
    if runRecord.isGuildRun then
        f.bannerText:SetText(str_format("Guild Run (%d distinct guilds) — Run logged, commendations locked.", distinctGuilds))
        f.bannerText:SetTextColor(1.0, 0.45, 0.35)
        f.bannerText:Show()
    else
        f.bannerText:SetText(str_format("Verified PUG (%d distinct guilds) — Click a positive tag below:", distinctGuilds))
        f.bannerText:SetTextColor(0.45, 0.90, 0.55)
        f.bannerText:Show()
    end

    local teammates = {}
    for _, guid in ipairs(runRecord.memberGUIDs or {}) do
        if guid ~= giverGUID then
            local snap = memberSnapshots and memberSnapshots[guid]
            local disp = GS.Database:GetPlayerDisplay(guid)
            local guild = (runRecord.memberGuilds and runRecord.memberGuilds[guid]) or (snap and snap.guild) or disp.guild
            tbl_insert(teammates, {
                guid = guid,
                name = (snap and snap.name) or disp.name,
                class = (snap and snap.class) or disp.class,
                guild = GS.NormalizeGuild(guild),
            })
        end
    end

    local visibleCount = math_min(#teammates, 4)
    for i = 1, 4 do
        local row = f.rows[i]
        if i <= visibleCount then
            local tm = teammates[i]
            row.targetGUID = tm.guid
            row.targetName = tm.name
            row.targetGuild = tm.guild

            if GS.SetClassIcon then
                GS.SetClassIcon(row.classIcon, tm.class)
            else
                local l, r, t, b = GS.GetClassIconCoords(tm.class)
                row.classIcon:SetTexCoord(l, r, t, b)
            end

            local cr, cg, cb = GS.GetClassColor(tm.class)
            local guildLabel = tm.guild and ("<" .. tm.guild .. ">") or "No Guild"

            local allowed, reasonCode, reasonText = GS.Database:ValidateCommendation(
                giverGUID,
                tm.guid,
                runRecord.instanceID,
                giverGuild,
                tm.guild,
                runRecord.timestamp,
                runRecord
            )

            if allowed then
                row.ineligibleReason = nil
                row.classIcon:SetDesaturated(false)
                row.classIcon:SetAlpha(1.0)
                row.nameText:SetText(tm.name)
                row.nameText:SetTextColor(cr, cg, cb)
                row.subText:SetText(guildLabel)
                row.lockText:SetText("")
                row.stripeBg:SetAlpha(1.0)
                for _, btn in ipairs(row.buttons) do
                    btn:SetText(GS.TAG_INFO[btn.tagKey].short)
                    btn:Enable()
                    btn:SetAlpha(1.0)
                end
            else
                row.ineligibleReason = reasonText
                row.classIcon:SetDesaturated(true)
                row.classIcon:SetAlpha(0.45)
                row.nameText:SetText(tm.name)
                row.nameText:SetTextColor(0.55, 0.55, 0.58)
                row.subText:SetText(guildLabel)
                row.lockText:SetText(ShortReasonBadge(reasonCode))
                row.stripeBg:SetAlpha(0.5)
                for _, btn in ipairs(row.buttons) do
                    btn:SetText(GS.TAG_INFO[btn.tagKey].short)
                    btn:Disable()
                    btn:SetAlpha(0.40)
                end
            end
            row:Show()
        else
            row.targetGUID = nil
            row:Hide()
        end
    end

    local height = 122 + math_max(1, visibleCount) * 58
    f:SetHeight(height)
    if GS.Skin then
        GS.Skin:ApplyWindowSkin(f, false)
    end
    f:Show()
end

function UI:ShowTestPopup()
    local myGUID, myName, _, myClass, myGuild = GS.GetPlayerInfo()
    local giverGUID = myGUID or "Player-0000-00000001"
    local giverGuild = myGuild or "Vanguard of Forever"
    local now = GS.GetTimestamp()

    local g1 = "Player-9999-10000001"
    local g2 = "Player-9999-10000002"
    local g3 = "Player-9999-10000003"
    local g4 = "Player-9999-10000004"

    local mockRun = {
        runId = "MOCK-TEST-RUN",
        instanceID = 189,
        instanceName = "Scarlet Monastery: Cathedral",
        timestamp = now,
        witnessGUID = giverGUID,
        mockGiverGUID = giverGUID,
        mockGiverGuild = giverGuild,
        memberGUIDs = { giverGUID, g1, g2, g3, g4 },
        addonUserGUIDs = { giverGUID, g1, g4 },
        memberGuilds = {
            [giverGUID] = giverGuild,
            [g1] = "Dawnbreakers",
            [g2] = giverGuild,
            [g3] = "Ironforge Brewmasters",
            [g4] = nil,
        },
        mockPriorRuns = {
            [g1] = 0,
            [g2] = 1,
            [g3] = 4,
            [g4] = 1,
        },
        isGuildRun = false,
    }

    local mockSnapshots = {
        [giverGUID] = { guid = giverGUID, name = myName or "You", class = myClass or "WARRIOR", guild = giverGuild },
        [g1] = { guid = g1, name = "Lyraeth", class = "PRIEST", guild = "Dawnbreakers" },
        [g2] = { guid = g2, name = "Bramwell", class = "PALADIN", guild = giverGuild },
        [g3] = { guid = g3, name = "Kragor", class = "WARRIOR", guild = "Ironforge Brewmasters" },
        [g4] = { guid = g4, name = "Vexia", class = "MAGE", guild = nil },
    }

    self:ShowCommendationPopup(mockRun, mockSnapshots, true)
end

-- ============================================================================
-- Main Reputation Ledger Window (/gs) — Native Blizzard FrameXML Chrome
-- ============================================================================
local function SelectMainTab(tabIndex)
    if not mainFrame then
        return
    end
    mainFrame.activeTab = tabIndex
    for idx, tab in ipairs(mainFrame.tabs) do
        local isSelected = (idx == tabIndex)
        if PanelTemplates_SelectTab and (tab.Left or tab.LeftActive) then
            if isSelected then
                pcall(PanelTemplates_SelectTab, tab)
            else
                pcall(PanelTemplates_DeselectTab, tab)
            end
        else
            tab:SetAlpha(isSelected and 1.0 or 0.65)
        end
    end
    for idx, panel in ipairs(mainFrame.panels) do
        if idx == tabIndex then
            panel:Show()
        else
            panel:Hide()
        end
    end
    UI:RefreshMainWindow()
end

local function CreateScrollList(parent, width, height)
    local scroll = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
    scroll:SetSize(width, height)
    scroll:SetPoint("TOPLEFT", 6, -6)

    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(width - 24, height)
    scroll:SetScrollChild(content)
    scroll.content = content
    scroll.rows = {}
    if GS.Skin then
        GS.Skin:SkinScrollFrame(scroll)
    end
    return scroll
end

local function CreateMainFrame()
    if mainFrame then
        return mainFrame
    end

    local f = CreateNativeWindow("GoodStandingMainFrame", 540, 420, "GoodStanding — Reputation Ledger")
    f:SetFrameStrata("MEDIUM")
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SaveFramePos(self, "mainPos")
    end)
    f:Hide()
    RestoreFramePos(f, "mainPos", "CENTER", 0, 0)

    if UISpecialFrames then
        tbl_insert(UISpecialFrames, "GoodStandingMainFrame")
    end

    local content = f.ContentFrame
    local activeMode = GS.Skin and GS.Skin:GetActiveMode() or "BLIZZARD"

    -- 3 Bottom Tabs (DaylightUI buttons or native PanelTabButtonTemplate)
    local tabNames = { "My Standing", "Recent Runs", "Top Commended" }
    f.tabs = {}
    f.panels = {}
    for idx, labelText in ipairs(tabNames) do
        local tab
        if activeMode == "DAYLIGHT" then
            tab = GS.Skin:CreateButton(f, labelText, 118, 24)
            if idx == 1 then
                tab:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 10, -2)
            else
                tab:SetPoint("LEFT", f.tabs[idx - 1], "RIGHT", 6, 0)
            end
        else
            local okTab, nativeTab = pcall(CreateFrame, "Button", nil, f, "PanelTabButtonTemplate")
            if okTab and nativeTab then
                tab = nativeTab
                tab:SetText(labelText)
                if PanelTemplates_TabResize then
                    pcall(PanelTemplates_TabResize, tab, 8)
                else
                    local fs = tab.GetFontString and tab:GetFontString()
                    local tw = fs and fs:GetStringWidth() or 80
                    tab:SetSize(math_max(110, tw + 30), 28)
                end
            else
                tab = GS.Skin:CreateButton(f, labelText, 118, 24)
            end
            if idx == 1 then
                tab:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 10, 0)
            else
                tab:SetPoint("LEFT", f.tabs[idx - 1], "RIGHT", 4, 0)
            end
        end
        tab:SetScript("OnClick", function() SelectMainTab(idx) end)
        f.tabs[idx] = tab

        local panel = CreateFrame("Frame", nil, content)
        panel:SetAllPoints(content)
        f.panels[idx] = panel
    end

    -- Panel 1: My Standing
    local p1 = f.panels[1]
    p1.summaryText = p1:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    p1.summaryText:SetPoint("TOPLEFT", 10, -8)
    p1.summaryText:SetPoint("RIGHT", -10, 0)
    p1.summaryText:SetJustifyH("LEFT")
    p1.summaryText:SetSpacing(5)

    p1.tagLines = {}
    for idx, tagKey in ipairs(GS.TAGS) do
        local row = CreateFrame("Frame", nil, p1)
        row:SetSize(496, 36)
        row:SetPoint("TOPLEFT", 10, -78 - (idx - 1) * 42)
        AttachRowStripe(row, idx)
        local left = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        left:SetPoint("LEFT", 10, 0)
        local right = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        right:SetPoint("RIGHT", -10, 0)
        p1.tagLines[tagKey] = { left = left, right = right }
    end

    p1.dbText = p1:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    p1.dbText:SetPoint("BOTTOMLEFT", 10, 6)

    -- Panel 2: Recent Runs
    f.panels[2].scroll = CreateScrollList(f.panels[2], 492, 332)

    -- Panel 3: Top Commended
    f.panels[3].scroll = CreateScrollList(f.panels[3], 492, 332)

    -- Footer Action Buttons (Native UIPanelButtonTemplate via Skin:CreateButton)
    local settingsBtn = GS.Skin:CreateButton(f, "Settings", 92, 22, function()
        if GS.Settings and GS.Settings.Open then
            GS.Settings:Open()
        end
    end)
    settingsBtn:SetPoint("BOTTOMLEFT", 10, 8)

    local cardBtn = GS.Skin:CreateButton(f, "Preview Card", 106, 22, function()
        if GS.CardToast then GS.CardToast:PreviewCard("") end
    end)
    cardBtn:SetPoint("LEFT", settingsBtn, "RIGHT", 6, 0)

    local testBtn = GS.Skin:CreateButton(f, "Test Run Popup", 116, 22, function()
        UI:ShowTestPopup()
    end)
    testBtn:SetPoint("LEFT", cardBtn, "RIGHT", 6, 0)

    local verText = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    verText:SetPoint("BOTTOMRIGHT", -12, 12)
    verText:SetText("v" .. GS.VERSION .. " | " .. (GS.GetFlavorLabel and GS.GetFlavorLabel() or "WoW"))

    mainFrame = f
    SelectMainTab(1)
    return f
end

function UI:RefreshMainWindow()
    if not mainFrame or not mainFrame:IsShown() then
        return
    end

    local tab = mainFrame.activeTab or 1
    if tab == 1 then
        local p1 = mainFrame.panels[1]
        local myGUID, myName, _, myClass, myGuild = GS.GetPlayerInfo()
        local _, _, _, hex = GS.GetClassColor(myClass)
        local stats = GS.Database:GetPlayerStats(myGUID)
        local guildStr = myGuild and ("<" .. myGuild .. ">") or "Unguilded"

        p1.summaryText:SetText(str_format(
            "|c%s%s|r |cffaaaaaa(%s)|r\nTotal Witnessed Runs: |cffffffff%d|r   |   Addon-Eligible Runs: |cff66ee88%d|r\nTotal Commendations Received: |cffffd100%d|r",
            hex,
            myName or "Player",
            guildStr,
            stats.totalRuns,
            stats.addonRuns,
            stats.totalCommendations
        ))

        for _, tagKey in ipairs(GS.TAGS) do
            local info = GS.TAG_INFO[tagKey]
            local line = p1.tagLines[tagKey]
            line.left:SetText(str_format("%s  |cff888888- %s|r", info.label, info.desc))
            line.left:SetTextColor(info.color[1], info.color[2], info.color[3])
            line.right:SetText(tostring(stats.tags[tagKey] or 0))
        end

        local runCount, _, commCount, _, pendingCount = GS.Database:GetSyncSummary()
        if pendingCount and pendingCount > 0 then
            p1.dbText:SetText(str_format("Synced Server Knowledge: %d runs, %d verified commendations (%d pending corroboration)", runCount, commCount, pendingCount))
        else
            p1.dbText:SetText(str_format("Synced Server Knowledge: %d deduplicated runs, %d commendations", runCount, commCount))
        end

    elseif tab == 2 then
        local scroll = mainFrame.panels[2].scroll
        local content = scroll.content
        for _, r in ipairs(scroll.rows) do
            r:Hide()
        end

        local runs = GS.Database:GetRecentRuns(40)
        if #runs == 0 then
            if not scroll.emptyText then
                scroll.emptyText = content:CreateFontString(nil, "OVERLAY", "GameFontDisable")
                scroll.emptyText:SetPoint("TOPLEFT", 12, -16)
            end
            scroll.emptyText:SetText("No dungeon runs logged yet. Complete a 5-man dungeon or receive P2P sync.")
            scroll.emptyText:Show()
            content:SetHeight(100)
            return
        elseif scroll.emptyText then
            scroll.emptyText:Hide()
        end

        for i, run in ipairs(runs) do
            local row = scroll.rows[i]
            if not row then
                row = CreateFrame("Frame", nil, content)
                row:SetSize(478, 38)
                AttachRowStripe(row, i)
                row.left = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                row.left:SetPoint("TOPLEFT", 8, -6)
                row.sub = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
                row.sub:SetPoint("BOTTOMLEFT", 8, 6)
                row.right = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                row.right:SetPoint("RIGHT", -8, 0)
                scroll.rows[i] = row
            end
            row:SetPoint("TOPLEFT", 2, -(i - 1) * 40)
            row.left:SetText(run.instanceName or ("Instance #" .. tostring(run.instanceID)))
            local runType = run.isGuildRun and "|cffff8866Guild Run|r" or "|cff66ee88Verified PUG|r"
            row.sub:SetText(str_format("%s  |  %d members  |  %s", runType, #(run.memberGUIDs or {}), GS.FormatRelativeTime(run.timestamp)))
            row.right:SetText(str_format("%d eligible voters", #(run.eligibleVoterGUIDs or {})))
            row:Show()
        end
        content:SetHeight(math_max(320, #runs * 40))

    elseif tab == 3 then
        local scroll = mainFrame.panels[3].scroll
        local content = scroll.content
        for _, r in ipairs(scroll.rows) do
            r:Hide()
        end

        local players = GS.Database:GetTopPlayers(50)
        if #players == 0 then
            if not scroll.emptyText then
                scroll.emptyText = content:CreateFontString(nil, "OVERLAY", "GameFontDisable")
                scroll.emptyText:SetPoint("TOPLEFT", 12, -16)
            end
            scroll.emptyText:SetText("No players recorded yet.")
            scroll.emptyText:Show()
            content:SetHeight(100)
            return
        elseif scroll.emptyText then
            scroll.emptyText:Hide()
        end

        for i, p in ipairs(players) do
            local row = scroll.rows[i]
            if not row then
                row = CreateFrame("Frame", nil, content)
                row:SetSize(478, 38)
                AttachRowStripe(row, i)
                row.left = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                row.left:SetPoint("TOPLEFT", 8, -6)
                row.sub = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
                row.sub:SetPoint("BOTTOMLEFT", 8, 6)
                row.right = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                row.right:SetPoint("RIGHT", -8, 0)
                scroll.rows[i] = row
            end
            row:SetPoint("TOPLEFT", 2, -(i - 1) * 40)
            local _, _, _, hex = GS.GetClassColor(p.class)
            local gStr = p.guild and (" <" .. p.guild .. ">") or ""
            row.left:SetText(str_format("#%d  |c%s%s|r|cff888888%s|r", i, hex, p.name, gStr))
            row.sub:SetText(str_format("%d Runs (%d with addon)", p.totalRuns, p.addonRuns))
            row.right:SetText(str_format("|cffffd100%d|r Commendations", p.totalCommendations))
            row:Show()
        end
        content:SetHeight(math_max(320, #players * 40))
    end
end

function UI:ResetPositions()
    if GoodStandingDB and GoodStandingDB.settings then
        GoodStandingDB.settings.popupPos = nil
        GoodStandingDB.settings.mainPos = nil
    end
    if popupFrame then
        RestoreFramePos(popupFrame, "popupPos", "TOP", 0, -90)
    end
    if mainFrame then
        RestoreFramePos(mainFrame, "mainPos", "CENTER", 0, 0)
    end
end

function UI:OpenTab(tabIndex)
    local f = CreateMainFrame()
    f:Show()
    SelectMainTab(tabIndex or 1)
end

function UI:ToggleMainWindow()
    local f = CreateMainFrame()
    if f:IsShown() then
        f:Hide()
    else
        f:Show()
        self:RefreshMainWindow()
    end
end

function UI:Init()
    -- Frames are lazily created on demand to keep login footprint minimal
end
