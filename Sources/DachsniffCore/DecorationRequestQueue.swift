import Foundation

/// 장식(태그 점·iCloud 상태) 읽기 예약표. 화면이 그리려는 항목(보이는 항목)만 모아 `batchSize`개씩 읽게 한다.
///
/// - 같은 항목을 여러 번 요청해도 한 번만 읽는다(기다리는 중이거나 읽는 중이면 무시).
/// - 읽는 중에 무효가 된 항목(태그가 또 바뀜)은 그 읽기가 끝나면 다시 읽는다(옛 값이 남지 않게).
/// - 먼저 요청한 항목부터 읽는다. 스레드 안전하지 않다(부르는 쪽이 한 스레드에서 쓴다).
public struct DecorationRequestQueue<Key: Hashable> {
    public let batchSize: Int
    private var waiting: ArraySlice<Key> = []
    private var waitingSet: Set<Key> = []
    private var inFlight: Set<Key> = []
    private var invalidatedInFlight: Set<Key> = []

    public init(batchSize: Int = 64) {
        self.batchSize = max(1, batchSize)
    }

    public var isIdle: Bool { waiting.isEmpty && inFlight.isEmpty }
    public var waitingCount: Int { waiting.count }

    /// 화면에서 멀어져 캐시에서도 빠진 항목은 디스크를 읽기 전에 예약에서 뺀다.
    public mutating func retainWaiting(where keep: (Key) -> Bool) {
        waiting = ArraySlice(waiting.filter(keep))
        waitingSet = Set(waiting)
    }

    public func isPending(_ key: Key) -> Bool {
        waitingSet.contains(key) || inFlight.contains(key)
    }

    /// 아직 읽지 않은 항목을 예약한다. 이미 예약됐거나 읽는 중이면 그대로 둔다.
    public mutating func request(_ keys: [Key]) {
        for key in keys where !isPending(key) {
            waiting.append(key)
            waitingSet.insert(key)
        }
    }

    /// 값이 바뀌었으니 다시 읽어야 하는 항목. 읽는 중이면 끝난 뒤 다시 읽는다.
    public mutating func invalidate(_ keys: [Key]) {
        for key in keys {
            if inFlight.contains(key) {
                invalidatedInFlight.insert(key)
            } else if !waitingSet.contains(key) {
                waiting.append(key)
                waitingSet.insert(key)
            }
        }
    }

    /// 다음에 읽을 묶음. 꺼낸 항목은 읽는 중이 된다. 없으면 빈 배열.
    public mutating func nextBatch() -> [Key] {
        let batch = Array(waiting.prefix(batchSize))
        waiting.removeFirst(batch.count)
        // 묶음마다 남은 배열을 당기지 않는다. 긴 스크롤 중에는 지나간 앞부분도 주기적으로 놓는다.
        if waiting.isEmpty {
            waiting = []
        } else if waiting.startIndex >= max(batchSize, waiting.count) {
            waiting = ArraySlice(Array(waiting))
        }
        waitingSet.subtract(batch)
        inFlight.formUnion(batch)
        return batch
    }

    /// 묶음 읽기가 끝났다. 읽는 동안 무효가 된 항목은 다시 예약하고, 그 항목들을 돌려준다.
    @discardableResult
    public mutating func finish(_ keys: [Key]) -> [Key] {
        inFlight.subtract(keys)
        let again = keys.filter { invalidatedInFlight.contains($0) }
        invalidatedInFlight.subtract(keys)
        request(again)
        return again
    }

    /// 기다리는 예약을 모두 버린다(다른 폴더로 갔을 때). 읽는 중인 묶음은 끝나면 `finish`로 정리한다.
    public mutating func cancelWaiting() {
        waiting.removeAll()
        waitingSet.removeAll()
        invalidatedInFlight.removeAll()
    }
}
