-- SpamReporter: the scorecard. Achievements for reporting (only reports Blizzard accepts count), for fair play (Not
-- spam, Clear), for chatting and for listening; report streaks ("Double Kill!"); a pop-up for each.
local _, ns = ...

local STREAK_SECONDS = 120   -- a report within this long of the last one keeps the streak going
local ICONS = "Interface\\Icons\\"

local function St()
	return ns.db.stats
end
local function Chat()
	return ns.db.chat
end
local function Kind(k)
	return function()
		return St().byKind[k] or 0
	end
end
local function Sent(...)
	local kinds = { ... }
	return function()
		local n = 0
		for _, k in ipairs(kinds) do
			n = n + (Chat().sent[k] or 0)
		end
		return n
	end
end
local function KindsReported()
	local n = 0
	for _, k in ipairs(ns.KINDS) do
		if (St().byKind[k.key] or 0) > 0 then
			n = n + 1
		end
	end
	return n
end

-- 12345 -> "12,345"
function ns.Num(n)
	local s = tostring(math.floor(n or 0))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end
local Num = ns.Num

ns.ACH_GROUPS = { "Reporting", "Kinds of spam", "Streaks", "Fair play", "Your chat", "Listening" }

-- Each achievement has levels: a star for each one reached, an experience bar toward the next.
--   key, group, name, what to do (%s: the level's goal; `one`: the text when the goal is 1), icon, goals, value
local function Total(...)
	local fields = { ... }
	return function()
		local n = 0
		for _, f in ipairs(fields) do
			n = n + (Chat()[f] or 0)
		end
		return n
	end
end
ns.ACHIEVEMENTS = {
	{ "report", "Reporting", "Spam Slayer", "Report %s spammers.", "ability_warrior_savageblow",
		{ 1, 10, 100, 1000, 10000 }, function() return St().reported end, one = "Report a spammer." },
	{ "day", "Reporting", "Busy Day", "Report %s spammers in one day.", "INV_Misc_PocketWatch_01",
		{ 5, 10, 25, 50, 100 }, function() return St().bestDay end },
	{ "sweep", "Reporting", "Clean Sweep", "Empty every list by hand %s times (5 or more waiting).",
		"achievement_reputation_01", { 1, 10, 100 }, function() return St().sweeps end,
		one = "Empty every list by hand when 5 or more players were waiting." },

	{ "gold", "Kinds of spam", "Gold Digger Down", "Report %s gold sellers.", "INV_Misc_Coin_02",
		{ 1, 10, 100, 1000 }, Kind("gold"), one = "Report a gold seller." },
	{ "scam", "Kinds of spam", "Phish Fryer", "Report %s scammers.", "INV_Misc_Bone_Skull_02",
		{ 1, 10, 100, 1000 }, Kind("scam"), one = "Report a scammer." },
	{ "rmt", "Kinds of spam", "Not For Sale", "Report %s real-money sellers.", "INV_Misc_Coin_17",
		{ 1, 10, 100, 1000 }, Kind("rmt"), one = "Report a real-money seller." },
	{ "flood", "Kinds of spam", "Broken Record", "Report %s players for repeated text.", "INV_Misc_Rune_06",
		{ 1, 10, 100, 1000 }, Kind("flood"), one = "Report a player for repeated text." },
	{ "allkinds", "Kinds of spam", "Collector", "Report one player of every kind (%s kinds).",
		"INV_Misc_Gem_Variety_02", { #ns.KINDS }, KindsReported },

	{ "streak", "Streaks", "Killing Spree", "Report %s spammers in a row, each within 2 minutes of the last.",
		"Ability_Racial_BloodRage", { 2, 3, 5, 10, 25 }, function() return St().bestStreak end,
		levelNames = { "Double Kill", "Triple Kill", "Penta Kill", "Unstoppable", "Godlike" } },

	{ "notspam", "Fair play", "Fair Judge", "Mark %s players Not spam.", "Spell_Holy_SealOfRighteousness",
		{ 1, 10, 100 }, function() return St().notSpam end, one = "Mark a player Not spam." },
	{ "cleared", "Fair play", "Benefit of the Doubt", "Clear %s players with no action.",
		"spell_holy_guardianspirit", { 1, 10, 100, 1000 }, function() return St().cleared end,
		one = "Clear a player with no action." },
	{ "ignored", "Fair play", "Ignorance Is Bliss", "Ignore %s players.", "Ability_Stealth",
		{ 10, 100, 1000, 10000 }, function() return St().ignored end },
	{ "caught", "Fair play", "Spam Filter", "Catch %s spam messages.", "Ability_Defend",
		{ 10, 100, 1000, 10000, 100000 }, function() return St().caught end },

	{ "sent", "Your chat", "Chatterbox", "Send %s chat messages.", "INV_Letter_15",
		{ 10, 100, 1000, 10000, 100000 }, Total("sentTotal") },
	{ "whisper", "Your chat", "Whisperer", "Send %s whispers.", "Spell_Shadow_Teleport",
		{ 10, 100, 1000, 10000 }, Sent("whisper", "bnet") },
	{ "yell", "Your chat", "Town Crier", "Yell %s times.", "inv_misc_toy_10", { 10, 100, 1000, 10000 }, Sent("yell") },
	{ "emote", "Your chat", "Showboat", "Emote %s times.", "ability_physical_taunt", { 10, 100, 1000, 10000 },
		Sent("emote") },
	{ "group", "Your chat", "Team Player", "Send %s messages to your party, raid or instance group.",
		"achievement_guildperk_havegroup", { 10, 100, 1000, 10000, 100000 }, Sent("party", "raid", "instance") },
	{ "guild", "Your chat", "Guild Chatter", "Send %s messages in guild or officer chat.",
		"Achievement_GuildPerk_EverybodysFriend", { 10, 100, 1000, 10000, 100000 }, Sent("guild", "officer") },
	{ "trade", "Your chat", "Trade Baron", "Send %s messages in Trade.", "INV_Misc_Coin_19",
		{ 10, 100, 1000, 10000 }, Sent("trade", "services") },
	{ "types", "Your chat", "Socialite", "Write in %s different kinds of chat.",
		"achievement_guildperk_honorablemention", { 3, 6, 10 }, function() return ns.ChatTypesUsed() end },
	{ "chars", "Your chat", "Novelist", "Type %s letters in chat.", "inv_misc_scrollunrolled01",
		{ 1000, 10000, 100000, 1000000 }, Total("sentChars") },

	{ "heard", "Listening", "All Ears", "Hear %s chat messages.", "inv_misc_spyglass_03",
		{ 100, 1000, 10000, 100000, 1000000 }, Total("heardTotal") },
	{ "players", "Listening", "In the Crowd", "Hear %s different players.", "Achievement_Quests_Completed_06",
		{ 10, 100, 1000 }, function() return ns.PlayerCount() end },
}
for i, a in ipairs(ns.ACHIEVEMENTS) do
	ns.ACHIEVEMENTS[i] = { key = a[1], group = a[2], name = a[3], text = a[4], icon = ICONS .. a[5], goals = a[6],
		value = a[7], one = a.one, levelNames = a.levelNames }
end

-- What reaching `goal` takes, in words.
function ns.AchievementText(a, goal)
	if goal == 1 and a.one then
		return a.one
	end
	return a.text:format(Num(goal))
end

-- The levels reached so far (stars), and the saved times: db.achievements[key] = { [level] = time }.
function ns.AchievementLevel(a)
	local e = ns.db.achievements[a.key]
	if type(e) ~= "table" then
		return 0
	end
	local n = 0
	for i = 1, #a.goals do
		if e[i] then
			n = i
		end
	end
	return n
end

-- Stars earned and stars there are, over every achievement.
function ns.AchievementCount()
	local earned, total = 0, 0
	for _, a in ipairs(ns.ACHIEVEMENTS) do
		earned = earned + ns.AchievementLevel(a)
		total = total + #a.goals
	end
	return earned, total
end

ns.STAR = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1"   -- Blizzard's gold raid-marker star

------------------------------------------------------------------------------------------------------------------------
-- the pop-up: one at a time, the rest wait their turn

local toast
local queue = {}
local SHOW_SECONDS, FADE_SECONDS = 4, 0.6

local function NextToast()
	local t = table.remove(queue, 1)
	if not t then
		toast:Hide()
		return
	end
	toast.icon:SetTexture(t.icon)
	toast.header:SetText(t.header)
	toast.title:SetText(t.title)
	toast.sub:SetText(t.sub)
	toast.view = t.view
	toast.age = 0
	toast:SetAlpha(1)
	toast:Show()
	if ns.settings.toastSound and t.sound then
		PlaySound(t.sound)
	end
end

local function MakeToast()
	local f = CreateFrame("Button", "SpamReporterToast", UIParent, "BackdropTemplate")
	f:SetSize(360, 72)
	f:SetPoint("TOP", UIParent, "TOP", 0, -150)
	f:SetFrameStrata("DIALOG")
	f:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 16,
		insets = { left = 4, right = 4, top = 4, bottom = 4 } })
	f:SetBackdropColor(0.05, 0.05, 0.05, 0.95)
	f:SetBackdropBorderColor(1, 0.82, 0, 1)
	f.icon = f:CreateTexture(nil, "ARTWORK")
	f.icon:SetSize(48, 48)
	f.icon:SetPoint("LEFT", 12, 0)
	f.header = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	f.header:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 10, 0)
	f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	f.title:SetPoint("TOPLEFT", f.header, "BOTTOMLEFT", 0, -2)
	f.sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -3)
	f.sub:SetWidth(270)
	f.sub:SetJustifyH("LEFT")
	f:SetScript("OnUpdate", function(self, dt)
		self.age = self.age + dt
		if self.age > SHOW_SECONDS + FADE_SECONDS then
			NextToast()
		elseif self.age > SHOW_SECONDS then
			self:SetAlpha(1 - (self.age - SHOW_SECONDS) / FADE_SECONDS)
		end
	end)
	f:SetScript("OnClick", function(self)
		ns.ShowWindow(self.view or "achievements")
		NextToast()
	end)
	f:Hide()
	toast = f
