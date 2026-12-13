-- Tooltip.lua: Retail & Forever TooltipDataProcessor / OnTooltipSetUnit hook and dual-run formatting.
local _, GS = ...

local ipairs = ipairs
local type = type
local str_format = string.format
local str_sub = string.sub
local tbl_insert = table.insert
local tbl_sort = table.sort
local tbl_concat = table.concat

local Tooltip = {}
GS.Tooltip = Tooltip

local lineAddedForTooltip = setmetatable({}, { __mode = "k" })

local function Pluralize(count, singular, plural)
    if count == 1 then
        return singular
    end
    return plural
end

function Tooltip:FormatStatsLine(stats)
    if not stats or stats.totalRuns == 0 then
        return "GoodStanding: No runs logged yet", 0.65, 0.65, 0.65
    end

    local runWord = Pluralize(stats.totalRuns, "Run", "Runs")
    local base = str_format("GoodStanding: %d %s (%d with addon)", stats.totalRuns, runWord, stats.addonRuns)

    if stats.addonRuns == 0 then
        return base .. " | No eligible voters yet", 0.80, 0.80, 0.80
    end

    if stats.totalCommendations == 0 then
        return base .. " | 0 Commendations", 0.90, 0.90, 0.90
    end

    local tagCounts = {}
    for _, tagKey in ipairs(GS.TAGS) do
        local count = stats.tags and stats.tags[tagKey] or 0
        if count > 0 then
            tbl_insert(tagCounts, {
                key = tagKey,
                short = GS.TAG_INFO[tagKey].short,
                count = count,
            })
        end
    end

    tbl_sort(tagCounts, function(a, b)
        if a.count ~= b.count then
            return a.count > b.count
        end
        return a.short < b.short
    end)

    local parts = {}
    for _, item in ipairs(tagCounts) do
        tbl_insert(parts, str_format("%d %s", item.count, item.short))
    end

    local commWord = Pluralize(stats.totalCommendations, "Commendation", "Commendations")
    local line = str_format("%s | %d %s (%s)", base, stats.totalCommendations, commWord, tbl_concat(parts, ", "))
    return line, 0.35, 0.95, 0.55
end

local function OnTooltipUnit(tooltip, data, isLegacyHook)
    if not tooltip or (tooltip.IsForbidden and tooltip:IsForbidden()) or tooltip ~= GameTooltip then
        return
    end
    if lineAddedForTooltip[tooltip] then
        return
    end

    local _, unit = tooltip:GetUnit()
    if GS.IsSecret and GS.IsSecret(unit) then
        return
    end
    local guid = nil

    if unit and UnitExists(unit) then
        local isPl = UnitIsPlayer(unit)
        if (GS.IsSecret and GS.IsSecret(isPl)) or not isPl then
            return
        end
        guid = UnitGUID(unit)
        if GS.IsSecret and GS.IsSecret(guid) then
            return
        end
        if guid and str_sub(guid, 1, 7) == "Player-" then
            local rawName, rawRealm = UnitName(unit)
            local name = not (GS.IsSecret and GS.IsSecret(rawName)) and rawName or nil
            local realm = not (GS.IsSecret and GS.IsSecret(rawRealm)) and rawRealm or nil
            local _, rawClassFile = UnitClass(unit)
            local classFile = not (GS.IsSecret and GS.IsSecret(rawClassFile)) and rawClassFile or nil
            local rawGuild = GetGuildInfo(unit)
            local guild = (not (GS.IsSecret and GS.IsSecret(rawGuild))) and GS.NormalizeGuild(rawGuild) or nil
            GS.Database:CachePlayer(guid, name, realm, classFile, guild, GS.GetTimestamp())
        end
    elseif data and not (GS.IsSecret and GS.IsSecret(data.guid)) and type(data.guid) == "string" and string.sub(data.guid, 1, 7) == "Player-" then
        guid = data.guid
    else
        return
    end

    if not guid or string.sub(guid, 1, 7) ~= "Player-" then
        return
    end

    lineAddedForTooltip[tooltip] = true
    local stats = GS.Database:GetPlayerStats(guid)
    local line, r, g, b = Tooltip:FormatStatsLine(stats)
    tooltip:AddLine(line, r, g, b, true)
    if isLegacyHook then
        tooltip:Show()
    end
end

function Tooltip:Init()
    if GameTooltip and GameTooltip.HookScript then
        GameTooltip:HookScript("OnTooltipCleared", function(tip)
            lineAddedForTooltip[tip] = nil
        end)
    end

    -- Feature-detect modern Retail / Forever 1.60.1 TooltipDataProcessor first, fall back to OnTooltipSetUnit
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Unit then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tip, data)
            OnTooltipUnit(tip, data, false)
        end)
    elseif GameTooltip and GameTooltip.HookScript then
        GameTooltip:HookScript("OnTooltipSetUnit", function(tip)
            OnTooltipUnit(tip, nil, true)
        end)
    end
end
