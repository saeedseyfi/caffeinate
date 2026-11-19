// App icon, following the macOS 26+ rules (rshankras/claude-code-apple-skills · app-icon-generator):
// full-bleed square canvas (the system applies the shape mask), flat art (the system adds glass, light and
// shadow), one focal point, few bold rounded shapes, judged at 64px.
//
// Usage: swift Tools/make_icon.swift <out.iconset> [variant] [preview-dir]
//   variant: mug (default, matches the menu bar mark) | ring | cup | dot
import AppKit

let args = CommandLine.arguments
let out = URL(fileURLWithPath: args[1])
let variant = args.count > 2 ? args[2] : "mug"
let previewDir = args.count > 3 ? URL(fileURLWithPath: args[3]) : nil

func hex(_ v: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255,
            blue: CGFloat(v & 0xff) / 255, alpha: a)
}

let C = NSPoint(x: 512, y: 512)
func circle(_ r: CGFloat, at c: NSPoint = C) -> NSBezierPath {
    NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
}
func fullBleed(_ top: NSColor, _ bottom: NSColor) {
    NSGradient(starting: top, ending: bottom)!.draw(in: NSRect(x: 0, y: 0, width: 1024, height: 1024), angle: -90)
}
func arc(radius: CGFloat, width: CGFloat, sweep: CGFloat, color: NSColor) {
    let p = NSBezierPath()
    p.appendArc(withCenter: C, radius: radius, startAngle: 90, endAngle: 90 - sweep, clockwise: true)
    p.lineWidth = width; p.lineCapStyle = .round
    color.setStroke(); p.stroke()
}

/// A — "ring": the app's own control. Espresso field, a bold cream dial arc, an orange "coffee" dot.
func drawRing() {
    fullBleed(hex(0x4A2C1A), hex(0x2A170C))
    arc(radius: 300, width: 92, sweep: 360, color: hex(0xFFF3E4, 0.12))      // track
    arc(radius: 300, width: 92, sweep: 270, color: hex(0xFFF3E4))            // the dial, 3/4 set
    hex(0xE8761E).setFill(); circle(150).fill()                              // coffee, seen from above
}

/// B — "cup": one bold white cup, front-facing, on warm orange.
func drawCup() {
    fullBleed(hex(0xF08A2C), hex(0xC75C00))
    hex(0xFFFFFF).setFill()
    // Body: a rounded bowl.
    let body = NSBezierPath()
    body.move(to: NSPoint(x: 262, y: 640))
    body.line(to: NSPoint(x: 702, y: 640))
    body.curve(to: NSPoint(x: 552, y: 330), controlPoint1: NSPoint(x: 702, y: 470), controlPoint2: NSPoint(x: 650, y: 350))
    body.line(to: NSPoint(x: 412, y: 330))
    body.curve(to: NSPoint(x: 262, y: 640), controlPoint1: NSPoint(x: 314, y: 350), controlPoint2: NSPoint(x: 262, y: 470))
    body.close(); body.fill()
    // Handle: a thick ring on the right.
    let handle = circle(78, at: NSPoint(x: 708, y: 540)); handle.lineWidth = 46
    hex(0xFFFFFF).setStroke(); handle.stroke()
    // Saucer.
    NSBezierPath(roundedRect: NSRect(x: 222, y: 262, width: 580, height: 52), xRadius: 26, yRadius: 26).fill()
}

/// C — "dot": the most reduced mark. Cream field, one thick orange 3/4 ring around an espresso dot.
func drawDot() {
    fullBleed(hex(0xFBF3E8), hex(0xEADBC6))
    arc(radius: 290, width: 104, sweep: 270, color: hex(0xD8650A))
    hex(0x3B2314).setFill(); circle(140).fill()
}

/// "mug" (default): the menu bar mark, as an icon. Espresso field, cream cup, orange coffee 3/4 full.
/// Same drawing as Glyph.draw (cup on an 18-unit grid), scaled up, so the icon and the menu bar match.
/// Optical centring: shift so the drawing's visual centre of mass (not its bounding box, which the thin
/// handle drags right) sits in the middle. Measured from pixels by `calibrateMug()`.
var mugOffset = CGPoint.zero

