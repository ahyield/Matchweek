import ImageIO
import SwiftUI
import WidgetKit

@main
struct MatchweekWidgetBundle: WidgetBundle {
    var body: some Widget {
        FixturesWidget()
    }
}

struct FixturesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MatchweekWidget", provider: Provider()) { entry in
            MatchweekWidgetView(entry: entry)
        }
        .configurationDisplayName("Matchweek")
        .description("This matchweek's fixtures, scores and kickoff times.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: - Timeline

struct Entry: TimelineEntry {
    let date: Date
    let week: Matchweek?
    let badges: [String: NSImage]
    let favouriteID: String?
    let scorers: [String: MatchScorers]
    /// Each live game's minute at `date`, pinned so the entry shows exactly that minute.
    var clocks: [String: LiveClock] = [:]
}

struct Provider: TimelineProvider {
    /// How far ahead live entries are laid out. WidgetKit shows them on schedule without
    /// spending any of the widget's limited reloads.
    private static let minutesAhead = 20

    func placeholder(in context: Context) -> Entry {
        Entry(date: .now, week: nil, badges: [:], favouriteID: nil, scorers: [:])
    }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        Task {
            let snapshot = await loadSnapshot()
            completion(snapshot.entry(at: .now))
        }
    }

    /// One fetch per reload, then an entry for every minute boundary of the live games
    /// for the next 20 minutes, so the minute ticks on time between reloads.
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        Task {
            let snapshot = await loadSnapshot()
            let now = Date.now
            var dates = [now]
            if !snapshot.clocks.isEmpty {
                // Align to the real minute boundary of the first live game's clock.
                let anchor = snapshot.clocks.values.map(\.since).min() ?? now
                let elapsed = max(now.timeIntervalSince(anchor), 0)
                var next = anchor.addingTimeInterval((floor(elapsed / 60) + 1) * 60)
                for _ in 0..<Self.minutesAhead {
                    dates.append(next)
                    next = next.addingTimeInterval(60)
                }
            }
            let entries = dates.map { snapshot.entry(at: $0) }
            completion(Timeline(entries: entries, policy: .after(nextReload(for: snapshot.week, now: now))))
        }
    }

    private struct Snapshot {
        let week: Matchweek?
        let badges: [String: NSImage]
        let favouriteID: String?
        let scorers: [String: MatchScorers]
        /// Running clocks for live games (anchored to the half's kick-off when known).
        let clocks: [String: LiveClock]

        func entry(at date: Date) -> Entry {
            let pinned = clocks.mapValues { clock in
                LiveClock(minute: clock.minute(at: date), since: date, period: clock.period, maxDrift: 0)
            }
            return Entry(date: date, week: week, badges: badges, favouriteID: favouriteID,
                         scorers: scorers, clocks: pinned)
        }
    }

    /// The app group remembers the current week, so this is usually one or two requests.
    private func loadSnapshot() async -> Snapshot {
        let favourite = AppGroup.defaults.string(forKey: SettingsKey.favouriteTeamID)
        let api = PremierLeagueAPI()
        guard let week = try? await api.currentMatchweek() else {
            return Snapshot(week: nil, badges: [:], favouriteID: favourite, scorers: [:], clocks: [:])
        }
        // The small widget's caption names the last scorer of its featured live game.
        var scorers: [String: MatchScorers] = [:]
        if let featured = WidgetSelection.featured(in: week, favouriteID: favourite), featured.status.isLive,
           let events = try? await api.events(matchId: featured.id) {
            let roster = (try? await api.roster(matchId: featured.id)) ?? [:]
            scorers[featured.id] = MatchScorers(events: events, roster: roster)
        }
        return Snapshot(week: week, badges: await Self.badges(for: week), favouriteID: favourite,
                        scorers: scorers, clocks: await Self.clocks(for: week, api: api))
    }

    /// A clock per game in play: from the half's real kick-off when the timeline has it,
    /// otherwise from the feed's minute (run forward at most three minutes).
    private static func clocks(for week: Matchweek, api: PremierLeagueAPI) async -> [String: LiveClock] {
        let inPlay = week.matches.filter { if case .live = $0.status { true } else { false } }
        let now = Date.now
        return await withTaskGroup(of: (String, LiveClock?).self) { group in
            for match in inPlay {
                group.addTask {
                    if let start = try? await api.halfStart(matchId: match.id, period: match.period) {
                        let clock = LiveClock.fromKickoff(start, period: match.period)
                        if (match.minute ?? 0) <= clock.minute(at: now) + 2 { return (match.id, clock) }
                    }
                    return (match.id, match.minute.map { LiveClock(minute: $0, since: now, period: match.period) })
                }
            }
            var result: [String: LiveClock] = [:]
            for await (id, clock) in group { result[id] = clock }
            return result
        }
    }

    /// Fresh data every 5 minutes while games are live (the minute itself comes from the
    /// laid-out entries), every 2 minutes just past a kickoff the feed hasn't started yet,
    /// at the next kickoff when one is near, hourly otherwise.
    private func nextReload(for week: Matchweek?, now: Date) -> Date {
        guard let week else { return now.addingTimeInterval(15 * 60) }
        let awaitingKickoff = week.matches.contains {
            $0.status == .upcoming && $0.kickoff <= now && now.timeIntervalSince($0.kickoff) < 3 * 3600
        }
        if awaitingKickoff { return now.addingTimeInterval(2 * 60) }
        if week.hasLiveMatch { return now.addingTimeInterval(5 * 60) }
        let hour = now.addingTimeInterval(3600)
        if let next = week.matches.first(where: { $0.status == .upcoming && $0.kickoff > now })?.kickoff {
            return min(max(next, now.addingTimeInterval(60)), hour)
        }
        return hour
    }

    private static func badges(for week: Matchweek) async -> [String: NSImage] {
        let teams = Set(week.matches.flatMap { [$0.homeTeam, $0.awayTeam] })
        return await withTaskGroup(of: (String, NSImage?).self) { group in
            for team in teams {
                group.addTask {
                    guard let (data, _) = try? await URLSession.shared.data(from: team.badgeURL) else {
                        return (team.id, nil)
                    }
                    return (team.id, downsample(data, to: 64))
                }
            }
            var result: [String: NSImage] = [:]
            for await (id, image) in group { result[id] = image }
            return result
        }
    }

    /// Badges are 300px; widgets have a tight memory budget, so shrink them.
    private static func downsample(_ data: Data, to size: Int) -> NSImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: size,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }
}

