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

-- Accented letters as plain ones, both cases: "G\195\156NSTIG", "g\195\188nstig" and "gunstig" all read "gunstig",
-- "\195\159" reads "ss". The patterns stay ASCII, and Lua's %a (ASCII letters only) sees whole words.
-- The keys: the second byte of a UTF-8 Latin-1 letter (the first is \195).
local FOLD = {
	["\128"] = "a", ["\129"] = "a", ["\130"] = "a", ["\131"] = "a", ["\132"] = "a", ["\133"] = "a", ["\134"] = "ae",
	["\135"] = "c", ["\136"] = "e", ["\137"] = "e", ["\138"] = "e", ["\139"] = "e", ["\140"] = "i", ["\141"] = "i",
	["\142"] = "i", ["\143"] = "i", ["\145"] = "n", ["\146"] = "o", ["\147"] = "o", ["\148"] = "o", ["\149"] = "o",
	["\150"] = "o", ["\152"] = "o", ["\153"] = "u", ["\154"] = "u", ["\155"] = "u", ["\156"] = "u", ["\157"] = "y",
	["\159"] = "ss", ["\160"] = "a", ["\161"] = "a", ["\162"] = "a", ["\163"] = "a", ["\164"] = "a", ["\165"] = "a",
	["\166"] = "ae", ["\167"] = "c", ["\168"] = "e", ["\169"] = "e", ["\170"] = "e", ["\171"] = "e", ["\172"] = "i",
	["\173"] = "i", ["\174"] = "i", ["\175"] = "i", ["\177"] = "n", ["\178"] = "o", ["\179"] = "o", ["\180"] = "o",
	["\181"] = "o", ["\182"] = "o", ["\184"] = "o", ["\185"] = "u", ["\186"] = "u", ["\187"] = "u", ["\188"] = "u",
	["\189"] = "y", ["\191"] = "y",
}

function ns.Fold(s)
	return (s:gsub("\195([\128-\191])", FOLD):gsub("\197[\146\147]", "oe"))
end

-- The text the patterns read: lower case, accents folded, one space between words, each link only "[link]" (an
-- item's name says nothing about spam, and could look like it: [Gold Ore]), raid icons gone.
local function MatchText(text)
	local s = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	s = s:gsub("|H.-|h.-|h", " [link] ")
	s = s:gsub("|T.-|t", " "):gsub("|A.-|a", " ")
	s = s:gsub("{.-}", " ")
	s = ns.Fold(s):lower():gsub("%s+", " ")   -- folded first: lower() is for ASCII letters
	return s
end
ns.MatchText = MatchText

-- The word lists below are English, then German, Spanish and French: every list reads every message, whatever the
-- player's language, so a word that is ordinary in one of them (Spanish "con") is left out. Accents are folded.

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
	"crypto", "skrill", "%d ?dollars?%f[%A]", "\226\130\172", "\194\163",
	"echtgeld", "echtes geld",                        -- German
	"dinero real", "%d ?dolares%f[%A]",               -- Spanish
	"argent reel", "vrai argent" }                    -- French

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
	"redeem", "promo",
	"gratis", "kostenlos", "geschenk", "gewinnspiel", "gewonnen", "belohnung", "verifizier", "gesperrt",
	"entschadigung", "entschaedigung", "umfrage",
	"regalo", "sorteo", "ganador", "has ganado", "premio", "recompensa", "verifica", "suspendid", "compensacion",
	"encuesta", "canjea",
	"gratuit", "cadeau", "gagnant", "tu as gagne", "vous avez gagne", "recompense", "verifi", "suspendu",
	"indemnisation", "sondage", "concours" }
local SCAM_PHRASES = { "your account will be", "your account has been", "your account is suspended",
	"your account is banned", "your account is locked", "to avoid suspension", "to avoid a ban",
	"to avoid being banned",
	"dein account wird", "ihr account wird", "dein konto wird", "ihr konto wird", "dein account wurde",
	"ihr account wurde", "dein konto wurde", "ihr konto wurde", "eine sperre zu vermeiden",
	"tu cuenta sera", "su cuenta sera", "tu cuenta ha sido", "su cuenta ha sido", "evitar la suspension",
	"evitar un baneo",
	"votre compte sera", "ton compte sera", "votre compte a ete", "ton compte a ete", "eviter la suspension",
	"eviter un ban", "eviter le ban" }

-- "sell gold" and the like, unless the next word makes it an item: "wts gold ore".
local GOLD_PHRASES = { "sell gold", "sells gold", "selling gold", "wts gold", "buy gold", "cheap gold",
	"gold for sale", "gold shop", "gold store", "gold service", "gold delivery", "gold in stock",
	"verkaufe gold", "gold verkaufen", "gold kaufen", "billiges gold", "gunstiges gold", "guenstiges gold",
	"gold zu verkaufen",
	"vendo oro", "venta de oro", "compra oro", "comprar oro", "oro barato",
	"vends de l'or", "vend de l'or", "vente d'or", "vente de po", "vends po", "achat d'or", "acheter de l'or",
	"or pas cher" }
