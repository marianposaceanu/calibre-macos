import AppKit
import Foundation

// Run from the repository root. Only the local build directory receives artwork.
let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let config = NSImage.SymbolConfiguration(pointSize: 25, weight: .regular, scale: .medium)

func render(_ name: String, candidates: [String], tint: String) throws -> Data {
  guard
    let symbol = candidates.lazy.compactMap({
      NSImage(systemSymbolName: $0, accessibilityDescription: nil)
    }).first?.withSymbolConfiguration(config)
  else {
    throw NSError(
      domain: "MacSymbols", code: 1,
      userInfo: [
        NSLocalizedDescriptionKey: "No available system symbol for \(name)"
      ])
  }
  let color: NSColor
  switch tint {
  case "#red": color = .systemRed
  case "#green": color = .systemGreen
  case "#blue": color = .controlAccentColor
  case "#yellow": color = .systemOrange
  default: color = .labelColor
  }
  let n = 192
  guard
    let bitmap = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8,
      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
      bytesPerRow: 0, bitsPerPixel: 0
    ), let context = NSGraphicsContext(bitmapImageRep: bitmap)
  else {
    throw CocoaError(.fileWriteUnknown)
  }
  NSGraphicsContext.saveGraphicsState()
  defer { NSGraphicsContext.restoreGraphicsState() }
  NSGraphicsContext.current = context
  let box = NSRect(x: 0, y: 0, width: n, height: n)
  context.cgContext.clear(box)
  context.imageInterpolation = .high
  let scale = box.width * 0.98 / max(symbol.size.width, symbol.size.height)
  let w = symbol.size.width * scale
  let h = symbol.size.height * scale
  let rect = NSRect(x: box.midX - w / 2, y: box.midY - h / 2, width: w, height: h)
  symbol.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
  color.setFill()
  box.fill(using: .sourceIn)
  guard let data = bitmap.representation(using: .png, properties: [:]) else {
    throw CocoaError(.fileWriteUnknown)
  }
  return data
}

func build(_ file: String, dark: Bool) throws {
  let source = try String(contentsOfFile: "theme/\(file).txt", encoding: .utf8)
  let mode = dark ? "dark" : "light"
  let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)!
  for line in source.split(separator: "\n") {
    let parts = line.split(separator: " ").map(String.init)
    let name = parts[0]
    let options = parts.dropFirst().filter { !$0.hasPrefix("#") }
    var result: Result<Data, Error>!
    appearance.performAsCurrentDrawingAppearance {
      result = Result { try render(name, candidates: options, tint: parts.last!) }
    }
    let filename =
      file == "sidebar"
      ? "sidebar/mac-symbols-\(name).png"
      : "icons/\(name)-for-\(mode)-theme.png"
    let url = output.appendingPathComponent(filename)
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try result.get().write(to: url)
  }
}

do {
  try build("symbols", dark: false)
  try build("symbols", dark: true)
  try build("sidebar", dark: false)
} catch {
  fputs("Icon generation failed: \(error.localizedDescription)\n", stderr)
  exit(1)
}
