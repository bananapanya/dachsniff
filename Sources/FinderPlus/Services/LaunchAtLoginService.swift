import Foundation
import ServiceManagement

enum LaunchAtLoginStatus: Equatable {
    case disabled
    case enabled
    /// 등록은 됐지만 사용자가 시스템 설정 > 일반 > 로그인 항목에서 허용해야 한다.
    case requiresApproval
    /// 시스템이 이 앱을 로그인 항목으로 찾지 못한다(.app 번들로 실행하지 않았거나 이동·삭제됨).
    case unavailable
}

/// 로그인 시 실행. `SMAppService.mainApp`(macOS 13+)을 쓴다.
///
/// 앱이 서명된 `.app` 번들이고 바뀌지 않는 위치(보통 /Applications)에 있어야 한다.
/// SwiftPM 실행 파일을 직접 실행하거나 빌드 폴더에서 실행하면 `unavailable`이 되고, 앱을 옮기면 등록이 끊긴다.
/// 이 저장소의 임시(ad-hoc) 서명으로 등록이 되는지는 확인하지 못했다. 배포용 서명(Developer ID)을 권장한다.
/// 상태를 읽는 것은 부작용이 없다. `enable`/`disable`만 시스템 설정을 바꾼다.
struct LaunchAtLoginService {
    private var service: SMAppService { .mainApp }

    var status: LaunchAtLoginStatus {
        switch service.status {
        case .notRegistered: return .disabled
        case .enabled: return .enabled
        case .requiresApproval: return .requiresApproval
        case .notFound: return .unavailable
        @unknown default: return .unavailable
        }
    }

    /// 로그인 항목으로 쓸 수 없는 환경이면 이유(한국어). 쓸 수 있어 보이면 nil.
    var environmentProblem: String? {
        let url = Bundle.main.bundleURL
        if url.pathExtension != "app" {
            return "앱 번들(FinderPlus.app)로 실행해야 합니다. 지금은 개발용 실행 파일입니다."
        }
        if url.path.contains("/AppTranslocation/") {
            return "다운로드 폴더 등에서 격리된 채 실행 중입니다. 응용 프로그램 폴더로 옮긴 뒤 다시 실행하세요."
        }
        let applications = ["/Applications/", NSHomeDirectory() + "/Applications/"]
        if !applications.contains(where: { url.path.hasPrefix($0) }) {
            return "응용 프로그램 폴더 밖에 있습니다. 앱을 옮기면 로그인 항목이 끊어질 수 있습니다."
        }
        return nil
    }

    /// 로그인 시 실행을 켠다. 이미 켜져 있으면 아무 일도 하지 않는다.
    func enable() throws {
        do {
            try service.register()
        } catch {
            if Self.code(of: error) == kSMErrorAlreadyRegistered { return }
            throw LaunchAtLoginError(underlying: error)
        }
    }

    /// 끈다. 등록되어 있지 않으면 아무 일도 하지 않는다.
    func disable() throws {
        do {
            try service.unregister()
        } catch {
            if Self.code(of: error) == kSMErrorJobNotFound { return }
            throw LaunchAtLoginError(underlying: error)
        }
    }

    /// 시스템 설정의 로그인 항목 화면을 연다(승인이 필요할 때).
    func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    private static func code(of error: Error) -> Int { (error as NSError).code }
}

struct LaunchAtLoginError: LocalizedError {
    let underlying: Error

    var errorDescription: String? {
        switch (underlying as NSError).code {
        case kSMErrorLaunchDeniedByUser:
            return "로그인 항목이 허용되지 않았습니다. 시스템 설정 > 일반 > 로그인 항목에서 FinderPlus를 허용하세요."
        case kSMErrorInvalidSignature:
            return "앱 서명이 올바르지 않아 로그인 항목으로 등록할 수 없습니다. 서명된 앱 번들로 실행하세요."
        case kSMErrorJobNotFound, kSMErrorToolNotValid, kSMErrorJobPlistNotFound:
            return "시스템이 앱을 찾지 못했습니다. FinderPlus.app을 응용 프로그램 폴더에 두고 다시 실행하세요."
        default:
            return "로그인 시 실행을 바꾸지 못했습니다: \(underlying.localizedDescription)"
        }
    }
}
