-- Database.lua: Granular Run/Commendation CRUD, deduplication, anti-boosting rules, and indexed dual-run stats.
local _, GS = ...

local pairs = pairs
local ipairs = ipairs
local type = type
local tonumber = tonumber
local tostring = tostring

local DB = {}
GS.Database = DB

-- In-memory caches & lazy player indexes (rebuilt on demand, invalidated on any write/prune)
local statsCache = {}
local runIdAlias = {}
local runsByPlayer = {}
local commendsByReceiver = {}
local indexesBuilt = false

local function InvalidateCache()
    statsCache = {}
    runsByPlayer = {}
    commendsByReceiver = {}
    indexesBuilt = false
end

local function EnsureIndexes()
    if indexesBuilt or not GoodStandingDB then
        return
    end
    runsByPlayer = {}
    commendsByReceiver = {}
    if GoodStandingDB.runs then
        for runId, run in pairs(GoodStandingDB.runs) do
            local members = run.memberGUIDs
            if members then
                for i = 1, #members do
                    local guid = members[i]
                    local list = runsByPlayer[guid]
                    if not list then
                        list = {}
                        runsByPlayer[guid] = list
                    end
                    list[runId] = run
                end
            end
        end
    end
    if GoodStandingDB.commendations then
        for cId, c in pairs(GoodStandingDB.commendations) do
            local rGuid = c.receiverGUID
            if rGuid then
                local list = commendsByReceiver[rGuid]
                if not list then
                    list = {}
                    commendsByReceiver[rGuid] = list
                end
                list[cId] = c
            end
        end
    end
    indexesBuilt = true
end

local function IsValidPlayerGUID(guid)
    if GS.IsSecret and GS.IsSecret(guid) then
        return false
    end
    return type(guid) == "string" and string.sub(guid, 1, 7) == "Player-"
end

local function DeduplicateSortedList(list)
    local seen = {}
    local out = {}
    if type(list) == "table" then
        for _, v in ipairs(list) do
            if IsValidPlayerGUID(v) and not seen[v] then
                seen[v] = true
                table.insert(out, v)
            end
        end
    end
    table.sort(out)
    return out
end

local function ListToSet(list)
    local set = {}
    if type(list) == "table" then
        for _, v in ipairs(list) do
            set[v] = true
        end
    end
    return set
end

-- ============================================================================
-- Player Metadata Cache
-- ============================================================================
function DB:CachePlayer(guid, name, realm, classFile, guild, ts)
    if not GoodStandingDB or not IsValidPlayerGUID(guid) then
        return
    end
    local existing = GoodStandingDB.players[guid]
    if not existing then
        existing = {}
        GoodStandingDB.players[guid] = existing
    end

    if type(name) == "string" and name ~= "" and name ~= "Unknown" then
        local shortName = string.match(name, "^([^%-]+)") or name
        existing.name = shortName
        local extractedRealm = string.match(name, "^[^%-]+%-(.+)$")
        if extractedRealm and extractedRealm ~= "" then
            existing.realm = extractedRealm
        end
    end
    if type(realm) == "string" and realm ~= "" then
        existing.realm = realm
    end
    if type(classFile) == "string" and classFile ~= "" then
        existing.class = string.upper(classFile)
    end
    -- Only overwrite guild if explicitly passed a non-empty string or fresher timestamp
    local normGuild = GS.NormalizeGuild(guild)
    local now = ts or GS.GetTimestamp()
    if normGuild then
        existing.guild = normGuild
    elseif guild == false then
        existing.guild = nil
    end
    if not existing.lastSeen or now > existing.lastSeen then
        existing.lastSeen = now
    end
end

function DB:GetPlayerDisplay(guid)
    local entry = GoodStandingDB and GoodStandingDB.players and GoodStandingDB.players[guid]
    if entry then
        return {
            guid = guid,
            name = entry.name or "Unknown",
            realm = entry.realm or "",
            class = entry.class or "WARRIOR",
            guild = entry.guild,
        }
    end
    return {
        guid = guid,
        name = "Unknown",
        realm = "",
        class = "WARRIOR",
        guild = nil,
    }
end

