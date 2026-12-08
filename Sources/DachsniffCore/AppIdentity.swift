/// 앱의 신원. macOS는 개인정보 보호 권한을 번들 ID와 팀 ID로 기억하므로, 배포한 뒤에는 둘 다 바꾸지 않는다
/// (바꾸면 모든 사용자가 권한을 다시 줘야 하고, 자동 업데이트가 새 버전을 다른 앱으로 보고 거절한다).
public enum AppIdentity {
    /// `Resources/Info.plist`의 `CFBundleIdentifier`와 같아야 한다(`Scripts/build-app.sh`가 확인한다).
    public static let bundleID = "com.bananapanya.dachsniff"
    /// 0.2.1까지 쓰던 번들 ID.
    public static let legacyBundleID = "local.dachsniff.Dachsniff"
    /// Developer ID 인증서의 팀 ID.
    public static let teamID = "G7SMGDV27G"
}