func calibrateMug() {
    mugOffset = .zero
    let px = 256
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current!.cgContext.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    drawMug()
    NSGraphicsContext.restoreGraphicsState()
    var sx = 0.0, sy = 0.0, n = 0.0
    for y in 0..<px { for x in 0..<px {
        guard let c = rep.colorAt(x: x, y: y) else { continue }
        // Mark pixels = anything clearly brighter than the espresso field (cream rim/handle, orange coffee).
        let w = max(0, Double(c.redComponent) - 0.35)
        sx += Double(x) * w; sy += Double(y) * w; n += w
    } }
    let cx = sx / n, cy = sy / n                       // image coords: y down
    let scale = 1024.0 / Double(px)
    mugOffset = CGPoint(x: (Double(px) / 2 - cx) * scale, y: (cy - Double(px) / 2) * scale)
    FileHandle.standardError.write("mug centre of mass was off by x \(Int(mugOffset.x)), y \(Int(mugOffset.y)) (of 1024); corrected\n".data(using: .utf8)!)
}

func drawMug() {
    fullBleed(hex(0x4A2C1A), hex(0x2A170C))
    // The cup (incl. handle) spans x 2…17 and y 4…14 on its 18-unit grid: centre that box, 62% of the width.
    let u: CGFloat = 1024 * 0.62 / 15
    let ox = (1024 - 15 * u) / 2 - 2 * u + mugOffset.x, oy = (1024 - 10 * u) / 2 - 4 * u + mugOffset.y
    let left = ox + 2 * u, right = ox + 13 * u, top = oy + 14 * u, bottom = oy + 4 * u
    let body = NSBezierPath()
    body.move(to: NSPoint(x: left, y: top))
    body.line(to: NSPoint(x: right, y: top))
    body.line(to: NSPoint(x: right, y: bottom + 4 * u))
    body.curve(to: NSPoint(x: right - 4 * u, y: bottom), controlPoint1: NSPoint(x: right, y: bottom + 1.8 * u), controlPoint2: NSPoint(x: right - 1.8 * u, y: bottom))
    body.line(to: NSPoint(x: left + 4 * u, y: bottom))
    body.curve(to: NSPoint(x: left, y: bottom + 4 * u), controlPoint1: NSPoint(x: left + 1.8 * u, y: bottom), controlPoint2: NSPoint(x: left, y: bottom + 1.8 * u))
    body.close()
    let cream = hex(0xFFF3E4), line = 1.6 * u
    // coffee 3/4
    NSGraphicsContext.saveGraphicsState()
    body.addClip()
    hex(0xC75C00)   /* = Theme.accent in the app (0.78, 0.36, 0.0) */.setFill()
    NSRect(x: left, y: bottom, width: right - left, height: (top - bottom) * 0.72).fill()
    NSGraphicsContext.restoreGraphicsState()
    body.lineWidth = line; body.lineJoinStyle = .round
    cream.setStroke(); body.stroke()
    let handle = NSBezierPath(roundedRect: NSRect(x: right - 0.2 * u, y: bottom + 5 * u, width: 4.2 * u, height: 5.5 * u), xRadius: 2.6 * u, yRadius: 2.6 * u)
    NSGraphicsContext.saveGraphicsState()
    let outside = NSBezierPath(rect: NSRect(x: right, y: 0, width: 1024, height: 1024)); outside.addClip()
    handle.lineWidth = line; handle.stroke()
    NSGraphicsContext.restoreGraphicsState()
}

func render(_ px: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    ctx.cgContext.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    switch variant {
    case "mug": drawMug()
    case "ring": drawRing()
    case "cup": drawCup()
    case "dot": drawDot()
    default: drawMug()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

/// Preview only: what the system shows (its rounded-rect mask over our full-bleed art).
func masked(_ px: Int) -> NSBitmapImageRep {
    let art = render(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px)
    NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: s, height: s), xRadius: s * 0.225, yRadius: s * 0.225).addClip()
    art.draw(in: NSRect(x: 0, y: 0, width: s, height: s))
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

if variant == "mug" { calibrateMug() }
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try render(base).representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("icon_\(base)x\(base).png"))
    try render(base * 2).representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
if let previewDir {
    try? FileManager.default.createDirectory(at: previewDir, withIntermediateDirectories: true)
    try masked(512).representation(using: .png, properties: [:])!.write(to: previewDir.appendingPathComponent("\(variant)-512.png"))
    try masked(64).representation(using: .png, properties: [:])!.write(to: previewDir.appendingPathComponent("\(variant)-64.png"))
}
