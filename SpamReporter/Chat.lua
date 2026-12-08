-- SpamReporter: chat stats. Every chat line counted by chat type: what the player sent, what they heard, and for
-- every other player heard, how much they said where, when they were first and last heard, and their last few
-- messages. It only counts; it changes nothing in chat.
local _, ns = ...

local MAX_PLAYERS = 2000   -- the players heard most recently are kept
local RECENT = 3           -- last messages kept per player
local RECENT_LEN = 150

-- the chat types, in the order the stats list them
ns.CHAT_TYPES = { "say", "yell", "emote", "whisper", "bnet", "party", "raid", "instance", "guild", "officer",
	"general", "trade", "services", "lfg", "guildrec", "defense", "custom" }

local EVENTS = {
	CHAT_MSG_SAY = "say", CHAT_MSG_YELL = "yell", CHAT_MSG_EMOTE = "emote", CHAT_MSG_TEXT_EMOTE = "emote",
	CHAT_MSG_WHISPER = "whisper", CHAT_MSG_WHISPER_INFORM = "whisper",
	CHAT_MSG_BN_WHISPER = "bnet", CHAT_MSG_BN_WHISPER_INFORM = "bnet",
	CHAT_MSG_PARTY = "party", CHAT_MSG_PARTY_LEADER = "party",
	CHAT_MSG_RAID = "raid", CHAT_MSG_RAID_LEADER = "raid", CHAT_MSG_RAID_WARNING = "raid",
	CHAT_MSG_INSTANCE_CHAT = "instance", CHAT_MSG_INSTANCE_CHAT_LEADER = "instance",
	CHAT_MSG_GUILD = "guild", CHAT_MSG_OFFICER = "officer",
	CHAT_MSG_CHANNEL = "channel",
}
-- the player's own whispers come back as these, with the receiver as the second argument
local INFORM = { CHAT_MSG_WHISPER_INFORM = true, CHAT_MSG_BN_WHISPER_INFORM = true }

-- Swear words, as whole words (so "class", "hello" or "Scunthorpe" do not count), in English, German, Spanish and
-- French, accents folded. Counted, never changed or hidden.
local SWEARS = {
	"%f[%a]f+u+c*k+", "%f[%a]fck", "%f[%a]sh+i+t+", "%f[%a]bitch", "%f[%a]bastard", "%f[%a]ass%f[%A]",
	"%f[%a]asshole", "%f[%a]arse%f[%A]", "%f[%a]damn", "%f[%a]dick%f[%A]", "%f[%a]piss", "%f[%a]crap%f[%A]",
	"%f[%a]cunt", "%f[%a]twat", "%f[%a]prick%f[%A]", "%f[%a]wtf%f[%A]", "%f[%a]stfu%f[%A]", "%f[%a]bollocks",
	"%f[%a]wanker", "%f[%a]douche",
	"%f[%a]schei+s+e", "%f[%a]arschloch", "%f[%a]fick%f[%A]", "%f[%a]ficken", "%f[%a]fickt%f[%A]", "hurensohn",
	"%f[%a]wichser", "%f[%a]fotze", "%f[%a]verdammt", "%f[%a]kacke",
	"%f[%a]mierda", "%f[%a]puta%f[%A]", "%f[%a]puto%f[%A]", "%f[%a]joder", "%f[%a]cabron", "gilipollas",
	"%f[%a]pendejo", "%f[%a]carajo",
	"%f[%a]merde", "%f[%a]putain", "%f[%a]connard", "%f[%a]connasse", "%f[%a]salope", "%f[%a]encul",
	"%f[%a]batard", "%f[%a]bordel%f[%A]", "ta gueule",
}

-- Asmongold in any form, each at the start of a word: asmon, asmongold, Asmon's, @asmongold, asmonbald, misspelt
-- (azmon, assmon, asmoon) or with digits (4smon, asm0n), and his second channel zackrawrr. "has money" or "chasmon"
-- are other words.
local KING = { "%f[%w][a4][sz5]+m+[o0]+n", "%f[%w]zack%s*rawr" }

function ns.TalksAboutTheKing(text)
	local s = ns.MatchText(text)
	for _, pattern in ipairs(KING) do
		if s:find(pattern) then
			return true
		end
	end
	return false
end

-- How many swear words a message has.
function ns.Profanity(text)
	local s = ns.Fold(text):lower()
	local n = 0
	for _, pattern in ipairs(SWEARS) do
		local _, count = s:gsub(pattern, "")
		n = n + count
	end
	return n
end

local playerGUID
local playerCount = 0

function ns.PlayerCount()
	return playerCount
end

