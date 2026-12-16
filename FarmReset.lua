-- Farm Reset
-- A helper character invites a player and their alt into one group, hands
-- over leader on !lead, then leaves and serves the next person in line.
--
-- Commands players type (guild chat, whisper, or party chat once grouped):
--   !farm [code]  ask for an invite. With a code, only characters using the
--                 same code are grouped together.
--   !lead         take leader; the helper then leaves.
--   !cancel       leave the queue, or end your session.
--   !help         get a short how-to by whisper.

local ADDON = ...
local PREFIX = "|cff33ff99Farm Reset|r: "

local DEFAULTS = {
  enabled = true,
  allowNonGuild = false, -- whispers from players outside the guild
  groupSize = 2,         -- characters per session, helper not counted
  inviteTimeout = 90,    -- seconds to accept an invite
  sessionTimeout = 300,  -- seconds from session start until !lead
  debug = false,         -- print activity in the helper's chat
  coordinate = true,     -- share guild chat requests with other helpers
  cooldown = 5,          -- seconds between commands from one player
  spamLimit = 6,         -- commands per minute before a player is muted
  muteTime = 300,        -- seconds a spamming player is ignored
  resetDelay = 60,       -- seconds between !reset and resetting instances
}

local db
local session -- { code, members = {key = {name, joined, invitedAt}}, count, startedAt }
local queue = {} -- array of { name, key, code }
local lastCmd = {}   -- key -> time of last accepted command
local recentCmds = {} -- key -> list of command times in the last minute
local mutedUntil = {} -- key -> time a spamming player is ignored until
local sentLog = {}   -- key -> list of { time, msg } whispers sent to them
local busyLeaving = false
local combatNoticeShown = false
local pendingReset -- { name, key, token } while a !reset countdown runs
local resetReportUntil = 0 -- forward reset results to the requester until then
local resetRequester
local resetUsedInGroup = false -- someone used !reset in the current group

-- Several guildies may run Farm Reset. For guild chat commands the helpers
-- send hidden guild addon messages ("claims") and only the best placed one
-- answers. Whispers and party chat reach one helper only, so need no vote.
local COMM_PREFIX = "FarmReset"
local CLAIM_WINDOW = 1.0 -- seconds to collect claims before deciding
local pendingVotes = {}  -- voteKey -> { claims = { helperKey = score }, run = fn }
local knownHelpers = {}  -- helperKey -> last time seen

------------------------------------------------------------------------
-- Helpers
------------------------------------------------------------------------

local InviteFn  = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
local PromoteFn = (C_PartyInfo and C_PartyInfo.PromoteToLeader) or PromoteToLeader
local LeaveFn   = (C_PartyInfo and C_PartyInfo.LeaveParty) or LeaveParty

local function Print(msg)
  DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. tostring(msg))
end

local function Log(msg)
  if db and db.debug then Print(msg) end
end

local function IsSecret(v)
  return issecretvalue and issecretvalue(v) or false
end

-- Dungeon and raid instance IDs (the 8th value of GetInstanceInfo). The
-- instance type check below catches any dungeon on its own; this list is a
-- backup in case the game ever reports a known dungeon with another type.
local DUNGEON_IDS = {
  [33] = true,  -- Shadowfang Keep
  [34] = true,  -- The Stockade
  [36] = true,  -- The Deadmines
  [43] = true,  -- Wailing Caverns
  [47] = true,  -- Razorfen Kraul
  [48] = true,  -- Blackfathom Deeps
  [70] = true,  -- Uldaman
  [90] = true,  -- Gnomeregan
  [109] = true, -- Sunken Temple
  [129] = true, -- Razorfen Downs
  [189] = true, -- Scarlet Monastery
  [209] = true, -- Zul'Farrak
  [229] = true, -- Blackrock Spire
  [230] = true, -- Blackrock Depths
  [289] = true, -- Scholomance
  [329] = true, -- Stratholme
  [349] = true, -- Maraudon
  [389] = true, -- Ragefire Chasm
  [429] = true, -- Dire Maul
  [249] = true, -- Onyxia's Lair
  [309] = true, -- Zul'Gurub
  [409] = true, -- Molten Core
  [469] = true, -- Blackwing Lair
  [509] = true, -- Ruins of Ahn'Qiraj
  [531] = true, -- Temple of Ahn'Qiraj
  [533] = true, -- Naxxramas
}

-- Is this character inside a dungeon or raid right now? Returns true and the
-- instance name. Any dungeon counts: the instance type is "party" for every
-- dungeon and "raid" for every raid, whatever its ID.
local function InDungeon()
  if not GetInstanceInfo then return false end
  local name, instanceType, _, _, _, _, _, instanceID = GetInstanceInfo()
  if not IsSecret(instanceType) and (instanceType == "party" or instanceType == "raid") then
    return true, (not IsSecret(name) and name) or "a dungeon"
  end
  if not IsSecret(instanceID) and instanceID and DUNGEON_IDS[instanceID] then
    return true, (not IsSecret(name) and name) or "a dungeon"
  end
  return false
