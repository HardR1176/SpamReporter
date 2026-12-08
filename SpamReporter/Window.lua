-- SpamReporter: the window. Left, the kinds of spam with how many players wait in each. Right, the players of the
-- chosen kind, each with Report, Ignore and a small X to clear it with no action (right-click a row: Not spam).
-- Below: Settings and Log.
local _, ns = ...

local floor = math.floor

local W, H = 820, 540          -- the smallest size: every view is laid out for it
local MAX_W, MAX_H = 1600, 1200
local SIDE_W = 210
local ROW_H = 62

local win
local selected        -- the kind shown
local view = "waiting" -- "waiting" (the overview), "list", "settings", "log" or a stats view's key
local rows = {}       -- the row frames, reused
local refreshers = {} -- the settings view's controls, each sets itself from the saved settings
local extraViews = {} -- views other files add (Stats.lua): { key, label, make(parent), refresh(frame), badge(), live }
local extraByKey = {}
local Refresh         -- defined further down; the overview's cards call it

-- Add a view to the window: a button for it in the left column under "Your stats".
function ns.AddView(v)
	extraViews[#extraViews + 1] = v
	extraByKey[v.key] = v
end

local ACTION_TEXT = { queue = "List for reporting", hide = "Hide only", allow = "Let through" }
local ACTION_NEXT = { queue = "hide", hide = "allow", allow = "queue" }
local ACTION_TIP = {
	queue = "Every message of this kind lists its sender for reporting (and is hidden, if hiding is on).",
	hide = "Messages of this kind are hidden. The sender is listed only when they flood, post in the wrong channel "
		.. "or whisper you unasked: an ad in the right channel is allowed, and reporting it would be a false report.",
	allow = "Messages of this kind go through untouched.",
}

-- A length of time the way the row shows it: 45s, 14m 05s, 2h 14m, 1d 3h.
function ns.Duration(s)
	s = math.max(0, floor(s))
	if s < 60 then
		return s .. "s"
	elseif s < 3600 then
		return ("%dm %02ds"):format(floor(s / 60), s % 60)
	elseif s < 86400 then
		return ("%dh %02dm"):format(floor(s / 3600), floor(s % 3600 / 60))
	end
	return ("%dd %dh"):format(floor(s / 86400), floor(s % 86400 / 3600))
end

-- Next to the name: how old the spam is (counting up) and when the row clears itself (counting down).
local function AgeText(row)
	local age = time() - row.last
	local left = ns.RowClearsIn(row)
	local color = left < 3600 and "|cffff8040" or "|cffaaaaaa"
	return ("|cffffffff%s old|r  %sclears in %s|r"):format(ns.Duration(age), color, ns.Duration(left))
end

local function Button(parent, text, w, onClick)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(w, 22)
	b:SetText(text)
	b:SetScript("OnClick", onClick)
	return b
end

local function Tooltip(frame, title, text)
	frame:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(title)
		if text then
			GameTooltip:AddLine(text, 1, 1, 1, true)
		end
		GameTooltip:Show()
	end)
	frame:SetScript("OnLeave", GameTooltip_Hide)
end

local function Label(parent, font, text)
	local fs = parent:CreateFontString(nil, "OVERLAY", font)
	fs:SetJustifyH("LEFT")
	if text then
		fs:SetText(text)
	end
	return fs
end

-- A yes / cancel box of SpamReporter's own. (Blizzard's StaticPopup boxes are shared with the game's protected
-- confirmations, and an add-on's dialog there can taint them.) t = { title, text, accept, onAccept }
local confirm
function ns.Confirm(t)
	if not confirm then
		local f = CreateFrame("Frame", "SpamReporterConfirm", UIParent, "BackdropTemplate")
		f:SetSize(380, 140)
		f:SetPoint("CENTER", 0, 120)
		f:SetFrameStrata("FULLSCREEN_DIALOG")
		f:EnableMouse(true)
		f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
			edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", tile = true, tileSize = 32, edgeSize = 32,
			insets = { left = 11, right = 12, top = 12, bottom = 11 } })
		f.title = Label(f, "GameFontNormalLarge")
		f.title:SetPoint("TOP", 0, -20)
		f.text = Label(f, "GameFontHighlight")
		f.text:SetPoint("TOP", f.title, "BOTTOM", 0, -10)
		f.text:SetWidth(330)
		f.text:SetJustifyH("CENTER")
		f.accept = Button(f, "", 150, function()
			local onAccept = f.onAccept
			f:Hide()
			onAccept()
		end)
		f.accept:SetPoint("BOTTOMRIGHT", f, "BOTTOM", -6, 18)
		f.cancel = Button(f, "Cancel", 150, function()
			f:Hide()
		end)
		f.cancel:SetPoint("BOTTOMLEFT", f, "BOTTOM", 6, 18)
		confirm = f
	end
	confirm.title:SetText(t.title)
	confirm.text:SetText(t.text)
	confirm.accept:SetText(t.accept)
	confirm.onAccept = t.onAccept
	confirm:SetHeight(confirm.text:GetStringHeight() + 100)
	confirm:Show()
end

-- Reset the chat stats, after asking twice.
function ns.AskResetChatStats()
	ns.Confirm({ title = "Reset chat stats?", accept = "Reset chat stats",
		text = "This forgets the messages you sent and heard, and every player you have heard, on all your "
			.. "characters.",
		onAccept = function()
			ns.Confirm({ title = "Are you sure?", accept = "Yes, reset them",
				text = "|cffff4040This cannot be undone.|r Your reports, your scorecard and the achievements you "
					.. "have earned stay.",
				onAccept = ns.ResetChatStats })
		end })
end

-- A scroll frame's content as wide as the scroll frame, also as the window is resized; then onWidth(width).
local function FitWidth(scroll, content, onWidth)
	scroll:HookScript("OnSizeChanged", function(_, w)
		content:SetWidth(w)
		if onWidth then
			onWidth(w)
		end
	end)
end

-- for the views other files add. VIEW_W: a view's content width at the window's smallest size (a view is
-- VIEW_W + 36 wide); a view's OnSizeChanged gives its width as the window grows.
ns.UI = { Label = Label, Button = Button, Tooltip = Tooltip, VIEW_W = W - SIDE_W - 50, SIDE_W = SIDE_W,
	FitWidth = FitWidth }

------------------------------------------------------------------------------------------------------------------------
-- the list view