-- gold, in words that also name it in a seller's message with a price or a web address
local GOLD_WORDS = { "%f[%w]g ?[o0] ?l ?d%f[%W]", "%f[%a]oro%f[%A]", "pieces d'or" }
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
	"power ?level", "powerlevel", "%f[%a]pl service", "leveling service", "levelling service",
	"servicio de nivel", "subida de nivel", "service de level", "montee de niveau", "montee en niveau" }
-- a seller's words: a boost ad has them, a player asking for a carry mostly does not
local SELLER = { "%f[%a]wts%f[%A]", "selling", "%f[%a]sell%f[%A]", "offering", "%f[%a]cheap", "price",
	"%d ?g%f[%A]", "%d ?gold", "per run", "/run", "%f[%a]pst%f[%A]", "/w%f[%A]", "%f[%a]whisper", "%f[%a]msg%f[%A]",
	"%f[%a]pm%f[%A]", "%f[%a]dm%f[%A]", "%f[%a]tips?%f[%A]", "%f[%a]spots?%f[%A]",
	"%f[%a]verkaufe", "%f[%a]biete", "%f[%a]gunstig", "%f[%a]guenstig", "%f[%a]preis", "%f[%a]flust",
	"%f[%a]vendo%f[%A]", "%f[%a]ofrezco", "%f[%a]barato", "%f[%a]precio", "%f[%a]susurr", "%f[%a]md%f[%A]",
	"%f[%a]vends%f[%A]", "pas cher", "%f[%a]prix%f[%A]", "%f[%a]chuchot", "%f[%a]mp%f[%A]" }
local RMT_WORDS = { "account", "%f[%a]accs?%f[%A]", "%f[%a]wts%f[%A]", "selling", "%f[%a]sell%f[%A]", "service",
	"price", "order", "discount", "delivery", "%f[%a]gold%f[%A]",
	"%f[%a]konto", "%f[%a]verkauf", "%f[%a]preis", "bestellung", "rabatt", "lieferung", "dienstleistung",
	"%f[%a]cuenta", "%f[%a]vendo%f[%A]", "%f[%a]venta%f[%A]", "%f[%a]precio", "%f[%a]pedido", "descuento",
	"%f[%a]entrega", "servicio", "%f[%a]oro%f[%A]",
	"%f[%a]compte", "%f[%a]vends%f[%A]", "%f[%a]vente%f[%A]", "%f[%a]prix%f[%A]", "%f[%a]commande", "reduction",
	"livraison" }
-- an account for sale: with a web address, these are real-money trading
local ACCOUNT = { "account", "%f[%a]konto", "%f[%a]cuenta", "%f[%a]compte" }

-- Crafting and services. An offer is always one ("tips appreciated", "your mats"); a service alone ("lockbox",
-- "portal to") only when the message is not asking for it: "any lockpickers in SW?" is a player looking for help.
local CRAFT_OFFERS = { "%f[%a]lfw%f[%A]", "%f[%a]lf work%f[%A]", "looking for work", "can craft", "crafting service",
	"%f[%a]craft for", "%f[%a]crafts for", "your mats", "%f[%a]ur mats", "own mats", "tips welcome",
	"tips appreciated", "tips accepted", "tips are welcome", "%f[%a]wts portal", "enchanting service",
	"enchanter service", "%f[%a]free enchant",
	"suche arbeit", "kann herstellen", "eure mats", "deine mats", "eigene mats", "trinkgeld",
	"busco trabajo", "puedo fabricar", "tus materiales", "tus mats", "propinas", "vendo portal",
	"cherche du travail", "cherche travail", "peux crafter", "vos composants", "tes composants", "vos compos",
	"pourboire", "vends portail" }
local CRAFT_SERVICES = { "%f[%a]portals to", "%f[%a]portal to", "lockbox", "lockpick", "%f[%a]enchants for",
	"%f[%a]summons for", "%f[%a]water and food", "%f[%a]water & food", "%f[%a]mage table",
	"portale nach", "verzauberungen fur", "verzauberungen fuer", "portales a", "portails vers" }
-- A message asking for something, not offering it.
local REQUEST = { "%?", "%f[%a]wtb%f[%A]", "%f[%a]lf%f[%A]", "looking for a", "%f[%a]need%f[%A]", "%f[%a]anyone",
	"%f[%a]any one%f[%A]", "%f[%a]anybody", "%f[%a]someone", "who can", "can someone", "can anyone",
	"%f[%a]suche%f[%A]", "%f[%a]brauche", "%f[%a]jemand",
	"%f[%a]busco%f[%A]", "%f[%a]necesito", "%f[%a]alguien",
	"%f[%a]cherche%f[%A]", "%f[%a]besoin", "quelqu'un" }

-- Guild ads: a recruiting word, or a kind of guild together with an invitation ("casual guild" alone is chat).
local GUILD = { "%f[%a]recruit", "lf members", "looking for members", "lf more members", "join our guild",
	"guild is looking for", "%f[%a]guild lf", "%f[%a]ginv", "%f[%a]g inv%f[%A]", "guild invite", "guild inv%f[%A]",
	"/w for inv", "whisper for inv", "/w for ginv",
	"%f[%a]rekrutier", "sucht mitglieder", "suchen mitglieder", "sucht neue mitglieder", "suchen neue mitglieder",
	"gilde sucht", "tritt unserer gilde",
	"%f[%a]reclut", "buscamos miembros", "busca miembros", "hermandad busca", "unete a nuestra",
	"%f[%a]recrut", "recherche des membres", "recherchons des membres", "guilde recherche", "rejoignez notre",
	"rejoins notre" }
