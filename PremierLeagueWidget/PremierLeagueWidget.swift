import ImageIO
import SwiftUI
import WidgetKit

@main
struct PremierLeagueWidgetBundle: WidgetBundle {
    var body: some Widget {
        MatchweekWidget()
    }
}

struct MatchweekWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MatchweekWidget", provider: Provider()) { entry in
            MatchweekWidgetView(entry: entry)
        }
        .configurationDisplayName("Premier League")
        .description("This matchweek's fixtures, scores and kickoff times.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: - Timeline

struct Entry: TimelineEntry {
    let date: Date
    let week: Matchweek?
    let badges: [String: NSImage]
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry {
        Entry(date: .now, week: nil, badges: [:])
    }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        Task { completion(await loadEntry()) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        Task {
            let entry = await loadEntry()
            completion(Timeline(entries: [entry], policy: .after(nextReload(for: entry.week))))
        }
    }

    private func loadEntry() async -> Entry {
        guard let week = try? await PremierLeagueAPI().currentMatchweek() else {
            return Entry(date: .now, week: nil, badges: [:])
        }
        return Entry(date: .now, week: week, badges: await Self.badges(for: week))
    }

    /// Reload often while games are live, at the next kickoff when one is coming up,
    /// and hourly otherwise.
    private func nextReload(for week: Matchweek?) -> Date {
        let now = Date.now
        guard let week else { return now.addingTimeInterval(15 * 60) }
        let awaitingKickoff = week.matches.contains {
            $0.status == .upcoming && $0.kickoff <= now && now.timeIntervalSince($0.kickoff) < 3 * 3600
        }
        if week.hasLiveMatch || awaitingKickoff { return now.addingTimeInterval(2 * 60) }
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
            for await (id, image) in group {
                result[id] = image
            }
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
                if let match = featured(in: week) {
                    FeaturedMatchView(week: week.number, match: match, badges: entry.badges)
                }
            case .systemLarge:
                table(week: week, rows: week.matches, rowHeight: 24, spacing: 4)
            default:
                table(week: week, rows: selection(from: week, limit: 4), rowHeight: 21, spacing: 4)
            }
        } else {
            VStack(spacing: 6) {
                Image(systemName: "soccerball")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Palette.inkTertiary)
                Text(entry.week == nil ? "Fixtures didn't load" : "No fixtures yet")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.inkSecondary)
            }
        }
    }

    @ViewBuilder
    private var background: some View {
        if family == .systemSmall, let week = entry.week, let match = featured(in: week) {
            // Both kits run down the tile's outer edges, hard-cut, like the app's row tabs.
            KitField(home: match.homeTeam.kit, away: match.awayTeam.kit,
                     tabWidth: 10, stripeWidth: 2.5, trimWidth: 2)
        } else {
            Palette.background
        }
    }

    private func table(week: Matchweek, rows: [Match], rowHeight: CGFloat, spacing: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            header(week: week)
            Spacer(minLength: 6)
            VStack(spacing: spacing) {
                ForEach(rows) { match in
                    FixtureRow(match: match, style: .compact) { team, size in
                        Crest(image: entry.badges[team.id], team: team, size: size)
                    }
                    .frame(height: rowHeight)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func header(week: Matchweek) -> some View {
        HStack(alignment: .center, spacing: 6) {
            Text("Matchweek \(week.number)")
                .font(Typeface.display(15))
                .tracking(-0.2)
                .foregroundStyle(Palette.ink)
            Spacer(minLength: 4)
            if week.liveCount > 0 {
                HStack(spacing: 4) {
                    Circle().fill(Palette.live).frame(width: 5, height: 5)
                    Text("\(week.liveCount) live")
                }
                .font(Typeface.label(10))
                .foregroundStyle(Palette.live)
            } else if let range = week.dateRange {
                Text(range)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Palette.inkTertiary)
            }
        }
    }

    /// Live game first, then the next kickoff, then the latest result.
    private func featured(in week: Matchweek) -> Match? {
        week.matches.first { $0.status.isLive }
            ?? week.matches.first { $0.status == .upcoming }
            ?? week.matches.last
    }

    /// Live and upcoming games take priority, backfilled with the most recent results.
    private func selection(from week: Matchweek, limit: Int) -> [Match] {
        let pending = week.matches.filter { $0.status != .finished }
        let finished = week.matches.filter { $0.status == .finished }
        var picked = Array(pending.prefix(limit))
        picked += finished.suffix(limit - picked.count)
        return picked.sorted { $0.kickoff < $1.kickoff }
    }
}

/// Small widget: one fixture, its clubs' colours filling the whole tile.
private struct FeaturedMatchView: View {
    let week: Int
    let match: Match
    let badges: [String: NSImage]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text("Matchweek \(week)")
                Spacer(minLength: 0)
                if match.status.isLive {
                    Circle().fill(Palette.live).frame(width: 5, height: 5)
                }
            }
            .font(Typeface.label(10))
            .foregroundStyle(Palette.inkSecondary)

            Spacer(minLength: 6)

            HStack(spacing: 0) {
                club(match.homeTeam)
                Scorebug(match: match, size: .featured)
                club(match.awayTeam)
            }

            Spacer(minLength: 6)

            Text(caption)
                .font(Typeface.label(11))
                .foregroundStyle(match.status.isLive ? Palette.live : Palette.inkSecondary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(match.accessibilityDescription)
    }

    private var caption: String {
        if let status = match.statusText { return status == "FT" ? "Full time" : status }
        if Calendar.current.isDateInToday(match.kickoff) { return "Today" }
        return match.kickoff.formatted(.dateTime.weekday(.wide))
    }

    private func club(_ team: Team) -> some View {
        VStack(spacing: 5) {
            Crest(image: badges[team.id], team: team, size: 34)
            Text(team.code)
                .font(Typeface.label(12))
                .foregroundStyle(match.loser?.id == team.id ? Palette.inkSecondary : Palette.ink)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct Crest: View {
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
                Circle().fill(Palette.ink.opacity(0.1)).padding(size * 0.1)
            }
        }
        .frame(width: size, height: size)
    }
}
