import AppKit

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor {
    NSColor(srgbRed: r/255, green: g/255, blue: b/255, alpha: 1)
}

for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = size * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x: CGFloat(px)/1024, y: CGFloat(px)/1024)
        let background = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824),
                                       xRadius: 192, yRadius: 192)
        NSGradient(starting: rgb(17,22,49), ending: rgb(50,66,118))!.draw(in: background, angle: 64)
        func arc(_ radius: CGFloat, _ end: CGFloat, _ color: NSColor) {
            let path = NSBezierPath()
            path.appendArc(withCenter: NSPoint(x: 512, y: 512), radius: radius,
                           startAngle: -90, endAngle: end, clockwise: true)
            color.setStroke()
            path.lineWidth = 84
            path.lineCapStyle = .round
            path.stroke()
        }
        for radius: CGFloat in [272, 150] { arc(radius, -449, .white.withAlphaComponent(0.10)) }
        arc(272, -382, rgb(68,234,221))
        arc(150, -305, rgb(161,157,255))
        let suffix = scale == 2 ? "@2x" : ""
        let path = ".build/AppIcon.iconset/icon_\(size)x\(size)\(suffix).png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    }
}
