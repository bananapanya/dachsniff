import Testing
@testable import DachsniffCore

@Suite struct LRUCacheTests {
    @Test func hotEntriesSurviveAndReplacingDoesNotDoubleCharge() {
        let cache = LRUCache<Int, String>(countLimit: 2, costLimit: 8)
        cache.insert("a", for: 1, cost: 2)
        cache.insert("b", for: 2, cost: 3)
        #expect(cache.value(for: 1) == "a")
        #expect(cache.peek(2) == "b")
        cache.insert("c", for: 3, cost: 4)
        #expect(cache.peek(2) == nil)
        #expect(cache.totalCost == 6)
        #expect(cache.insert("new", for: 1, cost: 3) == "a")
        #expect(cache.totalCost == 7)
        cache.insert("oversize", for: 4, cost: 9)
        #expect(cache.count == 2)
        #expect(cache.mostRecentKey == 1)
        cache.trim(toCount: 2, cost: 3)
        #expect(cache.keys == [1])
        cache.removeAll()
        #expect(cache.count == 0 && cache.totalCost == 0)
    }

    @Test func longScrollStaysBoundedAndReleasesObjects() {
        final class Token {}
        let cache = LRUCache<Int, Token>(countLimit: 1024)
        weak var first: Token?
        for key in 0..<100_000 {
            let token = Token()
            if key == 0 { first = token }
            cache.insert(token, for: key)
        }
        #expect(first == nil)
        #expect(cache.count == 1024)
        #expect(cache.peek(98_975) == nil)
        #expect(cache.peek(98_976) != nil)
        cache.trim(toCount: 128)
        #expect(cache.count == 128 && cache.totalCost == 128)
    }

    @Test func dropStaleRequestsKeepsInFlightAndAllowsRequestingAgain() {
        var queue = DecorationRequestQueue<Int>(batchSize: 2)
        queue.request([1, 2, 3, 4, 5])
        let first = queue.nextBatch()
        queue.retainWaiting { $0 == 5 }
        #expect(queue.isPending(1) && !queue.isPending(3))
        queue.finish(first)
        queue.request([3])
        #expect(queue.nextBatch() == [5, 3])
    }
}
