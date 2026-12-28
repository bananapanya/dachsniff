import AppKit
import DachsniffCore

/// 서버 연결의 결과.
enum ServerConnectionResult: Equatable {
    /// 볼륨이 마운트됐다(이미 마운트돼 있던 경우 포함). 탐색 화면이 이 URL로 이동하면 된다.
    case mounted(URL)
    /// 마운트 없이 앱만 열었다(`vnc://`는 화면 공유 앱을 연다).
    case launched
    case failed(String)
}

/// 시스템에 서버 주소를 열게 하고, 볼륨이 마운트되면 그 URL을 알려 준다.
///
/// 마운트와 로그인 창은 시스템(Finder)이 맡는다. 이 클래스는 `NSWorkspace.open`으로 요청을 넘기고
/// `didMountNotification`을 기다린다. 알림에는 요청과의 연결 정보가 없어서, 새 네트워크 볼륨의
/// 재마운트 주소(`ServerMountMatcher`)가 요청한 서버·공유와 맞는지로 가린다.
/// 한 번에 하나의 연결만 기다린다. 새 `connect`는 이전 대기를 취소한다.
@MainActor
final class ServerConnector {
    /// 시스템과 닿는 부분. 확인용으로 바꿀 수 있다.
    struct Environment {
        /// 이 macOS가 연결할 수 있는 프로토콜인지.
        var isSupported: (ServerAddress.Scheme) -> Bool = { $0.isSupportedBySystem }
        /// 주소를 열 앱이 있는지.
        var canOpen: (URL) -> Bool
        /// 주소를 연다. 실패하면 오류를 넘긴다(마운트 완료와는 별개).
        var open: (URL, @escaping (Error?) -> Void) -> Void
        var notificationCenter: NotificationCenter
        var mountedVolumes: () -> [URL]
        /// 볼륨의 재마운트 주소.
        var remountURL: (URL) -> URL?
        var isNetworkVolume: (URL) -> Bool

        static let live = Environment(
            canOpen: { NSWorkspace.shared.urlForApplication(toOpen: $0) != nil },
            open: { url, done in
                NSWorkspace.shared.open(url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
                    DispatchQueue.main.async { done(error) }
                }
            },
            notificationCenter: NSWorkspace.shared.notificationCenter,
            mountedVolumes: {
                FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes]) ?? []
            },
            remountURL: { try? $0.resourceValues(forKeys: [.volumeURLForRemountingKey]).volumeURLForRemounting },
            isNetworkVolume: { (try? $0.resourceValues(forKeys: [.volumeIsLocalKey]).volumeIsLocal) == false }
        )
    }

    private let environment: Environment
    private let timeout: TimeInterval
    private var mountObserver: NSObjectProtocol?
    private var timer: Timer?
    private var completion: ((ServerConnectionResult) -> Void)?
    /// 이미 마운트됐는지 백그라운드에서 훑는 중인 요청. 취소되거나 결과가 오면 nil.
    private var pendingMountCheck: UUID?
    /// 마운트된 볼륨 훑기가 이보다 오래 걸리면(응답 없는 볼륨) 기다리지 않고 연결을 진행한다.
    private static let mountCheckLimit: TimeInterval = 3

    var isConnecting: Bool { completion != nil }

    /// - Parameter timeout: 마운트 알림을 기다리는 시간(초). 로그인 창에서 사용자가 입력하는 시간도 포함하므로 넉넉히 준다.
    init(timeout: TimeInterval = 90, environment: Environment = .live) {
        self.timeout = timeout
        self.environment = environment
    }

    /// `completion`은 메인 스레드에서 정확히 한 번 불린다(`cancel()`로 끝낸 경우는 불리지 않는다).
    func connect(to address: ServerAddress, completion: @escaping (ServerConnectionResult) -> Void) {
        cancel()
        let url = address.url
        guard environment.isSupported(address.scheme) else {
            return completion(.failed("macOS 27부터는 AFP 서버에 연결할 수 없습니다. 서버에서 SMB 공유를 켠 뒤 smb://\(address.host)로 연결하세요."))
        }
        guard environment.canOpen(url) else {
            return completion(.failed("\(address.scheme.rawValue)://를 열 수 있는 응용 프로그램이 없습니다."))
        }

        guard address.scheme.mountsVolume else {
            environment.open(url) { error in
                completion(error.map { .failed(Self.openFailureMessage($0)) } ?? .launched)
            }
            return
        }

        // 같은 공유가 이미 마운트돼 있으면 새 마운트 알림이 오지 않는다. 볼륨마다 속성을 읽어야 해서
        // 응답 없는 네트워크 볼륨이 있으면 멈춘다. 그래서 백그라운드에서 훑고, 오래 걸리면 훑기를 기다리지 않는다.
        self.completion = completion
        let check = UUID()
        pendingMountCheck = check
        let environment = environment
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let existing = environment.mountedVolumes().first(where: {
                ServerMountMatcher.isAlreadyMounted(address, remountURL: environment.remountURL($0))
            })
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.didCheckMounted(existing, check: check, address: address) }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.mountCheckLimit) { [weak self] in
            MainActor.assumeIsolated { self?.didCheckMounted(nil, check: check, address: address) }
        }
    }

    /// 이미 마운트된 볼륨이 있으면 끝내고, 없으면 마운트 알림을 기다리며 주소를 연다. 먼저 온 결과(훑기 또는 시간 초과)만 쓴다.
    private func didCheckMounted(_ existing: URL?, check: UUID, address: ServerAddress) {
        guard pendingMountCheck == check else { return }
        pendingMountCheck = nil
        if let existing { return finish(.mounted(existing)) }
        let url = address.url
        // 알림을 먼저 구독한 뒤 연다. 마운트가 순식간에 끝나도 놓치지 않는다.
        mountObserver = environment.notificationCenter.addObserver(
            forName: NSWorkspace.didMountNotification, object: nil, queue: .main
        ) { [weak self] note in
            MainActor.assumeIsolated { self?.handleMount(note, for: address) }
        }
        timer = Timer.scheduledTimer(withTimeInterval: timeout, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.finish(.failed("\(Int((self?.timeout ?? 0).rounded(.up)))초 안에 ‘\(address.host)’ 서버에 연결하지 못했습니다. 서버 주소와 네트워크 연결, 계정 정보를 확인하세요."))
            }
        }
        environment.open(url) { [weak self] error in
            guard let error else { return }
            self?.finish(.failed(Self.openFailureMessage(error)))
        }
    }

    /// 기다림을 그만둔다. 이미 시작된 마운트는 되돌리지 않는다. 결과 콜백은 부르지 않는다.
    func cancel() {
        completion = nil
        pendingMountCheck = nil
        timer?.invalidate()
        timer = nil
        if let mountObserver { environment.notificationCenter.removeObserver(mountObserver) }
        mountObserver = nil
    }

    // MARK: - 내부

    private func handleMount(_ note: Notification, for address: ServerAddress) {
        guard let volume = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL,
              environment.isNetworkVolume(volume),
              ServerMountMatcher.matches(address, remountURL: environment.remountURL(volume)) else { return }
        finish(.mounted(volume))
    }

    private func finish(_ result: ServerConnectionResult) {
        guard let completion else { return }
        cancel()
        completion(result)
    }

    private static func openFailureMessage(_ error: Error) -> String {
        "서버 주소를 열 수 없습니다. \(error.localizedDescription)"
    }
}
