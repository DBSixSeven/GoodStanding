-- Sync.lua: Throttled peer-to-peer addon messaging, chunking (<=250 bytes), handshake, and delta sync.
local _, GS = ...

local pairs = pairs
local ipairs = ipairs
local type = type
local tonumber = tonumber
local tostring = tostring
local pcall = pcall
local math_ceil = math.ceil
local math_min = math.min
local str_format = string.format
local str_sub = string.sub
local tbl_insert = table.insert
local tbl_concat = table.concat

local Sync = {}
GS.Sync = Sync

local SEND_INTERVAL = 0.6 -- ~1.67 msgs/sec max to respect WoW chat throttle limits
local MAX_WIRE_BYTES = 250
local CHUNK_SLICE_BYTES = 210
local MAX_DELTA_RECORDS = 25

local function CreateQueue()
    return { head = 1, tail = 0 }
end

local function PushQueue(q, item)
    local tail = q.tail + 1
    q.tail = tail
    q[tail] = item
end

local function PopQueue(q)
    local head = q.head
    if head > q.tail then
        return nil
    end
    local item = q[head]
    q[head] = nil
    if head == q.tail then
        q.head = 1
        q.tail = 0
    else
        q.head = head + 1
    end
    return item
end

local highQueue = CreateQueue()
local normalQueue = CreateQueue()
local incomingChunks = {}
local incomingChunkCount = 0
local lastHelloSent = {}
local lastPeerSync = {}
local lastPongSent = 0
local nextChunkId = 1
local selfFullName = nil

local function GetSelfSenderMatch(sender)
    if not sender then
        return false
    end
    local myName = UnitName("player")
    if not myName then
        return false
    end
    if sender == myName or sender == selfFullName then
        return true
    end
    local shortSender = string.match(sender, "^([^%-]+)")
    local myRealm = GetRealmName and string.gsub(GetRealmName() or "", "%s+", "") or ""
    if selfFullName == nil and myRealm ~= "" then
        selfFullName = myName .. "-" .. myRealm
    end
    return sender == selfFullName or shortSender == myName
end

local function ResolveChannel(channel)
    if channel == "PARTY" then
        local instanceCat = rawget(_G, "LE_PARTY_CATEGORY_INSTANCE")
        if IsInGroup and instanceCat and IsInGroup(instanceCat) then
            return "INSTANCE_CHAT"
        elseif IsInGroup and IsInGroup() then
            return "PARTY"
        end
        return nil
    elseif channel == "RAID" then
        if IsInRaid and IsInRaid() then
            return "RAID"
        end
        return nil
    elseif channel == "GUILD" then
        if IsInGuild and IsInGuild() then
            return "GUILD"
        end
        return nil
    elseif channel == "YELL" then
        local inInst = IsInInstance and select(1, IsInInstance()) or false
        local resting = IsResting and IsResting() or false
        local inCombat = InCombatLockdown and InCombatLockdown() or false
        if resting and not inInst and not inCombat then
            return "YELL"
        end
        return nil
    elseif channel == "WHISPER" then
        return "WHISPER"
    end
    return nil
end

local function SafeSend(msg, channel, target)
    if type(msg) ~= "string" or #msg == 0 or #msg > MAX_WIRE_BYTES then
        return false
    end
    local actualChannel = ResolveChannel(channel)
    if not actualChannel then
        return false
    end
    if actualChannel == "WHISPER" and (type(target) ~= "string" or target == "") then
        return false
    end
    if not C_ChatInfo or not C_ChatInfo.SendAddonMessage then
        return false
    end
    local ok = pcall(C_ChatInfo.SendAddonMessage, GS.ADDON_PREFIX, msg, actualChannel, target)
    return ok
end

local function DrainQueue()
    if highQueue.head > highQueue.tail and normalQueue.head > normalQueue.tail and incomingChunkCount == 0 then
        return
    end
    -- Pause outbound sync during combat lockdown for Retail Midnight 12.x safety
    if InCombatLockdown and InCombatLockdown() then
        return
    end
    local item = PopQueue(highQueue) or PopQueue(normalQueue)
    if item then
        SafeSend(item.msg, item.channel, item.target)
    end

    -- Expire incomplete incoming chunks older than 60s
    if incomingChunkCount > 0 then
        local now = GS.GetTimestamp()
        for key, buf in pairs(incomingChunks) do
            if now - (buf.updatedAt or 0) > 60 then
                incomingChunks[key] = nil
                incomingChunkCount = incomingChunkCount - 1
            end
        end
    end
end

