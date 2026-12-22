import AppKit

extension NSView {
    /// 이 뷰나 그 안의 뷰가 키 입력을 받는 중인지. 글자를 입력하는 중이면 입력란으로 판단한다.
    var containsFirstResponder: Bool {
        guard let responder = window?.firstResponder as? NSView else { return false }
        return responder.isDescendant(of: self)
            || ((responder as? NSTextView)?.delegate as? NSView)?.isDescendant(of: self) == true
    }
}
