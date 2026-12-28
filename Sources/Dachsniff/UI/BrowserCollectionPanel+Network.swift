import AppKit
import DachsniffCore

extension BrowserCollectionPanel {
    func configureNetwork() {
        add("서버에 연결…", #selector(enterServer))
        let discovery = ShareDiscovery()
        self.discovery = discovery
        let volumes = (browser?.volumeProvider?() ?? []).filter { !$0.isLocal }
        let shares = volumes.map { Row(name: $0.name, detail: "연결됨 · " + $0.url.path, destination: .folder($0.url)) }
        let shared = URL(fileURLWithPath: "/Users/Shared", isDirectory: true)
        let local = Row(name: "공유 폴더", detail: "이 Mac · " + shared.path, destination: .folder(shared))
        discovery.onChange = { [weak self] servers, error in
            let rows = servers.map { Row(name: $0.name, detail: $0.address, destination: .server($0.address)) }
            guard let self else { return }
            let selected = self.rows.indices.contains(self.table.selectedRow) ? self.rows[self.table.selectedRow].detail : nil
            self.display(shares + rows + [local], message: error ?? "연결된 공유 폴더 \(shares.count)개  ·  검색된 서버 \(rows.count)개  ·  \(ShareDiscovery.protocolNames) 검색 중")
            if let selected, let index = self.rows.firstIndex(where: { $0.detail == selected }) {
                self.table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
            }
        }
        discovery.start()
    }

    @objc private func enterServer() {
        onClose = { NSApp.sendAction(#selector(AppDelegate.connectToServer(_:)), to: NSApp.delegate, from: nil) }
        closePanel()
    }
}

/// 목록이 열려 있는 동안만 Bonjour로 광고된 공유 서비스를 조회한다. 연결과 인증은 기존 창이 담당한다.
final class ShareDiscovery: NSObject, NetServiceBrowserDelegate, NetServiceDelegate {
    struct Server {
        let name: String
        let address: String
    }

    /// AFP를 연결할 수 없는 macOS(27 이상)에서는 AFP로만 공유하는 서버를 목록에 넣지 않는다.
    private static var findsAFP: Bool { ServerAddress.Scheme.afp.isSupportedBySystem }
    static var serviceTypes: [String] { ["_smb._tcp."] + (findsAFP ? ["_afpovertcp._tcp."] : []) }
    static var protocolNames: String { findsAFP ? "SMB 및 AFP" : "SMB" }

    var onChange: (([Server], String?) -> Void)?
    private var searches: [NetServiceBrowser] = []
    private var services: [NetService] = []
    private var error: String?

    func start() {
        publish()
        for type in Self.serviceTypes {
            let search = NetServiceBrowser()
            searches.append(search)
            search.delegate = self
            search.searchForServices(ofType: type, inDomain: "local.")
        }
    }

    func stop() {
        onChange = nil
        for search in searches { search.stop() }
        for service in services { service.stop() }
        services.removeAll()
        searches.removeAll()
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        services.append(service)
        service.delegate = self
        service.resolve(withTimeout: 6)
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
        services.removeAll { $0.name == service.name && $0.type == service.type && $0.domain == service.domain }
        if !moreComing { publish() }
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didNotSearch errorDict: [String: NSNumber]) {
        error = "서버 검색을 시작하지 못했습니다. 로컬 네트워크 권한을 확인하거나 주소를 직접 입력하세요."
        publish()
    }

    func netServiceDidResolveAddress(_ sender: NetService) { publish() }

    private func publish() {
        let found = services.compactMap { service -> Server? in
            guard let host = service.hostName, service.port > 0 else { return nil }
            var address = URLComponents()
            address.scheme = service.type.hasPrefix("_smb.") ? "smb" : "afp"
            address.host = host.hasSuffix(".") ? String(host.dropLast()) : host
            address.port = service.port
            guard let text = address.string, let parsed = try? ServerAddress(parsing: text) else { return nil }
            return Server(name: service.name, address: parsed.storableString)
        }
        onChange?(found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }, error)
    }
}
