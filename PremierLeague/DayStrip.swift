import SwiftUI

enum DayFilter: Hashable {
    case day(Date)
    case week
}

/// One segment per matchday plus the whole week, driven like a physical control:
/// - a single scorebug plate springs between segments and can be retargeted mid-flight;
/// - a soft hover plate glides under the pointer;
/// - press-and-drag scrubs the plate 1:1 with rubber-banded edges, and release
///   projects the gesture's momentum to pick the segment it was heading for;
/// - labels are drawn twice and the light copy is masked by the plate, so each
///   letter flips colour exactly where the plate's edge crosses it.
struct DayStrip: View {
    let week: Matchweek
    let selection: DayFilter
    let select: (DayFilter) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isFocused: Bool

    /// Segment frames in the strip's coordinate space, reported by the base label layer.
    @State private var frames: [DayFilter: CGRect] = [:]
    /// The selection plate's live geometry. Springs animate these, so the plate always
    /// moves from wherever it is on screen right now.
    @State private var plateX: CGFloat = 0
    @State private var plateWidth: CGFloat = 0
    @State private var plateHeight: CGFloat = 28
    @State private var hoverX: CGFloat = 0
    @State private var hoverWidth: CGFloat = 0
    @State private var hoverVisible = false
    @State private var dragging = false
    /// Where on the plate the pointer grabbed it, so the plate doesn't jump to centre.
    @State private var grabOffset: CGFloat?
    /// Set when a gesture already settled the plate (with its own momentum bounce),
    /// so the selection-change handler doesn't re-settle it flat.
    @State private var settledByGesture: DayFilter?

    private static let space = "dayStrip"

    // MARK: Segments

    private struct Segment: Identifiable {
        let filter: DayFilter
        let title: String
        let shortTitle: String
        let count: Int
        let live: Bool
        let accessibilityTitle: String
        var id: DayFilter { filter }
    }

    private enum LabelMode { case full, short, minimal }

    private var segments: [Segment] {
        let cal = Calendar.current
        var result = week.days.map { day in
            let isToday = cal.isDateInToday(day.day)
            let weekday = day.day.formatted(.dateTime.weekday(.abbreviated))
            let number = day.day.formatted(.dateTime.day())
            return Segment(filter: .day(day.day),
                           title: isToday ? "Today" : "\(weekday) \(number)",
                           shortTitle: isToday ? "Today" : weekday,
                           count: day.matches.count,
                           live: day.matches.contains { $0.status.isLive },
                           accessibilityTitle: isToday ? "Today" : day.day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
        }
        result.append(Segment(filter: .week, title: "Week", shortTitle: "Week",
                              count: week.matches.count, live: week.hasLiveMatch,
                              accessibilityTitle: "Whole matchweek"))
        return result
    }

    // MARK: Body

    var body: some View {
        interactive(track)
            .onChange(of: selection) { _, new in
                if settledByGesture == new {
                    settledByGesture = nil
                } else {
                    settlePlate(bounce: 0)
                }
            }
            .onChange(of: frames) { _, _ in
                // First layout (or a week with different days): place without animating.
                if plateWidth == 0 {
                    settlePlate(bounce: 0, animated: false)
                } else if !dragging {
                    settlePlate(bounce: 0)
                }
            }
            .accessibilityRepresentation { accessiblePicker }
    }

    private var track: some View {
        ZStack(alignment: .topLeading) {
            hoverPlate
            selectionPlate
            labels(ink: Palette.inkSecondary, reportsFrames: true)
            labels(ink: Palette.scorebugInk, reportsFrames: false)
                .mask(alignment: .topLeading) { plateShape }
                .allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .coordinateSpace(.named(Self.space))
        // Pointer input attaches to the view that owns the coordinate space, so
        // gesture and hover locations line up with the measured segment frames.
        .gesture(scrub)
        .onContinuousHover(coordinateSpace: .named(Self.space), perform: hover)
        .padding(3)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.hairline)
        }
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func interactive<Content: View>(_ content: Content) -> some View {
        content
            // Keyboard navigation only; clicking the strip shouldn't leave a focus ring.
            .focusable(interactions: .activate)
            .focused($isFocused)
            .onKeyPress(.leftArrow) { step(-1); return .handled }
            .onKeyPress(.rightArrow) { step(1); return .handled }
    }

    /// VoiceOver sees a native segmented control.
    private var accessiblePicker: some View {
        Picker("Matchday", selection: Binding(get: { selection }, set: { select($0) })) {
            ForEach(segments) { segment in
                Text(segment.live ? "\(segment.accessibilityTitle), live" : segment.accessibilityTitle)
                    .tag(segment.filter)
            }
        }
        .pickerStyle(.segmented)
    }

    // MARK: Layers

    /// Both label layers must lay out identically, so weight never changes with selection.
    private func labels(ink: Color, reportsFrames: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            row(.full, ink: ink, reportsFrames: reportsFrames)
            row(.short, ink: ink, reportsFrames: reportsFrames)
            row(.minimal, ink: ink, reportsFrames: reportsFrames)
        }
    }

