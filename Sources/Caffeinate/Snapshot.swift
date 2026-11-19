import AppKit
import SwiftUI

/// Dev aid: `Caffeinate --snapshot <dir>` renders the real panel in each state to PNGs, then exits.
@MainActor
enum Snapshot {
    static func runIfRequested() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count else { return }
        let dir = URL(fileURLWithPath: args[i + 1])
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let model = Model.shared
        model.stop()
        var shots: [(String, () -> Void)] = [
            ("idle", {}),
            ("timer", { model.start(.minutes(60)) }),
            ("indefinite", { model.start(.untilStopped) }),
        ]
        shots.append(("done", { model.stop() }))
        for (name, setup) in shots.dropLast() {
            setup()
            for (suffix, look) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                render(model, appearance: look, to: dir.appendingPathComponent("\(name)-\(suffix).png"))
            }
        }
        model.stop()
        exit(0)
    }

    private static func render(_ model: Model, appearance: NSAppearance.Name, to url: URL) {
        let host = NSHostingView(rootView: Card { Panel() }.environmentObject(model))
        let size = host.fittingSize
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        let bg = NSView(frame: NSRect(origin: .zero, size: size))
        bg.wantsLayer = true
        bg.layer?.backgroundColor = NSColor(white: 0.5, alpha: 1).cgColor   // neutral desktop behind the card
        host.frame = bg.bounds
        bg.addSubview(host)
        window.contentView = bg
        window.alphaValue = 0          // never visible on the user's screen
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        guard let rep = bg.bitmapImageRepForCachingDisplay(in: bg.bounds) else { return }
        bg.cacheDisplay(in: bg.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        window.orderOut(nil)
    }
}

/// `Caffeinate --selftest <dir>`: opens the REAL panel through the click path, in each state,
/// and checks the window against its content. Writes window images + report.txt, exits 0 on pass, 1 on fail.
@MainActor
enum SelfTest {
    static let isRunning = CommandLine.arguments.contains("--selftest")
    static func runIfRequested(_ status: StatusController) {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--selftest"), i + 1 < args.count else { return }
        let dir = URL(fileURLWithPath: args[i + 1])
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let model = Model.shared
        var report: [String] = []
        var failed = false

        func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

        func check(_ name: String) {
            wait(0.6)
            let panel = status.testPanel
            guard let host = panel.contentView, let button = status.buttonRect else {
                report.append("\(name): FAIL no panel/button"); failed = true; return
            }
            let frame = panel.frame
            let fitting = host.fittingSize
            let reported = panel.contentSize
            var problems: [String] = []
            if !panel.isVisible { problems.append("not visible") }
            if abs(frame.height - fitting.height) > 1 || abs(frame.width - fitting.width) > 1 {
                problems.append("window \(Int(frame.width))x\(Int(frame.height)) != content \(Int(fitting.width))x\(Int(fitting.height))")
            }
            if abs(frame.maxY - (button.minY - 6)) > 1 {
                problems.append("top \(Int(frame.maxY)) not under menu item (\(Int(button.minY - 6)))")
            }
            if frame.minX > button.midX || frame.maxX < button.midX {
                problems.append("not horizontally under the menu item (x \(Int(frame.minX))-\(Int(frame.maxX)), item \(Int(button.midX)))")
            }
            if let vf = panel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame, !vf.insetBy(dx: -1, dy: -40).contains(frame) {
                problems.append("off screen")
            }
            report.append("\(name): \(problems.isEmpty ? "PASS" : "FAIL " + problems.joined(separator: "; ")) "
                          + "[frame \(NSStringFromRect(frame)), fitting \(NSStringFromSize(fitting)), reported \(NSStringFromSize(reported)), item \(NSStringFromRect(button))]")
            if !problems.isEmpty { failed = true }
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(name).png"))
            }
        }

        model.stop()
        wait(1.0)   // like a person: the menu bar item is placed before anyone clicks it
        status.openForTest()
        check("1-idle")
        model.start(.minutes(60)); check("2-timer")
        model.start(.untilStopped); check("3-indefinite")
        model.stop(); check("4-idle-again")
        model.report("Test: an error long enough to wrap onto a second line in the panel."); check("4b-grows-while-open")
        model.dismissError(); check("4c-shrinks-while-open")
        status.close(); wait(0.3)
        status.openForTest(); check("5-reopen")