local function RowMenu(rowFrame)
	local row = rowFrame.row
	MenuUtil.CreateContextMenu(rowFrame, function(_, root)
		root:CreateTitle(row.sender)
		root:CreateButton("Not spam (always let them through)", function()
			ns.NotSpam(row)
		end)
		root:CreateButton("Clear (no action now)", function()
			ns.ClearRow(row)
		end)
	end)
end

local function MakeRow(parent, width)
	local f = CreateFrame("Button", nil, parent)
	f:SetHeight(ROW_H)
	f:RegisterForClicks("RightButtonUp")
	f:SetScript("OnClick", RowMenu)
	local bg = f:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	f.bg = bg
	local hl = f:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 1, 1, 0.06)
	f.name = Label(f, "GameFontNormal")
	f.name:SetPoint("TOPLEFT", 8, -6)
	f.age = Label(f, "GameFontHighlightSmall")
	f.age:SetPoint("LEFT", f.name, "RIGHT", 10, 0)
	f.meta = Label(f, "GameFontDisableSmall")
	f.meta:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -3)
	f.meta:SetWidth(width - 230)
	f.meta:SetWordWrap(false)
	f.meta.mayTruncate = true   -- a player's message and its details may be cut short (the layout check knows)
	f.text = Label(f, "GameFontHighlightSmall")
	f.text:SetPoint("TOPLEFT", f.meta, "BOTTOMLEFT", 0, -3)
	f.text:SetWidth(width - 230)
	f.text:SetHeight(26)
	f.text:SetJustifyV("TOP")
	f.text:SetWordWrap(true)
	f.text:SetMaxLines(2)
	f.text.mayTruncate = true
	f.report = Button(f, "Report", 84, function()
		ns.Report(f.row)
	end)
	f.report:SetPoint("RIGHT", -124, 0)
	Tooltip(f.report, "Report", "Opens Blizzard's report window for this player. Pick the reason and details shown "
		.. "beside it, then press Report. Once Blizzard takes the report, the player is ignored too (Settings).")
	f.ignore = Button(f, "Ignore", 84, function()
		ns.Ignore(f.row.sender, false)
	end)
	f.ignore:SetPoint("RIGHT", -34, 0)
	Tooltip(f.ignore, "Ignore", "Hides this player's messages on all your characters. " .. ns.TITLE .. " keeps its "
		.. "own ignore list; the game's is left alone.")
	f.clear = CreateFrame("Button", nil, f, "UIPanelCloseButton")
	f.clear:SetSize(24, 24)
	f.clear:SetPoint("RIGHT", -4, 0)
	f.clear:SetScript("OnClick", function()
		ns.ClearRow(f.row)
	end)
	Tooltip(f.clear, "Clear", "Takes this player off the list with no action now. If they spam again, they are "
		.. "listed again.")
	-- the message and its details stop short of the buttons, however wide the window
	f:SetScript("OnSizeChanged", function(self, w)
		self.meta:SetWidth(w - 230)
		self.text:SetWidth(w - 230)
	end)
	return f
end

