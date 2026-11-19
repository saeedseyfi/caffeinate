import AppKit
import CaffeinateCore
import IOKit.pwr_mgt
import ServiceManagement
import SwiftUI

enum Preset: Codable, Hashable {
    case minutes(Int)
    case untilStopped
}

struct Session: Codable, Equatable {
    var start: Date?        // for the progress bar
    var end: Date?          // nil = until stopped
    var preset: Preset?     // which button started it (for highlighting); nil after extending / custom
}

@MainActor
final class Model: ObservableObject {
    static let shared = Model()

    static let presets = [30, 60, 120]

    // MARK: State

    @Published var modes: Set<Mode> {
        didSet {
            guard modes != oldValue else { return }
            Defaults.modes = modes
            if modes.isEmpty { stop() } else { apply() }   // never "awake" with nothing held
        }
    }
    @Published private(set) var session: Session? {
        didSet {
            guard session != oldValue else { return }
            Defaults.session = session
            Notifier.schedule(end: session?.end)
        }
    }
    @Published private(set) var now = Date()
    @Published private(set) var others: [Holder] = []
    @Published private(set) var error: String?
    @Published private(set) var opensAtLogin = SMAppService.mainApp.status == .enabled

    /// Set by the panel; drives how often we tick the UI and scan.
    var panelOpen = false {
        didSet { if panelOpen { now = Date(); refresh() } }
    }

    var isActive: Bool { session != nil }
    var remaining: TimeInterval? { session?.end.map { max(0, $0.timeIntervalSince(now)) } }
    var anyAwake: Bool { isActive || !others.isEmpty }
    /// 1 → 0 as the timer runs down.
    var progress: Double? {
        guard let s = session, let start = s.start, let end = s.end else { return nil }
        let total = end.timeIntervalSince(start)
        return total > 0 ? min(1, max(0, end.timeIntervalSince(now) / total)) : nil
    }
    var lastPreset: Preset { Defaults.lastPreset ?? .minutes(60) }

    private var held: [Mode: IOPMAssertionID] = [:]
    private var identities: [Int32: Power.Identity] = [:]
    private var timer: Timer?
    private var lastScan = Date.distantPast
    private var lastMenuText = ""

    private init() {
        // The Mac always stays awake (idle + full system sleep, the latter only applies on power);
        // the only user choice is whether the screen may sleep.
        modes = (Defaults.modes ?? [.display]).union([.system, .sleep])
        // Restore after a crash or update; a deliberate Quit clears it (see AppDelegate).
        if let s = Defaults.session, s.end.map({ $0 > Date() }) ?? true {
            session = s
            Notifier.schedule(end: s.end)
        } else {
            Defaults.session = nil
        }
        apply()
        refresh()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = 0.3
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // MARK: Actions

    func start(_ preset: Preset) {
        switch preset {
        case .minutes(let m): start(until: Date().addingTimeInterval(TimeInterval(m * 60)), preset: preset)
        case .untilStopped: start(until: nil, preset: preset)
        }
    }

    func start(until end: Date?, preset: Preset? = nil) {
        error = nil
        now = Date()
        modes.formUnion([.system, .sleep])
        if let preset { Defaults.lastPreset = preset }
        session = Session(start: Date(), end: end, preset: preset)
        apply()
    }

    func extend(minutes: Int) {
        guard var s = session, let end = s.end else {
            return start(.minutes(minutes))
        }
        s.end = max(end, Date()).addingTimeInterval(TimeInterval(minutes * 60))
        s.preset = nil
        now = Date()
        session = s
    }

    func stop() {
        session = nil
        apply()
    }

    func dismissError() { error = nil }

    func setScreen(on: Bool) {
        var m: Set<Mode> = [.system, .sleep]
        if on { m.insert(.display) }
        modes = m
    }

    func canStop(_ h: Holder) -> Bool {
        h.isCaffeinate && identities[h.pid]?.uid == getuid()
    }

    /// Ends a `caffeinate` someone started elsewhere. Only signals the exact process we listed.
    func stopOther(_ h: Holder) {
        guard canStop(h), let seen = identities[h.pid], Power.identity(of: h.pid) == seen else {
            report("That process already ended.")
            return refresh()
        }
        if kill(h.pid, SIGTERM) != 0 {
            report("Couldn't stop caffeinate: \(String(cString: strerror(errno)))")
        } else {
            others.removeAll { $0.pid == h.pid }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.refresh() }
    }

    func setOpensAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        } catch {
            report("Couldn't change login item: \(error.localizedDescription)")
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }

