import AppKit
import CaffeinateCore
import SwiftUI

// MARK: - Design tokens (one place; see CLAUDE.md)

enum Theme {
    /// Coffee orange, dark enough for white text at 4.5:1.
    static let accent = Color(red: 0.78, green: 0.36, blue: 0.0)
    static let width: CGFloat = 272

    enum Space {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 20
    }

    /// One radius scale: the card, and the controls inside it.
    enum Radius {
        static let card: CGFloat = 16
        static let control: CGFloat = 8
    }

    /// Three sizes. Hierarchy comes from weight and colour.
    enum Text {
        static let hero = Font.system(size: 40, weight: .light).monospacedDigit()
        static let body = Font.system(size: 13)
        static let small = Font.system(size: 11)
    }

    static let controlHeight: CGFloat = 26
}

private typealias Space = Theme.Space

// MARK: - Panel

struct Panel: View {
    @EnvironmentObject var model: Model

    var body: some View {
        VStack(spacing: Space.l) {
            TopBar()
            Dial()
            ScreenChoice()
            if !model.others.isEmpty { Others() }
            if let err = model.error { ErrorBanner(message: err) }
        }
        .padding(.horizontal, Space.l)
        .padding(.top, Space.m)
        .padding(.bottom, Space.l)
        .frame(width: Theme.width)
        .font(Theme.Text.body)
        .tint(Theme.accent)
        .animation(.easeInOut(duration: 0.2), value: model.others)
        .animation(.easeInOut(duration: 0.2), value: model.error)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Caffeinate")
    }
}

// MARK: - Top bar: name, and a quiet menu for the rarely used things

struct TopBar: View {
    @EnvironmentObject var model: Model

    var body: some View {
        HStack {
            HStack(spacing: Space.xs + 2) {
                GlyphView(state: model.isActive ? .indefinite : model.others.isEmpty ? .off : .othersAwake, size: 13)
                    .foregroundStyle(model.isActive ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.secondary))
                Text("Caffeinate").font(Theme.Text.small.weight(.semibold)).foregroundStyle(.secondary)
            }
            Spacer()
            Menu {
                Toggle("Open at Login", isOn: Binding(get: { model.opensAtLogin }, set: model.setOpensAtLogin))
                Divider()
                Button("Quit Caffeinate") { NSApp.terminate(nil) }.keyboardShortcut("q")
            } label: {
                Label("More", systemImage: "ellipsis").labelStyle(.iconOnly)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .tint(.secondary)
        }
    }
}

// MARK: - Dial: drag the ring to set the time, click the middle to turn it on or off

struct Dial: View {
    @EnvironmentObject var model: Model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// While dragging: the minutes under the pointer (`.infinity` = until turned off).
    @State private var dragMinutes: Double?
    @State private var lastFraction: Double = 0
    @State private var hoverCenter = false

    static let size: CGFloat = 196
    static let line: CGFloat = 12
    static let maxMinutes = 480.0          // 8h near the end of the ring; the last bit = until turned off
    static let infinityZone = 0.97

    // Square-root scale: half the ring is the first 2 hours, where people actually choose.
    static func fraction(_ minutes: Double) -> Double {
        minutes.isInfinite ? 1 : min(infinityZone - 0.005, sqrt(max(0, minutes) / maxMinutes) * infinityZone)
    }
    static func minutes(_ f: Double) -> Double {
        f >= infinityZone ? .infinity : maxMinutes * pow(f / infinityZone, 2)
    }
    /// Where fraction f of the ring is, in the dial's own coordinates (0 = 12 o'clock, clockwise).
    static func point(fraction f: Double, radius: CGFloat) -> CGPoint {
        let a = f * 2 * .pi
        return CGPoint(x: size / 2 + radius * CGFloat(sin(a)), y: size / 2 - radius * CGFloat(cos(a)))
    }

    static func snap(_ m: Double) -> Double {
        guard m.isFinite else { return m }
        let step: Double = m < 60 ? 5 : m < 180 ? 15 : 30
        return max(5, (m / step).rounded() * step)
    }