local function Prune()
	local names = {}
	for name, p in pairs(ns.db.players) do
		names[#names + 1] = { name = name, last = p.last or 0 }
	end
	table.sort(names, function(a, b)
		return a.last < b.last
	end)
	for i = 1, #names - MAX_PLAYERS do
		ns.db.players[names[i].name] = nil
	end
	playerCount = math.min(#names, MAX_PLAYERS)
end

local function RecordPlayer(sender, kind, text, swears)
	local p = ns.db.players[sender]
	if not p then
		p = { n = 0, t = {}, first = time(), chars = 0 }
		ns.db.players[sender] = p
		playerCount = playerCount + 1
		if playerCount > MAX_PLAYERS + 100 then
			Prune()
		end
	end
	p.n = p.n + 1
	p.t[kind] = (p.t[kind] or 0) + 1
	p.last = time()
	if swears > 0 then
		p.swears = (p.swears or 0) + swears
	end
	if text then
		p.chars = p.chars + #text
		p.recent = p.recent or {}
		table.insert(p.recent, { at = time(), k = kind, text = ns.DisplayText(text):sub(1, RECENT_LEN) })
		if #p.recent > RECENT then
			table.remove(p.recent, 1)
		end
	end
end

local function Count(event, text, sender, _, channelName, _, flags, zoneChannelID, _, baseName, _, _, guid)
	local kind = EVENTS[event]
	if kind == "channel" then
		kind = ns.ChannelClass(event, zoneChannelID) or "custom"
		if kind == "custom" and ns.IsCommunityChannel(baseName, channelName) then
			return   -- the add-on's own hidden channel is not chat
		end
	end
	local mine
	if INFORM[event] then
		mine = true
	elseif canaccessvalue(guid) then
		mine = guid ~= nil and guid == playerGUID
	else
		return   -- chat lockdown: who sent it is secret
	end
	local readable = canaccessvalue(text) and text or nil
	local swears = readable and kind ~= "emote" and ns.Profanity(readable) or 0
	local chat = ns.db.chat
	local day = ns.Day()
	-- All Hail the King: a message that talks about Asmongold in any form, whoever sent it
	if readable and ns.TalksAboutTheKing(readable) then
		ns.db.stats.kingMentions = (ns.db.stats.kingMentions or 0) + 1
	end
	if mine then
		chat.sent[kind] = (chat.sent[kind] or 0) + 1
		chat.sentTotal = chat.sentTotal + 1
		chat.sentChars = chat.sentChars + (readable and #readable or 0)
		chat.sentSwears = (chat.sentSwears or 0) + swears
		day.s = day.s + 1
	else
		chat.heard[kind] = (chat.heard[kind] or 0) + 1
		chat.heardTotal = chat.heardTotal + 1
		chat.heardSwears = (chat.heardSwears or 0) + swears
		day.h = day.h + 1
		if flags == "GM" or flags == "DEV" then   -- Blizzard staff (the blue tag in chat): the Blue Post achievement
			ns.db.stats.bluePosts = (ns.db.stats.bluePosts or 0) + 1
		end
		-- Battle.net names are protected strings: those whispers are counted, not kept by name
		if kind ~= "bnet" and canaccessvalue(sender) and sender and sender ~= "" then
			RecordPlayer(sender, kind, readable, swears)
		end
	end
	ns.Fire("CHAT_COUNTED", mine, kind)
end

-- The players heard, most talkative first; `search` keeps the names that contain it.
function ns.Talkers(search)
	local out = {}
	search = search and search ~= "" and search:lower() or nil
	for name, p in pairs(ns.db.players) do
		if not search or name:lower():find(search, 1, true) then
			out[#out + 1] = { name = name, p = p }
		end
	end
	table.sort(out, function(a, b)
		if a.p.n ~= b.p.n then
			return a.p.n > b.p.n
		end
		return a.name < b.name
	end)
	return out
end

-- Start the chat stats over: what you sent and heard, every player heard, and the daily chat counts. Reports, the
-- scorecard and the achievements already earned stay.
function ns.ResetChatStats()
	local db = ns.db
	db.chat = { since = date("%Y-%m-%d"), sent = {}, heard = {}, sentTotal = 0, heardTotal = 0, sentChars = 0 }
	wipe(db.players)
	playerCount = 0
	for _, day in pairs(db.daily) do
		day.s, day.h = 0, 0
	end
	ns.Log({ action = "chat stats reset" })
	ns.Fire("STATS_CHANGED")
	ns.Fire("SETTINGS_CHANGED")
end

-- How many chat types the player has written in.
function ns.ChatTypesUsed()
	local n = 0
	for _, v in pairs(ns.db.chat.sent) do
		if v > 0 then
			n = n + 1
		end
	end
	return n
end

ns.On("LOADED", function()
	playerGUID = UnitGUID("player")
	playerCount = 0
	for _ in pairs(ns.db.players) do
		playerCount = playerCount + 1
	end
	if playerCount > MAX_PLAYERS then
		Prune()
	end
	for event in pairs(EVENTS) do
		ns.Listen(event, Count)
	end
end)
