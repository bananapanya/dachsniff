import Carbon.HIToolbox
import Foundation
import FinderPlusCore

/// 전역 단축키 하나. 만들면 등록되고, `unregister()`하거나 해제되면 등록이 풀린다.
///
/// Carbon `RegisterEventHotKey`를 쓴다. 손쉬운 사용 권한이 필요 없고 앱이 뒤에 있어도 받는다.
/// 같은 조합을 다른 앱이(같은 방식으로) 이미 등록했으면 `alreadyInUse`로 실패한다.
/// 시스템 단축키(⌘Space 등)와 겹칠 때의 동작은 보장하지 않는다. 시스템이 먼저 가져갈 수 있다.
/// 핸들러는 항상 메인 스레드에서 부른다. 여러 개를 동시에 등록할 수 있다.
final class GlobalHotKey {
    enum RegistrationError: LocalizedError {
        case invalidCombination
        case alreadyInUse(KeyCombination)
        case failed(OSStatus)

        var errorDescription: String? {
            switch self {
            case .invalidCombination:
                return "전역 단축키로 쓸 수 없는 조합입니다. ⌘, ⌥, ⌃ 중 하나를 함께 누르세요."
            case .alreadyInUse(let combination):
                return "\(combination.displayString)은(는) 다른 앱이나 시스템이 이미 쓰고 있습니다."
            case .failed(let status):
                return "단축키를 등록하지 못했습니다(오류 \(status))."
            }
        }
    }

    let combination: KeyCombination
    private let identifier: UInt32
    private var reference: EventHotKeyRef?

    /// 등록한다. 실패하면 던진다.
    init(_ combination: KeyCombination, handler: @escaping () -> Void) throws {
        guard combination.isValidGlobalHotKey else { throw RegistrationError.invalidCombination }
        try Dispatcher.installIfNeeded()
        self.combination = combination
        identifier = Dispatcher.nextIdentifier()
        var created: EventHotKeyRef?
        let status = RegisterEventHotKey(
            combination.keyCode, combination.modifiers.rawValue,
            EventHotKeyID(signature: Dispatcher.signature, id: identifier),
            GetApplicationEventTarget(), 0, &created)
        guard status == noErr, let created else {
            Dispatcher.removeHandlerIfIdle()
            throw status == OSStatus(eventHotKeyExistsErr) ? RegistrationError.alreadyInUse(combination) : RegistrationError.failed(status)
        }
        reference = created
        Dispatcher.handlers[identifier] = handler
    }

    var isRegistered: Bool { reference != nil }

    /// 등록을 푼다. 여러 번 불러도 된다.
    func unregister() {
        guard let reference else { return }
        UnregisterEventHotKey(reference)
        self.reference = nil
        Dispatcher.handlers[identifier] = nil
        Dispatcher.removeHandlerIfIdle()
    }

    deinit { unregister() }

    // MARK: - 이벤트 전달

    /// 앱 전체에서 쓰는 Carbon 이벤트 핸들러 하나. 등록된 단축키가 없으면 떼어 낸다.
    private enum Dispatcher {
        static let signature: OSType = 0x4650_484B  // 'FPHK'
        static var handlers: [UInt32: () -> Void] = [:]
        private static var counter: UInt32 = 0
        private static var handlerRef: EventHandlerRef?

        static func nextIdentifier() -> UInt32 {
            counter += 1
            return counter
        }

        static func installIfNeeded() throws {
            guard handlerRef == nil else { return }
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
                var id = EventHotKeyID()
                let result = GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                    nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
                guard result == noErr, id.signature == Dispatcher.signature else { return OSStatus(eventNotHandledErr) }
                // 앱 이벤트 대상은 메인 스레드에서 오지만, 계약을 지키기 위해 한 번 더 확인한다.
                if Thread.isMainThread {
                    Dispatcher.handlers[id.id]?()
                } else {
                    DispatchQueue.main.async { Dispatcher.handlers[id.id]?() }
                }
                return noErr
            }, 1, &spec, nil, &handlerRef)
            guard status == noErr else { throw RegistrationError.failed(status) }
        }

        static func removeHandlerIfIdle() {
            guard handlers.isEmpty, let ref = handlerRef else { return }
            RemoveEventHandler(ref)
            handlerRef = nil
        }
    }
}
