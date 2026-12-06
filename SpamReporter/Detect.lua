-- SpamReporter: reading chat and deciding what is spam. Cautious on purpose: a false report hurts a real player.
local _, ns = ...

local find = string.find

-- The text as the player reads it: colours and textures gone, each link as its bracketed name.
function ns.DisplayText(text)
	local s = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	s = s:gsub("|H.-|h(.-)|h", "%1")
	s = s:gsub("|T.-|t", ""):gsub("|A.-|a", "")
	s = s:gsub("||", "|")
	return s
end

-- The text the patterns read: lower case, one space between words, each link only "[link]" (an item's name says
-- nothing about spam, and could look like it: [Gold Ore]), raid icons gone.
local function MatchText(text)
	local s = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	s = s:gsub("|H.-|h.-|h", " [link] ")
	s = s:gsub("|T.-|t", " "):gsub("|A.-|a", " ")
	s = s:gsub("{.-}", " ")
	s = s:lower():gsub("%s+", " ")
	return s
end
ns.MatchText = MatchText

-- Letters and digits only, 0 read as o: what stays the same when a spammer changes spaces and dots.
local function Squash(s)
	return (s:gsub("[^%w]", ""):gsub("0", "o"))
end

local function Any(s, patterns)
	for i = 1, #patterns do
		if find(s, patterns[i]) then
			return true
		end
	end
	return false
end

-- Lua patterns: %f[%a] / %f[%A] are word edges. No "a|b": each choice is its own pattern.
local MONEY = { "%$", "%f[%a]usd%f[%A]", "%f[%a]eur%f[%A]", "%f[%a]euros?%f[%A]", "%f[%a]gbp%f[%A]", "paypal",
	"pay pal", "cashapp", "cash app", "venmo", "real money", "irl money", "real cash", "bitcoin", "%f[%a]btc%f[%A]",
	"crypto", "skrill", "%d ?dollars?%f[%A]", "\226\130\172", "\194\163" }

local TLD = { com = true, net = true, org = true, gg = true, cc = true, ru = true, cn = true, shop = true,
	store = true, xyz = true, top = true, io = true, vip = true, pro = true, info = true, biz = true, club = true,
	online = true, site = true, live = true, tk = true }

local function HasDomain(s)
	if find(s, "https?:") or find(s, "w ?w ?w ?%.") or find(s, "%. ?c ?[o0] ?m%f[%A]")
		or find(s, "%f[%a]dot ?c[o0]m%f[%A]") then
		return true
	end
	for tld in s:gmatch("%w%.(%a+)%f[%A]") do
		if TLD[tld] then
			return true
		end
	end
	return false
end

local SCAM_WORDS = { "%f[%a]free%f[%A]", "%f[%a]gift", "giveaway", "give away", "%f[%a]claim", "you won",
	"you have won", "winner", "reward", "verify", "verification", "suspend", "compensation", "survey", "prize",
	"redeem", "promo" }
local SCAM_PHRASES = { "your account will be", "your account has been", "your account is suspended",
	"your account is banned", "your account is locked", "to avoid suspension", "to avoid a ban",
	"to avoid being banned" }

-- "sell gold" and the like, unless the next word makes it an item: "wts gold ore".
local GOLD_PHRASES = { "sell gold", "sells gold", "selling gold", "wts gold", "buy gold", "cheap gold",
	"gold for sale", "gold shop", "gold store", "gold service", "gold delivery", "gold in stock" }
local GOLD_ITEM_WORDS = { ore = true, bar = true, bars = true, dust = true, coin = true, coins = true, ring = true,
	thread = true, leaf = true, bracelet = true, necklace = true, nugget = true, plated = true, pocket = true,
	watch = true, ingot = true, ingots = true }

local function GoldPhrase(s)
	for i = 1, #GOLD_PHRASES do
		local _, e = find(s, "%f[%a]" .. GOLD_PHRASES[i] .. "%f[%A]")
		if e then
			local nextWord = s:match("^ (%a+)", e + 1)
			if not (nextWord and GOLD_ITEM_WORDS[nextWord]) then
				return true
			end
		end
	end
	return false
end

local BOOST_WORDS = { "%f[%a]boost", "%f[%a]carry%f[%A]", "%f[%a]carries%f[%A]", "%f[%a]carrying%f[%A]",
	"power ?level", "powerlevel", "%f[%a]pl service", "leveling service", "levelling service" }
-- a seller's words: a boost ad has them, a player asking for a carry mostly does not
local SELLER = { "%f[%a]wts%f[%A]", "selling", "%f[%a]sell%f[%A]", "offering", "%f[%a]cheap", "price",
	"%d ?g%f[%A]", "%d ?gold", "per run", "/run", "%f[%a]pst%f[%A]", "/w%f[%A]", "%f[%a]whisper", "%f[%a]msg%f[%A]",
	"%f[%a]pm%f[%A]", "%f[%a]dm%f[%A]", "%f[%a]tips?%f[%A]", "%f[%a]spots?%f[%A]" }