end

local function Key(name)
  return Ambiguate(name, "none"):lower()
end

-- Outgoing limits: never repeat the same whisper to someone within a minute,
-- and never send anyone more than 4 whispers a minute.
local function Whisper(target, msg)
  local key = Ambiguate(target, "none"):lower()
  local now = GetTime()
  local list = sentLog[key] or {}
  local kept = {}
  for _, e in ipairs(list) do
    if now - e.time < 60 then table.insert(kept, e) end
  end
  sentLog[key] = kept
  if #kept >= 4 then return end
  for _, e in ipairs(kept) do
    if e.msg == msg then return end
  end
  table.insert(kept, { time = now, msg = msg })
  pcall(SendChatMessage, "[Farm Reset] " .. msg, "WHISPER", nil, target)
end

local function Call(label, fn, ...)
  if not fn then
    Print(label .. " failed: not available on this client")
    return false
  end
  local ok, err = pcall(fn, ...)
  if not ok then Print(label .. " failed: " .. tostring(err)) end
  return ok
end

local function InMyGroup(name)
  local short = Ambiguate(name, "none")
  return UnitInParty(short) or UnitInRaid(short) or UnitInParty(name) or UnitInRaid(name)
end

local function IsGuildMember(name)
  if not IsInGuild() then return false end
  local k = Key(name)
  for i = 1, GetNumGuildMembers() do
    local member = GetGuildRosterInfo(i)
    if member and Key(member) == k then return true end
  end
  return false
end

local function QueuePosition(key)
  for i, entry in ipairs(queue) do
    if entry.key == key then return i end
  end
end

-- Turn a GlobalStrings format like "%s is already in a group." into a Lua
-- pattern that captures the name.
local function ToPattern(fmt)
  if not fmt then return nil end
  local p = fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
  p = p:gsub("%%%%s", "(.+)")
  return "^" .. p .. "$"
end

local SYSTEM_FAILS = {
  { pattern = ToPattern(ERR_ALREADY_IN_GROUP_S), reason = "inGroup" },
  { pattern = ToPattern(ERR_DECLINE_GROUP_S), reason = "declined" },
  { pattern = ToPattern(ERR_BAD_PLAYER_NAME_S), reason = "notFound" },
  { pattern = ToPattern(ERR_PLAYER_WRONG_FACTION), reason = "notFound" },
}
local JOINED_PATTERN = ToPattern(ERR_JOINED_GROUP_S)
local RESET_PATTERNS = {
  ToPattern(INSTANCE_RESET_SUCCESS),
  ToPattern(INSTANCE_RESET_FAILED),
  ToPattern(INSTANCE_RESET_FAILED_OFFLINE),
  ToPattern(INSTANCE_RESET_FAILED_ZONING),
}
local function IsResetResult(msg)
  for _, p in pairs(RESET_PATTERNS) do
    if p and msg:match(p) then return true end
  end
  return false
end

------------------------------------------------------------------------
-- Sessions
------------------------------------------------------------------------

local StartNext -- forward declaration
local IsLeadHelper, ClaimScore, StartVote -- defined with the coordination code

local function MemberCount()
  return session and session.count or 0
end

local function AddToSession(name, key)
  if InDungeon() then return end -- never invite from inside a dungeon
  session.members[key] = { name = name, joined = false, invitedAt = GetTime() }
  session.count = session.count + 1
  if Call("Invite " .. name, InviteFn, name) then
    Log("Invited " .. name .. (session.code and (" (code " .. session.code .. ")") or ""))
  end
end

local function RemoveFromSession(key)
  if session and session.members[key] then
    session.members[key] = nil
    session.count = session.count - 1
  end
end

local function EndSession(reason)
  pendingReset = nil
  resetUsedInGroup = false
  if not session then return end
  Log("Session ended: " .. reason)
  session = nil
  if IsInGroup() then
    busyLeaving = true
    Call("Leave group", LeaveFn)
  end
  -- Give the server a moment before starting the next group.
  C_Timer.After(2, function()
    busyLeaving = false
    StartNext()
  end)
end

local function NewSession(entry)
  session = { code = entry.code, members = {}, count = 0, startedAt = GetTime() }
  AddToSession(entry.name, entry.key)
end

