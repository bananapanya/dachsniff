import AppKit
import DachsniffCore

/// 볼륨 꺼내기(마운트 해제). 사이드바의 꺼내기 버튼과 컨텍스트 메뉴가 쓴다.
///
/// - 로컬 볼륨은 같은 디스크의 다른 파티션까지 함께 해제하고 디스크를 꺼낸다(Finder와 같다). 네트워크 볼륨은 해제만 한다.
/// - 시스템이 자체 대화상자를 띄우지 않게 하고(`withoutUI`), 사용 중이면 한국어 설명을 `VolumeEjectError`로 돌려준다.
/// - 사용자가 직접 요청했을 때만 부른다. 이 클래스는 아무것도 확인받지 않는다.
struct VolumeEjector {
    /// `url`이 꺼낼 수 있는 볼륨의 루트인지. 메뉴의 "꺼내기" 활성화 판단에 쓴다.
    /// 네트워크 볼륨이 느리면 오래 걸릴 수 있으니 메인 스레드 밖에서 부르는 편이 낫다(사이드바 항목은 `VolumeInfo.isEjectable`로도 판단한다).
    static func canEject(_ url: URL) -> Bool {
        VolumeEjectPolicy.isEjectableVolumeRoot(url)
    }

    /// 볼륨을 꺼낸다. `completion`은 항상 메인 스레드에서 한 번 불린다.
    /// 꺼낼 수 없는 볼륨이면 아무것도 하지 않고 `notEjectable` 오류를 돌려준다.
    func eject(_ url: URL, completion: @escaping (Result<Void, VolumeEjectError>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let values = try? url.resourceValues(forKeys: [.volumeLocalizedNameKey, .volumeNameKey, .volumeIsLocalKey])
            let name = values?.volumeLocalizedName ?? values?.volumeName ?? url.lastPathComponent
            guard VolumeEjectPolicy.isEjectableVolumeRoot(url) else {
                let isGone = Self.isGone(url)
                DispatchQueue.main.async { completion(isGone ? .success(()) : .failure(.notEjectable(volumeName: name))) }
                return
            }

            var options: FileManager.UnmountOptions = [.withoutUI]
            if values?.volumeIsLocal ?? true { options.insert(.allPartitionsAndEjectDisk) }
            FileManager.default.unmountVolume(at: url, options: options) { error in
                let isGone = error != nil && Self.isGone(url)
                DispatchQueue.main.async {
                    guard let error, !isGone else { return completion(.success(())) }
                    let failure = VolumeEjectError(error: error, volumeName: name) { pid in
                        NSRunningApplication(processIdentifier: pid)?.localizedName
                    }
                    completion(.failure(failure))
                }
            }
        }
    }

    /// 같은 디스크의 다른 파티션을 꺼낼 때 함께 꺼내져 마운트 지점이 없어졌는지.
    private static func isGone(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) != 0 && errno == ENOENT
    }
}
