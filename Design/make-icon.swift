// Draws MeiMemo's app icon, in the same way as MeiSound's.
// Usage, from the repo root: swift Design/make-icon.swift
//
// Writes:
// - App/Resources/AppIcon.icon: an Icon Composer document with a light and a dark background and
//   the symbol on top. macOS picks the background to match Light or Dark Mode (Dock, Finder,
//   Launchpad); the build compiles it with actool, which also makes AppIcon.icns for older macOS.
// - App/Resources/AppIconLight.png and AppIconDark.png: the finished icons, for the "App icon"
//   setting, which can fix the Dock and About icon to one of them while MeiMemo runs.
// - Design/icon-light.png and icon-dark.png: 256 px copies for the README.
//
// Mei icon language, as in MeiSound: no text, the symbol about 600 of 1024 px wide and centred,
// blue → purple → red gradient (#5794F7, #AF75B0, #F9585F) across it, MeiSound's tile colours.
import AppKit

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let doc = root.appendingPathComponent("App/Resources/AppIcon.icon")
let assets = doc.appendingPathComponent("Assets")
try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)

func srgb(_ hex: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

/// Draws into a px × px sRGB bitmap whose drawing space is 1024 × 1024, y up.
func png(_ px: Int, to url: URL, _ draw: () -> Void) throws {
    let cg = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    cg.interpolationQuality = .high
    cg.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: false)
    draw()
    NSGraphicsContext.restoreGraphicsState()
    try NSBitmapImageRep(cgImage: cg.makeImage()!).representation(using: .png, properties: [:])!.write(to: url)
}

/// The stack of notes: a back card (an open L behind), a front card and two lines, drawn in a
/// 256-unit design space (y down) with a 15-unit round stroke, merged into one filled shape.
func notes() -> CGPath {
    let back = CGMutablePath()
    back.move(to: CGPoint(x: 92, y: 80))
    back.addArc(tangent1End: CGPoint(x: 92, y: 68), tangent2End: CGPoint(x: 186, y: 68), radius: 10)
    back.addArc(tangent1End: CGPoint(x: 186, y: 68), tangent2End: CGPoint(x: 186, y: 152), radius: 10)
    back.addArc(tangent1End: CGPoint(x: 186, y: 152), tangent2End: CGPoint(x: 92, y: 152), radius: 10)
    back.addLine(to: CGPoint(x: 174, y: 152))
    let front = CGPath(roundedRect: CGRect(x: 70, y: 92, width: 100, height: 82), cornerWidth: 12, cornerHeight: 12, transform: nil)
    let lines = CGMutablePath()
    lines.move(to: CGPoint(x: 90, y: 120)); lines.addLine(to: CGPoint(x: 150, y: 120))
    lines.move(to: CGPoint(x: 90, y: 146)); lines.addLine(to: CGPoint(x: 132, y: 146))
    func stroked(_ p: CGPath) -> CGPath { p.copy(strokingWithWidth: 15, lineCap: .round, lineJoin: .round, miterLimit: 10) }
    return stroked(back).union(stroked(front)).union(stroked(lines))
}

/// The symbol in a 1024 layer that stands for the whole tile: 67% of its height, centred, which
/// gives the same footprint as MeiSound's speaker.
func drawSymbol(in tile: CGRect) {
    let shape = notes()
    let b = shape.boundingBoxOfPath, s = tile.height * 0.67 / b.height
    var t = CGAffineTransform(a: s, b: 0, c: 0, d: -s, tx: tile.midX - b.midX * s, ty: tile.midY + b.midY * s)
    let path = NSBezierPath(cgPath: shape.copy(using: &t)!)
    NSGraphicsContext.saveGraphicsState()
    path.addClip()
    NSGradient(colors: [srgb(0x5794F7), srgb(0xAF75B0), srgb(0xF9585F)], atLocations: [0, 0.5, 1], colorSpace: .sRGB)!
        .draw(from: NSPoint(x: path.bounds.minX - 8, y: 0), to: NSPoint(x: path.bounds.maxX + 8, y: 0),
              options: [.drawsBeforeStartingLocation, .drawsAfterEndingLocation])
    NSGraphicsContext.restoreGraphicsState()
}

let full = CGRect(x: 0, y: 0, width: 1024, height: 1024)
func gradient(_ top: UInt32, _ bottom: UInt32) -> NSGradient {
    NSGradient(colors: [srgb(top), srgb(bottom)], atLocations: [0, 1], colorSpace: .sRGB)!
}

// Icon Composer layers (MeiSound's backgrounds, top → bottom).
try png(1024, to: assets.appendingPathComponent("bg-light.png")) { gradient(0xFBFBFC, 0xE4E4E9).draw(in: full, angle: -90) }
try png(1024, to: assets.appendingPathComponent("bg-dark.png")) { gradient(0x383942, 0x1B1B21).draw(in: full, angle: -90) }
try png(1024, to: assets.appendingPathComponent("symbol.png")) { drawSymbol(in: full) }
let json = """
{
  "groups" : [
    {
      "layers" : [
        { "glass" : false, "image-name" : "symbol.png", "name" : "symbol" },
        {
          "glass" : false,
          "image-name-specializations" : [
            { "value" : "bg-light.png" },
            { "appearance" : "dark", "value" : "bg-dark.png" }
          ],
          "name" : "background"
        }
      ],
      "shadow" : { "kind" : "neutral", "opacity" : 0.5 },
      "translucency" : { "enabled" : false, "value" : 0 }
    }
  ],
  "supported-platforms" : { "squares" : [ "macOS" ] }
}

"""
try json.write(to: doc.appendingPathComponent("icon.json"), atomically: true, encoding: .utf8)

// Finished icons as macOS shows them: the tile at 824 px in the 1024 canvas. The tile colours
// are the ones macOS renders from the layers above (it darkens the dark one a little).
func finished(_ px: Int, light: Bool, to url: URL) throws {
    try png(px, to: url) {
        let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
        let shape = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        (light ? gradient(0xFBFBFC, 0xE4E4E9) : gradient(0x2B2B33, 0x141418)).draw(in: tile, angle: -90)
        drawSymbol(in: tile)
        NSGraphicsContext.restoreGraphicsState()
        (light ? NSColor(white: 0, alpha: 0.10) : NSColor(white: 1, alpha: 0.14)).setStroke()
        shape.lineWidth = 2
        shape.stroke()
    }
}
for light in [true, false] {
    let name = light ? "Light" : "Dark"
    try finished(1024, light: light, to: root.appendingPathComponent("App/Resources/AppIcon\(name).png"))
    try finished(256, light: light, to: root.appendingPathComponent("Design/icon-\(name.lowercased()).png"))
}
print("Wrote \(doc.path), the finished icons and the README pictures")
