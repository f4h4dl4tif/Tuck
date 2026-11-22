import AppKit

// Renders Tuck's app icon: a soft blue-violet squircle with a glassy shelf and a document tucked into it.
let out = CommandLine.arguments[1]

func render(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!

    let inset = s * 0.098
    let r = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let bg = NSBezierPath(roundedRect: r, xRadius: r.width * 0.225, yRadius: r.width * 0.225)

    // Drop shadow under the squircle
    NSGraphicsContext.saveGraphicsState()
    let sh = NSShadow()
    sh.shadowBlurRadius = s * 0.025
    sh.shadowOffset = NSSize(width: 0, height: -s * 0.012)
    sh.shadowColor = NSColor.black.withAlphaComponent(0.35)
    sh.set()
    NSColor.black.setFill()
    bg.fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGradient(colors: [
        NSColor(red: 0.36, green: 0.58, blue: 1.00, alpha: 1),
        NSColor(red: 0.45, green: 0.36, blue: 0.96, alpha: 1),
        NSColor(red: 0.62, green: 0.30, blue: 0.90, alpha: 1),
    ])!.draw(in: bg, angle: -70)

    // Soft top highlight
    NSGraphicsContext.saveGraphicsState()
    bg.addClip()
    let hl = NSBezierPath(ovalIn: NSRect(x: r.minX - r.width * 0.2, y: r.midY + r.height * 0.05, width: r.width * 1.4, height: r.height))
    NSColor.white.withAlphaComponent(0.12).setFill()
    hl.fill()
    NSGraphicsContext.restoreGraphicsState()

    let u = r.width / 100 // design unit

    // Document card, tilted, sliding into the shelf
    NSGraphicsContext.saveGraphicsState()
    let t = NSAffineTransform()
    t.translateX(by: r.minX + 50 * u, yBy: r.minY + 56 * u)
    t.rotate(byDegrees: -12)
    t.concat()
    let card = NSRect(x: -17 * u, y: -22 * u, width: 34 * u, height: 44 * u)
    let cardPath = NSBezierPath(roundedRect: card, xRadius: 4.5 * u, yRadius: 4.5 * u)
    let csh = NSShadow()
    csh.shadowBlurRadius = 3 * u
    csh.shadowOffset = NSSize(width: 0, height: -1.5 * u)
    csh.shadowColor = NSColor.black.withAlphaComponent(0.3)
    NSGraphicsContext.saveGraphicsState()
    csh.set()
    NSColor.white.setFill()
    cardPath.fill()
    NSGraphicsContext.restoreGraphicsState()
    // text lines
    NSColor(red: 0.45, green: 0.40, blue: 0.95, alpha: 0.55).setFill()
    for (i, w) in [22.0, 18.0, 22.0, 13.0].enumerated() {
        let y = 11 * u - CGFloat(i) * 6.5 * u
        NSBezierPath(roundedRect: NSRect(x: -11 * u, y: y, width: CGFloat(w) * u, height: 2.8 * u), xRadius: 1.4 * u, yRadius: 1.4 * u).fill()
    }
    NSGraphicsContext.restoreGraphicsState()

    // Glassy shelf tray in front
    let tray = NSRect(x: r.minX + 18 * u, y: r.minY + 18 * u, width: 64 * u, height: 30 * u)
    let trayPath = NSBezierPath(roundedRect: tray, xRadius: 9 * u, yRadius: 9 * u)
    NSGraphicsContext.saveGraphicsState()
    let tsh = NSShadow()
    tsh.shadowBlurRadius = 4 * u
    tsh.shadowOffset = NSSize(width: 0, height: -1.5 * u)
    tsh.shadowColor = NSColor.black.withAlphaComponent(0.25)
    tsh.set()
    NSColor.white.withAlphaComponent(0.92).setFill()
    trayPath.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(colors: [NSColor.white, NSColor(red: 0.90, green: 0.91, blue: 1.0, alpha: 1)])!.draw(in: trayPath, angle: -90)
    // tray slot
    let slot = NSBezierPath(roundedRect: NSRect(x: tray.minX + 10 * u, y: tray.maxY - 9 * u, width: tray.width - 20 * u, height: 3.4 * u), xRadius: 1.7 * u, yRadius: 1.7 * u)
    NSColor(red: 0.42, green: 0.38, blue: 0.92, alpha: 0.35).setFill()
    slot.fill()
    // down arrow
    ctx.cgContext.saveGState()
    let arrow = NSBezierPath()
    arrow.lineWidth = 4.2 * u
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    let ax = tray.midX, ay = tray.minY + 9 * u
    arrow.move(to: NSPoint(x: ax - 7 * u, y: ay + 6 * u))
    arrow.line(to: NSPoint(x: ax, y: ay))
    arrow.line(to: NSPoint(x: ax + 7 * u, y: ay + 6 * u))
    NSColor(red: 0.45, green: 0.36, blue: 0.96, alpha: 1).setStroke()
    arrow.stroke()
    ctx.cgContext.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try! render(base).write(to: URL(fileURLWithPath: "\(out)/icon_\(base)x\(base).png"))
    try! render(base * 2).write(to: URL(fileURLWithPath: "\(out)/icon_\(base)x\(base)@2x.png"))
}