    // MARK: Internals

    /// Make held assertions match what we want. Takes new ones before dropping old ones, so there's no gap.
    private func apply() {
        let want: Set<Mode> = isActive ? modes : []
        for m in Mode.allCases where want.contains(m) && held[m] == nil {
            guard let id = Power.hold(m.assertionType) else {
                session = nil
                held.values.forEach(Power.release); held = [:]
                return report("macOS refused to keep the \(m.title.lowercased()) awake.")
            }
            held[m] = id
        }
        for (m, id) in held where !want.contains(m) {
            Power.release(id)
            held[m] = nil
        }
    }

    private func tick() {
        let t = Date()
        if let end = session?.end, t >= end { stop() }
        let menu = session?.end.map { Format.menu(max(0, $0.timeIntervalSince(t))) } ?? ""
        // Only publish (and redraw) when something visible actually changed.
        if panelOpen || menu != lastMenuText {
            now = t
            lastMenuText = menu
        }
        if t.timeIntervalSince(lastScan) >= (panelOpen ? 2 : 15) { refresh() }
    }

    func refresh() {
        lastScan = Date()
        let found = Holders.parse(Power.snapshot(), excluding: getpid()) { pid in
            // Only apps with a Dock presence; background agents (sharingd…) are noise.
            NSRunningApplication(processIdentifier: pid).flatMap { $0.activationPolicy == .regular ? $0.localizedName : nil }
        }
        identities = Dictionary(uniqueKeysWithValues: found.filter(\.isCaffeinate).compactMap { h in
            (identities[h.pid] ?? Power.identity(of: h.pid)).map { (h.pid, $0) }
        })
        if found != others {
            withAnimation(.easeInOut(duration: 0.2)) { others = found }
        }
    }

    func report(_ message: String) {
        error = message
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: message,
            .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }
}

// MARK: - Persistence

enum Defaults {
    /// Test runs (--selftest / --snapshot) get their own store so they never touch the user's settings or session.
    static let store: UserDefaults = {
        let args = CommandLine.arguments
        if args.contains("--selftest") || args.contains("--snapshot") {
            let d = UserDefaults(suiteName: "local.caffeinate.menubar.test")!
            d.removePersistentDomain(forName: "local.caffeinate.menubar.test")
            return d
        }
        return .standard
    }()

    static var modes: Set<Mode>? {
        get {
            Defaults.store.stringArray(forKey: "modes").map { Set($0.compactMap(Mode.init(rawValue:))) }
        }
        set { Defaults.store.set(newValue?.map(\.rawValue), forKey: "modes") }
    }

    static var lastPreset: Preset? {
        get { Defaults.store.data(forKey: "lastPreset").flatMap { try? JSONDecoder().decode(Preset.self, from: $0) } }
        set { Defaults.store.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "lastPreset") }
    }

    static var session: Session? {
        get {
            Defaults.store.data(forKey: "session").flatMap { try? JSONDecoder().decode(Session.self, from: $0) }
        }
        set { Defaults.store.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "session") }
    }
}

extension UserDefaults {
    /// KVO-observable so a `defaults write` from outside takes effect immediately.
    @objc dynamic var disablePulse: Bool { bool(forKey: "disablePulse") }
}
