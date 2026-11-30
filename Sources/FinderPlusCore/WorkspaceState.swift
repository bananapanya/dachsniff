import Foundation

/// 창 하나를 복원하는 데 필요한 상태.
public struct WindowState: Equatable, Sendable {
    public var layout: PaneLayout
    /// 사이드바 너비(포인트). nil이면 UI 기본값을 쓴다.
    public var sidebarWidth: Double?
    public var isSidebarVisible: Bool
    /// 화면 좌표의 창 위치·크기. nil이면 UI가 정한다.
    public var frame: WindowFrame?

    public init(layout: PaneLayout, sidebarWidth: Double? = nil, isSidebarVisible: Bool = true, frame: WindowFrame? = nil) {
        self.layout = layout
        self.sidebarWidth = sidebarWidth
        self.isSidebarVisible = isSidebarVisible
        self.frame = frame
    }

    /// 레이아웃의 `sanitize`와 같다.
    @discardableResult
    public mutating func sanitize(fallbackURL: URL, directoryExists: (URL) -> Bool) -> Int {
        layout.sanitize(fallbackURL: fallbackURL, directoryExists: directoryExists)
    }
}

extension WindowState: Codable {
    private enum CodingKeys: String, CodingKey {
        case layout, sidebarWidth, isSidebarVisible, frame
    }

    /// 레이아웃만 필수다. 나머지는 없거나 깨졌으면 기본값으로 둔다.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let layout = try container.decode(PaneLayout.self, forKey: .layout)
        let width = (try? container.decodeIfPresent(Double.self, forKey: .sidebarWidth)) ?? nil
        let visible = (try? container.decodeIfPresent(Bool.self, forKey: .isSidebarVisible)) ?? nil
        let frame = (try? container.decodeIfPresent(WindowFrame.self, forKey: .frame)) ?? nil
        self.init(
            layout: layout,
            sidebarWidth: width.flatMap { $0.isFinite && $0 > 0 ? $0 : nil },
            isSidebarVisible: visible ?? true,
            frame: frame.flatMap { $0.isValid ? $0 : nil }
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(layout, forKey: .layout)
        try container.encodeIfPresent(sidebarWidth, forKey: .sidebarWidth)
        try container.encode(isSidebarVisible, forKey: .isSidebarVisible)
        try container.encodeIfPresent(frame, forKey: .frame)
    }
}

/// 창의 화면 좌표(AppKit 좌표계, 왼쪽 아래 원점). AppKit 없이 쓰려고 `CGRect` 대신 둔다.
/// UI에서는 `NSRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height)`로 바꾼다.
public struct WindowFrame: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    /// 모든 값이 유한하고 크기가 양수인지. 디코딩할 때 아니면 버린다.
    public var isValid: Bool {
        [x, y, width, height].allSatisfy(\.isFinite) && width > 0 && height > 0
    }
}

/// 앱 전체의 창 상태. 저장 파일 하나에 대응한다.
public struct WorkspaceState: Equatable, Sendable {
    /// 현재 저장 형식 버전. 형식을 바꾸면 올리고 이전 버전 읽기를 유지한다.
    public static let formatVersion = 1

    /// 앞에서 뒤 순서. 첫 창을 마지막에 key 창으로 만든다.
    public var windows: [WindowState]
    /// 마지막으로 닫은 창. 창이 하나도 없을 때 다시 열거나(Dock 클릭, 전역 단축키) 다음에 실행할 때 이 창을 되살린다.
    public var lastClosedWindow: WindowState?

    public init(windows: [WindowState] = [], lastClosedWindow: WindowState? = nil) {
        self.windows = windows
        self.lastClosedWindow = lastClosedWindow
    }

    /// 모든 창(마지막으로 닫은 창 포함)에 `sanitize`를 적용한다. 바꾼 탭 수의 합을 돌려준다.
    @discardableResult
    public mutating func sanitize(fallbackURL: URL, directoryExists: (URL) -> Bool) -> Int {
        var replaced = 0
        for index in windows.indices {
            replaced += windows[index].sanitize(fallbackURL: fallbackURL, directoryExists: directoryExists)
        }
        replaced += lastClosedWindow?.sanitize(fallbackURL: fallbackURL, directoryExists: directoryExists) ?? 0
        return replaced
    }
}

extension WorkspaceState: Codable {
    private enum CodingKeys: String, CodingKey {
        case version, windows, lastClosedWindow
    }

    /// 버전이 없거나 지원하지 않으면 오류. 깨진 창은 그 창만 버린다.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let version = try container.decode(Int.self, forKey: .version)
        guard (1...Self.formatVersion).contains(version) else {
            throw DecodingError.dataCorruptedError(
                forKey: .version, in: container, debugDescription: "지원하지 않는 작업 공간 형식 버전: \(version)"
            )
        }
        let windows = try container.decode([LossyDecodable<WindowState>].self, forKey: .windows)
        // 없거나 깨졌으면 없는 것으로 본다(이 키가 없던 이전 파일도 같은 버전으로 읽는다).
        let lastClosed = (try? container.decodeIfPresent(WindowState.self, forKey: .lastClosedWindow)) ?? nil
        self.init(windows: windows.compactMap(\.value), lastClosedWindow: lastClosed)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.formatVersion, forKey: .version)
        try container.encode(windows, forKey: .windows)
        try container.encodeIfPresent(lastClosedWindow, forKey: .lastClosedWindow)
    }
}
