# SpamReporter

A World of Warcraft add-on for WoW Forever. It catches chat spam (gold sellers, boosting, real-money trading, scam
links, floods of the same ad) and keeps a list of reports waiting. You send each one yourself with Blizzard's own report
window, already filled in for that chat line.

Add-ons cannot send reports themselves: Blizzard keeps `C_ReportSystem.SendReport` for its own code. SpamReporter only
opens the window, the same way Blizzard's chat "report" link does, and you press Send.

## Status

0.1.0-beta1 is a probe build. It checks in game that the report window opens from an add-on, how long a chat line can
still be reported, and whether chat text is readable to add-ons. It hides and sends nothing.

Commands: `/srep` (summary), `/srep lines`, `/srep open [n]`, `/srep guid [n]`, `/srep taint`, `/srep reset`.

## Build

```
python build.py            # check: ASCII, CRLF, Lua 5.1 compile, TOC
python build.py install    # check, then install to the game's AddOns\SpamReporter
```
