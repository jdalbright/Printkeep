// Draws the PrintSorter app icon and writes a macOS .iconset folder.
//   swift scripts/make-icon.swift <output.iconset>
// Then: iconutil -c icns <output.iconset>
// Design: a print nozzle laying down the last layer of an orange part that rises out of a folder,
// on a deep-blue rounded square. Drawn on a 1024-point canvas and scaled for each size.
import AppKit

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func drawIcon() {
    // macOS icon grid: the shape is 824 points wide, centered, with room for its shadow.
    let body = NSRect(x: 100, y: 100, width: 824, height: 824)
    let shape = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)

    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = color(0x000000, 0.35)
    shadow.shadowOffset = NSSize(width: 0, height: -12)
    shadow.shadowBlurRadius = 28
    shadow.set()
    color(0x1B2A55).setFill()
    shape.fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGraphicsContext.saveGraphicsState()
    shape.addClip()
    NSGradient(colors: [color(0x3B6FE0), color(0x1B2A55)])!.draw(in: body, angle: -90)
    // Soft light from the top.
    NSGradient(colors: [color(0xFFFFFF, 0.18), color(0xFFFFFF, 0)])!
        .draw(in: NSRect(x: 100, y: 560, width: 824, height: 364), angle: -90)

    // Folder back panel with tab.
    let back = NSBezierPath()
    back.move(to: NSPoint(x: 220, y: 220))
    back.line(to: NSPoint(x: 220, y: 560))
    back.appendArc(withCenter: NSPoint(x: 250, y: 560), radius: 30, startAngle: 180, endAngle: 90, clockwise: true)
    back.line(to: NSPoint(x: 400, y: 590))
    back.line(to: NSPoint(x: 440, y: 550))
    back.line(to: NSPoint(x: 774, y: 550))
    back.appendArc(withCenter: NSPoint(x: 774, y: 520), radius: 30, startAngle: 90, endAngle: 0, clockwise: true)
    back.line(to: NSPoint(x: 804, y: 220))
    back.close()
    color(0xE9A93A).setFill()
    back.fill()

    // The printed part: a slightly tapered block with visible layer lines, rising out of the folder.
    let layerHeight: CGFloat = 30
    let layerCount = 7
    let baseY: CGFloat = 380
    let block = NSBezierPath()
    for i in 0..<layerCount {
        let width = 330 - CGFloat(i) * 16
        let rect = NSRect(x: 512 - width / 2, y: baseY + CGFloat(i) * layerHeight, width: width, height: layerHeight)
        block.append(NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10))
        (i % 2 == 0 ? color(0xFF7A1A) : color(0xF46E12)).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10).fill()
        // Groove between layers, and a lit top edge.
        color(0x9A3A00, 0.35).setFill()
        NSBezierPath(rect: NSRect(x: rect.minX + 6, y: rect.minY, width: rect.width - 12, height: 3)).fill()
        color(0xFFFFFF, 0.22).setFill()
        NSBezierPath(rect: NSRect(x: rect.minX + 10, y: rect.maxY - 7, width: rect.width - 20, height: 3)).fill()
    }
    // Shade the right side so the block reads as 3D.
    let topWidth = 330 - CGFloat(layerCount - 1) * 16
    let side = NSBezierPath()
    side.move(to: NSPoint(x: 512 + 165 - 60, y: baseY))
    side.line(to: NSPoint(x: 512 + 165, y: baseY))
    side.line(to: NSPoint(x: 512 + topWidth / 2, y: baseY + CGFloat(layerCount) * layerHeight))
    side.line(to: NSPoint(x: 512 + topWidth / 2 - 50, y: baseY + CGFloat(layerCount) * layerHeight))
    side.close()
    NSGraphicsContext.saveGraphicsState()
    block.addClip()
    color(0x000000, 0.12).setFill()
    side.fill()
    NSGraphicsContext.restoreGraphicsState()
    let topY = baseY + CGFloat(layerCount) * layerHeight

    // Fresh filament bead the nozzle is laying down.
    color(0xFFB36B).setFill()
    NSBezierPath(roundedRect: NSRect(x: 430, y: topY, width: 110, height: 20), xRadius: 10, yRadius: 10).fill()

    // Nozzle: heater block, then a cone tip.
    let nozzleX: CGFloat = 512
    let blockRect = NSRect(x: nozzleX - 78, y: topY + 92, width: 156, height: 96)
    color(0xD9DEE8).setFill()
    NSBezierPath(roundedRect: blockRect, xRadius: 18, yRadius: 18).fill()
    color(0xFFFFFF, 0.5).setFill()
    NSBezierPath(roundedRect: NSRect(x: blockRect.minX + 16, y: blockRect.maxY - 26, width: blockRect.width - 32, height: 10),
                 xRadius: 5, yRadius: 5).fill()
    let cone = NSBezierPath()
    cone.move(to: NSPoint(x: nozzleX - 46, y: topY + 92))
    cone.line(to: NSPoint(x: nozzleX + 46, y: topY + 92))
    cone.line(to: NSPoint(x: nozzleX + 12, y: topY + 30))
    cone.line(to: NSPoint(x: nozzleX - 12, y: topY + 30))
    cone.close()
    color(0xF2C14E).setFill()
    cone.fill()
    // Filament running from the tip into the bead.
    color(0xFF8A2A).setFill()
    NSBezierPath(rect: NSRect(x: nozzleX - 7, y: topY + 14, width: 14, height: 18)).fill()
    // Feed tube going up out of the frame.
    color(0xFFFFFF, 0.85).setFill()
    NSBezierPath(roundedRect: NSRect(x: nozzleX - 16, y: blockRect.maxY, width: 32, height: 260), xRadius: 16, yRadius: 16).fill()

    // Folder front panel, slightly tilted toward the viewer, covering the base of the part.
    let front = NSBezierPath()
    front.move(to: NSPoint(x: 220, y: 220))
    front.line(to: NSPoint(x: 804, y: 220))
    front.line(to: NSPoint(x: 828, y: 440))
    front.line(to: NSPoint(x: 196, y: 440))
    front.close()
    NSGraphicsContext.saveGraphicsState()
    let frontShadow = NSShadow()
    frontShadow.shadowColor = color(0x000000, 0.25)
    frontShadow.shadowOffset = NSSize(width: 0, height: 8)
    frontShadow.shadowBlurRadius = 18
    frontShadow.set()
    NSGradient(colors: [color(0xFFD36E), color(0xF5B83F)])!.draw(in: front, angle: -90)
    NSGraphicsContext.restoreGraphicsState()
    // Front-panel lip highlight.
    color(0xFFFFFF, 0.45).setFill()
    NSBezierPath(rect: NSRect(x: 200, y: 432, width: 624, height: 8)).fill()

    NSGraphicsContext.restoreGraphicsState()
}

func png(size: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: size, height: size)
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    ctx.imageInterpolation = .high
    NSGraphicsContext.current = ctx
    let scale = CGFloat(size) / 1024
    ctx.cgContext.scaleBy(x: scale, y: scale)
    drawIcon()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset")
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try png(size: base).write(to: out.appendingPathComponent("icon_\(base)x\(base).png"))
    try png(size: base * 2).write(to: out.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
