import Foundation

/// 실제 볼륨 점검용 디스크 이미지. `DACHSNIFF_REALVOLUME=1`일 때만 만든다.
/// 임시 폴더에 만들어 `hdiutil attach -nobrowse`로 붙이고(Finder에 보이지 않는다), 끝나면(실패해도) 강제로 떼고 지운다.
final class RealVolumeImage {
    static let enabled = ProcessInfo.processInfo.environment["DACHSNIFF_REALVOLUME"] == "1"

    let mount: String
    private let directory: URL

    /// - Parameter fileSystem: `hdiutil create -fs`에 넘기는 이름(APFS, ExFAT, "MS-DOS FAT32" 등).
    init(size: String, fileSystem: String = "APFS") throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("dachsniff-realvolume-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // FAT32의 볼륨 이름은 11자까지다.
        let name = "FPV\(UUID().uuidString.prefix(6))"
        let image = directory.appendingPathComponent("volume.dmg").path
        do {
            let created = try Self.hdiutil(["create", "-size", size, "-fs", fileSystem, "-volname", name, image])
            guard created.status == 0 else { throw Failure.failed("create: \(created.output)") }
            let attached = try Self.hdiutil(["attach", "-nobrowse", "-plist", image])
            guard attached.status == 0,
                  let plist = try PropertyListSerialization.propertyList(from: Data(attached.output.utf8), format: nil) as? [String: Any],
                  let entities = plist["system-entities"] as? [[String: Any]],
                  let mount = entities.compactMap({ $0["mount-point"] as? String }).first else {
                throw Failure.failed("attach: \(attached.output)")
            }
            self.mount = mount
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
        Self.log("mounted \(mount) (\(fileSystem))")
    }

    deinit {
        if FileManager.default.fileExists(atPath: mount) { _ = try? Self.hdiutil(["detach", "-force", mount]) }
        try? FileManager.default.removeItem(at: directory)
    }

    /// 강제 없이 뗀다.
    func detach() throws -> (status: Int32, output: String) {
        try Self.hdiutil(["detach", mount])
    }

    static func log(_ line: String) {
        print("[realvolume] " + line)
    }

    private enum Failure: Error {
        case failed(String)
    }

    private static func hdiutil(_ arguments: [String]) throws -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        log("hdiutil \(arguments.joined(separator: " ")) → \(process.terminationStatus)")
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}
