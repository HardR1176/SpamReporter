-- SpamReporter: the community. Copies of the add-on on one realm find each other through a hidden chat channel of
-- their own and pass add-on messages there: who runs it, which version, and each player's own totals. Never other
-- players' names or chat. Also the Share box (the CurseForge link to copy).
local _, ns = ...

ns.CHANNEL = "ChatSpamReporter"
ns.URL = "https://www.curseforge.com/wow/addons/chat-spam-reporter"
local PREFIX = "CSRep"
local PROTOCOL = 1
local JOIN_AFTER = 15     -- seconds after login: the game's own channels (General, Trade...) take their numbers first
local JOIN_WAIT = 20      -- no answer from the channel this long after asking to join: it failed
local HEARTBEAT = 300     -- each copy says hello every 5 minutes ...
local ONLINE_FOR = 720    -- ... and counts as online for 12 minutes after its last hello
local KEEP_DAYS = 90      -- the community totals: everyone heard in the last 90 days
local ANSWER_UNDER = 50   -- a newcomer's question is answered while fewer are online; above, the hellos fill in
local ANSWER_GAP = 30     -- and only by a copy that has not said hello this recently
-- a copy's numbers above these are not believed (someone sending made-up totals): the player is left out
local MOST = { r = 100000, c = 10000000, i = 1000000 }

local status = "off"      -- "off", "waiting" (to join), "joining", "joined", "failed"
local channelNumber       -- our channel's number (/5...) once joined
local lastHello = -math.huge
local helloTicker
local noticeShown         -- the newer-version chat line, once a session
local myName

local function Players()
	return ns.db.community.players
end

local function Check()
	return ns.db.community.check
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

local function Send(msg)
	if status ~= "joined" or not channelNumber then
		return
	end
	local result = C_ChatInfo.SendAddonMessage(PREFIX, msg, "CHANNEL", channelNumber)
	local check = Check()
	check.sent = (check.sent or 0) + 1
	check.lastResult = result
	if result ~= nil and result ~= 0 and result ~= true then
		check.failed = (check.failed or 0) + 1
	end
end

local function Hello()
	local st = ns.db.stats
	lastHello = GetTime()
	Send(("H:%d:%s:%d:%d:%d"):format(PROTOCOL, ns.VERSION, st.reported, st.caught, st.ignored))
end

