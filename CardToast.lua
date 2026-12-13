-- CardToast.lua: Collectible-style Commendation Card Toast (260x410, custom TGA artwork).
local _, GS = ...

local tonumber = tonumber
local tostring = tostring
local type = type
local pcall = pcall
local math_floor = math.floor
local math_random = math.random
local str_format = string.format
local str_upper = string.upper
local str_lower = string.lower
local str_gsub = string.gsub

local CardToast = {}
GS.CardToast = CardToast

local CARD_WIDTH = 260
local CARD_HEIGHT = 410
local DEFAULT_HOLD_SECONDS = 3.0
local FADE_OUT_SECONDS = 0.45

local function GetHoldSeconds()
    local d = GoodStandingDB and GoodStandingDB.settings and tonumber(GoodStandingDB.settings.cardDuration)
    if d and d >= 1 and d <= 15 then
        return d
    end
    return DEFAULT_HOLD_SECONDS
end

local function SafeIsMouseOver(frame)
    if GS.IsMouseOver then
        return GS.IsMouseOver(frame)
    end
    if frame and type(frame.IsMouseOver) == "function" then
        local ok, over = pcall(frame.IsMouseOver, frame)
        return ok and over == true
    end
    return false
end

local DEFAULT_TAG_ORDER = { "SKILLED", "HELPFUL", "CHILL", "LEADER" }
local DEFAULT_CARD_STYLES = {
    SKILLED = {
        title = "SMOOTH & SKILLED",
        accentHex = "ff4da6ff",
        color = { 0.30, 0.65, 1.00 },
        texture = "Interface\\AddOns\\GoodStanding\\Media\\card_skilled.tga",
    },
    HELPFUL = {
        title = "HELPFUL & PATIENT",
        accentHex = "ff33ff99",
        color = { 0.20, 1.00, 0.60 },
        texture = "Interface\\AddOns\\GoodStanding\\Media\\card_helpful.tga",
    },
    CHILL = {
        title = "CHILL & FRIENDLY",
        accentHex = "ffffb84d",
        color = { 1.00, 0.72, 0.30 },
        texture = "Interface\\AddOns\\GoodStanding\\Media\\card_chill.tga",
    },
    LEADER = {
        title = "GREAT LEADER",
        accentHex = "ffcc66ff",
        color = { 0.80, 0.40, 1.00 },
        texture = "Interface\\AddOns\\GoodStanding\\Media\\card_leader.tga",
    },
}

local toastQueue = { head = 1, tail = 0 }
local cardFrame = nil
local isCardActive = false
local isHovered = false
local phase = "IDLE" -- "HOLD", "FADEOUT", "IDLE"
local phaseElapsed = 0
local lastAlpha = -1

local function PushToast(item)
    local tail = toastQueue.tail + 1
    toastQueue.tail = tail
    toastQueue[tail] = item
end

local function PopToast()
    local head = toastQueue.head
    if head > toastQueue.tail then
        return nil
    end
    local item = toastQueue[head]
    toastQueue[head] = nil
    if head == toastQueue.tail then
        toastQueue.head = 1
        toastQueue.tail = 0
    else
        toastQueue.head = head + 1
    end
    return item
end

local function GetCardStyle(tagKey)
    local key = tagKey and str_upper(tagKey) or "SKILLED"
    local base = DEFAULT_CARD_STYLES[key] or DEFAULT_CARD_STYLES.SKILLED
    local coreInfo = GS.TAG_INFO and GS.TAG_INFO[key]
    if coreInfo then
        return {
            title = str_upper(coreInfo.label or base.title),
            accentHex = coreInfo.accentHex or base.accentHex,
            color = coreInfo.color or base.color,
            texture = coreInfo.cardTexture or base.texture,
        }
    end
    return base
end

local function SaveCardPos(frame)
    if not GoodStandingDB or not GoodStandingDB.settings then
        return
    end
    local point, _, relPoint, x, y = frame:GetPoint(1)
    if point then
        GoodStandingDB.settings.cardPos = { point = point, relPoint = relPoint, x = x, y = y }
    end
end

