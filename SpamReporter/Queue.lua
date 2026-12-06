-- SpamReporter: the lists of caught players, the log, ignoring, and opening Blizzard's report window.
-- Add-ons cannot send reports (C_ReportSystem.SendReport is Blizzard's alone). Report opens Blizzard's own window the
-- way its chat "report" link does (ReportFrame:InitiateReport), and the player presses Report there. Nothing here
-- writes into Blizzard's window but the details box's text: writing its fields would block the player's Report.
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

function ns.IsIgnored(sender)
	return C_FriendList.IsIgnored(sender) and true or false
end

function ns.Caught(d, sender, guid, text, lineID, chan)
	local shown = ns.DisplayText(text)
	ns.db.stats.caught = ns.db.stats.caught + 1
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

-- The game's ignore list. When it is full, auto-ignore waits until there is room again.
local autoIgnoring = {}   -- names this add-on just ignored by itself: their "is now being ignored" line is hidden
local ignoreFullAt

function ns.Ignore(sender, auto)
	if ns.IsIgnored(sender) then
		return
	end
	if ignoreFullAt then
		if not auto then
			ns.Print("Your ignore list is full. Remove someone from it to ignore " .. sender .. ".")
		end
		return
	end
	if auto then
		autoIgnoring[sender] = true
		autoIgnoring[Ambiguate(sender, "none")] = true
	end
	C_FriendList.AddIgnore(sender)
	ns.db.stats.ignored = ns.db.stats.ignored + 1
	ns.Log({ sender = sender, action = auto and "auto-ignored" or "ignored" })
	ns.Fire("ROWS_CHANGED")
end

function ns.IgnoreListFull()
	return ignoreFullAt ~= nil
end

local function SystemFilter(_, _, msg)
	if ERR_IGNORE_ADDED_S then
		for name in pairs(autoIgnoring) do
			if msg == ERR_IGNORE_ADDED_S:format(name) then
				autoIgnoring[name] = nil
				return true
			end
		end
	end
	return false
end

-- Not spam: the row goes, and this sender is never caught again.
function ns.NotSpam(row)
	ns.db.trusted[row.sender] = true
	for i = #ns.db.rows, 1, -1 do
		if ns.db.rows[i].sender == row.sender then
			table.remove(ns.db.rows, i)
		end
	end
	ns.Log({ sender = row.sender, kind = row.kind, action = "not spam" })
	ns.Fire("ROWS_CHANGED")
end

-- Clear: no action now. The row goes; the sender is listed again if they spam again.
function ns.ClearRow(row)
	ns.Log({ sender = row.sender, kind = row.kind, action = "cleared" })
	ns.RemoveRow(row)
end

function ns.RemoveRow(row)
	for i, r in ipairs(ns.db.rows) do
		if r == row then
			table.remove(ns.db.rows, i)
			break
		end
	end
	ns.Fire("ROWS_CHANGED")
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

function ns.Report(row)
	local location, how
	if ns.CanStillReport(row) then
		location, how = PlayerLocation:CreateFromChatLineID(row.lineID), "chat line"
	elseif row.guid and row.guid ~= "" then
		location, how = PlayerLocation:CreateFromGUID(row.guid), "player"
	end
	if not location or not C_ReportSystem.CanReportPlayer(location) then
		ns.Print("Blizzard's report system does not take a report on " .. row.sender .. " any more.")
		return
	end
	-- the same as Blizzard's chat "report" link (ItemRefHandlers.lua, LinkTypes.ReportCensoredMessage)
	local info = ReportInfo:CreateReportInfoFromType(Enum.ReportType.Chat)
	info:SetReportTarget(row.guid)
	ns.reporting = row
	local wasShown = ReportFrame:IsShown()   -- "Report next" from the thank-you page: the last details are still there
	ReportFrame:InitiateReport(info, row.sender, location)
	local taintOpened = ns.TaintedReportFields()
	if not ReportFrame:IsShown() then
		ns.reporting = nil
		ns.Print("Blizzard's report window did not open.")
		ns.Log({ sender = row.sender, kind = row.kind, action = "window did not open", combat = InCombatLockdown() })
		return
	end
	if ns.settings.fillComment then
		local comment = (ns.KIND[row.kind].name .. ": " .. row.text):gsub("|", "")
		ReportFrame.Comment.EditBox:SetText(comment:sub(1, 127))
	elseif wasShown then
		ReportFrame.Comment.EditBox:SetText("")
	end
	ns.Log({ sender = row.sender, kind = row.kind, action = "report window opened", how = how,
		combat = InCombatLockdown(), taintOpened = taintOpened, taintFilled = ns.TaintedReportFields() })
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
		ns.RemoveRow(row)
	else
		ns.Print(("Blizzard did not take the report on %s: %s."):format(row.sender, name))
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
	ns.Listen("CHAT_MSG_SYSTEM", function(_, msg)
		if ERR_IGNORE_FULL and canaccessvalue(msg) and msg == ERR_IGNORE_FULL then
			ignoreFullAt = C_FriendList.GetNumIgnores()
			wipe(autoIgnoring)
			ns.Print("Your ignore list is full. Auto-ignore waits until there is room.")
			ns.Fire("ROWS_CHANGED")
		end
	end)
	ns.Listen("IGNORELIST_UPDATE", function()
		if ignoreFullAt and C_FriendList.GetNumIgnores() < ignoreFullAt then
			ignoreFullAt = nil
		end
		ns.Fire("ROWS_CHANGED")
	end)
	ChatFrameUtil.AddMessageEventFilter("CHAT_MSG_SYSTEM", SystemFilter)
end)
