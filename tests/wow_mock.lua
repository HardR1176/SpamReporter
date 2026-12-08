-- A stand-in for the game's API, just enough to load SpamReporter's files and run their code paths on Lua 5.1.
-- It checks logic, not looks: frames record what is done to them and do nothing else.

T = { now = 1000, clock = 1700000000, printed = {}, ignored = {}, initiated = {}, validLines = {} }

GetTime = function() return T.now end
time = function() return T.clock end
date = os.date
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
bit = { band = function(a, b)
	local r, p = 0, 1
	while a > 0 and b > 0 do
		if a % 2 == 1 and b % 2 == 1 then r = r + p end
		a, b, p = math.floor(a / 2), math.floor(b / 2), p * 2
	end
	return r
end }
canaccessvalue = function() return true end
-- taint: T.taint[table][key] = the add-on that wrote it
T.taint = setmetatable({}, { __mode = "k" })
issecurevariable = function(t, key)
	local by = T.taint[t] and T.taint[t][key]
	return by == nil, by
end
GetBuildInfo = function() return "1.60.1", "71309", "Dec 1 2026", 16001 end
C_AddOns = { GetAddOnMetadata = function() return "0.1.0-test" end }
UnitGUID = function() return "Player-1-ME" end
UnitInParty = function() return false end
UnitInRaid = function() return nil end
IsGuildMember = function(guid) return guid == "Player-1-GUILDIE" end
Ambiguate = function(name) return (name:gsub("%-.*", "")) end
InCombatLockdown = function() return false end
ERR_IGNORE_ADDED_S = "%s is now being ignored."
ERR_IGNORE_FULL = "Your ignore list is full."
ERR_IGNORE_REMOVED_S = "%s is no longer being ignored."
UnitName = function() return "Me" end
GetRealmName = function() return "Realm" end
C_FriendList = {
	IsFriend = function(guid) return guid == "Player-1-FRIEND" end,
	IsIgnored = function(name) return T.ignored[name] == true end,
	AddIgnore = function(name) T.ignored[name] = true end,
	DelIgnore = function(name) T.ignored[name] = nil end,
	GetNumIgnores = function() local n = 0 for _ in pairs(T.ignored) do n = n + 1 end return n end,
}
C_ChatInfo = { IsValidChatLine = function(id) return T.validLines[id] == true end }
-- the community channel: the server joins at once unless the character is in 10 channels already (T.channelsFull)
T.channels, T.addonSent = {}, {}
C_ChatInfo.RegisterAddonMessagePrefix = function(prefix) T.prefix = prefix end
-- msg: what was sent, unscrambled by the add-on's own Unwire (T.decode); raw: as it went out
C_ChatInfo.SendAddonMessage = function(prefix, raw, chatType, target)
	local msg = T.decode and T.decode(raw) or raw
	if T.throttleRelay and msg and msg:find("^R:") then   -- the game says too fast, once: nothing sent
		T.throttleRelay = nil
		return 3
	end
	T.addonSent[#T.addonSent + 1] = { prefix = prefix, msg = msg, raw = raw, chatType = chatType, target = target }
	return 0
end
GetNormalizedRealmName = function() return "Realm" end
GetChannelName = function(name) return T.channels[name] or 0 end
JoinTemporaryChannel = function(name)
	T.joinAsked = name
	if not T.channelsFull then T.channels[name] = 5 end
end
LeaveChannelByName = function(name) T.channels[name] = nil; T.left = name end
C_ReportSystem = { CanReportPlayer = function() return true end }
Enum = {
	ReportType = { Chat = 0 },
	ReportMajorCategory = { InappropriateCommunication = 0 },
	ReportMinorCategory = { TextChat = 1, Spam = 4, Advertisement = 256 },
	SendReportResult = { Success = 0, GeneralError = 1, TooManyReports = 2, RequiresChatLine = 3 },
	SendAddonMessageResult = { Success = 0, AddonMessageThrottle = 3 },
}
PlayerLocation = {
	CreateFromChatLineID = function(_, id) return { lineID = id } end,
	CreateFromGUID = function(_, guid) return { guid = guid } end,
}
ReportInfo = { CreateReportInfoFromType = function(_, rt)
	return { reportType = rt, SetReportTarget = function(self, g) self.reportTarget = g end }
end }
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) T.printed[#T.printed + 1] = m end }
UISpecialFrames = {}
SlashCmdList = {}
T.tickers = {}
T.after = {}
C_Timer = {
	NewTicker = function(_, fn)
		local ticker = { Cancel = function(self) self.cancelled = true end }
		T.tickers[#T.tickers + 1] = function() if not ticker.cancelled then fn() end end
		return ticker
	end,
	After = function(_, fn) T.after[#T.after + 1] = fn end,
}
T.sounds = {}
PlaySound = function(kit) T.sounds[#T.sounds + 1] = kit end
SOUNDKIT = { UI_EPICLOOT_TOAST = 31578, RAID_WARNING = 8959 }
ChatTypeInfo = { SAY = { r = 1, g = 1, b = 1 }, CHANNEL = {} }
GameTooltip = setmetatable({}, { __index = function() return function() end end })
GameTooltip_Hide = function() end
GameFontHighlight = {}
MenuUtil = { CreateContextMenu = function(owner, gen)
	local root = { items = {} }
	function root:CreateTitle() end
	function root:CreateButton(text, fn) self.items[#self.items + 1] = { text = text, fn = fn } end
	gen(owner, root)
	T.lastMenu = root
end }

local filters = {}
ChatFrameUtil = { AddMessageEventFilter = function(event, fn)
	filters[event] = filters[event] or {}
	table.insert(filters[event], fn)
end, SendTell = function(name) T.tell = name end }

-- frames ------------------------------------------------------------------------------------------------------------
local Region = {}
Region.__index = function(self, key)
	local v = rawget(Region, key)
	if v ~= nil then return v end
	if key:find("^%u") then
		return function() end    -- any other method: does nothing
	end
end
function Region:Show() local was = self.shown; self.shown = true; if not was and self.scripts.OnShow then self.scripts.OnShow(self) end end
function Region:Hide() self.shown = false end
function Region:SetShown(on) if on then self:Show() else self:Hide() end end
function Region:IsShown() return self.shown end
function Region:SetScript(name, fn) self.scripts[name] = fn end
function Region:RegisterEvent(event) self.events = self.events or {}; self.events[event] = true end
function Region:HookScript(name, fn) self.scripts[name] = fn end
function Region:GetScript(name) return self.scripts[name] end
function Region:SetText(text, extra)
	assert(extra == nil, "SetText got two arguments")
	self.text = text
end
function Region:GetText() return self.text end
function Region:GetFrameLevel() return self.level or 1 end
function Region:GetHeight() return self.h or 0 end
function Region:SetFrameLevel(n) self.level = n end
function Region:SetChecked(on) self.checked = on end
function Region:GetChecked() return self.checked end
function Region:SetEnabled(on) self.enabled = on end
function Region:GetWidth() return self.w or 200 end
function Region:GetTextureFileID() return 1 end   -- every icon loads (the game says which do not)
function Region:GetSize() return self.w or 200, self.h or 0 end
function Region:SetSize(w, h) self.w, self.h = w, h end
function Region:SetWidth(w) self.w = w end
function Region:SetHeight(h) self.h = h end
function Region:GetStringHeight() return 14 end
function Region:GetStringWidth() return #tostring(self.text or "") * 6 end
function Region:GetCenter() return 0, 0 end
function Region:SetPoint(_, rel) if T.anchors and type(rel) == "table" then T.anchors[rel] = true end end
function Region:GetEffectiveScale() return 1 end
function Region:GetName() return self.name end
function Region:SetValue(v) self.value = v; if self.scripts.OnValueChanged then self.scripts.OnValueChanged(self, v) end end
function Region:Click(button) if self.scripts.OnClick then self.scripts.OnClick(self, button or "LeftButton") end end
local function New(name)
	local r = setmetatable({ scripts = {}, shown = true, name = name }, Region)
	return r
end
function Region:CreateTexture() return New() end
function Region:CreateFontString() return New() end
function Region:CreateAnimationGroup() return New() end
function Region:CreateAnimation() return New() end

CreateFrame = function(kind, name, parent, template)
	local f = New(name)
	f.kind, f.template = kind, template
	f.Text, f.Low, f.High = New(), New(), New()
	if template == "ButtonFrameTemplate" then
		f.Inset = New()
	end
	if name then _G[name] = f end
	return f
end
Minimap = New("Minimap")
UIParent = New("UIParent")
GetCursorPosition = function() return 10, 10 end

ReportFrame = New("ReportFrame")
ReportFrame.shown = false
ReportFrame.ThankYouText = New()
ReportFrame.ThankYouText.shown = false
ReportFrame.Comment = { EditBox = New() }
ReportFrame.ReportingMajorCategoryDropdown = New()
ReportFrame.ReportButton = New()
T.spamButton = New(); T.spamButton.minorCategory = 4
T.adButton = New(); T.adButton.minorCategory = 256
function ReportFrame:GetChildren() return T.spamButton, T.adButton end
ReportFrame.minorCategoryFlags = { GetFlags = function() return T.flags or 0 end }
function ReportFrame:InitiateReport(info, name, location)
	T.initiated[#T.initiated + 1] = { info = info, name = name, location = location }
	self:Show()
end

-- events --------------------------------------------------------------------------------------------------------------
function T.Fire(event, ...)
	local frame = T.eventFrame
	if not (frame.events and frame.events[event]) then
		return   -- as in the game: only the events the add-on registered
	end
	frame.scripts.OnEvent(frame, event, ...)
end

-- a chat line as the game sends it: the event to every listener, then through each chat window's filters
T.lineID = 0
-- the built-in channels' IDs (ChatChannels), by the names an English, German, Spanish or French client gives them
T.CHANNEL_IDS = { General = 1, Trade = 2, LocalDefense = 22, LookingForGroup = 26, ["Trade (Services)"] = 42,
	["Trade (Local)"] = 46, OOC = 47, Allgemein = 1, Handel = 2, Comercio = 2, Commerce = 2 }

function T.Chat(event, text, sender, guid, baseName, flags)
	T.lineID = T.lineID + 1
	T.validLines[T.lineID] = true
	local zoneChannelID = baseName and T.CHANNEL_IDS[baseName:match("^(.-) %- ") or baseName] or 0
	local args = { text, sender, "Common", baseName and ("2. " .. baseName) or "", "", flags or "", zoneChannelID, 2,
		baseName or "", 7, T.lineID, guid or ("Player-1-" .. sender) }
	T.Fire(event, unpack(args))
	local hidden = false
	for _, fn in ipairs(filters[event] or {}) do
		if fn({}, event, unpack(args)) then hidden = true end
	end
	return hidden, T.lineID
end
