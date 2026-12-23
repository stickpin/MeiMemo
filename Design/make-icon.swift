// Draws MeiMemo's app icon, in the same way as MeiSound's.
// Usage, from the repo root: swift Design/make-icon.swift
//
// Writes:
// - App/Resources/AppIcon.icon: an Icon Composer document like MeiRadio's: a light and a dark
//   gradient as the document's fill and the symbol as a vector layer (notes.svg). macOS draws it in the "Icon & widget style" of System
//   Settings > Appearance (Default, Dark, Clear or Tinted) in Finder, the Dock and everywhere
//   else; the build compiles it with actool, which also makes AppIcon.icns (light) for older macOS.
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

// Icon Composer document, built like MeiRadio's: the tile is the document's own fill (a light and a
// dark gradient), and the symbol is a vector layer with its gradient. macOS can then draw every
// Icon & widget style itself: Clear makes the tile glass, Tinted colours the tile and shows the
// symbol in white.
for old in ["bg-light.png", "bg-dark.png", "symbol.png"] { try? FileManager.default.removeItem(at: assets.appendingPathComponent(old)) }

/// The symbol as SVG path data in the 1024 tile, y down, the same size and place as drawSymbol.
func symbolSVG() -> String {
    let shape = notes()
    let b = shape.boundingBoxOfPath, s = full.height * 0.67 / b.height
    var t = CGAffineTransform(a: s, b: 0, c: 0, d: s, tx: full.midX - b.midX * s, ty: full.midY - b.midY * s)
    let path = shape.copy(using: &t)!
    var d = ""
    func n(_ v: CGFloat) -> String { String(format: "%.2f", v) }
    path.applyWithBlock { element in
        let p = element.pointee.points
        switch element.pointee.type {
        case .moveToPoint: d += "M\(n(p[0].x)) \(n(p[0].y))"
        case .addLineToPoint: d += "L\(n(p[0].x)) \(n(p[0].y))"
        case .addQuadCurveToPoint: d += "Q\(n(p[0].x)) \(n(p[0].y)) \(n(p[1].x)) \(n(p[1].y))"
        case .addCurveToPoint: d += "C\(n(p[0].x)) \(n(p[0].y)) \(n(p[1].x)) \(n(p[1].y)) \(n(p[2].x)) \(n(p[2].y))"
        case .closeSubpath: d += "Z"
        @unknown default: break
        }
    }
    let box = path.boundingBoxOfPath
    return """
    <svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
    <defs><linearGradient id="g" gradientUnits="userSpaceOnUse" x1="\(n(box.minX - 8))" y1="0" x2="\(n(box.maxX + 8))" y2="0"><stop offset="0" stop-color="#5794F7"/><stop offset="0.5" stop-color="#AF75B0"/><stop offset="1" stop-color="#F9585F"/></linearGradient></defs>
    <path fill="url(#g)" fill-rule="nonzero" d="\(d)"/>
    </svg>

    """
}
try symbolSVG().write(to: assets.appendingPathComponent("notes.svg"), atomically: true, encoding: .utf8)

/// A top → bottom gradient fill for icon.json.
func fill(_ top: UInt32, _ bottom: UInt32, appearance: String?) -> String {
    func c(_ h: UInt32) -> String {
        String(format: "srgb:%.5f,%.5f,%.5f,1.00000", Double((h >> 16) & 0xFF) / 255, Double((h >> 8) & 0xFF) / 255, Double(h & 0xFF) / 255)
    }
    return """
        {\(appearance.map { " \"appearance\" : \"\($0)\"," } ?? "")
          "value" : {
            "linear-gradient" : [ "\(c(top))", "\(c(bottom))" ],
            "orientation" : { "start" : { "x" : 0.5, "y" : 0 }, "stop" : { "x" : 0.5, "y" : 1 } }
          }
        }
    """
}
// MeiRadio's tile colours (the same as MeiSound's as macOS shows them).
let json = """
{
  "fill-specializations" : [
\(fill(0xFBFBFC, 0xE4E4E9, appearance: nil)),
\(fill(0x2B2B33, 0x141418, appearance: "dark"))
  ],
  "groups" : [
    {
      "layers" : [
        {
          "glass" : false,
          "image-name" : "notes.svg",
          "name" : "notes",
          "fill-specializations" : [
            { "value" : "automatic" },
            { "appearance" : "tinted", "value" : { "solid" : "srgb:1.00000,1.00000,1.00000,1.00000" } }
          ]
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
    try finished(256, light: light, to: root.appendingPathComponent("Design/icon-\(name.lowercased()).png"))
}
print("Wrote \(doc.path) and the README pictures")
