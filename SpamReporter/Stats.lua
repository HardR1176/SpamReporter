-- SpamReporter: the stats views in the window, under "Your stats": the Scorecard, Chat stats (yours, and every
-- player heard) and Achievements.
local _, ns = ...

local UI = ns.UI
local Label, Tooltip = UI.Label, UI.Tooltip
local VW = UI.VIEW_W
local floor = math.floor

local Num = ns.Num   -- 12345 -> "12,345" (Score.lua)

-- A view. OnWidth(v, fn): fn(vw) whenever the window is resized, vw the content width (VW at the smallest size).
local function Area(parent)
	local v = CreateFrame("Frame", nil, parent)
	v:SetPoint("TOPLEFT", UI.SIDE_W, -4)
	v:SetPoint("BOTTOMRIGHT", -4, 4)
	v.widthFns = {}
	v:SetScript("OnSizeChanged", function(self, w)
		for _, fn in ipairs(self.widthFns) do
			fn(w - 36)
		end
	end)
	v:Hide()
	return v
end

local function OnWidth(v, fn)
	v.widthFns[#v.widthFns + 1] = fn
end

local function Bar(parent, w, h)
	local b = CreateFrame("StatusBar", nil, parent)
	b:SetSize(w, h)
	b:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
	b:SetStatusBarColor(1, 0.82, 0)
	local bg = b:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0, 0, 0, 0.5)
	b:SetMinMaxValues(0, 1)
	b:SetValue(0)
	return b
end

local function Scroll(parent)
	local scroll = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
	local content = CreateFrame("Frame", nil, scroll)
	scroll:SetScrollChild(content)
	return scroll, content
end

UI.Area, UI.OnWidth, UI.Scroll = Area, OnWidth, Scroll   -- for the Community page (Community.lua)

local function Title(v, text, sub)
	local title = Label(v, "GameFontNormalLarge", text)
	title:SetPoint("TOPLEFT", 6, -6)
	v.sub = Label(v, "GameFontHighlightSmall", sub)
	v.sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
	v.sub:SetWidth(VW)
	OnWidth(v, function(vw)
		v.sub:SetWidth(vw)
	end)
	return title
end
UI.Title = Title

------------------------------------------------------------------------------------------------------------------------
-- the scorecard

local TILES = {
	{ "reported", "Reported" }, { "today", "Reported today" }, { "streak", "Best streak" }, { "ignored", "Ignored" },
	{ "caught", "Spam caught" },
	{ "bestDay", "Best day" }, { "notSpam", "Not spam" }, { "cleared", "Cleared" }, { "sweeps", "Clean sweeps" },
	{ "ach", "Achievements" },
}

-- the community's part of the Scorecard: everyone with the add-on (Community.lua)
-- Downloads: every copy ever heard, one per account (never taken off); Online now: who is on
local COMMUNITY_TILES = { { "players", "Downloads" }, { "online", "Online now" }, { "r", "Spammers reported" },
	{ "c", "Spam caught" }, { "i", "Players ignored" } }

local GLOBAL = { 0.35, 0.7, 1 }   -- the global part's colour: blue, apart from your own gold

-- A tile: a big number over its caption. color: the number's and the tile's colour (default gold).
local function Tile(parent, caption, alpha, color)
	local f = CreateFrame("Frame", nil, parent)
	f:SetHeight(58)
	local bg = f:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	local r, g, b = 1, 0.82, 0
	if color then
		r, g, b = color[1], color[2], color[3]
	end
	bg:SetColorTexture(r, g, b, alpha)
	f.value = Label(f, "GameFontNormalHuge")
	f.value:SetPoint("TOP", 0, -8)
	f.value:SetJustifyH("CENTER")
	if color then
		f.value:SetTextColor(r, g, b)
	end
	f.caption = Label(f, "GameFontHighlightSmall", caption)
	f.caption:SetPoint("BOTTOM", 0, 7)
	f.caption:SetJustifyH("CENTER")
	-- the mouse over a tile: its full number (the tile may show it short: 12.3K)
	f:EnableMouse(true)
	f:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(self.caption:GetText())
		GameTooltip:AddLine(self.full, 1, 1, 1)
		GameTooltip:Show()
	end)
	f:SetScript("OnLeave", GameTooltip_Hide)
	return f
end