-- ============================================================================
-- PUG Diversity & Anti-Boosting Helpers
-- ============================================================================
function DB:EvaluateGuildDiversity(memberGUIDs, memberGuilds)
    local distinctCount = 0
    local guildCounts = {}
    local maxSameGuildCount = 0

    for _, guid in ipairs(memberGUIDs or {}) do
        local g = GS.NormalizeGuild(memberGuilds and memberGuilds[guid])
        if g then
            if not guildCounts[g] then
                guildCounts[g] = 1
                distinctCount = distinctCount + 1
            else
                guildCounts[g] = guildCounts[g] + 1
            end
            if guildCounts[g] > maxSameGuildCount then
                maxSameGuildCount = guildCounts[g]
            end
        else
            -- Unguilded players count individually toward PUG diversity
            distinctCount = distinctCount + 1
        end
    end

    local isGuildRun = (distinctCount < GS.MIN_DISTINCT_GUILDS) or (maxSameGuildCount >= (GS.MAX_SAME_GUILD_IN_PUG + 1))
    return isGuildRun, distinctCount, maxSameGuildCount
end

function DB:CountPriorSharedRuns(guidA, guidB, beforeTimestamp, excludeRunId)
    if not GoodStandingDB or not GoodStandingDB.runs or not guidA or not guidB or guidA == guidB then
        return 0
    end
    EnsureIndexes()
    local listA = runsByPlayer[guidA]
    local listB = runsByPlayer[guidB]
    if not listA or not listB then
        return 0
    end
    local count = 0
    for runId, run in pairs(listA) do
        if listB[runId] and runId ~= excludeRunId then
            if not beforeTimestamp or (run.timestamp and run.timestamp < beforeTimestamp) then
                count = count + 1
            end
        end
    end
    return count
end

function DB:ComputeEligibleVoters(run)
    if not run or run.isGuildRun then
        return {}
    end
    local addonUsers = DeduplicateSortedList(run.addonUserGUIDs)
    if IsValidPlayerGUID(run.witnessGUID) then
        local found = false
        for _, g in ipairs(addonUsers) do
            if g == run.witnessGUID then
                found = true
                break
            end
        end
        if not found then
            table.insert(addonUsers, run.witnessGUID)
            table.sort(addonUsers)
        end
    end

    local memberGuilds = run.memberGuilds or {}
    local eligible = {}
    for _, voterGUID in ipairs(addonUsers) do
        local voterGuild = GS.NormalizeGuild(memberGuilds[voterGUID])
        local canVoteSomeone = false
        for _, targetGUID in ipairs(run.memberGUIDs or {}) do
            if targetGUID ~= voterGUID then
                local targetGuild = GS.NormalizeGuild(memberGuilds[targetGUID])
                local sameGuild = (voterGuild ~= nil and voterGuild == targetGuild)
                if not sameGuild then
                    local prior = self:CountPriorSharedRuns(voterGUID, targetGUID, run.timestamp, run.runId)
                    if prior < GS.FREQUENT_TEAMMATE_LIMIT then
                        canVoteSomeone = true
                        break
                    end
                end
            end
        end
        if canVoteSomeone then
            table.insert(eligible, voterGUID)
        end
    end

    return eligible
end

-- ============================================================================
-- Run Record CRUD & Deduplication
-- ============================================================================
function DB:BuildRunId(instanceID, timestamp, memberGUIDs)
    local bucket = math.floor((timestamp or GS.GetTimestamp()) / 1800)
    local sorted = DeduplicateSortedList(memberGUIDs)
    local sig = tostring(instanceID) .. ":" .. tostring(bucket) .. ":" .. table.concat(sorted, ",")
    return tostring(instanceID) .. "-" .. tostring(bucket) .. "-" .. GS.HashString(sig)
end

function DB:FindMatchingRun(instanceID, timestamp, memberGUIDs)
    if not GoodStandingDB or not GoodStandingDB.runs then
        return nil
    end
    local incomingSet = ListToSet(memberGUIDs)
    local incomingCount = #memberGUIDs
    local bestMatch = nil
    local bestOverlap = 0

    for _, existing in pairs(GoodStandingDB.runs) do
        if existing.instanceID == instanceID and math.abs((existing.timestamp or 0) - timestamp) <= 2400 then
            local overlap = 0
            local existingCount = #(existing.memberGUIDs or {})
            for _, g in ipairs(existing.memberGUIDs or {}) do
                if incomingSet[g] then
                    overlap = overlap + 1
                end
            end
            local requiredOverlap = math.max(2, math.min(3, math.min(existingCount, incomingCount)))
            if overlap >= requiredOverlap and overlap > bestOverlap then
                bestOverlap = overlap
                bestMatch = existing
            end
        end
    end

    return bestMatch
