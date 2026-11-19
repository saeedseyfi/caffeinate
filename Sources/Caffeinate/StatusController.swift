import AppKit
import CaffeinateCore
import Combine
import SwiftUI

/// The menu bar item and its panel. Our own window (not MenuBarExtra) so it fits its content exactly,
/// keeps its rounded corners when it resizes, and stays solid on macOS's glass menu bar.
@MainActor
final class StatusController: NSObject {
    private let model: Model
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private lazy var panel = FloatingPanel(model: model)
    private var bag = Set<AnyCancellable>()
    private var outsideClick: Any?
    private var lastGlyph: Glyph.State?
    /// While running, the menu bar item gently breathes. Core Animation does it on the GPU, so the app
    /// does no work per frame (redrawing the image at 12 fps cost ~40% CPU). Still under Reduce Motion.
    private(set) var isPulsing = false
    private var pulseSetting: NSKeyValueObservation?
    private static let pulseKey = "caffeinate.breathe"

    private func updatePulse() {
        let want = model.isActive && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            && !Defaults.store.disablePulse
        guard want != isPulsing, let button = item.button else { return }
        button.wantsLayer = true
        if want {
            let a = CABasicAnimation(keyPath: "opacity")
            a.fromValue = 1.0
            a.toValue = 0.45
            a.duration = 1.2
            a.autoreverses = true
            a.repeatCount = .infinity
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            // A 1.2 s fade looks the same at 15 fps; without this, WindowServer recomposites at 60–120 Hz.
            if #available(macOS 14, *) { a.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 15, preferred: 12) }
            button.layer?.add(a, forKey: Self.pulseKey)
        } else {
            button.layer?.removeAnimation(forKey: Self.pulseKey)
        }
        isPulsing = want
    }

    private func drawMark() {
        guard let state = lastGlyph else { return }
        item.button?.image = Glyph.image(state)
    }

    /// The menu bar mark mirrors the dial: arc = time left on the dial's own scale (in 1% steps).
    var glyphState: Glyph.State {
        if model.isActive {
            guard let r = model.remaining else { return .indefinite }
            return .timer((Dial.fraction(r / 60) * 100).rounded(.up) / 100)
        }
        return model.others.isEmpty ? .off : .othersAwake
    }
    /// When the panel last closed. Pressing the cup steals focus from the panel (closing it) before the
    /// click lands; without this the click would immediately reopen it.
    private var lastClose = Date.distantPast

