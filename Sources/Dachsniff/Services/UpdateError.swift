import Foundation

enum UpdateError: LocalizedError, Equatable {
    case badResponse(Int)
    case malformedManifest
    case checksumMismatch
    case unpackFailed
    case badSignature(OSStatus)
    case wrongVersion

    var errorDescription: String? {
        switch self {
        case .badResponse(let code): return "업데이트 서버가 오류를 돌려주었습니다(\(code))."
        case .malformedManifest: return "업데이트 정보를 읽을 수 없습니다."
        case .checksumMismatch: return "내려받은 파일이 온전하지 않습니다. 나중에 다시 시도하세요."
        case .unpackFailed: return "내려받은 파일의 압축을 풀지 못했습니다."
        case .badSignature(let status): return "내려받은 앱의 서명이 올바르지 않아 설치하지 않았습니다(\(status))."
        case .wrongVersion: return "내려받은 앱의 버전이 업데이트 정보와 다릅니다."
        }
    }
}