end

function DB:AddRun(record, isFromSync)
    if not GoodStandingDB or type(record) ~= "table" then
        return nil, false
    end
    local instanceID = tonumber(record.instanceID)
    local timestamp = tonumber(record.timestamp)
    if not instanceID or instanceID <= 0 or not timestamp or timestamp <= 0 then
        return nil, false
    end

    local now = GS.GetTimestamp()
    if timestamp > now + 86400 or timestamp < now - GS.PRUNE_AGE_SECONDS then
        return nil, false
    end

    local memberGUIDs = DeduplicateSortedList(record.memberGUIDs)
    if #memberGUIDs < 2 then
        return nil, false
    end

    local memberGuilds = {}
    if type(record.memberGuilds) == "table" then
        for _, g in ipairs(memberGUIDs) do
            memberGuilds[g] = GS.NormalizeGuild(record.memberGuilds[g])
        end
    end

    local addonUsers = DeduplicateSortedList(record.addonUserGUIDs)
    if IsValidPlayerGUID(record.witnessGUID) then
        local found = false
        for _, g in ipairs(addonUsers) do
            if g == record.witnessGUID then
                found = true
                break
            end
        end
        if not found then
            table.insert(addonUsers, record.witnessGUID)
            table.sort(addonUsers)
        end
    end
    -- Also fold incoming eligibleVoterGUIDs into addonUsers if present
    if type(record.eligibleVoterGUIDs) == "table" then
        for _, g in ipairs(record.eligibleVoterGUIDs) do
            if IsValidPlayerGUID(g) then
                local found = false
                for _, existingG in ipairs(addonUsers) do
                    if existingG == g then
                        found = true
                        break
                    end
                end
                if not found then
                    table.insert(addonUsers, g)
                end
            end
        end
        table.sort(addonUsers)
    end

    -- Check for existing overlapping run to deduplicate 5-man witnesses into 1 run
    local existing = self:FindMatchingRun(instanceID, timestamp, memberGUIDs)
    if existing then
        local mergedMembers = {}
        local mSet = {}
        for _, g in ipairs(existing.memberGUIDs or {}) do
            if not mSet[g] then mSet[g] = true; table.insert(mergedMembers, g) end
        end
        for _, g in ipairs(memberGUIDs) do
            if not mSet[g] then mSet[g] = true; table.insert(mergedMembers, g) end
        end
        table.sort(mergedMembers)
        existing.memberGUIDs = mergedMembers

        local mergedAddon = {}
        local aSet = {}
        for _, g in ipairs(existing.addonUserGUIDs or {}) do
            if not aSet[g] then aSet[g] = true; table.insert(mergedAddon, g) end
        end
        for _, g in ipairs(addonUsers) do
            if not aSet[g] then aSet[g] = true; table.insert(mergedAddon, g) end
        end
        table.sort(mergedAddon)
        existing.addonUserGUIDs = mergedAddon

        existing.memberGuilds = existing.memberGuilds or {}
        for _, g in ipairs(mergedMembers) do
            if not existing.memberGuilds[g] and memberGuilds[g] then
                existing.memberGuilds[g] = memberGuilds[g]
            end
        end

        if timestamp < (existing.timestamp or timestamp) then
            existing.timestamp = timestamp
        end
        if (not existing.instanceName or existing.instanceName == "") and record.instanceName then
            existing.instanceName = record.instanceName
        end

        local isGuildRun = self:EvaluateGuildDiversity(existing.memberGUIDs, existing.memberGuilds)
        existing.isGuildRun = isGuildRun
        existing.eligibleVoterGUIDs = self:ComputeEligibleVoters(existing)

        if record.runId and record.runId ~= existing.runId then
            runIdAlias[record.runId] = existing.runId
        end

        InvalidateCache()
        self:PromoteCorroboratedPending(existing)
        return existing, false
    end

    local runId = record.runId
    if type(runId) ~= "string" or runId == "" then
        runId = self:BuildRunId(instanceID, timestamp, memberGUIDs)
    end
    if GoodStandingDB.runs[runId] then
        -- Same exact runId; update via recursive call? Already checked overlap above unless <2 overlap, avoid loop
        runId = self:BuildRunId(instanceID, timestamp, memberGUIDs)
    end

    local isGuildRun = self:EvaluateGuildDiversity(memberGUIDs, memberGuilds)
    local stored = {
        runId = runId,
        instanceID = instanceID,
        instanceName = record.instanceName or ("Instance #" .. tostring(instanceID)),
        timestamp = timestamp,
        witnessGUID = IsValidPlayerGUID(record.witnessGUID) and record.witnessGUID or addonUsers[1],
        memberGUIDs = memberGUIDs,
        addonUserGUIDs = addonUsers,
        memberGuilds = memberGuilds,
        isGuildRun = isGuildRun,
        qualifiedBy = record.qualifiedBy or (isFromSync and "SYNC" or "LOCAL"),
    }
    stored.eligibleVoterGUIDs = self:ComputeEligibleVoters(stored)

    GoodStandingDB.runs[runId] = stored
    InvalidateCache()
    self:PromoteCorroboratedPending(stored)
    return stored, true
