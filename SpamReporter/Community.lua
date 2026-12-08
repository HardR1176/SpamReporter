-- SpamReporter: the community. Copies of the add-on on one realm find each other through a hidden chat channel of
-- their own and pass add-on messages there: who runs it, which version, and each player's own totals. Never other
-- players' names or chat. Also the Share box (the CurseForge link to copy).
--
-- The messages (PROTOCOL 2), as they read once unscrambled (the wire, below):
--   Q:2:<id>                    a copy has joined and asks who is there
--   H:2:<id>:<version>:r:c:i    hello, every 5 minutes: this copy's own totals (reported, caught, ignored)
--   R:2:<asker>:<entries>       the relay: everyone this copy knows, for a newcomer (and for all who listen);
--                               entries "id,version,r,c,i,minutes since heard" joined by ";"
-- Every copy keeps one line per copy heard, directly or by relay, and adds them up: the global totals.
local _, ns = ...

-- A beta ("0.1.4-beta3") and a release ("0.1.4") never hear each other: each has its own channel, wire key and saved
-- list, so test numbers stay out of the live ones.
function ns.CommunityTrack(version)
	return tostring(version):find("-", 1, true) and "beta" or "live"
end
ns.COMMUNITY_TRACK = ns.CommunityTrack(ns.VERSION)
ns.CHANNEL = ns.COMMUNITY_TRACK == "beta" and "ChatSpamReporterBeta" or "ChatSpamReporter"
ns.URL = "https://www.curseforge.com/wow/addons/chat-spam-reporter"
local PREFIX = "CSRep"
-- 2: copies are told apart by an ID of their own (one per account), not by the character's name. Up to 0.1.4-beta2
-- (1) it was the name, and the add-on's own hello, heard back from the channel, did not match it: you counted twice.
local PROTOCOL = 2
local JOIN_AFTER = 15     -- seconds after login: the game's own channels (General, Trade...) take their numbers first
local JOIN_WAIT = 20      -- no answer from the channel this long after asking to join: it failed
local HEARTBEAT = 300     -- each copy says hello every 5 minutes ...
local ONLINE_FOR = 720    -- ... and counts as online for 12 minutes after its last hello
local ANSWER_UNDER = 50   -- a newcomer's question is answered while fewer are online; above, the hellos fill in
local ANSWER_GAP = 30     -- and only by a copy that has not said hello this recently
-- a copy's numbers above these are not believed (someone sending made-up totals): the player is left out
local MOST = { r = 100000, c = 10000000, i = 1000000 }
-- The relay. One copy answers a newcomer: the copies online with the lowest IDs take turns, RELAY_STEP seconds apart,
-- until a relay for that newcomer is heard. It sends one message a second (Blizzard allows about that after a short
-- burst; DBM and WeakAuras pace themselves at about 800 bytes a second, this is under 255). When the game says it is
-- too fast, the relay waits RELAY_PAUSE seconds and goes on with the same message.
local RELAY_MOST = 300      -- players passed on to one newcomer, the most recently heard first (60 messages)
local RELAY_EVERY = 1
local RELAY_PAUSE = 30
local RELAY_TURNS = 3
local RELAY_STEP = 8
local MESSAGE_MAX = 245     -- the game takes 255 characters; the check code takes 6 more (the wire, below)
local THROTTLED = Enum.SendAddonMessageResult.AddonMessageThrottle