local function RestoreCardPos(frame)
    local pos = GoodStandingDB and GoodStandingDB.settings and GoodStandingDB.settings.cardPos
    frame:ClearAllPoints()
    if pos and pos.point then
        frame:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x or 0, pos.y or 0)
    else
        frame:SetPoint("TOP", UIParent, "TOP", 0, -140)
    end
end

local function PlayCelebrationSound()
    if GoodStandingDB and GoodStandingDB.settings and GoodStandingDB.settings.playSound == false then
        return
    end
    local soundId = (SOUNDKIT and (SOUNDKIT.UI_LEGENDARY_LOOT_TOAST or SOUNDKIT.UI_EPICLOOT_TOAST)) or 8959
    pcall(PlaySound, soundId, "Master")
end

local function AdvanceQueue()
    isCardActive = false
    phase = "IDLE"
    phaseElapsed = 0
    if toastQueue.head <= toastQueue.tail then
        if C_Timer and C_Timer.After then
            C_Timer.After(0.25, function()
                if not isCardActive and toastQueue.head <= toastQueue.tail then
                    local nextItem = PopToast()
                    if nextItem then
                        CardToast:DisplayCard(nextItem)
                    end
                end
            end)
        else
            local nextItem = PopToast()
            if nextItem then
                CardToast:DisplayCard(nextItem)
            end
        end
    end
end

