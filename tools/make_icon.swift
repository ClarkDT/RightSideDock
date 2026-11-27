// Renders the RightSideDock app icon directly to an .icns file (and optional preview PNG).
// Usage: swiftc tools/make_icon.swift -o /tmp/make_icon && /tmp/make_icon AppIcon.icns [preview.png]
import AppKit
import ImageIO

let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.icns"
let previewPath = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : nil

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}

func render(_ px: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px) / 1024

    // Body on Apple's 824/1024 icon grid, with a soft drop shadow.
    let body = NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let bodyPath = NSBezierPath(roundedRect: body, xRadius: 185 * s, yRadius: 185 * s)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
    shadow.shadowOffset = NSSize(width: 0, height: -10 * s)
    shadow.shadowBlurRadius = 24 * s
    shadow.set()
    color(30, 36, 56).setFill()
    bodyPath.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(colors: [color(58, 72, 112), color(18, 21, 36)])!.draw(in: bodyPath, angle: -90)

    // A faint "desktop window" on the left for context.
    let window = NSRect(x: 190 * s, y: 330 * s, width: 340 * s, height: 360 * s)
    let windowPath = NSBezierPath(roundedRect: window, xRadius: 28 * s, yRadius: 28 * s)
    NSColor.white.withAlphaComponent(0.07).setFill()
    windowPath.fill()
    for (i, c) in [color(255, 95, 87), color(254, 188, 46), color(40, 200, 64)].enumerated() {
        let d = 22 * s
        let dot = NSRect(x: window.minX + 26 * s + CGFloat(i) * 34 * s, y: window.maxY - 44 * s, width: d, height: d)
        c.withAlphaComponent(0.55).setFill()
        NSBezierPath(ovalIn: dot).fill()
    }

    // The frosted right-side dock.
    let pill = NSRect(x: 610 * s, y: 230 * s, width: 190 * s, height: 564 * s)
    let pillPath = NSBezierPath(roundedRect: pill, xRadius: 62 * s, yRadius: 62 * s)
    NSColor.white.withAlphaComponent(0.16).setFill()
    pillPath.fill()
    NSColor.white.withAlphaComponent(0.38).setStroke()
    pillPath.lineWidth = 4 * s
    pillPath.stroke()

    // App tiles with running dots on the screen-edge side.
    let tiles: [(NSColor, NSColor, Bool)] = [
        (color(90, 170, 255), color(30, 110, 235), true),
        (color(120, 225, 140), color(40, 170, 80), false),
        (color(255, 190, 90), color(240, 120, 40), true),
        (color(255, 120, 170), color(215, 50, 110), false)
    ]
    let tile: CGFloat = 110 * s, gap: CGFloat = 22 * s, margin: CGFloat = 29 * s
    for (i, (top, bottom, running)) in tiles.enumerated() {
        let y = pill.maxY - margin - CGFloat(i + 1) * tile - CGFloat(i) * gap
        let rect = NSRect(x: pill.midX - tile / 2, y: y, width: tile, height: tile)
        let path = NSBezierPath(roundedRect: rect, xRadius: 26 * s, yRadius: 26 * s)
        NSGradient(colors: [top, bottom])!.draw(in: path, angle: -90)
        if running {
            let d = 14 * s
            NSColor.white.withAlphaComponent(0.9).setFill()
            NSBezierPath(ovalIn: NSRect(x: rect.maxX + 13 * s, y: rect.midY - d / 2, width: d, height: d)).fill()
        }
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let sizes = [16, 32, 64, 128, 256, 512, 1024]
let outURL = URL(fileURLWithPath: outPath) as CFURL
guard let dest = CGImageDestinationCreateWithURL(outURL, "com.apple.icns" as CFString, sizes.count, nil) else {
    fputs("Failed to create ICNS destination at \(outPath)\n", stderr)
    exit(1)
}
for px in sizes {
    let rep = render(px)
    CGImageDestinationAddImage(dest, rep.cgImage!, nil)
    if px == 512, let previewPath, let png = rep.representation(using: .png, properties: [:]) {
        try png.write(to: URL(fileURLWithPath: previewPath))
    }
}
guard CGImageDestinationFinalize(dest) else {
    fputs("Failed to finalize ICNS at \(outPath)\n", stderr)
    exit(1)
}
print("Wrote \(outPath)")