    var body: some View {
        let shown = shownMinutes
        let f = Dial.fraction(shown)
        let live = model.isActive || dragMinutes != nil
        let radius = (Dial.size - Dial.line) / 2

        ZStack {
            // inset(by: line/2) puts the stroke's centre exactly on `radius`, the same circle the knob rides on.
            Circle().inset(by: Dial.line / 2).stroke(.quaternary, lineWidth: Dial.line)

            // Accent while running or being set; a quiet preview of the next duration when off.
            Circle()
                .inset(by: Dial.line / 2)
                .trim(from: 0, to: f)
                .stroke(live ? Theme.accent : Theme.accent.opacity(0.3),
                        style: StrokeStyle(lineWidth: Dial.line, lineCap: .round))
                .rotationEffect(.degrees(-90))

            // Placed by explicit coordinates (not offset+rotation), so it always sits on the arc's end.
            Circle()
                .fill(.white)
                .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                .frame(width: Dial.line + 8, height: Dial.line + 8)   // covers the arc's round end cap
                .scaleEffect(dragMinutes != nil ? 1.15 : 1)
                .testFrame("dial-knob")
                .position(Dial.point(fraction: f, radius: radius))
                .accessibilityHidden(true)

            // The ring's drag area is its own layer, so its doughnut-shaped hit area can't swallow the centre.
            Color.clear
                .frame(width: Dial.size, height: Dial.size)
                .contentShape(Ring(width: Dial.line + 24), eoFill: true)
                .gesture(drag())
                .testFrame("dial-ring")

            center
        }
        .frame(width: Dial.size, height: Dial.size)
        .animation(reduceMotion || dragMinutes != nil ? nil : .easeOut(duration: 0.25), value: f)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Keep awake")
        .accessibilityValue(spokenValue)
        .accessibilityHint("Adjust to change the time. Activate to turn on or off.")
        .accessibilityAdjustableAction { direction in
            let steps: [Double] = [15, 30, 60, 120, 240, 480, .infinity]
            let current = model.isActive ? (model.remaining.map { $0 / 60 } ?? .infinity) : shown
            let next = direction == .increment
                ? steps.first { $0 > current + 1 } ?? .infinity
                : steps.last { $0 < current - 1 } ?? 15
            commit(next)
        }
        .accessibilityAction { toggle() }
    }

    // MARK: Centre

    private var center: some View {
        Button(action: toggle) {
            VStack(spacing: Space.xs) {
                Text(bigText)
                    .font(Theme.Text.hero)
                    .foregroundStyle(live ? .primary : .secondary)
                    .contentTransition(.numericText())
                Text(subText)
                    .font(Theme.Text.small)
                    .foregroundStyle(.secondary)
                Text(actionText)
                    .font(Theme.Text.small.weight(.semibold))
                    .foregroundStyle(model.isActive ? AnyShapeStyle(.secondary) : AnyShapeStyle(Theme.accent))
                    .padding(.horizontal, Space.s)
                    .frame(height: 20)
                    .background(Capsule().fill(hoverCenter ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear)))
                    .padding(.top, Space.xs)
            }
            .frame(width: Dial.size - 2 * Dial.line - 24, height: Dial.size - 2 * Dial.line - 24)
            .contentShape(Circle())
        }
        .buttonStyle(Press())
        .testFrame("dial-center")
        .keyboardShortcut(.return, modifiers: [])
        .onHover { hoverCenter = $0 }
        .help(model.isActive ? "Turn off (Return)" : "Turn on (Return)")
    }

    private var live: Bool { model.isActive || dragMinutes != nil }

    private var shownMinutes: Double {
        if let d = dragMinutes { return d }
        if model.isActive { return model.remaining.map { $0 / 60 } ?? .infinity }
        if case .minutes(let m) = model.lastPreset { return Double(m) }
        return .infinity
    }

    private func compact(_ m: Double) -> String {
        m.isInfinite ? "∞" : Format.short(m * 60).replacingOccurrences(of: " ", with: "")
    }

    private var bigText: String {
        if let d = dragMinutes { return compact(d) }
        if let r = model.remaining { return Format.clock(r) }
        if model.isActive { return "∞" }
        return compact(shownMinutes)
    }

    private var subText: String {
        if let m = dragMinutes ?? (model.isActive ? nil : shownMinutes) {
            return m.isInfinite ? "until turned off"
                : "until \(Date().addingTimeInterval(m * 60).formatted(date: .omitted, time: .shortened))"
        }
        if let end = model.session?.end { return "until \(end.formatted(date: .omitted, time: .shortened))" }
        return "until turned off"
    }

    private var actionText: String {
        if dragMinutes != nil { return "Release to set" }
        return model.isActive ? "Turn off" : "Turn on"
    }

    private var spokenValue: String {
        if let r = model.remaining { return "On, \(Format.spoken(r)) left" }
        if model.isActive { return "On until turned off" }
        return "Off. Next: " + (shownMinutes.isInfinite ? "until turned off" : Format.spoken(shownMinutes * 60))
    }

    // MARK: Interaction

    private func toggle() {
        model.isActive ? model.stop() : model.start(model.lastPreset)
    }

    private func drag() -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                let c = Dial.size / 2
                var a = atan2(v.location.x - c, -(v.location.y - c))   // 0 at 12 o'clock, clockwise
                if a < 0 { a += 2 * .pi }
                var f = a / (2 * .pi)
                // Sweeping across 12 o'clock pins to the nearest end instead of wrapping.
                if dragMinutes != nil {
                    if lastFraction > 0.75 && f < 0.25 { f = 1 }
                    if lastFraction < 0.25 && f > 0.75 { f = 0 }
                }
                lastFraction = f
                dragMinutes = Dial.snap(Dial.minutes(f))
            }
            .onEnded { _ in
                if let d = dragMinutes { commit(d) }
                dragMinutes = nil
            }
    }

    private func commit(_ minutes: Double) {
        if minutes.isInfinite { model.start(.untilStopped) } else { model.start(.minutes(Int(minutes))) }
    }
}

