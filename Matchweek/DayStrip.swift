import SwiftUI

/// The day bar: a jump bar drawn like a native segmented control. Tapping a day scrolls
/// to it; the selection follows whichever day header is nearest the top.
/// - one plate springs between segments and can be retargeted mid-flight;
/// - a soft hover plate glides under the pointer;
/// - press-and-drag scrubs the plate 1:1 with rubber-banded edges, and release projects
///   the gesture's momentum to pick the day it was heading for.
struct DayStrip: View {
    let week: Matchweek
    let selection: Date?
    let select: (Date) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var frames: [Date: CGRect] = [:]
    @State private var plateX: CGFloat = 0
    @State private var plateWidth: CGFloat = 0
    @State private var plateHeight: CGFloat = 26
    @State private var hoverX: CGFloat = 0
    @State private var hoverWidth: CGFloat = 0
    @State private var hoverVisible = false
    @State private var dragging = false
    @State private var grabOffset: CGFloat?
    @State private var settledByGesture: Date?

    private static let space = "dayStrip"

    private struct Segment: Identifiable {
        let day: Date
        let title: String
        let shortTitle: String
        let count: Int
        let live: Bool
        let accessibilityTitle: String
        var id: Date { day }
    }

    private enum LabelMode { case full, short }

    private var segments: [Segment] {
        let cal = Calendar.current
        return week.days.map { day in
            let isToday = cal.isDateInToday(day.day)
            let weekday = day.day.formatted(.dateTime.weekday(.abbreviated))
            let number = day.day.formatted(.dateTime.day())
            return Segment(day: day.day,
                           title: isToday ? "Today" : "\(weekday) \(number)",
                           shortTitle: isToday ? "Today" : weekday,
                           count: day.matches.count,
                           live: day.matches.contains { $0.status.isLive },
                           accessibilityTitle: isToday ? "Today" : day.day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
        }
    }

    var body: some View {
        track
            .focusable(interactions: .activate)
            .onKeyPress(.leftArrow) { step(-1); return .handled }
            .onKeyPress(.rightArrow) { step(1); return .handled }
            .onChange(of: selection) { _, new in
                if settledByGesture == new { settledByGesture = nil } else { settlePlate() }
            }
            .onChange(of: frames) { _, _ in
                if plateWidth == 0 { settlePlate(animated: false) } else if !dragging { settlePlate() }
            }
            .accessibilityRepresentation { accessiblePicker }
    }

    private var track: some View {
        ZStack(alignment: .topLeading) {
            hoverPlate
            selectionPlate
            ViewThatFits(in: .horizontal) {
                row(.full)
                row(.short)
            }
        }
        .contentShape(Rectangle())
        .coordinateSpace(.named(Self.space))
        .gesture(scrub)
        .onContinuousHover(coordinateSpace: .named(Self.space), perform: hover)
        .padding(2)
        .background(Palette.segmentTrack, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var accessiblePicker: some View {
        Picker("Jump to day", selection: Binding(get: { selection ?? week.days.first?.day ?? .now }, set: { select($0) })) {
            ForEach(segments) { segment in
                Text("\(segment.accessibilityTitle), \(segment.count) \(segment.count == 1 ? "game" : "games")\(segment.live ? ", live" : "")")
                    .tag(segment.day)
            }
        }
        .pickerStyle(.segmented)
    }

    // MARK: Layers

    private func row(_ mode: LabelMode) -> some View {
        HStack(spacing: 2) {
            ForEach(segments) { segment in
                let selected = segment.day == selection
                HStack(spacing: 6) {
                    if segment.live { LiveDot(mode: .still) }
                    Text(mode == .full ? segment.title : segment.shortTitle)
                        .typeface(Typeface.meta(12.5, weight: .medium))
                        .foregroundStyle(selected ? Palette.ink : Palette.inkSecondary)
                }
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 26)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { frame in
                    frames[segment.day] = frame
                }
            }
        }
        .animation(.easeOut(duration: 0.15), value: selection)
    }

    private var plateShape: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .frame(width: max(plateWidth, 0), height: plateHeight)
            .scaleEffect(dragging && !reduceMotion ? 1.03 : 1)
            .offset(x: plateX)
    }

    private var selectionPlate: some View {
        plateShape
            .foregroundStyle(Palette.segmentSelected)
            .overlay {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Palette.hairlineStrong, lineWidth: 0.5)
                    .frame(width: max(plateWidth, 0), height: plateHeight)
                    .scaleEffect(dragging && !reduceMotion ? 1.03 : 1)
                    .offset(x: plateX)
            }
            .shadow(color: .black.opacity(dragging ? 0.16 : 0.08), radius: dragging ? 4 : 1, y: 1)
            .opacity(selection == nil || plateWidth == 0 ? 0 : 1)
    }

