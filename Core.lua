-- Core.lua: Addon initialization, constants, utilities, SavedVariables setup, and slash commands.
local addonName, GS = ...

local type = type
local tostring = tostring
local tonumber = tonumber
local pcall = pcall
local math_floor = math.floor
local math_fmod = math.fmod
local str_byte = string.byte
local str_format = string.format
local str_gsub = string.gsub
local str_find = string.find
local str_sub = string.sub
local str_lower = string.lower
local str_match = string.match
local tbl_insert = table.insert

-- ============================================================================
-- Constants & Configuration
-- ============================================================================
GS.VERSION = "1.4.3"
GS.ADDON_PREFIX = "GOODSTANDING"
GS.ICON_PATH = "Interface\\AddOns\\GoodStanding\\Media\\icon.tga"
GS.PAIR_COOLDOWN_SECONDS = 1209600 -- 14 days global cooldown per (giver, receiver) pair
GS.PRUNE_AGE_SECONDS = 180 * 86400 -- 180 days retention
GS.MIN_RUN_SECONDS = 900 -- 15 minutes inside dungeon
GS.FREQUENT_TEAMMATE_LIMIT = 3 -- >= 3 prior shared runs blocks commendations
GS.MIN_DISTINCT_GUILDS = 3 -- Minimum distinct guilds required to unlock commendations
GS.MAX_SAME_GUILD_IN_PUG = 2 -- >= 3 players sharing same guild = guild run

-- Ordered list of positive-only commendation tags
GS.TAGS = { "SKILLED", "HELPFUL", "CHILL", "LEADER" }

GS.TAG_INFO = {
    SKILLED = {
        key = "SKILLED",
        short = "Skilled",
        label = "Smooth & Skilled",
        desc = "Clean execution, knows mechanics",
        color = { 0.30, 0.65, 1.00 },
        borderColor = { 0.28, 0.58, 0.96 },
        accentHex = "ff4da6ff",
        cardTexture = "Interface\\AddOns\\GoodStanding\\Media\\card_skilled.tga",
    },
    HELPFUL = {
        key = "HELPFUL",
        short = "Helpful",
        label = "Helpful & Patient",
        desc = "Explains fights, assists group",
        color = { 0.20, 1.00, 0.60 },
        borderColor = { 0.20, 0.80, 0.45 },
        accentHex = "ff33ff99",
        cardTexture = "Interface\\AddOns\\GoodStanding\\Media\\card_helpful.tga",
    },
    CHILL = {
        key = "CHILL",
        short = "Chill",
        label = "Chill & Friendly",
        desc = "Great attitude, relaxed vibe",
        color = { 1.00, 0.72, 0.30 },
        borderColor = { 0.22, 0.72, 0.68 },
        accentHex = "ffffb84d",
        cardTexture = "Interface\\AddOns\\GoodStanding\\Media\\card_chill.tga",
    },
    LEADER = {
        key = "LEADER",
        short = "Leader",
        label = "Great Leader",
        desc = "Good pacing, clear communication",
        color = { 0.80, 0.40, 1.00 },
        borderColor = { 0.68, 0.32, 0.92 },
        accentHex = "ffcc66ff",
        cardTexture = "Interface\\AddOns\\GoodStanding\\Media\\card_leader.tga",
    },
}

