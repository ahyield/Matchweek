# Matchweek

A calm, native macOS app for following the Premier League: today's games, live scores and scorers, desktop widgets, and a live ticker in the menu bar.

Built with SwiftUI and WidgetKit. No accounts, no API keys, no third-party code.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshot-dark.png">
    <img src="docs/screenshot.png" width="460" alt="Matchweek showing Matchweek 12: a day bar with Friday, Saturday and Today, Saturday's results as compact rows, Arsenal 1–2 Man City live in the raised spotlight card with its scorers and goal ticks, and today's full-time results in a grouped list">
  </picture>
</p>

## Features

**Liquid Glass, used the way Apple intends.** Controls float as glass: the toolbar capsules, the day bar, popovers and widgets. Content stays solid: each day is a quiet grouped list, scores sit on one black plate, live play is the only thing in red, and each club is a small muted dot in its kit colour.

**Today first.** The window opens sized to the whole matchweek, with today selected and softly highlighted. The day bar floats as a glass capsule at the bottom of the window and jumps between matchdays, and the list fades softly under the toolbar as you scroll. Days that are finished collapse to compact results.

**Your club.** Pick a club and its games get the spotlight, the menu bar, the small widget and goal alerts.

**Spotlight.** The one raised card: your club's game, else the only live game, else the next kickoff with a countdown. It shows scorers and a 90-minute rail with each goal marked.

**Live, without hammering the API.** Live games refresh every 30 seconds and the match clock keeps ticking between refreshes. Stoppage time reads as broadcasters show it (45+2′, 90+4′). If the feed goes quiet for a minute, live marks turn grey and the clock stops, so stale scores never look current.

**Goals.** A frosted veil wipes across the fixture from the scoring side with the scorer's name, then the new score lands on the plate with a small punch.

**Match details.** Click any game for a goal timeline (home goals above the line as filled dots, away goals below as open dots), the half-time score, kickoff, attendance and ground.

**Notifications.** Score in the title, scorer in the body ("Goal, Szoboszlai 5′. Liverpool lead."). Kick-off, half-time and full-time alerts for your club. Each match is its own thread.

**Menu bar.** One line of text: a fresh goal first, then your club, then whichever game is live. Click it for the whole week in date order, with today's games at the bottom on a soft highlight. It keeps running after the window closes.

**Widgets.** Small, medium and large, in the same visual language. Tapping a match opens it in the app.

**Settings.** Your club, light or dark appearance, open at login, which goals alert you, and what the menu bar shows.

## Requirements

- macOS 15 or later
- Xcode 16 or later (the project uses synchronized folders)

## Getting started

1. Clone the repo and open `Matchweek.xcodeproj`.
2. Select the **Matchweek** target, open **Signing & Capabilities**, and choose your own team for both the app and the **MatchweekWidget** target. The shared app group (`<team id>.com.ahyield.matchweek`) is built from your team automatically. If you change the bundle identifiers, keep the widget's as a child of the app's (for example `com.you.Matchweek.Widget`).
3. Run the **Matchweek** scheme. On first launch it offers to pick your club.
4. To add a widget, right-click the desktop, choose **Edit Widgets**, and search for "Matchweek". macOS lists it only after the app has launched once with valid signing.

Notification permission is requested once you pick a club or turn goal alerts on.

## Install

To put Matchweek in `/Applications` (so Spotlight, Raycast and Launchpad find it), run:

```
./scripts/install.sh
```

It builds a universal Release version, replaces the installed copy and relaunches it. Run it again after pulling changes to update. Settings and your club are kept, because they live in the shared app group, not in the app.

## Keyboard shortcuts

| Shortcut | Action |
| --- | --- |
| ⌘T | Back to this week |
| ⌘R | Refresh |
| ⌘1 … ⌘7 | Jump to a day |
| ↑ / ↓ | Move between games |
| Return or Space | Open or close a game's details |
| Esc | Clear the selected game |
| ⌘C | Copy the selected score |
| ⌘, | Settings |
| ⌘O | Open the window (from the menu bar) |
| ⇧⌘G | Simulate a goal (debug builds only) |