-- Pull queued players into the current session: same code only when the
-- session has a code, otherwise the next players in line.
local function FillFromQueue()
  if InDungeon() then return end -- the line waits until we're outside
  local i = 1
  while session and MemberCount() < db.groupSize and i <= #queue do
    local entry = queue[i]
    if entry.code == session.code then
      table.remove(queue, i)
      Whisper(entry.name, "It's your turn! Invite sent.")
      AddToSession(entry.name, entry.key)
    else
      i = i + 1
    end
  end
end

function StartNext()
  if session or busyLeaving or not db.enabled then return end
  if IsInGroup() then return end -- helper is grouped for something else
  if InDungeon() then return end -- the line waits until we're outside
  local entry = table.remove(queue, 1)
  if not entry then return end
  Whisper(entry.name, "It's your turn! Invite sent. Type !farm from your alt"
    .. (entry.code and (" with code " .. entry.code) or "") .. ", then !lead.")
  NewSession(entry)
  FillFromQueue()
end

local function AnnounceQueued(name, key)
  local pos = QueuePosition(key)
  Whisper(name, "I'm helping someone else right now. You're #" .. pos
    .. " in line. I'll whisper you when it's your turn. Type !cancel to leave the line.")
end

------------------------------------------------------------------------
-- Commands
------------------------------------------------------------------------

local function CmdFarm(name, key, code)
  if session and session.members[key] then
    Whisper(name, "You're already in this group. Type !farm from your alt, then !lead.")
    return
  end
  if QueuePosition(key) then
    AnnounceQueued(name, key)
    return
  end

  if not session and IsInGroup() and not busyLeaving then
    Whisper(name, "I'm busy in another group right now. Try again in a little while.")
    return
  end

  local inside, where = InDungeon()
  if inside then
    Log("Not inviting " .. name .. ": inside " .. where)
    Whisper(name, "I'm inside a dungeon right now, so I can't invite. Type !farm again in a little while.")
    return
  end

  if not session and not busyLeaving then
    NewSession({ name = name, key = key, code = code })
    Whisper(name, "Invite sent. Type !farm from your alt"
      .. (code and (" with code " .. code) or "") .. ", then !lead.")
    return
  end

  -- A session is running. Join it if it matches, otherwise wait in line.
  if session and session.code == code and MemberCount() < db.groupSize then
    AddToSession(name, key)
    Whisper(name, "Invite sent. Type !lead once everyone is in.")
    return
  end

  table.insert(queue, { name = name, key = key, code = code })
  AnnounceQueued(name, key)
end

-- Find the party unit token ("party1".."party4") for a player name, so we
-- can promote by unit and avoid any name or realm format mismatch.
-- Is this sender the character running the addon? Compare GUIDs first (exact),
-- then names. Forever characters can have two-part names, so the chat name
-- may not match UnitName("player") exactly.
local function IsMe(sender, guid)
  local myGuid = UnitGUID("player")
  if guid and not IsSecret(guid) and guid ~= "" and myGuid then
    return guid == myGuid
  end
  local me = Key(UnitName("player"))
  local k = Key(sender)
  return k == me or k:match("^(%S+)") == me
end

-- Unit tokens for everyone else in the group: party1-4, or raid1-40 when the
-- group has been turned into a raid.
local function GroupUnits()
  local units = {}
  if IsInRaid and IsInRaid() then
    for i = 1, 40 do
      local unit = "raid" .. i
      if UnitExists(unit) and not UnitIsUnit(unit, "player") then table.insert(units, unit) end
    end
  else
    for i = 1, 4 do table.insert(units, "party" .. i) end
  end
  return units
end

local function FindGroupUnit(name, guid)
  local units = GroupUnits()
  if guid and not IsSecret(guid) and guid ~= "" then
    for _, unit in ipairs(units) do
      local g = UnitGUID(unit)
      if not IsSecret(g) and g == guid then return unit end
    end
  end
  local want = Key(name)
  for _, unit in ipairs(units) do
    local n, realm = UnitName(unit)
    if not IsSecret(n) and n then
      local full = (realm and realm ~= "") and (n .. "-" .. realm) or n
      if Key(full) == want or n:lower() == want then return unit end
    end
  end
end

local function OthersInGroup()
  return math.max(0, (GetNumGroupMembers() or 0) - 1)
end