local GUILD_TYPES = { "%f[%a]guild", "%f[%a]gilde", "%f[%a]hermandad" }
local INVITE = { "%f[%a]inv%f[%A]", "%f[%a]invites?%f[%A]", "%f[%a]join", "/w%f[%A]", "%f[%a]whisper",
	"%f[%a]pst%f[%A]", "looking for", "%f[%a]lf%f[%A]", "all classes", "all levels", "%f[%a]members%f[%A]",
	"%f[%a]einladung", "%f[%a]beitreten", "alle klassen", "%f[%a]mitglieder", "%f[%a]flust",
	"%f[%a]invitacion", "%f[%a]unete", "todas las clases", "%f[%a]miembros", "%f[%a]susurr",
	"%f[%a]invitation", "%f[%a]rejoindre", "toutes les classes", "%f[%a]membres", "%f[%a]chuchot" }

local GROUP = { "%f[%a]lf%d*m%f[%A]", "%f[%a]lf %d+ ?m%f[%A]", "%f[%a]lfg%f[%A]", "%f[%a]lf tank", "%f[%a]lf heal",
	"%f[%a]lf dps", "%f[%a]lf %d+ more", "%f[%a]lf %d+ dps", "%f[%a]need tank", "%f[%a]need heal",
	"%f[%a]need dps", "%f[%a]need %d+ more", "%f[%a]lf group", "%f[%a]lf party", "looking for group",
	"looking for more",
	"suche gruppe", "suchen tank", "suchen heiler", "brauchen tank", "brauchen heiler", "suchen noch tank",
	"suchen noch heiler", "suchen noch dd",
	"busco grupo", "buscamos tanque", "buscamos tank", "buscamos healer", "buscamos sanador", "falta tanque",
	"falta healer",
	"cherche groupe", "cherche un groupe", "cherchons tank", "cherchons heal", "cherche tank", "cherche heal",
	"besoin d'un tank", "besoin d'un heal", "besoin tank", "besoin heal" }

-- The kind of a message, or nil. The order matters: a scam link that mentions gold is a scam.
function ns.Classify(s)
	local domain = HasDomain(s)
	local money = Any(s, MONEY)
	if (domain and Any(s, SCAM_WORDS)) or Any(s, SCAM_PHRASES) then
		return "scam"
	end
	local gold = Any(s, GOLD_WORDS)
	if (gold and (money or domain)) or GoldPhrase(s) then
		return "gold"
	end
	local boost = Any(s, BOOST_WORDS)
	if (money and (boost or Any(s, RMT_WORDS))) or (domain and (boost or Any(s, ACCOUNT))) then
		return "rmt"
	end
	if boost and Any(s, SELLER) then
		return "boost"
	end
	if Any(s, CRAFT_OFFERS) or (Any(s, CRAFT_SERVICES) and not Any(s, REQUEST)) then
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
-- The built-in channels by their ID in the game's ChatChannels table (WoW Forever 1.60.1.71309): the ID is the same
-- in every language, where the names are not ("Handel", "Comercio", "Commerce"). The table has no GuildRecruitment
-- or WorldDefense channel; Trade (Local) counts as Trade, OOC as General.
local CHANNEL_IDS = { [1] = "general", [2] = "trade", [22] = "defense", [26] = "lfg", [42] = "services",
	[46] = "trade", [47] = "general" }
local EVENT_CHANNELS = { CHAT_MSG_SAY = "say", CHAT_MSG_YELL = "yell", CHAT_MSG_WHISPER = "whisper" }
ns.CHANNEL_NAMES = { say = "Say", yell = "Yell", whisper = "Whisper", trade = "Trade",
	services = "Trade (Services)", general = "General", lfg = "LookingForGroup", guildrec = "GuildRecruitment",
	defense = "Defense", emote = "Emote", bnet = "Battle.net whisper", party = "Party", raid = "Raid",
	instance = "Instance", guild = "Guild", officer = "Officer", custom = "Other channels" }

local function ChannelClass(event, zoneChannelID)
	if EVENT_CHANNELS[event] then
		return EVENT_CHANNELS[event]
	end
	return CHANNEL_IDS[zoneChannelID]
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
function ns.Judge(event, text, sender, _, _, _, flags, zoneChannelID, _, _, _, lineID, guid)
	local d = judged[lineID]
	if d ~= nil then
		return d
	end
	d = false
	if canaccessvalue(sender) and ns.db.blocked[sender] then
		d = { hide = true, blocked = true }   -- ignored on another character: hidden here too
	elseif canaccessvalue(text) and canaccessvalue(sender) and canaccessvalue(guid) and sender ~= "" then
		local chan = ChannelClass(event, zoneChannelID)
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
