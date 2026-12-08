// 설치 DMG 창의 배경을 그려 Resources/dmg/background.tiff(1x·2x)로 저장한다.
// 사용: swift Scripts/generate-dmg-background.swift
//
// 아이콘 자리와 창 크기는 Scripts/dmg-settings.py와 같아야 한다. 두 아이콘과 이름은 Finder가 그 위에 그린다.
import AppKit

let width: CGFloat = 660
let height: CGFloat = 400
let app = CGPoint(x: 170, y: 190)           // Finder 좌표(위에서부터)
let applications = CGPoint(x: 490, y: 190)

let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent()
let output = root.appendingPathComponent("Resources/dmg/background.tiff")

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}
// 크림 바탕에 앱 아이콘의 청록·산호색.
let paper = rgb(0xFFFCF5)
let canvas = rgb(0xF1E7D3)
let ink = rgb(0x163F47)
let muted = rgb(0x4F5960)
let action = rgb(0x1F5D68)
let accent = rgb(0xE8826B)

func text(_ string: String, size: CGFloat, weight: NSFont.Weight, color: NSColor, top: CGFloat) {
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color,
    ]
    let line = NSAttributedString(string: string, attributes: attributes)
    let bounds = line.size()
    line.draw(at: CGPoint(x: (width - bounds.width) / 2, y: height - top - bounds.height))
}

func paw(center: CGPoint, scale s: CGFloat, color: NSColor) {
    color.setFill()
    NSBezierPath(ovalIn: CGRect(x: center.x - 9 * s, y: center.y - 8 * s, width: 18 * s, height: 15 * s)).fill()
    for (dx, dy) in [(-11.0, 7.0), (-4.0, 13.0), (4.0, 13.0), (11.0, 7.0)] {
        NSBezierPath(ovalIn: CGRect(x: center.x + dx * s - 3.6 * s, y: center.y + dy * s - 4.2 * s,
                                    width: 7.2 * s, height: 8.4 * s)).fill()
    }
}

func draw() {
    // AppKit 좌표는 아래에서부터라 Finder 좌표의 y를 뒤집는다.
    let appY = height - app.y
    NSGradient(starting: paper, ending: canvas)!.draw(in: CGRect(x: 0, y: 0, width: width, height: height), angle: -90)

    for center in [app, applications] {
        paper.withAlphaComponent(0.85).setFill()
        NSBezierPath(ovalIn: CGRect(x: center.x - 84, y: height - center.y - 84, width: 168, height: 168)).fill()
    }

    let from = app.x + 78
    let to = applications.x - 78
    let arc = NSBezierPath()
    arc.move(to: CGPoint(x: from, y: appY))
    arc.curve(to: CGPoint(x: to - 6, y: appY),
              controlPoint1: CGPoint(x: from + (to - from) / 3, y: appY + 23),
              controlPoint2: CGPoint(x: from + 2 * (to - from) / 3, y: appY + 23))
    arc.lineWidth = 3
    arc.lineCapStyle = .round
    arc.setLineDash([0.1, 10], count: 2, phase: 0)
    action.setStroke()
    arc.stroke()

    let head = NSBezierPath()
    head.move(to: CGPoint(x: to - 18, y: appY + 11))
    head.line(to: CGPoint(x: to - 2, y: appY - 1))
    head.line(to: CGPoint(x: to - 19, y: appY - 10))
    head.lineWidth = 3.5
    head.lineCapStyle = .round
    head.lineJoinStyle = .round
    head.stroke()

    text("Dachsniff", size: 22, weight: .bold, color: ink, top: 40)
    text("Drag the app onto Applications to install", size: 13, weight: .regular, color: muted, top: 70)
    text("앱을 Applications 폴더로 끌어 놓으면 설치됩니다", size: 12, weight: .regular, color: muted, top: height - 62)
    accent.setFill()
    NSBezierPath(roundedRect: CGRect(x: width / 2 - 18, y: 27, width: 36, height: 3), xRadius: 1.5, yRadius: 1.5).fill()

    paw(center: CGPoint(x: width - 46, y: 40), scale: 1.25, color: action.withAlphaComponent(0.16))
    paw(center: CGPoint(x: width - 78, y: 66), scale: 0.9, color: action.withAlphaComponent(0.10))
}

func render(scale: Int, to url: URL) throws {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width) * scale, pixelsHigh: Int(height) * scale,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: width, height: height)  // 2x는 144 dpi로 기록된다.
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    draw()
    NSGraphicsContext.restoreGraphicsState()
    try rep.representation(using: .png, properties: [:])!.write(to: url)
}

let work = FileManager.default.temporaryDirectory.appendingPathComponent("dachsniff-dmg-\(getpid())")
try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: work) }
let one = work.appendingPathComponent("background.png")
let two = work.appendingPathComponent("background@2x.png")
try render(scale: 1, to: one)
try render(scale: 2, to: two)
try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
let tiffutil = Process()
tiffutil.executableURL = URL(fileURLWithPath: "/usr/bin/tiffutil")
tiffutil.arguments = ["-cathidpicheck", one.path, two.path, "-out", output.path]
try tiffutil.run()
tiffutil.waitUntilExit()
guard tiffutil.terminationStatus == 0 else { exit(1) }
print("만들었다: \(output.path)")
