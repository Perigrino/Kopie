# Festive Layer — portable implementation spec

A quiet seasonal treatment for an app's ambient surfaces: snowfall, a warm
corner glow, a twinkling edge garland, small evergreen trees, and a festive
line on the launch splash. It is deliberately cheap, optional, and absent from
functional surfaces.

This document is self-contained. Hand it to an agent working in another app;
it contains the behavior, exact values, and reference implementations needed to
reproduce the same result.

---

## 1. Design intent

- **Not a theme.** The app keeps its own palette, layout, and components. The
  festive layer is a thin overlay on top of the existing canvas.
- **Quiet first.** It should be noticed only when looked at — a warm cue that
  the season is near, not a Christmas takeover.
- **Never in the way.** No layout changes, no hit testing, no new chrome, no
  blocking work. Clipboard/history/functional surfaces stay untouched.
- **Cheap.** One canvas redraw at ~20 fps, a few dozen circles, no images, no
  per-element timers.
- **Respectful.** Reduce Motion stops all falling/twinkling. The user can turn
  it off, or force it on, in Settings.
- **Honest window.** By default it appears only **Nov 25 → Jan 6** inclusive,
  judged in the user's local calendar.

---

## 2. Season logic

### 2.1 Window

| Date (local)        | Active |
|---------------------|--------|
| Jan 1 – Jan 6       | yes    |
| Jan 7 – Nov 24      | no     |
| Nov 25 – Nov 30     | yes    |
| Dec 1 – Dec 31      | yes    |

The window is **inclusive** at both ends. Use the user's current calendar and
time zone; the season begins and ends at their local midnight.

### 2.2 Modes

| Mode        | Behavior |
|-------------|----------|
| `automatic` | On inside the season window, off outside. Switches itself at the boundaries (§2.4). **Default.** |
| `always`    | Show all year. |
| `off`       | Never show. |

Unknown persisted values must fall back to `automatic` (preference healing).

### 2.3 Greeting copy

Only when the layer is active:

| Month            | Greeting |
|------------------|----------|
| December         | `Merry Christmas! 🎄` |
| January          | `Happy New Year! ✨` |
| Nov 25 – Nov 30  | `Happy Holidays! ❄️` |
| Off-season       | Keep the app's normal greeting unchanged. |

The greeting replaces the launch splash's normal line (e.g. "Hey there! 👋")
for the duration of the season. It is the only text the layer adds.

### 2.4 Automatic boundary transitions

`automatic` is a **live state**, not a check performed once at launch. The layer
must:

- **Turn itself on** at 00:00 local time on **November 25**.
- **Turn itself off** at 00:00 local time on **January 7** (the first instant
  after January 6).

No relaunch, window reopen, or user action may be required. Re-evaluate when:

| Event | Why |
|-------|-----|
| The next boundary arrives while the app is running | The common case: the app is left open overnight. |
| The app launches or an ambient window opens | A mid-season launch must show the layer immediately. |
| The system wakes from sleep | Timers do not fire reliably during sleep, so re-check on wake. |
| The time zone changes | Local midnight moves. |
| The system clock changes manually | The wall clock can jump forwards or backwards. |
| The calendar day changes | Cheap safety net for long-running sessions. |

Implementation shape:

1. Compute `nextTransition(after:)` — the next instant the window opens or
   closes, in the user's calendar.
2. Schedule **one** one-shot refresh for that instant, plus a small grace
   period (e.g. +1 second) so the boundary has definitely passed.
3. On refresh: recompute `isActive`, update the observable state, then schedule
   the following transition. Coalesce so only one timer ever exists.
4. Also refresh on wake, time-zone change, clock change, and day change; after
   every refresh, reschedule.
5. Do not poll continuously. The one-shot boundary timer is exact; the event
   hooks are the safety net.

The value the views read must be the **observable** state, not a fresh
`Date.now` check inside `body`. A view that is never redrawn at midnight would
otherwise keep the old state indefinitely.

When `automatic` is selected and the app is running as the window opens, the
layer fades in (~350 ms); when the window closes, it fades out. `always`
ignores the window entirely. `off` ignores both. Changing the mode must cancel
any pending boundary timer and reschedule only when the new mode is
`automatic`.

---

## 3. Visual tokens

The layer uses two families of color:

1. **Seasonal accents** (warm gold/amber), independent of the app's brand.
2. **Snow/evergreen neutrals**, tuned per light/dark appearance.

If the target app has its own accent, the gold may be tinted toward it, but do
not recolor the evergreens or the snow.

