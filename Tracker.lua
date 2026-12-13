-- Tracker.lua: Instance detection, PING/PONG presence, party/guild snapshots, BOSS_KILL/LFG/M+ eligibility.
local _, GS = ...

local pairs = pairs
local tonumber = tonumber
local tostring = tostring
local pcall = pcall

local Tracker = {}
GS.Tracker = Tracker

local activeRun = nil
local lastExitedRun = nil
local lastQualifyingRun = nil
local lastQualifyingSnapshots = nil

local pingTicker = nil
local checkTicker = nil

-- Known Classic / Forever 5-man final bosses (lowercase) for immediate end-of-run popup trigger
local FINAL_BOSSES = {
    ["taragaman the hungerer"] = false,
    ["bazzalan"] = true,
    ["jergosh the invoker"] = false,
    ["lord serpentis"] = false,
    ["mutanus the devourer"] = true,
    ["edwin vancleef"] = true,
    ["archmage arugal"] = true,
    ["akumai"] = true,
    ["aku'mai"] = true,
    ["charlga razorflank"] = true,
    ["mekgineer thermaplugg"] = true,
    ["amnennar the coldbringer"] = true,
    ["high inquisitor whitemane"] = true,
    ["herod"] = true,
    ["arcanist doan"] = true,
    ["houndmaster loksey"] = false,
    ["archaedas"] = true,
    ["chief ukorz sandscalp"] = true,
    ["princess theradras"] = true,
    ["shade of eranikus"] = true,
    ["emperor dagran thaurissan"] = true,
    ["overlord wyrmthalak"] = true,
    ["general drakkisath"] = true,
    ["king gordok"] = true,
    ["prince tortheldrin"] = true,
    ["alzzin the wildshaper"] = true,
    ["darkmaster gandling"] = true,
    ["baron rivendare"] = true,
    ["balnazzar"] = true,
    ["lord vyletongue"] = false,
    -- Forever custom / extended Classic 60 dungeons (safe fallback: leaving or /gs rate also triggers)
    ["highlord kruul"] = true,
}

local function StopTickers()
    if pingTicker and pingTicker.Cancel then
        pingTicker:Cancel()
    end
    pingTicker = nil
    if checkTicker and checkTicker.Cancel then
        checkTicker:Cancel()
    end
    checkTicker = nil
end

local function SnapshotUnit(unit, targetTable)
    if not UnitExists(unit) then
        return
    end
    local isPl = UnitIsPlayer(unit)
    if (GS.IsSecret and GS.IsSecret(isPl)) or not isPl then
        return
    end
    local guid = UnitGUID(unit)
    if (GS.IsSecret and GS.IsSecret(guid)) or not guid or string.sub(guid, 1, 7) ~= "Player-" then
        return
    end
    local rawName, rawRealm = UnitName(unit)
    local name = not (GS.IsSecret and GS.IsSecret(rawName)) and rawName or nil
    local realm = not (GS.IsSecret and GS.IsSecret(rawRealm)) and rawRealm or nil
    local _, rawClassFile = UnitClass(unit)
    local classFile = not (GS.IsSecret and GS.IsSecret(rawClassFile)) and rawClassFile or nil
    local rawGuild = GetGuildInfo(unit)
    local guild = (not (GS.IsSecret and GS.IsSecret(rawGuild))) and GS.NormalizeGuild(rawGuild) or nil

    local existing = targetTable[guid]
    if not existing then
        existing = { guid = guid }
        targetTable[guid] = existing
    end
    if name and name ~= "" and name ~= "Unknown" then
        existing.name = name
    end
    if realm and realm ~= "" then
        existing.realm = realm
    end
    if classFile and classFile ~= "" then
        existing.class = classFile
    end
    -- Preserve non-nil guild snapshot if unit temporarily out of range
    local connected = UnitIsConnected(unit)
    if guild then
        existing.guild = guild
    elseif existing.guild == nil and not (GS.IsSecret and GS.IsSecret(connected)) and connected then
        existing.guild = nil
    end

    GS.Database:CachePlayer(guid, existing.name, existing.realm, existing.class, existing.guild, GS.GetTimestamp())
end

function Tracker:SnapshotParty()
    if not activeRun then
        return
    end
    SnapshotUnit("player", activeRun.members)
    for i = 1, 4 do
        SnapshotUnit("party" .. i, activeRun.members)
    end
    local myGUID = UnitGUID("player")
    if myGUID then
        activeRun.addonUsers[myGUID] = true
    end
end

function Tracker:RecordAddonUser(guid)
    if activeRun and type(guid) == "string" and string.sub(guid, 1, 7) == "Player-" then
        activeRun.addonUsers[guid] = true
    end
end