end

function ns.Toast(t)
	if not ns.settings.toasts then
		return
	end
	if not toast then
		MakeToast()
	end
	table.insert(queue, t)
	if not toast:IsShown() then
		NextToast()
	end
end

------------------------------------------------------------------------------------------------------------------------

-- Award the levels reached. quiet: at login, for progress made before this version (no pop-ups then).
function ns.CheckAchievements(quiet)
	local got = 0
	for _, a in ipairs(ns.ACHIEVEMENTS) do
		local e = ns.db.achievements[a.key]
		if type(e) ~= "table" then
			e = {}
			ns.db.achievements[a.key] = e
		end
		local value, reached = a.value(), nil
		for i, goal in ipairs(a.goals) do
			if not e[i] and value >= goal then
				e[i] = time()
				reached = i
				got = got + 1
			end
		end
		if reached and not quiet then
			local title = a.levelNames and a.levelNames[reached] or a.name
			local text = ns.AchievementText(a, a.goals[reached])
			local level = #a.goals > 1 and ("Level %d of %d. "):format(reached, #a.goals) or ""
			ns.Print("Achievement: |cffffd100" .. title .. "|r " .. ("|T" .. ns.STAR .. ":0|t"):rep(reached)
				.. " " .. text)
			ns.Toast({ icon = a.icon, header = "Achievement  " .. ("|T" .. ns.STAR .. ":12|t"):rep(reached),
				title = title, sub = level .. text, sound = SOUNDKIT.UI_EPICLOOT_TOAST, view = "achievements" })
		end
	end
	if got > 0 then
		ns.Fire("ACHIEVEMENTS_CHANGED")
	end
	return got