end

-- ============================================================================
-- P2P Anti-Tampering & Corroborated Trust Helpers
-- ============================================================================
local function RunContainsPair(run, guidA, guidB)
    local hasA, hasB = false, false
    for _, m in ipairs(run and run.memberGUIDs or {}) do
        if m == guidA then
            hasA = true
        elseif m == guidB then
            hasB = true
        end
        if hasA and hasB then
            return true
        end
    end
    return false
end

function DB:HasNeutralWitnessedRun(giverGUID, receiverGUID, instanceID, runId, timestamp, excludeSenderGUID)
    if not GoodStandingDB or not GoodStandingDB.runs then
        return false
    end
    local resolved = runId and self:ResolveRunId(runId)
    if resolved and GoodStandingDB.runs[resolved] then
        local r = GoodStandingDB.runs[resolved]
        if not r.isGuildRun and r.witnessGUID and r.witnessGUID ~= receiverGUID and (not excludeSenderGUID or r.witnessGUID ~= excludeSenderGUID) then
            if RunContainsPair(r, giverGUID, receiverGUID) then
                return true
            end
        end
    end

    local targetInst = tonumber(instanceID)
    local checkTS = tonumber(timestamp) or GS.GetTimestamp()
    for _, r in pairs(GoodStandingDB.runs) do
        if (not targetInst or r.instanceID == targetInst) and math.abs((r.timestamp or 0) - checkTS) <= 3600 then
            if not r.isGuildRun and r.witnessGUID and r.witnessGUID ~= receiverGUID and (not excludeSenderGUID or r.witnessGUID ~= excludeSenderGUID) then
                if RunContainsPair(r, giverGUID, receiverGUID) then
                    return true
                end
            end
        end
    end
    return false
end

function DB:PromoteCorroboratedPending(run)
    if not GoodStandingDB or not GoodStandingDB.pendingCommendations or not run then
        return
    end
    local promoted = {}
    for cId, pending in pairs(GoodStandingDB.pendingCommendations) do
        if self:HasNeutralWitnessedRun(pending.giverGUID, pending.receiverGUID, pending.instanceID, pending.runId, pending.timestamp, nil) then
            table.insert(promoted, { id = cId, rec = pending })
        end
    end
    for _, item in ipairs(promoted) do
        GoodStandingDB.pendingCommendations[item.id] = nil
        local ok, stored = self:AddCommendation(item.rec, true, {
            directFromGiver = true,
            senderName = item.rec.lastSender,
            senderGUID = nil,
        })
        if ok and stored then
            local myGUID = UnitGUID("player")
            if myGUID and stored.receiverGUID == myGUID and GS.CardToast and GS.CardToast.OnCommendationReceived then
                GS.CardToast:OnCommendationReceived(stored, item.rec.lastSender, run.instanceName)
            end
        end
    end
end

function DB:ResolveRunId(runId)
    if not runId then
        return nil
    end
    if GoodStandingDB and GoodStandingDB.runs and GoodStandingDB.runs[runId] then
        return runId
    end
    return runIdAlias[runId] or runId
end