local function CmdLead(name, key, guid, source)
  -- Answer where the player asked: in party chat if they used party chat,
  -- otherwise by whisper.
  local function Reply(msg)
    if source == "party" and IsInGroup() then
      pcall(SendChatMessage, "[Farm Reset] " .. msg, "PARTY")
    else
      Whisper(name, msg)
    end
  end
  -- Anyone in the helper's group may take lead, even if they were invited by
  -- hand rather than through !farm.
  local unit = FindGroupUnit(name, guid)
  if not unit and not InMyGroup(name) then
    Reply("You need to be in my group first. Type !farm.")
    Log("!lead from " .. name .. " refused: not in my group")
    return
  end
  if not UnitIsGroupLeader("player") then
    -- Only speak up if this is a group the helper set up; otherwise we're just
    -- a member of someone else's group and should stay out of it.
    if session and session.members[key] then
      Reply("I'm not the group leader, so I can't pass lead.")
    end
    Log("!lead from " .. name .. " ignored: this character is not group leader")
    return
  end
  -- Don't hand over until the whole group is in, or the group would fall
  -- apart when the helper leaves.
  local others = OthersInGroup()
  -- After a !reset the group is about the reset, not main + alt, so anyone
  -- in it can take lead straight away.
  local needed = resetUsedInGroup and 1 or db.groupSize
  if others < needed then
    Reply("Not yet: " .. others .. " of " .. db.groupSize
      .. " characters are in the group. Type !farm from your alt"
      .. ((session and session.code) and (" with code " .. session.code) or "")
      .. " and accept the invite, then !lead.")
    Log("!lead from " .. name .. " refused: only " .. others .. " in group")
    return
  end

  local target = unit or Ambiguate(name, "none")
  if not Call("Promote " .. name, PromoteFn, target) then return end

  -- Only leave once the game confirms the new leader.
  local tries = 0
  local function confirm()
    tries = tries + 1
    if UnitIsGroupLeader(target) or not UnitIsGroupLeader("player") then
      Reply("You're leader now. Leaving the group. Happy farming!")
      Log("Leader given to " .. name)
      if session then
        EndSession("leader given to " .. name)
      else
        busyLeaving = true
        Call("Leave group", LeaveFn)
        C_Timer.After(2, function() busyLeaving = false; StartNext() end)
      end
    elseif tries < 3 then
      Call("Promote " .. name .. " (retry)", PromoteFn, target)
      C_Timer.After(1, confirm)
    else
      Reply("Sorry, the game didn't let me pass lead. Try !lead again.")
      Print("Promote " .. name .. " did not take effect after 3 tries")
    end
  end
  C_Timer.After(1, confirm)
end

local function PartyMessage(msg)
  if IsInGroup() then pcall(SendChatMessage, "[Farm Reset] " .. msg, "PARTY") end
end

local function CmdReset(name, key, guid)
  if not FindGroupUnit(name, guid) and not InMyGroup(name) then
    Whisper(name, "Type !farm to get invited first, then !reset.")
    return
  end
  if not UnitIsGroupLeader("player") then
    if session and session.members[key] then
      Whisper(name, "I'm not the group leader, so I can't reset instances.")
    end
    Log("!reset from " .. name .. " ignored: this character is not group leader")
    return
  end
  if pendingReset then
    Whisper(name, "A reset is already counting down.")
    return
  end
  if not ResetInstances then
    Whisper(name, "Sorry, resetting instances isn't available to addons here.")
    return
  end
  local token = {}
  pendingReset = { name = name, key = key, token = token }
  resetUsedInGroup = true
  if session then session.startedAt = GetTime() end -- don't time out mid-countdown
  local delay = db.resetDelay
  PartyMessage("Resetting instances in " .. delay .. " seconds. Step outside the instance or log out.")
  Log("Reset requested by " .. name .. ", resetting in " .. delay .. "s")
  if delay > 15 then
    C_Timer.After(delay - 10, function()
      if pendingReset and pendingReset.token == token then
        PartyMessage("Resetting instances in 10 seconds.")
      end
    end)
  end
  C_Timer.After(delay, function()
    if not (pendingReset and pendingReset.token == token) then return end
    pendingReset = nil
    if not IsInGroup() or not UnitIsGroupLeader("player") then
      Log("Reset skipped: no longer leading the group")
      return
    end
    resetRequester = name
    resetReportUntil = GetTime() + 5
    if Call("Reset instances", ResetInstances) then
      PartyMessage(session and "Reset sent. Type !lead to take leader, or !cancel to end."
        or "Reset sent. Type !lead to take leader.")
      Log("Reset instances for " .. name)
    end
  end)
end

local function CmdCancel(name, key)
  if pendingReset and pendingReset.key == key then
    pendingReset = nil
    PartyMessage("Reset cancelled.")
    return
  end
  local pos = QueuePosition(key)
  if pos then
    table.remove(queue, pos)
    Whisper(name, "You've left the line.")
    return
  end
  if session and session.members[key] then
    for _, m in pairs(session.members) do
      if Key(m.name) ~= key then Whisper(m.name, "Session cancelled by " .. name .. ".") end
    end
    Whisper(name, "Session cancelled.")
    EndSession("cancelled by " .. name)
    return
  end
  Whisper(name, "You're not in line or in my group.")