// MARK: - Selection

enum WidgetSelection {
    /// The app's spotlight rules, falling back to first live, next upcoming, last result.
    static func featured(in week: Matchweek, favouriteID: String?, now: Date = .now) -> Match? {
        let live = week.matches.filter { $0.status.isLive }
        if let fav = live.first(where: { $0.involves(favouriteID) }) { return fav }
        if let fav = week.matches.first(where: {
            $0.involves(favouriteID) && Calendar.current.isDateInToday($0.kickoff) && $0.status != .finished
        }) { return fav }
        return live.first
            ?? week.matches.first { $0.status == .upcoming }
            ?? week.matches.last { $0.status == .finished }
            ?? week.matches.last
    }

    /// Live, then next kickoffs, then the latest results, shown in kickoff order.
    static func rows(from week: Matchweek, limit: Int) -> [Match] {
        let live = week.matches.filter { $0.status.isLive }
        let upcoming = week.matches.filter { $0.status == .upcoming }
        let finished = week.matches.filter { !$0.status.isLive && $0.status != .upcoming }
        var picked = Array(live.prefix(limit))
        picked += upcoming.prefix(limit - picked.count)
        picked += finished.suffix(limit - picked.count)
        return picked.sorted { $0.kickoff < $1.kickoff }
    }
}

// MARK: - Views

struct MatchweekWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry

    var body: some View {
        content
            .containerBackground(for: .widget) { background }
    }

    @ViewBuilder
    private var content: some View {
        if let week = entry.week, !week.matches.isEmpty {
            switch family {
            case .systemSmall:
                if let match = WidgetSelection.featured(in: week, favouriteID: entry.favouriteID, now: entry.date) {
                    SmallMatchView(week: week.number, match: match, entry: entry)
                        .widgetURL(URL(string: "matchweek://match/\(match.id)"))
                }
            case .systemLarge:
                LargeView(week: week, entry: entry)
            default:
                MediumView(week: week, entry: entry)
            }
        } else if entry.week == nil {
            WidgetMessage(symbol: "wifi.slash", title: "Scores didn't load",
                          detail: "Tried at \(entry.date.formatted(date: .omitted, time: .shortened))")
        } else {
            WidgetMessage(symbol: "soccerball", title: "No fixtures yet", detail: nil)
        }
    }

    @ViewBuilder
    private var background: some View {
        if family == .systemSmall, let week = entry.week,
           let match = WidgetSelection.featured(in: week, favouriteID: entry.favouriteID, now: entry.date) {
            ZStack {
                Palette.surface
                AccentableKitEdges(home: match.homeTeam.kit, away: match.awayTeam.kit, width: 4)
            }
        } else {
            Palette.surface
        }
    }
}

/// Kit edges drop their colour in tinted / accented desktop mode.
private struct AccentableKitEdges: View {
    let home: Kit
    let away: Kit
    var width: CGFloat = 4
    var homeOnly = false
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        KitEdges(home: home, away: away, width: width, stripeWidth: width <= 3 ? 1.5 : 2, homeOnly: homeOnly)
            .grayscale(renderingMode == .fullColor ? 0 : 1)
            .opacity(renderingMode == .fullColor ? 1 : 0.5)
    }
}

private struct WidgetHeader: View {
    let week: Matchweek

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("Matchweek \(week.number)")
                .typeface(Typeface.title(13))
                .foregroundStyle(Palette.ink)
            Spacer(minLength: 4)
            if week.liveCount > 0 {
                HStack(spacing: 5) {
                    LiveDot(mode: .still)
                    Text("\(week.liveCount) live")
                }
                .typeface(Typeface.meta(11))
                .foregroundStyle(Palette.live)
            } else if let range = week.shortDateRange {
                Text(range)
                    .typeface(Typeface.meta(11))
                    .foregroundStyle(Palette.inkTertiary)
            }
        }
        .padding(.horizontal, 2)
        .padding(.bottom, 6)
    }
}