    init(model: Model) {
        self.model = model
        super.init()
        if let button = item.button {
            button.target = self
            button.action = #selector(clicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imagePosition = .imageLeading
        }
        // Hidden setting, picked up live: `defaults write local.caffeinate.menubar disablePulse -bool YES`
        pulseSetting = Defaults.store.observe(\.disablePulse) { [weak self] _, _ in
            DispatchQueue.main.async { self?.updatePulse() }
        }
        model.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateButton() }
            .store(in: &bag)
        updateButton()
    }

    private func updateButton() {
        guard let button = item.button else { return }
        let state = glyphState
        if state != lastGlyph {          // redraw only when the mark actually changes
            lastGlyph = state
            drawMark()
        }
        updatePulse()
        // Timer: the time left. Otherwise the mark says it all (full ring = until turned off).
        let text = model.remaining.map { " " + Format.menu($0) } ?? ""
        button.attributedTitle = NSAttributedString(string: text, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular),
        ])
        button.setAccessibilityLabel(spokenLabel)
        button.toolTip = "Click to open · Right-click for menu · Option-click to turn on/off"
    }

    private var spokenLabel: String {
        if model.isActive {
            return model.remaining.map { "Caffeinate, awake, \(Format.spoken($0)) left" } ?? "Caffeinate, awake until turned off"
        }
        if !model.others.isEmpty { return "Caffeinate, off. Kept awake by \(Holders.summary(model.others))" }
        return "Caffeinate, off"
    }

    @objc private func clicked() {
        let event = NSApp.currentEvent
        let flags = event?.modifierFlags ?? []
        // Right-click / Control-click: the standard menu.
        if event?.type == .rightMouseUp || flags.contains(.control) {
            close()
            showMenu()
            return
        }
        // Option-click: flip it without opening anything.
        if flags.contains(.option) {
            model.isActive ? model.stop() : model.start(model.lastPreset)
            return
        }
        if panel.isVisible {
            close()
        } else if Date().timeIntervalSince(lastClose) > 0.35 {
            open()
        }
        // else: this same click already closed it (focus loss on mouse-down); leave it closed.
    }

    /// For --selftest: a plain left click on the menu bar item.
    func clickForTest() { clicked() }

    // MARK: Native menu (right-click)

    private func showMenu() {
        // Attaching the menu for one click gives the real menu bar look: highlighted item, standard placement.
        item.menu = buildMenu()
        item.button?.performClick(nil)
        item.menu = nil
    }

    func buildMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        let status = NSMenuItem(title: statusLine, action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(.separator())

        if model.isActive {
            menu.addItem(action("Turn Off") { $0.stop() })
        } else {
            menu.addItem(action("Turn On for \(Self.title(model.lastPreset))") { $0.start($0.lastPreset) })
        }

        let durations = NSMenu()
        for p in [Preset.minutes(30), .minutes(60), .minutes(120), .minutes(240), .untilStopped] {
            let i = action(Self.title(p)) { $0.start(p) }
            i.state = model.session?.preset == p ? .on : .off
            durations.addItem(i)
        }
        let durationsItem = NSMenuItem(title: "Keep Awake For", action: nil, keyEquivalent: "")
        durationsItem.submenu = durations
        menu.addItem(durationsItem)

        if model.session?.end != nil {
            menu.addItem(action("Add 15 Minutes") { $0.extend(minutes: 15) })
        }
        menu.addItem(.separator())

        let screen = action("Screen Stays On") { $0.setScreen(on: !$0.modes.contains(.display)) }
        screen.state = model.modes.contains(.display) ? .on : .off
        menu.addItem(screen)
        menu.addItem(.separator())

        let login = action("Open at Login") { $0.setOpensAtLogin(!$0.opensAtLogin) }
        login.state = model.opensAtLogin ? .on : .off
        menu.addItem(login)
        menu.addItem(NSMenuItem(title: "Quit Caffeinate", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        return menu
    }

    private var statusLine: String {
        if let r = model.remaining { return "Keeping awake · \(Format.short(r)) left" }
        if model.isActive { return "Keeping awake until turned off" }
        if !model.others.isEmpty { return "Off · \(Holders.summary(model.others)) is keeping it awake" }
        return "Off"
    }

    static func title(_ p: Preset) -> String {
        switch p {
        case .untilStopped: return "Until Turned Off"
        case .minutes(let m) where m % 60 == 0: return m == 60 ? "1 Hour" : "\(m / 60) Hours"
        case .minutes(let m): return "\(m) Minutes"
        }
    }

    private func action(_ title: String, _ run: @escaping (Model) -> Void) -> NSMenuItem {
        let i = ClosureMenuItem(title: title) { [weak self] in
            guard let self else { return }
            run(self.model)
        }
        return i
    }

    /// For --selftest: the menu bar button's rect on screen, and opening exactly like a click does.
    var buttonRect: NSRect? { anchorRect }

    /// The item's horizontal span, on the bottom edge of the menu bar (stable while the title changes width).
    private var anchorRect: NSRect? {
        guard let b = item.button, let w = b.window else { return nil }
        let r = w.convertToScreen(b.convert(b.bounds, to: nil))
        return NSRect(x: r.minX, y: w.frame.minY, width: r.width, height: w.frame.height)
    }
    var testPanel: FloatingPanel { panel }
    var buttonTitle: String { item.button?.attributedTitle.string ?? "" }
    var buttonImageData: Data? { item.button?.image?.tiffRepresentation }
    var hasPulseAnimation: Bool { item.button?.layer?.animation(forKey: Self.pulseKey) != nil }
    func openForTest() { open() }

    private func open() {
        guard let rect = anchorRect else { return }
        panel.show(below: rect)
        model.panelOpen = true
        outsideClick = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
        panel.onClose = { [weak self] in self?.close() }
    }

    func close() {
        if panel.isVisible { lastClose = Date() }
        if let m = outsideClick { NSEvent.removeMonitor(m); outsideClick = nil }
        panel.orderOut(nil)
        model.panelOpen = false
    }
}

/// NSMenuItem that runs a closure.
final class ClosureMenuItem: NSMenuItem {
    private let run: () -> Void
    init(title: String, run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func fire() { run() }
}

/// Borderless, transparent window; the SwiftUI content draws its own rounded card and shadow.
final class FloatingPanel: NSPanel {
    var onClose: (() -> Void)?
    private var anchorTop: CGFloat?
    private var anchorMidX: CGFloat = 0
    /// Last size SwiftUI reported; the preference can arrive before the panel is ever shown.
    private(set) var contentSize = CGSize.zero

    @MainActor
    init(model: Model) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: Theme.width, height: 300),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .popUpMenu
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        animationBehavior = .utilityWindow

        let root = Card { Panel() }
            .environmentObject(model)
            .onSizeChange { [weak self] size in
                // Never resize the window from inside SwiftUI's layout pass; do it right after.
                DispatchQueue.main.async { self?.fit(size) }
            }
        let host = FittingHostingView(rootView: root)
        host.sizingOptions = [.intrinsicContentSize]   // the content decides the size
        contentView = host
        host.onContentSizeChange = { [weak self] in self?.refit() }
    }

    override var canBecomeKey: Bool { true }

    /// However the size changes (SwiftUI's intrinsic size, us, AppKit), keep the top pinned under the menu item.
    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        super.setFrame(anchored(frameRect.size) ?? frameRect, display: flag)
        invalidateShadow()
    }

    private func anchored(_ size: CGSize) -> NSRect? {
        guard let anchorTop, size.width > 0, size.height > 0 else { return nil }
        let screen = NSScreen.screens.first { $0.frame.contains(NSPoint(x: anchorMidX, y: anchorTop)) } ?? NSScreen.main
        var x = anchorMidX - size.width / 2
        if let vf = screen?.visibleFrame { x = min(max(x, vf.minX + 8), vf.maxX - size.width - 8) }
        return NSRect(x: x, y: anchorTop - size.height, width: size.width, height: size.height)
    }
    override func cancelOperation(_ sender: Any?) { onClose?() }   // Esc
    override func resignKey() {
        super.resignKey()
        onClose?()
    }

    /// Content changed size while open: follow it, top pinned.
    private func refit() {
        guard let host = contentView, anchorTop != nil else { return }
        let size = host.fittingSize
        if size != frame.size { place(size) }
    }

    @MainActor
    func show(below rect: NSRect) {
        anchorTop = rect.minY - 6
        anchorMidX = rect.midX
        contentView?.layoutSubtreeIfNeeded()
        let fitting = contentView?.fittingSize ?? .zero
        place(contentSize.height > 0 ? contentSize : fitting.height > 0 ? fitting : frame.size)
        if SelfTest.isRunning {
            // Tests must never interrupt the user: invisible, and never takes keyboard focus.
            alphaValue = 0
            orderFrontRegardless()
        } else {
            makeKeyAndOrderFront(nil)
        }
    }

    /// Top stays pinned under the menu bar item; height follows the content exactly.
    private func fit(_ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        contentSize = size
        if anchorTop != nil { place(size) }   // not shown yet: just remember it
    }

    private func place(_ size: CGSize) {
        guard anchorTop != nil else { return }
        setFrame(NSRect(origin: frame.origin, size: size), display: true)
    }
}

/// Tells the panel whenever SwiftUI's content wants a different size.
final class FittingHostingView<Content: View>: NSHostingView<Content> {
    var onContentSizeChange: (() -> Void)?
    override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        DispatchQueue.main.async { [weak self] in self?.onContentSizeChange?() }
    }
}

/// The panel's single surface: solid, rounded, hairline edge.
struct Card<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        content
            .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: Theme.Radius.card))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(.separator, lineWidth: 0.5))
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card))
            .fixedSize()
    }
}

private struct SizeKey: PreferenceKey {
    static var defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) { value = nextValue() }
}

extension View {
    func onSizeChange(_ action: @escaping (CGSize) -> Void) -> some View {
        background(GeometryReader { Color.clear.preference(key: SizeKey.self, value: $0.size) })
            .onPreferenceChange(SizeKey.self, perform: action)
    }
}
