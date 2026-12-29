#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

// Renders a crisp 1024x1024 macOS app icon for Syncer and writes an iconset.
let args = CommandLine.arguments
let outDir = args.count > 1 ? args[1] : "assets/AppIcon.iconset"

let fm = FileManager.default
try? fm.removeItem(atPath: outDir)
try fm.createDirectory(atPath: outDir, withIntermediateDirectories: true)

func renderIcon(px: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: px, height: px)

    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext
    cg.setAllowsAntialiasing(true)
    cg.setShouldAntialias(true)

    // Normalize coordinate space to 1024x1024 (origin bottom-left).
    let scale = CGFloat(px) / 1024.0
    cg.scaleBy(x: scale, y: scale)

    let cs = CGColorSpaceCreateDeviceRGB()

    // Apple macOS HIG squircle bounds (~824x824 centered inside 1024x1024).
    let inset: CGFloat = 100.0
    let box = CGRect(x: inset, y: inset, width: 1024.0 - inset * 2.0, height: 1024.0 - inset * 2.0)
    let cornerRadius: CGFloat = 186.0
    let squircle = NSBezierPath(roundedRect: box, xRadius: cornerRadius, yRadius: cornerRadius)

    // 1. Soft ambient drop shadow beneath the icon tile
    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0, height: -20),
        blur: 42,
        color: CGColor(colorSpace: cs, components: [0, 0, 0, 0.48])
    )
    NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.13, alpha: 1.0).setFill()
    squircle.fill()
    cg.restoreGState()

    // 2. Clipped icon background with deep obsidian gradient + subtle dual-color aura
    cg.saveGState()
    squircle.addClip()

    let bgColors = [
        CGColor(colorSpace: cs, components: [0.145, 0.165, 0.225, 1.0])!,
        CGColor(colorSpace: cs, components: [0.065, 0.075, 0.105, 1.0])!,
    ] as CFArray
    let bgGrad = CGGradient(colorsSpace: cs, colors: bgColors, locations: [0.0, 1.0])!
    cg.drawLinearGradient(
        bgGrad,
        start: CGPoint(x: 512, y: box.maxY),
        end: CGPoint(x: 512, y: box.minY),
        options: []
    )

    // Subtle emerald glow top-left & sapphire glow bottom-right
    let emGlowColors = [
        CGColor(colorSpace: cs, components: [0.09, 0.72, 0.54, 0.22])!,
        CGColor(colorSpace: cs, components: [0.09, 0.72, 0.54, 0.0])!,
    ] as CFArray
    let emGlow = CGGradient(colorsSpace: cs, colors: emGlowColors, locations: [0.0, 1.0])!
    cg.drawRadialGradient(
        emGlow,
        startCenter: CGPoint(x: 340, y: 690),
        startRadius: 10,
        endCenter: CGPoint(x: 340, y: 690),
        endRadius: 360,
        options: []
    )

    let blGlowColors = [
        CGColor(colorSpace: cs, components: [0.22, 0.48, 0.96, 0.24])!,
        CGColor(colorSpace: cs, components: [0.22, 0.48, 0.96, 0.0])!,
    ] as CFArray
    let blGlow = CGGradient(colorsSpace: cs, colors: blGlowColors, locations: [0.0, 1.0])!
    cg.drawRadialGradient(
        blGlow,
        startCenter: CGPoint(x: 685, y: 335),
        startRadius: 10,
        endCenter: CGPoint(x: 685, y: 335),
        endRadius: 380,
        options: []
    )

    // 3. Sculpted opposing sync arcs + arrowheads (Emerald Pull + Sapphire Push)
    let center = CGPoint(x: 512, y: 512)
    let radius: CGFloat = 216.0
    let strokeW: CGFloat = 72.0

    func drawSyncArc(
        startDeg: CGFloat,
        endDeg: CGFloat,
        tipDeg: CGFloat,
        colorA: [CGFloat],
        colorB: [CGFloat],
        gradStart: CGPoint,
        gradEnd: CGPoint
    ) {
        let startRad = startDeg * .pi / 180.0
        let endRad = endDeg * .pi / 180.0

        // Arc path
        let arcPath = CGMutablePath()
        arcPath.addArc(center: center, radius: radius, startAngle: startRad, endAngle: endRad, clockwise: true)

        let strokedArc = arcPath.copy(
            strokingWithWidth: strokeW,
            lineCap: .round,
            lineJoin: .round,
            miterLimit: 10
        )

        // Rounded solid arrowhead using tangent arcs (no overlapping subpaths!)
        let tipRad = tipDeg * .pi / 180.0
        let baseCenter = CGPoint(
            x: center.x + radius * cos(tipRad),
            y: center.y + radius * sin(tipRad)
        )
        // Tangent vector for clockwise direction: (sin(theta), -cos(theta))
        let tx = sin(tipRad)
        let ty = -cos(tipRad)
        // Outward normal: (cos(theta), sin(theta))
        let nx = cos(tipRad)
        let ny = sin(tipRad)

        let tipLen: CGFloat = 92.0
        let wingHalf: CGFloat = 92.0
        let backShift: CGFloat = 34.0

        let pTip = CGPoint(x: baseCenter.x + tx * tipLen, y: baseCenter.y + ty * tipLen)
        let pOut = CGPoint(
            x: baseCenter.x - tx * backShift + nx * wingHalf,
            y: baseCenter.y - ty * backShift + ny * wingHalf
        )
        let pIn = CGPoint(
            x: baseCenter.x - tx * backShift - nx * wingHalf,
            y: baseCenter.y - ty * backShift - ny * wingHalf
        )

        let mid1 = CGPoint(x: (pTip.x + pOut.x) * 0.5, y: (pTip.y + pOut.y) * 0.5)
        let headPath = CGMutablePath()
        headPath.move(to: mid1)
        headPath.addArc(tangent1End: pOut, tangent2End: pIn, radius: 18.0)
        headPath.addArc(tangent1End: pIn, tangent2End: pTip, radius: 18.0)
        headPath.addArc(tangent1End: pTip, tangent2End: pOut, radius: 18.0)
        headPath.closeSubpath()

        // Render unified shape (arc + solid arrowhead) inside a transparency layer
        // so the gradient and drop shadow apply seamlessly with zero seam or cutout!
        cg.saveGState()
        cg.setShadow(
            offset: CGSize(width: 0, height: -14),
            blur: 26,
            color: CGColor(colorSpace: cs, components: [0, 0, 0, 0.45])
        )
        cg.beginTransparencyLayer(auxiliaryInfo: nil)

        // Draw solid mask (arc + arrowhead)
        cg.setFillColor(CGColor(colorSpace: cs, components: [1, 1, 1, 1])!)
        cg.addPath(strokedArc)
        cg.fillPath()
        cg.addPath(headPath)
        cg.fillPath()

        // Paint linear gradient strictly inside the alpha mask via SourceIn!
        cg.setBlendMode(.sourceIn)
        let grad = CGGradient(
            colorsSpace: cs,
            colors: [
                CGColor(colorSpace: cs, components: colorA)!,
                CGColor(colorSpace: cs, components: colorB)!,
            ] as CFArray,
            locations: [0.0, 1.0]
        )!
        cg.drawLinearGradient(grad, start: gradStart, end: gradEnd, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

        cg.endTransparencyLayer()
        cg.restoreGState()
    }

    // Upper-left to upper-right clockwise arc (Emerald — Pull)
    drawSyncArc(
        startDeg: 162,
        endDeg: 28,
        tipDeg: 24,
        colorA: [0.24, 0.89, 0.68, 1.0],
        colorB: [0.05, 0.62, 0.46, 1.0],
        gradStart: CGPoint(x: 300, y: 760),
        gradEnd: CGPoint(x: 740, y: 540)
    )

    // Lower-right to lower-left clockwise arc (Sapphire — Push)
    drawSyncArc(
        startDeg: -18,
        endDeg: -152,
        tipDeg: -156,
        colorA: [0.42, 0.67, 1.0, 1.0],
        colorB: [0.16, 0.38, 0.88, 1.0],
        gradStart: CGPoint(x: 724, y: 460),
        gradEnd: CGPoint(x: 284, y: 264)
    )

    // Subtle crisp inner glass rim on the squircle tile
    let rimBox = box.insetBy(dx: 2.0, dy: 2.0)
    let rimPath = NSBezierPath(roundedRect: rimBox, xRadius: cornerRadius - 2.0, yRadius: cornerRadius - 2.0)
    rimPath.lineWidth = 4.0
    NSColor(calibratedWhite: 1.0, alpha: 0.14).setStroke()
    rimPath.stroke()

    cg.restoreGState()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for (name, px) in specs {
    let rep = renderIcon(px: px)
    let png = rep.representation(using: .png, properties: [:])!
    try png.write(to: URL(fileURLWithPath: "\(outDir)/\(name)"))
}
print("Generated \(specs.count) iconset PNGs in \(outDir)")