end

local function CmdHelp(name)
  Whisper(name, "Type !farm on your main and accept the invite, then !farm on your alt. "
    .. "Then type !lead and I'll make you leader and leave. Use !farm <code> on both "
    .. "characters to make sure nobody else joins. !cancel to stop.")
  Whisper(name, "Once in my group, type !reset and I'll reset instances "
    .. db.resetDelay .. " seconds later. Be outside the instance by then.")
end

------------------------------------------------------------------------
-- Coordination between helpers
------------------------------------------------------------------------

local function MyKey()
  return Key(UnitName("player"))
end

local function SendComm(msg)
  if C_ChatInfo and C_ChatInfo.SendAddonMessage and IsInGuild() then
    pcall(C_ChatInfo.SendAddonMessage, COMM_PREFIX, msg, "GUILD")
  end
end

-- Helpers seen in the last 30 minutes, including this one.
IsLeadHelper = function()
  local me, now = MyKey(), GetTime()
  for k, at in pairs(knownHelpers) do
    if now - at < 1800 and k < me then return false end
  end
  return true
end

-- Lower is better. nil means "don't answer at all".
ClaimScore = function(cmd, key, code)
  local mine = (session and session.members[key]) or QueuePosition(key)
  if mine then return 0 end -- it's my player: always mine
  if cmd == "lead" or cmd == "cancel" or cmd == "reset" then
    return 90 -- not mine; answer only if no helper owns them
  end
  if cmd == "help" then return 10 end
  -- !farm
  if InDungeon() then
    return 85 -- inside a dungeon; answer only if nobody else can
  end
  if not session and IsInGroup() and not busyLeaving then
    return 80 -- busy in another group; answer only if nobody else can
  end
  if session and session.code == code and MemberCount() < db.groupSize then
    return 1 -- waiting for exactly this alt
  end
  if not session and not busyLeaving then return 2 end -- free
  return 20 + #queue -- would have to queue them
end

local function Winner(claims)
  local bestKey, bestScore
  for k, score in pairs(claims) do
    if not bestScore or score < bestScore or (score == bestScore and k < bestKey) then
      bestKey, bestScore = k, score
    end
  end
  return bestKey
end

local function GetVote(voteKey)
  local vote = pendingVotes[voteKey]
  if not vote then
    vote = { claims = {} }
    pendingVotes[voteKey] = vote
    C_Timer.After(CLAIM_WINDOW, function()
      pendingVotes[voteKey] = nil
      if vote.run and Winner(vote.claims) == MyKey() then
        local ok, err = pcall(vote.run)
        if not ok then Print("error: " .. tostring(err)) end
      end
    end)
  end
  return vote
end

StartVote = function(voteKey, score, run)
  local vote = GetVote(voteKey)
  vote.run = run
  vote.claims[MyKey()] = score
  SendComm("C|" .. score .. "|" .. voteKey)
end

local function OnAddonMessage(prefix, msg, channel, sender)
  if prefix ~= COMM_PREFIX or channel ~= "GUILD" then return end
  if IsSecret(msg) or IsSecret(sender) then return end
  local helper = Key(sender)
  if helper == MyKey() then return end
  knownHelpers[helper] = GetTime()
  local score, voteKey = msg:match("^C|(%d+)|(.+)$")
  if score then
    GetVote(voteKey).claims[helper] = tonumber(score)
  end
end

