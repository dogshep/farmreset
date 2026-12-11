-- Farm Reset: step 1 test build.
-- Goal: prove that on WoW: Forever an addon can, in response to a chat message,
--   1) invite a player, 2) promote them to leader, 3) leave the group.
-- Everything else (queue, farm codes, timeouts, settings) comes in step 2.

local ADDON = ...
local PREFIX = "|cff33ff99Farm Reset|r: "

local enabled = true

local function Print(msg)
  DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. tostring(msg))
end

-- Prefer the C_PartyInfo versions; fall back to the old globals if a client lacks them.
local InviteFn  = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
local PromoteFn = (C_PartyInfo and C_PartyInfo.PromoteToLeader) or PromoteToLeader
local LeaveFn   = (C_PartyInfo and C_PartyInfo.LeaveParty) or LeaveParty

-- Calls fn in protected mode and reports what happened, so the test shows
-- exactly which step the game blocks, if any.
local function Try(label, fn, ...)
  if not fn then
    Print(label .. ": FAILED (function not available on this client)")
    return false
  end
  local ok, err = pcall(fn, ...)
  if ok then
    Print(label .. ": ok")
  else
    Print(label .. ": FAILED (" .. tostring(err) .. ")")
  end
  return ok
end

local function IsSecret(v)
  return issecretvalue and issecretvalue(v) or false
end

local function Whisper(target, msg)
  pcall(SendChatMessage, "[Farm Reset] " .. msg, "WHISPER", nil, target)
end

-- Is the named player in our party right now?
local function InMyGroup(name)
  if UnitInParty(name) or UnitInRaid(name) then return true end
  local short = Ambiguate(name, "none")
  return UnitInParty(short) or UnitInRaid(short)
end

-- Guild-only check for whispers. Guild chat senders are guild members by definition.
local function IsGuildMember(name)
  if not IsInGuild() then return false end
  local short = Ambiguate(name, "none")
  local total = GetNumGuildMembers()
  for i = 1, total do
    local member = GetGuildRosterInfo(i)
    if member and (member == name or Ambiguate(member, "none") == short) then
      return true
    end
  end
  return false
end

local function HandleCommand(text, sender, fromGuild)
  if not enabled then return end
  if IsSecret(text) or IsSecret(sender) then return end
  local cmd = text:lower():match("^%s*(!%a+)")
  if cmd ~= "!farm" and cmd ~= "!lead" then return end

  if not fromGuild and not IsGuildMember(sender) then
    Print("Ignored " .. cmd .. " from " .. sender .. " (not in guild)")
    return
  end

  if cmd == "!farm" then
    if InMyGroup(sender) then
      Whisper(sender, "You're already in my group.")
      return
    end
    if Try("Invite " .. sender, InviteFn, sender) then
      Whisper(sender, "Invite sent. Type !farm from your alt next, then !lead.")
    end
  elseif cmd == "!lead" then
    if not InMyGroup(sender) then
      Whisper(sender, "You need to be in my group first. Type !farm.")
      return
    end
    if Try("Promote " .. sender, PromoteFn, sender) then
      Whisper(sender, "You're leader now. Leaving the group. Happy farming!")
      -- Short delay so the promotion lands before we leave.
      C_Timer.After(1, function()
        Try("Leave group", LeaveFn)
      end)
    end
  end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("CHAT_MSG_WHISPER")
frame:RegisterEvent("CHAT_MSG_GUILD")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function(_, event, text, sender)
  if event == "PLAYER_LOGIN" then
    if IsInGuild() and C_GuildInfo and C_GuildInfo.GuildRoster then
      C_GuildInfo.GuildRoster() -- ask the server for a fresh roster
    end
    Print("test build loaded. Type /farmreset for options.")
    return
  end
  local ok, err = pcall(HandleCommand, text, sender, event == "CHAT_MSG_GUILD")
  if not ok then Print("error: " .. tostring(err)) end
end)

SLASH_FARMRESET1 = "/farmreset"
SlashCmdList.FARMRESET = function(arg)
  arg = (arg or ""):lower():match("^%s*(%S*)")
  if arg == "on" then
    enabled = true
    Print("enabled")
  elseif arg == "off" then
    enabled = false
    Print("disabled")
  elseif arg == "check" then
    Print("InviteUnit: " .. (InviteFn and "found" or "MISSING"))
    Print("PromoteToLeader: " .. (PromoteFn and "found" or "MISSING"))
    Print("LeaveParty: " .. (LeaveFn and "found" or "MISSING"))
    Print("In guild: " .. tostring(IsInGuild()) .. ", roster size: " .. tostring(GetNumGuildMembers()))
  else
    Print("status: " .. (enabled and "on" or "off"))
    Print("/farmreset on | off | check")
  end
end