### 3.1 Dark appearance

| Token            | Value |
|------------------|-------|
| Snow flake       | `#EEF3FF` |
| Warm glow        | `rgba(255, 200, 120, 0.20)` |
| Garland gold     | `rgba(255, 196, 120, 0.42)` |
| Garland accent   | `rgba(233, 98, 47, 0.42)` (or brand accent at 42%) |
| Bulb palette     | `#FFD27A`, `#FF9A76`, `#FFF1D6`, `#E9622F`, `#FFC46B` |
| Tree foliage     | `#2F6B4F` |
| Tree trunk       | `#6A452C` |
| Tree star        | `#FFD27A` |
| Snowbank         | `rgba(255, 255, 255, 0.18)` |

### 3.2 Light appearance

| Token            | Value |
|------------------|-------|
| Snow flake       | `#5A6F9C` |
| Snow halo        | `0 0 1.5px rgba(255, 255, 255, 0.55)` |
| Warm glow        | `rgba(255, 180, 90, 0.13)` |
| Garland gold     | `rgba(255, 196, 120, 0.42)` |
| Garland accent   | `rgba(233, 98, 47, 0.42)` |
| Bulb palette     | same as dark, with a warm shadow |
| Tree foliage     | `#2B5F47` |
| Tree trunk       | `#6B4A30` |
| Tree star        | `#D99B00` |
| Snowbank         | `rgba(90, 111, 156, 0.14)` |

**Light-mode visibility rule:** the soft blue that reads on black nearly
disappears on warm paper. Use the darker `#5A6F9C`, raise opacity ~1.55×, and
add a faint white halo behind each flake. This is the single most important
cross-app fix.

---

## 4. Layers

Render order, back to front:

1. App canvas (unchanged).
2. Warm glow.
3. Snowfall.
4. App content.
5. Edge garland (top and bottom).
6. Corner trees and small marks.
7. Snowbank (splash only, behind content is also fine).

Snow and glow sit **behind** content so text stays crisp. Garland, trees, and
marks may sit **above** content, but must be `pointer-events: none` /
`allowsHitTesting(false)` and hidden from accessibility.

### 4.1 Warm glow

A single radial gradient in the top-right corner:

```
radial-gradient(520px 360px at 88% -8%,
  <warm glow>, transparent 72%)
```

Dark: `rgba(255, 200, 120, 0.20)` · Light: `rgba(255, 180, 90, 0.13)`.

No animation. It is the "tree lights are on in the next room" cue.

### 4.2 Snowfall

Use one canvas (or one particle system), not one view per flake.

| Property        | Value |
|-----------------|-------|
| Flake count     | 55 at full density (main window); scale by surface: popover ~0.55×, splash ~0.7× |
| Radius          | `1.2 + rand * 2.6` px → 1.2–3.8 px |
| Fall duration   | `9 + rand * 14` s → 9–23 s |
| Opacity         | `0.22 + rand * 0.50` → 0.22–0.72; light mode ×1.55 |
| Horizontal sway | `sin(t * 0.5 + phase) * (3…13 px)` |
| Drift           | ±30 px over the fall |
| Redraw          | ~20 fps (`minimumInterval: 1/20`) |
| Start position  | `top: -8%`, end `top: 108%` |
| Edge fade       | opacity 0 at 0%, full at 8%, full at 90%, 0 at 100% |

Deterministic pseudo-random per index is required so flakes do not jump when
the view re-renders. Use a hash (see §7.1) rather than `random()` at draw time.

**Reduce Motion:** draw the same deterministic scatter at fixed positions
(`top = rand * 100%`), no animation, no redraw loop.

### 4.3 Edge garland (top and bottom)

A 1 px hairline that fades out at both ends, with a handful of tiny twinkling
bulbs sitting on it.

| Property        | Top edge | Bottom edge |
|-----------------|----------|-------------|
| Strip height    | 9 px     | 12 px       |
| Hairline y      | 5 px from top | 1 px from bottom |
| Hairline inset  | 4% each side | 0 (full width) |
| Bulb size       | 2.5 px   | 3 px        |
| Bulb y          | 3 px from top | 1.5 px from bottom |
| Bulb count      | main 9, popover 7 | main 11, popover 7, splash 9 |
| Bulb colors     | `#FFD27A`, `#FF9A76`, `#FFF1D6`, `#E9622F`, `#FFC46B`, cycling |
| Twinkle         | `0%,100% { opacity:.22; scale:.85 }`, `50% { opacity:.95; scale:1 }` |
| Twinkle duration| `3.4 + rand * 2.8` s, negative delay to desync |