private struct MediumView: View {
    let week: Matchweek
    let entry: Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WidgetHeader(week: week)
            WidgetRows(matches: WidgetSelection.rows(from: week, limit: 4), entry: entry, height: 27)
            Spacer(minLength: 0)
        }
    }
}

private struct LargeView: View {
    let week: Matchweek
    let entry: Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WidgetHeader(week: week)
            ForEach(week.days, id: \.day) { day in
                Text(Calendar.current.isDateInToday(day.day) ? "Today" : day.day.weekdayTitle)
                    .typeface(Typeface.meta(10.5))
                    .foregroundStyle(Palette.inkTertiary)
                    .padding(.horizontal, 2)
                    .padding(.top, 6)
                    .padding(.bottom, 2)
                WidgetRows(matches: day.matches, entry: entry, height: 24)
            }
            Spacer(minLength: 0)
        }
    }
}

private struct WidgetRows: View {
    let matches: [Match]
    let entry: Entry
    let height: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(matches.enumerated()), id: \.element.id) { index, match in
                if index > 0 { Palette.hairline.frame(height: 1) }
                Link(destination: URL(string: "matchweek://match/\(match.id)")!) {
                    FixtureRow(match: match, style: .compact, clock: entry.clocks[match.id],
                               favouriteID: entry.favouriteID,
                               compactNameSize: 11.5, compactStatusWidth: 30) { team, size in
                        WidgetCrest(image: entry.badges[team.id], team: team, size: size)
                    }
                    .padding(.leading, -6)
                    .padding(.trailing, -14)
                    .frame(height: height)
                }
            }
        }
    }
}

/// Small: one match. Crest and code either side of the plate, a caption underneath.
private struct SmallMatchView: View {
    let week: Int
    let match: Match
    let entry: Entry

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Matchweek \(week)")
                Spacer(minLength: 2)
                topRight
            }
            .typeface(Typeface.meta(11))
            .foregroundStyle(Palette.inkTertiary)

            Spacer(minLength: 4)
            HStack(spacing: 0) {
                club(match.homeTeam)
                ScorePlate(match: match, size: .featured)
                    .widgetAccentable()
                club(match.awayTeam)
            }
            Spacer(minLength: 4)

            Text(caption)
                .typeface(Typeface.meta(11))
                .foregroundStyle(Palette.inkSecondary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(match.accessibilityDescription(favouriteID: entry.favouriteID))
    }

    @ViewBuilder
    private var topRight: some View {
        switch match.status {
        case .live, .halfTime:
            HStack(spacing: 5) {
                LiveDot(mode: .still)
                Text(match.status == .halfTime ? "HT"
                     : entry.clocks[match.id].map { $0.label(at: entry.date) } ?? match.statusText ?? "Live")
            }
            .foregroundStyle(Palette.live)
        case .upcoming:
            Text(Calendar.current.isDateInToday(match.kickoff) ? "Today" : match.kickoff.formatted(.dateTime.weekday(.abbreviated)))
        default:
            EmptyView()
        }
    }

    private var caption: String {
        switch match.status {
        case .live, .halfTime:
            if let scorers = entry.scorers[match.id] {
                let last = (scorers.home + scorers.away).max { $0.minuteValue < $1.minuteValue }
                if let last { return last.text }
            }
            return match.status == .halfTime ? "Half-time" : "Live"
        case .finished:
            return "Full time"
        case .upcoming:
            return CountdownText.text(until: match.kickoff, now: entry.date, style: .kickoff)
                ?? match.kickoff.formatted(.dateTime.weekday(.wide).hour().minute())
        case .other(let text):
            return text
        }
    }

    private func club(_ team: Team) -> some View {
        VStack(spacing: 7) {
            WidgetCrest(image: entry.badges[team.id], team: team, size: 22)
            Text(team.code)
                .typeface(Typeface.meta(11.5, weight: .medium))
                .foregroundStyle(match.loser?.id == team.id ? Palette.inkTertiary : Palette.ink)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct WidgetMessage: View {
    let symbol: String
    let title: String
    let detail: String?

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 22))
                .foregroundStyle(Palette.inkTertiary)
            Text(title)
                .typeface(Typeface.meta(11.5))
                .foregroundStyle(Palette.inkSecondary)
            if let detail {
                Text(detail)
                    .typeface(Typeface.meta(10.5))
                    .foregroundStyle(Palette.inkTertiary)
            }
        }
    }
}

private struct WidgetCrest: View {
    let image: NSImage?
    let team: Team
    let size: CGFloat

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .widgetAccentedRenderingMode(.fullColor)
                    .scaledToFit()
            } else {
                KitDisc(kit: team.kit, size: size * 0.86)
            }
        }
        .frame(width: size, height: size)
    }
}