local function CreateCardFrame()
    if cardFrame then
        return cardFrame
    end

    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local f = CreateFrame("Frame", nil, UIParent, template)
    f:SetSize(CARD_WIDTH, CARD_HEIGHT)
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SaveCardPos(self)
    end)
    RestoreCardPos(f)
    f:SetAlpha(1.0)
    f:Hide()

    -- Programmatic fallback backdrop (used only if custom .tga fails to load)
    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true,
            tileSize = 16,
            edgeSize = 14,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        f:SetBackdropColor(0.05, 0.05, 0.08, 0.0)
        f:SetBackdropBorderColor(0.85, 0.70, 0.25, 0.0)
    end

    -- ========================================================================
    -- Layer 1: Custom .tga Card Artwork
    -- ========================================================================
    local cardArt = f:CreateTexture(nil, "ARTWORK")
    cardArt:SetAllPoints(f)
    f.cardArt = cardArt

    -- ========================================================================
    -- Layer 2: Plaque Text, Total Counter & Close Button (OVERLAY)
    -- ========================================================================
    local textOverlay = CreateFrame("Frame", nil, f)
    textOverlay:SetAllPoints(f)
    textOverlay:SetFrameLevel(f:GetFrameLevel() + 2)
    f.textOverlay = textOverlay

    -- Dark Plaque Line 1: Player Name & Class Color
    local playerNameText = textOverlay:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    local nameFontPath = select(1, playerNameText:GetFont())
    if nameFontPath then
        playerNameText:SetFont(nameFontPath, 13)
    end
    playerNameText:SetPoint("CENTER", f, "BOTTOM", 0, 138)
    playerNameText:SetWidth(160)
    playerNameText:SetJustifyH("CENTER")
    playerNameText:SetShadowOffset(1, -1)
    playerNameText:SetShadowColor(0, 0, 0, 1)
    f.playerNameText = playerNameText

    -- Dark Plaque Line 2: "<player>\ncommended you"
    local vouchText = textOverlay:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    local vouchFontPath = select(1, vouchText:GetFont())
    if vouchFontPath then
        vouchText:SetFont(vouchFontPath, 10)
    end
    vouchText:SetPoint("CENTER", f, "BOTTOM", 0, 114)
    vouchText:SetWidth(148)
    vouchText:SetWordWrap(true)
    vouchText:SetJustifyH("CENTER")
    vouchText:SetShadowOffset(1, -1)
    vouchText:SetShadowColor(0, 0, 0, 1)
    f.vouchText = vouchText

    -- Bottom Gold Ribbon Counter: sits right after "Total Commendations:"
    local countText = textOverlay:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    local countFontPath = select(1, countText:GetFont())
    if countFontPath then
        countText:SetFont(countFontPath, 12)
    end
    countText:SetPoint("LEFT", f, "BOTTOM", 57, 46)
    countText:SetWidth(36)
    countText:SetJustifyH("LEFT")
    countText:SetTextColor(0.12, 0.08, 0.04)
    countText:SetShadowOffset(0, 0)
    f.countText = countText

    -- Sleek 18x18 Close Button tucked into the top-right corner
    local closeBtn = CreateFrame("Button", nil, textOverlay)
    closeBtn:SetSize(18, 18)
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -14)

    local closeBg = closeBtn:CreateTexture(nil, "BACKGROUND")
    closeBg:SetAllPoints(closeBtn)
    closeBg:SetColorTexture(0.05, 0.05, 0.08, 0.65)

    local closeLbl = closeBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    closeLbl:SetPoint("CENTER", 0, 0)
    closeLbl:SetText("x")
    closeLbl:SetTextColor(0.85, 0.78, 0.60)
    closeBtn.label = closeLbl

    closeBtn:SetScript("OnEnter", function(self)
        closeBg:SetColorTexture(0.25, 0.12, 0.12, 0.85)
        self.label:SetTextColor(1.0, 0.92, 0.55)
    end)
    closeBtn:SetScript("OnLeave", function(self)
        closeBg:SetColorTexture(0.05, 0.05, 0.08, 0.65)
        self.label:SetTextColor(0.85, 0.78, 0.60)
    end)
    closeBtn:SetScript("OnClick", function()
        f:Hide()
        AdvanceQueue()
    end)
    f.closeBtn = closeBtn

    -- Mouseover pause + configurable auto-fade (default 3.0s hold, 0.45s fade-out)
    f:SetScript("OnEnter", function(self)
        isHovered = true
        if phase == "FADEOUT" then
            phase = "HOLD"
            phaseElapsed = 0
        end
        if lastAlpha ~= 1.0 then
            lastAlpha = 1.0
            self:SetAlpha(1.0)
        end
    end)
    f:SetScript("OnLeave", function()
        isHovered = false
    end)

    f:SetScript("OnUpdate", function(self, dt)
        if not self:IsShown() then
            return
        end
        if isHovered or SafeIsMouseOver(self) then
            if lastAlpha ~= 1.0 then
                lastAlpha = 1.0
                self:SetAlpha(1.0)
            end
            return
        end

        phaseElapsed = phaseElapsed + dt
        if phase == "HOLD" then
            if lastAlpha ~= 1.0 then
                lastAlpha = 1.0
                self:SetAlpha(1.0)
            end
            if phaseElapsed >= GetHoldSeconds() then
                phase = "FADEOUT"
                phaseElapsed = 0
            end
        elseif phase == "FADEOUT" then
            local a = 1.0 - (phaseElapsed / FADE_OUT_SECONDS)
            if a <= 0 then
                lastAlpha = 0
                self:SetAlpha(0)
                self:Hide()
                AdvanceQueue()
            else
                lastAlpha = a
                self:SetAlpha(a)
            end
        end
    end)

    cardFrame = f
    return f
end

function CardToast:DisplayCard(data)
    local f = CreateCardFrame()
    isCardActive = true
    isHovered = false

    local style = GetCardStyle(data.tag)
    local myName = UnitName("player") or "Adventurer"
    local _, myClass = UnitClass("player")
    local classHex = "ffffffff"
    if GS.GetClassColor then
        local _, _, _, hex = GS.GetClassColor(myClass)
        classHex = hex
    elseif RAID_CLASS_COLORS and myClass and RAID_CLASS_COLORS[myClass] then
        local c = RAID_CLASS_COLORS[myClass]
        classHex = c.colorStr or str_format("ff%02x%02x%02x", math_floor(c.r * 255 + 0.5), math_floor(c.g * 255 + 0.5), math_floor(c.b * 255 + 0.5))
    end

    -- Apply custom .tga card artwork
    f.cardArt:SetTexture(style.texture)
    f.cardArt:Show()
    if f.SetBackdropColor then
        if style.texture then
            f:SetBackdropColor(0, 0, 0, 0)
            f:SetBackdropBorderColor(0, 0, 0, 0)
        else
            f:SetBackdropColor(0.04, 0.04, 0.07, 0.92)
            f:SetBackdropBorderColor(style.color[1], style.color[2], style.color[3], 0.95)
        end
    end

    -- Apply Card Texts inside the dark plaque & bottom gold ribbon
    f.playerNameText:SetText(str_format("|c%s%s|r", classHex, myName))

    local giver = data.giverName or "A teammate"
    f.vouchText:SetText(str_format("|cffe6d8b8%s\ncommended you|r", giver))

    local totalCount = tonumber(data.totalCommendations) or 1
    f.countText:SetText(tostring(totalCount))

    -- Show immediately at full alpha
    phase = "HOLD"
    phaseElapsed = 0
    lastAlpha = 1.0
    f:SetAlpha(1.0)
    f:Show()

    PlayCelebrationSound()
