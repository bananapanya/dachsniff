import Foundation

/// 썸네일을 만들 픽셀 크기. 크기를 조절하는 동안 캐시가 쓸모없어지지 않도록 몇 단계로 묶는다.
public enum ThumbnailSizing {
    /// 썸네일 한 변의 픽셀 크기 단계.
    public static let pixelBuckets: [Int] = [32, 64, 128, 256, 512, 1024, 2048]

    /// `points` 크기를 `scale` 배율로 그릴 때 쓸 단계: 필요한 픽셀 이상인 가장 작은 단계(없으면 가장 큰 단계).
    public static func bucket(forPoints points: Double, scale: Double) -> Int {
        let needed = points.isFinite && scale.isFinite ? points * max(scale, 1) : 0
        return pixelBuckets.first { Double($0) >= needed } ?? pixelBuckets[pixelBuckets.count - 1]
    }

    /// 정확한 단계가 캐시에 없을 때 대신 보여 줄 단계를 가까운 것부터 늘어놓는다.
    /// 같은 거리면 큰 것 먼저(줄여 보이는 편이 덜 흐리다).
    public static func fallbackBuckets(around bucket: Int) -> [Int] {
        guard let index = pixelBuckets.firstIndex(of: bucket) else { return [] }
        var result: [Int] = []
        for distance in 1..<pixelBuckets.count {
            for candidate in [index + distance, index - distance] where pixelBuckets.indices.contains(candidate) {
                result.append(pixelBuckets[candidate])
            }
        }
        return result
    }
}
