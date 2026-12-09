# Chat Spam Reporter

**For WoW Forever.** Chat Spam Reporter catches chat spam, keeps lists of the players who sent it, and walks you through reporting each one with Blizzard's own report window.

## How reporting works

Add-ons cannot send reports, and they cannot fill in anything in Blizzard's report window: a reason or a detail set by an add-on makes the game refuse the report. So Chat Spam Reporter does everything up to that point:

- **Report** opens Blizzard's window for the exact chat line.
- A small helper beside it lists the three clicks (the reason, the details, Report) and outlines the next one.
- **Copy** selects the spam message for Ctrl+C, so you can paste it into the details box if you want to.
- **Report next** moves on to the next player waiting.

Once Blizzard takes a report, the player can be ignored too, so one Report does both.

## What it catches

| Kind | Default |
| --- | --- |
| Scams & phishing | listed for reporting, auto-ignore |
| Gold selling | listed for reporting, auto-ignore |
| Real-money services | listed for reporting, auto-ignore |
| Boosting ads (for gold) | hidden, auto-ignore; listed only when flooding, in the wrong channel or whispered unasked |
| Crafting & services | the same |
| Guild recruitment | the same |
| Group ads (LFG/LFM) | the same |
| Repeated text | listed (the same text 3 times in 3 minutes), auto-ignore |

Every kind can be set to *List for reporting*, *Hide only* or *Let through*, with its own auto-ignore and flood rule. An ad in the right channel is allowed, and reporting it would be a false report. Friends, guild members, your group, Blizzard staff and anyone you mark *Not spam* are never caught. Detection is cautious on purpose: a false report hurts a real player.

It reads chat in English, German, Spanish and French.

## Also in the window

- **Waiting to be reported:** a card for each list and a chart of today's catches by hour. Click a card to open its list.
- **Ignores on all your characters:** Chat Spam Reporter keeps its own ignore list for the whole account and leaves the game's short list alone. Ignores end on their own after 48 hours, or whatever you set.
- **Scorecard, chat stats and achievements:** your reports, your chat and the players you hear, and leveled achievements with stars.
- **Global stats:** players on your realm who run Chat Spam Reporter find each other through a hidden channel. The Scorecard shows the downloads, who is online (click a name to whisper them) and everyone's reports and spam caught. Each copy shares only its version and its own totals, never chat. You can turn it off.
- **Share with your friends:** a button with the link to this page, ready to copy.
- A resizable window, and a minimap button that shows how many players are waiting.

## Commands

- `/srep` opens the window (also the minimap button).
- `/srep settings`, `/srep log`, `/srep score`, `/srep chat`, `/srep achievements`
- `/srep next` reports the next player waiting.

## Source and bug reports

The source is on GitHub: https://github.com/HardR1176/SpamReporter (GPL-3.0). Bug reports and ideas are welcome there or in the comments.
