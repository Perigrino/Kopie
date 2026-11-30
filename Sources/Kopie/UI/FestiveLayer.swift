import SwiftUI
import AppKit
import KopieCore

// MARK: - Schedule

/// One shared, observable source of truth for the festive layer.
///
/// `automatic` is a live state: the schedule turns the layer on at 00:00 local
/// on Nov 25 and off at 00:00 local on Jan 7, without a relaunch. A single
/// one-shot timer arms the next boundary; day/clock/time-zone changes and wake
/// from sleep re-check and re-arm it. All mutations happen on the main thread
/// (Timer on the main run loop, notification observers on `.main`, SwiftUI
/// bindings on the main actor).
///
/// A shared instance is used instead of injecting an environment object into
/// every hosting controller (popover, main window, settings, splash, self-test)
/// so there is still exactly one timer and one state.
@MainActor
final class FestiveSchedule: ObservableObject {
    static let shared = FestiveSchedule()

    @Published private(set) var isActive: Bool
    @Published var mode: FestiveMode {
        didSet {
            settings.festiveMode = mode
            refresh()
        }
    }

    private let settings: SettingsStore
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []

    init(settings: SettingsStore = .shared) {
        self.settings = settings
        let mode = settings.festiveMode
        self.mode = mode
        self.isActive = FestiveSeason.shouldShow(mode)
        observeSystemChanges()
        scheduleNextBoundary()
    }

    /// Recompute from the wall clock and re-arm the next boundary.
    func refresh() {
        let active = FestiveSeason.shouldShow(mode)
        if active != isActive { isActive = active }
        scheduleNextBoundary()
    }

    private func observeSystemChanges() {
        let refreshOnMain: @Sendable (Notification) -> Void = { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        let center = NotificationCenter.default
        observers += [
            center.addObserver(forName: .NSCalendarDayChanged,
                               object: nil, queue: .main, using: refreshOnMain),
            center.addObserver(forName: .NSSystemClockDidChange,
                               object: nil, queue: .main, using: refreshOnMain),
            center.addObserver(forName: .NSSystemTimeZoneDidChange,
                               object: nil, queue: .main, using: refreshOnMain),
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification,
                object: nil, queue: .main, using: refreshOnMain)
        ]
    }

    private func scheduleNextBoundary() {
        timer?.invalidate()
        timer = nil
        guard mode == .automatic,
              let next = FestiveSeason.nextTransition(after: .now) else { return }
        // +1 s grace so the boundary has definitely passed.
        let delay = max(1, next.timeIntervalSinceNow + 1)
        timer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }
}

// MARK: - Backdrop (behind content)

/// Warm corner glow plus snowfall. Sits above the app canvas and below content
/// so text stays crisp.
struct FestiveBackdrop: View {
    var density: Int = 46
    var intensity: Double = 0.55