-- ============================================================================
-- Anti-Boosting Validation & Commendation CRUD
-- ============================================================================
function DB:BuildCommendId(giverGUID, receiverGUID, instanceID)
    return tostring(giverGUID) .. ":" .. tostring(receiverGUID) .. ":" .. tostring(instanceID)
end

function DB:ValidateCommendation(giverGUID, receiverGUID, instanceID, giverGuild, receiverGuild, timestamp, runContext, ignoreCommendId)
    if not IsValidPlayerGUID(giverGUID) or not IsValidPlayerGUID(receiverGUID) then
        return false, "INVALID_GUID", "Invalid player identifier."
    end

    -- 1. Self-vote rejection
    if giverGUID == receiverGUID then
        return false, "SELF_VOTE", "You cannot commend yourself."
    end

    local runObj = runContext

    -- 2. Minimum PUG Diversity Rule (guild-majority run locks all commendations)
    if runObj and runObj.isGuildRun then
        return false, "GUILD_RUN", "Guild Run: At least 3 distinct guilds (and max 2 from the same guild) are required to unlock commendations."
    end

    -- 3. No Same-Guild Commendations
    local gGuild = GS.NormalizeGuild(giverGuild)
    local rGuild = GS.NormalizeGuild(receiverGuild)
    if not gGuild and runObj and runObj.memberGuilds then
        gGuild = GS.NormalizeGuild(runObj.memberGuilds[giverGUID])
    end
    if not rGuild and runObj and runObj.memberGuilds then
        rGuild = GS.NormalizeGuild(runObj.memberGuilds[receiverGUID])
    end
    if gGuild ~= nil and gGuild == rGuild then
        return false, "SAME_GUILD", "Guildmates cannot commend each other to prevent boosting."
    end

    local checkTime = timestamp or GS.GetTimestamp()
    local targetInstanceID = tonumber(instanceID)

    if GoodStandingDB and GoodStandingDB.commendations then
        for cId, existing in pairs(GoodStandingDB.commendations) do
            if cId ~= ignoreCommendId and existing.giverGUID == giverGUID and existing.receiverGUID == receiverGUID then
                -- 4. Strict Lifetime Pair Cap: max 1 vote per unique instanceID
                if targetInstanceID and tonumber(existing.instanceID) == targetInstanceID then
                    return false, "SAME_DUNGEON", "You have already commended this player in this dungeon."
                end
                -- 5. 14-day global cooldown between the same pair across different dungeons
                if math.abs(checkTime - (existing.timestamp or 0)) < GS.PAIR_COOLDOWN_SECONDS then
                    return false, "COOLDOWN", "You commended this player recently. A 14-day cooldown applies between commendations."
                end
            end
        end
    end

    -- 6. Frequent Teammate Cutoff (>= 3 prior shared runs together)
    local priorRuns = 0
    if runObj and runObj.mockPriorRuns and runObj.mockPriorRuns[receiverGUID] ~= nil then
        priorRuns = runObj.mockPriorRuns[receiverGUID]
    else
        priorRuns = self:CountPriorSharedRuns(giverGUID, receiverGUID, checkTime, runObj and runObj.runId)
    end
    if priorRuns >= GS.FREQUENT_TEAMMATE_LIMIT then
        return false, "FREQUENT_TEAMMATE", "You have already logged 3+ shared runs together. Commendations are reserved for PUG encounters."
    end

    return true, "OK", nil
end