    private func row(_ mode: LabelMode, ink: Color, reportsFrames: Bool) -> some View {
        HStack(spacing: 2) {
            ForEach(segments) { segment in
                HStack(spacing: 5) {
                    if segment.live { LiveDot(size: 5) }
                    Text(mode == .full ? segment.title : segment.shortTitle)
                        .font(.system(size: 12, weight: .semibold))
                    if mode != .minimal {
                        Text("\(segment.count)")
                            .font(Typeface.label(11))
                            .opacity(0.55)
                    }
                }
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(ink)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 28)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { frame in
                    if reportsFrames { frames[segment.filter] = frame }
                }
            }
        }
    }

    /// Shared by the plate and the label mask, so the light text stays exactly on it.
    /// Scale before offset: the lift grows the plate in place instead of shifting it.
    private var plateShape: some View {
        RoundedRectangle(cornerRadius: 7, style: .continuous)
            .frame(width: max(plateWidth, 0), height: plateHeight)
            .scaleEffect(dragging && !reduceMotion ? 1.04 : 1)
            .offset(x: plateX)
    }

    private var selectionPlate: some View {
        plateShape
            .foregroundStyle(Palette.scorebug)
            .shadow(color: .black.opacity(dragging ? 0.28 : 0.12), radius: dragging ? 6 : 2, y: dragging ? 2 : 1)
    }

    private var hoverPlate: some View {
        RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(Palette.ink.opacity(0.07))
            .frame(width: max(hoverWidth, 0), height: plateHeight)
            .offset(x: hoverX)
            .opacity(hoverVisible && !dragging ? 1 : 0)
    }

    // MARK: Interaction

    private var scrub: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
            .onChanged { value in
                // Respond on press, not release: the plate starts moving immediately.
                if !dragging {
                    withMotion(.spring(duration: 0.2, bounce: 0)) { dragging = true }
                    let onPlate = value.startLocation.x >= plateX && value.startLocation.x <= plateX + plateWidth
                    grabOffset = onPlate ? value.startLocation.x - plateX : nil
                }
                guard let target = segment(at: value.location.x), let frame = frames[target] else { return }
                let offset = grabOffset ?? frame.width / 2
                let raw = value.location.x - offset
                withMotion(.interactiveSpring(response: 0.16, dampingFraction: 0.86)) {
                    plateWidth = frame.width
                    plateX = rubberBanded(raw, width: frame.width)
                }
            }
            .onEnded { value in
                withMotion(.spring(duration: 0.25, bounce: 0)) { dragging = false }
                grabOffset = nil
                // Project momentum: a flick lands where it was heading, not where it let go.
                let moved = abs(value.translation.width) > 4
                let landing = moved ? value.predictedEndLocation.x : value.location.x
                if let target = segment(at: landing) {
                    settlePlate(on: target, bounce: moved ? 0.18 : 0)
                    if target != selection {
                        settledByGesture = target
                        select(target)
                    }
                }
            }
    }

    private func hover(_ phase: HoverPhase) {
        switch phase {
        case .active(let point):
            guard let target = segment(at: point.x), let frame = frames[target] else { return }
            if !hoverVisible {
                // Arrive in place, then glide from segment to segment.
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
        let filters = segments.map(\.filter)
        guard let index = filters.firstIndex(of: selection) else { return }
        let next = min(max(index + delta, 0), filters.count - 1)
        if next != index { select(filters[next]) }
    }

    // MARK: Geometry

    private func settlePlate(on target: DayFilter? = nil, bounce: Double, animated: Bool = true) {
        guard let frame = frames[target ?? selection] else { return }
        let apply = {
            plateX = frame.minX
            plateWidth = frame.width
            plateHeight = frame.height
        }
        if animated {
            withMotion(.spring(duration: 0.34, bounce: bounce), apply)
        } else {
            apply()
        }
    }

    /// The segment under an x position, or the nearest one when outside the track.
    private func segment(at x: CGFloat) -> DayFilter? {
        let known = segments.compactMap { segment in frames[segment.filter].map { (segment.filter, $0) } }
        if let hit = known.first(where: { x >= $0.1.minX && x <= $0.1.maxX }) { return hit.0 }
        return known.min { abs($0.1.midX - x) < abs($1.1.midX - x) }?.0
    }

    /// Past either end of the track the plate follows with growing resistance.
    private func rubberBanded(_ x: CGFloat, width: CGFloat) -> CGFloat {
        let known = segments.compactMap { frames[$0.filter] }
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

    /// Animations collapse to instant changes under Reduce Motion.
    private func withMotion(_ animation: Animation, _ body: () -> Void) {
        if reduceMotion {
            body()
        } else {
            withAnimation(animation, body)
        }
    }
}
