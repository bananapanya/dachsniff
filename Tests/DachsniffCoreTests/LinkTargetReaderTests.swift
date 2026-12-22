import Testing
import Foundation
@testable import DachsniffCore

@Suite final class LinkTargetReaderTests {
    private let root: URL

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("dachsniff-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("서버/폴더"), withIntermediateDirectories: true)
        try Data().write(to: root.appendingPathComponent("서버/파일"))
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    private func link(_ name: String, to target: String) throws -> URL {
        let link = root.appendingPathComponent(name)
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: target)
        return link
    }

    @Test func followsAbsoluteAndRelativeLinks() throws {
        var reader = LinkTargetReader()
        #expect(reader.leadsToFolder(try link("상대", to: "서버/폴더")))
        #expect(reader.leadsToFolder(try link("절대", to: root.path + "/서버/폴더")))
        #expect(!reader.leadsToFolder(try link("파일 링크", to: "서버/파일")))
        #expect(!reader.leadsToFolder(try link("끊긴 링크", to: "없는 곳")))
        #expect(!reader.leadsToFolder(try link("없는 볼륨", to: "/Volumes/없는 볼륨 \(UUID().uuidString)/폴더")))
    }

    /// 답하지 않는 서버를 가리키는 링크는 한 번만 잠깐 기다린다. 다른 곳을 가리키는 링크는 그대로 확인한다.
    @Test func deadServerDoesNotHoldTheListing() throws {
        let server = DispatchSemaphore(value: 0)
        defer { (0..<3).forEach { _ in server.signal() } }
        let answers = BackgroundValueCache<String, Bool> { _ in server.wait(); return true }
        let mounts = MountTable(volumes: [.init(path: "/", isLocal: true), .init(path: root.path + "/서버", isLocal: false)])
        var reader = LinkTargetReader(answers: answers, waitLimit: 0.2, mounts: mounts)
        let links = try (0..<3).map { try link("링크 \($0)", to: "서버/폴더") }

        let started = Date()
        #expect(links.allSatisfy { !reader.leadsToFolder($0) })
        #expect(Date().timeIntervalSince(started) < 0.5)
        #expect(reader.leadsToFolder(try link("로컬", to: root.path)))
    }

    /// 주소를 만들면서 대상이 폴더인지 디스크에 물으면(끝에 “/”가 붙는다) 답하지 않는 서버에서 멈춘다.
    @Test func readsTheDestinationWithoutTouchingIt() throws {
        let relative = try #require(LinkTargetReader.destination(of: try link("상대", to: "../\(root.lastPathComponent)/서버/폴더")))
        #expect(relative.path == root.path + "/서버/폴더" && !relative.hasDirectoryPath)
        let absolute = try #require(LinkTargetReader.destination(of: try link("절대", to: root.path + "/서버/폴더")))
        #expect(absolute.path == root.path + "/서버/폴더" && !absolute.hasDirectoryPath)
        #expect(LinkTargetReader.destination(of: root.appendingPathComponent("서버")) == nil)
    }

    @Test func networkFolderThatAnswersIsAFolder() throws {
        let mounts = MountTable(volumes: [.init(path: "/", isLocal: true), .init(path: root.path + "/서버", isLocal: false)])
        var reader = LinkTargetReader(waitLimit: 5, mounts: mounts)
        #expect(reader.leadsToFolder(try link("폴더 링크", to: "서버/폴더")))
        #expect(!reader.leadsToFolder(try link("파일 링크", to: "서버/파일")))
    }
}
