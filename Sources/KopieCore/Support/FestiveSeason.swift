import Foundation

/// Whether and how Kopie shows its seasonal (festive) touches.
///
/// These touches are deliberately quiet: a slow snowfall over the canvas, a
/// warm glow in one corner, and a seasonal greeting on the launch splash. They
/// never appear on functional surfaces (Settings panes, dialogs) and never
/// interrupt clipboard work.
public enum FestiveMode: String, CaseIterable, Codable, Identifiable, Sendable {
    /// Show only during the festive window (late November → early January).
    case automatic
    /// Show all year round.
    case always
    /// Never show.
    case off

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .automatic: "Automatic"
        case .always: "Always"
        case .off: "Off"
        }
    }

    /// One-line explanation for Settings.
    public var caption: String {
        switch self {
        case .automatic:
            "A quiet snowfall and a warm glow appear from late November through early January."
        case .always:
            "Keep the seasonal snowfall and warm glow on all year."
        case .off:
            "No seasonal touches."
        }
    }
}

/// The seasonal window and the rules that decide whether festive touches show.
///
/// The window is **November 25 → January 6** inclusive (the run from late
/// November into Epiphany). Dates are judged in the user's local calendar so
/// the season begins and ends at their local midnight.
///
/// Pure and dependency-free so the behaviour is unit-testable with a fixed
/// calendar/time zone instead of the wall clock.
public enum FestiveSeason {

    /// True when `date` falls inside the festive window.
    public static func isActive(on date: Date = .now, calendar: Calendar = .current) -> Bool {
        let parts = calendar.dateComponents([.month, .day], from: date)
        guard let month = parts.month, let day = parts.day else { return false }
        switch month {
        case 11: return false                  // off until December
        case 12: return true                   // all of December
        case 1:  return day <= 6               // Jan 1 → Jan 6
        default: return false
        }
    }

    /// Resolves the user's setting against the calendar.
    public static func shouldShow(_ mode: FestiveMode,
                                  on date: Date = .now,
                                  calendar: Calendar = .current) -> Bool {
        switch mode {
        case .off:       return false
        case .always:    return true
        case .automatic: return isActive(on: date, calendar: calendar)
        }
    }

    /// Resolves the persisted setting (raw value) against the calendar.
    /// Unknown raw values fall back to `.automatic`, matching the app's
    /// preference-healing contract.
    public static func shouldShow(rawMode: String,
                                  on date: Date = .now,
                                  calendar: Calendar = .current) -> Bool {
        shouldShow(FestiveMode(rawValue: rawMode) ?? .automatic, on: date, calendar: calendar)
    }

    /// The seasonal greeting for the splash, or `nil` outside the window.
    public static func greeting(on date: Date = .now,
                                calendar: Calendar = .current) -> String? {
        guard isActive(on: date, calendar: calendar) else { return nil }
        switch calendar.component(.month, from: date) {
        case 12: return "Merry Christmas! 🎄"
        case 1:  return "Happy New Year! ✨"
        default: return "Happy Holidays! ❄️"
        }
    }

    /// The next instant the window opens or closes, strictly after `date`.
    /// Boundaries are local midnight on Dec 1 (open) and Jan 7 (close).
    public static func nextTransition(after date: Date = .now,
                                      calendar: Calendar = .current) -> Date? {
        let year = calendar.component(.year, from: date)
        let candidates = [
            calendar.date(from: DateComponents(year: year, month: 11, day: 25)),
            calendar.date(from: DateComponents(year: year + 1, month: 1, day: 7)),
            calendar.date(from: DateComponents(year: year - 1, month: 11, day: 25)),
            calendar.date(from: DateComponents(year: year, month: 1, day: 7))
        ].compactMap { $0 }
        return candidates.filter { $0 > date }.min()
    }
}