local function HandleChat(text, sender, source, guid)
  if not db.enabled then return end
  if IsSecret(text) or IsSecret(sender) then return end
  if not text or not sender then return end

  local cmd, arg = text:lower():match("^%s*!(%a+)%s*(%S*)")
  if not cmd then return end
  if cmd ~= "farm" and cmd ~= "lead" and cmd ~= "cancel" and cmd ~= "help"
      and cmd ~= "reset" then return end

  local key = Key(sender)
  if IsMe(sender, guid) then return end

  -- Who may use it: guild chat is guild by definition; party chat only from
  -- session members; whispers from guild members unless opened up.
  if source == "party" then
    -- Party chat: our own session's players, or anyone in a group this
    -- character leads (for example one put together by hand).
    if not (session and session.members[key])
        and not (IsInGroup() and UnitIsGroupLeader("player")) then
      Log("Ignored !" .. cmd .. " in party from " .. sender .. ": I don't lead this group")
      return
    end
  elseif source == "whisper" and not db.allowNonGuild
      and not (session and session.members[key]) and not InMyGroup(sender)
      and not IsGuildMember(sender) then
    Log("Ignored !" .. cmd .. " from " .. sender .. " (not in guild)")
    return
  end

  -- Incoming limits: a short cooldown between commands, and a mute for
  -- players who keep sending them.
  local now = GetTime()
  Log("Got !" .. cmd .. " by " .. source .. " from " .. sender)
  if mutedUntil[key] and now < mutedUntil[key] then
    Log("  ignored: " .. sender .. " is muted for spam")
    return
  end
  if lastCmd[key] and now - lastCmd[key] < db.cooldown then
    Log("  ignored: cooldown (" .. db.cooldown .. "s between commands)")
    return
  end
  local times = {}
  for _, at in ipairs(recentCmds[key] or {}) do
    if now - at < 60 then table.insert(times, at) end
  end
  table.insert(times, now)
  recentCmds[key] = times
  if #times > db.spamLimit then
    mutedUntil[key] = now + db.muteTime
    recentCmds[key] = nil
    if source ~= "guild" or IsLeadHelper() then
      Whisper(sender, "Too many requests. I'll ignore you for "
        .. math.floor(db.muteTime / 60) .. " minutes.")
    end
    Log("Muted " .. sender .. " for spamming")
    return
  end
  lastCmd[key] = now

  local code = arg ~= "" and arg:sub(1, 12) or nil
  local function run()
    if cmd == "farm" then
      CmdFarm(sender, key, code)
    elseif cmd == "lead" then
      CmdLead(sender, key, guid, source)
    elseif cmd == "reset" then
      CmdReset(sender, key, guid)
    elseif cmd == "cancel" then
      CmdCancel(sender, key)
    else
      CmdHelp(sender)
    end
  end

  if source == "guild" and db.coordinate then
    StartVote(key .. ":" .. cmd .. ":" .. (code or ""), ClaimScore(cmd, key, code), run)
  else
    run()
  end
end

------------------------------------------------------------------------
-- Invite results and housekeeping
------------------------------------------------------------------------

local function InviteFailed(shortName, reason)
  if not session then return end
  local key = shortName:lower()
  local member = session.members[key]
  if not member then return end
  RemoveFromSession(key)
  if reason == "inGroup" then
    Whisper(member.name, "You're already in a group. Leave it and type !farm again.")
  elseif reason == "declined" then
    Whisper(member.name, "Invite declined. Type !farm if you want another.")
  elseif reason == "timeout" then
    Whisper(member.name, "Your invite timed out. Type !farm to try again.")
  end
  Log("Invite to " .. member.name .. " failed (" .. reason .. ")")
  if MemberCount() == 0 then
    EndSession("nobody left in the session")
  else
    FillFromQueue()
  end
end

local function OnSystemMessage(msg)
  if IsSecret(msg) then return end
  -- Pass reset results ("X has been reset.", "Cannot reset X...") to the group.
  if resetRequester and GetTime() < resetReportUntil and IsResetResult(msg) then
    PartyMessage(msg)
    return
  end
  if not session then return end
  for _, f in ipairs(SYSTEM_FAILS) do
    local who = f.pattern and msg:match(f.pattern)
    if who then
      InviteFailed(Ambiguate(who, "none"), f.reason)
      return
    end
  end
  local joined = JOINED_PATTERN and msg:match(JOINED_PATTERN)
  if joined then
    local m = session.members[Ambiguate(joined, "none"):lower()]
    if m then m.joined = true end
  end
end

local function OnRosterUpdate()
  if not IsInGroup() then resetUsedInGroup = false end
  if not session or busyLeaving then return end
  -- If everyone who had joined has left again, the session is over.
  local anyJoined, anyHere = false, false
  for _, m in pairs(session.members) do
    if m.joined then
      anyJoined = true
      if InMyGroup(m.name) then anyHere = true end
    end
  end
  if anyJoined and not anyHere then
    EndSession("players left the group")
  end
end

local function Tick()
  if busyLeaving then return end
  if not session then
    StartNext() -- picks up the line if the helper was busy earlier
    return
  end
  local now = GetTime()
  for key, m in pairs(session.members) do
    if not m.joined and InMyGroup(m.name) then m.joined = true end
    if not m.joined and now - m.invitedAt > db.inviteTimeout then
      InviteFailed(key, "timeout")
      if not session then return end
    end
  end
  if session and now - session.startedAt > db.sessionTimeout then
    for _, m in pairs(session.members) do
      Whisper(m.name, "Time's up for this group. Type !farm to start again.")
    end
    EndSession("timed out")
  end
end

------------------------------------------------------------------------
-- Events
------------------------------------------------------------------------

