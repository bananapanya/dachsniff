// 설치 DMG 창의 배경을 그려 Resources/dmg/background.tiff(1x·2x)로 저장한다.
// 사용: swift Scripts/generate-dmg-background.swift
//
// 배치는 DachsRun과 같다. 아이콘 자리와 창 크기는 Scripts/dmg-settings.py와 같아야 한다. 두 아이콘과 이름은 Finder가 그 위에 그린다.
import AppKit

let width: CGFloat = 660
let height: CGFloat = 400

let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent()
let output = root.appendingPathComponent("Resources/dmg/background.tiff")

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}
// 크림 바탕에 앱 아이콘의 청록색.
let canvas = rgb(0xF1E7D3)
let ink = rgb(0x163F47)
let action = rgb(0x1F5D68)

func text(_ string: String, y: CGFloat, size: CGFloat, weight: NSFont.Weight, color: NSColor) {
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color, .paragraphStyle: style,
    ]
    NSAttributedString(string: string, attributes: attributes).draw(in: CGRect(x: 0, y: y, width: width, height: 45))
}

func draw() {
    // AppKit 좌표는 아래에서부터, Finder 좌표는 위에서부터 잰다.
    NSGradient(starting: canvas, ending: .white)!.draw(in: CGRect(x: 0, y: 0, width: width, height: height), angle: 90)

    NSColor.white.withAlphaComponent(0.72).setFill()
    for x: CGFloat in [160, 500] {
        NSBezierPath(roundedRect: CGRect(x: x - 84, y: 94, width: 168, height: 183), xRadius: 26, yRadius: 26).fill()
    }

    let arrow = NSBezierPath()
    arrow.move(to: CGPoint(x: 281, y: 201))
    arrow.line(to: CGPoint(x: 379, y: 201))
    arrow.move(to: CGPoint(x: 360, y: 218))
    arrow.line(to: CGPoint(x: 379, y: 201))
    arrow.line(to: CGPoint(x: 360, y: 184))
    arrow.lineWidth = 5
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    action.setStroke()
    arrow.stroke()

    text("Dachsniff", y: 324, size: 30, weight: .bold, color: ink)
    text("앱을 오른쪽 응용 프로그램 폴더로 드래그하세요.", y: 277, size: 15, weight: .medium, color: ink)
    text("Drag Dachsniff into Applications", y: 16, size: 15, weight: .medium, color: action)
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
