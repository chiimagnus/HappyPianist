import AppKit
import SwiftUI

struct RecitalCameraInput: NSViewRepresentable {
    let rig: RecitalCameraRig
    let viewpoint: RecitalCamera.Viewpoint
    let resetID: Int
    let togglePlayback: () -> Void

    func makeNSView(context _: Context) -> RecitalCameraInputView {
        RecitalCameraInputView(rig: rig, viewpoint: viewpoint, resetID: resetID, togglePlayback: togglePlayback)
    }

    func updateNSView(_ view: RecitalCameraInputView, context _: Context) {
        view.togglePlayback = togglePlayback
        view.reset(to: viewpoint, id: resetID)
    }
}

final class RecitalCameraInputView: NSView {
    var togglePlayback: () -> Void
    private let rig: RecitalCameraRig
    private var resetID: Int
    private var dragPoint: NSPoint?
    private var keyboardMonitor: Any?

    init(rig: RecitalCameraRig, viewpoint: RecitalCamera.Viewpoint, resetID: Int, togglePlayback: @escaping () -> Void) {
        self.rig = rig
        self.resetID = resetID
        self.togglePlayback = togglePlayback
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
        keyboardMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            guard let self, let window = self.window, window.isKeyWindow,
                  event.window == nil || event.window === window,
                  !(window.firstResponder is NSTextView), !(window.firstResponder is NSControl) else { return event }
            return self.handleKey(event) ? nil : event
        }
        focus()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if let window {
            NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: window)
            stopInput()
        }
        if let keyboardMonitor {
            NSEvent.removeMonitor(keyboardMonitor)
            self.keyboardMonitor = nil
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func resignFirstResponder() -> Bool {
        stopInput()
        return super.resignFirstResponder()
    }

    func reset(to viewpoint: RecitalCamera.Viewpoint, id: Int) {
        guard id != resetID else { return }
        resetID = id
        dragPoint = nil
        rig.select(viewpoint)
        focus()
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

    @discardableResult
    func handleKey(_ event: NSEvent) -> Bool {
        if event.type == .keyUp {
            return rig.flight.held.removeValue(forKey: event.keyCode) != nil
        }
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        switch event.charactersIgnoringModifiers {
        case "\u{1b}":
            if !event.isARepeat { restore() }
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

    private func restore() {
        dragPoint = nil
        rig.restore()
    }

    private func stopInput() {
        dragPoint = nil
        rig.flight.held.removeAll()
    }

    private func direction(for event: NSEvent) -> RecitalFlight.Direction? {
        switch event.specialKey {
        case .upArrow: return .forward
        case .downArrow: return .backward
        case .leftArrow: return .left
        case .rightArrow: return .right
        default: break
        }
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