Hairline gradient (left → right):

```
transparent → gold 42% → accent 42% → gold 42% → transparent
```

**Reduce Motion:** bulbs static at ~60% opacity; no twinkle animation.

### 4.4 Little evergreen trees

Small SVG/canvas trees in the bottom corners. Geometry (viewBox `0 0 24 32`):

```
star:   circle cx=12 cy=2.6 r=1.5
tier 1: polygon 12,4   18.5,13   5.5,13
tier 2: polygon 12,10  20.5,21   3.5,21
tier 3: polygon 12,17  22.5,29   1.5,29
trunk:  rect x=10.4 y=29 w=3.2 h=2.6 rx=.6
```

| Placement        | Size (w×h) | Offset | Opacity |
|------------------|-----------|--------|---------|
| Main, bottom-right | 22×30    | right 14, bottom 5 | 0.48 |
| Main, behind it    | 14×20    | right 33, bottom 4 | 0.36 |
| Popover, bottom-right | 15×21 | right 10, bottom 4 | 0.48 |
| Splash, bottom-left | 30×40   | left 26, bottom 6 | 0.62 |
| Splash, bottom-right| 22×30   | right 30, bottom 6 | 0.50 |
| Inline (footer)    | 11×15    | inline | 0.55 |

Add `drop-shadow(0 2px 3px rgba(0,0,0,.28))` in dark; a softer shadow in light.
No animation.

### 4.5 Snowbank (splash only)

A soft drift at the bottom of the splash so the flakes appear to land:

```
position: absolute; left:-4%; right:-4%; bottom:-6px; height:30px;
border-radius: 50% 50% 0 0 / 100% 100% 0 0;
background: linear-gradient(to top, <snowbank>, transparent 90%);
```

### 4.6 Small marks

- Sidebar/footer: a tiny inline tree + `❄` beside the maker mark, ~55% opacity.
- Titlebar: a faint `❄` on the right, ~45% opacity.
- Both fade to zero with the Festive toggle.

---

## 5. Behavior

### 5.1 Toggle

One setting controls **everything** (glow, snow, garland, trees, snowbank,
greeting). Turning it off fades the decorative layers out over ~350 ms; the
greeting reverts to the app's normal line. There are no separate toggles.
In `automatic`, the same fade happens by itself at the season boundaries
(§2.4).

### 5.2 Reduce Motion

When the OS "Reduce Motion" accessibility setting is on:

- Snow becomes a still scatter (same deterministic positions, no fall).
- Bulbs stop twinkling and sit at ~60% opacity.
- No other layer animates anyway.

### 5.3 Hit testing and accessibility

- All decorative layers: `pointer-events: none` / `.allowsHitTesting(false)`.
- Hide from assistive technology (`aria-hidden="true"` /
  `.accessibilityHidden(true)`); the layer carries no information.
- Never place the layer over a control in a way that changes its hit area.
- Never show it on functional surfaces: settings forms, dialogs, confirmations,
  onboarding steps (other than the splash), or any modal that asks for input.

### 5.4 Interaction with app content

- Snow/glow are behind content. On translucent cards they may show through
  faintly — that is intended.
- Garland/trees are above content but small and low-opacity; keep them at the
  edges, never over a row of text or a button.

---

## 6. Performance budget

| Budget              | Target |
|---------------------|--------|
| Draw calls          | 1 canvas for snow, 1 per garland edge (or share one) |
| Redraw rate         | ≤ 20 fps, paused when Reduce Motion |
| Flake count         | 30–60 |
| Images / assets     | none |
| Timers              | none beyond the redraw schedule |
| Layout impact       | none (absolute overlay) |
| Memory              | no retained per-flake views |

If the platform cannot run a canvas at 20 fps cheaply, lower to 12–15 fps or
reduce flake count; do not animate per-flake views.

---

## 7. Reference implementation — web

The canonical visual reference is `docs/festive-preview.html` (dark/light,
festive on/off, density, reduce motion, greeting date). Key excerpts:

### 7.1 Deterministic pseudo-random

```js
function unit(i, salt) {
  let x = (i * 374761393 + salt * 668265263) >>> 0;
  x = (x ^ (x >>> 13)) >>> 0;
  x = Math.imul(x, 1274126177) >>> 0;
  x = (x ^ (x >>> 16)) >>> 0;
  return (x % 100000) / 100000;
}
```

### 7.2 Snow