function Sync:EnqueueMessage(payload, channel, target, highPriority)
    if type(payload) ~= "string" or payload == "" then
        return
    end
    local targetQueue = highPriority and highQueue or normalQueue
    if #payload <= MAX_WIRE_BYTES then
        PushQueue(targetQueue, { msg = payload, channel = channel, target = target })
        return
    end

    -- Split oversized payload into <= 250-byte chunks: C|<chunkId>|<idx>|<total>|<slice>
    local cid = tostring(nextChunkId)
    nextChunkId = nextChunkId + 1
    if nextChunkId > 99999 then
        nextChunkId = 1
    end

    local total = math_ceil(#payload / CHUNK_SLICE_BYTES)
    for idx = 1, total do
        local startPos = (idx - 1) * CHUNK_SLICE_BYTES + 1
        local endPos = math_min(idx * CHUNK_SLICE_BYTES, #payload)
        local slice = str_sub(payload, startPos, endPos)
        local packet = str_format("C|%s|%d|%d|%s", cid, idx, total, slice)
        if #packet <= MAX_WIRE_BYTES then
            PushQueue(targetQueue, { msg = packet, channel = channel, target = target })
        end
    end
end

-- ============================================================================
-- Serialization & Deserialization
-- ============================================================================
function Sync:SerializeRun(run)
    if not run or not run.memberGUIDs or #run.memberGUIDs < 2 then
        return nil
    end

    local indexByGUID = {}
    local memberParts = {}
    local guildParts = {}
    for idx, guid in ipairs(run.memberGUIDs) do
        indexByGUID[guid] = idx
        tbl_insert(memberParts, GS.EscapeField(guid))
        local g = run.memberGuilds and run.memberGuilds[guid] or ""
        tbl_insert(guildParts, GS.EscapeField(g))
    end

    local witnessIdx = indexByGUID[run.witnessGUID] or 1
    local addonParts = {}
    for _, aGuid in ipairs(run.addonUserGUIDs or {}) do
        if indexByGUID[aGuid] then
            tbl_insert(addonParts, tostring(indexByGUID[aGuid]))
        end
    end

    local parts = {
        "R",
        "1",
        GS.EscapeField(run.runId),
        tostring(run.instanceID),
        tostring(run.timestamp),
        tostring(witnessIdx),
        tbl_concat(memberParts, ","),
        tbl_concat(addonParts, ","),
        tbl_concat(guildParts, ";"),
        GS.EscapeField(run.instanceName or ""),
    }
    return tbl_concat(parts, "|")
end

function Sync:DeserializeRun(fields)
    if #fields < 9 then
        return nil
    end
    local runId = GS.UnescapeField(fields[3])
    local instanceID = tonumber(fields[4])
    local timestamp = tonumber(fields[5])
    local witnessIdx = tonumber(fields[6]) or 1
    local memberRaw = GS.SplitString(fields[7] or "", ",")
    local addonRaw = GS.SplitString(fields[8] or "", ",")
    local guildRaw = GS.SplitString(fields[9] or "", ";")
    local instanceName = fields[10] and GS.UnescapeField(fields[10]) or nil

    local memberGUIDs = {}
    local memberGuilds = {}
    for i, m in ipairs(memberRaw) do
        local guid = GS.UnescapeField(m)
        if guid ~= "" then
            table.insert(memberGUIDs, guid)
            local g = guildRaw[i] and GS.UnescapeField(guildRaw[i]) or nil
            if g and g ~= "" then
                memberGuilds[guid] = g
            end
        end
    end

    local addonUserGUIDs = {}
    for _, idxStr in ipairs(addonRaw) do
        local idx = tonumber(idxStr)
        if idx and memberGUIDs[idx] then
            table.insert(addonUserGUIDs, memberGUIDs[idx])
        end
    end

    return {
        runId = runId,
        instanceID = instanceID,
        instanceName = instanceName,
        timestamp = timestamp,
        witnessGUID = memberGUIDs[witnessIdx] or memberGUIDs[1],
        memberGUIDs = memberGUIDs,
        addonUserGUIDs = addonUserGUIDs,
        memberGuilds = memberGuilds,
    }
end

function Sync:SerializeCommendation(c)
    if not c then
        return nil
    end
    local parts = {
        "M",
        "1",
        GS.EscapeField(c.giverGUID),
        GS.EscapeField(c.receiverGUID),
        GS.EscapeField(c.giverGuild or ""),
        GS.EscapeField(c.receiverGuild or ""),
        GS.EscapeField(c.runId or ""),
        tostring(c.instanceID),
        GS.EscapeField(c.tag),
        tostring(c.timestamp),
    }
    return table.concat(parts, "|")
end

function Sync:DeserializeCommendation(fields)
    if #fields < 10 then
        return nil
    end
    return {
        giverGUID = GS.UnescapeField(fields[3]),
        receiverGUID = GS.UnescapeField(fields[4]),
        giverGuild = GS.NormalizeGuild(GS.UnescapeField(fields[5])),
        receiverGuild = GS.NormalizeGuild(GS.UnescapeField(fields[6])),
        runId = GS.UnescapeField(fields[7]),
        instanceID = tonumber(fields[8]),
        tag = GS.UnescapeField(fields[9]),
        timestamp = tonumber(fields[10]),
    }
end

function Sync:SerializePlayer(guid)
    local disp = GS.Database:GetPlayerDisplay(guid)
    if not disp or disp.name == "Unknown" then
        return nil
    end
    return table.concat({
        "P",
        "1",
        GS.EscapeField(guid),
        GS.EscapeField(disp.name),
        GS.EscapeField(disp.class or "WARRIOR"),
    }, "|")
end

-- ============================================================================
-- Inbound Protocol Handlers
-- ============================================================================
local function ResolvePartySenderGUID(sender)
    if type(sender) ~= "string" or sender == "" then
        return nil
    end
    local shortSender = string.lower(string.match(sender, "^([^%-]+)") or sender)
    for i = 1, 4 do
        local unit = "party" .. i
        if UnitExists(unit) then
            local name = UnitName(unit)
            if name and not (GS.IsSecret and GS.IsSecret(name)) and string.lower(name) == shortSender then
                local guid = UnitGUID(unit)
                if guid and not (GS.IsSecret and GS.IsSecret(guid)) then
                    return guid
                end
            end
        end
    end
    return nil
end

local function SenderMatchesGUID(sender, guid)
    if type(sender) ~= "string" or sender == "" or not guid then
        return false
    end
    local partyGUID = ResolvePartySenderGUID(sender)
    if partyGUID then
        return partyGUID == guid
    end
    local disp = GS.Database and GS.Database:GetPlayerDisplay(guid)
    if disp and disp.name and disp.name ~= "Unknown" then
        local shortSender = string.lower(string.match(sender, "^([^%-]+)") or sender)
        return string.lower(disp.name) == shortSender
    end
    return false
end

function Sync:HandleMessage(payload, channel, sender)
    local fields = GS.SplitString(payload, "|")
    local msgType = fields[1]
    if not msgType then
        return
    end

    if msgType == "C" then
        -- Chunk reassembly: C|<chunkId>|<idx>|<total>|<slice>
        local cid = fields[2]
        local idx = tonumber(fields[3])
        local total = tonumber(fields[4])
        if not cid or not idx or not total or total < 1 or total > 50 or idx < 1 or idx > total then
            return
        end
        local slice = table.concat(fields, "|", 5)
        local key = tostring(sender) .. ":" .. cid
        local buf = incomingChunks[key]
        if not buf then
            buf = { total = total, parts = {}, count = 0, updatedAt = GS.GetTimestamp() }
            incomingChunks[key] = buf
            incomingChunkCount = incomingChunkCount + 1
        end
        if not buf.parts[idx] then
            buf.parts[idx] = slice
            buf.count = buf.count + 1
        end
        buf.updatedAt = GS.GetTimestamp()

        if buf.count >= buf.total then
            incomingChunks[key] = nil
            incomingChunkCount = incomingChunkCount - 1
            local full = tbl_concat(buf.parts, "")
            self:HandleMessage(full, channel, sender)
        end
        return
    end

    if msgType == "PING" then
        local instID = tonumber(fields[3])
        local guid = GS.UnescapeField(fields[4])
        if GS.Tracker and GS.Tracker.RecordAddonUser and guid ~= "" then
            GS.Tracker:RecordAddonUser(guid)
        end
        local myGUID = UnitGUID("player")
        local now = GS.GetTimestamp()
        if myGUID and (now - lastPongSent >= 5) then
            lastPongSent = now
            local pong = string.format("PONG|1|%d|%s", instID or 0, GS.EscapeField(myGUID))
            self:EnqueueMessage(pong, "PARTY", nil, true)
        end
    elseif msgType == "PONG" then
        local guid = GS.UnescapeField(fields[4])
        if GS.Tracker and GS.Tracker.RecordAddonUser and guid ~= "" then
            GS.Tracker:RecordAddonUser(guid)
        end
    elseif msgType == "HELLO" then
        local peerRuns = tonumber(fields[3]) or 0
        local peerRunTS = tonumber(fields[4]) or 0
        local peerComms = tonumber(fields[5]) or 0
        local peerCommTS = tonumber(fields[6]) or 0

        local myRuns, myRunTS, myComms, myCommTS = GS.Database:GetSyncSummary()
        local now = GS.GetTimestamp()
        local lastReq = lastPeerSync[sender] or 0

        if (peerRunTS > myRunTS or peerCommTS > myCommTS or peerRuns > myRuns or peerComms > myComms) and (now - lastReq >= 120) then
            lastPeerSync[sender] = now
            local req = string.format("REQ|1|%d|%d", myRunTS, myCommTS)
            self:EnqueueMessage(req, "WHISPER", sender, false)
        end
    elseif msgType == "REQ" then
        local peerRunTS = tonumber(fields[3]) or 0
        local peerCommTS = tonumber(fields[4]) or 0
        self:SendDeltaToPeer(sender, peerRunTS, peerCommTS)
    elseif msgType == "R" then
        local runRec = self:DeserializeRun(fields)
        if runRec then
            GS.Database:AddRun(runRec, true)
            if GS.UI and GS.UI.RefreshMainWindow then
                GS.UI:RefreshMainWindow()
            end
        end
    elseif msgType == "M" then
        local commRec = self:DeserializeCommendation(fields)
        if commRec then
            local partyGUID = ResolvePartySenderGUID(sender)
            local directFromGiver = false

            if channel == "PARTY" or channel == "INSTANCE_CHAT" then
                -- Party sender must actually be the giver (prevents spoofed party votes)
                if partyGUID and partyGUID ~= commRec.giverGUID then
                    return
                end
                directFromGiver = (partyGUID ~= nil and partyGUID == commRec.giverGUID) or SenderMatchesGUID(sender, commRec.giverGUID)
            else
                -- Reject self-reported commendations broadcast by the receiver themselves
                if SenderMatchesGUID(sender, commRec.receiverGUID) then
                    return
                end
                directFromGiver = SenderMatchesGUID(sender, commRec.giverGUID)
            end

            local ok, stored = GS.Database:AddCommendation(commRec, true, {
                directFromGiver = directFromGiver,
                senderName = sender,
                senderGUID = partyGUID,
            })
            if ok then
                if GS.UI and GS.UI.RefreshMainWindow then
                    GS.UI:RefreshMainWindow()
                end
                local myGUID = UnitGUID("player")
                if stored and myGUID and stored.receiverGUID == myGUID and GS.CardToast and GS.CardToast.OnCommendationReceived then
                    local shortSender = sender and string.match(sender, "^([^%-]+)") or sender
                    local zoneName = GetRealZoneText and GetRealZoneText() or nil
                    GS.CardToast:OnCommendationReceived(stored, shortSender, zoneName)
                end
            end
        end
    elseif msgType == "P" then
        local guid = GS.UnescapeField(fields[3])
        local name = GS.UnescapeField(fields[4])
        local classFile = GS.UnescapeField(fields[5])
        if guid ~= "" and name ~= "" then
            GS.Database:CachePlayer(guid, name, nil, classFile, nil, GS.GetTimestamp())
        end
    end
end

function Sync:SendDeltaToPeer(target, peerRunTS, peerCommTS)
    if type(target) ~= "string" or target == "" then
        return
    end
    local sentPlayers = {}

    local runs = {}
    if GoodStandingDB and GoodStandingDB.runs then
        for _, r in pairs(GoodStandingDB.runs) do
            if (r.timestamp or 0) > peerRunTS then
                table.insert(runs, r)
            end
        end
    end
    table.sort(runs, function(a, b) return (a.timestamp or 0) > (b.timestamp or 0) end)

    local runLimit = math.min(#runs, MAX_DELTA_RECORDS)
    for i = 1, runLimit do
        local r = runs[i]
        for _, mGuid in ipairs(r.memberGUIDs or {}) do
            if not sentPlayers[mGuid] then
                sentPlayers[mGuid] = true
                local pMsg = self:SerializePlayer(mGuid)
                if pMsg then
                    self:EnqueueMessage(pMsg, "WHISPER", target, false)
                end
            end
        end
        local rMsg = self:SerializeRun(r)
        if rMsg then
            self:EnqueueMessage(rMsg, "WHISPER", target, false)
        end
    end

    local myGUID = UnitGUID("player")
    if GS.IsSecret and GS.IsSecret(myGUID) then myGUID = nil end
    local comms = {}
    if GoodStandingDB and GoodStandingDB.commendations then
        for _, c in pairs(GoodStandingDB.commendations) do
            -- Never delta-broadcast commendations about yourself
            if (c.timestamp or 0) > peerCommTS and (not myGUID or c.receiverGUID ~= myGUID) then
                table.insert(comms, c)
            end
        end
    end
    table.sort(comms, function(a, b) return (a.timestamp or 0) > (b.timestamp or 0) end)

    local commLimit = math.min(#comms, MAX_DELTA_RECORDS)
    for i = 1, commLimit do
        local c = comms[i]
        for _, pGuid in ipairs({ c.giverGUID, c.receiverGUID }) do
            if pGuid and not sentPlayers[pGuid] then
                sentPlayers[pGuid] = true
                local pMsg = self:SerializePlayer(pGuid)
                if pMsg then
                    self:EnqueueMessage(pMsg, "WHISPER", target, false)
                end
            end
        end
        local cMsg = self:SerializeCommendation(c)
        if cMsg then
            self:EnqueueMessage(cMsg, "WHISPER", target, false)
        end
    end
end

-- ============================================================================
-- Public Broadcast Triggers
-- ============================================================================
function Sync:SendDungeonPing(instanceID)
    local myGUID = UnitGUID("player")
    if not myGUID then
        return
    end
    local msg = string.format("PING|1|%d|%s", instanceID or 0, GS.EscapeField(myGUID))
    self:EnqueueMessage(msg, "PARTY", nil, true)
end

function Sync:BroadcastCommendation(record)
    local msg = self:SerializeCommendation(record)
    if msg then
        self:EnqueueMessage(msg, "PARTY", nil, true)
    end
end

function Sync:BroadcastRun(record)
    local msg = self:SerializeRun(record)
    if msg then
        self:EnqueueMessage(msg, "PARTY", nil, false)
    end
end

function Sync:BroadcastHello(channel)
    if InCombatLockdown and InCombatLockdown() then
        return
    end
    local now = GS.GetTimestamp()
    local last = lastHelloSent[channel] or 0
    if now - last < 60 then
        return
    end
    if not ResolveChannel(channel) then
        return
    end
    lastHelloSent[channel] = now
    local rCount, rTS, cCount, cTS = GS.Database:GetSyncSummary()
    local msg = string.format("HELLO|1|%d|%d|%d|%d", rCount, rTS, cCount, cTS)
    self:EnqueueMessage(msg, channel, nil, false)
end

-- ============================================================================
-- Initialization & Event Wiring
-- ============================================================================
function Sync:Init()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        C_ChatInfo.RegisterAddonMessagePrefix(GS.ADDON_PREFIX)
    end

    local frame = CreateFrame("Frame")
    frame:RegisterEvent("CHAT_MSG_ADDON")
    frame:RegisterEvent("GROUP_ROSTER_UPDATE")
    frame:RegisterEvent("PLAYER_UPDATE_RESTING")

    frame:SetScript("OnEvent", function(_, event, ...)
        if event == "CHAT_MSG_ADDON" then
            local prefix, message, channel, sender = ...
            if GS.IsSecret and (GS.IsSecret(prefix) or GS.IsSecret(message) or GS.IsSecret(sender)) then
                return
            end
            if prefix == GS.ADDON_PREFIX and not GetSelfSenderMatch(sender) then
                Sync:HandleMessage(message, channel, sender)
            end
        elseif event == "GROUP_ROSTER_UPDATE" then
            if IsInRaid and IsInRaid() then
                Sync:BroadcastHello("RAID")
            elseif IsInGroup and IsInGroup() then
                Sync:BroadcastHello("PARTY")
            end
        elseif event == "PLAYER_UPDATE_RESTING" then
            if IsResting and IsResting() then
                Sync:BroadcastHello("YELL")
            end
        end
    end)

    if C_Timer and C_Timer.NewTicker then
        C_Timer.NewTicker(SEND_INTERVAL, DrainQueue)
        -- Periodic city / guild gossip handshake every 180s
        C_Timer.NewTicker(180, function()
            if IsInGuild and IsInGuild() then
                Sync:BroadcastHello("GUILD")
            end
            if IsResting and IsResting() then
                Sync:BroadcastHello("YELL")
            end
        end)
        -- Initial login guild hello after 5s
        C_Timer.After(5, function()
            if IsInGuild and IsInGuild() then
                Sync:BroadcastHello("GUILD")
            end
        end)
    end
end
