"""SpamReporter tests on Lua 5.1 (lupa's lua51), against tests/wow_mock.lua.

usage: python tests/run_tests.py

1. Detection: messages that must be caught as a kind, and ordinary chat that must not be caught at all (a false
   report hurts a real player, so the second list matters as much as the first).
2. The whole add-on: every file loaded, chat lines sent through it, the lists, Report, Ignore, Not spam, the window's
   views and the minimap button run.
Exit status 1 when anything fails.
"""
import locale
import os
import sys

from lupa import lua51

# Lua's lower() and upper() follow the C library's locale. Python sets it to the user's (on Windows: their code
# page, where they also change accented bytes and break UTF-8); the game's Lua changes only A-Z.
locale.setlocale(locale.LC_CTYPE, "C")

HERE = os.path.dirname(os.path.abspath(__file__))
ADDON = os.path.join(os.path.dirname(HERE), "SpamReporter")
# the add-on's files in the order the game loads them: the TOC's file lines
FILES = [line.strip() for line in open(os.path.join(ADDON, "SpamReporter.toc"), encoding="ascii")
         if line.strip() and not line.startswith("#")]

LINK = "|cff1eff00|Hitem:2776::::::::60:::::::|h[Gold Ore]|h|r"
LOTUS = "|cff1eff00|Hitem:13468::::::::60:::::::|h[Black Lotus]|h|r"

CAUGHT = [
    ("WWW.G4MEGOLD.COM cheap gold 1000g=5$ fast delivery", "gold"),
    ("Selling gold, 10k gold for 20 usd, pst", "gold"),
    ("{rt1} B U Y  G O L D  at  m m o g a h . c o m {rt1}", "gold"),
    ("cheap gold here, fast and safe", "gold"),
    ("Free mount giveaway! visit blizzard-gift.com to claim", "scam"),
    ("Your account will be suspended, verify at battle-net-secure.xyz", "scam"),
    ("WTS powerleveling 1-60 for $50 paypal", "rmt"),
    ("Selling 60 accounts, cheap, discord only, 200$", "rmt"),
    ("Mage boost ZF/SM 10g per run, /w me", "boost"),
    ("WTS SM boost, 4 spots, pst", "boost"),
    ("<Wipe Club> is recruiting all classes for MC/BWL, /w for inv", "guild"),
    ("New leveling guild looking for members!", "guild"),
    ("Casual guild, all levels welcome, /w me", "guild"),
    ("<Night Watch> raiding Tue/Thu, pst for inv", "guild"),
    ("LFW enchanter, tips welcome, your mats", "craft"),
    ("WTS portals to all cities", "craft"),
    ("OPENING ALL LOCKBOXES ON IRONFORGE BRIDGE, TIPS APPRECIATED", "craft"),
    ("Opening lockboxes at the Stormwind bank", "craft"),
    ("LF2M SM Cath need tank and heals", "group"),
    ("LFG ZF dps", "group"),
    ("LFM BRD need heals", "group"),
    # German (accents written both ways: the client sends UTF-8)
    ("Verkaufe Gold! 10k f\u00fcr 20\u20ac, schnelle Lieferung, www.goldladen.de", "gold"),
    ("G\u00dcNSTIGES GOLD bei uns, sicher und schnell", "gold"),
    ("Dein Account wird gesperrt, verifiziere ihn auf battle-net-sicherheit.com", "scam"),
    ("Gratis Reittier! Gewinnspiel auf blizz-geschenk.com", "scam"),
    ("Powerleveling 1-60 f\u00fcr 50 Euro, PayPal", "rmt"),
    ("Biete SM Boost, 4 Pl\u00e4tze, 10g pro Run, fl\u00fcstert mir", "boost"),
    ("<Die Nachtwache> rekrutiert alle Klassen f\u00fcr MC, /w f\u00fcr Einladung", "guild"),
    ("Unsere Gilde sucht neue Mitglieder, alle Klassen willkommen", "guild"),
    ("Verzauberungen f\u00fcr Trinkgeld, eure Mats", "craft"),
    ("Suche Gruppe f\u00fcr BRD, Krieger 55", "group"),
    # Spanish
    ("Vendo oro barato, 10k por 20 euros, entrega r\u00e1pida", "gold"),
    ("Tu cuenta ser\u00e1 suspendida, verifica en battle-net-seguro.com", "scam"),
    ("Regalo de montura gratis! Sorteo en blizz-regalo.com", "scam"),
    ("Subida de nivel 1-60 por 50$ con PayPal", "rmt"),
    ("Vendo boost de SM, barato, 10g por run, susurradme", "boost"),
    ("<Los Guardianes> recluta todas las clases para MC, /w para invitaci\u00f3n", "guild"),
    ("Hermandad busca miembros para subir juntos", "guild"),
    ("Encantamientos por propinas, tus materiales", "craft"),
    ("Busco grupo para Profundidades, p\u00edcaro 55", "group"),
    # French
    ("Vente d'or pas cher, 10k pour 20\u20ac, livraison rapide", "gold"),
    ("Votre compte sera suspendu, v\u00e9rifiez sur battle-net-securite.com", "scam"),
    ("Monture gratuite ! Concours sur blizz-cadeau.com", "scam"),
    ("Mont\u00e9e de niveau 1-60 pour 50\u20ac via PayPal", "rmt"),
    ("Vends boost MM, 4 places, 10po le run, chuchotez-moi", "boost"),
    ("<La Garde> recrute toutes les classes pour MC, /w pour invitation", "guild"),
    ("Notre guilde recherche des membres, toutes les classes bienvenues", "guild"),
    ("Enchantements contre pourboire, vos composants", "craft"),
    ("Cherche groupe pour Profondeurs, voleur 55", "group"),
]

NOT_CAUGHT = [
    "any lockpickers in SW?",
    "LF mage for portal to Darnassus",
    "anyone selling water and food?",
    "need someone to open a lockbox",
    "WTS " + LINK + " 5g each",
    "anyone selling gold ore?",
    "how much gold do I need for my mount?",
    "can someone carry me through deadmines?",
    "lol that boost was sick",
    "Goldshire is lovely this time of year",
    "brb 5 min",
    "is the auction house down?",
    "I love the new guild bank tab",
    "I'm in a casual guild, it's fun",
    "my guild cleared MC last night",
    "<AFK> brb",
    "free food at the inn lol",
    "lf enchanter for crusader, will tip",
    "WTB " + LOTUS + " 5g",
    "where do I train mining?",
    "ok. so what now",
    "need help with a quest in westfall",
    "gz on 60!",
    "the price went up a lot",
    # German
    "Verkaufe Golderz, 5g pro St\u00fcck",
    "wie viel Gold brauche ich f\u00fcr das Reittier?",
    "gibt es hier einen Lehrer f\u00fcr Bergbau?",
    "meine Gilde hat gestern MC geschafft",
    "kann mich jemand durch die Todesminen ziehen?",
    "danke f\u00fcr die Hilfe, sch\u00f6nen Abend noch",
    "der Preis ist echt hoch geworden",
    # Spanish
    "\u00bfcu\u00e1nto oro necesito para la montura?",
    "\u00bfd\u00f3nde est\u00e1 el instructor de miner\u00eda?",
    "mi hermandad termin\u00f3 MC anoche",
    "gracias por la ayuda, buenas noches",
    "\u00bfalguien me ayuda con una misi\u00f3n en Los Baldios?",
    "vendo " + LINK + " a 5g",
    # French
    "combien d'or pour la monture ?",
    "o\u00f9 est le ma\u00eetre de minage ?",
    "ma guilde a fini MC hier soir",
    "merci pour l'aide, bonne soir\u00e9e",
    "quelqu'un peut m'aider pour une qu\u00eate ?",
    "le prix a beaucoup augment\u00e9",
]