-- Fallback class colors for all 9 Classic / Forever classes
GS.CLASS_COLORS = {
    WARRIOR = { r = 0.78, g = 0.61, b = 0.43, hex = "ffc79c6e" },
    PALADIN = { r = 0.96, g = 0.55, b = 0.73, hex = "fff58cba" },
    HUNTER  = { r = 0.67, g = 0.83, b = 0.45, hex = "ffabd473" },
    ROGUE   = { r = 1.00, g = 0.96, b = 0.41, hex = "fffff569" },
    PRIEST  = { r = 1.00, g = 1.00, b = 1.00, hex = "ffffffff" },
    SHAMAN  = { r = 0.00, g = 0.44, b = 0.87, hex = "ff0070de" },
    MAGE    = { r = 0.25, g = 0.78, b = 0.92, hex = "ff3fc7eb" },
    WARLOCK     = { r = 0.53, g = 0.53, b = 0.93, hex = "ff8788ee" },
    DRUID       = { r = 1.00, g = 0.49, b = 0.04, hex = "ffff7d0a" },
    DEATHKNIGHT = { r = 0.77, g = 0.12, b = 0.23, hex = "ffc41e3a" },
    MONK        = { r = 0.00, g = 1.00, b = 0.60, hex = "ff00ff98" },
    DEMONHUNTER = { r = 0.64, g = 0.19, b = 0.79, hex = "ffa330c9" },
    EVOKER      = { r = 0.20, g = 0.58, b = 0.50, hex = "ff33937f" },
}

-- Fallback class icon texture coordinates (Interface\GLUES\CHARACTERCREATE\UI-CHARACTERCREATE-CLASSES)
GS.CLASS_ICON_COORDS = {
    WARRIOR     = { 0.00, 0.25, 0.00, 0.25 },
    MAGE        = { 0.25, 0.50, 0.00, 0.25 },
    ROGUE       = { 0.50, 0.75, 0.00, 0.25 },
    DRUID       = { 0.75, 1.00, 0.00, 0.25 },
    HUNTER      = { 0.00, 0.25, 0.25, 0.50 },
    SHAMAN      = { 0.25, 0.50, 0.25, 0.50 },
    PRIEST      = { 0.50, 0.75, 0.25, 0.50 },
    WARLOCK     = { 0.75, 1.00, 0.25, 0.50 },
    PALADIN     = { 0.00, 0.25, 0.50, 0.75 },
    DEATHKNIGHT = { 0.25, 0.50, 0.50, 0.75 },
    MONK        = { 0.50, 0.75, 0.50, 0.75 },
    DEMONHUNTER = { 0.75, 1.00, 0.50, 0.75 },
    EVOKER      = { 0.00, 0.25, 0.75, 1.00 },
}

-- ============================================================================
-- Utility Helpers
-- ============================================================================
function GS.IsSecret(val)
    return issecretvalue and issecretvalue(val) or false
end

function GS.GetFlavorLabel()
    if not GetBuildInfo then
        return "WoW"
    end
    local version, _, _, tocVersion = GetBuildInfo()
    tocVersion = tonumber(tocVersion) or 0
    if tocVersion == 16001 or (type(version) == "string" and string.match(version, "^1%.60")) then
        return "WoW: Forever"
    elseif tocVersion >= 100000 then
        return "Retail"
    end
    return "WoW (" .. tostring(version or "?") .. ")"
end

function GS.GetClassColor(classFile)
    local key = classFile and string.upper(classFile) or "WARRIOR"
    if RAID_CLASS_COLORS and RAID_CLASS_COLORS[key] then
        local c = RAID_CLASS_COLORS[key]
        local hex = c.colorStr or string.format("ff%02x%02x%02x", math.floor(c.r * 255 + 0.5), math.floor(c.g * 255 + 0.5), math.floor(c.b * 255 + 0.5))
        return c.r, c.g, c.b, hex
    end
    local fb = GS.CLASS_COLORS[key] or GS.CLASS_COLORS.WARRIOR
    return fb.r, fb.g, fb.b, fb.hex
end

function GS.GetClassIconCoords(classFile)
    local key = classFile and string.upper(classFile) or "WARRIOR"
    if CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[key] then
        local c = CLASS_ICON_TCOORDS[key]
        return c[1], c[2], c[3], c[4]
    end
    local fb = GS.CLASS_ICON_COORDS[key] or GS.CLASS_ICON_COORDS.WARRIOR
    return fb[1], fb[2], fb[3], fb[4]
end