function DB:AddCommendation(record, isFromSync, trustMeta)
    if not GoodStandingDB or type(record) ~= "table" then
        return false, "INVALID", "Invalid commendation record."
    end
    if not GS.TAG_INFO[record.tag] then
        return false, "INVALID_TAG", "Unknown commendation category."
    end

    local instanceID = tonumber(record.instanceID)
    local timestamp = tonumber(record.timestamp) or GS.GetTimestamp()
    local now = GS.GetTimestamp()
    if not instanceID or instanceID <= 0 or timestamp > now + 86400 or timestamp < now - GS.PRUNE_AGE_SECONDS then
        return false, "INVALID_META", "Invalid dungeon or timestamp."
    end

    -- Anti-tampering Rule 1 & 2: Reject self-reported commendations from the receiver over P2P sync
    if isFromSync and trustMeta and not trustMeta.directFromGiver then
        if trustMeta.senderGUID and trustMeta.senderGUID == record.receiverGUID then
            return false, "SELF_REPORTED", "Rejected self-reported commendation from receiver."
        end
        if trustMeta.senderName and trustMeta.senderName ~= "" then
            local rDisp = self:GetPlayerDisplay(record.receiverGUID)
            local shortSender = string.lower(string.match(trustMeta.senderName, "^([^%-]+)") or trustMeta.senderName)
            if rDisp and rDisp.name and rDisp.name ~= "Unknown" and string.lower(rDisp.name) == shortSender then
                return false, "SELF_REPORTED", "Rejected self-reported commendation from receiver."
            end
        end
    end

    local resolvedRunId = self:ResolveRunId(record.runId)
    local runObj = resolvedRunId and GoodStandingDB.runs[resolvedRunId] or nil

    local commendId = self:BuildCommendId(record.giverGUID, record.receiverGUID, instanceID)
    if GoodStandingDB.commendations[commendId] then
        return false, "SAME_DUNGEON", "You have already commended this player in this dungeon."
    end

    -- Deterministic sync convergence: if an earlier record within cooldown exists, reject;
    -- if an incoming record is older than a conflicting cooldown record, keep the earlier one.
    local replaceId = nil
    if isFromSync then
        for existingId, existing in pairs(GoodStandingDB.commendations) do
            if existing.giverGUID == record.giverGUID and existing.receiverGUID == record.receiverGUID then
                if math.abs(timestamp - (existing.timestamp or 0)) < GS.PAIR_COOLDOWN_SECONDS then
                    if timestamp < (existing.timestamp or 0) then
                        replaceId = existingId
                    else
                        return false, "COOLDOWN", "Earlier commendation already recorded."
                    end
                    break
                end
            end
        end
    end

    local ok, code, reason = self:ValidateCommendation(
        record.giverGUID,
        record.receiverGUID,
        instanceID,
        record.giverGuild,
        record.receiverGuild,
        timestamp,
        runObj,
        replaceId
    )
    if not ok then
        return false, code, reason
    end

    -- Anti-tampering Rule 3: Quarantine uncorroborated third-party delta commendations
    if isFromSync then
        local senderGUID = trustMeta and trustMeta.senderGUID
        local isDirect = trustMeta and trustMeta.directFromGiver == true
        local hasNeutralWitness = self:HasNeutralWitnessedRun(record.giverGUID, record.receiverGUID, instanceID, resolvedRunId, timestamp, senderGUID)

        if not isDirect and not hasNeutralWitness then
            GoodStandingDB.pendingCommendations = GoodStandingDB.pendingCommendations or {}
            local pending = GoodStandingDB.pendingCommendations[commendId]
            local senderKey = string.lower(tostring((trustMeta and trustMeta.senderName) or senderGUID or "unknown"))

            if not pending then
                pending = {
                    commendId = commendId,
                    giverGUID = record.giverGUID,
                    receiverGUID = record.receiverGUID,
                    giverGuild = record.giverGuild,
                    receiverGuild = record.receiverGuild,
                    runId = resolvedRunId or record.runId or "",
                    instanceID = instanceID,
                    tag = record.tag,
                    timestamp = timestamp,
                    lastSender = trustMeta and trustMeta.senderName or nil,
                    corroborators = { [senderKey] = true },
                    corroboratorCount = 1,
                }
                GoodStandingDB.pendingCommendations[commendId] = pending
                return false, "PENDING_CORROBORATION", "Awaiting independent witness corroboration."
            else
                if pending.tag == record.tag and not pending.corroborators[senderKey] then
                    pending.corroborators[senderKey] = true
                    pending.corroboratorCount = (pending.corroboratorCount or 1) + 1
                end
                if (pending.corroboratorCount or 0) < 2 then
                    return false, "PENDING_CORROBORATION", "Awaiting independent witness corroboration."
                end
                -- 2+ independent peers corroborated this commendation; promote to verified
                GoodStandingDB.pendingCommendations[commendId] = nil
            end
        end
    end

    if replaceId then
        GoodStandingDB.commendations[replaceId] = nil
    end

    local stored = {
        commendId = commendId,
        giverGUID = record.giverGUID,
        receiverGUID = record.receiverGUID,
        giverGuild = GS.NormalizeGuild(record.giverGuild) or (runObj and runObj.memberGuilds and runObj.memberGuilds[record.giverGUID]),
        receiverGuild = GS.NormalizeGuild(record.receiverGuild) or (runObj and runObj.memberGuilds and runObj.memberGuilds[record.receiverGUID]),
        runId = resolvedRunId or record.runId or "",
        instanceID = instanceID,
        tag = record.tag,
        timestamp = timestamp,
    }

    GoodStandingDB.commendations[commendId] = stored
    InvalidateCache()
    return true, stored
