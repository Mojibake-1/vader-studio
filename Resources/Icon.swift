import AppKit

// Builds the app icon set from the controller artwork, on the standard macOS icon grid.
// Usage: swift Icon.swift <output.iconset> <icon-art.png>
let destination = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
guard CommandLine.arguments.count > 2, let art = NSImage(contentsOfFile: CommandLine.arguments[2]) else {
    FileHandle.standardError.write("icon artwork not found\n".data(using: .utf8)!)
    exit(1)
}
try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale, n = CGFloat(pixels)
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        let context = NSGraphicsContext(bitmapImageRep: rep)!
        context.imageInterpolation = .high
        NSGraphicsContext.current = context
        let side = n * 824 / 1024, radius = n * 185 / 1024
        let body = CGRect(x: (n - side) / 2, y: (n - side) / 2 + n * 0.008, width: side, height: side)
        let tile = NSBezierPath(roundedRect: body, xRadius: radius, yRadius: radius)

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.4)
        shadow.shadowBlurRadius = n * 0.028
        shadow.shadowOffset = NSSize(width: 0, height: -n * 0.012)
        shadow.set()
        NSColor(srgbRed: 0.045, green: 0.05, blue: 0.065, alpha: 1).setFill()
        tile.fill()
        NSGraphicsContext.restoreGraphicsState()

        NSGraphicsContext.saveGraphicsState()
        tile.addClip()
        art.draw(in: body.insetBy(dx: -side * 0.05, dy: -side * 0.05), from: .zero, operation: .sourceOver, fraction: 1)
        NSGradient(starting: NSColor.white.withAlphaComponent(0.09), ending: NSColor.white.withAlphaComponent(0))!.draw(in: tile, angle: -90)
        NSGraphicsContext.restoreGraphicsState()

        let edge = NSBezierPath(roundedRect: body.insetBy(dx: n * 0.002, dy: n * 0.002), xRadius: radius, yRadius: radius)
        edge.lineWidth = max(1, n * 0.004)
        NSColor.white.withAlphaComponent(0.13).setStroke()
        edge.stroke()
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try rep.representation(using: .png, properties: [:])!.write(to: destination.appendingPathComponent(name))
    }
}
