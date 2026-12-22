import Foundation
import DachsniffCore

struct UpdateBadge: Equatable {
    let symbol: String
    let title: String
    let help: String
}

extension UpdateService.State {
    /// 자동 확인만으로 탭 너비가 바뀌지 않게 새 버전을 찾은 뒤부터 표시한다.
    /// 문구는 Dachs 앱 공통 규격을 따른다. 다운로드 진행률은 알 수 없어 숫자 없이 적는다.
    var badge: UpdateBadge? {
        switch self {
        case .downloading(let version): return .update(version, title: "다운로드 중")
        case .verifying(let version): return .update(version, title: "검증 중")
        case .ready(let update): return .update(update.version, title: "\(update.version) 설치 준비됨")
        case .manual(let version): return .update(version, title: "새 버전 \(version)")
        default: return nil
        }
    }
}

private extension UpdateBadge {
    static func update(_ version: String, title: String) -> UpdateBadge {
        UpdateBadge(symbol: "arrow.down.circle", title: title, help: "Dachsniff \(version) · 눌러서 업데이트 화면 열기")
    }
}

extension UpdateService {
    var menuTitle: String {
        switch state {
        case .ready(let update): return "Dachsniff \(update.version) 설치…"
        case .checking: return "업데이트 확인 중…"
        case .downloading(let version): return "Dachsniff \(version) 다운로드 중…"
        case .verifying(let version): return "Dachsniff \(version) 검증 중…"
        case .failed: return "업데이트 다시 확인…"
        default: return UpdateEnvironment.currentVersion == nil ? "다운로드 페이지 열기…" : "업데이트 확인…"
        }
    }

    var buttonTitle: String {
        guard UpdateEnvironment.currentVersion != nil else { return "다운로드 페이지 열기" }
        if state.isWorking { return "진행 상황 보기…" }
        switch state {
        case .ready(let update): return "\(update.version) 설치…"
        case .failed: return "다시 시도"
        default: return "지금 확인"
        }
    }

    private var current: String {
        UpdateEnvironment.currentVersion.map { "현재 버전 \($0)" } ?? "개발용 실행 파일"
    }

    private var retry: String? {
        guard isAutomatic, problem == nil, schedule.lastFailure != nil else { return nil }
        let date = Date().addingTimeInterval(schedule.delay(now: Date()))
        return DateFormatter.localizedString(from: date, dateStyle: .none, timeStyle: .short) + " 자동 재시도"
    }

    func failureDetail(_ error: Error) -> String {
        let stage: String
        switch state {
        case .downloading(let version): stage = "버전 \(version) 다운로드 실패"
        case .verifying(let version): stage = "버전 \(version) 검증 실패"
        default: stage = "새 버전 확인 실패"
        }
        let reason: String
        switch (error as? URLError)?.code {
        case .notConnectedToInternet: reason = "인터넷에 연결되어 있지 않습니다."
        case .timedOut: reason = "서버 응답 시간이 초과되었습니다."
        default: reason = error.localizedDescription
        }
        return "\(stage)\n\(reason)"
    }

    /// 일반 설정의 상태 줄. 설치 가능 여부와 버전을 작은 창에서도 구분할 수 있게 한다.
    var statusText: String {
        switch state {
        case .idle:
            guard let date = schedule.lastCheck else { return current }
            return "\(current) · 마지막 확인 " + DateFormatter.localizedString(from: date, dateStyle: .short, timeStyle: .short)
        case .checking: return "\(current) · 새 버전 확인 중…"
        case .downloading(let version): return "\(current) · \(version) 다운로드 중…"
        case .verifying(let version): return "\(current) · \(version) 검증 중…"
        case .current: return "\(current) · 최신 버전"
        case .newerInstalled(let version): return "\(current) · 배포 버전 \(version)"
        case .requiresSystem(let version, let minimum): return "\(current) · \(version) 설치에 macOS \(minimum) 이상 필요"
        case .manual(let version): return "\(current) · 새 버전 \(version)"
        case .ready(let update): return "\(current) → \(update.version) · " + (isAutomatic ? "종료 시 설치" : "설치 준비 완료")
        case .failed(let reason):
            // 상세 문구의 마지막 줄이 실패 이유다(첫 줄은 단계). 자세한 내용은 업데이트 창에 있다.
            let cause = reason.split(separator: "\n").last.map(String.init) ?? "업데이트 실패"
            return [current, cause, retry].compactMap { $0 }.joined(separator: " · ")
        }
    }

    var panelTitle: String {
        switch state {
        case .idle, .checking: return "업데이트 확인 중"
        case .downloading(let version): return "Dachsniff \(version) 다운로드 중"
        case .verifying(let version): return "Dachsniff \(version) 검증 중"
        case .current: return "최신 버전입니다"
        case .newerInstalled: return "설치된 버전이 더 높습니다"
        case .requiresSystem: return "macOS 업데이트가 필요합니다"
        case .manual(let version): return "Dachsniff \(version) 다운로드 가능"
        case .ready(let update): return "Dachsniff \(update.version) 설치 준비 완료"
        case .failed: return "업데이트하지 못했습니다"
        }
    }

    var panelDetail: String {
        switch state {
        case .idle, .checking: return current
        case .downloading: return "\(current) · 창을 닫아도 다운로드가 계속됩니다."
        case .verifying: return "\(current) · 파일이 원본과 일치하는지 확인하고 앱 서명을 검사합니다."
        case .current(let version), .newerInstalled(let version): return "\(current) · 최신 배포 버전 \(version)"
        case .requiresSystem(let version, let minimum):
            return "\(current) · 최신 배포 버전 \(version)\n이 Mac은 macOS \(UpdateEnvironment.systemVersion)입니다. 새 버전을 설치하려면 macOS \(minimum) 이상이 필요합니다."
        case .manual: return [statusText, problem].compactMap { $0 }.joined(separator: "\n")
        case .ready(let update):
            let later = isAutomatic ? "지금 설치하지 않으면 앱을 종료할 때 자동으로 설치합니다." : "자동 설치가 꺼져 있습니다. 나중에 앱 메뉴에서 설치할 수 있습니다."
            return "\(current) → \(update.version)\n설치 후 앱을 다시 열고 창과 탭을 복원합니다.\n\(later)"
        case .failed(let reason):
            return [current, reason, retry].compactMap { $0 }.joined(separator: "\n")
        }
    }
}
