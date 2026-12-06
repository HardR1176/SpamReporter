-- SpamReporter: the lists of caught players, the log, ignoring, and opening Blizzard's report window.
-- Add-ons cannot send reports (C_ReportSystem.SendReport is Blizzard's alone). Report opens Blizzard's own window the
-- way its chat "report" link does (ReportFrame:InitiateReport), and the player presses Report there. Nothing here
-- writes into Blizzard's window, not even the details box: text an add-on puts there is tainted, Send copies it into
-- reportInfo.comment, and the game refuses the report (seen 2026-12-05, beta5's taint check named reportInfo.comment).
local _, ns = ...

local MAX_ROWS = 300
local MAX_LOG = 500

function ns.Log(entry)
	entry.at = time()
	local log = ns.db.log
	log[#log + 1] = entry
	if #log > MAX_LOG then
		table.remove(log, 1)
	end
	ns.Fire("LOG_CHANGED")
end

function ns.FindRow(kind, sender)
	for i, row in ipairs(ns.db.rows) do
		if row.kind == kind and row.sender == sender then
			return row, i
		end
	end
end

function ns.RowsOfKind(kind)
	local out = {}
	for _, row in ipairs(ns.db.rows) do
		if row.kind == kind then
			out[#out + 1] = row
		end
	end
	return out
end

function ns.CountNew()
	local n = 0
	for _, row in ipairs(ns.db.rows) do
		if row.new then
			n = n + 1
		end
	end
	return n
end

-- Ignored: on the add-on's own list (every character).
function ns.IsIgnored(sender)
	return ns.db.blocked[sender] ~= nil
end

function ns.Caught(d, sender, guid, text, lineID, chan)
	local shown = ns.DisplayText(text)
	ns.db.stats.caught = ns.db.stats.caught + 1
	-- today's catches, by hour (hc[1] = 0:00-0:59) and by kind: the Waiting overview's chart and cards
	local day = ns.Day()
	day.c = (day.c or 0) + 1
	day.hc = day.hc or {}
	local hour = date("*t").hour + 1
	day.hc[hour] = (day.hc[hour] or 0) + 1
	day.k = day.k or {}
	day.k[d.kind] = (day.k[d.kind] or 0) + 1
	if d.queue then
		local row = ns.FindRow(d.kind, sender)
		if row then
			row.count = row.count + 1
			row.last = time()
		else
			row = { kind = d.kind, sender = sender, first = time(), last = time(), count = 1 }
			table.insert(ns.db.rows, row)
			if #ns.db.rows > MAX_ROWS then
				table.remove(ns.db.rows, 1)
			end
		end
		row.guid, row.lineID, row.chan, row.text = guid, lineID, chan, shown:sub(1, 255)
		row.reason = d.reason or row.reason
		row.new = true
	end
	ns.Log({ sender = sender, kind = d.kind, reason = d.reason, chan = chan, text = shown:sub(1, 120),
		action = d.queue and "listed" or "hidden" })
	if ns.KindSettings(d.kind).autoIgnore then
		ns.Ignore(sender, true)
	end
	if d.queue then
		ns.Fire("ROWS_CHANGED", true)
	end
end

-- Ignoring. The game's own ignore list is short and belongs to one character, so it is not used: the add-on keeps its
-- own list for the whole account (db.blocked: [name] = when ignored) and hides those players' messages on every
-- character. With auto-unignore on (Settings), a player comes off it unignoreHours after being ignored.
function ns.Ignore(sender, auto)
	if ns.db.blocked[sender] then
		return
	end
	ns.db.blocked[sender] = time()
	ns.db.stats.ignored = ns.db.stats.ignored + 1
	ns.Log({ sender = sender, action = auto and "auto-ignored" or "ignored" })
	ns.Fire("ROWS_CHANGED")
	ns.Fire("SETTINGS_CHANGED")
end

function ns.Unignore(sender)
	ns.db.blocked[sender] = nil
end

function ns.BlockedCount()
	local n = 0
	for _ in pairs(ns.db.blocked) do
		n = n + 1
	end
	return n
end

-- Auto-unignore: off the list unignoreHours after being ignored.
function ns.ExpireIgnores()
	if not ns.settings.autoUnignore then
		return
	end
	local limit = time() - ns.settings.unignoreHours * 3600
	local due = {}
	for name, at in pairs(ns.db.blocked) do
		if at <= limit then
			due[#due + 1] = name
		end
	end
	for _, name in ipairs(due) do
		ns.Unignore(name)
		ns.Log({ sender = name, action = "auto-unignored", hours = ns.settings.unignoreHours })
	end
	if #due > 0 then
		ns.Fire("ROWS_CHANGED")
		ns.Fire("SETTINGS_CHANGED")
	end
end

-- Up to 0.1.2 the add-on also put the players it ignored on each character's game ignore list (and filled it). The
-- names it ignored then are in db.gameIgnored; at login each character takes them off its game list once, a few a
-- second, without the game's "no longer being ignored" line for each.
local quietRemoving = {}

local function GiveBackGameIgnores()
	local char = UnitName("player") .. "-" .. GetRealmName()
	local done = ns.db.gameIgnoresGivenBack
	if not ns.db.gameIgnored or done[char] then
		return
	end
	local todo = {}
	for name in pairs(ns.db.gameIgnored) do
		if C_FriendList.IsIgnored(name) then
			todo[#todo + 1] = name
		end
	end
	local removed = #todo
	local ticker
	ticker = C_Timer.NewTicker(0.5, function()
		local name = table.remove(todo)
		if not name then
			ticker:Cancel()
			done[char] = true
			if removed > 0 then
				ns.Log({ action = "game ignore list given back", count = removed })
			end
			return
		end
		quietRemoving[name] = true
		quietRemoving[Ambiguate(name, "none")] = true
		C_FriendList.DelIgnore(name)
	end)
end

local function SystemFilter(_, _, msg)
	if ERR_IGNORE_REMOVED_S and canaccessvalue(msg) then
		for name in pairs(quietRemoving) do
			if msg == ERR_IGNORE_REMOVED_S:format(name) then
				quietRemoving[name] = nil
				return true
			end
		end
	end
	return false
end

-- Not spam: the row goes, and this sender is never caught again.
-- ROWS_CHANGED's arguments: a new row was caught; the player emptied rows by hand ("player": reported, cleared, not
-- spam - the Clean Sweep achievement counts only those).
function ns.NotSpam(row)
	ns.db.trusted[row.sender] = true
	ns.Unignore(row.sender)
	for i = #ns.db.rows, 1, -1 do
		if ns.db.rows[i].sender == row.sender then
			table.remove(ns.db.rows, i)
		end
	end
	ns.db.stats.notSpam = ns.db.stats.notSpam + 1
	ns.Log({ sender = row.sender, kind = row.kind, action = "not spam" })
	ns.Fire("ROWS_CHANGED", false, "player")
end

-- Clear: no action now. The row goes; the sender is listed again if they spam again.
function ns.ClearRow(row)
	ns.db.stats.cleared = ns.db.stats.cleared + 1
	ns.Log({ sender = row.sender, kind = row.kind, action = "cleared" })
	ns.RemoveRow(row, "player")
end

function ns.RemoveRow(row, cause)
	for i, r in ipairs(ns.db.rows) do
		if r == row then
			table.remove(ns.db.rows, i)
			break
		end
	end
	ns.Fire("ROWS_CHANGED", false, cause)
end

-- Seconds until a row clears itself: settings.clearHours after the player's last message, so a player who keeps
-- spamming stays listed.
function ns.RowClearsIn(row)
	return row.last + ns.settings.clearHours * 3600 - time()
end

function ns.ExpireRows()
	local removed = false
	for i = #ns.db.rows, 1, -1 do
		local row = ns.db.rows[i]
		if ns.RowClearsIn(row) <= 0 then
			table.remove(ns.db.rows, i)
			ns.Log({ sender = row.sender, kind = row.kind, action = "auto-cleared",
				hours = ns.settings.clearHours })
			removed = true
		end
	end
	if removed then
		ns.Fire("ROWS_CHANGED")
	end
end

-- What the player picks in Blizzard's window, by kind.
local AD = { gold = true, rmt = true, boost = true, craft = true, guild = true, group = true }
function ns.ReportDetails(kind)
	return AD[kind] and "Spam, Advertisement" or "Spam"
end

-- The text the tip box offers to copy into the details box (which holds 127 letters).
function ns.DetailsText(row)
	return ((ns.KIND[row.kind].name .. ": " .. row.text):gsub("|", "")):sub(1, 127)
end

ns.reporting = nil   -- the row whose report window is open

-- Which of the fields Blizzard's Send reads are tainted, and by whom. Blizzard's SendReport (ReportFrameShared.lua)
-- reads ReportFrame's reportInfo, selectedMajorType, minorCategoryFlags and reportPlayerLocation, copies the details
-- box text into reportInfo.comment, then calls the protected C_ReportSystem.SendReport. If any of them was written
-- while this add-on's code ran, the game refuses the Send. issecurevariable says which one and names the add-on.
local FRAME_FIELDS = { "reportInfo", "reportPlayerLocation", "selectedMajorType", "minorCategoryFlags", "Comment" }
local INFO_FIELDS = { "reportType", "reportTarget", "comment", "majorCategory", "minorCategoryFlags" }

function ns.TaintedReportFields()
	local out = {}
	local function Check(t, key, label)
		if type(t) == "table" then
			local secure, by = issecurevariable(t, key)
			if not secure then
				out[#out + 1] = label .. " (" .. tostring(by) .. ")"
			end
		end
	end
	for _, key in ipairs(FRAME_FIELDS) do
		Check(ReportFrame, key, key)
	end
	for _, key in ipairs(INFO_FIELDS) do
		Check(ReportFrame.reportInfo, key, "reportInfo." .. key)
	end
	Check(ReportFrame.minorCategoryFlags, "flags", "minorCategoryFlags.flags")
	Check(ReportFrame.Comment, "EditBox", "Comment.EditBox")
	return #out > 0 and table.concat(out, ", ") or "none"
end

function ns.CanStillReport(row)
	return row.lineID and C_ChatInfo.IsValidChatLine(row.lineID) or false
end

-- Report: Blizzard's window for the row's chat line. A chat report needs the line itself: once the game has let go of
-- it, Blizzard answers RequiresChatLine (a report by the player's GUID was always refused), so an expired row is not
-- sent to a window that cannot take it. Like a sent report, that is the end of the row: there is nothing more to do.
function ns.Report(row)
	local location = ns.CanStillReport(row) and PlayerLocation:CreateFromChatLineID(row.lineID)
	if not location or not C_ReportSystem.CanReportPlayer(location) then
		ns.Print(("%s's chat line has expired: Blizzard no longer takes a report on it."):format(row.sender))
		ns.Log({ sender = row.sender, kind = row.kind, action = "chat line expired" })
		ns.RemoveRow(row, "player")
		return
	end
	-- the same as Blizzard's chat "report" link (ItemRefHandlers.lua, LinkTypes.ReportCensoredMessage)
	local info = ReportInfo:CreateReportInfoFromType(Enum.ReportType.Chat)
	info:SetReportTarget(row.guid)
	ns.reporting = row
	ReportFrame:InitiateReport(info, row.sender, location)
	local tainted = ns.TaintedReportFields()
	if not ReportFrame:IsShown() then
		ns.reporting = nil
		ns.Print("Blizzard's report window did not open.")
		ns.Log({ sender = row.sender, kind = row.kind, action = "window did not open", combat = InCombatLockdown() })
		return
	end
	ns.Log({ sender = row.sender, kind = row.kind, action = "report window opened",
		combat = InCombatLockdown(), taint = tainted ~= "none" and tainted or nil })
	ns.ShowTip(row)
end

-- The next row to report: the first of `kind` (or of any kind, in the window's order) not yet reported.
function ns.NextRow(kind)
	for _, k in ipairs(ns.KINDS) do
		if not kind or k.key == kind then
			for _, row in ipairs(ns.db.rows) do
				if row.kind == k.key then
					return row
				end
			end
		end
	end
end

function ns.ReportNext(kind)
	local row = ns.NextRow(kind)
	if row then
		ns.Report(row)
	else
		ns.Print("Nothing is waiting to be reported.")
	end
end

local RESULTS = {}
for name, value in pairs(Enum.SendReportResult) do
	RESULTS[value] = name
end

local function OnReportResult(_, result)
	local row = ns.reporting
	ns.reporting = nil
	if not row then
		return
	end
	local name = RESULTS[result] or tostring(result)
	ns.Log({ sender = row.sender, kind = row.kind, action = "report sent", result = name })
	if result == Enum.SendReportResult.Success then
		ns.db.stats.reported = ns.db.stats.reported + 1
		ns.db.reported = ns.db.reported or {}
		ns.db.reported[row.sender] = time()
		if ns.settings.ignoreOnReport and not ns.IsIgnored(row.sender) then
			ns.Ignore(row.sender, true)
			row.ignoredOnReport = true
		end
		ns.RemoveRow(row, "player")
		ns.Fire("REPORTED", row)
	else
		-- reported all the same: the row goes, as there is nothing more the player can do about it
		ns.Print(("Blizzard did not take the report on %s: %s."):format(row.sender, name))
		ns.RemoveRow(row, "player")
	end
end

local function OnBlocked(event, addon, func)
	if addon == ns.ADDON then
		local tainted = ns.TaintedReportFields()
		ns.Log({ action = "blocked by the game", event = event, func = tostring(func), combat = InCombatLockdown(),
			taint = tainted })
		ns.Print("The game blocked " .. tostring(func) .. ". Tainted report fields: " .. tainted
			.. ". Please tell the add-on's author.")
	end
end

ns.On("LOADED", function()
	ns.ExpireRows()
	C_Timer.NewTicker(30, ns.ExpireRows)
	ns.Listen("REPORT_PLAYER_RESULT", OnReportResult)
	ns.Listen("ADDON_ACTION_BLOCKED", OnBlocked)
	ns.Listen("ADDON_ACTION_FORBIDDEN", OnBlocked)
	ChatFrameUtil.AddMessageEventFilter("CHAT_MSG_SYSTEM", SystemFilter)
	ns.ExpireIgnores()
	C_Timer.NewTicker(30, ns.ExpireIgnores)
	C_Timer.After(15, GiveBackGameIgnores)   -- after login, when the game has its ignore list
end)