    private var hoverPlate: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(Palette.ink.opacity(0.05))
            .frame(width: max(hoverWidth, 0), height: plateHeight)
            .offset(x: hoverX)
            .opacity(hoverVisible && !dragging ? 1 : 0)
    }

    // MARK: Interaction

    private var scrub: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
            .onChanged { value in
                if !dragging {
                    withMotion(.spring(duration: 0.2, bounce: 0)) { dragging = true }
                    let onPlate = value.startLocation.x >= plateX && value.startLocation.x <= plateX + plateWidth
                    grabOffset = onPlate ? value.startLocation.x - plateX : nil
                }
                guard let target = segment(at: value.location.x), let frame = frames[target] else { return }
                let offset = grabOffset ?? frame.width / 2
                withMotion(.interactiveSpring(response: 0.16, dampingFraction: 0.86)) {
                    plateWidth = frame.width
                    plateX = rubberBanded(value.location.x - offset, width: frame.width)
                }
            }
            .onEnded { value in
                withMotion(.spring(duration: 0.25, bounce: 0)) { dragging = false }
                grabOffset = nil
                let moved = abs(value.translation.width) > 4
                let landing = moved ? value.predictedEndLocation.x : value.location.x
                if let target = segment(at: landing) {
                    settlePlate(on: target, bounce: moved ? 0.18 : 0)
                    settledByGesture = target
                    select(target)
                }
            }
    }

    private func hover(_ phase: HoverPhase) {
        switch phase {
        case .active(let point):
            guard let target = segment(at: point.x), let frame = frames[target] else { return }
            if !hoverVisible {
                hoverX = frame.minX
                hoverWidth = frame.width
                withMotion(.easeOut(duration: 0.12)) { hoverVisible = true }
            } else {
                withMotion(.spring(duration: 0.22, bounce: 0)) {
                    hoverX = frame.minX
                    hoverWidth = frame.width
                }
            }
        case .ended:
            withMotion(.easeOut(duration: 0.15)) { hoverVisible = false }
        }
    }

    private func step(_ delta: Int) {
        let days = segments.map(\.day)
        let index = selection.flatMap { days.firstIndex(of: $0) } ?? 0
        let next = min(max(index + delta, 0), days.count - 1)
        if days.indices.contains(next) { select(days[next]) }
    }

    // MARK: Geometry

    private func settlePlate(on target: Date? = nil, bounce: Double = 0, animated: Bool = true) {
        guard let day = target ?? selection, let frame = frames[day] else { return }
        let apply = {
            plateX = frame.minX
            plateWidth = frame.width
            plateHeight = frame.height
        }
        if animated { withMotion(.spring(duration: 0.3, bounce: bounce), apply) } else { apply() }
    }

    private func segment(at x: CGFloat) -> Date? {
        let known = segments.compactMap { segment in frames[segment.day].map { (segment.day, $0) } }
        if let hit = known.first(where: { x >= $0.1.minX && x <= $0.1.maxX }) { return hit.0 }
        return known.min { abs($0.1.midX - x) < abs($1.1.midX - x) }?.0
    }

    private func rubberBanded(_ x: CGFloat, width: CGFloat) -> CGFloat {
        let known = segments.compactMap { frames[$0.day] }
        guard let minX = known.map(\.minX).min(), let maxX = known.map(\.maxX).max() else { return x }
        let upper = maxX - width
        func resist(_ overshoot: CGFloat) -> CGFloat {
            let dimension: CGFloat = 120, constant: CGFloat = 0.55
            return (overshoot * dimension * constant) / (dimension + constant * overshoot)
        }
        if x < minX { return minX - resist(minX - x) }
        if x > upper { return upper + resist(x - upper) }
        return x
    }

    private func withMotion(_ animation: Animation, _ body: () -> Void) {
        if reduceMotion { body() } else { withAnimation(animation, body) }
    }
}
