// Renders the MeiMemo app icon into the asset catalog.
// Usage, from the repo root: swift Design/make-icon.swift [output.appiconset] [full-1024.png]
//
// Mei icon language: icon-base.png is the tile MeiRadio, MeiSound and MeiConnect share
// (background and "MEI" text, pixel for pixel). This draws MeiMemo's symbol, a stack of notes,
// onto it in the same box (x 258…765, y 325…744, y up), stroke width (52 px) and
// blue → red gradient (#5794F7 at x 284, #AF75B0 at 512, #F9585F at 740) as the other apps.
// Design/AppIcon.svg is the same drawing as a vector master.
import AppKit

let args = CommandLine.arguments
let out = URL(fileURLWithPath: args.count > 1 ? args[1] : "App/Resources/Assets.xcassets/AppIcon.appiconset")
let here = URL(fileURLWithPath: args[0]).deletingLastPathComponent()
guard let base = NSImage(contentsOf: here.appendingPathComponent("icon-base.png")) else {
    fatalError("icon-base.png not found next to make-icon.swift")
}

func srgb(_ hex: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

// The glyph is drawn in a 256-unit design space (y down). Its stroked bounding box is
// x 62.5…193.5, y 60.5…181.5 (stroke 15), centre (128, 121). It is scaled so that box has the
// height of the shared symbol box (419 px), which also makes the stroke 52 px like the others.
let scale: CGFloat = 419 / 121
let centre = CGPoint(x: 511.5, y: 534.5)   // centre of the shared symbol box, y up

func glyph(strokeUnits: CGFloat) -> CGPath {
    let back = CGMutablePath()          // back card, an open L behind the front card
    back.move(to: CGPoint(x: 92, y: 80))
    back.addArc(tangent1End: CGPoint(x: 92, y: 68), tangent2End: CGPoint(x: 186, y: 68), radius: 10)
    back.addArc(tangent1End: CGPoint(x: 186, y: 68), tangent2End: CGPoint(x: 186, y: 152), radius: 10)
    back.addArc(tangent1End: CGPoint(x: 186, y: 152), tangent2End: CGPoint(x: 92, y: 152), radius: 10)
    back.addLine(to: CGPoint(x: 174, y: 152))
    let front = CGPath(roundedRect: CGRect(x: 70, y: 92, width: 100, height: 82),
                       cornerWidth: 12, cornerHeight: 12, transform: nil)
    let lines = CGMutablePath()
    lines.move(to: CGPoint(x: 90, y: 120)); lines.addLine(to: CGPoint(x: 150, y: 120))
    lines.move(to: CGPoint(x: 90, y: 146)); lines.addLine(to: CGPoint(x: 132, y: 146))

    func stroked(_ p: CGPath) -> CGPath {
        p.copy(strokingWithWidth: strokeUnits, lineCap: .round, lineJoin: .round, miterLimit: 10)
    }
    let shape = stroked(back).union(stroked(front)).union(stroked(lines))
    var t = CGAffineTransform(a: scale, b: 0, c: 0, d: -scale,
                              tx: centre.x - 128 * scale, ty: centre.y + 121 * scale)
    return shape.copy(using: &t)!
}

/// Up to 32 px the strokes are heavier so the stack stays readable.
func symbol(small: Bool) -> CGPath { glyph(strokeUnits: small ? 19 : 15) }

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        .retagging(with: .sRGB)!
    rep.size = NSSize(width: px, height: px)
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    context.cgContext.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    base.draw(in: CGRect(x: 0, y: 0, width: 1024, height: 1024))
    NSBezierPath(cgPath: symbol(small: px <= 32)).addClip()
    NSGradient(colorsAndLocations: (srgb(0x5794F7), 0), (srgb(0xAF75B0), 0.5), (srgb(0xF9585F), 1))!
        .draw(from: NSPoint(x: 284, y: 0), to: NSPoint(x: 740, y: 0),
              options: [.drawsBeforeStartingLocation, .drawsAfterEndingLocation])
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
var images: [[String: String]] = []
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        try render(size * scale).write(to: out.appendingPathComponent(name))
        images.append(["idiom": "mac", "size": "\(size)x\(size)", "scale": "\(scale)x", "filename": name])
    }
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    .write(to: out.appendingPathComponent("Contents.json"))
if args.count > 2 { try render(1024).write(to: URL(fileURLWithPath: args[2])) }
print("Wrote \(out.path)")
