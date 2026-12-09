-- SpamReporter: the shared table, the saved settings, the kinds of spam, the slash command.
local ADDON, ns = ...

ns.ADDON = ADDON
ns.VERSION = C_AddOns.GetAddOnMetadata(ADDON, "Version")
-- The name players see (CurseForge, the AddOns list, the window). The folder, SavedVariables, frame names and /srep
-- stay SpamReporter.
ns.TITLE = "Chat Spam Reporter"
ns.PREFIX = "|cff33ff99" .. ns.TITLE .. "|r "

function ns.Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage(ns.PREFIX .. msg)
end

-- The kinds of spam, in the order detection tries them and the window lists them.
--   action  "queue": list the sender for reporting (and hide the message, if hiding is on)
--           "hide":  hide the message; list the sender only when they flood, post in the wrong channel or whisper
--                    unasked (an ad in the right channel is allowed, and reporting it would be a false report)
--           "allow": let it through, list nothing
--   autoIgnore  ignore the sender when caught (the add-on's own ignore list)
ns.KINDS = {
	{ key = "scam",  name = "Scams & phishing",    action = "queue", autoIgnore = true,
		hint = "Links with free gifts, mounts or account warnings." },
	{ key = "gold",  name = "Gold selling",        action = "queue", autoIgnore = true,
		hint = "Gold sold for real money." },
	{ key = "rmt",   name = "Real-money services", action = "queue", autoIgnore = true, 
		hint = "Boosts, carries or accounts sold for real money." },
	{ key = "boost", name = "Boosting ads",        action = "hide",  autoIgnore = true, 
		hint = "Boosts and carries for gold. Allowed in Trade (Services)." },
	{ key = "craft", name = "Crafting & services", action = "hide",  autoIgnore = true, 
		hint = "Crafters looking for work, enchants, portals, lockpicking." },
	{ key = "guild", name = "Guild recruitment",   action = "hide",  autoIgnore = true, 
		hint = "Guilds recruiting." },
	{ key = "group", name = "Group ads (LFG/LFM)", action = "hide",  autoIgnore = true, 
		hint = "Players looking for a group or for more." },
	{ key = "flood", name = "Repeated text",       action = "queue", autoIgnore = true, 
		hint = "Any other text sent again and again (the flood rule)." },
}
ns.KIND = {}
for i, k in ipairs(ns.KINDS) do
	k.index = i
	ns.KIND[k.key] = k
end

local DEFAULTS = {
	hide = true,            -- hide caught messages from chat
	floodCount = 3,         -- the flood rule: the same text floodCount times ...
	floodMinutes = 3,       -- ... within floodMinutes minutes
	clearHours = 24,        -- a row clears itself this long after the player's last message
	ignoreOnReport = true,  -- once Blizzard accepts a report, ignore the player too
	autoUnignore = true,    -- the add-on's ignores end on their own ...
	unignoreHours = 48,     -- ... this long after the player was ignored
	toasts = true,          -- pop-ups for achievements and report streaks
	toastSound = true,      -- with a sound
	community = true,       -- find the other players with the add-on (Community.lua)
	versionNotice = true,   -- a chat line when one of them runs a newer release
	minimap = { shown = true, angle = 215 },
}

local function Fill(t, defaults)
	for k, v in pairs(defaults) do
		if type(v) == "table" then
			if type(t[k]) ~= "table" then
				t[k] = {}
			end
			Fill(t[k], v)
		elseif t[k] == nil then
			t[k] = v
		end
	end
end

function ns.InitDB()
	SpamReporterDB = SpamReporterDB or {}
	local db = SpamReporterDB
	db.probe = nil   -- 0.1.0-beta1's probe data; its answers are in the repo's notes
	local _, build, _, interface = GetBuildInfo()
	db.stamp = { version = ns.VERSION, build = build, interface = interface, loaded = date("%Y-%m-%d %H:%M:%S") }
	db.settings = db.settings or {}
	Fill(db.settings, DEFAULTS)
	db.settings.fillComment = nil   -- up to beta5: writing the details box blocked the report
	db.settings.kinds = db.settings.kinds or {}
	for _, k in ipairs(ns.KINDS) do
		local s = db.settings.kinds[k.key] or {}
		if s.action ~= "queue" and s.action ~= "hide" and s.action ~= "allow" then
			s.action = k.action
		end
		if s.autoIgnore == nil then
			s.autoIgnore = k.autoIgnore
		end
		s.floodCount = s.floodCount or 0      -- 0: the general flood rule
		s.floodMinutes = s.floodMinutes or 0
		db.settings.kinds[k.key] = s
	end
	-- 0.1.6 sets everyone's ignore and flood settings, once, to the tested ones: every kind auto-ignores, one flood rule
	-- (3 times in 3 minutes) for all, rows clear after 24 hours, ignores end after 48. After that they are the
	-- player's own again. What each kind does (list, hide, let through) and auto-unignore on or off stay as they were.
	if (db.settingsRev or 0) < 1 then
		db.settingsRev = 1
		local s = db.settings
		s.floodCount, s.floodMinutes, s.clearHours, s.unignoreHours = 3, 3, 24, 48
		for _, k in ipairs(ns.KINDS) do
			local ks = s.kinds[k.key]
			ks.autoIgnore = true
			ks.floodCount, ks.floodMinutes = 0, 0
		end
	end
	db.rows = db.rows or {}
	db.log = db.log or {}
	db.trusted = db.trusted or {}
	db.blocked = db.blocked or {}   -- [name] = time: ignored by the add-on, hidden on every character
	-- up to 0.1.2 its ignores went on each character's game ignore list too: the names ignored then go back off it,
	-- once per character (Queue.lua)
	if not db.gameIgnored then
		db.gameIgnored = {}
		for name in pairs(db.blocked) do
			db.gameIgnored[name] = true
		end
	end
	db.gameIgnoresGivenBack = db.gameIgnoresGivenBack or {}   -- [character] = true once done
	db.stats = db.stats or {}
	Fill(db.stats, { caught = 0, reported = 0, ignored = 0, notSpam = 0, cleared = 0, bestStreak = 0, bestDay = 0,
		sweeps = 0, sweepPeak = 0, byKind = {} })
	db.chat = db.chat or {}
	Fill(db.chat, { since = date("%Y-%m-%d"), sent = {}, heard = {}, sentTotal = 0, heardTotal = 0, sentChars = 0 })
	db.players = db.players or {}   -- everyone heard: counts by chat type, first and last heard, last messages
	db.daily = db.daily or {}       -- ["2026-12-05"] = { r = reports, s = messages sent, h = messages heard }
	db.achievements = db.achievements or {}   -- [key] = time earned
	ns.db = db
	ns.settings = db.settings
end

-- Today's counts (reports, messages sent and heard); the last 90 days are kept.
function ns.Day()
	local key = date("%Y-%m-%d")
	local day = ns.db.daily[key]
	if not day then
		day = { r = 0, s = 0, h = 0 }
		ns.db.daily[key] = day
		local keys = {}
		for k in pairs(ns.db.daily) do
			keys[#keys + 1] = k
		end
		table.sort(keys)
		for i = 1, #keys - 90 do
			ns.db.daily[keys[i]] = nil
		end
	end
	return day
end

function ns.KindSettings(key)
	return ns.settings.kinds[key]
end

-- The flood rule for one kind: its own numbers, or the general ones.
function ns.FloodRule(key)
	local s = ns.settings.kinds[key]
	local count = (s and s.floodCount > 0) and s.floodCount or ns.settings.floodCount
	local minutes = (s and s.floodMinutes > 0) and s.floodMinutes or ns.settings.floodMinutes
	return count, minutes
end

-- Simple callbacks between the files: ns.Fire("ROWS_CHANGED") runs every ns.On("ROWS_CHANGED", fn).
local listeners = {}
function ns.On(name, fn)
	listeners[name] = listeners[name] or {}
	table.insert(listeners[name], fn)
end
function ns.Fire(name, ...)
	for _, fn in ipairs(listeners[name] or {}) do
		fn(...)
	end
end

local events = CreateFrame("Frame")
ns.eventFrame = events
local handlers = {}   -- [event] = { fn, ... }: several parts of the add-on can listen to one event
function ns.Listen(event, fn)
	if not handlers[event] then
		handlers[event] = {}
		events:RegisterEvent(event)
	end
	table.insert(handlers[event], fn)
end
events:SetScript("OnEvent", function(_, event, ...)
	for _, fn in ipairs(handlers[event]) do
		fn(event, ...)
	end
end)

ns.Listen("ADDON_LOADED", function(_, name)
	if name ~= ADDON then
		return
	end
	events:UnregisterEvent("ADDON_LOADED")
	ns.InitDB()
	ns.Fire("LOADED")
end)

-- the add-on menu beside the minimap, on clients that have one (the TOC's AddonCompartmentFunc)
function SpamReporter_OnAddonCompartmentClick()
	ns.ToggleWindow()
end

SLASH_SPAMREPORTER1 = "/srep"
SLASH_SPAMREPORTER2 = "/spamreporter"
SlashCmdList.SPAMREPORTER = function(msg)
	local cmd = (msg:match("^%s*(%S*)") or ""):lower()
	if cmd == "settings" or cmd == "options" then
		ns.ShowWindow("settings")
	elseif cmd == "log" then
		ns.ShowWindow("log")
	elseif cmd == "score" or cmd == "stats" then
		ns.ShowWindow("score")
	elseif cmd == "chat" then
		ns.ShowWindow("chat")
	elseif cmd == "achievements" or cmd == "ach" then
		ns.ShowWindow("achievements")
	elseif cmd == "layout" then
		ns.LayoutCheck()
	elseif cmd == "next" then
		ns.ReportNext()
	elseif cmd == "minimap" then
		ns.settings.minimap.shown = not ns.settings.minimap.shown
		ns.Fire("SETTINGS_CHANGED")
	else
		ns.ToggleWindow()
	end
end
