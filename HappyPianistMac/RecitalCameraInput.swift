import AppKit
import SwiftUI

struct RecitalCameraInput: NSViewRepresentable {
    let rig: RecitalCameraRig
    let viewpoint: RecitalCamera.Viewpoint
    let togglePlayback: () -> Void
    let seekPlayback: (Double) -> Void

    func makeNSView(context _: Context) -> RecitalCameraInputView {
        RecitalCameraInputView(rig: rig, viewpoint: viewpoint, togglePlayback: togglePlayback, seekPlayback: seekPlayback)
    }

    func updateNSView(_ view: RecitalCameraInputView, context _: Context) {
        view.togglePlayback = togglePlayback
        view.seekPlayback = seekPlayback
        view.select(viewpoint)
    }
}

final class RecitalCameraInputView: NSView {
    var togglePlayback: () -> Void
    var seekPlayback: (Double) -> Void
    private let rig: RecitalCameraRig
    private var dragPoint: NSPoint?

    init(rig: RecitalCameraRig, viewpoint: RecitalCamera.Viewpoint,
         togglePlayback: @escaping () -> Void, seekPlayback: @escaping (Double) -> Void) {
        self.rig = rig
        self.togglePlayback = togglePlayback
        self.seekPlayback = seekPlayback
        super.init(frame: .zero)
        rig.select(viewpoint)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    override var acceptsFirstResponder: Bool {
        true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        NotificationCenter.default.addObserver(self, selector: #selector(windowDidResignKey(_:)),
                                               name: NSWindow.didResignKeyNotification, object: window)
        if window.firstResponder == nil || window.firstResponder === window
            || window.firstResponder === window.contentView { focus() }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if let window {
            NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: window)
            stopInput()
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func resignFirstResponder() -> Bool {
        stopInput()
        return super.resignFirstResponder()
    }

    func select(_ viewpoint: RecitalCamera.Viewpoint) {
        guard rig.select(viewpoint) else { return }
        dragPoint = nil
    }

    override func mouseDown(with event: NSEvent) {
        focus()
        dragPoint = event.locationInWindow
        if event.clickCount == 2 { rig.setZoom(1) }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let previous = dragPoint else { return }
        let next = event.locationInWindow
        dragPoint = next
        guard previous != next else { return }
        rig.turn(horizontal: Float(next.x - previous.x), vertical: Float(previous.y - next.y))
    }

    override func mouseUp(with _: NSEvent) {
        dragPoint = nil
    }

    override func magnify(with event: NSEvent) {
        rig.magnify(by: Float(event.magnification))
    }

    override func keyDown(with event: NSEvent) {
        if !handleKey(event) { super.keyDown(with: event) }
    }

    override func keyUp(with event: NSEvent) {
        if !handleKey(event) { super.keyUp(with: event) }
    }

    @discardableResult
    func handleKey(_ event: NSEvent) -> Bool {
        if event.type == .keyUp {
            return rig.flight.held.removeValue(forKey: event.keyCode) != nil
        }
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        if event.specialKey == .leftArrow || event.specialKey == .rightArrow {
            guard !event.modifierFlags.contains(.shift) else { return false }
            if !event.isARepeat { seekPlayback(event.specialKey == .leftArrow ? -5 : 5) }
            return true
        }
        switch event.charactersIgnoringModifiers {
        case " ":
            if !event.isARepeat { togglePlayback() }
        default:
            guard let direction = direction(for: event) else { return false }
            if !event.isARepeat { rig.flight.held[event.keyCode] = direction }
        }
        return true
    }

    @objc private func windowDidResignKey(_: Notification) {
        stopInput()
    }

    private func focus() {
        guard let window, window.firstResponder !== self else { return }
        window.makeFirstResponder(self)
    }

    private func stopInput() {
        dragPoint = nil
        rig.flight.held.removeAll()
    }

    private func direction(for event: NSEvent) -> RecitalFlight.Direction? {
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "w": return .forward
        case "s": return .backward
        case "a": return .left
        case "d": return .right
        case "q": return .down
        case "e": return .up
        default: return nil
        }
    }
}