```css
.snow { position:absolute; inset:0; overflow:hidden; pointer-events:none; z-index:1; }
.flake {
  position:absolute; top:-8%; border-radius:50%;
  background: var(--flake);
  animation-name: fall;
  animation-timing-function: linear;
  animation-iteration-count: infinite;
  will-change: top, transform;
}
@keyframes fall {
  0%   { top:-8%;  transform:translateX(0); opacity:0; }
  8%   { opacity: calc(var(--op) * var(--op-scale, 1)); }
  90%  { opacity: calc(var(--op) * var(--op-scale, 1)); }
  100% { top:108%; transform:translateX(var(--drift)); opacity:0; }
}
/* light mode needs more weight than dark */
[data-scheme="light"] .snow { --op-scale: 1.55; }
[data-scheme="light"] .flake {
  box-shadow: 0 0 1.5px rgba(255,255,255,.55);
}
```

Flake creation:

```js
const size = 1.2 + unit(i, 3) * 2.6;
const dur  = 9 + unit(i, 5) * 14;
flake.style.left = (unit(i, 1) * 100) + "%";
flake.style.width = flake.style.height = size.toFixed(2) + "px";
flake.style.setProperty("--op", (0.22 + unit(i, 7) * 0.5).toFixed(2));
flake.style.setProperty("--drift", ((unit(i, 9) - 0.5) * 60).toFixed(1) + "px");
flake.style.setProperty("--still", (unit(i, 11) * 100).toFixed(1) + "%");
flake.style.animationDuration = dur.toFixed(1) + "s";
flake.style.animationDelay = (-unit(i, 13) * dur).toFixed(1) + "s";
```

### 7.3 Garland

```css
.festive-garland { position:absolute; left:0; right:0; top:0; height:9px;
  z-index:4; pointer-events:none; }
.festive-garland::before {
  content:""; position:absolute; left:4%; right:4%; top:5px; height:1px;
  background: linear-gradient(90deg, transparent,
    rgba(255,196,120,.42) 12%, rgba(233,98,47,.42) 50%,
    rgba(255,196,120,.42) 88%, transparent);
}
.festive-garland .bulb {
  position:absolute; top:3px; width:2.5px; height:2.5px;
  border-radius:50%; background:var(--bulb);
  box-shadow:0 0 5px var(--bulb);
  animation: twinkle 4s ease-in-out infinite;
}
@keyframes twinkle {
  0%,100% { opacity:.22; transform:scale(.85); }
  50%     { opacity:.95; transform:scale(1); }
}
```

The bottom trim mirrors this at `height:12px`, hairline `bottom:0`, bulbs
`bottom:1.5px`, size `3px`.

### 7.4 Tree (SVG)

```html
<svg class="tree" viewBox="0 0 24 32" aria-hidden="true">
  <circle cx="12" cy="2.6" r="1.5"/>
  <polygon points="12,4 18.5,13 5.5,13"/>
  <polygon points="12,10 20.5,21 3.5,21"/>
  <polygon points="12,17 22.5,29 1.5,29"/>
  <rect x="10.4" y="29" width="3.2" height="2.6" rx=".6"/>
</svg>
```

```css
.tree polygon { fill: var(--tree); }
.tree rect    { fill: var(--trunk); }
.tree circle  { fill: var(--tree-star); }
.tree { position:absolute; z-index:3; pointer-events:none; opacity:.48;
  filter: drop-shadow(0 2px 3px rgba(0,0,0,.28)); }
```

---

## 8. Reference implementation — SwiftUI (macOS 13+)

### 8.1 Season + mode (pure, testable)

```swift
public enum FestiveMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case automatic, always, off
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .automatic: "Automatic"
        case .always: "Always"
        case .off: "Off"
        }
    }
    public var caption: String {
        switch self {
        case .automatic: "A quiet snowfall and a warm glow appear from late November through early January."
        case .always: "Keep the seasonal snowfall and warm glow on all year."
        case .off: "No seasonal touches."
        }
    }
}

public enum FestiveSeason {
    public static func isActive(on date: Date = .now,
                                calendar: Calendar = .current) -> Bool {
        let p = calendar.dateComponents([.month, .day], from: date)
        guard let m = p.month, let d = p.day else { return false }
        switch m {
        case 11: return d >= 25
        case 12: return true
        case 1:  return d <= 6
        default: return false
        }
    }

    public static func shouldShow(_ mode: FestiveMode,
                                  on date: Date = .now,
                                  calendar: Calendar = .current) -> Bool {
        switch mode {
        case .off:       return false
        case .always:    return true
        case .automatic: return isActive(on: date, calendar: calendar)
        }
    }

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
    /// Boundaries are local midnight on Nov 25 (open) and Jan 7 (close).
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
```

