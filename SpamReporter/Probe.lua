-- SpamReporter 0.1.0-beta1: the probe build.
-- It answers four questions in game before the real add-on is built:
--   1. Can an add-on open Blizzard's report window, filled in for one chat line, the way Blizzard's own chat "report"
--      link does (ReportFrame:InitiateReport -> SetAttribute("initiate_report"))? Does the window stay untainted, so
--      that the player's own Send click is not blocked?
--   2. Does that work in combat?
--   3. How long does a chat lineID stay valid (C_ChatInfo.IsValidChatLine): for a time, or for a number of lines?
--   4. Does chat text reach add-ons readable on WoW Forever (secret values, chat messaging lockdown), and which
--      channel names does Forever use?
-- It hides nothing, sends nothing and never touches Blizzard's report window except through InitiateReport.
-- What it learns is kept in SpamReporterDB.probe.
-- Commands: /srep (summary), /srep lines, /srep open [n], /srep guid [n], /srep taint, /srep reset

local ADDON = ...
local VERSION = C_AddOns.GetAddOnMetadata(ADDON, "Version")
local PREFIX = "|cff33ff99SpamReporter|r "

local CHAT_EVENTS = { "CHAT_MSG_CHANNEL", "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_WHISPER" }
local MAX_LIVE = 400    -- lines watched for validity at once
local MAX_LIST = 200    -- entries kept in each saved list
local MAX_RECENT = 30   -- other players' lines that /srep lines offers

-- The report window's fields that Blizzard's Send reads. If an add-on wrote any of them, Send would be blocked.
local REPORT_FIELDS = { "reportInfo", "reportPlayerLocation", "playerName", "selectedMajorType", "minorCategoryFlags" }

local P                 -- SpamReporterDB.probe
local live = {}         -- lines still valid, oldest first
local recent = {}       -- other players' newest lines, newest last; kept after they expire
local latestLineID = 0
local floor = math.floor

local function Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. msg)
end

