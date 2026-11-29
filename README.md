# pLeague

A native macOS app for following the Premier League: today's fixtures, live scores and scorers, a desktop widget, and a live ticker in the menu bar.

Built with SwiftUI and WidgetKit. No accounts, no API keys, no third-party dependencies.

<p align="center">
  <img src="docs/screenshot.png" width="460" alt="pLeague showing Matchweek 12 on today's games: a spotlight card for Arsenal v Man City counting down to kickoff, full-time results with each club's kit on the row edges, and Fulham v Bournemouth expanded to show its scorers, half-time score and attendance">
</p>

## Features

**Today first.** The window opens on today's games. A matchday strip switches between each day of the matchweek or the whole week. If there are no games today, it opens on the next matchday instead.

**Live, without hammering the API.** Live games refresh every 30 seconds, and the match clock keeps ticking between refreshes. Stoppage time reads as broadcasters show it (45+2', 90+4').

**Spotlight.** The live game, or the next kickoff with a countdown, sits at the top with a 90-minute progress rail.

**Goals.** When a goal goes in, the scoring club's kit sweeps across the fixture, the scoreboard punches, and a macOS notification names the scorer.

**Scorers.** Live games show who scored under each team. Click any finished game to see its scorers, half-time score, kickoff, ground and attendance.

**Kit swatches.** Each fixture carries both clubs' real home kits, stripes included, instead of generic team colours.

**Widget.** Small, medium and large desktop widgets. The small one features the live game or the next kickoff; the larger ones list the matchweek.

**Menu bar ticker.** The live score (`BHA 0-1 NEW 83'`) sits in the menu bar, cycling between games when several are on. Click it for the whole week. It keeps running after the window is closed.

## Requirements

- macOS 15 or later
- Xcode 16 or later (the project uses synchronized folders)

## Getting started

1. Clone the repo and open `PremierLeague.xcodeproj`.
2. Select the **PremierLeague** target, open **Signing & Capabilities**, and choose your own team for both the app and the **PremierLeagueWidget** target. If you change the bundle identifiers, keep the widget's as a child of the app's (for example `com.you.PremierLeague.Widget`).
3. Run the **PremierLeague** scheme.
4. To add the widget, right-click the desktop, choose **Edit Widgets**, and search for "Premier League". macOS lists it only after the app has launched once with valid signing.

The app asks for notification permission on first launch so it can tell you about goals.

## Keyboard shortcuts

| Shortcut | Action |
| --- | --- |
| ⌘[ / ⌘] | Previous / next matchweek |
| ⌘T | Back to today (or the next matchday) |
| ⌘R | Refresh |
| ← / → | Move between days when the matchday strip has focus |
| ⇧⌘G | Simulate a goal (debug builds only) |

## How it works

### Data

The app reads the public JSON API behind premierleague.com:

| Endpoint | Used for |
| --- | --- |
| `/api/v1/competitions/8/seasons/{season}/matchweeks/{n}/matches` | Fixtures, scores, live clock, status |
| `/api/v1/matches/{id}/events` | Goals with minute, type and player ID |
| `/api/v1/matches/{id}/lineups` | Player names for those IDs |

Club crests load from `resources.premierleague.com`.

There is no "current matchweek" endpoint, so the app finds it: a week counts as over once nothing in it is live and about 18 hours have passed since its last kickoff. A binary search over weeks 1 to 38 finds the first week that isn't over (about five requests), and the answer is remembered so later launches usually need one or two. Rearranged fixtures played weeks away from the rest of their round are ignored, so one postponed game can't pin the app to an old week.

The season and competition are constants at the top of `Shared/PremierLeagueAPI.swift`.

### Polling

The fixtures endpoint is cached upstream for 30 seconds, so polling faster gains nothing. The app adapts its interval to what's happening:

| Situation | Interval |
| --- | --- |
| A game is live, or past kickoff but not yet marked live | 30 seconds |
| A kickoff is within 15 minutes | Wakes at kickoff |
| Nothing happening | 15 minutes |
| A request failed | Backs off 30s, 60s, 120s... up to 10 minutes |

Scorers are fetched only for live games (each poll), or once when you open a finished game. Lineups are fetched once per match.

### Live clock

The feed's clock lags the real match and only moves when a fresh response lands. The app anchors each live clock to the moment the feed reported a new minute and runs it forward locally, capped at three minutes ahead so a stalled feed can't drift far.

### Widget

WidgetKit limits how often widgets refresh themselves, so on its own the widget updates every two minutes during live games and hourly otherwise. While the app is running, every change it sees is pushed to the widget straight away; those reloads don't count against the widget's budget.

## Project structure

```
PremierLeague/           App target
  PremierLeagueApp.swift   Window, menu bar extra, debug commands
  MatchweekModel.swift     Polling, live clocks, goal detection, scorers
  ContentView.swift        Header, list, interactive rows
  DayStrip.swift           Matchday selector
  Spotlight.swift          Featured match card and progress rail
  MenuBar.swift            Menu bar label and panel
  GoalNotifier.swift       Goal notifications
PremierLeagueWidget/     Widget extension
Shared/                  Compiled into both targets
  PremierLeagueAPI.swift   API client and current-matchweek search
  Models.swift             Decoding for fixtures, events and lineups
  FixtureRow.swift         Fixture row and scoreboard
  LiveViews.swift          Live clock, countdown, goal banner
  Theme.swift              Colours, type, club kits
Config/                  Entitlements and widget Info.plist
```

Club kit colours and patterns live in `Shared/Theme.swift`. A club that isn't listed (after promotion, say) falls back to grey with the first three letters of its name until you add it.

## Disclaimer

This is an unofficial personal project. It is not affiliated with, endorsed by, or connected to the Premier League. Match data, club names and crests belong to their respective owners and are loaded from the Premier League's public website endpoints, which may change or stop working at any time.

## License

MIT. See [LICENSE](LICENSE). The license covers this app's source code only, not the Premier League's data, club names or crests.

## Author

Ahmed Tolba
