import Foundation

/// 이름으로 쓸 수 없는 이유.
public enum RenameProblem: Equatable {
    case empty
    /// "/"는 경로 구분자라 쓸 수 없다.
    case containsSlash
    /// ":"는 Finder가 "/"로 보여 주는 문자라 Finder처럼 막는다.
    case containsColon
    /// "."과 ".."
    case reserved
    /// 디스크 한도(NFD UTF-16 255단위)를 넘는다.
    case tooLong
    case alreadyExists(String)

    public var message: String {
        switch self {
        case .empty: return "이름을 입력하세요."
        case .containsSlash: return "이름에 “/”를 사용할 수 없습니다."
        case .containsColon: return "이름에 “:”를 사용할 수 없습니다."
        case .reserved: return "“.”과 “..”은 이름으로 사용할 수 없습니다."
        case .tooLong: return "이름이 너무 깁니다."
        case .alreadyExists(let name): return "“\(name)” 이름의 항목이 이미 있습니다. 다른 이름을 입력하세요."
        }
    }
}

/// 바꿀 수는 있지만 UI가 확인을 받아야 하는 점.
public enum RenameWarning: Equatable {
    /// 점으로 시작하는 이름은 숨김 항목이 된다.
    case leadingDot
    /// 확장자가 바뀐다. 없던 확장자가 생기거나 있던 것이 없어지는 경우도 포함한다.
    case extensionChanged(from: String?, to: String?)

    public var message: String {
        switch self {
        case .leadingDot:
            return "이름이 마침표(.)로 시작하면 항목이 숨겨집니다. 이 이름을 사용할까요?"
        case .extensionChanged(let from, let to):
            switch (from, to) {
            case let (old?, new?): return "파일 확장자를 변경할까요?\n.\(old) → .\(new)"
            case let (old?, nil): return "파일 확장자(.\(old))를 제거할까요?"
            case let (nil, new?): return "파일 확장자(.\(new))를 추가할까요?"
            case (nil, nil): return ""
            }
        }
    }
}

public enum RenameValidation: Equatable {
    /// 새 이름이 지금 이름과 같다. 아무것도 하지 않는다.
    case unchanged
    case invalid(RenameProblem)
    /// 바꿀 수 있다. `warnings`가 있으면 UI가 확인을 받는다.
    case valid(name: String, warnings: [RenameWarning])
}

/// 이름 변경 입력 검증. 디스크는 `isTaken`으로만 본다.
public enum RenameValidator {
    /// `item`의 이름을 `newName`으로 바꿀 수 있는지. 대소문자만 바꾸는 것은 허용한다.
    /// `isFreed`는 같은 작업이 곧 비울 이름인지 답한다(여러 항목의 이름을 서로 바꿀 때).
    public static func validate(
        _ newName: String, for item: URL, isFreed: (URL) -> Bool = { _ in false }
    ) -> RenameValidation {
        let folder = item.deletingLastPathComponent()
        return validate(
            newName,
            currentName: item.lastPathComponent,
            hasExtension: FinderNaming.hasExtension(item),
            isTaken: { candidate in
                let target = folder.appendingPathComponent(candidate)
                // 대소문자를 구분하지 않는 볼륨에서는 "a"→"A"의 대상이 원본 자신이다.
                return FileSystemPrimitives.exists(target) && !FileSystemPrimitives.sameItem(target, item) && !isFreed(target)
            }
        )
    }

    public static func validate(
        _ newName: String,
        currentName: String,
        hasExtension: Bool,
        isTaken: (String) -> Bool
    ) -> RenameValidation {
        if newName == currentName { return .unchanged }
        if newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .invalid(.empty) }
        if newName.contains("/") || newName.utf8.contains(0) { return .invalid(.containsSlash) }
        if newName.contains(":") { return .invalid(.containsColon) }
        if newName == "." || newName == ".." { return .invalid(.reserved) }
        if FinderNaming.fileSystemLength(newName) > FinderNaming.maxNameLength { return .invalid(.tooLong) }
        if isTaken(newName) { return .invalid(.alreadyExists(newName)) }

        var warnings: [RenameWarning] = []
        if newName.hasPrefix("."), !currentName.hasPrefix(".") {
            warnings.append(.leadingDot)
        }
        if hasExtension {
            let old = FinderNaming.split(currentName).ext
            let new = FinderNaming.split(newName).ext
            if old?.lowercased() != new?.lowercased() {
                warnings.append(.extensionChanged(from: old, to: new))
            }
        }
        return .valid(name: newName, warnings: warnings)
    }
}
