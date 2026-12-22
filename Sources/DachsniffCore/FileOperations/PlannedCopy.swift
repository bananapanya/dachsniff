import Foundation

/// 놓을 자리를 하나씩 정해 둔 복사. 폴더 비교에서 고른 항목은 저마다 다른 폴더로 간다.
public struct PlannedCopy: Equatable {
    public let source: URL
    /// 놓을 자리(이름 포함). 상위 폴더는 이미 있어야 한다.
    public let destination: URL
    /// 비교할 때 그 자리에 있던 항목. 지금도 그대로면 묻지 않고 대치하고, 달라졌으면 보통 충돌처럼 묻는다.
    /// 비어 있었으면 nil이고, 그 사이 무엇이 생겼으면 역시 묻는다.
    public let replacing: ItemSignature?

    public init(source: URL, destination: URL, replacing: ItemSignature? = nil) {
        self.source = source
        self.destination = destination
        self.replacing = replacing
    }
}