end

-- ============================================================================
-- Dual-Run & Stat Aggregation
-- ============================================================================
function DB:GetPlayerStats(targetGUID)
    if not IsValidPlayerGUID(targetGUID) then
        return {
            totalRuns = 0,
            addonRuns = 0,
            totalCommendations = 0,
            tags = { SKILLED = 0, HELPFUL = 0, CHILL = 0, LEADER = 0 },
        }
    end

    if statsCache[targetGUID] then
        return statsCache[targetGUID]
    end

    EnsureIndexes()

    local stats = {
        totalRuns = 0,
        addonRuns = 0,
        totalCommendations = 0,
        tags = { SKILLED = 0, HELPFUL = 0, CHILL = 0, LEADER = 0 },
    }

    local playerRuns = runsByPlayer[targetGUID]
    if playerRuns then
        for _, run in pairs(playerRuns) do
            stats.totalRuns = stats.totalRuns + 1

            if not run.isGuildRun then
                local memberGuilds = run.memberGuilds or {}
                local targetGuild = GS.NormalizeGuild(memberGuilds[targetGUID])
                local hasEligibleOtherVoter = false

                for _, voterGUID in ipairs(run.eligibleVoterGUIDs or {}) do
                    if voterGUID ~= targetGUID then
                        local voterGuild = GS.NormalizeGuild(memberGuilds[voterGUID])
                        local sameGuild = (voterGuild ~= nil and voterGuild == targetGuild)
                        if not sameGuild then
                            local prior = self:CountPriorSharedRuns(voterGUID, targetGUID, run.timestamp, run.runId)
                            if prior < GS.FREQUENT_TEAMMATE_LIMIT then
                                hasEligibleOtherVoter = true
                                break
                            end
                        end
                    end
                end

                if hasEligibleOtherVoter then
                    stats.addonRuns = stats.addonRuns + 1
                end
            end
        end
    end

    local playerComms = commendsByReceiver[targetGUID]
    if playerComms then
        for _, c in pairs(playerComms) do
            if stats.tags[c.tag] ~= nil then
                stats.totalCommendations = stats.totalCommendations + 1
                stats.tags[c.tag] = stats.tags[c.tag] + 1
            end
        end
    end

    statsCache[targetGUID] = stats
    return stats
end

function DB:GetTopPlayers(limit)
    EnsureIndexes()
    local byPlayer = {}
    for guid in pairs(runsByPlayer) do
        byPlayer[guid] = true
    end
    for guid in pairs(commendsByReceiver) do
        if IsValidPlayerGUID(guid) then
            byPlayer[guid] = true
        end
    end

    local results = {}
    for guid in pairs(byPlayer) do
        local st = self:GetPlayerStats(guid)
        if st.totalCommendations > 0 or st.totalRuns > 0 then
            local disp = self:GetPlayerDisplay(guid)
            table.insert(results, {
                guid = guid,
                name = disp.name,
                class = disp.class,
                guild = disp.guild,
                totalRuns = st.totalRuns,
                addonRuns = st.addonRuns,
                totalCommendations = st.totalCommendations,
                tags = st.tags,
            })
        end
    end

    table.sort(results, function(a, b)
        if a.totalCommendations ~= b.totalCommendations then
            return a.totalCommendations > b.totalCommendations
        end
        if a.addonRuns ~= b.addonRuns then
            return a.addonRuns > b.addonRuns
        end
        if a.totalRuns ~= b.totalRuns then
            return a.totalRuns > b.totalRuns
        end
        return (a.name or "") < (b.name or "")
    end)

    if limit and #results > limit then
        local trimmed = {}
        for i = 1, limit do
            trimmed[i] = results[i]
        end
        return trimmed
    end
    return results
end

