// Measures the symbol and the MEI text in Mei app icons and puts them side by side.
// Usage: swift Design/make-compare.swift out.png name=icon-1024.png ...
// Prints, for each icon (1024 px, y down): the bounding box of the coloured symbol and of the
// white "MEI" text. The picture shows each icon at 360 px with the shared symbol box drawn on it.
import AppKit

let args = Array(CommandLine.arguments.dropFirst())
let outPath = args[0]
let inputs = args.dropFirst().map { arg -> (String, String) in
    let parts = arg.split(separator: "=", maxSplits: 1).map(String.init)
    return (parts[0], parts[1])
}

func bitmap(_ path: String) -> NSBitmapImageRep {
    let image = NSImage(contentsOfFile: path)!
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: CGRect(x: 0, y: 0, width: 1024, height: 1024))
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

struct Box { var minX = Int.max, minY = Int.max, maxX = Int.min, maxY = Int.min
    mutating func add(_ x: Int, _ y: Int) { minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y) }
    var text: String { "x \(minX)…\(maxX) (w \(maxX - minX + 1)), y \(minY)…\(maxY) (h \(maxY - minY + 1))" }
}

func measure(_ rep: NSBitmapImageRep) -> (symbol: Box, mei: Box, strokeRow: Int) {
    var symbol = Box(), mei = Box()
    let data = rep.bitmapData!, bpr = rep.bytesPerRow
    for y in 0..<1024 { for x in 0..<1024 {
        let p = data + y * bpr + x * 4
        let r = Int(p[0]), g = Int(p[1]), b = Int(p[2]), a = Int(p[3])
        guard a > 200 else { continue }
        let mx = max(r, g, b), mn = min(r, g, b)
        if mx - mn > 60 && mx > 120 { symbol.add(x, y) }
        else if mn > 200 && y > 700 { mei.add(x, y) }
    } }
    return (symbol, mei, 0)
}

let cell = 360, pad = 24, label = 30
let width = inputs.count * (cell + pad) + pad, height = cell + 2 * pad + label
let canvas = NSImage(size: NSSize(width: width, height: height))
canvas.lockFocus()
NSColor(white: 0.93, alpha: 1).setFill()
CGRect(x: 0, y: 0, width: width, height: height).fill()
for (i, (name, path)) in inputs.enumerated() {
    let rep = bitmap(path)
    let m = measure(rep)
    print("\(name): symbol \(m.symbol.text); MEI \(m.mei.text)")
    let x = pad + i * (cell + pad)
    let rect = CGRect(x: x, y: pad + label, width: cell, height: cell)
    NSImage(contentsOfFile: path)!.draw(in: rect)
    // Shared symbol box (1024 px, y up: x 258…765, y 325…744) and MEI baseline guide.
    let k = CGFloat(cell) / 1024
    NSColor.systemGreen.withAlphaComponent(0.8).setStroke()
    let guide = NSBezierPath(rect: CGRect(x: rect.minX + 258 * k, y: rect.minY + 325 * k,
                                          width: 507 * k, height: 419 * k))
    guide.lineWidth = 1
    guide.stroke()
    let meiTop = NSBezierPath()
    meiTop.move(to: NSPoint(x: rect.minX + 380 * k, y: rect.minY + CGFloat(1024 - m.mei.minY) * k))
    meiTop.line(to: NSPoint(x: rect.minX + 644 * k, y: rect.minY + CGFloat(1024 - m.mei.minY) * k))
    meiTop.stroke()
    let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.boldSystemFont(ofSize: 16), .foregroundColor: NSColor.black]
    let s = NSAttributedString(string: name, attributes: attrs)
    s.draw(at: NSPoint(x: CGFloat(x) + (CGFloat(cell) - s.size().width) / 2, y: CGFloat(pad) / 2))
}
canvas.unlockFocus()
let tiff = canvas.tiffRepresentation!
try NSBitmapImageRep(data: tiff)!.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outPath))
print("Wrote \(outPath)")
