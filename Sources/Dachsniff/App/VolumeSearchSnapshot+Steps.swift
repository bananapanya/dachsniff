import AppKit
import DachsniffCore

// MARK: - search-volume 단계

extension VolumeSearchSnapshot {
    func makeSteps() -> [(title: String, action: (@escaping () -> Void) -> Void)] {
        [
            ("기본 색인(볼륨 없음)", { done in
                self.wait("색인 준비", until: { self.service.status.state == .ready }) {
                    self.search(until: { !$0.isEmpty }) {
                        self.logState("기본")
                        done()
                    }
                }
            }),
            ("가짜 볼륨 연결: 시동(/)·USB·NAS(네트워크)·백업(Time Machine)", { done in self.connect(done) }),
            ("USB 결과", { done in
                self.search(until: { _ in !self.hits(under: self.usb).isEmpty }) {
                    self.logState("USB 붙음")
                    DebugSnapshot.capture(self.quickSearch.window, name: "volume")
                    done()
                }
            }),
            ("네트워크 볼륨 색인 켜기 → 설정 창", { done in
                self.service.indexesNetworkVolumes = true
                self.waitForVolumes([self.usb, self.nas]) {
                    self.search(until: { _ in !self.hits(under: self.nas).isEmpty }) {
                        self.logState("네트워크 켬")
                        self.captureSettings(done)
                    }
                }
            }),
            ("네트워크 볼륨 색인 끄기", { done in
                self.service.indexesNetworkVolumes = false
                self.waitForVolumes([self.usb]) {
                    self.search(until: { _ in self.hits(under: self.nas).isEmpty }) {
                        self.logState("네트워크 끔")
                        done()
                    }
                }
            }),
            ("USB를 제외 폴더로(엔진 교체) → 다시 빼기(새 엔진에 다시 넣기)", { done in self.excludeAndRestore(done) }),
            ("꺼내기 전 놓기(앱의 꺼내기와 같은 경로) → 해제 전까지 다시 넣지 않음", { done in self.release(done) }),
            ("해제(가짜) → 다시 연결 → 다시 해제", { done in self.unmountAndRemount(done) }),
        ]
    }

    /// 볼륨을 붙이고 훑는 동안 상태 줄을 짧은 간격으로 지켜본다. 처음 "색인 중"이 보이면 찍는다.
    private func connect(_ done: @escaping () -> Void) {
        let volumes = [boot, usb, nas, backup]
        let policy = service.settings.volumeIndexPolicy
        for volume in volumes {
            DebugSnapshot.log("  \(volume.name): \(policy.decision(for: volume, isExcluded: service.settings.isExcluded))")
        }
        source.volumes = volumes
        var seen: [String] = []
        var captured = false
        wait("USB 훑기 끝", timeout: 20, interval: 0.01, until: {
            let summary = self.quickSearch.statusSummary
            if seen.last != summary { seen.append(summary) }
            if !captured, summary.contains("USB 색인 중") {
                captured = true
                DebugSnapshot.capture(self.quickSearch.window, name: "scanning")
            }
            let status = self.service.status
            return status.volumeRoots == [self.usb.url.path] && status.scanningVolumes.isEmpty
        }) {
            // 훑는 동안 결과를 새로 고친 줄과 섞이지 않게 상태 줄의 앞부분(색인·볼륨)만 남긴다.
            let changes = seen.map { $0.components(separatedBy: " | 결과").first ?? $0 }
            var unique: [String] = []
            for change in changes where unique.last != change { unique.append(change) }
            DebugSnapshot.log("  상태 줄 변화: \(unique.joined(separator: " → "))")
            DebugSnapshot.log("  훑는 중 화면을 찍었나: \(captured ? "예" : "아니오(훑기가 너무 빨리 끝남)")")
            self.logState("훑기 끝")
            done()
        }
    }

    /// 엔진이 든 볼륨 루트가 `volumes`이고 훑는 중이 없을 때까지 기다린다.
    private func waitForVolumes(_ volumes: [VolumeInfo], then: @escaping () -> Void) {
        let paths = Set(volumes.map(\.url.path))
        wait("볼륨 \(volumes.map(\.name))", until: {
            let status = self.service.status
            return Set(status.volumeRoots) == paths && status.scanningVolumes.isEmpty && status.state == .ready
        }, then: then)
    }

    private func captureSettings(_ done: @escaping () -> Void) {
        let preview = SettingsPreviewData.environment()
        let binding = SearchSettingsBinding(index: service)
        let environment = SettingsEnvironment(
            terminal: preview.terminal, launchAtLogin: preview.launchAtLogin, defaultViewer: preview.defaultViewer,
            hotKeys: preview.hotKeys, search: binding)
        let window = SettingsWindowController(environment: environment)
        settingsWindow = window
        window.show()
        window.select(tabAt: 3)
        DebugSnapshot.log("  설정: 외장 \(binding.indexesExternalVolumes), 네트워크 \(binding.indexesNetworkVolumes), 색인한 볼륨 \(binding.indexedVolumesText ?? "없음")")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            DebugSnapshot.capture(window.window, name: "settings")
            window.close()
            done()
        }
    }

    private func excludeAndRestore(_ done: @escaping () -> Void) {
        let first = service.engine
        service.addExcludedFolders([usb.url]) {}
        wait("제외 뒤 새 엔진", until: {
            self.service.engine !== first && self.service.status.state == .ready
        }) {
            self.search(until: { _ in self.hits(under: self.usb).isEmpty }) {
                self.logState("USB 제외")
                let second = self.service.engine
                self.service.removeExcludedFolder(self.usb.url)
                self.wait("제외 해제 뒤 새 엔진", until: { self.service.engine !== second }) {
                    self.waitForVolumes([self.usb]) {
                        self.search(until: { _ in !self.hits(under: self.usb).isEmpty }) {
                            self.logState("제외 해제(새 엔진)")
                            done()
                        }
                    }
                }
            }
        }
    }

    private func release(_ done: @escaping () -> Void) {
        let started = Date()
        service.releaseVolume(usb.url, timeout: VolumeEjectCommand.releaseTimeout) { released in
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            DebugSnapshot.log("  놓기: \(released ? "다 놓음" : "아직 정리 중"), \(ms) ms(메인 스레드는 기다리지 않음)")
            // 볼륨 목록 알림이 와도(꺼내는 동안 다른 볼륨이 바뀐 경우) 놓은 볼륨은 다시 넣지 않아야 한다.
            self.source.volumes = self.source.volumes
            self.wait("놓은 뒤", until: { self.service.status.volumeRoots.isEmpty }) {
                self.search(until: { _ in self.hits(under: self.usb).isEmpty }) {
                    self.logState("놓은 뒤(아직 연결됨)")
                    done()
                }
            }
        }
    }

    private func unmountAndRemount(_ done: @escaping () -> Void) {
        source.volumes = [boot, nas, backup]
        logState("해제")
        source.volumes = [boot, usb, nas, backup]
        waitForVolumes([usb]) {
            self.search(until: { _ in !self.hits(under: self.usb).isEmpty }) {
                self.logState("다시 연결")
                // 놓지 않고 바로 해제된 경우(강제 꺼내기 등): 목록에서 빠지면 색인에서도 뺀다.
                self.source.volumes = [self.boot, self.nas, self.backup]
                self.waitForVolumes([]) {
                    self.search(until: { _ in self.hits(under: self.usb).isEmpty }) {
                        self.logState("다시 해제")
                        done()
                    }
                }
            }
        }
    }
}
