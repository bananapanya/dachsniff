import DiskArbitration
import Foundation

/// 다른 곳(Finder, 디스크 유틸리티, `diskutil`, `hdiutil`)에서 볼륨을 꺼낼 때 해제 직전에 알린다.
/// DiskArbitration의 해제 승인 콜백을 쓴다(샌드박스가 아닌 앱은 권한 없이 등록할 수 있다).
///
/// - `onUnmount`는 해제하려는 볼륨의 마운트 위치(끝 `/` 없이)로 `queue`에서 불린다. 돌아온 뒤에 해제를 승인한다.
///   그동안 해제가 기다리므로 짧게(1초 안팎) 끝낸다. 반대(dissent)는 하지 않는다.
/// - 꺼내기를 시스템 호출(`umount`)로 바로 하면 DiskArbitration을 거치지 않아 불리지 않는다.
/// - 해제가 다른 이유로 실패해도 따로 알리지 않는다.
public final class VolumeUnmountWatcher {
    /// 콜백이 가리키는 상자. 등록을 푼 뒤 큐를 비우고 놓으므로 늦게 온 콜백이 해제된 것을 만지지 않는다.
    private final class Context {
        let handler: (String) -> Void
        init(handler: @escaping (String) -> Void) { self.handler = handler }
    }

    private static let callback: DADiskUnmountApprovalCallback = { disk, context in
        guard let context else { return nil }
        let box = Unmanaged<Context>.fromOpaque(context).takeUnretainedValue()
        if let path = VolumeUnmountWatcher.volumePath(of: disk) { box.handler(path) }
        return nil
    }

    private let queue: DispatchQueue
    private let context: Context
    private var session: DASession?
    private var retainedContext: Unmanaged<Context>?

    public init(queue: DispatchQueue = DispatchQueue(label: "FinderPlus.VolumeUnmountWatcher", qos: .userInitiated),
                onUnmount: @escaping (String) -> Void) {
        self.queue = queue
        context = Context(handler: onUnmount)
    }

    deinit {
        stop()
    }

    /// 등록한다. 세션을 만들 수 없으면 false. 여러 번 불러도 한 번만 등록한다.
    @discardableResult
    public func start() -> Bool {
        guard session == nil else { return true }
        guard let session = DASessionCreate(kCFAllocatorDefault) else { return false }
        let retained = Unmanaged.passRetained(context)
        DARegisterDiskUnmountApprovalCallback(session, nil, Self.callback, retained.toOpaque())
        DASessionSetDispatchQueue(session, queue)
        self.session = session
        retainedContext = retained
        return true
    }

    /// 등록을 풀고, 실행 중인 콜백이 끝나기를 기다린다. `queue` 안에서 부르지 않는다.
    public func stop() {
        guard let session, let retainedContext else { return }
        DAUnregisterCallback(session, unsafeBitCast(Self.callback, to: UnsafeMutableRawPointer.self), retainedContext.toOpaque())
        DASessionSetDispatchQueue(session, nil)
        queue.sync {}
        retainedContext.release()
        self.session = nil
        self.retainedContext = nil
    }

    /// 디스크 설명의 마운트 위치. 볼륨이 없는 디스크(통째 디스크, 컨테이너)면 nil.
    static func volumePath(of disk: DADisk) -> String? {
        guard let description = DADiskCopyDescription(disk) as? [CFString: Any],
              let url = description[kDADiskDescriptionVolumePathKey] as? URL else { return nil }
        return CanonicalPath.trimmed(url.path)
    }
}