function Tracker:BuildRunRecord(runState)
    local memberGUIDs = {}
    local memberGuilds = {}
    for guid, info in pairs(runState.members) do
        table.insert(memberGUIDs, guid)
        if info.guild then
            memberGuilds[guid] = info.guild
        end
    end
    if #memberGUIDs < 2 then
        return nil
    end
    table.sort(memberGUIDs)

    local addonUserGUIDs = {}
    for guid in pairs(runState.addonUsers) do
        if runState.members[guid] then
            table.insert(addonUserGUIDs, guid)
        end
    end
    table.sort(addonUserGUIDs)

    local now = GS.GetTimestamp()
    local qualifiedBy = runState.bossQualified and "BOSS_KILL" or "TIMER_15M"

    return {
        runId = runState.loggedRunId,
        instanceID = runState.instanceID,
        instanceName = runState.instanceName,
        timestamp = runState.enteredAt or now,
        witnessGUID = UnitGUID("player"),
        memberGUIDs = memberGUIDs,
        addonUserGUIDs = addonUserGUIDs,
        memberGuilds = memberGuilds,
        qualifiedBy = qualifiedBy,
    }
end

function Tracker:CommitActiveRun(broadcast)
    if not activeRun then
        return nil
    end
    self:SnapshotParty()

    local elapsed = GS.GetTimestamp() - (activeRun.enteredAt or GS.GetTimestamp())
    if not activeRun.bossQualified and elapsed < GS.MIN_RUN_SECONDS then
        return nil
    end

    local rawRecord = self:BuildRunRecord(activeRun)
    if not rawRecord then
        return nil
    end

    local stored = GS.Database:AddRun(rawRecord, false)
    if stored then
        activeRun.loggedRunId = stored.runId
        lastQualifyingRun = stored
        lastQualifyingSnapshots = activeRun.members
        if broadcast and GS.Sync and GS.Sync.BroadcastRun then
            GS.Sync:BroadcastRun(stored)
        end
    end
    return stored
end

function Tracker:TriggerPopupForActiveRun()
    if not activeRun or activeRun.popupShown then
        return
    end
    local stored = self:CommitActiveRun(true)
    if stored and GS.UI and GS.UI.ShowCommendationPopup then
        activeRun.popupShown = true
        GS.UI:ShowCommendationPopup(stored, activeRun.members, false)
    end
end

function Tracker:ReopenLastRunPopup()
    if activeRun and (activeRun.bossQualified or (GS.GetTimestamp() - activeRun.enteredAt >= GS.MIN_RUN_SECONDS)) then
        local stored = self:CommitActiveRun(false)
        if stored and GS.UI and GS.UI.ShowCommendationPopup then
            GS.UI:ShowCommendationPopup(stored, activeRun.members, false)
            return
        end
    end
    if lastQualifyingRun and GS.UI and GS.UI.ShowCommendationPopup then
        GS.UI:ShowCommendationPopup(lastQualifyingRun, lastQualifyingSnapshots or {}, false)
        return
    end
    GS.Print("No recent qualifying dungeon run available to commend.")
end

local function StartRunMonitoring()
    StopTickers()
    if not C_Timer or not C_Timer.NewTicker then
        return
    end

    -- Periodic snapshot & 15-minute qualification check
    checkTicker = C_Timer.NewTicker(30, function()
        if not activeRun then
            return
        end
        Tracker:SnapshotParty()
        local elapsed = GS.GetTimestamp() - (activeRun.enteredAt or GS.GetTimestamp())
        if not activeRun.timerQualified and elapsed >= GS.MIN_RUN_SECONDS then
            activeRun.timerQualified = true
            Tracker:CommitActiveRun(true)
        end
    end)

    -- Periodic silent PING in PARTY so we know which teammates have GoodStanding active
    pingTicker = C_Timer.NewTicker(45, function()
        if activeRun and GS.Sync and GS.Sync.SendDungeonPing then
            GS.Sync:SendDungeonPing(activeRun.instanceID)
        end
    end)

    C_Timer.After(2, function()
        if activeRun and GS.Sync and GS.Sync.SendDungeonPing then
            GS.Sync:SendDungeonPing(activeRun.instanceID)
        end
    end)
end