local function Push(list, item, max)
	list[#list + 1] = item
	if #list > max then
		table.remove(list, 1)
	end
end

local function Now()
	return date("%Y-%m-%d %H:%M:%S")
end

local function Escape(text)
	return (text:gsub("|", "||"))
end

local COUNTERS = { "sessions", "linesSeen", "readable", "secret", "inLockdown", "validAtEvent", "invalidAtEvent",
	"blockedCount" }

local function InitDB()
	SpamReporterDB = SpamReporterDB or {}
	local db = SpamReporterDB
	local _, build, _, interface = GetBuildInfo()
	db.stamp = { version = VERSION, build = build, interface = interface, loaded = Now() }
	db.probe = db.probe or {}
	P = db.probe
	for _, key in ipairs(COUNTERS) do
		P[key] = P[key] or 0
	end
	P.channels = P.channels or {}
	P.lifetimes = P.lifetimes or {}
	P.longestValid = P.longestValid or { age = 0, idDelta = 0 }
	P.opens = P.opens or {}
	P.results = P.results or {}
	P.blocked = P.blocked or {}
	P.sessions = P.sessions + 1
	P.hasIsSecureVariable = issecurevariable ~= nil
	P.reportFrameLoaded = ReportFrame ~= nil
end

local function TaintState()
	if not issecurevariable then
		return "unknown (no issecurevariable)"
	end
	local bad = {}
	for _, key in ipairs(REPORT_FIELDS) do
		local secure, by = issecurevariable(ReportFrame, key)
		if not secure then
			bad[#bad + 1] = key .. " by " .. tostring(by)
		end
	end
	if #bad == 0 then
		return "clean"
	end
	return "TAINTED: " .. table.concat(bad, ", ")
end

local function OnChat(event, text, sender, _, _, _, _, zoneChannelID, _, channelBaseName, _, lineID, guid)
	P.linesSeen = P.linesSeen + 1
	if lineID > latestLineID then
		latestLineID = lineID
	end
	if C_ChatInfo.InChatMessagingLockdown() then
		P.inLockdown = P.inLockdown + 1
	end
	local textOK, senderOK, guidOK = canaccessvalue(text), canaccessvalue(sender), canaccessvalue(guid)
	if textOK and senderOK and guidOK then
		P.readable = P.readable + 1
	else
		P.secret = P.secret + 1
	end
	if C_ChatInfo.IsValidChatLine(lineID) then
		P.validAtEvent = P.validAtEvent + 1
	else
		P.invalidAtEvent = P.invalidAtEvent + 1
	end

	local chan
	if event == "CHAT_MSG_CHANNEL" then
		chan = channelBaseName
		local key = channelBaseName .. " [zoneChannelID " .. zoneChannelID .. "]"
		P.channels[key] = (P.channels[key] or 0) + 1
	else
		chan = event:sub(10)
	end

	local now = GetTime()
	live[#live + 1] = { id = lineID, t = now, chan = chan }
	if #live > MAX_LIVE then
		table.remove(live, 1)   -- still valid; the ticker has already counted its age in longestValid
	end

	if senderOK and guidOK and guid ~= UnitGUID("player") then
		Push(recent, { id = lineID, t = now, chan = chan, sender = sender, guid = guid,
			text = textOK and text:sub(1, 60) or "(text not readable)" }, MAX_RECENT)
	end
end

local function CheckLines()
	local now = GetTime()
	local i = 1
	while i <= #live do
		local e = live[i]
		if C_ChatInfo.IsValidChatLine(e.id) then
			i = i + 1
		else
			Push(P.lifetimes, { age = floor(now - e.t), idDelta = latestLineID - e.id, chan = e.chan }, MAX_LIST)
			table.remove(live, i)
		end
	end
	local oldest = live[1]
	if oldest then
		local age = floor(now - oldest.t)
		if age > P.longestValid.age then
			P.longestValid = { age = age, idDelta = latestLineID - oldest.id, chan = oldest.chan }
		end
	end
end

local function OpenReport(index, how)
	local e = recent[#recent + 1 - index]
	if not e then
		Print("There is no line " .. index .. ". /srep lines lists them.")
		return
	end
	local rec = { at = Now(), how = how, chan = e.chan, age = floor(GetTime() - e.t), idDelta = latestLineID - e.id,
		valid = C_ChatInfo.IsValidChatLine(e.id), combat = InCombatLockdown(),
		lockdown = C_ChatInfo.InChatMessagingLockdown(), blockedBefore = P.blockedCount }
	local location
	if how == "line" then
		location = PlayerLocation:CreateFromChatLineID(e.id)
		if rec.valid then
			local lineGUID = C_ChatInfo.GetChatLineSenderGUID(e.id)
			rec.lineGUIDMatches = canaccessvalue(lineGUID) and lineGUID == e.guid
		end
	else
		location = PlayerLocation:CreateFromGUID(e.guid)
	end
	rec.canReport = C_ReportSystem.CanReportPlayer(location)

	-- Blizzard's own chat "report" link (ItemRefHandlers.lua, LinkTypes.ReportCensoredMessage) does the same.
	local reportInfo = ReportInfo:CreateReportInfoFromType(Enum.ReportType.Chat)
	reportInfo:SetReportTarget(e.guid)
	ReportFrame:InitiateReport(reportInfo, e.sender, location)

	rec.shown = ReportFrame:IsShown()
	rec.taint = TaintState()
	rec.blockedAfter = P.blockedCount
	Push(P.opens, rec, MAX_LIST)
	Print(("Opened by %s: window %s, combat %s, line valid %s, CanReportPlayer %s, report window %s."):format(
		how == "line" and "chat line" or "GUID", rec.shown and "SHOWN" or "NOT shown", tostring(rec.combat),
		tostring(rec.valid), tostring(rec.canReport), rec.taint))
	if rec.blockedAfter > rec.blockedBefore then
		Print("A blocked action was reported while opening it.")
	end
	Print("Press Send only if this player really is a spammer. Otherwise close the window.")
end

local function ListLines()
	if #recent == 0 then
		Print("No lines from other players yet.")
		return
	end
	local now = GetTime()
	for i = 1, math.min(10, #recent) do
		local e = recent[#recent + 1 - i]
		Print(("%d. %ds ago, %s, %s%s: %s"):format(i, floor(now - e.t), e.chan, e.sender,
			C_ChatInfo.IsValidChatLine(e.id) and "" or " (line expired)", Escape(e.text)))
	end
end

local function Summary()
	Print(("%s on client %s. Chat lines seen: %d (readable %d, secret %d, in chat lockdown %d; valid when they arrived %d, not valid %d)."):format(
		VERSION, SpamReporterDB.stamp.build, P.linesSeen, P.readable, P.secret, P.inLockdown, P.validAtEvent,
		P.invalidAtEvent))
	local n = #P.lifetimes
	if n > 0 then
		local ages, deltas = {}, {}
		for i, l in ipairs(P.lifetimes) do
			ages[i], deltas[i] = l.age, l.idDelta
		end
		table.sort(ages)
		table.sort(deltas)
		Print(("Line IDs expired: %d. Age when found expired: %d-%ds (median %ds). Lines after it: %d-%d (median %d)."):format(
			n, ages[1], ages[n], ages[floor((n + 1) / 2)], deltas[1], deltas[n], deltas[floor((n + 1) / 2)]))
	else
		Print("No line ID has expired yet.")
	end
	Print(("Longest still valid: %ds, %d lines after it. Watching %d lines now."):format(
		P.longestValid.age, P.longestValid.idDelta, #live))
	local chans = {}
	for key, count in pairs(P.channels) do
		chans[#chans + 1] = key .. " x" .. count
	end
	table.sort(chans)
	Print("Channels: " .. (#chans > 0 and table.concat(chans, "; ") or "none yet"))
	Print(("Report windows opened: %d. Reports sent: %d. Blocked actions (any add-on): %d."):format(
		#P.opens, #P.results, P.blockedCount))
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(self, event, ...)
	if event == "ADDON_LOADED" then
		if (...) ~= ADDON then
			return
		end
		self:UnregisterEvent("ADDON_LOADED")
		InitDB()
		for _, chatEvent in ipairs(CHAT_EVENTS) do
			self:RegisterEvent(chatEvent)
		end
		self:RegisterEvent("REPORT_PLAYER_RESULT")
		self:RegisterEvent("ADDON_ACTION_BLOCKED")
		self:RegisterEvent("ADDON_ACTION_FORBIDDEN")
		C_Timer.NewTicker(5, CheckLines)
	elseif event == "REPORT_PLAYER_RESULT" then
		local result, reportType = ...
		Push(P.results, { at = Now(), result = result, reportType = reportType, taint = TaintState() }, MAX_LIST)
		Print(("Report sent: result %s, report type %s."):format(tostring(result), tostring(reportType)))
	elseif event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
		local addon, func = ...
		P.blockedCount = P.blockedCount + 1
		Push(P.blocked, { at = Now(), event = event, addon = tostring(addon), func = tostring(func),
			combat = InCombatLockdown(), reportShown = ReportFrame:IsShown() }, MAX_LIST)
	else
		OnChat(event, ...)
	end
end)

SLASH_SPAMREPORTER1 = "/srep"
SLASH_SPAMREPORTER2 = "/spamreporter"
SlashCmdList.SPAMREPORTER = function(msg)
	local cmd, arg = msg:match("^%s*(%S*)%s*(.-)%s*$")
	cmd = cmd:lower()
	local n = tonumber(arg) or 1
	if cmd == "lines" then
		ListLines()
	elseif cmd == "open" then
		OpenReport(n, "line")
	elseif cmd == "guid" then
		OpenReport(n, "guid")
	elseif cmd == "taint" then
		Print("Report window: " .. TaintState())
	elseif cmd == "reset" then
		SpamReporterDB.probe = nil
		InitDB()
		Print("Probe data cleared.")
	else
		Summary()
	end
end