    var body: some View {
        ZStack {
            FestiveGlow(intensity: intensity)
            FestiveSnowfall(density: density, intensity: intensity)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Chrome (above content)

/// Edge garlands and corner trees. Above content, but never receives hits and
/// is hidden from assistive technology.
struct FestiveChrome: View {
    var topBulbs: Int = 9
    var bottomBulbs: Int = 11
    var trees: FestiveTrees = .pair
    var treeScale: CGFloat = 1

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                FestiveEdgeTrim(edge: .top, bulbs: topBulbs)
                Spacer(minLength: 0)
                FestiveEdgeTrim(edge: .bottom, bulbs: bottomBulbs)
            }
            treesView
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var treesView: some View {
        switch trees {
        case .none:
            EmptyView()
        case .pair:
            HStack(alignment: .bottom, spacing: 2) {
                FestiveTree(height: 20 * treeScale).opacity(0.36)
                FestiveTree(height: 30 * treeScale).opacity(0.48)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .padding(.trailing, 12)
            .padding(.bottom, 3)
        case .single:
            FestiveTree(height: 21 * treeScale)
                .opacity(0.48)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(.trailing, 10)
                .padding(.bottom, 34)
        case .corners:
            ZStack {
                FestiveTree(height: 40 * treeScale)
                    .opacity(0.62)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .padding(.leading, 26)
                    .padding(.bottom, 6)
                FestiveTree(height: 30 * treeScale)
                    .opacity(0.5)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(.trailing, 30)
                    .padding(.bottom, 6)
            }
        }
    }
}

enum FestiveTrees {
    case none, pair, single, corners
}

// MARK: - Glow

struct FestiveGlow: View {
    @Environment(\.colorScheme) private var scheme
    var intensity: Double = 1

    var body: some View {
        RadialGradient(
            colors: [glowColor.opacity(baseOpacity * intensity), .clear],
            center: UnitPoint(x: 0.88, y: -0.08),
            startRadius: 0,
            endRadius: 520)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var glowColor: Color {
        scheme == .dark
            ? Color(red: 1, green: 200 / 255, blue: 120 / 255)
            : Color(red: 1, green: 180 / 255, blue: 90 / 255)
    }

    private var baseOpacity: Double { scheme == .dark ? 0.20 : 0.13 }
}

// MARK: - Snowfall

/// One canvas, ~20 fps, a few dozen deterministic flakes. No per-flake views
/// and no images. Reduce Motion turns it into a still scatter.
struct FestiveSnowfall: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var density: Int = 46
    var intensity: Double = 0.6
    @State private var start = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: reduceMotion)) { timeline in
            Canvas { context, size in
                let elapsed = reduceMotion ? 0 : timeline.date.timeIntervalSince(start)
                draw(in: &context, size: size, elapsed: elapsed)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var flakeColor: Color {
        scheme == .dark
            ? Color(red: 238 / 255, green: 243 / 255, blue: 255 / 255)
            : Color(red: 90 / 255, green: 111 / 255, blue: 156 / 255)
    }

    private func draw(in context: inout GraphicsContext, size: CGSize, elapsed: TimeInterval) {
        guard size.width > 1, size.height > 1 else { return }
        let count = max(0, density)
        let lightScale = scheme == .light ? 1.55 : 1.0
        let span = Double(size.height) + 24

        for i in 0..<count {
            let u1 = Self.unit(i, 1), u2 = Self.unit(i, 3), u3 = Self.unit(i, 5)
            let u4 = Self.unit(i, 7), u5 = Self.unit(i, 9), u6 = Self.unit(i, 11)
            let u7 = Self.unit(i, 13)

            let radius = 1.2 + u2 * 2.6
            let speed = span / (9 + u3 * 14)
            let sway = 3.0 + u5 * 10.0
            let phase = u6 * .pi * 2
            let travel = (elapsed * speed + u1 * span).truncatingRemainder(dividingBy: span)
            let y = reduceMotion ? (u6 * Double(size.height)) : travel - 12
            let x = Double(size.width) * u7 + sin(elapsed * 0.5 + phase) * sway
            let alpha = min(1, (0.22 + u4 * 0.5) * intensity * lightScale)

            let rect = CGRect(x: CGFloat(x - radius), y: CGFloat(y - radius),
                              width: CGFloat(radius * 2), height: CGFloat(radius * 2))
            context.fill(Path(ellipseIn: rect), with: .color(flakeColor.opacity(alpha)))
        }
    }

    /// Deterministic 0…1 value per index — stable across redraws.
    private static func unit(_ index: Int, _ salt: Int) -> Double {
        var x = UInt64(bitPattern: Int64(index &* 374_761_393 &+ salt &* 668_265_263))
        x = (x ^ (x >> 13)) &* 1_274_126_177
        x = x ^ (x >> 16)
        return Double(x % 100_000) / 100_000.0
    }
}

// MARK: - Edge garland

struct FestiveEdgeTrim: View {
    enum Edge { case top, bottom }

    var edge: Edge = .bottom
    var bulbs: Int = 9
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()

    private static let palette: [Color] = [
        Color(red: 1.00, green: 0.82, blue: 0.48),
        Color(red: 1.00, green: 0.60, blue: 0.46),
        Color(red: 1.00, green: 0.95, blue: 0.84),
        Color(red: 0.91, green: 0.38, blue: 0.18),
        Color(red: 1.00, green: 0.77, blue: 0.42)
    ]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 12.0, paused: reduceMotion)) { timeline in
            Canvas { context, size in
                let time = reduceMotion ? 0 : timeline.date.timeIntervalSince(start)
                draw(in: &context, size: size, time: time)
            }
        }
        .frame(height: edge == .top ? 9 : 12)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func draw(in context: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        let y = edge == .top ? 5.0 : Double(size.height) - 1.0
        let x0 = Double(size.width) * 0.04
        let x1 = Double(size.width) * 0.96

        var line = Path()
        line.move(to: CGPoint(x: CGFloat(x0), y: CGFloat(y)))
        line.addLine(to: CGPoint(x: CGFloat(x1), y: CGFloat(y)))
        context.stroke(line, with: .linearGradient(
            Gradient(colors: [
                .clear,
                Color(red: 1, green: 0.77, blue: 0.47).opacity(0.42),
                Color(red: 0.91, green: 0.38, blue: 0.18).opacity(0.42),
                Color(red: 1, green: 0.77, blue: 0.47).opacity(0.42),
                .clear
            ]),
            startPoint: CGPoint(x: CGFloat(x0), y: CGFloat(y)),
            endPoint: CGPoint(x: CGFloat(x1), y: CGFloat(y))),
            lineWidth: 1)

        let radius = edge == .top ? 1.25 : 1.5
        let cy = edge == .top ? 3.0 : Double(size.height) - 2.5
        for i in 0..<max(0, bulbs) {
            let x = Double(size.width) * (0.05 + 0.90 * Double(i) / Double(max(1, bulbs - 1)))
            let pulse = 0.22 + 0.73 * (0.5 + 0.5 * sin(time * 1.7 + Double(i) * 1.3))
            let alpha = reduceMotion ? 0.6 : pulse
            let rect = CGRect(x: CGFloat(x - radius), y: CGFloat(cy - radius),
                              width: CGFloat(radius * 2), height: CGFloat(radius * 2))
            context.fill(Path(ellipseIn: rect),
                         with: .color(Self.palette[i % Self.palette.count].opacity(alpha)))
        }
    }
}

// MARK: - Tree

struct FestiveTree: View {
    var height: CGFloat = 30
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { context, size in
            let sx = size.width / 24
            let sy = size.height / 32

            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: x * sx, y: y * sy)
            }
            func tri(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) -> Path {
                var path = Path()
                path.addLines([a, b, c])
                path.closeSubpath()
                return path
            }