function GS.SetClassIcon(texture, classFile)
    if not texture then
        return
    end
    local key = classFile and string.upper(classFile) or "WARRIOR"
    if CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[key] then
        local c = CLASS_ICON_TCOORDS[key]
        texture:SetTexture("Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES")
        texture:SetTexCoord(c[1], c[2], c[3], c[4])
        return
    end
    if texture.SetAtlas and (key == "DEMONHUNTER" or key == "EVOKER") then
        local ok = pcall(texture.SetAtlas, texture, "classicon-" .. string.lower(key))
        if ok then
            texture:SetTexCoord(0, 1, 0, 1)
            return
        end
    end
    local l, r, t, b = GS.GetClassIconCoords(key)
    texture:SetTexture("Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES")
    texture:SetTexCoord(l, r, t, b)
end

function GS.GetTimestamp()
    if GetServerTime then
        return GetServerTime()
    end
    return time()
end

function GS.NormalizeGuild(guild)
    if type(guild) ~= "string" then
        return nil
    end
    local trimmed = string.gsub(guild, "^%s*(.-)%s*$", "%1")
    if trimmed == "" then
        return nil
    end
    return trimmed
end

function GS.Print(msg)
    local text = "|cffffd100[GoodStanding]|r " .. tostring(msg or "")
    if DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage(text)
    else
        print(text)
    end
end

-- Deterministic 32-bit hex hash using pure Lua 5.1 arithmetic (no bitwise operators)
function GS.HashString(str)
    local s = tostring(str or "")
    local h1 = 5381
    local h2 = 2166136261
    local mod32 = 4294967296
    for i = 1, #s do
        local b = str_byte(s, i)
        h1 = math_fmod(h1 * 33 + b, mod32)
        h2 = math_fmod(h2 * 16777619 + b * 131 + i, mod32)
    end
    local combined = math_fmod(h1 * 65536 + math_floor(h2 / 65536), mod32)
    return str_format("%08x", combined)
end

-- Percent-escaping for wire protocol delimiters: %, |, ,, ;, :
function GS.EscapeField(str)
    if str == nil then
        return ""
    end
    local s = tostring(str)
    s = string.gsub(s, "%%", "%%25")
    s = string.gsub(s, "|", "%%7C")
    s = string.gsub(s, ",", "%%2C")
    s = string.gsub(s, ";", "%%3B")
    s = string.gsub(s, ":", "%%3A")
    s = string.gsub(s, "\r", "")
    s = string.gsub(s, "\n", " ")
    return s
end

function GS.UnescapeField(str)
    if str == nil or str == "" then
        return ""
    end
    local s = tostring(str)
    s = string.gsub(s, "%%3A", ":")
    s = string.gsub(s, "%%3B", ";")
    s = string.gsub(s, "%%2C", ",")
    s = string.gsub(s, "%%7C", "|")
    s = string.gsub(s, "%%25", "%%")
    return s
end

function GS.SplitString(str, sep)
    local result = {}
    if not str or str == "" then
        return result
    end
    local pos = 1
    while pos <= #str do
        local nextSep = str_find(str, sep, pos, true)
        if nextSep then
            tbl_insert(result, str_sub(str, pos, nextSep - 1))
            pos = nextSep + 1
            if pos > #str then
                tbl_insert(result, "")
                break
            end
        else
            tbl_insert(result, str_sub(str, pos))
            break
        end
    end
    return result
end

-- Backdrop helper compatible with Forever 1.60.1 modern engine fork
function GS.CreateBackdropFrame(frameType, name, parent)
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    return CreateFrame(frameType or "Frame", name, parent or UIParent, template)
end

-- Safe mouseover check compatible with Forever 1.60.1 (global MouseIsOver is deprecated/removed)
function GS.IsMouseOver(frame)
    if not frame or type(frame.IsMouseOver) ~= "function" then
        return false
    end
    local ok, over = pcall(frame.IsMouseOver, frame)
    if not ok then
        return false
    end
    if GS.IsSecret(over) then
        return false
    end
    return over == true