-- Online now: heard within ONLINE_FOR; this player too, while joined.
function ns.CommunityOnline()
	local now, out = time(), {}
	for name, p in pairs(Players()) do
		if now - p.seen <= ONLINE_FOR then
			out[#out + 1] = { name = name, v = p.v, r = p.r, c = p.c, i = p.i }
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

-- Everyone heard in the last KEEP_DAYS, with this player's own numbers: players, reports, spam caught, ignores.
function ns.CommunityTotals()
	local st = ns.db.stats
	local t = { players = 1, r = st.reported, c = st.caught, i = st.ignored, online = 1 }
	local now = time()
	for _, p in pairs(Players()) do
		t.players = t.players + 1
		t.r, t.c, t.i = t.r + p.r, t.c + p.c, t.i + p.i
		if now - p.seen <= ONLINE_FOR then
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

local function Prune()
	local oldest = time() - KEEP_DAYS * 86400
	for name, p in pairs(Players()) do
		if p.seen < oldest then
			Players()[name] = nil
		end
	end
end

local function IsMe(sender)
	return sender == myName or sender == UnitName("player")
end

local function Heard(text, sender)
	local kind, rest = text:match("^(%u):(.*)$")
	if kind == "Q" then
		-- a newcomer asks who is there: answer after a moment (spread out), unless many are online already
		if #ns.CommunityOnline() < ANSWER_UNDER then
			C_Timer.After(2 + math.random() * 10, function()
				if GetTime() - lastHello >= ANSWER_GAP then
					Hello()
				end
			end)
		end
		return
	end
	if kind ~= "H" then
		return
	end
	local protocol, v, r, c, i = rest:match("^(%d+):([%w%.%-]+):(%d+):(%d+):(%d+)$")
	if not protocol then
		return
	end
	r, c, i = tonumber(r), tonumber(c), tonumber(i)
	if r > MOST.r or c > MOST.c or i > MOST.i then
		return
	end
	local p = Players()[sender]
	local isNew = not p
	Players()[sender] = { v = v, r = r, c = c, i = i, seen = time(), first = p and p.first or time() }
	local check = Check()
	check.heard = (check.heard or 0) + 1
	check.lastHeard = date("%Y-%m-%d %H:%M:%S")
	if ns.IsNewerRelease(v) then
		local newest = Release(ns.db.community.newest)
		if not newest or Later(Release(v), newest) then
			ns.db.community.newest = v   -- the window's Community page names it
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
	if IsMe(sender) then
		return
	end
	Heard(text, sender)
end

local function Joined(number)
	if status == "joined" then
		return
	end
	status, channelNumber = "joined", number
	local check = Check()
	check.joinedAt = date("%Y-%m-%d %H:%M:%S")
	check.number = number
	Send("Q:" .. PROTOCOL)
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
	db.community = db.community or {}
	db.community.players = db.community.players or {}   -- [Name-Realm] = { v, r, c, i, seen, first }
	db.community.check = {}                             -- this session's join and message counts (for the test)
	if db.community.newest and not ns.IsNewerRelease(db.community.newest) then
		db.community.newest = nil   -- this copy has caught up
	end
	Prune()
	local realm = GetNormalizedRealmName and GetNormalizedRealmName()
	myName = UnitName("player") .. (realm and realm ~= "" and ("-" .. realm) or "")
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
-- the Community page: opened from the line at the top of the window

local UI = ns.UI
local Num = ns.Num
local VW = UI.VIEW_W
local floor = math.floor
local ONLINE_SHOWN = 100
local ROW_H = 24

local TILES = { { "online", "Online now" }, { "players", "Players" }, { "r", "Spammers reported" },
	{ "c", "Spam caught" }, { "i", "Players ignored" } }

-- The line at the top of the window.
function ns.CommunityLine()
	if status == "off" then
		return "|cff808080Community: off (Settings)|r"
	elseif status == "failed" then
		return "|cffff8040Community: could not join its channel. Click for why.|r"
	elseif status ~= "joined" then
		return "|cffaaaaaaCommunity: finding other players with " .. ns.TITLE .. "...|r"
	end
	local t = ns.CommunityTotals()
	return ("|TInterface\\FriendsFrame\\StatusIcon-Online:14|t |cffffd100%s online now|r   %s players   %s spammers "
		.. "reported"):format(Num(t.online), Num(t.players), Num(t.r))
end

local function StatusText()
	local text
	if status == "joined" then
		text = ("|cff40ff40In the hidden channel %s (/%d).|r Players show up within 5 minutes of logging in; the "
			.. "totals count everyone heard in the last %d days, with you."):format(ns.CHANNEL, channelNumber or 0,
			KEEP_DAYS)
	elseif status == "failed" then
		text = "|cffff8040Could not join the hidden channel " .. ns.CHANNEL .. ".|r A character can be in 10 "
			.. "channels at most: leave one you do not use (/leave and its number), then turn Community off and on "
			.. "in Settings."
	elseif status == "off" then
		text = "Community is off: turn it on in Settings to see other players and the totals."
	else
		text = "Joining the hidden channel " .. ns.CHANNEL .. "..."
	end
	local newest = ns.db.community.newest
	if newest then
		text = text .. ("\n|cffffd100A newer version, %s, is out.|r Get it on CurseForge or your add-on app.")
			:format(newest)
	end
	return text
end

local function MakeRow(parent)
	local f = CreateFrame("Frame", nil, parent)
	f:SetHeight(ROW_H)
	local bg = f:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(1, 1, 1, 0.04)
	f.bg = bg
	f.name = UI.Label(f, "GameFontHighlight")
	f.name:SetPoint("LEFT", 6, 0)
	f.name:SetWidth(220)
	f.name:SetWordWrap(false)
	f.version = UI.Label(f, "GameFontHighlightSmall")
	f.version:SetPoint("LEFT", 232, 0)
	f.version:SetWidth(90)
	f.version:SetWordWrap(false)
	f.whisper = UI.Button(f, "Whisper", 80, function()
		ChatFrameUtil.SendTell(f.who)
	end)
	f.whisper:SetPoint("RIGHT", -4, 0)
	f.reported = UI.Label(f, "GameFontHighlightSmall")
	f.reported:SetPoint("LEFT", 328, 0)
	f.reported:SetPoint("RIGHT", f.whisper, "LEFT", -8, 0)
	f.reported:SetWordWrap(false)
	return f
end

local function MakeView(parent)
	local v = UI.Area(parent)
	UI.Title(v, "Community", "Players on this realm who run " .. ns.TITLE .. " find each other through a hidden "
		.. "channel. Each copy shares only its version and its player's own totals: never chat, and never the players "
		.. "they report.")
	v.tiles = {}
	local tiles = {}
	for i, t in ipairs(TILES) do
		local f = CreateFrame("Frame", nil, v)
		f:SetHeight(58)
		local bg = f:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		bg:SetColorTexture(1, 0.82, 0, 0.14)
		f.value = UI.Label(f, "GameFontNormalHuge")
		f.value:SetPoint("TOP", 0, -8)
		f.value:SetJustifyH("CENTER")
		local caption = UI.Label(f, "GameFontHighlightSmall", t[2])
		caption:SetPoint("BOTTOM", 0, 7)
		caption:SetJustifyH("CENTER")
		tiles[i] = f
		v.tiles[t[1]] = f
	end
	local function LayoutTiles(vw)
		local tw = floor((vw - 4 * 8) / 5)
		for i, f in ipairs(tiles) do
			f:SetWidth(tw)
			f:ClearAllPoints()
			f:SetPoint("TOPLEFT", 6 + (i - 1) * (tw + 8), -60)
		end
	end
	LayoutTiles(VW)
	UI.OnWidth(v, LayoutTiles)
	v.status = UI.Label(v, "GameFontHighlightSmall")
	v.status:SetPoint("TOPLEFT", 6, -128)
	v.status:SetWidth(VW)
	UI.OnWidth(v, function(vw)
		v.status:SetWidth(vw)
	end)
	v.listTitle = UI.Label(v, "GameFontNormal")
	v.listTitle:SetPoint("TOPLEFT", 6, -172)
	local scroll, content = UI.Scroll(v)
	scroll:SetPoint("TOPLEFT", 6, -192)
	scroll:SetPoint("BOTTOMRIGHT", -28, 4)
	content:SetSize(VW - 28, 10)
	v.content = content
	v.rows = {}
	UI.FitWidth(scroll, content, function(w)
		for _, row in ipairs(v.rows) do
			row:SetWidth(w)
		end
	end)
	v.empty = UI.Label(content, "GameFontDisable")
	v.empty:SetPoint("TOPLEFT", 6, -6)
	return v
end

local function RefreshView(v)
	local t = ns.CommunityTotals()
	for key, tile in pairs(v.tiles) do
		tile.value:SetFontObject(GameFontNormalHuge)
		tile.value:SetText(Num(t[key]))
		if tile.value:GetStringWidth() > tile:GetWidth() - 8 then
			tile.value:SetFontObject(GameFontNormalLarge)
		end
	end
	v.status:SetText(StatusText())
	local online = status == "joined" and ns.CommunityOnline() or {}
	v.listTitle:SetText(("Online now with %s: %d besides you"):format(ns.TITLE, #online))
	v.empty:SetShown(#online == 0)
	v.empty:SetText(status == "joined" and "Nobody else yet. Share the add-on (the button at the top) and they "
		.. "show up here." or "")
	local shown = math.min(#online, ONLINE_SHOWN)
	for i = 1, shown do
		local row = v.rows[i]
		if not row then
			row = MakeRow(v.content)
			row:SetPoint("TOPLEFT", 0, -(i - 1) * (ROW_H + 2))
			row:SetWidth(v.content:GetWidth())
			v.rows[i] = row
		end
		local p = online[i]
		row.who = p.name
		row.name:SetText(Ambiguate(p.name, "short"))
		row.version:SetText(ns.IsNewerRelease(p.v) and ("|cff40ff40" .. p.v .. "|r") or p.v)
		row.reported:SetText(("%s reported, %s caught"):format(Num(p.r), Num(p.c)))
		row:Show()
	end
	for i = shown + 1, #v.rows do
		v.rows[i]:Hide()
	end
	v.content:SetHeight(math.max(10, shown * (ROW_H + 2)))
end

ns.AddView({ key = "community", label = "Community", hidden = true, make = MakeView, refresh = RefreshView,
	live = true })
