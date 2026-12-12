import UIKit

/// Turns Siri Remote events into browser actions. It reads them at window level because WebKit
/// otherwise takes the remote's focus and swallows presses.
final class RemoteInput {
    enum Direction { case up, down, left, right }

    var isActive: () -> Bool = { false }
    var onSwipe: (CGPoint) -> Void = { _ in }
    var onSelect: (_ down: Bool) -> Void = { _ in }
    var onScroll: (Direction) -> Void = { _ in }
    /// Returns false when there is nothing to go back to; tvOS then leaves the app.
    var onBack: () -> Bool = { false }
    var onMenu: () -> Void = {}

    private var lastTouch: CGPoint?
    private var held: Set<UIPress.PressType> = []
    private var repeatTimer: Timer?

    /// Returns true when the event was used and must not reach the system.
    func handle(_ event: UIEvent) -> Bool {
        if let presses = (event as? UIPressesEvent)?.allPresses, !presses.isEmpty {
            return presses.map(handle).contains(true)
        }
        if event.type == .touches, let touches = event.allTouches,
           let touch = touches.first, touch.type == .indirect {
            return handle(touch)
        }
        return false
    }

    private func handle(_ touch: UITouch) -> Bool {
        guard isActive() else { lastTouch = nil; return false }
        let location = touch.location(in: nil)
        if touch.phase == .moved, let lastTouch {
            onSwipe(CGPoint(x: location.x - lastTouch.x, y: location.y - lastTouch.y))
        }
        lastTouch = touch.phase == .ended || touch.phase == .cancelled ? nil : location
        return true
    }

    private func handle(_ press: UIPress) -> Bool {
        switch press.phase {
        case .began:
            guard isActive() else { return false }
            return began(press.type)
        case .ended, .cancelled:
            guard held.remove(press.type) != nil else { return false }
            repeatTimer?.invalidate()
            if press.type == .select { onSelect(false) }
            return true
        default:
            return held.contains(press.type)
        }
    }

    private func began(_ type: UIPress.PressType) -> Bool {
        switch type {
        case .select: onSelect(true)
        case .upArrow: scroll(.up)
        case .downArrow: scroll(.down)
        case .leftArrow: scroll(.left)
        case .rightArrow: scroll(.right)
        case .playPause: onMenu()
        case .menu: guard onBack() else { return false }
        default: return false
        }
        held.insert(type)
        return true
    }

    private func scroll(_ direction: Direction) {
        onScroll(direction)
        repeatTimer?.invalidate()
        repeatTimer = .scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] timer in
            guard let self, self.isActive() else { return timer.invalidate() }
            self.onScroll(direction)
        }
    }
}

final class RemoteWindow: UIWindow {
    var remote: RemoteInput?

    override func sendEvent(_ event: UIEvent) {
        if remote?.handle(event) != true { super.sendEvent(event) }
    }
}