-- n: a number (shown short, in full in the tooltip); or text as it is
local function SetTile(tile, n)
	local text = type(n) == "number" and ns.Short(n) or n
	tile.full = type(n) == "number" and Num(n) or n
	tile.value:SetFontObject(GameFontNormalHuge)
	tile.value:SetText(text)
	if tile.value:GetStringWidth() > tile:GetWidth() - 8 then   -- a big number: a smaller font, inside the tile
		tile.value:SetFontObject(GameFontNormalLarge)
	end
end

-- Global first (everyone with the add-on: tiles, and who is online), in blue; then yours: your tiles, reports by
-- kind, the streak. It scrolls: the window's smallest size does not fit it all.
local function MakeScore(parent)
	local v = Area(parent)
	Title(v, "Scorecard", "Only reports Blizzard accepts count. Fair play counts too: Not spam and Clear have "
		.. "achievements of their own.")
	local scroll, c = Scroll(v)
	scroll:SetPoint("TOPLEFT", v.sub, "BOTTOMLEFT", -6, -6)
	scroll:SetPoint("BOTTOMRIGHT", -28, 4)
	c:SetSize(VW, 600)
	UI.FitWidth(scroll, c)
	v.content = c
	v.communityTitle = Label(c, "GameFontNormal", ns.COMMUNITY_TRACK == "beta"
		and "Global (beta testers only): everyone with a beta of " .. ns.TITLE or "Global: everyone with " .. ns.TITLE)
	v.communityTitle:SetPoint("TOPLEFT", 6, -4)
	v.communityTitle:SetTextColor(GLOBAL[1], GLOBAL[2], GLOBAL[3])
	v.communityStatus = Label(c, "GameFontHighlightSmall")
	v.communityStatus:SetPoint("TOPLEFT", v.communityTitle, "BOTTOMLEFT", 0, -4)
	v.communityTiles = {}
	local cTiles = {}
	for i, t in ipairs(COMMUNITY_TILES) do
		cTiles[i] = Tile(c, t[2], 0.16, GLOBAL)
		v.communityTiles[t[1]] = cTiles[i]
	end
	-- the players online: each name a link (a click whispers them)
	v.online = Label(c, "GameFontHighlightSmall")
	v.online:SetPoint("TOPLEFT", cTiles[1], "BOTTOMLEFT", 0, -8)
	local yoursTitle = Label(c, "GameFontNormal", "Yours")
	yoursTitle:SetPoint("TOPLEFT", v.online, "BOTTOMLEFT", 0, -16)
	v.tiles = {}
	local tiles = {}
	for i, t in ipairs(TILES) do
		tiles[i] = Tile(c, t[2], i <= 5 and 0.14 or 0.07)
		v.tiles[t[1]] = tiles[i]
	end
	c:SetHyperlinksEnabled(true)
	c:SetScript("OnHyperlinkClick", function(_, link)
		local name = link:match("^player:(.+)$")
		if name then
			ChatFrameUtil.SendTell(name)
		end
	end)
	c:SetScript("OnHyperlinkEnter", function(self, link)
		local name = link:match("^player:(.+)$")
		if name then
			ns.CommunityPlayerTooltip(self, name)
		end
	end)
	c:SetScript("OnHyperlinkLeave", GameTooltip_Hide)
	local function Layout(vw)
		local tw = floor((vw - 4 * 8) / 5)
		for i, f in ipairs(tiles) do
			local col, rowN = (i - 1) % 5, floor((i - 1) / 5)
			f:SetWidth(tw)
			f:ClearAllPoints()
			f:SetPoint("TOPLEFT", yoursTitle, "BOTTOMLEFT", col * (tw + 8), -8 - rowN * 66)
		end
		for i, f in ipairs(cTiles) do
			f:SetWidth(tw)
			f:ClearAllPoints()
			f:SetPoint("TOPLEFT", v.communityStatus, "BOTTOMLEFT", (i - 1) * (tw + 8), -8)
		end
		v.communityStatus:SetWidth(vw)
		v.online:SetWidth(vw)
	end
	Layout(VW)
	OnWidth(v, Layout)
	local kindsTitle = Label(c, "GameFontNormal", "Reports by kind of spam")
	kindsTitle:SetPoint("TOPLEFT", tiles[6], "BOTTOMLEFT", 0, -14)
	v.bars = {}
	for i, k in ipairs(ns.KINDS) do
		local name = Label(c, "GameFontHighlight", k.name)
		name:SetPoint("TOPLEFT", kindsTitle, "BOTTOMLEFT", 6, -8 - (i - 1) * 22)
		name:SetWidth(170)
		name:SetWordWrap(false)
		local bar = Bar(c, VW - 260, 14)
		OnWidth(v, function(vw)
			bar:SetWidth(vw - 260)
		end)
		bar:SetPoint("LEFT", name, "RIGHT", 8, 0)
		bar.count = Label(c, "GameFontHighlight")
		bar.count:SetPoint("LEFT", bar, "RIGHT", 8, 0)
		v.bars[k.key] = bar
	end
	v.streak = Label(c, "GameFontHighlight")
	v.streak:SetPoint("TOPLEFT", kindsTitle, "BOTTOMLEFT", 6, -8 - #ns.KINDS * 22 - 8)
	v.streak:SetWidth(VW - 12)
	OnWidth(v, function(vw)
		v.streak:SetWidth(vw - 12)
	end)
	return v
end

local function RefreshScore(v)
	local st = ns.db.stats
	local earned, total = ns.AchievementCount()
	local values = ns.bigNumbers and ns.SAMPLE_YOURS or {   -- the sample: /srep bignumbers (Community.lua)
		reported = st.reported, today = ns.Day().r, streak = st.bestStreak, ignored = st.ignored, caught = st.caught,
		bestDay = st.bestDay, notSpam = st.notSpam, cleared = st.cleared, sweeps = st.sweeps,
	}
	for key, tile in pairs(v.tiles) do
		SetTile(tile, key == "ach" and (earned .. "/" .. total) or values[key])
	end
	local everyone = ns.ShownTotals()
	for key, tile in pairs(v.communityTiles) do
		SetTile(tile, everyone[key])
	end
	v.communityStatus:SetText(ns.CommunityStatusText())
	v.online:SetText(ns.CommunityOnlineText())
	local most = 1
	for _, k in ipairs(ns.KINDS) do
		most = math.max(most, st.byKind[k.key] or 0)
	end
	for key, bar in pairs(v.bars) do
		local n = st.byKind[key] or 0
		bar:SetMinMaxValues(0, most)
		bar:SetValue(n)
		bar.count:SetText(Num(n))
	end
	if ns.streak >= 2 then
		v.streak:SetText(("|cffffd100%s|r %d in a row now: report another within 2 minutes to keep it going.")
			:format(ns.Callout(ns.streak), ns.streak))
	else
		v.streak:SetText("|cffaaaaaaReport spammers within 2 minutes of each other for a streak: Double Kill, "
			.. "Triple Kill, and on.|r")
	end
	-- the scroll height: the tiles, the community part (its lines wrap), the bars and the streak
	v.content:SetHeight(4 + 14 + 4 + v.communityStatus:GetStringHeight() + 8 + 58 + 8 + v.online:GetStringHeight()
		+ 16 + 14 + 8 + 124 + 14 + 14 + 8 + #ns.KINDS * 22 + 8 + v.streak:GetStringHeight() + 12)
end

------------------------------------------------------------------------------------------------------------------------
-- chat stats

local LIST_SHOWN = 200
local PLAYER_ROW_H = 20

local function TypeName(k)
	return ns.CHANNEL_NAMES[k] or k
end

local function PlayerTooltip(row)
	local d = row.data
	if not d then
		return
	end
	local p = d.p
	GameTooltip:SetOwner(row, "ANCHOR_LEFT")
	GameTooltip:SetText(Ambiguate(d.name, "none"))
	GameTooltip:AddLine(("%s messages heard, %s letters"):format(Num(p.n), Num(p.chars or 0)), 1, 1, 1)
	GameTooltip:AddLine(("First heard %s ago, last %s ago"):format(ns.Duration(time() - p.first),
		ns.Duration(time() - (p.last or p.first))), 0.7, 0.7, 0.7)
	GameTooltip:AddLine(" ")
	for _, k in ipairs(ns.CHAT_TYPES) do
		if p.t[k] then
			GameTooltip:AddDoubleLine(TypeName(k), Num(p.t[k]), 1, 0.82, 0, 1, 1, 1)
		end
	end
	if p.recent and #p.recent > 0 then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("Last messages", 1, 0.82, 0)
		for i = #p.recent, 1, -1 do
			local m = p.recent[i]
			GameTooltip:AddLine(("|cffaaaaaa%s ago, %s:|r %s"):format(ns.Duration(time() - m.at), TypeName(m.k),
				(m.text:gsub("|", "||"))), 1, 1, 1, true)
		end
	end
	if ns.db.stats.reported > 0 and ns.db.reported and ns.db.reported[d.name] then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("You reported this player.", 1, 0.5, 0.25)
	end
	GameTooltip:Show()
end

-- the chart of one player (or of you): a bar for each chat type, in that chat's own color
local COLOR_KEYS = { say = "SAY", yell = "YELL", emote = "EMOTE", whisper = "WHISPER", bnet = "BN_WHISPER",
	party = "PARTY", raid = "RAID", instance = "INSTANCE_CHAT", guild = "GUILD", officer = "OFFICER" }
local CHART_W = 300

local function TypeColor(k)
	local info = ChatTypeInfo[COLOR_KEYS[k] or "CHANNEL"]
	if info and info.r then   -- filled in from the player's chat colors once the chat frames load
		return info.r, info.g, info.b
	end
	return 1, 0.82, 0
end

local function MakeDetail(v)
	local d = CreateFrame("Frame", nil, v)
	d:SetAllPoints()
	d:SetFrameLevel(v:GetFrameLevel() + 20)
	d:EnableMouse(true)
	local bg = d:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.05, 0.05, 0.05, 0.97)
	d.title = Label(d, "GameFontNormalLarge")
	d.title:SetPoint("TOPLEFT", 6, -6)
	d.back = UI.Button(d, "Back", 80, function()
		d:Hide()
		v.refreshNow()
	end)
	d.back:SetPoint("TOPRIGHT", -8, -6)
	d.summary = Label(d, "GameFontHighlightSmall")
	d.summary:SetPoint("TOPLEFT", d.title, "BOTTOMLEFT", 0, -6)
	d.summary:SetWidth(VW - 10)
	OnWidth(v, function(vw)
		d.summary:SetWidth(vw - 10)
		d.extra:SetWidth(vw - 16)
		for _, bar in ipairs(d.bars) do
			bar:SetWidth(vw - 260)
		end
	end)
	d.covers = true   -- drawn over the chat view: the layout check looks at this alone while it shows
	d.bars = {}
	for i = 1, #ns.CHAT_TYPES do
		local name = Label(d, "GameFontHighlightSmall")
		name:SetPoint("TOPLEFT", 8, -64 - (i - 1) * 18)
		name:SetWidth(130)
		name:SetWordWrap(false)
		local bar = Bar(d, CHART_W, 13)
		bar:SetPoint("LEFT", name, "RIGHT", 6, 0)
		bar.count = Label(d, "GameFontHighlightSmall")
		bar.count:SetPoint("LEFT", bar, "RIGHT", 6, 0)
		bar.name = name
		d.bars[i] = bar
	end
	d.extra = Label(d, "GameFontHighlightSmall")
	d.extra:SetWidth(VW - 16)
	d.extra:SetJustifyV("TOP")
	d:Hide()
	v.detail = d
end

local function FillDetail(v)
	local d, who = v.detail, v.detailWho
	local chat = ns.db.chat
	local counts, total, chars, swears
	if who == "you" then
		d.title:SetText("You")
		counts, total, chars, swears = chat.sent, chat.sentTotal, chat.sentChars, chat.sentSwears or 0
		d.summary:SetText(("Since %s, on all your characters: %s messages, %s letters."):format(chat.since,
			Num(total), Num(chars)))
	else
		local p = who.p
		d.title:SetText(Ambiguate(who.name, "none"))
		counts, total, chars, swears = p.t, p.n, p.chars or 0, p.swears or 0
		d.summary:SetText(("%s messages heard, %s letters. First heard %s ago, last %s ago."):format(Num(total),
			Num(chars), ns.Duration(time() - p.first), ns.Duration(time() - (p.last or p.first))))
	end
	local list = {}
	for _, k in ipairs(ns.CHAT_TYPES) do
		if (counts[k] or 0) > 0 then
			list[#list + 1] = k
		end
	end
	table.sort(list, function(a, b)
		return counts[a] > counts[b]
	end)
	local most = list[1] and counts[list[1]] or 1
	for i, bar in ipairs(d.bars) do
		local k = list[i]
		bar:SetShown(k ~= nil)
		bar.name:SetShown(k ~= nil)
		bar.count:SetShown(k ~= nil)
		if k then
			bar.name:SetText(TypeName(k))
			bar:SetStatusBarColor(TypeColor(k))
			bar:SetMinMaxValues(0, most)
			bar:SetValue(counts[k])
			bar.count:SetText(Num(counts[k]))
		end
	end
	local lines = {}
	local per = swears > 0 and ("  |cffaaaaaa(one in every %s messages)|r"):format(Num(total / swears)) or ""
	lines[#lines + 1] = "|cffffd100Swear words:|r " .. Num(swears) .. per
	if who ~= "you" then
		if ns.db.reported and ns.db.reported[who.name] then
			lines[#lines + 1] = "|cffff8040You reported this player.|r"
		end
		if ns.db.blocked[who.name] then
			lines[#lines + 1] = "|cffff8040Ignored (all characters).|r"
		end
		local recent = who.p.recent
		if recent and #recent > 0 then
			lines[#lines + 1] = " "
			lines[#lines + 1] = "|cffffd100Last messages|r"
			for i = #recent, 1, -1 do
				local m = recent[i]
				lines[#lines + 1] = ("|cffaaaaaa%s ago, %s:|r %s"):format(ns.Duration(time() - m.at), TypeName(m.k),
					(m.text:gsub("|", "||")))
			end
		end
	end
	d.extra:ClearAllPoints()
	d.extra:SetPoint("TOPLEFT", 8, -64 - math.max(#list, 1) * 18 - 10)
	d.extra:SetText(table.concat(lines, "\n"))
end

local function ShowDetail(v, who)
	v.detailWho = who
	v.detail:Show()
	FillDetail(v)
end

local function MakeChat(parent)
	local v = Area(parent)
	Title(v, "Chat stats", "")
	-- yours, by chat type
	local heads = { { 0, "Chat" }, { 140, "You sent" }, { 210, "You heard" } }
	for _, h in ipairs(heads) do
		local l = Label(v, "GameFontNormalSmall", h[2])
		l:SetPoint("TOPLEFT", 8 + h[1], -62)
	end
	v.lines = {}
	for i, k in ipairs(ns.CHAT_TYPES) do
		local y = -78 - (i - 1) * 17
		local name = Label(v, "GameFontHighlightSmall", TypeName(k))
		name:SetPoint("TOPLEFT", 8, y)
		local sent = Label(v, "GameFontHighlightSmall")
		sent:SetPoint("TOPLEFT", 148, y)
		local heard = Label(v, "GameFontHighlightSmall")
		heard:SetPoint("TOPLEFT", 218, y)
		v.lines[k] = { sent = sent, heard = heard }
	end
	local y = -78 - #ns.CHAT_TYPES * 17 - 4
	local total = Label(v, "GameFontNormalSmall", "All chat")
	total:SetPoint("TOPLEFT", 8, y)
	v.sentTotal = Label(v, "GameFontNormalSmall")
	v.sentTotal:SetPoint("TOPLEFT", 148, y)
	v.heardTotal = Label(v, "GameFontNormalSmall")
	v.heardTotal:SetPoint("TOPLEFT", 218, y)

	-- everyone heard
	local x = 300
	v.playersTitle = Label(v, "GameFontNormal")
	v.playersTitle:SetPoint("TOPLEFT", x, -58)
	local search = CreateFrame("EditBox", nil, v, "InputBoxTemplate")
	search:SetSize(160, 20)
	search:SetPoint("TOPLEFT", x + 6, -78)
	search:SetAutoFocus(false)
	search.hint = Label(search, "GameFontDisableSmall", "Search a name")
	search.hint:SetPoint("LEFT", 2, 0)
	search:SetScript("OnTextChanged", function(self)
		self.hint:SetShown(self:GetText() == "")
		v.search = self:GetText()
		if v.refreshNow then
			v.refreshNow()
		end
	end)
	search:SetScript("OnEscapePressed", search.ClearFocus)
	search:SetScript("OnEnterPressed", search.ClearFocus)
	local mine = UI.Button(v, "Your chart", 96, function()
		ShowDetail(v, "you")
	end)
	mine:SetPoint("LEFT", search, "RIGHT", 10, 0)
	local scroll, content = Scroll(v)
	scroll:SetPoint("TOPLEFT", x, -104)
	scroll:SetPoint("BOTTOMRIGHT", -26, 4)
	content:SetSize(VW - x - 20, 1)
	UI.FitWidth(scroll, content)
	v.content = content
	v.rows = {}
	v.empty = Label(v, "GameFontDisable", "Nobody heard yet.")
	v.empty.overScroll = true
	v.empty:SetPoint("TOP", scroll, "TOP", 0, -30)
	local hint = Label(v, "GameFontDisableSmall", "Click a player for their chart.")
	hint:SetPoint("BOTTOMLEFT", 8, 8)
	MakeDetail(v)
	v.showYou = function()
		ShowDetail(v, "you")
	end
	return v
end

local function RefreshChat(v)
	if v.detail:IsShown() then
		FillDetail(v)
		return
	end
	local chat = ns.db.chat
	local day = ns.Day()
	v.sub:SetText(("Since %s you sent %s messages (%s letters) and heard %s. Today: sent %s, heard %s."):format(
		chat.since, Num(chat.sentTotal), Num(chat.sentChars), Num(chat.heardTotal), Num(day.s), Num(day.h)))
	for k, line in pairs(v.lines) do
		local s, h = chat.sent[k] or 0, chat.heard[k] or 0
		line.sent:SetText(s > 0 and Num(s) or "|cff666666-|r")
		line.heard:SetText(h > 0 and Num(h) or "|cff666666-|r")
	end
	v.sentTotal:SetText(Num(chat.sentTotal))
	v.heardTotal:SetText(Num(chat.heardTotal))

	local talkers = ns.Talkers(v.search)
	v.playersTitle:SetText(("Players you have heard: %s"):format(Num(ns.PlayerCount())))
	local shown = math.min(#talkers, LIST_SHOWN)
	local w = v.content:GetWidth()
	for i = 1, shown do
		local row = v.rows[i]
		if not row then
			row = CreateFrame("Button", nil, v.content)
			row:SetHeight(PLAYER_ROW_H)
			row:SetPoint("TOPLEFT", 0, -(i - 1) * PLAYER_ROW_H)
			row:SetPoint("TOPRIGHT", 0, -(i - 1) * PLAYER_ROW_H)
			local hl = row:CreateTexture(nil, "HIGHLIGHT")
			hl:SetAllPoints()
			hl:SetColorTexture(1, 1, 1, 0.08)
			row.name = Label(row, "GameFontHighlightSmall")
			row.name:SetPoint("LEFT", 4, 0)
			row.name:SetWidth(w - 90)
			row.name:SetWordWrap(false)
			row.name.mayTruncate = true   -- a long name may be cut short
			row.count = Label(row, "GameFontNormalSmall")
			row.count:SetPoint("RIGHT", -4, 0)
			row.count:SetJustifyH("RIGHT")
			row:SetScript("OnSizeChanged", function(self, rw)
				self.name:SetWidth(rw - 90)
			end)
			row:SetScript("OnEnter", PlayerTooltip)
			row:SetScript("OnLeave", GameTooltip_Hide)
			row:SetScript("OnClick", function(self)
				if self.data then
					GameTooltip:Hide()
					ShowDetail(v, self.data)
				end
			end)
			v.rows[i] = row
		end
		local d = talkers[i]
		row.data = d
		local most, mostN = nil, 0
		for k, n in pairs(d.p.t) do
			if n > mostN then
				most, mostN = k, n
			end
		end
		row.name:SetText(("%d. %s  |cffaaaaaa%s|r"):format(i, Ambiguate(d.name, "none"), most and TypeName(most) or ""))
		row.count:SetText(Num(d.p.n))
		row:Show()
	end
	for i = shown + 1, #v.rows do
		v.rows[i]:Hide()
		v.rows[i].data = nil
	end
	v.content:SetHeight(math.max(1, shown * PLAYER_ROW_H))
	v.empty:SetShown(shown == 0)
	v.empty:SetText(v.search and v.search ~= "" and "Nobody by that name." or "Nobody heard yet.")
end

------------------------------------------------------------------------------------------------------------------------
-- achievements: a card each, its stars (levels reached) under the icon, an experience bar toward the next level

local CARD_H = 70
local STAR_SIZE = 11
local XP_COLOR = { 0.58, 0.0, 0.55 }

local function MakeCard(parent, a, w)
	local c = CreateFrame("Frame", nil, parent)
	c:SetSize(w, CARD_H)
	c.bg = c:CreateTexture(nil, "BACKGROUND")
	c.bg:SetAllPoints()
	c.icon = c:CreateTexture(nil, "ARTWORK")
	c.icon:SetSize(38, 38)
	c.icon:SetPoint("TOPLEFT", 14, -6)
	c.icon:SetTexture(a.icon)
	-- stars: bottom right, a platinum one for every 5 levels
	c.stars = ns.MakeStars(c, STAR_SIZE)
	c.stars[1].star:SetPoint("BOTTOMLEFT", c, "BOTTOMRIGHT", -(ns.STAR_SLOTS * (STAR_SIZE + 1)) - 6, 7)
	c.level = Label(c, "GameFontDisableSmall")
	c.level:SetPoint("TOPRIGHT", -8, -6)
	c.level:SetJustifyH("RIGHT")
	c.name = Label(c, "GameFontNormal")
	c.name:SetPoint("TOPLEFT", c.icon, "TOPRIGHT", 10, 0)
	c.name:SetPoint("TOPRIGHT", c.level, "TOPLEFT", -6, 0)   -- stops at "Level x/y"
	c.name:SetWordWrap(false)
	c.text = Label(c, "GameFontHighlightSmall")
	c.text:SetPoint("TOPLEFT", c.name, "BOTTOMLEFT", 0, -3)
	c.text:SetWidth(w - 72)
	c.text:SetWordWrap(true)
	c.text:SetMaxLines(2)
	-- the experience bar, toward the next level
	c.bar = Bar(c, w - 72 - ns.STAR_SLOTS * (STAR_SIZE + 1), 13)
	c.bar:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 62, 7)
	local border = c.bar:CreateTexture(nil, "BORDER")
	border:SetPoint("TOPLEFT", -1, 1)
	border:SetPoint("BOTTOMRIGHT", 1, -1)
	border:SetColorTexture(0.4, 0.4, 0.4, 0.8)
	c.barText = c.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	c.barText:SetPoint("CENTER", 0, 0)
	c:SetScript("OnSizeChanged", function(self, cw)
		self.text:SetWidth(cw - 72)
		self.bar:SetWidth(cw - 72 - ns.STAR_SLOTS * (STAR_SIZE + 1))
	end)
	c.a = a
	c:EnableMouse(true)
	c:SetScript("OnEnter", function(self)
		local level = ns.AchievementLevel(a)
		local at = ns.db.achievements[a.key] or {}
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(a.name)
		if #a.goals > 1 then
			GameTooltip:AddLine(("Level %d of %d. Every 5 gold stars become 1 platinum."):format(level, #a.goals),
				1, 1, 1)
			GameTooltip:AddLine(" ")
		end
		for i, goal in ipairs(a.goals) do
			local label = (a.levelNames and (a.levelNames[i] .. ": ") or "") .. ns.AchievementText(a, goal)
			if at[i] then
				GameTooltip:AddDoubleLine("|cff40ff40" .. i .. ". " .. label .. "|r", date("%Y-%m-%d", at[i]),
					1, 1, 1, 0.6, 0.6, 0.6)
			else
				GameTooltip:AddLine(i .. ". " .. label, 0.6, 0.6, 0.6)
			end
		end
		GameTooltip:Show()
	end)
	c:SetScript("OnLeave", GameTooltip_Hide)
	return c
end

local function MakeAchievements(parent)
	local v = Area(parent)
	Title(v, "Achievements", "")
	v.total = Bar(v, 260, 12)
	v.total:SetPoint("TOPRIGHT", -30, -12)
	v.total:SetStatusBarColor(XP_COLOR[1], XP_COLOR[2], XP_COLOR[3])
	local scroll, content = Scroll(v)
	-- under the description, however many lines it takes
	scroll:SetPoint("TOPLEFT", v.sub, "BOTTOMLEFT", -2, -8)
	scroll:SetPoint("BOTTOMRIGHT", -26, 4)
	local w = VW - 10
	content:SetSize(w, 1)
	v.cards = {}
	local placed = {}   -- { card, column, top }
	local y = 0
	local cw = floor((w - 10) / 2)
	for _, group in ipairs(ns.ACH_GROUPS) do
		local head = Label(content, "GameFontNormal", group)
		head:SetPoint("TOPLEFT", 4, -y - 4)
		y = y + 24
		local i = 0
		for _, a in ipairs(ns.ACHIEVEMENTS) do
			if a.group == group then
				local c = MakeCard(content, a, cw)
				placed[#placed + 1] = { c, i % 2, y + floor(i / 2) * (CARD_H + 6) }
				v.cards[#v.cards + 1] = c
				i = i + 1
			end
		end
		y = y + math.ceil(i / 2) * (CARD_H + 6) + 8
	end
	content:SetHeight(y)
	-- two columns of cards as wide as the view
	local function LayoutCards(width)
		local cardW = floor((width - 10) / 2)
		for _, p in ipairs(placed) do
			local c = p[1]
			c:SetWidth(cardW)
			c:ClearAllPoints()
			c:SetPoint("TOPLEFT", p[2] * (cardW + 10), -p[3])
		end
	end
	LayoutCards(w)
	UI.FitWidth(scroll, content, LayoutCards)
	return v
end

local function RefreshAchievements(v)
	local earned, total = ns.AchievementCount()
	v.sub:SetText(("%d of %d levels reached. A gold star for each level; every 5 gold stars become 1 platinum. "
		.. "Hover a card for all its levels."):format(earned, total))
	v.total:SetMinMaxValues(0, total)
	v.total:SetValue(earned)
	for _, c in ipairs(v.cards) do
		local a = c.a
		local level, levels = ns.AchievementLevel(a), #a.goals
		local value = a.value()
		ns.ShowStars(c.stars, level, levels)
		c.icon:SetDesaturated(level == 0)
		c.icon:SetAlpha(level == 0 and 0.6 or 1)
		local name = a.name
		if a.levelNames and level > 0 then
			name = name .. ": " .. a.levelNames[level]
		end
		c.name:SetText(name)
		c.level:SetText(levels > 1 and ("Level %d/%d"):format(level, levels) or "")
		if level == levels then
			c.bg:SetColorTexture(1, 0.82, 0, 0.16)
			c.name:SetTextColor(1, 0.82, 0)
			c.text:SetText(ns.AchievementText(a, a.goals[levels]))
			c.bar:SetStatusBarColor(1, 0.82, 0)
			c.bar:SetMinMaxValues(0, 1)
			c.bar:SetValue(1)
			c.barText:SetText("Complete")
		else
			local goal = a.goals[level + 1]
			local from = level > 0 and a.goals[level] or 0
			c.bg:SetColorTexture(level > 0 and 0.15 or 0, level > 0 and 0.12 or 0, 0, level > 0 and 0.35 or 0.3)
			c.name:SetTextColor(level > 0 and 1 or 0.6, level > 0 and 0.82 or 0.6, level > 0 and 0 or 0.6)
			c.text:SetText(ns.AchievementText(a, goal))
			c.bar:SetStatusBarColor(XP_COLOR[1], XP_COLOR[2], XP_COLOR[3])
			c.bar:SetMinMaxValues(from, goal)
			c.bar:SetValue(math.min(value, goal))
			c.barText:SetText(("%s / %s"):format(Num(math.min(value, goal)), Num(goal)))
		end
	end
end

------------------------------------------------------------------------------------------------------------------------

ns.AddView({ key = "score", label = "Scorecard", icon = "Interface\\Icons\\INV_Misc_Note_06", make = MakeScore,
	refresh = RefreshScore, live = true, badge = function()
		local n = ns.db.stats.reported
		return n == 1 and "1 player reported" or (Num(n) .. " players reported")
	end })
ns.AddView({ key = "chat", label = "Chat stats", icon = "Interface\\Icons\\INV_Letter_15", make = function(parent)
	local v = MakeChat(parent)
	-- a player's chart closes with the view: the window never reopens into one
	v:SetScript("OnHide", function()
		v.detail:Hide()
	end)
	v.refreshNow = function()
		RefreshChat(v)
	end
	return v
end, refresh = RefreshChat, live = true, badge = function()
	return Num(ns.PlayerCount()) .. " players heard"
end })
ns.AddView({ key = "achievements", label = "Achievements", icon = ns.STAR, make = MakeAchievements, refresh = RefreshAchievements,
	live = true, badge = function()
		local earned, total = ns.AchievementCount()
		return ("%d of %d levels"):format(earned, total)
	end })
