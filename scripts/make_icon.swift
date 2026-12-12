import AppKit
import SwiftUI

let source = URL(fileURLWithPath: "Resources/GestureKeys.svg")
guard let logo = NSImage(contentsOf: source) else {
    fatalError("Cannot read \(source.path)")
}

private func render(_ size: Int) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                  colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let scale = CGFloat(size) / 1024
    let context = NSGraphicsContext.current!.cgContext
    context.scaleBy(x: scale, y: scale)
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    context.addPath(RoundedRectangle(cornerRadius: 185, style: .continuous).path(in: tile).cgPath)
    context.setFillColor(NSColor.white.cgColor)
    context.fillPath()
    logo.draw(in: tile.insetBy(dx: 100, dy: 100), from: .zero, operation: .sourceOver, fraction: 1)
    return bitmap.representation(using: .png, properties: [:])!
}

let destination = CommandLine.arguments[1]
let temporary = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("GestureKeys-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: temporary) }
let names = [16:["icon_16x16"], 32:["icon_16x16@2x","icon_32x32"], 64:["icon_32x32@2x"],
             128:["icon_128x128"], 256:["icon_128x128@2x","icon_256x256"], 512:["icon_256x256@2x","icon_512x512"], 1024:["icon_512x512@2x"]]
for size in names.keys.sorted() {
    let data = render(size)
    for name in names[size]! { try data.write(to: temporary.appendingPathComponent(name + ".png")) }
}
let process = Process(); process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", temporary.path, "-o", destination]
try process.run(); process.waitUntilExit()
if process.terminationStatus != 0 { exit(process.terminationStatus) }