### 8.1b One observable schedule at the app root

Create **one** `FestiveSchedule` for the whole app and inject it; do not let
each view create its own (that would create multiple timers and disagree at a
boundary).

```swift
import SwiftUI
import AppKit

@MainActor
final class FestiveSchedule: ObservableObject {
    @Published private(set) var isActive: Bool
    @Published var mode: FestiveMode {
        didSet {
            defaults.set(mode.rawValue, forKey: SettingsStore.Keys.festiveMode)
            refresh()
        }
    }

    private let defaults: UserDefaults
    private var timer: Timer?
    private var defaultObservers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let raw = defaults.string(forKey: SettingsStore.Keys.festiveMode)
        let mode = raw.flatMap(FestiveMode.init(rawValue:)) ?? .automatic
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
        let center = NotificationCenter.default
        let refreshOnMain: (Notification) -> Void = { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        defaultObservers = [
            center.addObserver(forName: .NSCalendarDayChanged,
                               object: nil, queue: .main, using: refreshOnMain),
            center.addObserver(forName: .NSSystemClockDidChange,
                               object: nil, queue: .main, using: refreshOnMain),
            center.addObserver(forName: .NSSystemTimeZoneDidChange,
                               object: nil, queue: .main, using: refreshOnMain)
        ]
        let workspace = NSWorkspace.shared.notificationCenter
        workspaceObservers = [
            workspace.addObserver(forName: NSWorkspace.didWakeNotification,
                                  object: nil, queue: .main, using: refreshOnMain)
        ]
    }

    private func scheduleNextBoundary() {
        timer?.invalidate()
        timer = nil
        guard mode == .automatic,
              let next = FestiveSeason.nextTransition(after: .now) else { return }
        let delay = max(1, next.timeIntervalSinceNow + 1) // +1 s grace
        timer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    deinit {
        timer?.invalidate()
        defaultObservers.forEach { NotificationCenter.default.removeObserver($0) }
        workspaceObservers.forEach {
            NSWorkspace.shared.notificationCenter.removeObserver($0)
        }
    }
}
```

Root wiring:

```swift
@StateObject private var festive = FestiveSchedule()

// …in the ambient view:
if festive.isActive {
    FestiveGlow()
    FestiveSnowfall(density: 46, intensity: 0.55)
}
```

Add `.animation(.easeInOut(duration: 0.35), value: festive.isActive)` on the
container so the boundary change fades rather than pops.

### 8.1c Tests for the pure logic

Use a fixed Gregorian calendar in UTC so the tests never depend on the machine.

```swift
private func utcCalendar() -> Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
}

private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
    utcCalendar().date(from: DateComponents(year: y, month: m, day: d))!
}

func testWindowBoundaries() {
    let cal = utcCalendar()
    XCTAssertFalse(FestiveSeason.isActive(on: date(2026, 11, 24), calendar: cal))
    XCTAssertTrue(FestiveSeason.isActive(on: date(2026, 11, 25), calendar: cal))
    XCTAssertTrue(FestiveSeason.isActive(on: date(2026, 12, 31), calendar: cal))
    XCTAssertTrue(FestiveSeason.isActive(on: date(2027, 1, 6), calendar: cal))
    XCTAssertFalse(FestiveSeason.isActive(on: date(2027, 1, 7), calendar: cal))
    XCTAssertFalse(FestiveSeason.isActive(on: date(2026, 7, 4), calendar: cal))
}

func testNextTransition() {
    let cal = utcCalendar()
    XCTAssertEqual(FestiveSeason.nextTransition(after: date(2026, 11, 20), calendar: cal),
                   date(2026, 11, 25))
    XCTAssertEqual(FestiveSeason.nextTransition(after: date(2026, 11, 26), calendar: cal),
                   date(2027, 1, 7))
    XCTAssertEqual(FestiveSeason.nextTransition(after: date(2026, 12, 31), calendar: cal),
                   date(2027, 1, 7))
    XCTAssertEqual(FestiveSeason.nextTransition(after: date(2027, 1, 3), calendar: cal),
                   date(2027, 1, 7))
    XCTAssertEqual(FestiveSeason.nextTransition(after: date(2027, 1, 7), calendar: cal),
                   date(2027, 11, 25))
    XCTAssertEqual(FestiveSeason.nextTransition(after: date(2026, 7, 4), calendar: cal),
                   date(2026, 11, 25))
}
```