-- Battle.net whispers name the account, not the character. Look up which
-- character the friend is playing so the command works the same way.
local function BNetCharacter(bnSenderID)
  if not bnSenderID or not C_BattleNet or not C_BattleNet.GetAccountInfoByID then return nil end
  local ok, info = pcall(C_BattleNet.GetAccountInfoByID, bnSenderID)
  local game = ok and info and info.gameAccountInfo
  if not game or not game.characterName or game.characterName == "" then return nil end
  if game.realmName and game.realmName ~= "" then
    return game.characterName .. "-" .. game.realmName:gsub("%s", "")
  end
  return game.characterName
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("CHAT_MSG_WHISPER")
frame:RegisterEvent("CHAT_MSG_BN_WHISPER")
frame:RegisterEvent("CHAT_MSG_GUILD")
frame:RegisterEvent("CHAT_MSG_PARTY")
frame:RegisterEvent("CHAT_MSG_PARTY_LEADER")
-- Typing /p in a raid group, or in a group the game treats as an instance
-- group, arrives as raid or instance chat instead of party chat.
frame:RegisterEvent("CHAT_MSG_RAID")
frame:RegisterEvent("CHAT_MSG_RAID_LEADER")
frame:RegisterEvent("CHAT_MSG_INSTANCE_CHAT")
frame:RegisterEvent("CHAT_MSG_INSTANCE_CHAT_LEADER")
frame:RegisterEvent("CHAT_MSG_SYSTEM")
frame:RegisterEvent("GROUP_ROSTER_UPDATE")
frame:RegisterEvent("CHAT_MSG_ADDON")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")

