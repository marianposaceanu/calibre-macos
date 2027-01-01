import AppKit

let base = URL(fileURLWithPath: ".build/Folio.iconset", isDirectory: true)
try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
func color(_ hex: Int) -> NSColor {
  NSColor(
    srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
    blue: CGFloat(hex & 255) / 255, alpha: 1)
}
for size in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let n = size * scale
    let image = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: image)!
    NSGraphicsContext.current = context
    context.cgContext.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
    let tile = NSBezierPath(
      roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 192, yRadius: 192)
    let shadow = NSShadow()
    shadow.shadowBlurRadius = 22
    shadow.shadowOffset = NSSize(width: 0, height: -12)
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.24)
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    color(0x14478e).setFill()
    tile.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(colors: [color(0x15378d), color(0x1374d7), color(0x53c9f3)])!.draw(
      in: tile, angle: 73)
    NSColor.white.withAlphaComponent(0.36).setStroke()
    tile.lineWidth = 3
    tile.stroke()
    func page(_ side: CGFloat, _ lift: CGFloat) -> NSBezierPath {
      let path = NSBezierPath()
      func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: 512 + x * side, y: y + lift) }
      path.move(to: p(0, 304))
      path.curve(to: p(270, 362), controlPoint1: p(75, 369), controlPoint2: p(197, 374))
      path.curve(to: p(294, 386), controlPoint1: p(290, 360), controlPoint2: p(294, 372))
      path.line(to: p(294, 702))
      path.curve(to: p(268, 731), controlPoint1: p(294, 724), controlPoint2: p(282, 729))
      path.curve(to: p(0, 664), controlPoint1: p(175, 748), controlPoint2: p(68, 737))
      path.close()
      return path
    }
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    for side in [-1.0, 1.0] {
      color(0xb9dbfa).setFill()
      page(side, -42).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(colors: [color(0xffffff), color(0xf6fcff), color(0xc0d9fa)])!.draw(
      in: page(-1, 0), angle: 0)
    NSGradient(colors: [color(0xe4f1ff), color(0xffffff), color(0xf2f9ff)])!.draw(
      in: page(1, 0), angle: 0)
    let ribbon = NSBezierPath()
    ribbon.move(to: NSPoint(x: 648, y: 734))
    for pt in [(720, 737), (720, 490), (684, 526), (648, 490)] {
      ribbon.line(to: NSPoint(x: pt.0, y: pt.1))
    }
    ribbon.close()
    NSGradient(starting: color(0xfd6742), ending: color(0xffad48))!.draw(in: ribbon, angle: 90)
    NSGraphicsContext.restoreGraphicsState()
    let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
    try image.representation(using: .png, properties: [:])!.write(
      to: base.appendingPathComponent(name))
  }
}