### 8.2 Snowfall

```swift
struct FestiveSnowfall: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var density: Int = 46
    var intensity: Double = 0.6
    @State private var start = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: reduceMotion)) { timeline in
            Canvas { context, size in
                let t = reduceMotion ? 0 : timeline.date.timeIntervalSince(start)
                draw(in: &context, size: size, time: t)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var flakeColor: Color {
        scheme == .dark
            ? Color(red: 238/255, green: 243/255, blue: 255/255)
            : Color(red: 90/255, green: 111/255, blue: 156/255)
    }

    private func draw(in ctx: inout GraphicsContext, size: CGSize, time: TimeInterval) {
        guard size.width > 1, size.height > 1 else { return }
        let lightScale = scheme == .light ? 1.55 : 1.0
        for i in 0..<density {
            let u1 = Self.unit(i, 1), u2 = Self.unit(i, 3), u3 = Self.unit(i, 5)
            let u4 = Self.unit(i, 7), u5 = Self.unit(i, 9), u6 = Self.unit(i, 11)
            let u7 = Self.unit(i, 13)

            let radius = 1.2 + u2 * 2.6
            let speed  = (Double(size.height) + 24) / (9 + u3 * 14) // px/s
            let sway   = 3.0 + u5 * 10.0
            let phase  = u6 * .pi * 2
            let span   = Double(size.height) + 24
            let base   = u1 * span
            let y = reduceMotion ? (u6 * Double(size.height)) : (time * speed + base)
                .truncatingRemainder(dividingBy: span) - 12
            let x = Double(size.width) * u7 + sin(time * 0.5 + phase) * sway
            let alpha = (0.22 + u4 * 0.5) * intensity * lightScale
            let rect = CGRect(x: x - radius, y: y - radius,
                              width: radius * 2, height: radius * 2)
            ctx.fill(Path(ellipseIn: rect),
                     with: .color(flakeColor.opacity(min(1, alpha))))
        }
    }

    private static func unit(_ i: Int, _ salt: Int) -> Double {
        var x = UInt64(bitPattern: Int64(i &* 374_761_393 &+ salt &* 668_265_263))
        x = (x ^ (x >> 13)) &* 1_274_126_177
        x = x ^ (x >> 16)
        return Double(x % 100_000) / 100_000.0
    }
}
```

> In Swift, compute positions in `Double` and convert to `CGFloat` only when
> building the `CGRect`; mixing `CGFloat` and `Double` in the math will not
> compile.

### 8.3 Edge garland

```swift
struct FestiveEdgeTrim: View {
    enum Edge { case top, bottom }
    var edge: Edge = .bottom
    var bulbs: Int = 9
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()

    private let palette: [Color] = [
        Color(red: 1.00, green: 0.82, blue: 0.48),
        Color(red: 1.00, green: 0.60, blue: 0.46),
        Color(red: 1.00, green: 0.95, blue: 0.84),
        Color(red: 0.91, green: 0.38, blue: 0.18),
        Color(red: 1.00, green: 0.77, blue: 0.42)
    ]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 12.0, paused: reduceMotion)) { timeline in
            Canvas { ctx, size in
                let t = reduceMotion ? 0 : timeline.date.timeIntervalSince(start)
                let y = edge == .top ? 5.0 : size.height - 1.0
                var line = Path()
                line.move(to: CGPoint(x: size.width * 0.04, y: y))
                line.addLine(to: CGPoint(x: size.width * 0.96, y: y))
                ctx.stroke(line, with: .linearGradient(
                    Gradient(colors: [
                        .clear,
                        Color(red: 1, green: 0.77, blue: 0.47).opacity(0.42),
                        Color(red: 0.91, green: 0.38, blue: 0.18).opacity(0.42),
                        Color(red: 1, green: 0.77, blue: 0.47).opacity(0.42),
                        .clear
                    ]),
                    startPoint: CGPoint(x: size.width * 0.04, y: y),
                    endPoint: CGPoint(x: size.width * 0.96, y: y)),
                    lineWidth: 1)

                let r: CGFloat = edge == .top ? 1.25 : 1.5
                let cy = edge == .top ? 3.0 : size.height - 2.5
                for i in 0..<bulbs {
                    let x = size.width * (0.05 + 0.90 * CGFloat(i) / CGFloat(max(1, bulbs - 1)))
                    let pulse = 0.22 + 0.73 * (0.5 + 0.5 * sin(t * 1.7 + Double(i) * 1.3))
                    let alpha = reduceMotion ? 0.6 : pulse
                    let rect = CGRect(x: x - r, y: cy - r, width: r * 2, height: r * 2)
                    ctx.fill(Path(ellipseIn: rect),
                             with: .color(palette[i % palette.count].opacity(alpha)))
                }
            }
        }
        .frame(height: edge == .top ? 9 : 12)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
```

