import Foundation

/// 앱의 상태를 담은 JSON 파일 읽기.
enum StateFile {
    /// 파일이 없으면 nil. 있는데 해석할 수 없으면(깨졌거나 더 새로운 버전의 형식) 다음 저장이 덮어쓰기 전에
    /// `이름.bak`으로 사본을 남기고 nil.
    static func load<Value: Decodable>(_ type: Value.Type, from url: URL) -> Value? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        if let value = try? JSONDecoder().decode(type, from: data) { return value }
        if !data.isEmpty { try? data.write(to: url.appendingPathExtension("bak"), options: .atomic) }
        return nil
    }
}
