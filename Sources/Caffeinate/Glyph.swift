import AppKit
import SwiftUI

/// The app's one mark, everywhere: the dial — a track, an arc for time set, and a centre "coffee" dot.
/// Same geometry as the app icon and the panel dial, so the menu bar, panel and icon read as one thing.
enum Glyph {
    enum State: Equatable {
        case off              // faint ring, hollow dot
        case othersAwake      // faint ring, solid dot: something else is keeping the Mac awake
        case timer(Double)    // arc fraction (dial scale), solid dot
        case indefinite       // full ring, solid dot
    }

    /// Template image (macOS tints it for light/dark menu bars and the selected state).
    /// `pulse` 0…1 breathes the centre dot (1 = full); used while running.
    static func image(_ state: State, size: CGFloat = 18, pulse: CGFloat = 1) -> NSImage {
        let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            draw(state, in: rect, pulse: pulse)
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = "Caffeinate"
        return img
    }

    /// A cup, front-facing. The coffee level is the time left (full when started, drains as it runs).
    static func draw(_ state: State, in rect: NSRect, pulse: CGFloat = 1) {
        let s = rect.width
        let u = s / 18                     // drawn on an 18pt grid
        let ink = NSColor.black
        let line = max(1.25, 1.5 * u)

        // Cup body: flat rim, rounded bowl. Shifted left to make room for the handle.
        let left = rect.minX + 2 * u, right = rect.minX + 13 * u
        let top = rect.minY + 14 * u, bottom = rect.minY + 4 * u
        let body = NSBezierPath()
        body.move(to: NSPoint(x: left, y: top))
        body.line(to: NSPoint(x: right, y: top))
        body.line(to: NSPoint(x: right, y: bottom + 4 * u))
        body.curve(to: NSPoint(x: right - 4 * u, y: bottom),
                   controlPoint1: NSPoint(x: right, y: bottom + 1.8 * u), controlPoint2: NSPoint(x: right - 1.8 * u, y: bottom))
        body.line(to: NSPoint(x: left + 4 * u, y: bottom))
        body.curve(to: NSPoint(x: left, y: bottom + 4 * u),
                   controlPoint1: NSPoint(x: left + 1.8 * u, y: bottom), controlPoint2: NSPoint(x: left, y: bottom + 1.8 * u))
        body.close()

        // Coffee: clip to the body, fill up to the level.
        let level: CGFloat
        let alpha: CGFloat
        switch state {
        case .off: level = 0; alpha = 0
        case .othersAwake: level = 1; alpha = 0.3
        case .timer(let f): level = CGFloat(min(max(f, 0), 1)); alpha = 1
        case .indefinite: level = 1; alpha = 1
        }
        if level > 0 {
            NSGraphicsContext.saveGraphicsState()
            body.addClip()
            ink.withAlphaComponent(alpha).setFill()
            let h = (top - bottom) * level
            NSRect(x: left, y: bottom, width: right - left, height: h).fill()
            NSGraphicsContext.restoreGraphicsState()
        }

        // Outline + handle.
        body.lineWidth = line
        body.lineJoinStyle = .round
        ink.setStroke()
        body.stroke()
        let handle = NSBezierPath(roundedRect: NSRect(x: right - 0.2 * u, y: bottom + 5 * u, width: 4.2 * u, height: 5.5 * u),
                                  xRadius: 2.6 * u, yRadius: 2.6 * u)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: NSRect(x: right, y: rect.minY, width: rect.width, height: rect.height)).addClip()   // only outside the wall
        handle.lineWidth = line
        handle.stroke()
        NSGraphicsContext.restoreGraphicsState()
        _ = pulse
    }
}

/// The mark in SwiftUI (panel header, "also awake" rows), tinted like text.
struct GlyphView: View {
    let state: Glyph.State
    var size: CGFloat = 14

    var body: some View {
        Image(nsImage: Glyph.image(state, size: size))
            .renderingMode(.template)
            .accessibilityHidden(true)
    }
}
