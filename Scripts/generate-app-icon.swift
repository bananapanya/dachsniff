#!/usr/bin/env swift
// 앱 아이콘(Resources/Dachsniff.icns)을 원본 그림(design/dachsniff/dachsniff-paw.png)에서 만든다.
// 사용(저장소 루트에서): swift Scripts/generate-app-icon.swift [결과.icns]
//
// - 그림을 macOS 아이콘 규격(1024 캔버스 가운데 824 크기의 둥근 사각형)에 맞춘다. 규격과 어긋나면
//   macOS가 그림을 줄여 회색 판 위에 얹어서 Dock과 Finder에서 작아 보인다.
// - 16·32픽셀 그림은 넣지 않는다. 규격에 맞춰도 이 크기에는 회색 판이 붙는다. 없으면 macOS가 큰 그림을 줄여 쓴다.
import AppKit

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let source = root.appendingPathComponent("design/dachsniff/dachsniff-paw.png")
let output = CommandLine.arguments.count > 1
    ? URL(fileURLWithPath: CommandLine.arguments[1])
    : root.appendingPathComponent("Resources/Dachsniff.icns")

/// 규격: 1024 캔버스에서 둥근 사각형의 한 변과 모서리 반지름.
let gridSide: CGFloat = 824 / 1024
let gridRadius: CGFloat = 185.4 / 1024

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func canvas(_ width: Int, _ height: Int) -> CGContext {
    guard let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { fail("그림판을 만들지 못했습니다.") }
    context.interpolationQuality = .high
    return context
}

guard let artwork = (try? Data(contentsOf: source)).flatMap(NSBitmapImageRep.init(data:))?.cgImage else {
    fail("원본 그림을 읽지 못했습니다: \(source.path)")
}

/// 원본을 결과와 같은 색 공간에 그린 것. 색은 여기서 읽어야 그려진 배경과 같다.
let sampled = canvas(artwork.width, artwork.height)
sampled.draw(artwork, in: CGRect(x: 0, y: 0, width: artwork.width, height: artwork.height))
let pixels = sampled.data!.bindMemory(to: UInt8.self, capacity: artwork.width * artwork.height * 4)

/// (x, y)의 색 성분(0~1). y는 위에서부터.
func component(_ x: Int, _ y: Int, _ index: Int) -> CGFloat {
    CGFloat(pixels[(y * artwork.width + x) * 4 + index]) / 255
}

func alpha(_ x: Int, _ y: Int) -> CGFloat { component(x, y, 3) }

/// 원본의 투명한 여백을 뺀 그림 영역(가운데 줄에서 잰다. 원본은 좌우·상하 대칭이다).
let middle = artwork.height / 2
guard let margin = (0..<artwork.width / 2).first(where: { alpha($0, middle) > 0.8 }) else {
    fail("원본 그림이 비어 있습니다.")
}
let artworkSide = CGFloat(artwork.width - margin * 2)

/// 원본의 둥근 모서리는 규격보다 더 둥글다. 비는 모서리를 바로 안쪽의 배경색으로 채운다.
func cornerColor(right: Bool, bottom: Bool) -> CGColor {
    for inset in margin..<artwork.width / 2 {
        let x = right ? artwork.width - 1 - inset : inset
        let y = bottom ? artwork.height - 1 - inset : inset
        if alpha(x, y) > 0.99 {
            // 가장자리의 밝은 테두리를 지나 조금 더 안쪽의 색을 쓴다.
            let step = 12
            let (px, py) = (right ? x - step : x + step, bottom ? y - step : y + step)
            return CGColor(srgbRed: component(px, py, 0), green: component(px, py, 1), blue: component(px, py, 2), alpha: 1)
        }
    }
    fail("모서리 색을 찾지 못했습니다.")
}

func render(_ pixels: Int) -> Data {
    let size = CGFloat(pixels)
    let side = (size * gridSide).rounded()
    let frame = CGRect(x: (size - side) / 2, y: (size - side) / 2, width: side, height: side)
    let context = canvas(pixels, pixels)
    context.addPath(CGPath(roundedRect: frame, cornerWidth: size * gridRadius, cornerHeight: size * gridRadius, transform: nil))
    context.clip()
    for (right, bottom) in [(false, false), (true, false), (false, true), (true, true)] {
        context.setFillColor(cornerColor(right: right, bottom: bottom))
        context.fill(CGRect(x: right ? frame.midX : frame.minX, y: bottom ? frame.minY : frame.midY,
                            width: side / 2, height: side / 2))
    }
    let drawn = side * CGFloat(artwork.width) / artworkSide
    context.draw(artwork, in: CGRect(x: (size - drawn) / 2, y: (size - drawn) / 2, width: drawn, height: drawn))
    guard let image = context.makeImage(),
          let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
        fail("그림을 저장하지 못했습니다.")
    }
    return png
}

let work = FileManager.default.temporaryDirectory.appendingPathComponent("dachsniff-icon-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: work) }
for (name, pixels) in [
    ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256), ("256x256", 256),
    ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024),
] {
    try render(pixels).write(to: work.appendingPathComponent("icon_\(name).png"))
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", work.path, "-o", output.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else { fail("iconutil이 실패했습니다.") }
print("만듦: \(output.path)")