frame:SetScript("OnEvent", function(_, event, ...)
  local arg1, arg2, arg3, arg4 = ...
  local bnSenderID = select(13, ...)
  local senderGuid = event:find("^CHAT_MSG_") and select(12, ...) or nil
  if event == "ADDON_LOADED" then
    if arg1 ~= ADDON then return end
    FarmResetDB = FarmResetDB or {}
    for k, v in pairs(DEFAULTS) do
      if FarmResetDB[k] == nil then FarmResetDB[k] = v end
    end
    FarmResetDB.verbose = nil -- replaced by debug (off by default)
    db = FarmResetDB
    return
  end
  if not db then return end

  -- In combat the game hides chat contents from addons (they arrive as
  -- "secret" values that can't be read or compared). Skip those messages
  -- quietly instead of erroring; players can repeat the command afterwards.
  if event:find("^CHAT_MSG_") then
    if (InCombatLockdown and InCombatLockdown()) or IsSecret(arg1) or IsSecret(arg2)
        or IsSecret(arg4) then
      if not combatNoticeShown then
        combatNoticeShown = true
        if InCombatLockdown and InCombatLockdown() then
          Log("In combat: chat can't be read by addons, so commands are ignored until combat ends.")
        else
          Log("Chat is hidden from addons right now (for example inside an instance), so commands are ignored.")
        end
      end
      return
    end
  end
  if event == "PLAYER_REGEN_ENABLED" then
    combatNoticeShown = false
    return
  end

  local ok, err = pcall(function()
    if event == "PLAYER_LOGIN" then
      if IsInGuild() and C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() end
      C_Timer.NewTicker(5, Tick)
      if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        C_ChatInfo.RegisterAddonMessagePrefix(COMM_PREFIX)
      end
      Log("loaded (" .. (db.enabled and "on" or "off") .. "). Type /farmreset for options.")
    elseif event == "CHAT_MSG_WHISPER" then
      HandleChat(arg1, arg2, "whisper", senderGuid)
    elseif event == "CHAT_MSG_BN_WHISPER" then
      local char = BNetCharacter(bnSenderID)
      if char then HandleChat(arg1, char, "whisper") end
    elseif event == "CHAT_MSG_GUILD" then
      HandleChat(arg1, arg2, "guild", senderGuid)
    elseif event == "CHAT_MSG_PARTY" or event == "CHAT_MSG_PARTY_LEADER"
        or event == "CHAT_MSG_RAID" or event == "CHAT_MSG_RAID_LEADER"
        or event == "CHAT_MSG_INSTANCE_CHAT" or event == "CHAT_MSG_INSTANCE_CHAT_LEADER" then
      HandleChat(arg1, arg2, "party", senderGuid)
    elseif event == "CHAT_MSG_SYSTEM" then
      OnSystemMessage(arg1)
    elseif event == "GROUP_ROSTER_UPDATE" then
      OnRosterUpdate()
    elseif event == "CHAT_MSG_ADDON" then
      OnAddonMessage(arg1, arg2, arg3, arg4)
    end
  end)
  if not ok then Print("error: " .. tostring(err)) end
end)

------------------------------------------------------------------------
-- Slash commands
------------------------------------------------------------------------

local function OnOff(v) return v and "on" or "off" end

local function ShowStatus()
  Print("helper is " .. OnOff(db.enabled)
    .. ", guild only " .. OnOff(not db.allowNonGuild)
    .. ", group size " .. db.groupSize
    .. ", invite timeout " .. db.inviteTimeout .. "s"
    .. ", session timeout " .. db.sessionTimeout .. "s"
    .. ", cooldown " .. db.cooldown .. "s, spam limit " .. db.spamLimit .. "/min"
    .. ", reset delay " .. db.resetDelay .. "s")
  local inside, where = InDungeon()
  if inside then
    Print("inside " .. where .. ": not sending invites until you're outside")
  end
  if session then
    local names = {}
    for _, m in pairs(session.members) do
      table.insert(names, m.name .. (m.joined and "" or " (invited)"))
    end
    Print("current group" .. (session.code and (" [code " .. session.code .. "]") or "") .. ": " .. table.concat(names, ", "))
  elseif IsInGroup() then
    local names = {}
    for i = 1, 4 do
      local n = UnitName("party" .. i)
      if n and not IsSecret(n) then table.insert(names, n) end
    end
    Print("in a group set up by hand (" .. (UnitIsGroupLeader("player") and "you lead it" or "you're not leader")
      .. "): " .. table.concat(names, ", ") .. ". !lead and !reset work here if you're leader.")
  else
    Print("no active group")
  end
  local others = {}
  for k, at in pairs(knownHelpers) do
    if GetTime() - at < 1800 then table.insert(others, k) end
  end
  Print("other helpers seen recently: " .. (#others > 0 and table.concat(others, ", ") or "none"))
  if #queue > 0 then
    local names = {}
    for i, e in ipairs(queue) do names[i] = i .. ". " .. e.name .. (e.code and (" [" .. e.code .. "]") or "") end
    Print("line: " .. table.concat(names, ", "))
  end
end

SLASH_FARMRESET1 = "/farmreset"
SLASH_FARMRESET2 = "/fr"
SlashCmdList.FARMRESET = function(input)
  local cmd, rest = (input or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
  local num = tonumber(rest)
  if cmd == "on" then
    db.enabled = true
    Print("on")
    StartNext()
  elseif cmd == "off" then
    db.enabled = false
    Print("off. The current group and line are kept; use /farmreset clear to drop them.")
  elseif cmd == "guildonly" and (rest == "on" or rest == "off") then
    db.allowNonGuild = rest == "off"
    Print("guild only " .. OnOff(not db.allowNonGuild))
  elseif cmd == "size" and num and num >= 1 and num <= 4 then
    db.groupSize = math.floor(num)
    Print("group size " .. db.groupSize)
  elseif cmd == "invitetimeout" and num and num >= 30 then
    db.inviteTimeout = num
    Print("invite timeout " .. num .. "s")
  elseif cmd == "timeout" and num and num >= 60 then
    db.sessionTimeout = num
    Print("session timeout " .. num .. "s")
  elseif cmd == "cooldown" and num and num >= 0 then
    db.cooldown = num
    Print("command cooldown " .. num .. "s")
  elseif cmd == "spamlimit" and num and num >= 2 then
    db.spamLimit = math.floor(num)
    Print("spam limit " .. db.spamLimit .. " commands a minute")
  elseif cmd == "resetdelay" and num and num >= 5 then
    db.resetDelay = num
    Print("reset delay " .. num .. "s")
  elseif cmd == "mutetime" and num and num >= 0 then
    db.muteTime = num
    Print("spammers ignored for " .. num .. "s")
  elseif cmd == "unmute" then
    wipe(mutedUntil)
    Print("unmuted everyone")
  elseif cmd == "coordinate" and (rest == "on" or rest == "off") then
    db.coordinate = rest == "on"
    Print("sharing guild requests with other helpers " .. rest)
  elseif (cmd == "debug" or cmd == "verbose") and (rest == "on" or rest == "off") then
    db.debug = rest == "on"
    Print("debug messages " .. rest)
  elseif cmd == "clear" then
    wipe(queue)
    if session then EndSession("cleared by you") end
    Print("cleared the group and the line")
  elseif cmd == "check" then
    Print("InviteUnit " .. (InviteFn and "found" or "MISSING")
      .. ", PromoteToLeader " .. (PromoteFn and "found" or "MISSING")
      .. ", LeaveParty " .. (LeaveFn and "found" or "MISSING")
      .. ", guild roster " .. GetNumGuildMembers())
  elseif cmd == "status" or cmd == "" then
    ShowStatus()
    if cmd == "" then
      Print("/farmreset on | off | status | clear | guildonly on|off | size 1-4 | timeout <sec> | invitetimeout <sec> | cooldown <sec> | spamlimit <n> | mutetime <sec> | resetdelay <sec> | unmute | coordinate on|off | debug on|off | check")
    end
  else
    Print("unknown option. Type /farmreset for the list.")
  end
end