local function FillRow(f, row)
	f.row = row
	f.name:SetText(Ambiguate(row.sender, "none"))
	local bits = { ns.CHANNEL_NAMES[row.chan] or row.chan }
	if row.count > 1 then
		bits[#bits + 1] = row.count .. " times"
	end
	f.age:SetText(AgeText(row))
	if row.reason then
		bits[#bits + 1] = "|cffff8040" .. row.reason .. "|r"
	end
	if not ns.CanStillReport(row) then
		bits[#bits + 1] = "chat line expired: can no longer be reported"
	end
	if ns.db.reported and ns.db.reported[row.sender] then
		bits[#bits + 1] = "reported before"
	end
	f.meta:SetText(table.concat(bits, "  -  "))
	f.text:SetText((row.text:gsub("|", "||")))
	local ignored = ns.IsIgnored(row.sender)
	f.ignore:SetEnabled(not ignored)
	f.ignore:SetText(ignored and "Ignored" or "Ignore")
	if row.new then
		f.bg:SetColorTexture(1, 0.82, 0, 0.10)
	else
		f.bg:SetColorTexture(0, 0, 0, 0.25)
	end
	f:Show()
end

local function RefreshList()
	local list = win.list
	local k = ns.KIND[selected]
	local s = ns.KindSettings(selected)
	list.title:SetText(k.name)
	local hint = k.hint .. "  Setting: " .. ACTION_TEXT[s.action] .. (s.autoIgnore and ", auto-ignore" or "") .. "."
	list.hint:SetText(hint)
	local data = ns.RowsOfKind(selected)
	table.sort(data, function(a, b)
		return a.last > b.last
	end)
	for i, row in ipairs(data) do
		local f = rows[i]
		if not f then
			f = MakeRow(list.content, list.content:GetWidth())
			f:SetPoint("TOPLEFT", 0, -(i - 1) * (ROW_H + 4))
			f:SetPoint("TOPRIGHT", 0, -(i - 1) * (ROW_H + 4))
			rows[i] = f
		end
		FillRow(f, row)
	end
	for i = #data + 1, #rows do
		rows[i]:Hide()
	end
	list.content:SetHeight(math.max(1, #data * (ROW_H + 4)))
	list.empty:SetShown(#data == 0)
	list.next:SetEnabled(#data > 0)
end

local function RefreshSide()
	for _, b in ipairs(win.side) do
		if b.overview then   -- the Waiting overview: everyone waiting
			local n = #ns.db.rows
			b.count:SetText(n > 0 and n or "")
			b.sel:SetShown(view == "waiting")
		elseif not b.view then   -- a kind of spam; else one of the stats views
			local n = #ns.RowsOfKind(b.kind)
			b.label:SetText(ns.KIND[b.kind].name)
			b.count:SetText(n > 0 and n or "")
			b.sel:SetShown(view == "list" and b.kind == selected)
		else
			local v = extraByKey[b.view]
			local badge = v.badge and v.badge() or ""
			b.label:SetText(v.label)
			b.count:SetText(badge)
			-- the name, with its count on a line of its own under it (they ran into each other side by side)
			local up = badge ~= "" and 6 or 0
			b.label:ClearAllPoints()
			b.label:SetPoint("LEFT", b.icon, "RIGHT", 8, up)
			b.label:SetPoint("RIGHT", b, "RIGHT", -6, up)
			b.sel:SetShown(view == b.view)
		end
	end
end

local function MakeList(parent)
	local v = CreateFrame("Frame", nil, parent)
	v:SetPoint("TOPLEFT", SIDE_W, -4)
	v:SetPoint("BOTTOMRIGHT", -4, 4)
	v.title = Label(v, "GameFontNormalLarge")
	v.title:SetPoint("TOPLEFT", 6, -6)
	v.hint = Label(v, "GameFontHighlightSmall")
	v.hint:SetPoint("TOPLEFT", v.title, "BOTTOMLEFT", 0, -4)
	v.hint:SetWidth(W - SIDE_W - 190)
	v.hint:SetWordWrap(true)
	v:SetScript("OnSizeChanged", function(_, w)
		v.hint:SetWidth(w - 150)   -- up to the Report next button
	end)
	v.next = Button(v, "Report next", 120, function()
		ns.ReportNext(selected)
	end)
	v.next:SetPoint("TOPRIGHT", -10, -6)
	Tooltip(v.next, "Report next", "Opens Blizzard's report window for the newest player in this list. After you "
		.. "send it, press again for the next.")
	local scroll = CreateFrame("ScrollFrame", nil, v, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 4, -56)
	scroll:SetPoint("BOTTOMRIGHT", -28, 4)
	local content = CreateFrame("Frame", nil, scroll)
	content:SetSize(W - SIDE_W - 50, 1)
	scroll:SetScrollChild(content)
	FitWidth(scroll, content)
	v.content = content
	v.empty = Label(v, "GameFontDisable", "Nobody is waiting here.")
	v.empty.overScroll = true   -- sits on the empty list on purpose (the layout check knows)
	v.empty:SetPoint("TOP", scroll, "TOP", 0, -40)
	return v
end

------------------------------------------------------------------------------------------------------------------------
-- the Waiting overview: a card for each list (click it: that list) and today's catches by hour

local CARD_H, CARD_GAP = 52, 6
local CHART_H = 96

local function MakeCard(parent, k)
	local c = CreateFrame("Button", nil, parent)
	c:SetHeight(CARD_H)
	c.kind = k.key
	c.bg = c:CreateTexture(nil, "BACKGROUND")
	c.bg:SetAllPoints()
	c.stripe = c:CreateTexture(nil, "ARTWORK")
	c.stripe:SetPoint("TOPLEFT")
	c.stripe:SetPoint("BOTTOMLEFT")
	c.stripe:SetWidth(3)
	c.stripe:SetColorTexture(1, 0.82, 0, 0.9)
	local hl = c:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 1, 1, 0.08)
	c.count = Label(c, "GameFontNormalHuge")
	c.count:SetPoint("RIGHT", -12, 0)
	c.count:SetJustifyH("RIGHT")
	c.name = Label(c, "GameFontNormal", k.name)
	c.name:SetPoint("TOPLEFT", 10, -6)
	c.name:SetPoint("RIGHT", c.count, "LEFT", -8, 0)
	c.name:SetWordWrap(false)
	c.today = Label(c, "GameFontHighlightSmall")
	c.today:SetPoint("TOPLEFT", 10, -22)
	c.today:SetPoint("RIGHT", c.count, "LEFT", -8, 0)
	c.today:SetWordWrap(false)
	c.newest = Label(c, "GameFontDisableSmall")
	c.newest:SetPoint("TOPLEFT", 10, -36)
	c.newest:SetPoint("RIGHT", c.count, "LEFT", -8, 0)
	c.newest:SetWordWrap(false)
	c.newest.mayTruncate = true   -- a player's name and channel may be cut short
	c:SetScript("OnClick", function()
		selected = k.key
		view = "list"
		Refresh()
	end)
	c:SetScript("OnEnter", function(self)   -- the setting, as it is now
		local s = ns.KindSettings(k.key)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(k.name)
		GameTooltip:AddLine(k.hint, 1, 1, 1, true)
		GameTooltip:AddLine("Setting: " .. ACTION_TEXT[s.action] .. (s.autoIgnore and ", auto-ignore" or "") .. ".",
			0.8, 0.8, 0.8, true)
		GameTooltip:AddLine("Click to see this list.", 1, 0.82, 0)
		GameTooltip:Show()
	end)
	c:SetScript("OnLeave", GameTooltip_Hide)
	return c
end

local function MakeWaiting(parent)
	local v = CreateFrame("Frame", nil, parent)
	v:SetPoint("TOPLEFT", SIDE_W, -4)
	v:SetPoint("BOTTOMRIGHT", -4, 4)
	v.title = Label(v, "GameFontNormalLarge", "Waiting to be reported")
	v.title:SetPoint("TOPLEFT", 6, -6)
	v.sub = Label(v, "GameFontHighlightSmall")
	v.sub:SetPoint("TOPLEFT", v.title, "BOTTOMLEFT", 0, -4)
	v.sub:SetWidth(W - SIDE_W - 190)
	v.next = Button(v, "Report next", 120, function()
		ns.ReportNext()
	end)
	v.next:SetPoint("TOPRIGHT", -10, -6)
	Tooltip(v.next, "Report next", "Opens Blizzard's report window for the next player waiting, from the first "
		.. "list that has one. After you send it, press again for the next.")
	-- the cards: two columns, as wide as the view
	v.cards = {}
	for i, k in ipairs(ns.KINDS) do
		v.cards[i] = MakeCard(v, k)
	end
	local cardsBottom = 56 + math.ceil(#ns.KINDS / 2) * (CARD_H + CARD_GAP) - CARD_GAP
	-- the chart
	v.chartTitle = Label(v, "GameFontNormal", "Spam caught today, by hour")
	v.chartTitle:SetPoint("TOPLEFT", 6, -cardsBottom - 12)
	v.chartTotals = Label(v, "GameFontHighlightSmall")
	v.chartTotals:SetPoint("TOPRIGHT", -10, -cardsBottom - 14)
	v.chartTotals:SetJustifyH("RIGHT")
	local chart = CreateFrame("Frame", nil, v)
	chart:SetPoint("TOPLEFT", 6, -cardsBottom - 32)
	chart:SetPoint("TOPRIGHT", -10, -cardsBottom - 32)
	chart:SetHeight(CHART_H)
	v.chart = chart
	chart.bars = {}
	for h = 1, 24 do
		local b = CreateFrame("Button", nil, chart)
		b.hour = h
		local bg = b:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		bg:SetColorTexture(0, 0, 0, 0.35)
		b.fill = b:CreateTexture(nil, "ARTWORK")
		b.fill:SetPoint("BOTTOMLEFT")
		b.fill:SetPoint("BOTTOMRIGHT")
		b.fill:SetHeight(1)
		local hl = b:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints()
		hl:SetColorTexture(1, 1, 1, 0.1)
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText(("%d:00 - %d:59"):format(self.hour - 1, self.hour - 1))
			GameTooltip:AddLine((self.n == 1 and "1 message caught" or (self.n or 0) .. " messages caught"), 1, 1, 1)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", GameTooltip_Hide)
		chart.bars[h] = b
	end
	chart.hours = {}
	for _, h in ipairs({ 0, 6, 12, 18 }) do
		local l = Label(chart, "GameFontDisableSmall", h .. ":00")
		chart.hours[#chart.hours + 1] = { l, h + 1 }
	end
	chart.empty = Label(chart, "GameFontDisable", "Nothing caught yet today.")
	chart.empty:SetPoint("CENTER", 0, 0)
	chart.empty.overScroll = true   -- over the empty chart on purpose (the layout check knows)
	-- laid out for the width: cards in two columns, the 24 bars across
	local function Layout(w)
		local cw = floor((w - 16 - 8) / 2)
		for i, c in ipairs(v.cards) do
			local col, row = (i - 1) % 2, floor((i - 1) / 2)
			c:SetWidth(cw)
			c:ClearAllPoints()
			c:SetPoint("TOPLEFT", 6 + col * (cw + 8), -56 - row * (CARD_H + CARD_GAP))
		end
		local gap = 3
		local bw = (w - 16 - 23 * gap) / 24
		for h, b in ipairs(chart.bars) do
			b:SetSize(bw, CHART_H)
			b:ClearAllPoints()
			b:SetPoint("BOTTOMLEFT", chart, "BOTTOMLEFT", (h - 1) * (bw + gap), 0)
		end
		for _, hl in ipairs(chart.hours) do
			hl[1]:ClearAllPoints()
			hl[1]:SetPoint("TOPLEFT", chart.bars[hl[2]], "BOTTOMLEFT", 0, -3)
		end
		v.sub:SetWidth(w - 150)   -- up to the Report next button
	end
	Layout(W - SIDE_W - 4)
	v:SetScript("OnSizeChanged", function(_, w)
		Layout(w)
	end)
	return v
end

local function RefreshWaiting()
	local v = win.waiting
	local total, lists = #ns.db.rows, 0
	local day = ns.Day()
	for i, k in ipairs(ns.KINDS) do
		local c = v.cards[i]
		local data = ns.RowsOfKind(k.key)
		local n = #data
		if n > 0 then
			lists = lists + 1
		end
		c.count:SetText(n)
		if n > 0 then
			c.count:SetTextColor(1, 1, 1)
			c.bg:SetColorTexture(1, 0.82, 0, 0.12)
		else
			c.count:SetTextColor(0.5, 0.5, 0.5)
			c.bg:SetColorTexture(0, 0, 0, 0.3)
		end
		c.stripe:SetShown(n > 0)
		local s = ns.KindSettings(k.key)
		c.today:SetText(("Today: %d  -  %s"):format(day.k and day.k[k.key] or 0, ACTION_TEXT[s.action]))
		local newest
		for _, row in ipairs(data) do
			if not newest or row.last > newest.last then
				newest = row
			end
		end
		if newest then
			c.newest:SetText(("Newest: %s in %s, %s ago"):format(Ambiguate(newest.sender, "none"),
				ns.CHANNEL_NAMES[newest.chan] or newest.chan, ns.Duration(time() - newest.last)))
		else
			c.newest:SetText("Nobody waiting.")
		end
	end
	if total == 0 then
		v.sub:SetText("Nobody is waiting to be reported. Click a card to see its list and its setting.")
	else
		v.sub:SetText(("%d %s waiting in %d %s. Click a card to see that list."):format(total,
			total == 1 and "player" or "players", lists, lists == 1 and "list" or "lists"))
	end
	v.next:SetEnabled(total > 0)
	-- the chart
	local hc = day.hc or {}
	local most = 0
	for h = 1, 24 do
		most = math.max(most, hc[h] or 0)
	end
	local now = date("*t").hour + 1
	for h, b in ipairs(v.chart.bars) do
		local n = hc[h] or 0
		b.n = n
		b.fill:SetShown(n > 0)
		b.fill:SetHeight(most > 0 and math.max(1, CHART_H * n / most) or 1)
		if h == now then
			b.fill:SetColorTexture(1, 1, 1, 0.9)
		else
			b.fill:SetColorTexture(1, 0.82, 0, 0.85)
		end
	end
	v.chart.empty:SetShown(most == 0)
	local yesterday = ns.db.daily[date("%Y-%m-%d", time() - 86400)]
	v.chartTotals:SetText(("Today: %d   Yesterday: %d   Busiest hour: %d"):format(day.c or 0,
		yesterday and yesterday.c or 0, most))
end

------------------------------------------------------------------------------------------------------------------------
-- the settings view

local function Check(parent, label, tip, get, set)
	local c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	c:SetSize(24, 24)
	c.Text:SetText(label)
	c.Text:SetFontObject(GameFontHighlight)
	c:SetScript("OnClick", function(self)
		set(self:GetChecked() and true or false)
		ns.Fire("SETTINGS_CHANGED")
	end)
	if tip then
		Tooltip(c, label, tip)
	end
	refreshers[#refreshers + 1] = function()
		c:SetChecked(get())
	end
	return c
end

local function Slider(parent, label, min, max, get, set)
	local s = CreateFrame("Slider", nil, parent, "UISliderTemplateWithLabels")
	s:SetSize(240, 17)
	s:SetMinMaxValues(min, max)
	s:SetValueStep(1)
	s:SetObeyStepOnDrag(true)
	s.Low:SetText(min)
	s.High:SetText(max)
	local refreshing
	s:SetScript("OnValueChanged", function(_, value)
		value = floor(value + 0.5)
		s.Text:SetText(label:format(value))
		if not refreshing then
			set(value)
			ns.Fire("SETTINGS_CHANGED")
		end
	end)
	refreshers[#refreshers + 1] = function()
		refreshing = true
		s:SetValue(get())
		s.Text:SetText(label:format(get()))
		refreshing = nil
	end
	return s
end

-- A small "- value +" for a kind's own flood numbers; 0 means the general rule.
local function Stepper(parent, values, unit, get, set)
	local f = CreateFrame("Frame", nil, parent)
	f:SetSize(96, 22)
	local text = Label(f, "GameFontHighlightSmall")
	text:SetPoint("CENTER")
	text:SetJustifyH("CENTER")
	local function Show()
		local v = get()
		text:SetText(v == 0 and "default" or (v .. " " .. unit))
	end
	local function Step(dir)
		local v, at = get(), 1
		for i, x in ipairs(values) do
			if x == v then
				at = i
			end
		end
		at = math.max(1, math.min(#values, at + dir))
		set(values[at])
		Show()
		ns.Fire("SETTINGS_CHANGED")
	end
	local minus = Button(f, "-", 22, function()
		Step(-1)
	end)
	minus:SetPoint("LEFT")
	local plus = Button(f, "+", 22, function()
		Step(1)
	end)
	plus:SetPoint("RIGHT")
	refreshers[#refreshers + 1] = Show
	return f
end

local COUNT_VALUES = { 0, 2, 3, 4, 5, 6, 7, 8, 9, 10 }
local MINUTE_VALUES = { 0 }
for i = 1, 30 do
	MINUTE_VALUES[i + 1] = i
end

local function MakeSettings(parent)
	local v = CreateFrame("Frame", nil, parent)
	v:SetPoint("TOPLEFT", SIDE_W, -4)
	v:SetPoint("BOTTOMRIGHT", -4, 4)
	local scroll = CreateFrame("ScrollFrame", nil, v, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 4, -4)
	scroll:SetPoint("BOTTOMRIGHT", -28, 4)
	local c = CreateFrame("Frame", nil, scroll)
	c:SetSize(W - SIDE_W - 50, 940)
	scroll:SetScrollChild(c)
	local widthFns = {}
	FitWidth(scroll, c, function(w)
		for _, fn in ipairs(widthFns) do
			fn(w)
		end
	end)
	local S = ns.settings

	local title = Label(c, "GameFontNormalLarge", "Settings")
	title:SetPoint("TOPLEFT", 6, -6)
	local hide = Check(c, "Hide caught messages from chat", "Messages of the kinds set to \"List for reporting\" "
		.. "or \"Hide only\" do not show in chat.", function()
		return ns.settings.hide
	end, function(on)
		ns.settings.hide = on
	end)
	hide:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
	local mm = Check(c, "Show the minimap button", nil, function()
		return ns.settings.minimap.shown
	end, function(on)
		ns.settings.minimap.shown = on
	end)
	mm:SetPoint("TOPLEFT", hide, "BOTTOMLEFT", 0, -2)
	local ignoreReported = Check(c, "Ignore players you report", "Once Blizzard takes your report, the player is "
		.. "ignored too, so one Report does both.", function()
		return ns.settings.ignoreOnReport
	end, function(on)
		ns.settings.ignoreOnReport = on
	end)
	ignoreReported:SetPoint("TOPLEFT", mm, "BOTTOMLEFT", 0, -2)
	local toasts = Check(c, "Pop-ups for achievements and report streaks", nil, function()
		return ns.settings.toasts
	end, function(on)
		ns.settings.toasts = on
	end)
	toasts:SetPoint("TOPLEFT", ignoreReported, "BOTTOMLEFT", 0, -2)
	local sound = Check(c, "With a sound", nil, function()
		return ns.settings.toastSound
	end, function(on)
		ns.settings.toastSound = on
	end)
	sound:SetPoint("TOPLEFT", toasts, "BOTTOMLEFT", 24, -2)
	local community = Check(c, "Join the community", "Find the other players on this realm who run " .. ns.TITLE
		.. ", through a hidden chat channel, for the Community page and everyone's totals. Your copy shares your "
		.. "version and your own totals; other players with the add-on see your character's name.", function()
		return S.community
	end, function(on)
		ns.SetCommunity(on)
	end)
	community:SetPoint("TOPLEFT", sound, "BOTTOMLEFT", -24, -2)
	local versionNotice = Check(c, "Tell me when a newer version is out", "A line in chat, once a session, when "
		.. "someone in the community runs a newer release.", function()
		return S.versionNotice
	end, function(on)
		S.versionNotice = on
	end)
	versionNotice:SetPoint("TOPLEFT", community, "BOTTOMLEFT", 24, -2)

	local floodTitle = Label(c, "GameFontNormal", "Flood rule: the same text from one player, again and again")
	floodTitle:SetPoint("TOPLEFT", versionNotice, "BOTTOMLEFT", -24, -14)
	local count = Slider(c, "%d times", 2, 10, function()
		return S.floodCount
	end, function(value)
		S.floodCount = value
	end)
	count:SetPoint("TOPLEFT", floodTitle, "BOTTOMLEFT", 8, -20)
	local minutes = Slider(c, "within %d minutes", 1, 30, function()
		return S.floodMinutes
	end, function(value)
		S.floodMinutes = value
	end)
	minutes:SetPoint("LEFT", count, "RIGHT", 40, 0)

	local clearHours = Slider(c, "Clear a row %d hours after the player's last message", 1, 72, function()
		return S.clearHours
	end, function(value)
		S.clearHours = value
		ns.ExpireRows()
	end)
	clearHours:SetPoint("TOPLEFT", count, "BOTTOMLEFT", 0, -36)
	clearHours:SetWidth(520)

	local unignore = Check(c, "Unignore players on their own", "Each player " .. ns.TITLE .. " ignores comes off its "
		.. "ignore list this many hours after being ignored, and is heard again (and caught again if they spam).",
		function()
		return S.autoUnignore
	end, function(on)
		S.autoUnignore = on
		ns.ExpireIgnores()
	end)
	unignore:SetPoint("TOPLEFT", clearHours, "BOTTOMLEFT", -8, -24)
	local unignoreHours = Slider(c, "Unignore %d hours after they were ignored", 1, 168, function()
		return S.unignoreHours
	end, function(value)
		S.unignoreHours = value
		ns.ExpireIgnores()
	end)
	unignoreHours:SetPoint("TOPLEFT", unignore, "BOTTOMLEFT", 8, -18)
	unignoreHours:SetWidth(520)

	local kindsTitle = Label(c, "GameFontNormal", "Kinds of spam")
	kindsTitle:SetPoint("TOPLEFT", unignoreHours, "BOTTOMLEFT", -8, -28)
	-- the columns: the name 0-150, What happens 155-295, Auto-ignore 315-339, own flood rule 355-551. The
	-- headings: "Auto-ignore" (about 62 px, measured in the game) centred near its box, ending before 355; the flood
	-- rule's steppers say "default" for the general one.
	local heads = { { 155, "What happens" }, { 290, "Auto-ignore" }, { 360, "Own flood rule" } }
	for _, h in ipairs(heads) do
		local head = Label(c, "GameFontDisableSmall", h[2])
		head:SetPoint("TOPLEFT", kindsTitle, "BOTTOMLEFT", h[1], -6)
	end
	local prev = kindsTitle
	for i, k in ipairs(ns.KINDS) do
		local line = CreateFrame("Frame", nil, c)
		line:SetSize(c:GetWidth() - 10, 26)
		line:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, i == 1 and -22 or -2)
		prev = line
		local name = Label(line, "GameFontHighlight", k.name)
		name:SetPoint("LEFT", 0, 0)
		name:SetWidth(150)
		name:SetWordWrap(false)
		local nameHit = CreateFrame("Frame", nil, line)
		nameHit:SetAllPoints(name)
		Tooltip(nameHit, k.name, k.hint)
		local ks = S.kinds[k.key]
		local action = Button(line, "", 140, nil)
		action:SetPoint("LEFT", 155, 0)
		action:SetScript("OnClick", function(self)
			ks.action = ACTION_NEXT[ks.action]
			self:SetText(ACTION_TEXT[ks.action])
			ns.Fire("SETTINGS_CHANGED")
			self:GetScript("OnEnter")(self)
		end)
		action:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(ACTION_TEXT[ks.action])
			GameTooltip:AddLine(ACTION_TIP[ks.action], 1, 1, 1, true)
			GameTooltip:AddLine("Click to change.", 0.6, 0.6, 0.6)
			GameTooltip:Show()
		end)
		action:SetScript("OnLeave", GameTooltip_Hide)
		refreshers[#refreshers + 1] = function()
			action:SetText(ACTION_TEXT[ks.action])
		end
		local ignore = CreateFrame("CheckButton", nil, line, "UICheckButtonTemplate")
		ignore:SetSize(24, 24)
		ignore:SetPoint("LEFT", action, "RIGHT", 20, 0)
		ignore:SetScript("OnClick", function(self)
			ks.autoIgnore = self:GetChecked() and true or false
			ns.Fire("SETTINGS_CHANGED")
		end)
		Tooltip(ignore, "Auto-ignore", "Ignore every player caught for " .. k.name:lower() .. ".")
		refreshers[#refreshers + 1] = function()
			ignore:SetChecked(ks.autoIgnore)
		end
		local fc = Stepper(line, COUNT_VALUES, "times", function()
			return ks.floodCount
		end, function(value)
			ks.floodCount = value
		end)
		fc:SetPoint("LEFT", ignore, "RIGHT", 16, 0)
		local fm = Stepper(line, MINUTE_VALUES, "min", function()
			return ks.floodMinutes
		end, function(value)
			ks.floodMinutes = value
		end)
		fm:SetPoint("LEFT", fc, "RIGHT", 4, 0)
	end

	local trusted = Label(c, "GameFontHighlight")
	trusted:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -18)
	local clear = Button(c, "Clear", 70, function()
		wipe(ns.db.trusted)
		ns.Fire("SETTINGS_CHANGED")
	end)
	clear:SetPoint("LEFT", trusted, "RIGHT", 10, 0)
	Tooltip(clear, "Clear", "Forget every player you marked Not spam.")
	local blocked = Label(c, "GameFontHighlight")
	blocked:SetPoint("TOPLEFT", trusted, "BOTTOMLEFT", 0, -16)
	local unblock = Button(c, "Clear", 70, function()
		wipe(ns.db.blocked)
		ns.Fire("SETTINGS_CHANGED")
		ns.Fire("ROWS_CHANGED")
	end)
	unblock:SetPoint("LEFT", blocked, "RIGHT", 10, 0)
	Tooltip(unblock, "Clear", "Stop hiding every player " .. ns.TITLE .. " ignored.")
	local blockedNote = Label(c, "GameFontDisableSmall", ns.TITLE .. " keeps its own ignore list for all your "
		.. "characters and hides their messages everywhere. The game's own ignore list is left to you.")
	blockedNote:SetPoint("TOPLEFT", blocked, "BOTTOMLEFT", 0, -6)
	blockedNote:SetWidth(W - SIDE_W - 70)
	widthFns[#widthFns + 1] = function(w)
		blockedNote:SetWidth(w - 20)
	end
	local chatLine = Label(c, "GameFontHighlight")
	chatLine:SetPoint("TOPLEFT", blockedNote, "BOTTOMLEFT", 0, -16)
	local reset = Button(c, "Reset", 70, ns.AskResetChatStats)
	reset:SetPoint("LEFT", chatLine, "RIGHT", 10, 0)
	Tooltip(reset, "Reset chat stats", "Start the chat stats over: what you sent and heard, and every player heard. "
		.. "Reports, the scorecard and earned achievements stay. Asks twice.")
	refreshers[#refreshers + 1] = function()
		chatLine:SetText(("Chat stats since %s: %s players heard"):format(ns.db.chat.since,
			ns.Num(ns.PlayerCount())))
		local n = 0
		for _ in pairs(ns.db.trusted) do
			n = n + 1
		end
		trusted:SetText("Players you marked Not spam: " .. n)
		blocked:SetText("Players " .. ns.TITLE .. " ignores on all your characters: " .. ns.BlockedCount())
	end
	return v
end

------------------------------------------------------------------------------------------------------------------------
-- the log view

local LOG_SHOWN = 200

local function RefreshLog()
	local lines = {}
	local log = ns.db.log
	for i = #log, math.max(1, #log - LOG_SHOWN + 1), -1 do
		local e = log[i]
		local bits = { date("%m-%d %H:%M", e.at), e.action }
		if e.sender then
			bits[#bits + 1] = Ambiguate(e.sender, "none")
		end
		if e.kind then
			bits[#bits + 1] = ns.KIND[e.kind] and ns.KIND[e.kind].name or e.kind
		end
		if e.reason then
			bits[#bits + 1] = e.reason
		end
		if e.chan then
			bits[#bits + 1] = ns.CHANNEL_NAMES[e.chan] or e.chan
		end
		if e.result then
			bits[#bits + 1] = e.result
		end
		if e.func then
			bits[#bits + 1] = e.func
		end
		if e.taint then
			bits[#bits + 1] = "|cffff4040tainted: " .. e.taint .. "|r"
		end
		if e.taintOpened and (e.taintOpened ~= "none" or e.taintFilled ~= "none") then
			bits[#bits + 1] = "|cffff4040tainted on opening: " .. e.taintOpened .. "; after the details: "
				.. tostring(e.taintFilled) .. "|r"
		end
		local line = table.concat(bits, "  -  ")
		if e.text then
			line = line .. "\n      |cffaaaaaa" .. e.text:gsub("|", "||") .. "|r"
		end
		lines[#lines + 1] = line
	end
	local fs = win.log.text
	fs:SetText(#lines > 0 and table.concat(lines, "\n") or "Nothing caught yet.")
	win.log.content:SetHeight(fs:GetStringHeight() + 10)
end

local function MakeLog(parent)
	local v = CreateFrame("Frame", nil, parent)
	v:SetPoint("TOPLEFT", SIDE_W, -4)
	v:SetPoint("BOTTOMRIGHT", -4, 4)
	local title = Label(v, "GameFontNormalLarge", "Log")
	title:SetPoint("TOPLEFT", 6, -6)
	local note = Label(v, "GameFontHighlightSmall", "What the add-on caught and did, newest first (the last "
		.. LOG_SHOWN .. ").")
	note:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
	local scroll = CreateFrame("ScrollFrame", nil, v, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 4, -46)
	scroll:SetPoint("BOTTOMRIGHT", -28, 4)
	local content = CreateFrame("Frame", nil, scroll)
	content:SetSize(W - SIDE_W - 50, 1)
	scroll:SetScrollChild(content)
	v.content = content
	v.text = Label(content, "GameFontHighlightSmall")
	v.text:SetPoint("TOPLEFT", 4, -4)
	v.text:SetWidth(content:GetWidth() - 8)
	FitWidth(scroll, content, function(w)
		v.text:SetWidth(w - 8)
		if view == "log" then
			RefreshLog()
		end
	end)
	v.text:SetJustifyV("TOP")
	return v
end

------------------------------------------------------------------------------------------------------------------------

function Refresh()
	if not win or not win:IsShown() then
		return
	end
	win.waiting:SetShown(view == "waiting")
	win.list:SetShown(view == "list")
	win.settings:SetShown(view == "settings")
	win.log:SetShown(view == "log")
	for _, v in ipairs(extraViews) do
		v.frame:SetShown(view == v.key)
	end
	RefreshSide()
	if view == "waiting" then
		RefreshWaiting()
	elseif view == "list" then
		RefreshList()
	elseif view == "settings" then
		for _, fn in ipairs(refreshers) do
			fn()
		end
	elseif view == "log" then
		RefreshLog()
	else
		extraByKey[view].refresh(extraByKey[view].frame)
	end
	win:SetTitle(("%s %s"):format(ns.TITLE, ns.VERSION))
	win.top.text:SetText(ns.CommunityLine())
	win.top.sel:SetShown(view == "community")
end

local function SideButton(parent, h)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(SIDE_W - 16, h)
	b.sel = b:CreateTexture(nil, "BACKGROUND")
	b.sel:SetAllPoints()
	b.sel:SetColorTexture(1, 0.82, 0, 0.18)
	local hl = b:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 1, 1, 0.08)
	return b
end

-- The left column: your stats on top, large; below, the lists of players waiting, by kind of spam.
local function MakeSide(parent)
	local side = {}
	local statsLabel = Label(parent, "GameFontNormalLarge", "Your stats")
	statsLabel:SetPoint("TOPLEFT", 10, -10)
	local y = -34
	for _, v in ipairs(extraViews) do
		if not v.hidden then   -- a hidden view opens elsewhere (Community: the line at the top)
			local b = SideButton(parent, 34)
			b:SetPoint("TOPLEFT", 6, y)
			y = y - 36
			b.view = v.key
			b.bg = b:CreateTexture(nil, "BACKGROUND", nil, -1)
			b.bg:SetAllPoints()
			b.bg:SetColorTexture(1, 0.82, 0, 0.06)
			local icon = b:CreateTexture(nil, "ARTWORK")
			icon:SetSize(24, 24)
			icon:SetPoint("LEFT", 6, 0)
			icon:SetTexture(v.icon)
			b.icon = icon
			b.label = Label(b, "GameFontNormalLarge")
			b.label:SetPoint("LEFT", icon, "RIGHT", 8, 0)
			b.label:SetPoint("RIGHT", -6, 0)
			b.label:SetWordWrap(false)
			b.count = Label(b, "GameFontHighlightSmall")
			b.count:SetPoint("TOPLEFT", b.label, "BOTTOMLEFT", 0, -1)
			b.count:SetPoint("TOPRIGHT", b.label, "BOTTOMRIGHT", 0, -1)
			b.count:SetWordWrap(false)
			b:SetScript("OnClick", function()
				view = v.key
				Refresh()
			end)
			side[#side + 1] = b
		end
	end
	-- the header of the lists opens the Waiting overview
	local head = SideButton(parent, 24)
	head:SetPoint("TOPLEFT", 6, y - 6)
	head.overview = true
	head.count = Label(head, "GameFontNormal")
	head.count:SetPoint("RIGHT", -6, 0)
	head.count:SetJustifyH("RIGHT")
	head.label = Label(head, "GameFontNormal", "Waiting to be reported")
	head.label:SetPoint("LEFT", 4, 0)
	head.label:SetPoint("RIGHT", head.count, "LEFT", -6, 0)
	head.label:SetWordWrap(false)
	head:SetScript("OnClick", function()
		view = "waiting"
		Refresh()
	end)
	Tooltip(head, "Waiting to be reported", "The overview: how many players wait in each list, and the spam caught "
		.. "today, by hour.")
	side[#side + 1] = head
	y = y - 32
	for _, k in ipairs(ns.KINDS) do
		local b = SideButton(parent, 26)
		b:SetPoint("TOPLEFT", 6, y)
		y = y - 28
		b.kind = k.key
		b.count = Label(b, "GameFontNormal")
		b.count:SetPoint("RIGHT", -6, 0)
		b.count:SetJustifyH("RIGHT")
		b.label = Label(b, "GameFontHighlight")
		b.label:SetPoint("LEFT", 6, 0)
		b.label:SetPoint("RIGHT", b.count, "LEFT", -6, 0)   -- stops at the count
		b.label:SetWordWrap(false)
		b:SetScript("OnClick", function()
			selected = k.key
			view = "list"
			Refresh()
		end)
		Tooltip(b, k.name, k.hint)
		side[#side + 1] = b
	end
	return side
end

local function MakeWindow()
	local f = CreateFrame("Frame", "SpamReporterWindow", UIParent, "ButtonFrameTemplate")
	f:SetSize(W, H)
	f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
	f:SetFrameStrata("HIGH")
	f:EnableMouse(true)
	f:SetMovable(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", f.StopMovingOrSizing)
	f:SetClampedToScreen(true)
	-- resizable from the bottom right corner, never smaller than the size the views are laid out for
	f:SetResizable(true)
	f:SetResizeBounds(W, H, MAX_W, MAX_H)
	local saved = ns.settings.window
	if saved then
		f:SetSize(math.min(MAX_W, math.max(W, saved.w)), math.min(MAX_H, math.max(H, saved.h)))
	end
	local grip = CreateFrame("Button", nil, f)
	grip:SetSize(16, 16)
	grip:SetPoint("BOTTOMRIGHT", -3, 3)
	grip:SetFrameLevel(f:GetFrameLevel() + 10)
	grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
	grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
	grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
	grip:SetScript("OnMouseDown", function()
		f:StartSizing("BOTTOMRIGHT")
	end)
	grip:SetScript("OnMouseUp", function()
		f:StopMovingOrSizing()
		ns.settings.window = { w = floor(f:GetWidth() + 0.5), h = floor(f:GetHeight() + 0.5) }
	end)
	Tooltip(grip, "Resize", "Drag to make the window bigger or smaller.")
	f.grip = grip
	f:SetPortraitToAsset("Interface\\Icons\\INV_Misc_Note_02")
	table.insert(UISpecialFrames, f:GetName())   -- Escape closes it, as it closes the game's own windows
	local divider = f.Inset:CreateTexture(nil, "ARTWORK")
	divider:SetColorTexture(1, 1, 1, 0.1)
	divider:SetPoint("TOPLEFT", SIDE_W - 4, -6)
	divider:SetPoint("BOTTOMLEFT", SIDE_W - 4, 6)
	divider:SetWidth(1)
	win = f
	f.side = MakeSide(f.Inset)
	f.waiting = MakeWaiting(f.Inset)
	f.list = MakeList(f.Inset)
	f.settings = MakeSettings(f.Inset)
	f.log = MakeLog(f.Inset)
	for _, v in ipairs(extraViews) do
		v.frame = v.make(f.Inset)
	end
	-- the top strip, right of the portrait: the community line (opens its page) and Share
	local top = CreateFrame("Button", nil, f)
	top:SetPoint("TOPLEFT", 62, -30)
	top:SetPoint("TOPRIGHT", -112, -30)
	top:SetHeight(24)
	top.sel = top:CreateTexture(nil, "BACKGROUND")
	top.sel:SetAllPoints()
	top.sel:SetColorTexture(1, 0.82, 0, 0.18)
	local topHl = top:CreateTexture(nil, "HIGHLIGHT")
	topHl:SetAllPoints()
	topHl:SetColorTexture(1, 1, 1, 0.08)
	top.text = Label(top, "GameFontNormal")
	top.text:SetPoint("LEFT", 6, 0)
	top.text:SetPoint("RIGHT", -6, 0)
	top.text:SetWordWrap(false)
	top:SetScript("OnClick", function()
		view = view == "community" and "score" or "community"
		Refresh()
	end)
	Tooltip(top, "Community", "Other players on this realm who run " .. ns.TITLE .. ", and everyone's totals. "
		.. "Click to see them.")
	f.top = top
	local bShare = Button(f, "Share", 96, ns.ShowShare)
	bShare:SetPoint("TOPRIGHT", -10, -31)
	Tooltip(bShare, "Share", "The link to " .. ns.TITLE .. "'s CurseForge page, to copy and pass on.")
	local bSettings = Button(f, "Settings", 100, function()
		view = view == "settings" and "waiting" or "settings"
		Refresh()
	end)
	bSettings:SetPoint("BOTTOMLEFT", 6, 4)
	local bLog = Button(f, "Log", 80, function()
		view = view == "log" and "waiting" or "log"
		Refresh()
	end)
	bLog:SetPoint("LEFT", bSettings, "RIGHT", 4, 0)
	f.status = Label(f, "GameFontHighlightSmall")
	f.status:SetPoint("BOTTOMRIGHT", -26, 8)   -- left of the resize grip
	f:SetScript("OnShow", function()
		Refresh()
		ns.MarkAllSeenQuietly()
	end)
	-- the timers next to the names tick once a second while the list shows; the stats views follow every 2 seconds
	local tick, statsTick = 0, 0
	f:SetScript("OnUpdate", function(_, dt)
		tick = tick + dt
		statsTick = statsTick + dt
		if extraByKey[view] and extraByKey[view].live and statsTick >= 2 then
			statsTick = 0
			Refresh()
		end
		if tick < 1 then
			return
		end
		if view == "waiting" then   -- the ages on the cards, and catches the lists do not show
			tick = 0
			RefreshWaiting()
			return
		end
		if view ~= "list" then
			return
		end
		tick = 0
		for _, rf in ipairs(rows) do
			if rf:IsShown() and rf.row then
				rf.age:SetText(AgeText(rf.row))
			end
		end
	end)
	f:Hide()
	return f
end

-- the kind with players waiting, in the window's order; else the first
local function FirstWaiting()
	local row = ns.NextRow()
	return row and row.kind or ns.KINDS[1].key
end

function ns.ShowWindow(which)
	if not win then
		MakeWindow()
	end
	view = which or "waiting"
	if view == "list" and (not selected or #ns.RowsOfKind(selected) == 0) then
		selected = FirstWaiting()
	end
	win:Show()
	Refresh()
end

-- The view showing, or nil when the window is closed.
function ns.WindowView()
	return win and win:IsShown() and view or nil
end

-- The window's frame (the layout check walks it).
function ns.WindowFrame()
	return win
end

-- A stats view's frame, once the window has made it.
function ns.ViewFrame(key)
	return extraByKey[key] and extraByKey[key].frame
end

-- The window opens on the Scorecard; on the Waiting overview when new spam is waiting.
function ns.ToggleWindow()
	if win and win:IsShown() then
		win:Hide()
	else
		ns.ShowWindow(ns.CountNew() > 0 and "waiting" or "score")
	end
end

ns.On("ROWS_CHANGED", function()
	if win and win:IsShown() then
		Refresh()
		if view == "list" or view == "waiting" then
			ns.MarkAllSeenQuietly()
		end
	end
end)
ns.On("SETTINGS_CHANGED", Refresh)
ns.On("COMMUNITY_CHANGED", Refresh)
local function RefreshStats()
	if win and win:IsShown() and (extraByKey[view] or view == "list" or view == "waiting") then
		Refresh()
	end
end
ns.On("STATS_CHANGED", RefreshStats)
ns.On("ACHIEVEMENTS_CHANGED", RefreshStats)
ns.On("LOG_CHANGED", function()
	if view == "log" then
		Refresh()
	end
end)

-- while the list is open, new rows count as seen (no recursion through ROWS_CHANGED)
function ns.MarkAllSeenQuietly()
	for _, row in ipairs(ns.db.rows) do
		row.new = nil
	end
	ns.Fire("SEEN")
end