### 8.4 Tree

```swift
struct FestiveTree: View {
    var height: CGFloat = 30
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { ctx, size in
            let sx = size.width / 24, sy = size.height / 32
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: x * sx, y: y * sy)
            }
            func tri(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) -> Path {
                var path = Path(); path.addLines([a, b, c]); path.closeSubpath(); return path
            }
            let foliage = scheme == .dark
                ? Color(red: 47/255, green: 107/255, blue: 79/255)
                : Color(red: 43/255, green: 95/255, blue: 71/255)
            let trunk = scheme == .dark
                ? Color(red: 106/255, green: 69/255, blue: 44/255)
                : Color(red: 107/255, green: 74/255, blue: 48/255)
            let star = scheme == .dark
                ? Color(red: 1, green: 210/255, blue: 122/255)
                : Color(red: 217/255, green: 155/255, blue: 0)

            ctx.fill(Path(ellipseIn: CGRect(x: p(10.5, 1.1).x, y: p(10.5, 1.1).y,
                                            width: 3 * sx, height: 3 * sy)),
                     with: .color(star))
            ctx.fill(tri(p(12, 4), p(18.5, 13), p(5.5, 13)), with: .color(foliage))
            ctx.fill(tri(p(12, 10), p(20.5, 21), p(3.5, 21)), with: .color(foliage))
            ctx.fill(tri(p(12, 17), p(22.5, 29), p(1.5, 29)), with: .color(foliage))
            ctx.fill(Path(CGRect(x: p(10.4, 29).x, y: p(10.4, 29).y,
                                 width: 3.2 * sx, height: 2.6 * sy)),
                     with: .color(trunk))
        }
        .frame(width: height * 24 / 32, height: height)
        .opacity(0.5)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
```

### 8.5 Integration

```swift
// App root: one schedule for the whole app, injected into every ambient view.
@StateObject private var festive = FestiveSchedule()
// .environmentObject(festive)

// Main window
@EnvironmentObject private var festive: FestiveSchedule

ZStack {
    EmberCanvas(scheme: scheme)                    // existing canvas

    if festive.isActive {
        FestiveGlow()                              // §4.1
        FestiveSnowfall(density: 46, intensity: 0.55)
    }

    mainLayout                                     // existing content

    if festive.isActive {
        VStack(spacing: 0) {
            FestiveEdgeTrim(edge: .top, bulbs: 9)
            Spacer()
            FestiveEdgeTrim(edge: .bottom, bulbs: 11)
        }
        .overlay(alignment: .bottomTrailing) {
            HStack(alignment: .bottom, spacing: 2) {
                FestiveTree(height: 20).opacity(0.36)
                FestiveTree(height: 30)
            }
            .padding(.trailing, 12)
            .padding(.bottom, 3)
        }
    }
}
.animation(.easeInOut(duration: 0.35), value: festive.isActive)

// Popover: same, fewer flakes, one tree, 7 bulbs per edge.
// Splash: snow + glow + trees + trim + snowbank, greeting from FestiveSeason.greeting().
```

Settings:

```swift
@EnvironmentObject private var festive: FestiveSchedule

Section {
    Picker("Festive touches", selection: $festive.mode) {
        ForEach(FestiveMode.allCases) { Text($0.label).tag($0) }
    }
    Text(festive.mode.caption)
        .font(.caption).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
} header: {
    Text("Seasonal")
}
```

Persistence: `FestiveSchedule.mode.didSet` writes the raw string, so Settings
binds to the schedule rather than `@AppStorage` — that keeps the picker, the
timer, and the views on one source of truth. On read, unknown values fall back
to `.automatic`; remove invalid stored values during the app's normal
preference healing pass.

---

## 9. Porting to another app — checklist

1. **Pick the surfaces.** Ambient surfaces only: main window, menu-bar/popover
   surface, launch splash. Not settings, dialogs, or input modals.
2. **Adopt the palette.** Keep the seasonal gold; swap the tree/snow neutrals
   only if the target's light/dark contrast requires it. Re-check light-mode
   snow visibility.
