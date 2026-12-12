import UIKit

/// Full-screen layer above the page: cursor plus an outline around the link or button under it.
/// It holds the tvOS focus so that WebKit cannot take it.
final class CursorView: UIView {
    private let pointer = UIView(frame: CGRect(x: 0, y: 0, width: 36, height: 36))
    private let outline = UIView()

    var position: CGPoint = .zero { didSet { pointer.center = position } }
    var isPressed = false { didSet { updatePointer() } }
    /// Frame of the clickable element under the cursor.
    var target: CGRect? {
        didSet {
            outline.isHidden = target == nil
            if let target { outline.frame = target.insetBy(dx: -6, dy: -6) }
            updatePointer()
        }
    }

    override var canBecomeFocused: Bool { true }

    override init(frame: CGRect) {
        super.init(frame: frame)
        outline.layer.borderColor = UIColor.systemYellow.cgColor
        outline.layer.borderWidth = 5
        outline.layer.cornerRadius = 12
        outline.isHidden = true
        addSubview(outline)

        pointer.backgroundColor = UIColor.white.withAlphaComponent(0.9)
        pointer.layer.cornerRadius = 18
        pointer.layer.borderWidth = 4
        pointer.layer.borderColor = UIColor.black.cgColor // visible on light and dark pages
        addSubview(pointer)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func updatePointer() {
        let scale = isPressed ? 0.7 : (target == nil ? 1 : 1.3)
        UIView.animate(withDuration: 0.12, delay: 0, options: .beginFromCurrentState) {
            self.pointer.transform = CGAffineTransform(scaleX: scale, y: scale)
        }
    }
}
