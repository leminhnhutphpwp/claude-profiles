// Draws the app icon (two people + small star on orange #d97757, rounded) as a 1024px PNG.
// Usage: swift scripts/make-icon.swift <out.png>
import AppKit

let out = CommandLine.arguments[1]
let size: CGFloat = 1024
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
                    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: cs, components: [r / 255, g / 255, b / 255, a])!
}

// Background tile, macOS icon grid: 824px square, ~185px corner radius, soft shadow.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(0, 0, 0, 0.28))
ctx.addPath(tilePath); ctx.setFillColor(rgb(217, 119, 87)); ctx.fillPath()
ctx.restoreGState()
// Gentle top highlight.
ctx.saveGState()
ctx.addPath(tilePath); ctx.clip()
let grad = CGGradient(colorsSpace: cs, colors: [rgb(255, 255, 255, 0.16), rgb(255, 255, 255, 0)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 480), options: [])
ctx.restoreGState()

func person(cx: CGFloat, baseY: CGFloat, scale s: CGFloat, color: CGColor) {
    ctx.setFillColor(color)
    // head
    let r = 92 * s
    ctx.fillEllipse(in: CGRect(x: cx - r, y: baseY + 250 * s, width: 2 * r, height: 2 * r))
    // shoulders: rounded-top body
    let w = 300 * s, h = 210 * s
    let body = CGMutablePath()
    body.move(to: CGPoint(x: cx - w / 2, y: baseY))
    body.addLine(to: CGPoint(x: cx - w / 2, y: baseY + h - w / 2))
    body.addArc(center: CGPoint(x: cx, y: baseY + h - w / 2), radius: w / 2, startAngle: .pi, endAngle: 0, clockwise: true)
    body.addLine(to: CGPoint(x: cx + w / 2, y: baseY))
    body.closeSubpath()
    ctx.addPath(body); ctx.fillPath()
}

// Clip people to the tile bottom so the bodies end cleanly.
ctx.saveGState()
ctx.addPath(tilePath); ctx.clip()
ctx.clip(to: CGRect(x: 0, y: 250, width: size, height: size))
person(cx: 610, baseY: 250, scale: 0.92, color: rgb(255, 236, 226, 0.72))   // back
person(cx: 430, baseY: 250, scale: 1.08, color: rgb(255, 255, 255))         // front
ctx.restoreGState()

// Small four-point star, top right.
func star(cx: CGFloat, cy: CGFloat, r: CGFloat) {
    let p = CGMutablePath()
    let inner = r * 0.3
    for i in 0..<8 {
        let a = CGFloat(i) * .pi / 4 + .pi / 2
        let rr = i % 2 == 0 ? r : inner
        let pt = CGPoint(x: cx + cos(a) * rr, y: cy + sin(a) * rr)
        i == 0 ? p.move(to: pt) : p.addLine(to: pt)
    }
    p.closeSubpath()
    ctx.addPath(p); ctx.setFillColor(rgb(255, 255, 255)); ctx.fillPath()
}
star(cx: 742, cy: 760, r: 78)
star(cx: 820, cy: 650, r: 34)

let img = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: img)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