3. **Implement season logic first** (pure function + tests) before any drawing.
4. **Add the settings mode** (`automatic` / `always` / `off`) and persist it.
5. **Add boundary scheduling** (§2.4): one observable state at the app root,
   a one-shot timer for the next transition, and refreshes on day change,
   clock change, time-zone change, and wake. Verify it flips without a relaunch.
6. **Add the glow** (cheapest layer) and verify it sits behind content.
7. **Add snow** as one canvas/particle system; verify Reduce Motion and light
   mode.
8. **Add edge trims**; keep them at the very edges and above content with hit
   testing off.
9. **Add trees and marks** last; keep opacity ≤ 0.5 on content surfaces.
10. **Wire the greeting** into the splash only.
11. **Run the acceptance checks** in §10 on both appearances and both motion
    settings.

### Adaptation notes

- **Web**: CSS keyframes + a small JS flake generator (see §7). Use
  `prefers-reduced-motion` and a persisted class on `<html>`.
- **SwiftUI**: `Canvas` + `TimelineView(.animation(minimumInterval:))` (see §8).
  `TimelineView` pauses automatically when Reduce Motion is honored by passing
  `paused:`.
- **UIKit/AppKit**: one `CADisplayLink` or `CVDisplayLink` at ≤20 fps, or a
  `CAEmitterLayer` for snow. Keep the same counts/timings.
- **Flutter/React Native**: one `CustomPainter` / single `Canvas` component; do
  not create a widget per flake.
- **If the app has no splash**: put the greeting in the app's existing empty
  state or about surface; do not invent a new screen.

---

## 10. Acceptance criteria

- [ ] With `automatic`, nothing renders outside Nov 25 – Jan 6 (local time).
- [ ] An app left running across **Nov 25 00:00 local** turns the layer on by
      itself, with no relaunch or user action.
- [ ] An app left running across **Jan 7 00:00 local** turns it off by itself.
- [ ] Waking from sleep across a boundary re-evaluates immediately.
- [ ] Changing the time zone or the system clock re-evaluates and reschedules.
- [ ] Launching mid-season shows the layer immediately.
- [ ] Only one boundary timer exists; `always` and `off` schedule none.
- [ ] `nextTransition` tests cover Nov 20, Nov 26, Dec 31, Jan 3, Jan 7, and
      July of the same year.
- [ ] With `off`, every festive layer is hidden, including the greeting.
- [ ] With `always`, it renders year-round.
- [ ] Reduce Motion: no falling snow, no twinkling bulbs; still scatter only.
- [ ] Light mode: flakes are clearly visible on the warm/light canvas.
- [ ] Dark mode: flakes are soft, not stark white dots.
- [ ] No layout shift when toggling the layer on/off.
- [ ] No hit-testing changes: every control under the layer still works.
- [ ] Layer is hidden from accessibility.
- [ ] Snow redraws at ≤20 fps and stops when Reduce Motion is on.
- [ ] No images, no per-flake views, no extra timers.
- [ ] Greeting matches the month and reverts off-season.
- [ ] The setting persists across launches; unknown values heal to `automatic`.

---

## 11. Reference files in this repo

- `docs/festive-preview.html` — canonical visual reference: dark/light,
  festive on/off, snow density, reduce motion, greeting date.
- `Sources/KopieCore/Support/FestiveSeason.swift` — season/mode logic.
- `Sources/KopieCore/Support/SettingsStore.swift` — `festiveMode` key and
  accessor.
- `Sources/Kopie/UI/` — where the overlay, garland, trees, and splash greeting
  are integrated in the reference app.

---

## 12. One-paragraph brief for the receiving agent

> Implement a subtle seasonal layer over the app's existing ambient surfaces.
> It appears only from Nov 25 to Jan 6 by default, can be set to Always or Off,
> and must respect Reduce Motion. In Automatic mode it switches itself on at
> 00:00 local on Nov 25 and off at 00:00 local on Jan 7 — without a relaunch —
> re-checking after sleep, time-zone changes, and manual clock changes. The
> layer is: a warm top-right radial glow, a sparse deterministic snowfall drawn
> on one canvas at ≤20 fps, a 1 px top/bottom garland with tiny twinkling bulbs,
> a few small evergreen trees in the bottom corners, and a seasonal line on the
> launch splash. Snow and glow sit behind content; trims and trees sit above it
> but never receive hits and are hidden from accessibility. Light mode uses a
> darker snow blue (`#5A6F9C`) at ~1.55× opacity plus a faint white halo so
> flakes stay visible on light backgrounds. Keep everything cheap: no images,
> no per-flake views, no timers, no layout changes. Use the exact tokens and
> timings in this document.