local RMT_WORDS = { "account", "%f[%a]accs?%f[%A]", "%f[%a]wts%f[%A]", "selling", "%f[%a]sell%f[%A]", "service",
	"price", "order", "discount", "delivery", "%f[%a]gold%f[%A]" }

local CRAFT = { "%f[%a]lfw%f[%A]", "%f[%a]lf work%f[%A]", "looking for work", "can craft", "crafting service",
	"%f[%a]craft for", "%f[%a]crafts for", "your mats", "%f[%a]ur mats", "own mats", "tips welcome",
	"tips appreciated", "tips accepted", "tips are welcome", "%f[%a]wts portal", "%f[%a]portals to",
	"%f[%a]portal to", "lockbox", "lockpick", "enchanting service", "enchanter service", "%f[%a]enchants for",
	"%f[%a]free enchant", "%f[%a]summons for", "%f[%a]water and food", "%f[%a]water & food", "%f[%a]mage table" }

-- Guild ads: a recruiting word, or a kind of guild together with an invitation ("casual guild" alone is chat).
local GUILD = { "%f[%a]recruit", "lf members", "looking for members", "lf more members", "join our guild",
	"guild is looking for", "%f[%a]guild lf", "%f[%a]ginv", "%f[%a]g inv%f[%A]", "guild invite", "guild inv%f[%A]",
	"/w for inv", "whisper for inv", "/w for ginv" }
local GUILD_TYPES = { "%f[%a]guild" }
local INVITE = { "%f[%a]inv%f[%A]", "%f[%a]invites?%f[%A]", "%f[%a]join", "/w%f[%A]", "%f[%a]whisper",
	"%f[%a]pst%f[%A]", "looking for", "%f[%a]lf%f[%A]", "all classes", "all levels", "%f[%a]members%f[%A]" }

local GROUP = { "%f[%a]lf%d*m%f[%A]", "%f[%a]lf %d+ ?m%f[%A]", "%f[%a]lfg%f[%A]", "%f[%a]lf tank", "%f[%a]lf heal",
	"%f[%a]lf dps", "%f[%a]lf %d+ more", "%f[%a]lf %d+ dps", "%f[%a]need tank", "%f[%a]need heal",
	"%f[%a]need dps", "%f[%a]need %d+ more", "%f[%a]lf group", "%f[%a]lf party", "looking for group",
	"looking for more" }

-- The kind of a message, or nil. The order matters: a scam link that mentions gold is a scam.
function ns.Classify(s)
	local domain = HasDomain(s)
	local money = Any(s, MONEY)
	if (domain and Any(s, SCAM_WORDS)) or Any(s, SCAM_PHRASES) then
		return "scam"
	end
	local gold = find(s, "%f[%w]g ?[o0] ?l ?d%f[%W]")
	if (gold and (money or domain)) or GoldPhrase(s) then
		return "gold"
	end
	local boost = Any(s, BOOST_WORDS)
	if (money and (boost or Any(s, RMT_WORDS))) or (domain and (boost or find(s, "account"))) then
		return "rmt"
	end
	if boost and Any(s, SELLER) then
		return "boost"
	end
	if Any(s, CRAFT) then
		return "craft"
	end
	if Any(s, GUILD) or (Any(s, GUILD_TYPES) and Any(s, INVITE)) or (find(s, "<[^>]+>") and Any(s, INVITE)) then
		return "guild"
	end
	if Any(s, GROUP) then
		return "group"
	end
	return nil
end

-- Which channel a message came in. nil: one this add-on does not watch (a player-made channel).
local CHANNELS = { ["Trade (Services)"] = "services", Trade = "trade", General = "general",
	LookingForGroup = "lfg", GuildRecruitment = "guildrec", LocalDefense = "defense", WorldDefense = "defense" }
local EVENT_CHANNELS = { CHAT_MSG_SAY = "say", CHAT_MSG_YELL = "yell", CHAT_MSG_WHISPER = "whisper" }
ns.CHANNEL_NAMES = { say = "Say", yell = "Yell", whisper = "Whisper", trade = "Trade",
	services = "Trade (Services)", general = "General", lfg = "LookingForGroup", guildrec = "GuildRecruitment",
	defense = "Defense", emote = "Emote", bnet = "Battle.net whisper", party = "Party", raid = "Raid",
	instance = "Instance", guild = "Guild", officer = "Officer", custom = "Other channels" }

local function ChannelClass(event, baseName)
	if EVENT_CHANNELS[event] then
		return EVENT_CHANNELS[event]
	end
	return CHANNELS[baseName:match("^(.-) %- ") or baseName]
end
ns.ChannelClass = ChannelClass

-- An ad in the wrong channel: only where the channel's purpose is plain. Trade and General take most ads, so only
-- boosting (Blizzard made Trade (Services) for it) counts as wrong there.
local AD_KINDS = { boost = true, craft = true, guild = true, group = true }
local WRONG = {
	defense = AD_KINDS,
	services = { guild = true, group = true },
	guildrec = { boost = true, craft = true, group = true },
	lfg = { boost = true, craft = true, guild = true },
	trade = { boost = true },
	general = { boost = true },
}