local status = "off"      -- "off", "waiting" (to join), "joining", "joined", "failed"
local channelNumber       -- our channel's number (/5...) once joined
local lastHello = -math.huge
local helloTicker
local noticeShown         -- the newer-version chat line, once a session
local myID                -- this account's copy (its saved list's id)
local relay               -- the relay being sent: { asker, lines, at, ticker }
local relayedFor = {}     -- [newcomer's ID] = true once a relay for them is heard (or sent)

local function Players()
	return ns.communityDB.players
end

local function Check()
	return ns.communityDB.check
end

-- "0.1.4" -> { 0, 1, 4 }; nil for anything else (betas: "0.1.4-beta1" is not a release)
local function Release(v)
	if type(v) ~= "string" or not v:match("^%d+%.%d+%.%d+$") then
		return nil
	end
	local a, b, c = v:match("^(%d+)%.(%d+)%.(%d+)$")
	return { tonumber(a), tonumber(b), tonumber(c) }
end

local function Later(x, y)
	for i = 1, 3 do
		if x[i] ~= y[i] then
			return x[i] > y[i]
		end
	end
	return false
end

-- Is v a release newer than this copy? A beta of this copy's next version counts its release as newer.
function ns.IsNewerRelease(v)
	local theirs = Release(v)
	if not theirs then
		return false
	end
	local a, b, c, beta = tostring(ns.VERSION):match("^(%d+)%.(%d+)%.(%d+)(.*)$")
	if not a then
		return false
	end
	local mine = { tonumber(a), tonumber(b), tonumber(c) }
	if Later(theirs, mine) or Later(mine, theirs) then
		return Later(theirs, mine)
	end
	return beta ~= ""   -- the same numbers: newer only when this copy is a beta of it
end

------------------------------------------------------------------------------------------------------------------------
-- The wire: no message goes out as plain text. Each is scrambled, and starts with a 6-character check code made with
-- WIRE_KEY; a copy drops anything whose code does not match (typed by hand, edited, or from an older beta). Not
-- encryption, the key is right here: it only keeps casual fakes out of the counts.

local WIRE_KEY = "Gr1mGuard!csr-" .. ns.COMMUNITY_TRACK   -- betas and releases: different keys
local WIRE_CODE = 6
-- the printable characters but "|" (the game's escape character): 94 of them
local ALPHABET, PLACE = {}, {}
for b = 32, 126 do
	if b ~= 124 then
		ALPHABET[#ALPHABET + 1] = string.char(b)
		PLACE[string.char(b)] = #ALPHABET - 1
	end
end
local SIZE = #ALPHABET
local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"

local function Code(plain)
	local s, h = WIRE_KEY .. plain, 5381
	for n = 1, #s do
		h = (h * 131 + s:byte(n)) % 2147483647
	end
	local out = {}
	for n = WIRE_CODE, 1, -1 do   -- 36^6 is more than 2^31: six base-36 digits hold every h
		local d = h % 36
		out[n] = DIGITS:sub(d + 1, d + 1)
		h = (h - d) / 36
	end
	return table.concat(out)
end

local function Shift(n)
	return WIRE_KEY:byte((n - 1) % #WIRE_KEY + 1) + n
end

local function Wire(plain)
	local out = {}
	for n = 1, #plain do
		out[n] = ALPHABET[(PLACE[plain:sub(n, n)] + Shift(n)) % SIZE + 1]
	end
	return Code(plain) .. table.concat(out)
end

-- the plain message, or nil when the code does not match
local function Unwire(text)
	if #text <= WIRE_CODE then
		return nil
	end
	local out = {}
	for n = 1, #text - WIRE_CODE do
		local place = PLACE[text:sub(WIRE_CODE + n, WIRE_CODE + n)]
		if not place then
			return nil
		end
		out[n] = ALPHABET[(place - Shift(n)) % SIZE + 1]
	end
	local plain = table.concat(out)
	if Code(plain) ~= text:sub(1, WIRE_CODE) then
		return nil
	end
	return plain
end
ns.CommunityWire, ns.CommunityUnwire = Wire, Unwire   -- for the tests

local function Send(msg)
	if status ~= "joined" or not channelNumber then
		return
	end
	local result = C_ChatInfo.SendAddonMessage(PREFIX, Wire(msg), "CHANNEL", channelNumber)
	local check = Check()
	check.sent = (check.sent or 0) + 1
	check.lastResult = result
	if result == THROTTLED then
		check.throttled = (check.throttled or 0) + 1
	elseif result ~= nil and result ~= 0 and result ~= true then
		check.failed = (check.failed or 0) + 1
	end
	return result
end

local function Hello()
	local st = ns.db.stats
	lastHello = GetTime()
	Send(("H:%d:%s:%s:%d:%d:%d"):format(PROTOCOL, myID, ns.VERSION, st.reported, st.caught, st.ignored))
end

-- Online now: heard within ONLINE_FOR; this player too, while joined.
function ns.CommunityOnline()
	local now, out = time(), {}
	for _, p in pairs(Players()) do
		if p.heard and now - p.heard <= ONLINE_FOR then
			out[#out + 1] = { name = p.name, v = p.v, r = p.r, c = p.c, i = p.i }
		end
	end
	table.sort(out, function(x, y)
		if x.r ~= y.r then
			return x.r > y.r
		end
		return x.name < y.name
	end)
	return out
end

-- Every copy ever heard (the downloads: one per account, never taken off), with this player's own numbers: players,
-- reports, spam caught, ignores; and how many are online now.
function ns.CommunityTotals()
	local st = ns.db.stats
	local t = { players = 1, r = st.reported, c = st.caught, i = st.ignored, online = 1 }
	local now = time()
	for _, p in pairs(Players()) do
		t.players = t.players + 1
		t.r, t.c, t.i = t.r + p.r, t.c + p.c, t.i + p.i
		if p.heard and now - p.heard <= ONLINE_FOR then
			t.online = t.online + 1
		end
	end
	if status ~= "joined" then
		t.online = 0
	end
	return t
end

function ns.CommunityStatus()
	return status, channelNumber
end

-- A copy's ID: 10 letters and digits, made once per account.
local function NewID()
	local chars = "abcdefghijklmnopqrstuvwxyz0123456789"
	local out = {}
	for n = 1, 10 do
		local k = math.random(1, #chars)
		out[n] = chars:sub(k, k)
	end
	return table.concat(out)
end

------------------------------------------------------------------------------------------------------------------------
-- the relay

local function StopRelay()
	if relay and relay.ticker then
		relay.ticker:Cancel()
	end
	relay = nil
end

-- Everyone this copy knows but the newcomer, the most recently heard first, in messages of at most MESSAGE_MAX.
local function PackRelay(asker)
	local list = {}
	for id, p in pairs(Players()) do
		if id ~= asker then
			list[#list + 1] = { id = id, p = p }
		end
	end
	table.sort(list, function(x, y)
		return x.p.seen > y.p.seen
	end)
	local now = time()
	local head = ("R:%d:%s:"):format(PROTOCOL, asker)
	local lines, entries, length = {}, {}, #head
	for n = 1, math.min(#list, RELAY_MOST) do
		local id, p = list[n].id, list[n].p
		local entry = ("%s,%s,%d,%d,%d,%d"):format(id, p.v, p.r, p.c, p.i, math.floor((now - p.seen) / 60))
		if length + #entry + 1 > MESSAGE_MAX and #entries > 0 then
			lines[#lines + 1] = head .. table.concat(entries, ";")
			entries, length = {}, #head
		end
		entries[#entries + 1] = entry
		length = length + #entry + 1
	end
	if #entries > 0 then
		lines[#lines + 1] = head .. table.concat(entries, ";")
	end
	return lines
end

local RunRelay
local function SendRelayLine()
	if not relay or status ~= "joined" then
		StopRelay()
		return
	end
	if Send(relay.lines[relay.at]) == THROTTLED then
		-- too fast for the game: wait, then the same message again
		local paused = relay
		paused.ticker:Cancel()
		C_Timer.After(RELAY_PAUSE, function()
			if relay == paused then
				RunRelay()
			end
		end)
		return
	end
	Check().relayed = (Check().relayed or 0) + 1
	relay.at = relay.at + 1
	if not relay.lines[relay.at] then
		StopRelay()
	end
end
function RunRelay()
	relay.ticker = C_Timer.NewTicker(RELAY_EVERY, SendRelayLine)
end

-- A newcomer asked: this copy relays if it is among the RELAY_TURNS online copies with the lowest IDs, in its turn,
-- unless a relay for them was heard first (or one of this copy's own is still going).
local function MaybeRelay(asker)
	if relay or relayedFor[asker] then
		return
	end
	local now, ids = time(), { myID }
	for id, p in pairs(Players()) do
		if id ~= asker and p.heard and now - p.heard <= ONLINE_FOR then
			ids[#ids + 1] = id
		end
	end
	table.sort(ids)
	local turn
	for k, id in ipairs(ids) do
		if id == myID then
			turn = k
		end
	end
	if turn > RELAY_TURNS then
		return
	end
	C_Timer.After(1 + (turn - 1) * RELAY_STEP, function()
		if relay or relayedFor[asker] or status ~= "joined" then
			return
		end
		local lines = PackRelay(asker)
		if #lines == 0 then
			return
		end
		relayedFor[asker] = true
		relay = { asker = asker, lines = lines, at = 1 }
		RunRelay()
	end)
end

-- A relay heard (whoever it was for): players not known yet are added; a known one takes the relayed numbers only
-- when they are newer than its own. They count in the totals, not as online (only a hello says that).
local function MergeRelay(rest)
	local asker, body = rest:match("^(%w+):(.*)$")
	if not asker then
		return
	end
	relayedFor[asker] = true
	local now, added = time(), 0
	for entry in body:gmatch("[^;]+") do
		local id, v, r, c, i, age = entry:match("^(%w+),([%w%.%-]+),(%d+),(%d+),(%d+),(%d+)$")
		if id and id ~= myID and #id <= 16 then
			r, c, i, age = tonumber(r), tonumber(c), tonumber(i), tonumber(age)
			if r <= MOST.r and c <= MOST.c and i <= MOST.i then
				local seen = now - age * 60
				local p = Players()[id]
				if not p then
					Players()[id] = { v = v, r = r, c = c, i = i, seen = seen, first = seen }
					added = added + 1
				elseif seen > p.seen then
					p.v, p.r, p.c, p.i, p.seen = v, r, c, i, seen
				end
			end
		end
	end
	Check().relaysHeard = (Check().relaysHeard or 0) + 1
	Check().relayedPlayers = (Check().relayedPlayers or 0) + added
	ns.Fire("COMMUNITY_CHANGED")
end

------------------------------------------------------------------------------------------------------------------------

local function Heard(text, sender)
	local kind, protocol, rest = text:match("^(%u):(%d+):?(.*)$")
	if tonumber(protocol) ~= PROTOCOL then
		return   -- another version's messages (0.1.4-beta1/2 sent 1)
	end
	if kind == "Q" then
		local asker = rest:match("^(%w+)$")
		if asker == myID then
			return   -- our own question, back from the channel
		end
		-- a newcomer asks who is there: a hello after a moment (spread out), unless many are online already
		if #ns.CommunityOnline() < ANSWER_UNDER then
			C_Timer.After(2 + math.random() * 10, function()
				if GetTime() - lastHello >= ANSWER_GAP then
					Hello()
				end
			end)
		end
		if asker then
			MaybeRelay(asker)
		end
		return
	elseif kind == "R" then
		MergeRelay(rest)
		return
	elseif kind ~= "H" then
		return
	end
	local id, v, r, c, i = rest:match("^(%w+):([%w%.%-]+):(%d+):(%d+):(%d+)$")
	if not id then
		return
	end
	local check = Check()
	if id == myID then   -- our own hello, back from the channel
		check.echoes = (check.echoes or 0) + 1
		return
	end
	r, c, i = tonumber(r), tonumber(c), tonumber(i)
	if r > MOST.r or c > MOST.c or i > MOST.i then
		return
	end
	-- one entry per copy: a player's alts on one account share its totals and count once (the last name heard)
	local p = Players()[id]
	local isNew = not p
	Players()[id] = { name = sender, v = v, r = r, c = c, i = i, seen = time(), heard = time(),
		first = p and p.first or time() }
	check.heard = (check.heard or 0) + 1
	check.lastHeard = date("%Y-%m-%d %H:%M:%S")
	if ns.IsNewerRelease(v) then
		local newest = Release(ns.communityDB.newest)
		if not newest or Later(Release(v), newest) then
			ns.communityDB.newest = v   -- the Scorecard names it
		end
		if ns.settings.versionNotice and not noticeShown then
			noticeShown = true
			ns.Print(("A newer version, %s, is out: get it on CurseForge or your add-on app."):format(v))
		end
	end
	ns.Fire("COMMUNITY_CHANGED", isNew)
end

local function OnAddonMessage(_, prefix, text, chatType, sender)
	if prefix ~= PREFIX or chatType ~= "CHANNEL" then
		return
	end
	if not (canaccessvalue(text) and canaccessvalue(sender)) or type(text) ~= "string" or type(sender) ~= "string" then
		return
	end
	Check().lastSender = sender
	local plain = Unwire(text)
	if not plain then
		Check().rejected = (Check().rejected or 0) + 1   -- not ours: typed by hand, edited, or an older beta
		return
	end
	Heard(plain, sender)
end

local function Joined(number)
	if status == "joined" then
		return
	end
	status, channelNumber = "joined", number
	local check = Check()
	check.joinedAt = date("%Y-%m-%d %H:%M:%S")
	check.number = number
	Send(("Q:%d:%s"):format(PROTOCOL, myID))
	Hello()
	if helloTicker then
		helloTicker:Cancel()
	end
	helloTicker = C_Timer.NewTicker(HEARTBEAT, Hello)
	ns.Fire("COMMUNITY_CHANGED")
end

local function Join()
	if not ns.settings.community or status == "joining" or status == "joined" then
		return
	end
	local number = GetChannelName(ns.CHANNEL)
	if number and number > 0 then
		Joined(number)
		return
	end
	status = "joining"
	Check().joinFn = type(JoinTemporaryChannel)
	-- no chat window: the channel shows in none of them
	JoinTemporaryChannel(ns.CHANNEL)
	ns.Fire("COMMUNITY_CHANGED")
	C_Timer.After(JOIN_WAIT, function()
		if status ~= "joining" then
			return
		end
		number = GetChannelName(ns.CHANNEL)
		if number and number > 0 then
			Joined(number)
		else
			status = "failed"
			Check().failedAt = date("%Y-%m-%d %H:%M:%S")
			ns.Fire("COMMUNITY_CHANGED")
		end
	end)
end

local function Leave()
	StopRelay()
	if helloTicker then
		helloTicker:Cancel()
		helloTicker = nil
	end
	if status == "joined" or status == "joining" then
		LeaveChannelByName(ns.CHANNEL)
	end
	status, channelNumber = "off", nil
	ns.Fire("COMMUNITY_CHANGED")
end

-- the setting: join or leave now
function ns.SetCommunity(on)
	ns.settings.community = on
	if on then
		status = "waiting"
		Join()
	else
		Leave()
	end
end

-- the channel's own notices ("Joined Channel: [5. ChatSpamReporter]"): ours are kept out of chat
local function IsOurs(baseName, channelName)
	if canaccessvalue(baseName) and type(baseName) == "string" and baseName ~= "" then
		return baseName:lower() == ns.CHANNEL:lower()
	end
	if canaccessvalue(channelName) and type(channelName) == "string" then
		return channelName:lower():match("^%d+%. (.*)$") == ns.CHANNEL:lower()
	end
	return false
end
ns.IsCommunityChannel = IsOurs

local function NoticeFilter(_, _, notice, _, _, channelName, _, _, _, number, baseName)
	return IsOurs(baseName, channelName)
end

local function OnNotice(_, notice, _, _, channelName, _, _, _, number, baseName)
	if not IsOurs(baseName, channelName) or not canaccessvalue(notice) then
		return
	end
	if notice == "YOU_JOINED" or notice == "YOU_CHANGED" then
		if status == "joining" and ns.settings.community then
			Joined(canaccessvalue(number) and tonumber(number) or GetChannelName(ns.CHANNEL))
		end
	elseif notice == "YOU_LEFT" then
		if status == "joined" then
			StopRelay()
			status, channelNumber = "off", nil
			if helloTicker then
				helloTicker:Cancel()
				helloTicker = nil
			end
			ns.Fire("COMMUNITY_CHANGED")
		end
	end
end

ns.On("LOADED", function()
	local db = ns.db
	-- a saved list per track: communityLive for releases, communityBeta for betas
	db.community = nil   -- 0.1.4's betas kept theirs here: test numbers, carried into neither
	local key = ns.COMMUNITY_TRACK == "beta" and "communityBeta" or "communityLive"
	db[key] = db[key] or {}
	local store = db[key]
	ns.communityDB = store
	if store.protocol ~= PROTOCOL then
		store.players = nil
		store.protocol = PROTOCOL
	end
	store.id = store.id or NewID()
	myID = store.id
	store.players = store.players or {}   -- [copy's ID] = { name, v, r, c, i, seen, heard, first }
	-- this session's join and message counts, and the name this character goes by (for the test)
	store.check = { me = UnitName("player") }
	if store.newest and not ns.IsNewerRelease(store.newest) then
		store.newest = nil   -- this copy has caught up
	end
	C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
	ns.Listen("CHAT_MSG_ADDON", OnAddonMessage)
	ns.Listen("CHAT_MSG_CHANNEL_NOTICE", OnNotice)
	ChatFrameUtil.AddMessageEventFilter("CHAT_MSG_CHANNEL_NOTICE", NoticeFilter)
	ChatFrameUtil.AddMessageEventFilter("CHAT_MSG_CHANNEL_NOTICE_USER", NoticeFilter)
	if ns.settings.community then
		status = "waiting"
		C_Timer.After(JOIN_AFTER, Join)
	end
end)

------------------------------------------------------------------------------------------------------------------------
-- the Share box: the CurseForge link, selected, for the player's own Ctrl+C (no add-on may write the clipboard)

local share
function ns.ShowShare()
	if not share then
		local UI = ns.UI
		local f = CreateFrame("Frame", "SpamReporterShare", UIParent, "BackdropTemplate")
		f:SetSize(440, 132)
		f:SetPoint("CENTER", 0, 120)
		f:SetFrameStrata("FULLSCREEN_DIALOG")
		f:EnableMouse(true)
		f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
			edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", tile = true, tileSize = 32, edgeSize = 32,
			insets = { left = 11, right = 12, top = 12, bottom = 11 } })
		local title = UI.Label(f, "GameFontNormalLarge", "Share " .. ns.TITLE)
		title:SetPoint("TOP", 0, -20)
		f.hint = UI.Label(f, "GameFontHighlight")
		f.hint:SetPoint("TOP", title, "BOTTOM", 0, -8)
		f.hint:SetWidth(390)
		f.hint:SetJustifyH("CENTER")
		local box = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
		box:SetSize(380, 20)
		box:SetPoint("TOP", f.hint, "BOTTOM", 0, -8)
		box:SetAutoFocus(false)
		box:SetScript("OnTextChanged", function(self, userInput)
			if userInput then   -- read-only: typing puts the link back
				self:SetText(ns.URL)
				self:HighlightText()
			end
		end)
		box:SetScript("OnMouseUp", function(self)
			self:HighlightText()
		end)
		box:SetScript("OnKeyDown", function(self, key)
			if key == "C" and ns.CopyDown() then
				self.copying = true
			end
		end)
		box:SetScript("OnKeyUp", function(self, key)
			if key == "C" and self.copying then
				self.copying = nil
				f.hint:SetText("|cff40ff40Copied.|r Paste it anywhere: Discord, a forum, a friend's whisper.")
			end
		end)
		box:SetScript("OnEscapePressed", function()
			f:Hide()
		end)
		box:SetScript("OnEnterPressed", function()
			f:Hide()
		end)
		f.box = box
		local close = UI.Button(f, "Close", 120, function()
			f:Hide()
		end)
		close:SetPoint("BOTTOM", 0, 16)
		share = f
	end
	share.hint:SetText("Press |cffffd100" .. ns.CopyKeys() .. "|r to copy the link to its CurseForge page.")
	share.box:SetText(ns.URL)
	share:Show()
	share.box:SetFocus()
	share.box:HighlightText()
end

------------------------------------------------------------------------------------------------------------------------
-- what the window shows: the line at its top, and the community part of the Scorecard (Stats.lua)

local Num = ns.Num
local ONLINE_NAMED = 40   -- the Scorecard names this many of the players online, then "and N more"

-- /srep bignumbers: the window shows sample big numbers (a look at 12.34K, 1.50B ...). Only what the window shows:
-- nothing is saved, the hellos still carry the real totals, and a /reload ends it.
local SAMPLE_GLOBAL = { players = 12345, online = 1234, r = 987654321, c = 1500000000, i = 4350000 }
ns.SAMPLE_YOURS = { reported = 9999, today = 12345, streak = 42, ignored = 999999, caught = 1234567890,
	bestDay = 4350000, notSpam = 123456, cleared = 98765432, sweeps = 2000000000000 }

function ns.ToggleBigNumbers()
	ns.bigNumbers = not ns.bigNumbers
	ns.Print(ns.bigNumbers and "Showing sample big numbers. Nothing is saved or sent; /srep bignumbers again (or "
		.. "/reload) ends it." or "Back to your real numbers.")
	ns.ShowWindow("score")
end

-- the global numbers the window shows: the real ones, or the sample
function ns.ShownTotals()
	return ns.bigNumbers and SAMPLE_GLOBAL or ns.CommunityTotals()
end

-- The line at the top of the window.
function ns.CommunityLine()
	if status == "off" then
		return "|cff808080Community: off (Settings)|r"
	elseif status == "failed" then
		return "|cffff8040Community: could not join its channel (the Scorecard says why)|r"
	elseif status ~= "joined" then
		return "|cffaaaaaaCommunity: finding other players with " .. ns.TITLE .. "...|r"
	end
	local t = ns.ShownTotals()
	return ("|TInterface\\FriendsFrame\\StatusIcon-Online:14|t |cffffd100%s online now|r   %s downloads   %s spammers "
		.. "reported"):format(ns.Short(t.online), ns.Short(t.players), ns.Short(t.r))
end

-- The mouse over the top line: the full numbers.
function ns.CommunityTooltip(owner)
	local t = ns.ShownTotals()
	GameTooltip:SetOwner(owner, "ANCHOR_BOTTOM")
	GameTooltip:SetText("Global: everyone with " .. ns.TITLE)
	if status == "joined" then
		GameTooltip:AddDoubleLine("Online now", Num(t.online), 1, 0.82, 0, 1, 1, 1)
	end
	GameTooltip:AddDoubleLine("Downloads", Num(t.players), 1, 0.82, 0, 1, 1, 1)
	GameTooltip:AddDoubleLine("Spammers reported", Num(t.r), 1, 0.82, 0, 1, 1, 1)
	GameTooltip:AddDoubleLine("Spam caught", Num(t.c), 1, 0.82, 0, 1, 1, 1)
	GameTooltip:AddDoubleLine("Players ignored", Num(t.i), 1, 0.82, 0, 1, 1, 1)
	GameTooltip:AddLine("Click for the Scorecard.", 0.6, 0.6, 0.6)
	GameTooltip:Show()
end

-- The Scorecard's line under the community heading.
function ns.CommunityStatusText()
	local text
	if status == "joined" then
		text = ("Every copy of the add-on ever heard, you included: Downloads goes up by one for each new one, Online "
			.. "now is who is on. They find each other through the hidden channel %s (/%d) and share only their "
			.. "version and their own totals."):format(ns.CHANNEL, channelNumber or 0)
	elseif status == "failed" then
		text = "|cffff8040Could not join the hidden channel " .. ns.CHANNEL .. ".|r A character can be in 10 "
			.. "channels at most: leave one you do not use (/leave and its number), then turn Community off and on "
			.. "in Settings."
	elseif status == "off" then
		text = "Community is off: turn it on in Settings to see how many players have " .. ns.TITLE .. "."
	else
		text = "Joining the hidden channel " .. ns.CHANNEL .. "..."
	end
	if ns.bigNumbers then
		text = "|cffff8040Sample numbers: /srep bignumbers again (or /reload) ends it.|r " .. text
	end
	local newest = ns.communityDB.newest
	if newest then
		text = text .. ("\n|cffffd100A newer version, %s, is out.|r Get it on CurseForge or your add-on app.")
			:format(newest)
	end
	return text
end

-- The players online now, each name a link: a click whispers them, the mouse over it shows their numbers.
function ns.CommunityOnlineText()
	if status ~= "joined" then
		return ""
	end
	local online = ns.CommunityOnline()
	if #online == 0 then
		return "|cffaaaaaaOnline now: nobody else yet. Share the add-on (top right) and they show up here.|r"
	end
	local names = {}
	for i = 1, math.min(#online, ONLINE_NAMED) do
		local p = online[i]
		names[i] = ("|Hplayer:%s|h|cffffffff[%s]|r|h"):format(p.name, Ambiguate(p.name, "short"))
	end
	local more = #online > ONLINE_NAMED and (" and %d more"):format(#online - ONLINE_NAMED) or ""
	return "|cffffd100Online now|r (click a name to whisper): " .. table.concat(names, " ") .. more
end

-- the mouse over a name in that line
function ns.CommunityPlayerTooltip(owner, name)
	local p
	for _, q in pairs(Players()) do
		if q.name == name and (not p or q.seen > p.seen) then
			p = q
		end
	end
	if not p then
		return
	end
	GameTooltip:SetOwner(owner, "ANCHOR_CURSOR")
	GameTooltip:SetText(Ambiguate(name, "short"))
	GameTooltip:AddLine(("Version %s"):format(p.v), 1, 1, 1)
	GameTooltip:AddLine(("%s reported, %s spam caught, %s ignored"):format(Num(p.r), Num(p.c), Num(p.i)), 1, 1, 1)
	GameTooltip:AddLine("Click to whisper.", 0.6, 0.6, 0.6)
	GameTooltip:Show()
end