            let foliage = scheme == .dark
                ? Color(red: 47 / 255, green: 107 / 255, blue: 79 / 255)
                : Color(red: 43 / 255, green: 95 / 255, blue: 71 / 255)
            let trunk = scheme == .dark
                ? Color(red: 106 / 255, green: 69 / 255, blue: 44 / 255)
                : Color(red: 107 / 255, green: 74 / 255, blue: 48 / 255)
            let star = scheme == .dark
                ? Color(red: 1, green: 210 / 255, blue: 122 / 255)
                : Color(red: 217 / 255, green: 155 / 255, blue: 0)

            context.fill(
                Path(ellipseIn: CGRect(x: 10.5 * sx, y: 1.1 * sy,
                                       width: 3 * sx, height: 3 * sy)),
                with: .color(star))
            context.fill(tri(p(12, 4), p(18.5, 13), p(5.5, 13)), with: .color(foliage))
            context.fill(tri(p(12, 10), p(20.5, 21), p(3.5, 21)), with: .color(foliage))
            context.fill(tri(p(12, 17), p(22.5, 29), p(1.5, 29)), with: .color(foliage))
            context.fill(
                Path(CGRect(x: 10.4 * sx, y: 29 * sy,
                            width: 3.2 * sx, height: 2.6 * sy)),
                with: .color(trunk))
        }
        .frame(width: height * 24 / 32, height: height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Small marks

/// Spec §4.6: the two quietest seasonal marks — a tiny evergreen and a
/// snowflake beside the maker's signature. Decorative only, 55% opacity.
struct FestiveMakerMark: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 4) {
            FestiveTree(height: 11)
            Image(systemName: "snowflake")
                .font(.system(size: 8, weight: .medium))
                .foregroundStyle(scheme == .dark
                    ? Color(red: 0.94, green: 0.96, blue: 1.0)
                    : Color(red: 0.58, green: 0.68, blue: 0.86))
        }
        .opacity(0.55)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Snowbank

struct FestiveSnowbank: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Ellipse()
            .fill(LinearGradient(colors: [bankColor, .clear],
                                 startPoint: .bottom, endPoint: .top))
            .frame(height: 44)
            .frame(maxWidth: .infinity)
            .offset(y: 14)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var bankColor: Color {
        scheme == .dark
            ? Color.white.opacity(0.18)
            : Color(red: 90 / 255, green: 111 / 255, blue: 156 / 255).opacity(0.14)
    }
}
