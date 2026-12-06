# SpamReporter

A World of Warcraft add-on for WoW Forever. It catches chat spam and keeps lists of the players who sent it, one list
per kind of spam. You decide who to report, and send each report yourself with Blizzard's own report window, already
opened for that chat line.

Add-ons cannot send reports: Blizzard keeps `C_ReportSystem.SendReport` for its own code. Add-ons cannot fill in
anything in Blizzard's window either: a reason, a detail or even text in the details box set by an add-on makes the game
refuse the report. So SpamReporter opens the window and shows a small box beside it listing the three clicks (the
reason, Inappropriate Communication; the details, Spam and Advertisement; Report) with an outline on the next one. The
message is there to copy if you want it in the details box: click it, Ctrl+C, click the details box, Ctrl+V.

## What it catches

| Kind | Default |
| --- | --- |
| Scams & phishing | listed for reporting, auto-ignore |
| Gold selling | listed for reporting, auto-ignore |
| Real-money services (boosts or accounts for real money) | listed for reporting |
| Boosting ads (for gold) | hidden; listed only when flooding, in the wrong channel or whispered unasked |
| Crafting & services | the same |
| Guild recruitment | the same |
| Group ads (LFG/LFM) | the same |
| Repeated text | listed (the flood rule: the same text 3 times in 5 minutes) |

Every kind can be set to "List for reporting", "Hide only" or "Let through", with its own auto-ignore and its own flood
rule. An ad in the right channel is allowed, and reporting it would be a false report. Friends, guild members, your
group, Blizzard staff and anyone you mark "Not spam" are never caught. Detection stays cautious on purpose: a false
report hurts a real player.

## Using it

- The minimap button shows how many players wait and glows when new spam is caught. Left-click: the lists.
  Right-click: settings. Drag to move it.
- Each row has **Report**, **Ignore** and a small **X** (clear with no action; they are listed again if they spam
  again). Right-click a row for **Not spam**.
- Next to each name: how old the spam is and when the row clears itself, 24 hours after the player's last message
  (adjustable, 1 to 72 hours).
- "Report next" opens the next player's report; after you send one, the box beside Blizzard's window offers the next.
- Commands: `/srep` (the lists), `/srep settings`, `/srep log`, `/srep next`, `/srep minimap`.

## Build and test

```
python build.py              # check: ASCII, CRLF, Lua 5.1 compile, TOC
python build.py install      # check, then install to the game's AddOns\SpamReporter
python tests/run_tests.py    # detection cases and a run of the whole add-on on Lua 5.1
```
