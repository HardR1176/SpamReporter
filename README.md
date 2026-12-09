# Chat Spam Reporter

On CurseForge as Chat Spam Reporter: https://www.curseforge.com/wow/addons/chat-spam-reporter (the name SpamReporter
was taken there). Its folder, saved settings and `/srep` keep the name SpamReporter.

A World of Warcraft add-on for WoW Forever. It catches chat spam and keeps lists of the players who sent it, one list
per kind of spam. You decide who to report, and send each report yourself with Blizzard's own report window, already
opened for that chat line.

Add-ons cannot send reports: Blizzard keeps `C_ReportSystem.SendReport` for its own code. Add-ons cannot fill in
anything in Blizzard's window either: a reason, a detail or even text in the details box set by an add-on makes the game
refuse the report. So Chat Spam Reporter opens the window and shows a small box beside it listing the three clicks (the
reason, Inappropriate Communication; the details, Spam and Advertisement; Report) with an outline on the next one. The
message is there to copy if you want it in the details box: press Copy, then Ctrl+C, click the details box, Ctrl+V.

## What it catches

| Kind | Default |
| --- | --- |
| Scams & phishing | listed for reporting, auto-ignore |
| Gold selling | listed for reporting, auto-ignore |
| Real-money services (boosts or accounts for real money) | listed for reporting, auto-ignore |
| Boosting ads (for gold) | hidden, auto-ignore; listed only when flooding, in the wrong channel or whispered unasked |
| Crafting & services | the same |
| Guild recruitment | the same |
| Group ads (LFG/LFM) | the same |
| Repeated text | listed (the flood rule: the same text 3 times in 3 minutes), auto-ignore |

Every kind can be set to "List for reporting", "Hide only" or "Let through", with its own auto-ignore and its own flood
rule. An ad in the right channel is allowed, and reporting it would be a false report. Friends, guild members, your
group, Blizzard staff and anyone you mark "Not spam" are never caught. Detection stays cautious on purpose: a false
report hurts a real player.

It reads English, German, Spanish and French, with or without accents, whatever language your game is in: the
channels are known by their ID, not their translated name. The window itself is in English.

## Using it

- "Waiting to be reported" (the header of the lists) opens the overview: a card for each list with how many players
  wait, how many were caught today and the newest one, and a chart of today's catches by hour. Click a card for its
  list.
- The minimap button shows how many players wait and glows when new spam is caught. Left-click: the lists.
  Right-click: settings. Drag to move it.
- Each row has **Report**, **Ignore** and a small **X** (clear with no action; they are listed again if they spam
  again). Right-click a row for **Not spam**.
- Next to each name: how old the spam is and when the row clears itself, 24 hours after the player's last message
  (adjustable, 1 to 72 hours).
- "Report next" opens the next player's report; after you send one, the box beside Blizzard's window offers the next.
- Once Blizzard takes a report, the player is ignored too (a setting), so one Report does both.
- Ignores work on all your characters: the add-on keeps its own ignore list for the whole account and hides those
  players' messages everywhere. The game's own ignore list (short, one per character) is left alone. Ignores end on
  their own after 48 hours (a setting: 1 to 168 hours, or never). "Not spam" takes a player off it.
- Commands: `/srep` (the lists), `/srep settings`, `/srep log`, `/srep next`, `/srep minimap`, `/srep score`,
  `/srep chat`, `/srep achievements`.

## Your stats

Under "Your stats" in the window:

- **Scorecard**: on top, in blue, the global numbers: everyone with the add-on (see Community below). Then yours:
  reports Blizzard accepted (only those count), today, best streak, ignored, caught, best day, Not spam, cleared,
  clean sweeps, and reports by kind of spam. Report spammers within 2 minutes of each other for a streak: Double
  Kill, Triple Kill, and on, with a pop-up.
- **Chat stats**: what you sent and heard in every kind of chat (say, yell, whispers, party, guild, Trade, ...), on
  all your characters. Every player you have heard, with a search: click one for their chart (a bar for each kind of
  chat, in its chat color), their swear words, when you first and last heard them and their last messages.
  "Your chart" shows yours. The 2,000 players heard most recently are kept.
- **Achievements**: each has up to 15 levels (10, 25, 50, 100, 250, ...): a gold star for each level reached, and
  every 5 gold stars become a platinum one. An experience bar shows the way to the next level; hover a card for
  every level and when you reached it. They are for reporting, for fair play (Not spam and Clear count too), for
  chatting and for listening.

The window opens on your Scorecard, or on the Waiting overview when new spam is waiting. Drag its bottom right corner to make
it bigger; it keeps the size. Settings has a Reset for the chat
stats (it asks twice); your reports, scorecard and earned achievements stay.

## License

GPL-3.0, the same as Endless Map: see LICENSE.

## Build and test

```
python build.py              # check: ASCII, CRLF, Lua 5.1 compile, TOC
python build.py install      # check, then install to the game's AddOns\SpamReporter
python build.py package      # check, then make out/SpamReporter-Forever-<version>.zip (the upload, with LICENSE)
python tests/run_tests.py    # detection cases and a run of the whole add-on on Lua 5.1
```

In the game, `/srep layout` goes through every view of the window and reports any text that overlaps, is cut off or
goes past an edge, and any achievement icon that does not load (in chat, and in SpamReporterDB.layout after /reload).

## Releasing

Set `## Version` in the TOC, add its `## <version>` section to CHANGELOG.md, commit, then push a tag:

```
git tag -a v0.1.2 -m "Chat Spam Reporter 0.1.2"
git push origin main v0.1.2
```

The Release workflow (.github/workflows/release.yml) then runs the tests, builds the zip, publishes the GitHub Release
and uploads the zip to CurseForge for the game version the TOC names. A tag with a "-" (v0.2.0-beta1) goes out as a
pre-release and a CurseForge beta. Run it by hand from the Actions tab with "upload" unticked for a smoke test that
sends nothing. It needs the Actions secret CURSEFORGE_API_TOKEN (a CurseForge API token).

## Community

Copies of the add-on on one realm find each other through a hidden chat channel of their own (ChatSpamReporter; betas
use ChatSpamReporterBeta and never mix with releases) and pass add-on messages there: a hello every 5 minutes with the
copy's version and its own player's totals, and, for a player who just logged in, one copy relays everyone the
community knows (one message a second, pausing when the game says it is too fast). Downloads counts every copy ever
heard, one per account; Online now, the ones heard in the last 12 minutes. Messages are scrambled and carry a check
code, so hand-typed ones are ignored; it is not encryption. No chat and no other player's name is ever sent. The
window's top line shows the counts, and "Share with your friends" offers the CurseForge link to copy. Settings: "Join
the community" and "Tell me when a newer version is out".