end

function GS.GetPlayerInfo()
    local rawGuid = UnitGUID("player")
    local guid = not GS.IsSecret(rawGuid) and rawGuid or nil
    local rawName, rawRealm = UnitName("player")
    local name = not GS.IsSecret(rawName) and rawName or nil
    local realm = not GS.IsSecret(rawRealm) and rawRealm or ""
    if realm == "" then
        local rawFallbackRealm = GetRealmName and GetRealmName() or ""
        realm = not GS.IsSecret(rawFallbackRealm) and rawFallbackRealm or ""
    end
    local _, rawClassFile = UnitClass("player")
    local classFile = not GS.IsSecret(rawClassFile) and rawClassFile or nil
    local rawGuild = GetGuildInfo("player")
    local guild = not GS.IsSecret(rawGuild) and GS.NormalizeGuild(rawGuild) or nil
    return guid, name, realm, classFile, guild
end

function GS.FormatRelativeTime(ts)
    local diff = GS.GetTimestamp() - (ts or 0)
    if diff < 60 then
        return "just now"
    elseif diff < 3600 then
        return math.floor(diff / 60) .. "m ago"
    elseif diff < 86400 then
        return math.floor(diff / 3600) .. "h ago"
    else
        return math.floor(diff / 86400) .. "d ago"
    end
end

-- ============================================================================
-- SavedVariables Initialization & Slash Commands
-- ============================================================================
local function InitializeDB()
    if type(GoodStandingDB) ~= "table" then
        GoodStandingDB = {}
    end
    GoodStandingDB.schemaVersion = GoodStandingDB.schemaVersion or 1
    if type(GoodStandingDB.runs) ~= "table" then
        GoodStandingDB.runs = {}
    end
    if type(GoodStandingDB.commendations) ~= "table" then
        GoodStandingDB.commendations = {}
    end
    if type(GoodStandingDB.pendingCommendations) ~= "table" then
        GoodStandingDB.pendingCommendations = {}
    end
    if type(GoodStandingDB.players) ~= "table" then
        GoodStandingDB.players = {}
    end
    if type(GoodStandingDB.settings) ~= "table" then
        GoodStandingDB.settings = {}
    end
    local s = GoodStandingDB.settings
    if s.showCardToast == nil then s.showCardToast = true end
    if s.playSound == nil then s.playSound = true end
    if type(s.cardDuration) ~= "number" or s.cardDuration < 1 or s.cardDuration > 15 then
        s.cardDuration = 3
    end
    if type(s.skinMode) ~= "string" then s.skinMode = "AUTO" end
    if type(s.minimap) ~= "table" then s.minimap = {} end
    if s.minimap.hide == nil then s.minimap.hide = false end
    if s.minimap.minimapPos == nil then s.minimap.minimapPos = 220 end
end

