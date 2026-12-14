import Foundation
import DachsniffCore

/// 업데이트 정보와 새 버전을 내려받는다.
///
/// GitHub의 최신 릴리스에 붙은 `latest.json`을 본다(초안과 사전 릴리스는 잡히지 않는다).
/// 내려받은 파일은 `URLSession`이 만들어 격리(quarantine) 표시가 없으므로 Gatekeeper가 "인터넷에서 받은 앱"을 묻지 않는다.
struct UpdateClient {
    static let releaseFeed = URL(string: "https://github.com/bananapanya/dachsniff/releases/latest/download/latest.json")!
    static let downloadPage = URL(string: "https://github.com/bananapanya/dachsniff/releases/latest")!

    let feed: URL

    /// `latest.json`. 파일 주소는 개발용 확인(`UpdateScenario`)에서만 받는다.
    func fetchManifest() async throws -> UpdateManifest {
        var request = URLRequest(url: feed, timeoutInterval: 15)
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        let (data, response) = try await Self.session.data(for: request)
        try Self.check(response)
        do {
            return try UpdateManifest.decode(data, allowsFileURL: feed.isFileURL)
        } catch {
            throw UpdateError.malformedManifest
        }
    }

    /// zip을 `destination`에 내려받는다. 있던 파일은 덮어쓴다.
    func download(_ manifest: UpdateManifest, to destination: URL) async throws {
        let (file, response) = try await Self.session.download(from: manifest.url)
        try Self.check(response)
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: file, to: destination)
    }

    private static func check(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard http.statusCode == 200 else { throw UpdateError.badResponse(http.statusCode) }
    }

    /// 쿠키·캐시를 남기지 않는다.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 5 * 60
        return URLSession(configuration: configuration)
    }()
}
