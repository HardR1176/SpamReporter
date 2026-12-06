-- SpamReporter: the shared table, the saved settings, the kinds of spam, the slash command.
local ADDON, ns = ...

ns.ADDON = ADDON
ns.VERSION = C_AddOns.GetAddOnMetadata(ADDON, "Version")
ns.PREFIX = "|cff33ff99SpamReporter|r "

function ns.Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage(ns.PREFIX .. msg)
end

-- The kinds of spam, in the order detection tries them and the window lists them.
--   action  "queue": list the sender for reporting (and hide the message, if hiding is on)
--           "hide":  hide the message; list the sender only when they flood, post in the wrong channel or whisper
--                    unasked (an ad in the right channel is allowed, and reporting it would be a false report)
--           "allow": let it through, list nothing
--   autoIgnore  put the sender on the game's ignore list when caught
ns.KINDS = {
	{ key = "scam",  name = "Scams & phishing",    action = "queue", autoIgnore = true,
		hint = "Links with free gifts, mounts or account warnings." },
	{ key = "gold",  name = "Gold selling",        action = "queue", autoIgnore = true,
		hint = "Gold sold for real money." },
	{ key = "rmt",   name = "Real-money services", action = "queue", autoIgnore = false,
		hint = "Boosts, carries or accounts sold for real money." },
	{ key = "boost", name = "Boosting ads",        action = "hide",  autoIgnore = false,
		hint = "Boosts and carries for gold. Allowed in Trade (Services)." },
	{ key = "craft", name = "Crafting & services", action = "hide",  autoIgnore = false,
		hint = "Crafters looking for work, enchants, portals, lockpicking." },
	{ key = "guild", name = "Guild recruitment",   action = "hide",  autoIgnore = false,
		hint = "Guilds recruiting." },
	{ key = "group", name = "Group ads (LFG/LFM)", action = "hide",  autoIgnore = false,
		hint = "Players looking for a group or for more." },
	{ key = "flood", name = "Repeated text",       action = "queue", autoIgnore = false,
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
	floodMinutes = 5,       -- ... within floodMinutes minutes
	clearHours = 24,        -- a row clears itself this long after the player's last message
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
	db.rows = db.rows or {}
	db.log = db.log or {}
	db.trusted = db.trusted or {}
	db.stats = db.stats or {}
	Fill(db.stats, { caught = 0, reported = 0, ignored = 0 })
	ns.db = db
	ns.settings = db.settings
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
local handlers = {}
function ns.Listen(event, fn)
	handlers[event] = fn
	events:RegisterEvent(event)
end
events:SetScript("OnEvent", function(_, event, ...)
	handlers[event](event, ...)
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
	elseif cmd == "next" then
		ns.ReportNext()
	elseif cmd == "minimap" then
		ns.settings.minimap.shown = not ns.settings.minimap.shown
		ns.Fire("SETTINGS_CHANGED")
	else
		ns.ToggleWindow()
	end
end