## How it works

### Data

The app reads the public JSON API behind premierleague.com:

| Endpoint | Used for |
| --- | --- |
| `/api/v1/competitions/8/seasons/{season}/matchweeks/{n}/matches` | Fixtures, scores, live clock, status |
| `/api/v1/matches/{id}/events` | Goals with minute, type and player ID |
| `/api/v1/matches/{id}/lineups` | Player names for those IDs |
| `/api/v1/matches/{id}/timeline` | When each half kicked off, for the live clock |

There is no "current matchweek" endpoint, so the app finds it: a week counts as over once nothing in it is live and about 18 hours have passed since its last kickoff. A binary search over weeks 1 to 38 finds the first week that isn't over (about five requests), and the answer is remembered in the shared app group so later launches, and the widget, usually need one or two. Rearranged fixtures played weeks away from the rest of their round are ignored, so one postponed game can't pin the app to an old week.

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

The feed's clock lags the real match by a minute or two and only moves when a fresh response lands. So the app reads the moment each half actually kicked off from `/api/v1/matches/{id}/timeline` (one request per half) and counts the minute locally, like a broadcast clock: it ticks over on the real minute everywhere, including the menu bar. Until the timeline has the kick-off, it falls back to the feed's minute, run forward at most three minutes.

### Widget

WidgetKit limits how often a widget reloads, so the widget doesn't spend reloads on the clock. Each reload lays out the next 20 minutes as timeline entries, one per minute, timed to the half's real kick-off, so the minute ticks over on time between reloads. Scores reload every 5 minutes during live games, every 2 minutes while a kickoff is due, and hourly otherwise. While the app is running it also reloads the widget the moment something real changes (a goal, a kick-off, half-time, full time or a red card), but never just for a ticking minute, so the budget lasts the whole match. Tapping a match opens it in the app with its details showing. The widget reads your club and the last known matchweek from the shared app group. It always follows your Mac's appearance, because macOS draws widgets itself.

## Project structure

```
Matchweek/                App target
  MatchweekApp.swift        Window, Settings, menu bar extra, Matchweek menu
  MatchweekModel.swift      Polling, live clocks, goals, spotlight rules, ticker
  ContentView.swift         Toolbar, header, day groups, rows, states
  DayStrip.swift            Day bar (jump bar)
  Spotlight.swift           Spotlight card and progress rail
  WeekPicker.swift          Season grid popover
  MenuBar.swift             Menu bar label and popover
  SettingsView.swift        General, Notifications and Menu Bar settings
  ClubPicker.swift          "Pick your club" sheet
  GoalNotifier.swift        Notification copy and threading
  AppIcon.icon              App icon (Icon Composer: default, dark, tinted)
MatchweekWidget/          Widget extension
Shared/                   Compiled into both targets
  PremierLeagueAPI.swift    API client and current-matchweek search
  Models.swift              Decoding for fixtures, events and lineups
  ScorePlate.swift          The score plate
  FixtureRow.swift          Regular and compact rows, goal timeline
  LiveViews.swift           Live clock, countdown, goal banner
  Theme.swift               Colours, type, club kits, surfaces
  AppSettings.swift         Shared settings and app group
  Fonts/                    Geist (Light, Regular, Medium, SemiBold)
Config/                   Entitlements and Info.plists
```

Club kit colours (used for the club dots) live in `Shared/Theme.swift`. A club that isn't listed (after promotion, say) falls back to grey with the first three letters of its name until you add it.

## Disclaimer

This is an unofficial personal project. It is not affiliated with, endorsed by, or connected to the Premier League. Match data and club names belong to their respective owners and are loaded from the Premier League's public website endpoints, which may change or stop working at any time.

## License

MIT. See [LICENSE](LICENSE). The license covers this app's source code only, not the Premier League's data or club names.

The bundled [Geist](https://github.com/vercel/geist-font) typeface is © The Geist Project Authors and licensed under the SIL Open Font License 1.1 (`Shared/Fonts/Geist-OFL.txt`).

## Author

Ahmed Tolba
