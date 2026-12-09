# Changelog

## 0.1.6

- **Settings reset to the tested ones, once.** Every kind of spam now auto-ignores its sender, and one flood rule
  counts for all of them: the same text 3 times in 3 minutes (was 5). Rows clear after 24 hours and ignores end after
  48. This update sets them for everyone, once; change them in Settings afterwards and they stay. What each kind
  does (list, hide or let through) is kept.

## 0.1.5

- **Big numbers are made short** on the Scorecard and the line at the top of the window: 12.34K, 987.65M, 1.50B
  (below 10,000 they stay whole). The mouse over a tile shows its full number; over the top line, all of them.

## 0.1.4

- **Global stats.** Players on your realm who run Chat Spam Reporter find each other through a hidden chat channel.
  The Scorecard now opens with everyone's numbers, in blue: Downloads (every player ever heard; all the characters on
  one account count once), Online now (click a name to whisper them), and everyone's reports, spam caught and
  ignores. The line at the top of the window shows them too. When you log in, a player online passes on everyone the
  community knows, so the count includes players you have never been online with. It all goes quietly, a small
  message every few minutes, and the messages are scrambled so hand-typed fakes are ignored. Each copy shares only
  its version and its own player's totals, never chat or the players they report. Turn it off in Settings.
- **A newer version** run by someone in the community gets a line in chat, once a session (can be turned off).
- **Share with your friends**: a button at the top of the window with the link to the CurseForge page, ready to copy.

## 0.1.3

- **A reported player leaves the list**, whatever Blizzard answers: there is nothing more to do about them. If
  Blizzard does not take the report, chat says why.
- **A message too old to report** (the game has let go of its chat line) is no longer sent to Blizzard's window,
  which always refused it ("requires chat line"). Report says so and the row goes. Such rows are marked in the list.
- **Ignores no longer use the game's ignore list.** It is short and belongs to one character, and it filled up.
  Chat Spam Reporter keeps its own ignore list for all your characters and hides those players' messages, as
  before. The names it put on your characters' game ignore lists come back off them, once on each character.
- **Ignores end on their own** after 48 hours, so the list does not grow forever. In Settings you can pick 1 to 168
  hours, or turn it off.

## 0.1.2

- New achievement, **All Hail the King**: hear Asmongold talked about in chat, in any form (asmon, asmongold,
  @asmongold, zackrawrr and the like). Twelve levels, from the first mention to 10,000.

## 0.1.1

- The add-on is now called **Chat Spam Reporter** in the game (the AddOns list, its window, chat and tooltips), the
  same as on CurseForge. Its folder, saved settings and `/srep` stay the same, so nothing needs setting up again.

## 0.1.0

The first release, for WoW Forever.

- **Catches chat spam** in eight kinds: scams and phishing, gold selling, real-money services, boosting ads, crafting
  and services, guild recruitment, group ads, and repeated text. Each kind can list its senders for reporting, only hide
  them, or let them through, with its own auto-ignore and flood rule. Reads English, German, Spanish and French.
- **Waiting to be reported:** an overview with a card for each list and a chart of today's catches by hour. Click a
  card to open its list.
- **Reporting with Blizzard's own window:** Report opens it for that chat line, and a helper beside it walks you
  through the three clicks. Its Copy button selects the message for Ctrl+C, so you can paste it into the details box.
  Add-ons cannot send reports or fill in Blizzard's window, so you send each report yourself.
- **Ignores on all your characters:** SpamReporter keeps its own ignore list for the account, beyond the game's short
  one for each character.
- **Chat stats and achievements:** a scorecard, your chat and the players you hear, and leveled achievements with
  stars.
- The window can be resized. The minimap button shows how many players are waiting.
