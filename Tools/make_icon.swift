// Draws Tallow's app icon. Usage: swift make_icon.swift <folder.iconset>
import AppKit

func color(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}

/// Drawn on a 1024-point canvas: the menu bar pill, two thirds full.
func draw() {
    let tile = NSBezierPath(roundedRect: NSRect(x: 104, y: 104, width: 816, height: 816), xRadius: 184, yRadius: 184)
    color(0xFFFFFF).setFill(); tile.fill()
    color(0xDDDDDD).setStroke(); tile.lineWidth = 8; tile.stroke()
    let pill = NSBezierPath(roundedRect: NSRect(x: 402, y: 242, width: 220, height: 540), xRadius: 110, yRadius: 110)
    NSGraphicsContext.saveGraphicsState()
    pill.addClip()
    color(0xBFD9F7).setFill()
    NSBezierPath(rect: NSRect(x: 402, y: 242, width: 220, height: 350)).fill()
    color(0x000000).setFill()
    NSBezierPath(rect: NSRect(x: 402, y: 574, width: 220, height: 36)).fill()
    NSGraphicsContext.restoreGraphicsState()
    color(0x000000).setStroke(); pill.lineWidth = 40; pill.stroke()
}

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = points * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        let context = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
        draw()
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try rep.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
    }
}