function DB:GetRecentRuns(limit)
    local list = {}
    if GoodStandingDB and GoodStandingDB.runs then
        for _, run in pairs(GoodStandingDB.runs) do
            table.insert(list, run)
        end
    end
    table.sort(list, function(a, b)
        return (a.timestamp or 0) > (b.timestamp or 0)
    end)
    if limit and #list > limit then
        local trimmed = {}
        for i = 1, limit do
            trimmed[i] = list[i]
        end
        return trimmed
    end
    return list
end

function DB:GetSyncSummary()
    local runCount = 0
    local latestRunTS = 0
    local commCount = 0
    local latestCommTS = 0

    if GoodStandingDB and GoodStandingDB.runs then
        for _, r in pairs(GoodStandingDB.runs) do
            runCount = runCount + 1
            if (r.timestamp or 0) > latestRunTS then
                latestRunTS = r.timestamp
            end
        end
    end
    if GoodStandingDB and GoodStandingDB.commendations then
        for _, c in pairs(GoodStandingDB.commendations) do
            commCount = commCount + 1
            if (c.timestamp or 0) > latestCommTS then
                latestCommTS = c.timestamp
            end
        end
    end
    local pendingCount = 0
    if GoodStandingDB and GoodStandingDB.pendingCommendations then
        for _ in pairs(GoodStandingDB.pendingCommendations) do
            pendingCount = pendingCount + 1
        end
    end
    return runCount, latestRunTS, commCount, latestCommTS, pendingCount
end

function DB:PruneOldRecords(maxAgeSeconds)
    if not GoodStandingDB then
        return 0, 0
    end
    local age = maxAgeSeconds or GS.PRUNE_AGE_SECONDS
    local cutoff = GS.GetTimestamp() - age
    local pendingCutoff = GS.GetTimestamp() - math.min(age, 30 * 86400)
    local prunedRuns = 0
    local prunedCommends = 0

    for runId, run in pairs(GoodStandingDB.runs) do
        if not run.timestamp or run.timestamp < cutoff then
            GoodStandingDB.runs[runId] = nil
            prunedRuns = prunedRuns + 1
        end
    end
    for cId, c in pairs(GoodStandingDB.commendations) do
        if not c.timestamp or c.timestamp < cutoff then
            GoodStandingDB.commendations[cId] = nil
            prunedCommends = prunedCommends + 1
        end
    end
    if GoodStandingDB.pendingCommendations then
        for pId, p in pairs(GoodStandingDB.pendingCommendations) do
            if not p.timestamp or p.timestamp < pendingCutoff then
                GoodStandingDB.pendingCommendations[pId] = nil
            end
        end
    end

    if prunedRuns > 0 or prunedCommends > 0 then
        InvalidateCache()
    end
    return prunedRuns, prunedCommends
end

function DB:SanitizeAndDeduplicate()
    if not GoodStandingDB then
        return
    end
    -- Recompute isGuildRun and eligibleVoterGUIDs in case prior runs were added out of order
    for runId, run in pairs(GoodStandingDB.runs) do
        if type(run) ~= "table" or not run.instanceID or not run.timestamp or #(run.memberGUIDs or {}) < 2 then
            GoodStandingDB.runs[runId] = nil
        else
            run.memberGUIDs = DeduplicateSortedList(run.memberGUIDs)
            run.addonUserGUIDs = DeduplicateSortedList(run.addonUserGUIDs)
            run.isGuildRun = self:EvaluateGuildDiversity(run.memberGUIDs, run.memberGuilds)
            run.eligibleVoterGUIDs = self:ComputeEligibleVoters(run)
        end
    end

    -- Ensure all stored commendations obey canonical key & rules
    for cId, c in pairs(GoodStandingDB.commendations) do
        if type(c) ~= "table" or not GS.TAG_INFO[c.tag] or c.giverGUID == c.receiverGUID then
            GoodStandingDB.commendations[cId] = nil
        else
            local canonical = self:BuildCommendId(c.giverGUID, c.receiverGUID, c.instanceID)
            if cId ~= canonical then
                GoodStandingDB.commendations[cId] = nil
                if not GoodStandingDB.commendations[canonical] then
                    c.commendId = canonical
                    GoodStandingDB.commendations[canonical] = c
                end
            end
        end
    end
    InvalidateCache()
end
