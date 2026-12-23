import AppKit
import SwiftUI

/// Floats above every app without taking focus. It takes the keyboard only while the user must choose.
///
/// The panel is a fixed, transparent area pinned to a screen edge. Only the pill inside it changes size,
/// so growing and shrinking never moves a window.
final class PillPanel: NSPanel {
    /// Room for the shadow, and the gap between the pill and the screen edge.
    static let margin: CGFloat = 16
    private static let area = CGSize(width: 520, height: 500)

    let model = PillModel()
    /// Called when the pill goes away.
    var onHidden: () -> Void = {}
    /// Called when Esc should start or stop closing the pill.
    var onTakesEscape: (Bool) -> Void = { _ in }
    private var takesEscape = false { didSet { if takesEscape != oldValue { onTakesEscape(takesEscape) } } }
    private var expiry: Task<Void, Never>?
    private var grab: CGSize?
    private var takesKeyboard = false

    init() {
        super.init(contentRect: .init(origin: .zero, size: Self.area), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        contentView = FirstClickView(rootView: PillView(model: model))
        model.onDrag = { [weak self] in self?.drag() }
        model.onDrop = { [weak self] in self?.drop(momentum: $0) }
        // Draw once now, so the first key press does not wait for SwiftUI to set up.
        contentView?.layoutSubtreeIfNeeded()
    }

    override var canBecomeKey: Bool { takesKeyboard }

    // MARK: Showing

    func show(_ state: PillState) {
        let wasHidden = !isVisible || model.state.kind == "hidden"
        if case .listening = state {
            model.isWorking = false
            model.secondsLeft = nil
        }
        if case .listening(isReady: false) = state { model.level = -96 }
        if wasHidden {
            model.position = .saved
            if let screen = NSScreen.underPointer { setFrameOrigin(home(on: screen, at: model.position)) }
        }
        if case .live = state {} else { model.isWorking = false }
        model.isExpanded = false
        model.selection = 0
        model.state = state
        takesEscape = state.takesEscape
        takesKeyboard = state.takesKeyboard
        if takesKeyboard { makeKeyAndOrderFront(nil) } else {
            if isKeyWindow { orderOut(nil) }
            orderFrontRegardless()
        }
        expire(after: state.lifetime)
    }

    func hide() {
        guard isVisible else { return }
        expiry?.cancel()
        model.state = .hidden
        model.isWorking = false
        model.isExpanded = false
        takesEscape = false
        onHidden()
        takesKeyboard = false
        // Hand the keyboard back at once, and let the pill finish shrinking otherwise.
        if isKeyWindow { return orderOut(nil) }
        expiry = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { self?.orderOut(nil) }
        }
    }

    private func expire(after lifetime: Duration?) {
        expiry?.cancel()
        guard let lifetime else { return }
        expiry = Task { [weak self] in
            try? await Task.sleep(for: lifetime)
            while !Task.isCancelled, let model = self?.model, model.isHovered || model.isSpeaking || model.isExpanded { try? await Task.sleep(for: .milliseconds(400)) }
            if !Task.isCancelled { self?.hide() }
        }
    }

    // MARK: Choosing with the keyboard

    override func keyDown(with event: NSEvent) {
        // A Return still held from typing a command must not answer the question it led to.
        if event.isARepeat, [36, 76].contains(event.keyCode) { return }
        if case .offer(_, let choice) = model.state {
            // Any other key means the user has moved on, so give the keyboard back.
            return [36, 76].contains(event.keyCode) ? choice.run() : model.onDismiss()
        }
        guard case .choices(_, let choices) = model.state else { return super.keyDown(with: event) }
        switch event.keyCode {
        case 53: model.onDismiss()
        case 125: model.selection = min(model.selection + 1, choices.count - 1)
        case 126: model.selection = max(model.selection - 1, 0)
        case 36, 76: choices[model.selection].run()
        default:
            if let number = event.charactersIgnoringModifiers.flatMap(Int.init), choices.indices.contains(number - 1) {
                choices[number - 1].run()
            }
        }
    }

    /// Clicking elsewhere turns down an offer, because Return would no longer answer it.
    override func resignKey() {
        super.resignKey()
        if case .offer = model.state { model.onDismiss() }
    }

    // MARK: Position

    private func home(on screen: NSScreen, at position: PillPosition) -> CGPoint {
        let bounds = screen.visibleFrame, size = Self.area
        let middle = CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2)
        return switch position {
        case .bottom: .init(x: middle.x, y: bounds.minY)
        case .top: .init(x: middle.x, y: bounds.maxY - size.height)
        case .left: .init(x: bounds.minX, y: middle.y)
        case .right: .init(x: bounds.maxX - size.width, y: middle.y)
        }
    }

    private func drag() {
        let mouse = NSEvent.mouseLocation
        let grab = grab ?? CGSize(width: mouse.x - frame.minX, height: mouse.y - frame.minY)
        self.grab = grab
        setFrameOrigin(.init(x: mouse.x - grab.width, y: mouse.y - grab.height))
    }

    /// Settles in the position nearest to where the throw was heading.
    private func drop(momentum: CGSize) {
        guard grab != nil, let screen = NSScreen.underPointer else { return }
        grab = nil
        let pill = model.frame
        let center = CGPoint(x: frame.minX + pill.midX, y: frame.maxY - pill.midY)
        let heading = CGPoint(x: center.x + momentum.width * 0.5, y: center.y - momentum.height * 0.5)
        let bounds = screen.visibleFrame
        let spots: [(PillPosition, CGPoint)] = [
            (.bottom, .init(x: bounds.midX, y: bounds.minY)), (.top, .init(x: bounds.midX, y: bounds.maxY)),
            (.left, .init(x: bounds.minX, y: bounds.midY)), (.right, .init(x: bounds.maxX, y: bounds.midY)),
        ]
        let target = spots.min { hypot($0.1.x - heading.x, $0.1.y - heading.y) < hypot($1.1.x - heading.x, $1.1.y - heading.y) }!.0

        // Changing position moves the pill inside the panel. Shift the panel so the pill stays put on screen.
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { model.position = target }
        PillPosition.saved = target
        contentView?.layoutSubtreeIfNeeded()
        let moved = pillOrigin(at: target, size: pill.size)
        setFrameOrigin(.init(x: frame.minX + pill.minX - moved.x, y: frame.minY - pill.minY + moved.y))

        let destination = CGRect(origin: home(on: screen, at: target), size: Self.area)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.38
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
            animator().setFrame(destination, display: true)
        }
    }

    /// Where the pill sits inside the panel, from the top left.
    private func pillOrigin(at position: PillPosition, size: CGSize) -> CGPoint {
        let area = Self.area, margin = Self.margin
        let x = (area.width - size.width) / 2, y = (area.height - size.height) / 2
        return switch position {
        case .bottom: .init(x: x, y: area.height - margin - size.height)
        case .top: .init(x: x, y: margin)
        case .left: .init(x: margin, y: y)
        case .right: .init(x: area.width - margin - size.width, y: y)
        }
    }
}

/// Lets buttons work on the first click, although the panel is never the active window.
private final class FirstClickView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private extension NSScreen {
    static var underPointer: NSScreen? {
        screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? main
    }
}