function Tracker:EvaluateInstanceState()
    local inInstance, instanceType = IsInInstance()
    if inInstance and instanceType == "party" then
        local rawName, _, _, _, _, _, _, instanceID = GetInstanceInfo()
        local name = not (GS.IsSecret and GS.IsSecret(rawName)) and rawName or nil
        if GS.IsSecret and GS.IsSecret(instanceID) then return end
        instanceID = tonumber(instanceID) or 0
        if instanceID <= 0 then
            return
        end

        local now = GS.GetTimestamp()
        -- Resume run if corpse-running back into the same dungeon within 30 minutes
        if not activeRun then
            if lastExitedRun and lastExitedRun.instanceID == instanceID and (now - (lastExitedRun.exitedAt or 0) <= 1800) then
                activeRun = lastExitedRun
                activeRun.exitedAt = nil
                lastExitedRun = nil
            else
                activeRun = {
                    instanceID = instanceID,
                    instanceName = name or ("Instance #" .. tostring(instanceID)),
                    enteredAt = now,
                    members = {},
                    addonUsers = {},
                    bossQualified = false,
                    timerQualified = false,
                    popupShown = false,
                    bossKills = 0,
                    loggedRunId = nil,
                }
            end
        elseif activeRun.instanceID ~= instanceID then
            -- Switched directly into a different dungeon
            self:TriggerPopupForActiveRun()
            activeRun = {
                instanceID = instanceID,
                instanceName = name or ("Instance #" .. tostring(instanceID)),
                enteredAt = now,
                members = {},
                addonUsers = {},
                bossQualified = false,
                timerQualified = false,
                popupShown = false,
                bossKills = 0,
                loggedRunId = nil,
            }
        end

        self:SnapshotParty()
        StartRunMonitoring()
    else
        -- Left dungeon instance
        if activeRun then
            StopTickers()
            local now = GS.GetTimestamp()
            local elapsed = now - (activeRun.enteredAt or now)
            if activeRun.bossQualified or elapsed >= GS.MIN_RUN_SECONDS then
                self:TriggerPopupForActiveRun()
            end
            activeRun.exitedAt = now
            lastExitedRun = activeRun
            activeRun = nil
        end
    end
end

function Tracker:OnBossDefeated(encounterName, forceFinal)
    if not activeRun then
        return
    end
    if GS.IsSecret and GS.IsSecret(encounterName) then
        encounterName = nil
    end
    activeRun.bossQualified = true
    activeRun.bossKills = (activeRun.bossKills or 0) + 1
    self:SnapshotParty()

    local stored = self:CommitActiveRun(true)
    if not stored then
        return
    end

    local lowerName = encounterName and string.lower(encounterName) or ""
    if forceFinal or FINAL_BOSSES[lowerName] == true then
        if C_Timer and C_Timer.After then
            C_Timer.After(1.5, function()
                if activeRun then
                    Tracker:TriggerPopupForActiveRun()
                end
            end)
        else
            self:TriggerPopupForActiveRun()
        end
    elseif activeRun.bossKills == 1 then
        GS.Print(string.format("%s run qualified (%s). You'll be prompted to commend teammates when the dungeon finishes or via /gs rate.", activeRun.instanceName, encounterName or "Boss"))
    end
end

-- ============================================================================
-- Initialization & Event Wiring
-- ============================================================================
function Tracker:Init()
    local frame = CreateFrame("Frame")
    frame:RegisterEvent("PLAYER_ENTERING_WORLD")
    frame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    frame:RegisterEvent("GROUP_ROSTER_UPDATE")
    frame:RegisterEvent("BOSS_KILL")
    frame:RegisterEvent("ENCOUNTER_END")
    -- Retail Dungeon Finder & Mythic+ completion events (ignored safely if absent in Forever)
    pcall(frame.RegisterEvent, frame, "LFG_COMPLETION_REWARD")
    pcall(frame.RegisterEvent, frame, "CHALLENGE_MODE_COMPLETED")

    frame:SetScript("OnEvent", function(_, event, ...)
        if event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
            Tracker:EvaluateInstanceState()
        elseif event == "GROUP_ROSTER_UPDATE" then
            if activeRun then
                Tracker:SnapshotParty()
                local numMembers = GetNumGroupMembers and GetNumGroupMembers() or 0
                if GS.IsSecret and GS.IsSecret(numMembers) then numMembers = 0 end
                if activeRun.bossQualified and numMembers > 0 and numMembers <= 2 and not activeRun.popupShown then
                    Tracker:TriggerPopupForActiveRun()
                end
            end
        elseif event == "BOSS_KILL" then
            local _, encounterName = ...
            Tracker:OnBossDefeated(encounterName, false)
        elseif event == "ENCOUNTER_END" then
            local _, encounterName, _, _, success = ...
            if not (GS.IsSecret and GS.IsSecret(success)) and success == 1 then
                Tracker:OnBossDefeated(encounterName, false)
            end
        elseif event == "LFG_COMPLETION_REWARD" or event == "CHALLENGE_MODE_COMPLETED" then
            if activeRun then
                Tracker:OnBossDefeated(activeRun.instanceName, true)
            end
        end
    end)

    self:EvaluateInstanceState()
end