/// Hit area for the ring only, so the centre stays a plain button.
private struct Ring: Shape {
    let width: CGFloat
    func path(in rect: CGRect) -> Path {
        var p = Path(ellipseIn: rect)
        p.addPath(Path(ellipseIn: rect.insetBy(dx: width, dy: width)))
        return p
    }
}

private struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

// MARK: - Screen: the one choice people notice. The Mac itself always stays awake.

struct ScreenChoice: View {
    @EnvironmentObject var model: Model

    var body: some View {
        let screenOn = model.modes.contains(.display)
        HStack(spacing: Space.xs) {
            option("Screen stays on", "display", selected: screenOn, id: "screen-on") { model.setScreen(on: true) }
            option("Screen can sleep", "moon", selected: !screenOn, id: "screen-off") { model.setScreen(on: false) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Screen")
    }

    private func option(_ title: String, _ symbol: String, selected: Bool, id: String,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(title, systemImage: symbol) }
            .buttonStyle(Pill(selected: selected))
            .testFrame(id)
            .help("Your Mac keeps running either way")
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Also awake: one quiet line each

struct Others: View {
    @EnvironmentObject var model: Model
    @State private var hovered: Int32?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Divider().padding(.bottom, Space.xs)
            ForEach(model.others.prefix(2)) { h in
                HStack(spacing: Space.s) {
                    GlyphView(state: .othersAwake, size: 11).foregroundStyle(.tertiary)
                    Text(h.displayName).lineLimit(1).truncationMode(.middle)
                        .help(h.endDate == nil ? "No time limit" : "")
                    if let t = time(h) {                     // time only when there is one
                        Text(t).foregroundStyle(.secondary).monospacedDigit()
                    }
                    Spacer(minLength: Space.s)
                    // What it's blocking, as tiny icons (tooltip spells it out).
                    HStack(spacing: Space.xs) {
                        ForEach(Mode.allCases.filter(h.modes.contains)) { m in
                            Image(systemName: blockSymbol(m))
                                .imageScale(.small)
                                .foregroundStyle(.secondary)
                                .help(blockHelp(m))
                        }
                    }
                    .opacity(hovered == h.pid ? 1 : 0)      // only on hover; keeps its space so nothing shifts
                    .animation(.easeOut(duration: 0.15), value: hovered)
                    .testFrame("other-blocks-\(h.pid)")
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Blocking: " + Mode.allCases.filter(h.modes.contains).map(blockHelp).joined(separator: ", "))
                    if model.canStop(h) {
                        Button("Stop") { model.stopOther(h) }
                            .buttonStyle(.plain)
                            .foregroundStyle(Theme.accent)
                            .help("End this caffeinate process (PID \(h.pid))")
                            .accessibilityLabel("Stop \(h.displayName)")
                            .opacity(hovered == h.pid ? 1 : 0)       // only on hover, like the icons
                            .allowsHitTesting(hovered == h.pid)
                            .animation(.easeOut(duration: 0.15), value: hovered)
                    }
                }
                .font(Theme.Text.small)
                .contentShape(Rectangle())
                .onHover { inside in
                    if inside { hovered = h.pid } else if hovered == h.pid { hovered = nil }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func blockSymbol(_ m: Mode) -> String {
        switch m {
        case .display: "display"
        case .system: "laptopcomputer"
        case .sleep: "powerplug"
        }
    }

    private func blockHelp(_ m: Mode) -> String {
        switch m {
        case .display: "Keeps the screen on"
        case .system: "Keeps the Mac from idle sleep"
        case .sleep: "Blocks all sleep (on power adapter)"
        }
    }

    private func time(_ h: Holder) -> String? {
        h.endDate.map { Format.short(max(0, $0.timeIntervalSince(model.now))) }
    }
}

struct ErrorBanner: View {
    @EnvironmentObject var model: Model
    let message: String

    var body: some View {
        HStack(alignment: .top, spacing: Space.s) {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .symbolRenderingMode(.multicolor)
                .font(Theme.Text.small)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Dismiss", systemImage: "xmark") { model.dismissError() }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
        }
        .padding(Space.s)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
    }
}

// MARK: - The one control style
// Custom so the selected state keeps its colour when the panel isn't the key window.

struct Pill: ButtonStyle {
    var selected: Bool
    func makeBody(configuration: Configuration) -> some View {
        PillBody(configuration: configuration, selected: selected)
    }
}

private struct PillBody: View {
    let configuration: ButtonStyleConfiguration
    let selected: Bool
    @State private var hover = false

    var body: some View {
        configuration.label
            .labelStyle(PillLabel())
            .frame(maxWidth: .infinity)
            .frame(height: Theme.controlHeight)
            .foregroundStyle(selected ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.secondary))
            .background {
                RoundedRectangle(cornerRadius: Theme.Radius.control)
                    .fill(selected ? AnyShapeStyle(Theme.accent.opacity(0.14))
                          : hover ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear))
            }
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.control)
                    .strokeBorder(selected ? AnyShapeStyle(Theme.accent.opacity(0.35)) : AnyShapeStyle(.separator), lineWidth: 1)
            }
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.12), value: hover)
    }
}

private struct PillLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Space.xs) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
        .font(Theme.Text.small.weight(.medium))
    }
}
