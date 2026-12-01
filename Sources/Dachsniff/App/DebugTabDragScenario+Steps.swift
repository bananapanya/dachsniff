import AppKit
import DachsniffCore

// MARK: - tab-drag 시나리오의 단계
//
// 처음 창(창 1)은 칸 하나에 Applications, Library, System, usr, bin, sbin 탭이 있다.

extension DebugTabDragScenario {
    func allSteps() -> [(title: String, action: () -> Void)] {
        contentSteps() + windowSteps() + menuSteps()
    }

    // MARK: - 한 창 안: 내용 영역에 놓기

    private func contentSteps() -> [(title: String, action: () -> Void)] {
        [
            ("준비: 탭마다 탐색 화면을 만들고, Applications는 하위 폴더로 이동(이력), Library는 아이콘 보기", { [self] in
                for tab in first.layout.activePane.tabs { first.selectTab(tab.id) }
                recordBrowsers(of: first)
                first.paneArea.browser(forTab: tabID("Applications"))?.navigate(to: URL(fileURLWithPath: "/Applications/Utilities"))
                let icon = NSMenuItem(title: "", action: nil, keyEquivalent: "")
                icon.tag = 1
                first.paneArea.browser(forTab: tabID("Library"))?.selectViewMode(icon)
                first.selectTab(tabID("Applications"))
                logWindows()
            }),
            ("자리 판정(칸 1의 내용 영역, 비율 위치)", { [self] in
                guard let paneID = pane(ofTab: tabID("Library")), let content = first.paneArea.contentDropView(forPane: paneID) else { return }
                let points: [(String, CGFloat, CGFloat)] = [
                    ("왼쪽 10%", 0.1, 0.5), ("오른쪽 90%", 0.9, 0.5), ("위 8%", 0.5, 0.08), ("아래 92%", 0.5, 0.92),
                    ("가운데", 0.5, 0.5), ("왼쪽 위(20%, 15%)", 0.2, 0.15), ("띠 경계 안(27%)", 0.27, 0.5), ("띠 경계 밖(30%)", 0.3, 0.5),
                ]
                let zones = points.map { name, fx, fy in
                    let point = content.convert(NSPoint(x: content.bounds.width * fx, y: content.bounds.height * fy), to: nil)
                    return "\(name) → \(content.zone(atWindowPoint: point).rawValue)"
                }
                DebugSnapshot.log("  내용 영역 \(Int(content.bounds.width))x\(Int(content.bounds.height)): \(zones.joined(separator: ", "))")
            }),
            ("Library → 자기 칸 가운데(받지 않아야 함)", { [self] in
                contentDrop("Library", onPaneOf: "Library", zone: .center)
            }),
            ("Library → 자기 칸 오른쪽에 끌고 있기(표시만)", { [self] in
                contentDrop("Library", onPaneOf: "Library", zone: .right, perform: false)
            }),
            ("놓을 자리 표시를 찍기", { [self] in
                DebugSnapshot.capture(first.window, name: "overlay")
            }),
            ("같은 끌기가 아래로 옮겨 가고(표시가 미끄러짐), 다시 오른쪽에서 놓기 → 오른쪽 새 칸", { [self] in
                hover("Library", onPaneOf: "Library", zone: .bottom)
                contentDrop("Library", onPaneOf: "Library", zone: .right)
                logWindows()
            }),
            ("System → Library 칸 아래", { [self] in
                contentDrop("System", onPaneOf: "Library", zone: .bottom)
                logWindows()
            }),
            ("usr → Library 칸 왼쪽", { [self] in
                contentDrop("usr", onPaneOf: "Library", zone: .left)
                logWindows()
            }),
            ("bin → System 칸 가운데(끝에 붙고 선택, 그 칸 활성)", { [self] in
                contentDrop("bin", onPaneOf: "System", zone: .center)
                logWindows()
            }),
            ("Library(칸의 유일한 탭) → 자기 칸 가운데·왼쪽·위(모두 받지 않아야 함)", { [self] in
                let before = first.layout
                for zone in [PaneDropZone.center, .left, .top] {
                    contentDrop("Library", onPaneOf: "Library", zone: zone)
                }
                DebugSnapshot.log("  레이아웃 그대로: \(first.layout == before)")
            }),
            ("sbin → 칸 1 탭 막대 맨 앞(같은 창 순서 바꾸기는 그대로)", { [self] in
                tabBarDrop("sbin", ontoPaneOf: "sbin", in: first, index: 0)
                logWindows()
            }),
        ]
    }

    // MARK: - 창 사이