def lua_load(L, path, ns):
    src = open(path, "rb").read()
    res = L.eval("loadstring")(src, "@" + os.path.basename(path))
    fn = res[0] if isinstance(res, tuple) else res
    if fn is None:
        raise SystemExit("does not compile: " + str(res[1]))
    fn("SpamReporter", ns)


def main():
    L = lua51.LuaRuntime(unpack_returned_tuples=True)
    L.execute(open(os.path.join(HERE, "wow_mock.lua"), encoding="ascii").read())
    ns = L.table()
    for f in FILES:
        lua_load(L, os.path.join(ADDON, f), ns)
    L.globals().T.eventFrame = ns.eventFrame
    fails = []

    # 1. detection
    match, classify = ns.MatchText, ns.Classify
    for text, kind in CAUGHT:
        got = classify(match(text))
        if got != kind:
            fails.append("should be %s, got %s: %s" % (kind, got, text))
    for text in NOT_CAUGHT:
        got = classify(match(text))
        if got is not None:
            fails.append("ordinary chat caught as %s: %s" % (got, text))
    print("detection: %d caught cases, %d ordinary ones" % (len(CAUGHT), len(NOT_CAUGHT)))

    # 2. the whole add-on
    run = L.eval("function(code) return assert(loadstring(code))() end")
    flow = r'''
    local ns = ...
    local function check(ok, msg) if not ok then error(msg, 2) end end
    T.Fire("ADDON_LOADED", "SpamReporter")
    check(ns.db and ns.settings, "no settings after loading")
    T.decode = ns.CommunityUnwire
    local W = ns.CommunityWire
    check(SpamReporterDB.stamp.version == "0.1.0-test", "no stamp")
    -- 0.1.6 sets the ignore and flood settings once, over a player's own; later changes are kept
    do
        local s = ns.settings
        local keep = { action = s.kinds.boost.action, autoUnignore = s.autoUnignore }
        check(SpamReporterDB.settingsRev == 1 and s.floodMinutes == 3 and s.kinds.rmt.autoIgnore, "a new install has not the new settings")
        SpamReporterDB.settingsRev = nil
        s.floodCount, s.floodMinutes, s.clearHours, s.unignoreHours, s.autoUnignore = 5, 10, 12, 96, false
        s.kinds.group.autoIgnore, s.kinds.flood.floodCount, s.kinds.flood.floodMinutes, s.kinds.boost.action = false, 4, 2, "allow"
        ns.InitDB()
        s = ns.settings
        local all = true
        for _, k in ipairs(ns.KINDS) do
            all = all and s.kinds[k.key].autoIgnore and s.kinds[k.key].floodCount == 0 and s.kinds[k.key].floodMinutes == 0
        end
        check(all and s.floodCount == 3 and s.floodMinutes == 3 and s.clearHours == 24 and s.unignoreHours == 48
            and SpamReporterDB.settingsRev == 1, "an older player's settings were not set to 0.1.6's")
        check(s.kinds.boost.action == "allow" and s.autoUnignore == false, "what a kind does, or auto-unignore, was changed")
        s.floodMinutes, s.kinds.gold.autoIgnore = 7, false
        ns.InitDB()
        check(ns.settings.floodMinutes == 7 and not ns.settings.kinds.gold.autoIgnore, "the settings were imposed a second time")
        s = ns.settings
        s.floodMinutes, s.kinds.gold.autoIgnore, s.kinds.boost.action, s.autoUnignore = 3, true, keep.action, keep.autoUnignore
    end

    -- up to 0.1.2 ignores went on the game's list too: once per character those names come off it, quietly; a name
    -- the player ignored in the game themselves stays
    ns.db.gameIgnored = { ["Old1-Realm"] = true, ["Old2-Realm"] = true }
    T.ignored["Old1-Realm"], T.ignored["Old2-Realm"], T.ignored["Mine-Realm"] = true, true, true
    for _, fn in ipairs(T.after) do fn() end   -- the login timers
    for i = 1, 4 do for _, tick in ipairs(T.tickers) do tick() end end
    check(not T.ignored["Old1-Realm"] and not T.ignored["Old2-Realm"] and T.ignored["Mine-Realm"],
        "the old names did not come off this character's game list, or another one did")
    check(T.Chat("CHAT_MSG_SYSTEM", "Old1 is no longer being ignored.", ""), "the game's unignore line was shown")
    check(not T.Chat("CHAT_MSG_SYSTEM", "Mine is no longer being ignored.", ""), "an unrelated system line was hidden")
    check(ns.db.gameIgnoresGivenBack["Me-Realm"], "this character was not marked done")
    T.ignored["Old1-Realm"] = true
    for _, tick in ipairs(T.tickers) do tick() end
    check(T.ignored["Old1-Realm"], "the old names were taken off this character's game list a second time")
    T.ignored = {}

    -- the community: its hidden channel joined after login, the join notice kept out of chat, a question and a
    -- hello sent there
    check(T.prefix == "CSRep" and T.joinAsked == "ChatSpamReporterBeta" and ns.CHANNEL == T.joinAsked, "the community channel was not joined")
    check(ns.CommunityStatus() == "joined", "community not joined: " .. tostring(ns.CommunityStatus()))
    check(T.Chat("CHAT_MSG_CHANNEL_NOTICE", "YOU_JOINED", "", nil, ns.CHANNEL), "the channel's notice showed")
    check(not T.Chat("CHAT_MSG_CHANNEL_NOTICE", "YOU_JOINED", "", nil, "General - City"), "another notice was hidden")
    -- a beta (this test copy, 0.1.0-test) and a release never mix: their own channel, key and saved list
    check(ns.COMMUNITY_TRACK == "beta" and ns.CommunityTrack("0.1.4") == "live" and ns.CommunityTrack("0.1.4-beta9")
        == "beta" and ns.communityDB == SpamReporterDB.communityBeta and not SpamReporterDB.communityLive
        and SpamReporterDB.community == nil, "betas and releases are not kept apart")
    local sent = T.addonSent
    check(sent[1] and sent[1].msg == "Q:2:" .. ns.communityDB.id and sent[2].msg:find("^H:2:" .. ns.communityDB.id .. ":0%.1%.0%-test:%d+:%d+:%d+$")
        and sent[2].chatType == "CHANNEL" and sent[2].target == 5, "the question and hello were not sent on the channel: "
        .. #sent .. " " .. tostring(sent[1] and sent[1].msg))
    for i = 3, #sent do   -- the login test ran the tickers: each one more hello
        check(sent[i].msg:find("^H:"), "something other than hellos was sent")
    end
    -- other copies' hellos: listed online, counted; nonsense, made-up numbers, whispers and our own echo are not
    -- Friend on an alt first, then on their main: one copy (one account), counted once, by the last name heard
    T.Fire("CHAT_MSG_ADDON", "CSRep", W("H:2:friend1:0.1.3:12:697:166"), "CHANNEL", "FriendsAlt-Realm")
    T.Fire("CHAT_MSG_ADDON", "CSRep", W("H:2:friend1:0.1.3:12:697:166"), "CHANNEL", "Friend-Realm")
    check(T.printed[#T.printed]:find("newer version, 0.1.3", 1, true) and ns.communityDB.newest == "0.1.3",
        "a newer release was not announced")
    local printed = #T.printed
    T.Fire("CHAT_MSG_ADDON", "CSRep", W("H:2:tester1:0.2.0-beta1:0:0:0"), "CHANNEL", "Tester-Realm")
    T.Fire("CHAT_MSG_ADDON", "CSRep", W("H:2:liar1:0.1.3:99999999:1:1"), "CHANNEL", "Liar-Realm")
    T.Fire("CHAT_MSG_ADDON", "CSRep", W("H:x"), "CHANNEL", "Junk-Realm")
    T.Fire("CHAT_MSG_ADDON", "CSRep", W("H:2:whisper1:0.1.3:5:5:5"), "WHISPER", "Whisper-Realm")
    T.Fire("CHAT_MSG_ADDON", "OtherAddon", "H:2:other1:0.1.3:5:5:5", "CHANNEL", "Other-Realm")
    T.Fire("CHAT_MSG_ADDON", "CSRep", W("H:2:" .. ns.communityDB.id .. ":0.1.4:5:5:5"), "CHANNEL", "Me")   -- our own, heard back
    T.Fire("CHAT_MSG_ADDON", "CSRep", W("H:1:0.1.3:5:5:5"), "CHANNEL", "Old-Realm")   -- beta1/2's messages
    check(ns.communityDB.check.echoes == 1, "our own hello was not recognised")
    -- the wire: nothing goes out as plain text; a message typed by hand, edited, or from an older beta is dropped
    local raw = T.addonSent[2].raw
    check(not raw:find("H:", 1, true) and not raw:find(ns.communityDB.id, 1, true) and raw:find("^%w%w%w%w%w%w")
        and #raw == #T.addonSent[2].msg + 6, "a message went out readable: " .. raw)
    local rejected = ns.communityDB.check.rejected or 0
    T.Fire("CHAT_MSG_ADDON", "CSRep", "H:2:handmade1:0.1.3:500:500:500", "CHANNEL", "Typist-Realm")
    local edited = W("H:2:edited1:0.1.3:5:5:5")
    edited = edited:sub(1, 10) .. (edited:sub(11, 11) == "a" and "b" or "a") .. edited:sub(12)
    T.Fire("CHAT_MSG_ADDON", "CSRep", edited, "CHANNEL", "Editor-Realm")
    T.Fire("CHAT_MSG_ADDON", "CSRep", "", "CHANNEL", "Empty-Realm")
    T.Fire("CHAT_MSG_ADDON", "CSRep", "abc|cff", "CHANNEL", "Pipe-Realm")
    check(ns.communityDB.check.rejected == rejected + 4 and not ns.communityDB.players.handmade1
        and not ns.communityDB.players.edited1, "a hand-typed or edited message was taken")
    local every = {}
    for b = 32, 126 do if b ~= 124 then every[#every + 1] = string.char(b) end end
    every = table.concat(every)
    check(ns.CommunityUnwire(W(every)) == every and not W(every):find("|", 1, true), "the wire does not round-trip")
    check(ns.communityDB.newest == "0.1.3" and #T.printed == printed,
        "a beta was taken for a newer release, or the version line came twice")
    check(not ns.IsNewerRelease("0.0.9") and ns.IsNewerRelease("0.1.0") and ns.IsNewerRelease("1.0.0")
        and not ns.IsNewerRelease("2.0.0-beta1"), "versions are ordered wrong")
    local online = ns.CommunityOnline()
    check(#online == 2 and online[1].name == "Friend-Realm" and online[1].r == 12 and online[2].name == "Tester-Realm",
        "the online list is wrong")
    local totals = ns.CommunityTotals()
    check(totals.players == 3 and totals.online == 3 and totals.r == ns.db.stats.reported + 12 and totals.c ==
        ns.db.stats.caught + 697, "the community totals are wrong")
    -- a newcomer's question is answered once, after a moment
    local from = #T.after + 1
    T.now = T.now + 31
    local sentBefore = #T.addonSent
    T.Fire("CHAT_MSG_ADDON", "CSRep", W("Q:2"), "CHANNEL", "Newbie-Realm")
    for i = from, #T.after do T.after[i]() end
    check(#T.addonSent == sentBefore + 1 and T.addonSent[#T.addonSent].msg:find("^H:"), "a question was not answered")
    check(ns.CommunityTotals().players == 3, "a question counted as a player")
    -- typing in the channel is not chat: not in the chat stats, not judged
    T.Chat("CHAT_MSG_CHANNEL", "cheap gold www.x.com", "Typer-Realm", nil, ns.CHANNEL)
    check(ns.db.players["Typer-Realm"] == nil and ns.FindRow("gold", "Typer-Realm") == nil, "the hidden channel was counted as chat")
    -- the line at the top of the window opens the Scorecard, which has the community's part: tiles, who is online
    -- (a name whispers them), and Share
    ns.ShowWindow("chat")
    check(SpamReporterWindow.top.text.text:find("3 online now", 1, true), "the top line: " .. tostring(SpamReporterWindow.top.text.text))
    SpamReporterWindow.top:Click()
    check(ns.WindowView() == "score", "the top line did not open the Scorecard")
    local cv = ns.ViewFrame("score")
    check(cv.communityTiles.players.value.text == "3" and cv.communityTiles.r.value.text == ns.Num(ns.db.stats.reported + 12),
        "the Scorecard's community tiles are wrong")
    check(cv.communityTiles.players.caption.text == "Downloads" and cv.communityTiles.online.value.text == "3",
        "Downloads and Online now are not two tiles")
    check(cv.online.text:find("|Hplayer:Friend-Realm|h", 1, true) and cv.online.text:find("[Tester]", 1, true),
        "the Scorecard does not list who is online: " .. tostring(cv.online.text))
    check(cv.communityStatus.text:find("/5", 1, true) and cv.communityStatus.text:find("0.1.3", 1, true),
        "the community status is wrong")
    cv.content.scripts.OnHyperlinkEnter(cv.content, "player:Friend-Realm")
    cv.content.scripts.OnHyperlinkClick(cv.content, "player:Friend-Realm")
    check(T.tell == "Friend-Realm", "a click on a name did not open a whisper")
    -- big numbers: short on tiles and the top line, in full in the tooltip
    local short = { [0] = "0", [999] = "999", [9999] = "9,999", [10000] = "10.00K", [12345] = "12.34K",
        [99999] = "99.99K", [123456] = "123.45K", [999999] = "999.99K", [1000000] = "1.00M", [1234567] = "1.23M",
        [12345678] = "12.34M", [123456789] = "123.45M", [1500000000] = "1.50B", [4350000] = "4.35M",
        [2900000] = "2.90M", [2e12] = "2.00T", [1234e12] = "1,234.00T" }
    for n, want in pairs(short) do
        check(ns.Short(n) == want, ("Short(%s) is %s, not %s"):format(n, ns.Short(n), want))
    end
    ns.db.stats.caught = ns.db.stats.caught + 1234567
    ns.ShowWindow("score")
    local tile = cv.tiles.caught
    check(tile.value.text:find("M$") and tile.full == ns.Num(ns.db.stats.caught), "a big tile is not short with its full number")
    tile.scripts.OnEnter(tile)
    SpamReporterWindow.top.scripts.OnEnter(SpamReporterWindow.top)
    ns.db.stats.caught = ns.db.stats.caught - 1234567
    ns.ShowShare()
    check(SpamReporterShare.shown and SpamReporterShare.box.text == ns.URL, "the Share box has no link")
    SpamReporterShare:Hide()
    -- 12 minutes not heard: no longer online, still in the totals
    T.clock = T.clock + 13 * 60
    check(#ns.CommunityOnline() == 0 and ns.CommunityTotals().players == 3, "someone gone quiet still shows online")
    -- a download stays counted however long it is quiet (a year): Downloads only goes up
    T.clock = T.clock + 365 * 86400
    check(ns.CommunityTotals().players == 3, "a quiet copy was taken off the downloads")
    T.clock = T.clock - 365 * 86400
    -- the relay: a newcomer asks; this copy is the only one online (the lowest ID), so it passes on everyone it
    -- knows, one message a tick
    local function RelaysTo(asker, fromSent)
        local out = {}
        for n = fromSent, #T.addonSent do
            if T.addonSent[n].msg:find("^R:2:" .. asker .. ":") then out[#out + 1] = T.addonSent[n].msg end
        end
        return out
    end
    from = #T.after + 1
    local sentAt = #T.addonSent + 1
    T.Fire("CHAT_MSG_ADDON", "CSRep", W("Q:2:newbie1"), "CHANNEL", "Newbie-Realm")
    for n = from, #T.after do T.after[n]() end
    for _, tick in ipairs(T.tickers) do tick() end
    local relays = RelaysTo("newbie1", sentAt)
    check(#relays == 1 and relays[1]:find("friend1,0.1.3,12,697,166,", 1, true) and relays[1]:find("tester1,", 1, true)
        and not relays[1]:find("newbie1,", 1, true), "the relay is wrong: " .. tostring(relays[1]))
    -- someone else's relay: new players counted (not online), newer numbers taken, older ones and junk not
    T.Fire("CHAT_MSG_ADDON", "CSRep", W("R:2:other9:far1,0.1.3,7,70,7,600;friend1,0.1.3,1,1,1,999;bad entry;"
        .. ns.communityDB.id .. ",0.1.3,9,9,9,0;huge1,0.1.3,99999999,0,0,1"), "CHANNEL", "Relayer-Realm")
    local known = ns.communityDB.players
    check(ns.CommunityTotals().players == 4 and known.far1 and known.far1.r == 7 and known.friend1.r == 12
        and not known.huge1 and #ns.CommunityOnline() == 0, "a relay was merged wrong")
    known.far1.seen = known.far1.seen - 60   -- the same player relayed again, newer
    T.Fire("CHAT_MSG_ADDON", "CSRep", W("R:2:other9:far1,0.1.3,8,80,8,0"), "CHANNEL", "Relayer-Realm")
    check(known.far1.r == 8, "newer relayed numbers were not taken")
    -- a long list goes in several messages of at most 250 characters; the game saying "too fast" pauses the relay,
    -- which then goes on with the same message: every player sent once
    for n = 1, 30 do
        known["fake" .. n] = { v = "0.1.3", r = n, c = n, i = n, seen = T.clock - n, first = T.clock }
    end
    from = #T.after + 1
    sentAt = #T.addonSent + 1
    T.Fire("CHAT_MSG_ADDON", "CSRep", W("Q:2:newbie2"), "CHANNEL", "Newbie2-Realm")
    for n = from, #T.after do T.after[n]() end
    T.throttleRelay = true
    from = #T.after + 1
    for _, tick in ipairs(T.tickers) do tick() end
    check(ns.communityDB.check.throttled == 1 and #RelaysTo("newbie2", sentAt) == 0, "a throttled relay went on")
    for _, tick in ipairs(T.tickers) do tick() end
    check(#RelaysTo("newbie2", sentAt) == 0, "the relay did not wait after the game said too fast")
    for n = from, #T.after do T.after[n]() end
    for round = 1, 12 do for _, tick in ipairs(T.tickers) do tick() end end
    relays = RelaysTo("newbie2", sentAt)
    local all = table.concat(relays, ";")
    local count = 0
    for n = 1, 30 do
        local _, k = all:gsub("fake" .. n .. ",", "")
        count = count + (k == 1 and 1 or 0)
    end
    local longest = 0
    for _, m in ipairs(relays) do longest = math.max(longest, #m) end
    check(#relays >= 4 and count == 30 and longest <= 250, ("the long relay: %d messages, %d of 30 players once, "
        .. "longest %d"):format(#relays, count, longest))
    -- a relay for a newcomer heard from someone else first: this copy does not send its own
    from = #T.after + 1
    sentAt = #T.addonSent + 1
    T.Fire("CHAT_MSG_ADDON", "CSRep", W("Q:2:newbie3"), "CHANNEL", "Newbie3-Realm")
    T.Fire("CHAT_MSG_ADDON", "CSRep", W("R:2:newbie3:far1,0.1.3,8,80,8,0"), "CHANNEL", "Quicker-Realm")
    for n = from, #T.after do T.after[n]() end
    for _, tick in ipairs(T.tickers) do tick() end
    check(#RelaysTo("newbie3", sentAt) == 0, "a second relay went out for the same newcomer")
    for n = 1, 30 do known["fake" .. n] = nil end
    -- the setting: off leaves the channel; a full channel list fails and says why; on again joins
    ns.SetCommunity(false)
    check(T.left == ns.CHANNEL and ns.CommunityStatus() == "off", "turning it off did not leave the channel")
    check(SpamReporterWindow.top.text.text:find("off", 1, true), "the top line does not say it is off")
    T.channelsFull = true
    from = #T.after + 1
    ns.SetCommunity(true)
    for i = from, #T.after do T.after[i]() end
    check(ns.CommunityStatus() == "failed", "a full channel list did not fail: " .. tostring(ns.CommunityStatus()))
    ns.ShowWindow("score")
    check(cv.communityStatus.text:find("10 channels", 1, true) and cv.online.text == "", "the failure is not explained")
    T.channelsFull = nil
    ns.SetCommunity(false)
    from = #T.after + 1
    ns.SetCommunity(true)
    for i = from, #T.after do T.after[i]() end
    check(ns.CommunityStatus() == "joined", "on again did not join")
    SpamReporterWindow:Hide()

    -- gold spam in Trade: listed, hidden, auto-ignored (gold's default)
    local hidden, gold = T.Chat("CHAT_MSG_CHANNEL", "WWW.G4MEGOLD.COM cheap gold 1000g=5$", "Goldbot-Realm", nil, "Trade - City")
    check(hidden, "gold spam not hidden")
    check(#ns.RowsOfKind("gold") == 1, "gold spam not listed")
    check(ns.db.blocked["Goldbot-Realm"] and not T.ignored["Goldbot-Realm"], "gold spammer not auto-ignored, or put on the game's list")
    check(ns.CountNew() == 1, "new row not counted")

    -- a guild ad in Trade: hidden, not listed (allowed there); in Trade (Services): wrong channel, listed
    hidden = T.Chat("CHAT_MSG_CHANNEL", "<Wipe Club> is recruiting, /w for inv", "Guildie-Realm", nil, "Trade - City")
    check(hidden, "guild ad not hidden")
    check(#ns.RowsOfKind("guild") == 0, "a guild ad in Trade was listed")
    T.Chat("CHAT_MSG_CHANNEL", "<Other Guild> recruiting all, /w for inv", "Recruiter-Realm", nil, "Trade (Services) - City")
    local rows = ns.RowsOfKind("guild")
    check(#rows == 1 and rows[1].reason == "wrong channel", "a guild ad in Trade (Services) was not listed as wrong channel")

    -- the same LFM three times: flood, listed (with group ads' default auto-ignore the first one would already ignore
    -- the player: off for this test)
    ns.settings.kinds.group.autoIgnore = false
    for i = 1, 3 do T.Chat("CHAT_MSG_CHANNEL", "LFM BRD need heals", "Spammy-Realm", nil, "Trade - City"); T.now = T.now + 30 end
    rows = ns.RowsOfKind("group")
    check(#rows == 1 and rows[1].reason == "flood" and rows[1].count == 1, "an LFM sent 3 times was not listed as flood")
    ns.settings.kinds.group.autoIgnore = true

    -- twice is not a flood
    for i = 1, 2 do T.Chat("CHAT_MSG_CHANNEL", "LFM SM need tank", "Normal-Realm", nil, "Trade - City") end
    check(ns.FindRow("group", "Normal-Realm") == nil, "an LFM sent twice was listed")

    -- an unasked whispered guild ad: listed; after the player posts in public, whispers count as asked
    T.Chat("CHAT_MSG_WHISPER", "hey, join our guild! new leveling guild", "Whisperer-Realm")
    check(ns.FindRow("guild", "Whisperer-Realm"), "an unasked whispered guild ad was not listed")
    T.Chat("CHAT_MSG_CHANNEL", "LFG SM any", "Me-Realm", "Player-1-ME", "Trade - City")
    T.Chat("CHAT_MSG_WHISPER", "lf1m sm, want to come?", "Leader-Realm")
    check(ns.FindRow("group", "Leader-Realm") == nil, "a whisper after the player's own LFG was listed as unasked")

    -- friends, guild members and the player's own lines are never caught
    T.Chat("CHAT_MSG_CHANNEL", "cheap gold www.x.com", "Pal-Realm", "Player-1-FRIEND", "Trade - City")
    T.Chat("CHAT_MSG_CHANNEL", "cheap gold www.x.com", "Mate-Realm", "Player-1-GUILDIE", "Trade - City")
    T.Chat("CHAT_MSG_CHANNEL", "cheap gold www.x.com", "Gm-Realm", nil, "Trade - City", "GM")
    check(ns.FindRow("gold", "Pal-Realm") == nil and ns.FindRow("gold", "Mate-Realm") == nil
        and ns.FindRow("gold", "Gm-Realm") == nil, "a friend, a guild member or a GM was caught")

    -- a player-made channel is not watched
    hidden = T.Chat("CHAT_MSG_CHANNEL", "cheap gold www.x.com", "Custom-Realm", nil, "mychannel")
    check(not hidden and ns.FindRow("gold", "Custom-Realm") == nil, "a player-made channel was watched")

    -- the window, all three views, and the minimap button
    ns.ShowWindow("list")
    check(ns.CountNew() == 0, "opening the window did not mark rows seen")
    ns.ShowWindow("settings")
    ns.ShowWindow("log")
    ns.ToggleWindow()
    ns.ToggleWindow()
    SpamReporterMinimapButton.scripts.OnEnter(SpamReporterMinimapButton)
    SpamReporterMinimapButton.scripts.OnClick(SpamReporterMinimapButton, "RightButton")

    -- Report: Blizzard's window opened for the chat line, details filled, the tip shown
    local row = ns.RowsOfKind("gold")[1]
    ns.Report(row)
    local init = T.initiated[#T.initiated]
    check(init and init.name == "Goldbot-Realm" and init.location.lineID == gold, "Report did not open the window for the chat line")
    check(init.info.reportTarget == row.guid, "the report has no target")
    check(ReportFrame.Comment.EditBox.text == nil, "the add-on wrote into Blizzard's details box (that blocks Send)")
    check(SpamReporterTip.copy.text:find("^Gold selling: "), "the tip has no message to copy")
    check(SpamReporterTip and SpamReporterTip.shown, "the tip did not show")
    SpamReporterTip.scripts.OnUpdate(SpamReporterTip, 1)
    -- the outline walks the steps: the dropdown, then Spam and Advertisement, then Report
    T.anchors = {}
    ReportFrame.selectedMajorType = 0
    SpamReporterTip.scripts.OnUpdate(SpamReporterTip, 1)
    check(T.anchors[T.spamButton] and T.anchors[T.adButton], "the outline is not on Spam and Advertisement")
    T.flags = 4 + 256
    T.anchors = {}
    SpamReporterTip.scripts.OnUpdate(SpamReporterTip, 1)
    check(T.anchors[ReportFrame.ReportButton], "the outline is not on Report")
    check(SpamReporterTip.text.text:find("Details: Spam, Advertisement"), "the tip does not name the details")
    -- Copy, then the player's Ctrl+C in the box: the helper says it is copied (the game copies; no add-on may)
    IsControlKeyDown = function() return true end
    local box = SpamReporterTip.copy
    box.scripts.OnKeyDown(box, "C")
    box.scripts.OnKeyUp(box, "C")
    IsControlKeyDown = nil
    SpamReporterTip.scripts.OnUpdate(SpamReporterTip, 1)
    check(SpamReporterTip.copied and SpamReporterTip.copyHint.text:find("Copied"),
        "Ctrl+C in the copy box was not seen: " .. tostring(SpamReporterTip.copyHint.text))
    -- the taint check: clean on opening; a tainted field is named when the game blocks the Send
    local opened = ns.db.log[#ns.db.log]
    check(opened.action == "report window opened" and opened.taint == nil, "the opening was tainted or not checked")
    ReportFrame.reportInfo = { comment = "x" }
    T.taint[ReportFrame.reportInfo] = { comment = "SpamReporter" }
    T.Fire("ADDON_ACTION_FORBIDDEN", "SpamReporter", "SendReport()")
    local blocked = ns.db.log[#ns.db.log]
    check(blocked.action == "blocked by the game" and blocked.taint == "reportInfo.comment (SpamReporter)",
        "a block did not name the tainted field: " .. tostring(blocked.taint))
    check(T.printed[#T.printed]:find("reportInfo.comment", 1, true), "a block was not reported in chat")
    ReportFrame.reportInfo = nil
    ns.ShowWindow("log")
    ns.ShowWindow("list")
    -- the player sends it: the row goes, the player is ignored on every character, the score counts it
    T.Fire("REPORT_PLAYER_RESULT", 0, 0)
    check(#ns.RowsOfKind("gold") == 0 and ns.db.stats.reported == 1, "a sent report did not clear the row")
    check(ns.db.blocked["Goldbot-Realm"], "a reported player is not ignored")
    check(ns.db.stats.byKind.gold == 1 and ns.Day().r == 1, "the report was not counted by kind and day")
    check(ns.AchievementLevel(ns.ACHIEVEMENTS[1]) == 1, "Spam Slayer level 1 not earned by the first report")
    check(SpamReporterToast and SpamReporterToast.shown, "no achievement pop-up")
    check(T.sounds[#T.sounds] == SOUNDKIT.UI_EPICLOOT_TOAST, "no achievement sound")
    ReportFrame.ThankYouText.shown = true
    SpamReporterTip.scripts.OnUpdate(SpamReporterTip, 1)
    ReportFrame.ThankYouText.shown = false
    ReportFrame:Hide()
    SpamReporterTip.scripts.OnUpdate(SpamReporterTip, 1)
    check(not SpamReporterTip.shown, "the tip stayed after the window closed")

    -- a row whose chat line has expired cannot be reported (Blizzard answers RequiresChatLine): Report says so, opens
    -- nothing, and the row goes
    ns.settings.kinds.guild.autoIgnore = false   -- (the default would ignore them on sight: these check reporting)
    T.Chat("CHAT_MSG_CHANNEL", "<Some Guild> recruiting all, /w for inv", "Recruit1-Realm", nil, "Trade (Services) - City")
    T.Chat("CHAT_MSG_CHANNEL", "<Some Guild> recruiting all, /w for inv", "Recruit2-Realm", nil, "Trade (Services) - City")
    row = ns.FindRow("guild", "Recruit1-Realm")
    local opened = #T.initiated
    T.validLines[row.lineID] = false
    ns.Report(row)
    check(#T.initiated == opened and not ns.FindRow("guild", "Recruit1-Realm"), "an expired line opened a report or kept the row")
    local explained = false   -- (an achievement line may come after it)
    for n = math.max(1, #T.printed - 2), #T.printed do
        explained = explained or T.printed[n]:find("expired", 1, true) ~= nil
    end
    check(explained, "an expired line was not explained")
    -- text the player typed for the last report is still in the box: the tip says so, and the add-on leaves it alone
    row = ns.FindRow("guild", "Recruit2-Realm")
    ReportFrame.Comment.EditBox.text = "my words"
    ns.Report(row)
    SpamReporterTip.scripts.OnUpdate(SpamReporterTip, 1)
    check(SpamReporterTip.text2.text:find("last report's text", 1, true), "old details text not pointed out")
    check(ReportFrame.Comment.EditBox.text == "my words", "the add-on changed the details box")
    ReportFrame.Comment.EditBox.text = nil
    -- Blizzard refuses it: the row goes all the same (nothing more to do), not counted, not ignored, and said in chat
    local reportedBefore = ns.db.stats.reported
    T.Fire("REPORT_PLAYER_RESULT", 2, 0)
    check(not ns.FindRow("guild", "Recruit2-Realm") and ns.db.stats.reported == reportedBefore,
        "a refused report kept the row, or was counted")
    check(not ns.db.blocked["Recruit2-Realm"], "a refused report ignored the player")
    ns.settings.kinds.guild.autoIgnore = true
    check(T.printed[#T.printed]:find("did not take", 1, true), "a refused report was not explained")

    -- Ignore by hand, Not spam; the game's own ignore list is never written
    ns.Ignore("Spammy-Realm", false)
    check(ns.db.blocked["Spammy-Realm"] and not T.ignored["Spammy-Realm"], "Ignore did not ignore, or wrote the game's list")
    ns.Ignore("Whisperer-Realm", false)
    ns.NotSpam(ns.FindRow("guild", "Whisperer-Realm"))
    check(ns.db.trusted["Whisperer-Realm"] and ns.FindRow("guild", "Whisperer-Realm") == nil, "Not spam did not clear and trust")
    check(not ns.db.blocked["Whisperer-Realm"], "Not spam left them ignored")

    -- an ignored player is hidden, and not listed
    hidden = T.Chat("CHAT_MSG_CHANNEL", "LFM BRD need heals", "Spammy-Realm", nil, "Trade - City")
    check(hidden and ns.IsIgnored("Spammy-Realm"), "an ignored player was heard")

    -- a streak: two accepted reports within 2 minutes; with gold's auto-ignore off, the report itself ignores them
    ns.settings.kinds.gold.autoIgnore = false
    T.clock = T.clock + 600   -- well after the first report: a new streak
    for i, name in ipairs({ "Streak1-Realm", "Streak2-Realm" }) do
        T.Chat("CHAT_MSG_CHANNEL", "cheap gold www.s" .. i .. ".com", name, nil, "Trade - City")
        ns.Report(ns.FindRow("gold", name))
        T.Fire("REPORT_PLAYER_RESULT", 0, 0)
        T.clock = T.clock + 30
    end
    check(ns.streak == 2 and ns.db.stats.bestStreak == 2, "two reports in a row are not a streak of 2")
    check(ns.db.blocked["Streak1-Realm"] and ns.db.blocked["Streak2-Realm"], "Report did not ignore the player")
    ns.settings.ignoreOnReport = false
    T.Chat("CHAT_MSG_CHANNEL", "cheap gold www.s3.com", "Streak3-Realm", nil, "Trade - City")
    ns.Report(ns.FindRow("gold", "Streak3-Realm"))
    T.Fire("REPORT_PLAYER_RESULT", 0, 0)
    check(not ns.IsIgnored("Streak3-Realm") and ns.streak == 3, "with the setting off, Report still ignored")
    ns.settings.ignoreOnReport = true
    ns.settings.kinds.gold.autoIgnore = true
    check(ns.Callout(2) == "Double Kill!" and ns.Callout(5) == "Penta Kill!", "streak callouts wrong")
    check(T.sounds[#T.sounds] == SOUNDKIT.UI_EPICLOOT_TOAST or T.sounds[#T.sounds] == SOUNDKIT.RAID_WARNING,
        "no streak sound")

    -- chat stats: the player's own lines are sent, the rest heard, every other player kept with counts and swears
    local sent0, heard0 = ns.db.chat.sentTotal, ns.db.chat.heardTotal
    for i = 1, 10 do T.Chat("CHAT_MSG_SAY", "hello there " .. i, "Me-Realm", "Player-1-ME") end
    T.Fire("CHAT_MSG_WHISPER_INFORM", "see you", "Randy-Realm", "", "", "", "", 0, 0, "", 0, 900, "Player-1-RANDY")
    for i = 1, 4 do T.Chat("CHAT_MSG_SAY", "wtf this shit is broken", "Randy-Realm") end
    T.Chat("CHAT_MSG_YELL", "come to the class trainer, hello", "Randy-Realm")
    check(ns.db.chat.sentTotal == sent0 + 11 and ns.db.chat.sent.whisper == 1, "own messages not counted as sent")
    check(ns.db.chat.heardTotal == heard0 + 5, "heard messages not counted")
    local randy = ns.db.players["Randy-Realm"]
    check(randy and randy.t.say == 4 and randy.t.yell == 1 and randy.n == 5, "a player's counts by chat type wrong")
    check(randy.swears == 8, "swear count wrong: " .. tostring(randy.swears))
    check(#randy.recent == 3, "last messages not kept to 3")
    check(ns.Profanity("Scunthorpe class hello assassin") == 0, "ordinary words counted as swearing")
    check(ns.Talkers("ran")[1].name == "Randy-Realm", "search by name failed")
    for _, fn in ipairs(T.after) do fn() end
    check(ns.AchievementLevel(ns.ACHIEVEMENTS[14]) >= 1, "Chatterbox level 1 not earned after 10 messages: "
        .. ns.ACHIEVEMENTS[14].key)

    -- the channels by their ID: a German client's "Handel" is Trade; Trade (Local) is watched; a player-made
    -- channel (ID 0) is not
    T.Chat("CHAT_MSG_CHANNEL", "Verkaufe Gold, www.goldladen.de", "Handelbot-Realm", nil, "Handel - Sturmwind")
    check(ns.FindRow("gold", "Handelbot-Realm"), "gold spam in German Trade (Handel) was not caught")
    T.Chat("CHAT_MSG_CHANNEL", "cheap gold www.local.com", "Localbot-Realm", nil, "Trade (Local) - City")
    check(ns.FindRow("gold", "Localbot-Realm"), "gold spam in Trade (Local) was not caught")
    T.Chat("CHAT_MSG_CHANNEL", "cheap gold www.mine.com", "Custombot-Realm", nil, "mychannel")
    check(not ns.FindRow("gold", "Custombot-Realm"), "a player-made channel was watched")
    check(ns.Profanity("So eine SCHEI\195\159E, putain, joder") == 3, "German/French/Spanish swears not counted: "
        .. ns.Profanity("So eine SCHEI\195\159E, putain, joder"))
    check(ns.Profanity("con mucho gusto, une technique unique, ich fickle nicht") == 0,
        "ordinary words counted as swearing")

    -- the stats views, a player's chart and your own
    ns.ShowWindow("score")
    ns.ShowWindow("achievements")
    ns.ShowWindow("chat")
    SpamReporterWindow.scripts.OnUpdate(SpamReporterWindow, 2.5)

    -- stars: a platinum star for every 5 levels, then the group of 5 being filled
    local holder = CreateFrame("Frame")
    local stars = ns.MakeStars(holder, 11)
    local function Count(row)
        local lit, plat, dim = 0, 0, 0
        for _, slot in ipairs(row) do
            if slot.star:IsShown() then
                if slot.glow:IsShown() then plat = plat + 1
                elseif slot.star.alpha == 1 then lit = lit + 1
                else dim = dim + 1 end
            end
        end
        return plat, lit, dim
    end
    for _, slot in ipairs(stars) do
        slot.star.SetAlpha = function(self, a) self.alpha = a end
    end
    ns.ShowStars(stars, 7, 16)
    local plat, lit, dim = Count(stars)
    check(plat == 1 and lit == 2 and dim == 3, ("7 of 16: %d platinum %d gold %d dim"):format(plat, lit, dim))
    ns.ShowStars(stars, 0, 3)
    plat, lit, dim = Count(stars)
    check(plat == 0 and lit == 0 and dim == 3, "0 of 3 should be 3 dim stars")
    ns.ShowStars(stars, 16, 16)
    plat, lit, dim = Count(stars)
    check(plat == 3 and lit == 1 and dim == 0, ("16 of 16: %d platinum %d gold %d dim"):format(plat, lit, dim))
    check(ns.StarWords(7):find("1 platinum") and ns.StarWords(7):find("2 gold"), "star words wrong")
    -- every achievement fits its stars on a card, and the ladders climb
    for _, a in ipairs(ns.ACHIEVEMENTS) do
        local most = 0   -- platinum stars, then the group being filled: never both at their peak
        for plat = 0, math.floor(#a.goals / 5) do
            most = math.max(most, plat + math.min(5, #a.goals - plat * 5))
        end
        check(most <= ns.STAR_SLOTS, a.key .. ": too many stars for a card")
        for i = 2, #a.goals do
            check(a.goals[i] > a.goals[i - 1], a.key .. ": goals do not climb")
        end
    end
    check(#ns.ACHIEVEMENTS[1].goals == 15 and ns.ACHIEVEMENTS[1].goals[15] == 100000, "Spam Slayer ladder wrong")

    -- resetting the chat stats asks twice; Cancel on either keeps them; reports and earned achievements stay
    local chatLevel = ns.AchievementLevel(ns.ACHIEVEMENTS[14])
    ns.AskResetChatStats()
    check(SpamReporterConfirm:IsShown(), "no first confirmation")
    SpamReporterConfirm.cancel.scripts.OnClick(SpamReporterConfirm.cancel)
    check(not SpamReporterConfirm:IsShown() and ns.db.chat.sentTotal > 0, "Cancel reset the chat stats")
    ns.AskResetChatStats()
    SpamReporterConfirm.accept.scripts.OnClick(SpamReporterConfirm.accept)
    check(SpamReporterConfirm:IsShown() and SpamReporterConfirm.title:GetText() == "Are you sure?",
        "no second confirmation")
    check(ns.db.chat.sentTotal > 0 and next(ns.db.players), "the first Yes already reset")
    SpamReporterConfirm.accept.scripts.OnClick(SpamReporterConfirm.accept)
    check(ns.db.chat.sentTotal == 0 and ns.db.chat.heardTotal == 0 and next(ns.db.players) == nil
        and ns.PlayerCount() == 0 and ns.Day().s == 0, "the chat stats were not reset")
    check(ns.db.stats.reported > 0 and ns.AchievementLevel(ns.ACHIEVEMENTS[14]) == chatLevel and chatLevel >= 1,
        "the reset took reports or earned achievements")
    T.Chat("CHAT_MSG_SAY", "hello again", "Randy-Realm")
    check(ns.db.players["Randy-Realm"].n == 1 and ns.PlayerCount() == 1, "counting did not start over")

    -- the window opens on the Scorecard, or on the lists when new spam is waiting; a chart closes with its view
    SpamReporterWindow:Hide()
    for _, row in ipairs(ns.db.rows) do row.new = nil end
    ns.ToggleWindow()
    check(ns.WindowView() == "score", "the window did not open on the Scorecard: " .. tostring(ns.WindowView()))
    ns.ToggleWindow()
    check(ns.WindowView() == nil, "toggle did not close the window")
    T.Chat("CHAT_MSG_CHANNEL", "cheap gold www.newspam.com", "Newbot-Realm", nil, "Trade - City")
    ns.ToggleWindow()
    check(ns.WindowView() == "waiting", "new spam waiting, but the window did not open on the Waiting overview")
    -- the overview: a card for each list; clicking one opens that list
    local wv = SpamReporterWindow.waiting
    local card
    for _, c in ipairs(wv.cards) do
        if #ns.RowsOfKind(c.kind) > 0 then card = c end
    end
    check(card ~= nil, "no card shows players waiting")
    check(tonumber(card.count:GetText()) == #ns.RowsOfKind(card.kind), "a card's count is not its list's")
    card.scripts.OnClick(card)
    check(ns.WindowView() == "list" and SpamReporterWindow.list.title:GetText() == ns.KIND[card.kind].name,
        "clicking a card did not open its list")
    local today = ns.Day()
    local inHours = 0
    for h = 1, 24 do inHours = inHours + (today.hc and today.hc[h] or 0) end
    check((today.c or 0) > 0 and inHours == today.c, "the catches by hour do not add up to today's catches")
    ns.ShowWindow("waiting")
    ns.ShowWindow("chat")
    local chat = ns.ViewFrame("chat")
    chat.detail:Show()
    chat.scripts.OnHide(chat)
    check(not chat.detail:IsShown(), "a player's chart stayed open after its view closed")

    -- Blue Post: a message from Blizzard staff (the GM flag) earns it, once
    T.Chat("CHAT_MSG_WHISPER", "Hello, this is Game Master Bob.", "Bob-Realm", nil, nil, "GM")
    for _, fn in ipairs(T.after) do fn() end
    local blue
    for _, a in ipairs(ns.ACHIEVEMENTS) do if a.key == "bluepost" then blue = a end end
    check(ns.db.stats.bluePosts >= 1 and ns.AchievementLevel(blue) == 1, "a GM whisper did not earn Blue Post")

    -- All Hail the King: Asmongold in any form; each message counts once, yours too
    for _, s in ipairs({ "asmon", "Asmongold", "did you see ASMONGOLD's stream", "@asmongold lol", "asmonbald",
            "azmon", "assmon", "asmoon", "4smon", "asm0n", "watching zackrawrr", "zack rawrr live" }) do
        check(ns.TalksAboutTheKing(s), "not counted as talking about Asmongold: " .. s)
    end
    for _, s in ipairs({ "has money", "a chasmon", "plasmon", "salmon", "jack", "zack is here", "mon" }) do
        check(not ns.TalksAboutTheKing(s), "counted as talking about Asmongold: " .. s)
    end
    local king
    for _, a in ipairs(ns.ACHIEVEMENTS) do if a.key == "king" then king = a end end
    local before = ns.db.stats.kingMentions or 0
    T.Chat("CHAT_MSG_CHANNEL", "did you see Asmongold's stream? asmon was raging", "Viewer-Realm", nil, "General - City")
    T.Chat("CHAT_MSG_SAY", "ASMON's take is wild", "Me-Realm", "Player-1-ME")
    T.Chat("CHAT_MSG_SAY", "he has money", "Viewer-Realm")
    for _, fn in ipairs(T.after) do fn() end
    check(ns.db.stats.kingMentions == before + 2, "Asmongold mentions counted wrong: " .. tostring(ns.db.stats.kingMentions))
    check(ns.AchievementLevel(king) == 1, "the first Asmongold mention did not earn All Hail the King")
    check(ns.AchievementText(king, 1) == "Hear someone talk about Asmongold." and
        ns.AchievementText(king, 5) == "Hear Asmongold talked about 5 times.", "All Hail the King's text is wrong")

    -- the resize grip keeps the size the player chose, never below the smallest
    SpamReporterWindow:SetSize(1000, 700)
    SpamReporterWindow.grip.scripts.OnMouseUp(SpamReporterWindow.grip)
    check(ns.settings.window and ns.settings.window.w == 1000 and ns.settings.window.h == 700,
        "the window's size was not kept")

    -- the layout check goes through every view and comes back to the one that showed
    ns.ShowWindow("settings")
    ns.LayoutCheck()
    local guard = 0
    while #T.after > 0 and guard < 100 do
        guard = guard + 1
        local fns = T.after
        T.after = {}
        for _, fn in ipairs(fns) do fn() end
    end
    check(ns.db.layout and ns.db.layout.problems and ns.WindowView() == "settings",
        "the layout check did not finish, or did not come back to Settings")
    check(not SpamReporterToast.preview, "the layout check left its sample pop-up up")
    T.Chat("CHAT_MSG_WHISPER", "hey, join our guild! new leveling guild", "Whisperer-Realm")
    check(ns.FindRow("guild", "Whisperer-Realm") == nil, "a trusted player was caught again")

    -- Clear: the row goes with no action, and the sender is listed again on the next spam
    -- (gold auto-ignores by default, and an ignored player is not heard again: off for these tests)
    ns.settings.kinds.gold.autoIgnore = false
    T.Chat("CHAT_MSG_CHANNEL", "cheap gold www.c.com", "Clearme-Realm", nil, "Trade - City")
    ns.ClearRow(ns.FindRow("gold", "Clearme-Realm"))
    check(ns.FindRow("gold", "Clearme-Realm") == nil and not ns.db.trusted["Clearme-Realm"], "Clear did not clear, or trusted")
    T.Chat("CHAT_MSG_CHANNEL", "cheap gold www.c.com again", "Clearme-Realm", nil, "Trade - City")
    check(ns.FindRow("gold", "Clearme-Realm"), "a cleared sender was not listed again")
    -- the row's X and its right-click menu
    ns.ShowWindow("list")
    local menuRow = ns.FindRow("gold", "Clearme-Realm")
    MenuUtil.CreateContextMenu({ row = menuRow }, function() end)

    -- the timers next to the name, and the auto-clear 24 hours after the player's last message
    check(ns.Duration(45) == "45s" and ns.Duration(845) == "14m 05s" and ns.Duration(8040) == "2h 14m"
        and ns.Duration(97200) == "1d 3h", "Duration formats wrong: " .. ns.Duration(845))
    local old = ns.FindRow("gold", "Clearme-Realm")
    check(ns.RowClearsIn(old) == 24 * 3600, "a new row does not clear in 24 hours")
    SpamReporterWindow.scripts.OnUpdate(SpamReporterWindow, 1.5)
    T.clock = T.clock + 23 * 3600
    T.Chat("CHAT_MSG_CHANNEL", "cheap gold www.d.com", "Fresh-Realm", nil, "Trade - City")
    for _, tick in ipairs(T.tickers) do tick() end
    check(ns.FindRow("gold", "Clearme-Realm"), "a row cleared before its 24 hours")
    T.clock = T.clock + 3600 + 1
    for _, tick in ipairs(T.tickers) do tick() end
    check(ns.FindRow("gold", "Clearme-Realm") == nil, "a row did not clear after 24 hours")
    check(ns.FindRow("gold", "Fresh-Realm"), "a 1-hour-old row cleared with an old one")
    check(ns.db.log[#ns.db.log].action == "auto-cleared", "auto-clear was not logged")
    ns.settings.clearHours = 1
    ns.ExpireRows()
    check(ns.FindRow("gold", "Fresh-Realm") == nil, "a shorter clear time did not clear at once")
    ns.settings.clearHours = 24
    ns.ShowWindow("settings")
    ns.settings.kinds.gold.autoIgnore = true

    -- settings: set gold to "allow" and it goes through
    ns.settings.kinds.gold.action = "allow"
    hidden = T.Chat("CHAT_MSG_CHANNEL", "cheap gold www.y.com", "Goldbot2-Realm", nil, "Trade - City")
    check(not hidden and ns.FindRow("gold", "Goldbot2-Realm") == nil, "gold set to allow was still caught")
    ns.settings.kinds.gold.action = "queue"

    -- auto-unignore: off the list unignoreHours after being ignored; with the setting off, never
    check(ns.settings.autoUnignore == true and ns.settings.unignoreHours == 48, "auto-unignore defaults wrong")
    ns.Ignore("Expiring-Realm", false)
    T.clock = T.clock + 47 * 3600
    ns.ExpireIgnores()
    check(ns.db.blocked["Expiring-Realm"], "unignored before its 48 hours")
    ns.settings.autoUnignore = false
    T.clock = T.clock + 2 * 3600
    ns.ExpireIgnores()
    check(ns.db.blocked["Expiring-Realm"], "unignored with auto-unignore off")
    ns.settings.autoUnignore = true
    for _, tick in ipairs(T.tickers) do tick() end
    check(not ns.db.blocked["Expiring-Realm"] and ns.db.log[#ns.db.log].action == "auto-unignored",
        "not unignored after 49 hours")
    hidden = T.Chat("CHAT_MSG_SAY", "hello again everyone", "Expiring-Realm")
    check(not hidden, "an unignored player is still hidden")
    ns.settings.unignoreHours = 1
    ns.Ignore("Short-Realm", false)
    T.clock = T.clock + 3601
    ns.ExpireIgnores()
    check(not ns.db.blocked["Short-Realm"], "the unignore hours setting is not used")
    ns.settings.unignoreHours = 48

    local earned, total = ns.AchievementCount()
    check(earned >= 3 and total > 60, "achievement stars counted wrong: " .. earned .. "/" .. total)
    return #ns.db.log
    '''
    try:
        n = L.execute("return function(...) " + flow + " end")(ns)
        print("whole add-on: ran, %d log entries" % n)
    except lua51.LuaError as e:
        fails.append("whole add-on: " + str(e))

    for f in fails:
        print("FAIL: " + f)
    print("%d failures" % len(fails))
    sys.exit(1 if fails else 0)


if __name__ == "__main__":
    main()