end

local CALLOUTS = { "", "Double Kill!", "Triple Kill!", "Quad Kill!", "Penta Kill!" }
local function Callout(n)
	return CALLOUTS[n] or (n < 10 and "Rampage!" or "Unstoppable!")
end
ns.Callout = Callout

ns.streak = 0
local lastReportAt

ns.On("REPORTED", function(row)
	local st = St()
	st.byKind[row.kind] = (st.byKind[row.kind] or 0) + 1
	local day = ns.Day()
	day.r = day.r + 1
	st.bestDay = math.max(st.bestDay, day.r)
	local now = time()
	if lastReportAt and now - lastReportAt <= STREAK_SECONDS then
		ns.streak = ns.streak + 1
	else
		ns.streak = 1
	end
	lastReportAt = now
	st.bestStreak = math.max(st.bestStreak, ns.streak)
	if ns.streak >= 2 then
		ns.Toast({ icon = ICONS .. "Ability_Racial_BloodRage", header = "Report streak", title = Callout(ns.streak),
			sub = ns.streak .. " spammers reported in a row", sound = SOUNDKIT.RAID_WARNING, view = "score" })
	end
	ns.CheckAchievements()
	ns.Fire("STATS_CHANGED")
end)

-- Clean Sweep: the lists emptied by the player's own hand, after 5 or more were waiting at once.
ns.On("ROWS_CHANGED", function(_, cause)
	local st = St()
	local n = #ns.db.rows
	if n > st.sweepPeak then
		st.sweepPeak = n
	elseif n == 0 then
		if cause == "player" and st.sweepPeak >= 5 then
			st.sweeps = st.sweeps + 1
		end
		st.sweepPeak = 0
	end
	if cause == "player" then
		ns.CheckAchievements()
		ns.Fire("STATS_CHANGED")
	end
end)

-- chat lines and caught messages come often: their achievements are checked at most once a second
local pending
local function CheckSoon()
	if not pending then
		pending = true
		C_Timer.After(1, function()
			pending = nil
			ns.CheckAchievements()
		end)
	end
end
ns.On("CHAT_COUNTED", CheckSoon)
ns.On("LOG_CHANGED", CheckSoon)

ns.On("LOADED", function()
	ns.CheckAchievements(true)
end)
