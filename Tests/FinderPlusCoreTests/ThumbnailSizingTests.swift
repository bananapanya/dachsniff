import Testing
@testable import FinderPlusCore

@Suite struct ThumbnailSizingTests {
    @Test func bucketCoversTheNeededPixels() {
        #expect(ThumbnailSizing.bucket(forPoints: 16, scale: 1) == 32)
        #expect(ThumbnailSizing.bucket(forPoints: 64, scale: 2) == 128)
        #expect(ThumbnailSizing.bucket(forPoints: 65, scale: 2) == 256)
        #expect(ThumbnailSizing.bucket(forPoints: 512, scale: 2) == 1024)
        #expect(ThumbnailSizing.bucket(forPoints: 4000, scale: 2) == 2048)
    }

    @Test func invalidInputsFallBackToSmallestBucket() {
        #expect(ThumbnailSizing.bucket(forPoints: .nan, scale: 2) == 32)
        #expect(ThumbnailSizing.bucket(forPoints: 64, scale: 0) == 64)
    }

    @Test func fallbacksAreNearestFirstLargerBeforeSmaller() {
        #expect(ThumbnailSizing.fallbackBuckets(around: 128) == [256, 64, 512, 32, 1024, 2048])
        #expect(ThumbnailSizing.fallbackBuckets(around: 99).isEmpty)
    }
}