    private func windowSteps() -> [(title: String, action: () -> Void)] {
        [
            ("두 번째 창 열기(/Users)", { [self] in
                let second = coordinator.openNewWindow(at: URL(fileURLWithPath: "/Users", isDirectory: true))
                recordBrowsers(of: second)
                logWindows()
            }),
            ("Applications(창 1) → 창 2 탭 막대 맨 앞", { [self] in
                tabBarDrop("Applications", ontoPaneOf: "Users", in: secondWindow, index: 0)
                logWindows()
            }),
            ("Library(창 1, 칸의 유일한 탭) → 창 2 내용 오른쪽", { [self] in
                contentDrop("Library", onPaneOf: "Users", zone: .right)
                logWindows()
            }),
            ("떼어 내기: System을 창 1 안의 받지 않는 곳에서 놓음(아무 일 없어야 함)", { [self] in
                let count = coordinator.controllers.count
                let center = first.window.map { NSPoint(x: $0.frame.midX, y: $0.frame.midY) } ?? .zero
                endDrag("System", at: center)
                DebugSnapshot.log("  창 수 그대로: \(coordinator.controllers.count == count)")
            }),
            ("떼어 내기: System을 창 밖에서 놓음 → 새 창", { [self] in
                let source = owner(ofTab: tabID("System"))
                let point = outsidePoint(preferringLeft: true)
                endDrag("System", at: point)
                guard let torn = owner(ofTab: tabID("System")), torn !== source else {
                    DebugSnapshot.log("  새 창 없음!")
                    return
                }
                logCursor(point, tab: "System", in: torn)
                DebugSnapshot.log("  크기가 원래 창과 같음: \(torn.window?.frame.size == source?.window?.frame.size), 사이드바 너비 \(Int(torn.splitController.sidebarWidth))")
                logWindows()
            }),
            ("탭 하나뿐인 창의 탭을 창 밖에서 놓음 → 그 창이 옮겨 감", { [self] in
                guard let torn = owner(ofTab: tabID("System")) else { return }
                let count = coordinator.controllers.count
                let before = torn.window?.frame ?? .zero
                let point = outsidePoint(preferringLeft: false)
                endDrag("System", at: point)
                let after = torn.window?.frame ?? .zero
                DebugSnapshot.log("  창 수 그대로: \(coordinator.controllers.count == count), 같은 창: \(owner(ofTab: tabID("System")) === torn), 위치 \(Int(before.minX)),\(Int(before.minY)) → \(Int(after.minX)),\(Int(after.minY))")
                logCursor(point, tab: "System", in: torn)
            }),
            ("System(그 창의 마지막 탭) → 창 1 탭 막대 끝: 빈 창은 닫힘", { [self] in
                tabBarDrop("System", ontoPaneOf: "sbin", in: first, index: 99)
            }),
            ("닫힌 뒤 창들", { [self] in
                logWindows()
                logSavedState()
            }),
        ]
    }

    // MARK: - 문맥 메뉴와 윈도우 메뉴

    private func menuSteps() -> [(title: String, action: () -> Void)] {
        [
            ("문맥 메뉴: usr → 새 창으로 옮기기", { [self] in
                guard let menu = first.tabContextMenu(for: tabID("usr")) else { return }
                logMenu(menu)
                guard let index = menu.items.firstIndex(where: { $0.title == "새 창으로 옮기기" }) else { return }
                let sourceFrame = first.window?.frame ?? .zero
                menu.performActionForItem(at: index)
                if let moved = owner(ofTab: tabID("usr")), let frame = moved.window?.frame {
                    DebugSnapshot.log("  \(label(moved)): 원래 창에서 (\(Int(frame.minX - sourceFrame.minX)), \(Int(frame.maxY - sourceFrame.maxY))) 비켜 놓임")
                }
                logWindows()
            }),
            ("메뉴 켜짐: 탭 하나뿐인 창과 창 1", { [self] in
                guard let single = owner(ofTab: tabID("usr")), let menu = single.tabContextMenu(for: tabID("usr")) else { return }
                logMenu(menu)
                let item = NSMenuItem(title: "탭을 새 창으로 옮기기", action: #selector(BrowserWindowController.moveActiveTabToNewWindow(_:)), keyEquivalent: "")
                DebugSnapshot.log("  윈도우 메뉴 \"탭을 새 창으로 옮기기\": \(label(single)) \(single.validateMenuItem(item)), 창 1 \(first.validateMenuItem(item))")
            }),
            ("문맥 메뉴: 창 1의 sbin → 오른쪽으로 분할해 옮기기", { [self] in
                guard let menu = first.tabContextMenu(for: tabID("sbin")) else { return }
                logMenu(menu)
                if let index = menu.items.firstIndex(where: { $0.title == "오른쪽으로 분할해 옮기기" }), menu.items[index].isEnabled {
                    menu.performActionForItem(at: index)
                }
                logWindows()
                logSavedState()
            }),
            ("모든 창 찍기", { [self] in
                for controller in coordinator.controllers {
                    let number = label(controller).replacingOccurrences(of: "창 ", with: "")
                    DebugSnapshot.capture(controller.window, name: "window\(number)")
                }
            }),
        ]
    }

    private var secondWindow: BrowserWindowController {
        owner(ofTab: tabID("Users")) ?? first
    }
}