        // Real clicks: send mouse events to the window at the points where controls are DRAWN.
        func click(_ id: String, _ fx: CGFloat = 0.5, _ fy: CGFloat = 0.5) -> Bool {
            let panel = status.testPanel
            guard let host = panel.contentView, let r = TestFrames.frames[id] else {
                report.append("click \(id): FAIL no frame recorded"); failed = true; return false
            }
            let local = NSPoint(x: r.minX + r.width * fx, y: r.minY + r.height * fy)
            let p = host.isFlipped ? host.convert(local, to: nil)
                                   : host.convert(NSPoint(x: local.x, y: host.bounds.height - local.y), to: nil)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                if let e = NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                    panel.sendEvent(e)
                }
                wait(0.05)
            }
            wait(0.3)
            return true
        }
        func expect(_ name: String, _ ok: Bool) {
            report.append("\(name): \(ok ? "PASS" : "FAIL")")
            if !ok { failed = true }
        }

        model.stop()
        model.setScreen(on: true)
        status.openForTest(); wait(0.6)
        _ = click("dial-center"); expect("click centre turns on", model.isActive)
        _ = click("dial-center"); expect("click centre again turns off", !model.isActive)
        _ = click("screen-off", 0.1); expect("click 'Screen can sleep' near LEFT edge lets the screen sleep", !model.modes.contains(.display))
        _ = click("screen-on", 0.9, 0.2); expect("click 'Screen stays on' near top-right keeps it on", model.modes.contains(.display))
        _ = click("screen-off", 0.9, 0.8); expect("click 'Screen can sleep' near bottom-right", !model.modes.contains(.display))
        _ = click("screen-on", 0.1, 0.8); expect("click 'Screen stays on' near bottom-left", model.modes.contains(.display))
        expect("Mac itself always held awake", model.modes.isSuperset(of: [.system, .sleep]))
        _ = click("dial-ring", 0.5, 0.02)   // top of the ring = 12 o'clock
        expect("click on ring at 12 o'clock starts a session", model.isActive)
        // The knob must sit ON the drawn arc. Measured from pixels, not from our own formula:
        // walk outward from the dial centre through the middle of the arc and find where the orange stroke is.
        for m in [30, 60, 120, 240] {
            model.start(.minutes(m)); wait(0.5)
            let panel = status.testPanel
            guard let host = panel.contentView, let ring = TestFrames.frames["dial-ring"],
                  let knob = TestFrames.frames["dial-knob"], let r = model.remaining,
                  let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { expect("knob measurable", false); continue }
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("knob-\(m).png"))
            let scale = CGFloat(rep.pixelsWide) / host.bounds.width
            let c = CGPoint(x: ring.midX, y: ring.midY)
            let knobRadius = hypot(knob.midX - c.x, knob.midY - c.y)
            let mid = Dial.fraction(r / 60) / 2 * 2 * .pi                 // halfway along the arc
            var hits: [CGFloat] = []
            for step in stride(from: CGFloat(60), to: CGFloat(110), by: 0.25) {
                let x = c.x + step * CGFloat(sin(mid)), y = c.y - step * CGFloat(cos(mid))
                guard let col = rep.colorAt(x: Int(x * scale), y: Int(y * scale))?.usingColorSpace(.sRGB) else { continue }
                if col.redComponent > 0.6, col.greenComponent < 0.5, col.blueComponent < 0.25 { hits.append(step) }
            }
            guard let lo = hits.first, let hi = hits.last else { expect("arc pixels found at \(m)m", false); continue }
            let arcRadius = (lo + hi) / 2
            expect("knob on drawn arc at \(m)m (arc r=\(String(format: "%.1f", arcRadius)), knob r=\(String(format: "%.1f", knobRadius)))",
                   abs(arcRadius - knobRadius) < 1.5)
        }
        model.stop()
        // Right-click menu: build it like a right-click does and trigger each item.
        func menuItem(_ menu: NSMenu, _ title: String) -> NSMenuItem? {
            for i in menu.items {
                if i.title == title { return i }
                if let sub = i.submenu, let f = menuItem(sub, title) { return f }
            }
            return nil
        }
        func pick(_ title: String) -> Bool {
            guard let i = menuItem(status.buildMenu(), title), let a = i.action else { return false }
            NSApp.sendAction(a, to: i.target, from: i); wait(0.2); return true
        }
        model.stop()
        expect("menu: status line starts with Off", status.buildMenu().items.first?.title.hasPrefix("Off") == true)
        expect("menu: Keep Awake For ▸ 2 Hours starts 2h", pick("2 Hours") && (model.remaining ?? 0) > 7100)
        expect("menu: 2 Hours is checked", menuItem(status.buildMenu(), "2 Hours")?.state == .on)
        expect("menu: status line shows time left", status.buildMenu().items.first?.title.hasPrefix("Keeping awake · ") == true)
        expect("menu: Add 15 Minutes extends", pick("Add 15 Minutes") && (model.remaining ?? 0) > 8000)
        let screenBefore = model.modes.contains(.display)
        expect("menu: Screen Stays On toggles", pick("Screen Stays On") && model.modes.contains(.display) != screenBefore)
        _ = pick("Screen Stays On")
        expect("menu: Until Turned Off", pick("Until Turned Off") && model.isActive && model.remaining == nil)
        expect("menu: Turn Off", pick("Turn Off") && !model.isActive)
        expect("menu: Quit item present with ⌘Q", status.buildMenu().items.last?.keyEquivalent == "q")
        model.stop()
        // Menu bar mark: a distinct image per state, and a preview strip for eyes (light + dark menu bar).
        var marks: [(String, Glyph.State)] = [("off", .off), ("others", .othersAwake), ("timer 30m", .timer(Dial.fraction(30))),
                                              ("timer 2h", .timer(Dial.fraction(120))), ("∞", .indefinite)]
        let tiffs = Set(marks.map { Glyph.image($0.1).tiffRepresentation ?? Data() })
        expect("menu bar mark differs for every state", tiffs.count == marks.count)
        model.stop(); wait(0.3); expect("menu bar mark: off", status.glyphState == .off || status.glyphState == .othersAwake)
        model.start(.minutes(60)); wait(0.3)
        if case .timer(let f) = status.glyphState { expect("menu bar mark: 1h arc matches dial (\(f))", abs(f - Dial.fraction(60)) < 0.02) }
        else { expect("menu bar mark: timer state", false) }
        model.start(.untilStopped); wait(0.3); expect("menu bar mark: indefinite", status.glyphState == .indefinite)
        model.stop()
        do {
            let w = 5 * 120, h = 2 * 60
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                                       hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            for (row, (bg, fg)) in [(NSColor(white: 0.93, alpha: 1), NSColor.black), (NSColor(white: 0.12, alpha: 1), NSColor.white)].enumerated() {
                bg.setFill(); NSRect(x: 0, y: row * 60, width: w, height: 60).fill()
                for (i, m) in marks.enumerated() {
                    let r = NSRect(x: i * 120 + 42, y: row * 60 + 12, width: 36, height: 36)
                    let tinted = NSImage(size: r.size, flipped: false) { rr in
                        Glyph.image(m.1, size: 36).draw(in: rr); fg.set(); rr.fill(using: .sourceAtop); return true
                    }
                    tinted.draw(in: r)
                }
            }
            NSGraphicsContext.restoreGraphicsState()
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("menubar-marks.png"))
        }
        marks.removeAll()

        // Menu bar title next to the mark.
        model.stop(); wait(0.3); expect("menu bar: off shows icon only", status.buttonTitle.isEmpty)
        model.start(.untilStopped); wait(0.3); expect("menu bar: until turned off shows the mark only, no text ('\(status.buttonTitle)')", status.buttonTitle.isEmpty)
        // Pulse: the mark changes over time while running, and stops (static) when off.
        expect("menu bar item breathes while running (Core Animation)", status.isPulsing && status.hasPulseAnimation)
        model.stop(); wait(0.3)
        expect("menu bar item is still when off", !status.isPulsing && !status.hasPulseAnimation)
        model.start(.untilStopped); wait(0.2)
        model.start(.minutes(30)); wait(0.3); expect("menu bar: timer shows time left ('\(status.buttonTitle)')", status.buttonTitle.contains("m") || status.buttonTitle.contains(":"))
        model.stop()

        // Clicking the cup toggles: closed -> open, open -> closed (incl. the focus-loss-on-mouse-down path).
        status.close(); wait(0.5)
        status.clickForTest(); wait(0.3); expect("click cup when closed opens the panel", status.testPanel.isVisible)
        status.clickForTest(); wait(0.3); expect("click cup when open closes it", !status.testPanel.isVisible)
        wait(0.5); status.clickForTest(); wait(0.3)
        status.testPanel.resignKey()        // what pressing the cup does first: the panel loses focus and closes…
        status.clickForTest(); wait(0.3)    // …then the click arrives
        expect("press on cup while open closes it and does NOT reopen", !status.testPanel.isVisible)
        wait(0.5); status.clickForTest(); wait(0.3); expect("a later click opens it again", status.testPanel.isVisible)
        status.close()

        // No stray windows: the only window we may own is the panel (status item windows belong to the system).
        status.close(); wait(0.3)
        let stray = NSApp.windows.filter { $0.isVisible && !($0 is FloatingPanel) && $0.className != "NSStatusBarWindow" }
        expect("no other visible windows (found: \(stray.map { "\($0.className) '\($0.title)'" }))", stray.isEmpty)
        report.append("frames: " + TestFrames.frames.sorted { $0.key < $1.key }.map { "\($0.key)=\(NSStringFromRect($0.value))" }.joined(separator: " "))
        status.close()
        status.close()
        model.stop()

        let text = report.joined(separator: "\n") + "\n" + (failed ? "RESULT: FAIL" : "RESULT: PASS") + "\n"
        try? text.write(to: dir.appendingPathComponent("report.txt"), atomically: true, encoding: .utf8)
        exit(failed ? 1 : 0)
    }
}

/// Where key controls are drawn, in the hosting view's coordinates (top-left origin). Only recorded in test runs.
@MainActor
enum TestFrames {
    static let enabled = CommandLine.arguments.contains("--selftest")
    static var frames: [String: CGRect] = [:]
}

private struct TestFrameModifier: ViewModifier {
    let id: String
    func body(content: Content) -> some View {
        if TestFrames.enabled {
            content.background(GeometryReader { g in
                let f = g.frame(in: .global)
                Color.clear
                    .onAppear { TestFrames.frames[id] = f }
                    .onChange(of: f) { TestFrames.frames[id] = $0 }
            })
        } else {
            content
        }
    }
}

extension View {
    func testFrame(_ id: String) -> some View { modifier(TestFrameModifier(id: id)) }
}