-- A whisper counts as asked for when the player whispered that sender, or posted in any public channel (an LFM, a
-- WTB: the answers come as whispers), this recently.
local ASKED_SECONDS = 1800
local KEEP_SECONDS = 1800    -- the longest flood window the settings allow
local asked = {}             -- [sender] = GetTime() of the player's last whisper to them
local lastPublicPost         -- GetTime() of the player's last message in a watched public channel
local seen = {}              -- [sender .. "\1" .. squashed text] = { GetTime(), ... }
local judged = {}            -- [lineID] = the decision (false: not spam), for the chat filter and the event alike
local judgedOrder = {}
local seenCount = 0
local playerGUID

local function Prune(now)
	for key, times in pairs(seen) do
		local keep = {}
		for _, t in ipairs(times) do
			if now - t <= KEEP_SECONDS then
				keep[#keep + 1] = t
			end
		end
		seen[key] = #keep > 0 and keep or nil
	end
end

-- How many times this sender sent this text within the last `minutes`, this one included.
local function Repeats(sender, squashed, minutes, now)
	local key = sender .. "\1" .. squashed
	local times = seen[key]
	if not times then
		times = {}
		seen[key] = times
	end
	times[#times + 1] = now
	local n = 0
	for _, t in ipairs(times) do
		if now - t <= minutes * 60 then
			n = n + 1
		end
	end
	seenCount = seenCount + 1
	if seenCount % 500 == 0 then
		Prune(now)
	end
	return n
end

local function Exempt(sender, guid, flags)
	if flags == "GM" or flags == "DEV" then
		return true
	end
	if ns.db.trusted[sender] then
		return true
	end
	if guid ~= "" and (C_FriendList.IsFriend(guid) or IsGuildMember(guid)) then
		return true
	end
	local short = Ambiguate(sender, "none")
	return (UnitInParty(short) or UnitInRaid(short)) and true or false
end

local function Asked(sender, now)
	return (asked[sender] and now - asked[sender] <= ASKED_SECONDS)
		or (lastPublicPost and now - lastPublicPost <= ASKED_SECONDS) or false
end

local function Decide(event, text, sender, flags, chan, guid)
	local now = GetTime()
	if guid == playerGUID then
		if chan ~= "whisper" then
			lastPublicPost = now
		end
		return nil
	end
	if Exempt(sender, guid, flags) then
		return nil
	end
	local s = MatchText(text)
	local kind = ns.Classify(s)
	local count, minutes = ns.FloodRule(kind or "flood")
	local flooding = Repeats(sender, Squash(s), minutes, now) >= count
	if not kind and not flooding then
		return nil
	end
	kind = kind or "flood"
	local action = ns.KindSettings(kind).action
	if action == "allow" then
		return nil
	end
	local reason
	if flooding then
		reason = "flood"
	elseif chan == "whisper" and not Asked(sender, now) then
		reason = "unasked whisper"
	elseif WRONG[chan] and WRONG[chan][kind] then
		reason = "wrong channel"
	end
	return { kind = kind, reason = reason, queue = action == "queue" or reason ~= nil, hide = ns.settings.hide }
end

-- One decision per chat line, however many chat windows show it.
function ns.Judge(event, text, sender, _, _, _, flags, _, _, baseName, _, lineID, guid)
	local d = judged[lineID]
	if d ~= nil then
		return d
	end
	d = false
	if canaccessvalue(sender) and ns.db.blocked[sender] then
		d = { hide = true, blocked = true }   -- ignored on another character: hidden here too
	elseif canaccessvalue(text) and canaccessvalue(sender) and canaccessvalue(guid) and sender ~= "" then
		local chan = ChannelClass(event, baseName)
		if chan then
			d = Decide(event, text, sender, flags, chan, guid) or false
			if d then
				ns.Caught(d, sender, guid, text, lineID, chan)
			end
		end
	end
	judged[lineID] = d
	judgedOrder[#judgedOrder + 1] = lineID
	if #judgedOrder > 600 then
		judged[table.remove(judgedOrder, 1)] = nil
	end
	return d
end

local function ChatFilter(_, event, ...)
	local d = ns.Judge(event, ...)
	return d and d.hide or false
end

local WATCHED = { "CHAT_MSG_CHANNEL", "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_WHISPER" }

ns.On("LOADED", function()
	playerGUID = UnitGUID("player")
	for _, event in ipairs(WATCHED) do
		ns.Listen(event, ns.Judge)
		ChatFrameUtil.AddMessageEventFilter(event, ChatFilter)
	end
	ns.Listen("CHAT_MSG_WHISPER_INFORM", function(_, _, target)
		if canaccessvalue(target) then
			asked[target] = GetTime()
		end
	end)
end)