end

function CardToast:EnqueueCard(data)
    if isCardActive then
        PushToast(data)
    else
        self:DisplayCard(data)
    end
end

-- ============================================================================
-- Public Receive Hook & /gs card Previews
-- ============================================================================
function CardToast:OnCommendationReceived(record, fallbackGiverName, fallbackDungeonName)
    if not record then
        return
    end
    if GoodStandingDB and GoodStandingDB.settings and GoodStandingDB.settings.showCardToast == false then
        return
    end

    local disp = GS.Database and GS.Database:GetPlayerDisplay(record.giverGUID) or nil
    local giverName = (disp and disp.name ~= "Unknown" and disp.name) or fallbackGiverName or "A teammate"

    local dungeonName = fallbackDungeonName
    if record.runId and GoodStandingDB and GoodStandingDB.runs and GoodStandingDB.runs[record.runId] then
        dungeonName = GoodStandingDB.runs[record.runId].instanceName or dungeonName
    end

    local myStats = GS.Database and GS.Database:GetPlayerStats(UnitGUID("player")) or { totalCommendations = 1 }

    self:EnqueueCard({
        tag = record.tag,
        giverName = giverName,
        dungeonName = dungeonName,
        totalCommendations = math.max(1, myStats.totalCommendations or 1),
    })
end

function CardToast:PreviewCard(tagArg)
    local arg = str_lower(str_gsub(tagArg or "", "^%s*(.-)%s*$", "%1"))
    local myStats = GS.Database and GS.Database:GetPlayerStats(UnitGUID("player")) or { totalCommendations = 0 }
    local displayTotal = math.max(1, (myStats.totalCommendations or 0) + 1)

    local mockDetails = {
        SKILLED = { giver = "Lyraeth", dungeon = "Stratholme" },
        HELPFUL = { giver = "Bramwell", dungeon = "Blackrock Depths" },
        CHILL   = { giver = "Vexia", dungeon = "Scarlet Monastery" },
        LEADER  = { giver = "Kragor", dungeon = "Scholomance" },
    }

    local order = GS.TAGS or DEFAULT_TAG_ORDER

    if arg == "all" then
        for _, key in ipairs(order) do
            local m = mockDetails[key]
            self:EnqueueCard({
                tag = key,
                giverName = m.giver,
                dungeonName = m.dungeon,
                totalCommendations = displayTotal,
            })
        end
        GS.Print("Queued all 4 Commendation Card previews.")
        return
    end

    local chosen = str_upper(arg)
    if not DEFAULT_CARD_STYLES[chosen] then
        chosen = order[math_random(1, #order)]
    end

    local m = mockDetails[chosen]
    self:EnqueueCard({
        tag = chosen,
        giverName = m.giver,
        dungeonName = m.dungeon,
        totalCommendations = displayTotal,
    })
end

function CardToast:ResetPositions()
    if GoodStandingDB and GoodStandingDB.settings then
        GoodStandingDB.settings.cardPos = nil
    end
    if cardFrame then
        RestoreCardPos(cardFrame)
    end
end

function CardToast:Init()
    -- Frame is created lazily on first incoming commendation or /gs card preview
end
