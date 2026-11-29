// Draws the DuetPanel app icon and builds Resources/AppIcon.icns.
//
//   swift scripts/make-icon.swift            # writes Resources/AppIcon.icns (+ preview PNG)
//
// Design: two overlapping speech bubbles ("duet") on a cream rounded square. The dark
// bubble holds text lines, the clay one a voice waveform: text and voice. Original
// artwork; the warm palette is only a nod to Claude's colors.
import AppKit

let canvas: CGFloat = 1024

// Palette
let creamTop = NSColor(srgbRed: 0.965, green: 0.937, blue: 0.894, alpha: 1)    // #F6EFE4
let creamBottom = NSColor(srgbRed: 0.910, green: 0.863, blue: 0.796, alpha: 1) // #E8DCCB
let ink = NSColor(srgbRed: 0.165, green: 0.157, blue: 0.145, alpha: 1)         // #2A2825
let clay = NSColor(srgbRed: 0.851, green: 0.467, blue: 0.341, alpha: 1)        // #D97757
let paper = NSColor(srgbRed: 0.980, green: 0.965, blue: 0.937, alpha: 1)       // #FAF6EF

/// Speech bubble: rounded rect plus a short, chunky tail at the bottom-left or bottom-right.
func bubble(_ rect: NSRect, radius: CGFloat, tailRight: Bool) -> NSBezierPath {
    let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    // Tail drawn for the bottom-left corner, mirrored for the right.
    let pts: [(CGFloat, CGFloat)] = [(46, 96), (14, -64), (200, 2)]  // inner base, tip, bottom base
    let tail = NSBezierPath()
    // Mirroring flips the winding; reverse the points so the tail adds to the bubble
    // instead of cutting a hole where they overlap (nonzero fill rule).
    for (i, (dx, dy)) in (tailRight ? pts.reversed() : pts).enumerated() {
        let p = NSPoint(x: tailRight ? rect.maxX - dx : rect.minX + dx, y: rect.minY + dy)
        if i == 0 { tail.move(to: p) } else { tail.line(to: p) }
    }
    tail.close()
    tail.lineJoinStyle = .round
    path.append(tail)
    return path
}

/// Fill plus a same-colored stroke so the tail tip is rounded.
func fillRounded(_ path: NSBezierPath, _ color: NSColor) {
    color.setFill()
    color.setStroke()
    path.lineWidth = 16
    path.lineJoinStyle = .round
    path.fill()
    path.stroke()
}

func pill(_ rect: NSRect) -> NSBezierPath {
    let r = min(rect.width, rect.height) / 2
    return NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r)
}

func drawIcon() {
    // Body: macOS icon grid, 824pt square centered on the 1024 canvas.
    let body = NSRect(x: 100, y: 100, width: 824, height: 824)
    let bodyPath = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)

    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
    shadow.shadowBlurRadius = 28
    shadow.shadowOffset = NSSize(width: 0, height: -10)
    shadow.set()
    creamBottom.setFill()
    bodyPath.fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGradient(starting: creamTop, ending: creamBottom)!.draw(in: bodyPath, angle: -90)

    NSGraphicsContext.saveGraphicsState()
    bodyPath.addClip()

    // Back bubble (ink) with two text lines.
    let back = NSRect(x: 196, y: 476, width: 452, height: 318)
    fillRounded(bubble(back, radius: 118, tailRight: false), ink)
    paper.withAlphaComponent(0.92).setFill()
    pill(NSRect(x: 270, y: 688, width: 300, height: 38)).fill()
    pill(NSRect(x: 270, y: 618, width: 196, height: 38)).fill()

    // Front bubble (clay) with a cream outline that cuts it out of the back bubble.
    let front = NSRect(x: 376, y: 236, width: 452, height: 318)
    let frontPath = bubble(front, radius: 118, tailRight: true)
    creamTop.setStroke()
    frontPath.lineWidth = 44
    frontPath.lineJoinStyle = .round
    frontPath.stroke()
    fillRounded(frontPath, clay)

    // Voice waveform.
    let heights: [CGFloat] = [64, 138, 196, 118, 76]
    let barWidth: CGFloat = 36, gap: CGFloat = 28
    let totalWidth = CGFloat(heights.count) * barWidth + CGFloat(heights.count - 1) * gap
    var x = front.midX - totalWidth / 2
    paper.setFill()
    for h in heights {
        pill(NSRect(x: x, y: front.midY - h / 2, width: barWidth, height: h)).fill()
        x += barWidth + gap
    }
    NSGraphicsContext.restoreGraphicsState()
}

func render(size: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: canvas, height: canvas)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    drawIcon()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let resources = root.appendingPathComponent("Resources")
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)

for base in [16, 32, 128, 256, 512] {
    try render(size: base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try render(size: base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
try render(size: 1024).write(to: resources.appendingPathComponent("AppIcon-preview.png"))

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", resources.appendingPathComponent("AppIcon.icns").path]
try iconutil.run()
iconutil.waitUntilExit()
print(iconutil.terminationStatus == 0 ? "wrote Resources/AppIcon.icns and Resources/AppIcon-preview.png" : "iconutil failed")
