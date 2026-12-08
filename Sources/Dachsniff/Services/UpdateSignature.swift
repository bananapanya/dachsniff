import Foundation
import Security
import DachsniffCore

/// 앱이 우리가 배포한 것인지 코드 서명으로 가린다.
///
/// 조건은 macOS가 이 앱의 개인정보 보호 권한을 기억하는 조건과 같다(Developer ID, 번들 ID, 팀 ID).
/// 그래서 이 확인을 통과한 새 버전은 권한을 다시 묻지 않는다.
enum UpdateSignature {
    static let requirementText = """
    anchor apple generic and identifier "\(AppIdentity.bundleID)" \
    and certificate 1[field.1.2.840.113635.100.6.2.6] exists \
    and certificate leaf[field.1.2.840.113635.100.6.1.13] exists \
    and certificate leaf[subject.OU] = "\(AppIdentity.teamID)"
    """

    /// 번들 전체(안의 파일 포함)를 확인한다. 디스크를 읽으므로 백그라운드에서 부른다.
    static func verify(_ app: URL) throws {
        var code: SecStaticCode?
        var status = SecStaticCodeCreateWithPath(app as CFURL, [], &code)
        guard status == errSecSuccess, let code else { throw UpdateError.badSignature(status) }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        status = SecStaticCodeCheckValidity(code, flags, try requirement())
        guard status == errSecSuccess else { throw UpdateError.badSignature(status) }
    }

    /// 지금 도는 앱이 배포용으로 서명됐는지. 임시 서명(개발) 빌드는 자동으로 바꾸지 않는다.
    static let isRunningReleaseBuild: Bool = {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code, let requirement = try? requirement() else { return false }
        return SecCodeCheckValidity(code, [], requirement) == errSecSuccess
    }()

    private static func requirement() throws -> SecRequirement {
        var requirement: SecRequirement?
        let status = SecRequirementCreateWithString(requirementText as CFString, [], &requirement)
        guard status == errSecSuccess, let requirement else { throw UpdateError.badSignature(status) }
        return requirement
    }
}