local function HandleSlashCommand(msg)
    local raw = str_gsub(msg or "", "^%s*(.-)%s*$", "%1")
    local cmd, arg = str_match(str_lower(raw), "^(%S+)%s*(.*)$")
    cmd = cmd or ""
    arg = arg or ""

    if cmd == "" then
        if GS.UI and GS.UI.ToggleMainWindow then
            GS.UI:ToggleMainWindow()
        end
    elseif cmd == "settings" or cmd == "config" or cmd == "options" then
        if GS.Settings and GS.Settings.Open then
            GS.Settings:Open()
        end
    elseif cmd == "test" then
        if GS.UI and GS.UI.ShowTestPopup then
            GS.UI:ShowTestPopup()
        end
    elseif cmd == "card" then
        if GS.CardToast and GS.CardToast.PreviewCard then
            GS.CardToast:PreviewCard(arg)
        end
    elseif cmd == "duration" then
        local secs = tonumber(arg)
        if secs and secs >= 1 and secs <= 15 then
            secs = math.floor(secs + 0.5)
            GoodStandingDB.settings.cardDuration = secs
            GS.Print(string.format("Card display duration set to %d seconds.", secs))
            if GS.UI and GS.UI.RefreshMainWindow then
                GS.UI:RefreshMainWindow()
            end
        else
            local cur = GoodStandingDB and GoodStandingDB.settings and GoodStandingDB.settings.cardDuration or 3
            GS.Print(string.format("Current card duration: %ds. Usage: /gs duration <1-15>", cur))
        end
    elseif cmd == "minimap" then
        if GS.Minimap and GS.Minimap.Toggle then
            GS.Minimap:Toggle()
        end
    elseif cmd == "prune" then
        if GS.Database and GS.Database.PruneOldRecords then
            local prunedRuns, prunedCommends = GS.Database:PruneOldRecords(GS.PRUNE_AGE_SECONDS)
            GS.Print(string.format("Pruned %d runs and %d commendations older than 180 days.", prunedRuns, prunedCommends))
            if GS.UI and GS.UI.RefreshMainWindow then
                GS.UI:RefreshMainWindow()
            end
        end
    elseif cmd == "rate" then
        if GS.Tracker and GS.Tracker.ReopenLastRunPopup then
            GS.Tracker:ReopenLastRunPopup()
        else
            GS.Print("No recent qualifying dungeon run found.")
        end
    else
        GS.Print("Commands:")
        GS.Print("  /gs - Toggle GoodStanding Ledger window")
        GS.Print("  /gs settings - Open GoodStanding Settings & Previews")
        GS.Print("  /gs test - Preview End-of-Run Commendation Popup")
        GS.Print("  /gs card [skilled|helpful|chill|leader|all] - Preview 3D Commendation Card Toast")
        GS.Print("  /gs duration <1-15> - Set card auto-hide duration in seconds (default 3)")
        GS.Print("  /gs minimap - Toggle minimap icon")
        GS.Print("  /gs rate - Reopen commendation popup for your latest qualifying run")
        GS.Print("  /gs prune - Remove records older than 180 days")
    end
end

SLASH_GOODSTANDING1 = "/gs"
SLASH_GOODSTANDING2 = "/goodstanding"
SlashCmdList["GOODSTANDING"] = HandleSlashCommand

-- ============================================================================
-- Addon Lifecycle Event Frame
-- ============================================================================
local initFrame = CreateFrame("Frame")
initFrame:RegisterEvent("ADDON_LOADED")
initFrame:RegisterEvent("PLAYER_LOGIN")

initFrame:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" and arg1 == addonName then
        InitializeDB()
    elseif event == "PLAYER_LOGIN" then
        InitializeDB()
        local guid, name, realm, classFile, guild = GS.GetPlayerInfo()
        if GS.Skin and GS.Skin.Init then
            GS.Skin:Init()
        end
        if GS.Database then
            if guid and name then
                GS.Database:CachePlayer(guid, name, realm, classFile, guild, GS.GetTimestamp())
            end
            GS.Database:SanitizeAndDeduplicate()
        end
        if GS.Sync and GS.Sync.Init then
            GS.Sync:Init()
        end
        if GS.Tracker and GS.Tracker.Init then
            GS.Tracker:Init()
        end
        if GS.Tooltip and GS.Tooltip.Init then
            GS.Tooltip:Init()
        end
        if GS.CardToast and GS.CardToast.Init then
            GS.CardToast:Init()
        end
        if GS.UI and GS.UI.Init then
            GS.UI:Init()
        end
        if GS.Settings and GS.Settings.Init then
            GS.Settings:Init()
        end
        if GS.Minimap and GS.Minimap.Init then
            GS.Minimap:Init()
        end

        GS.Print(string.format("v%s loaded (%s). Click the minimap shield or type /gs.", GS.VERSION, GS.GetFlavorLabel()))
        self:UnregisterEvent("ADDON_LOADED")
        self:UnregisterEvent("PLAYER_LOGIN")
    end
end)
