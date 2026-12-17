import AppKit

/// Borderless transparent panel that floats on every Space and may sit partly off screen.
class OverlayPanel: NSPanel {
    var takesKeys = false
    init(size: NSSize) {
        super.init(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false; backgroundColor = .clear; hasShadow = false; level = .floating
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        hidesOnDeactivate = false; isReleasedWhenClosed = false; animationBehavior = .none
    }
    override var canBecomeKey: Bool { takesKeys }
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }
}

final class SpeechBubble {
    let panel = OverlayPanel(size: NSSize(width: 100, height: 40))
    private let label = NSTextField(wrappingLabelWithString: "")
    private let box = NSView()
    var onClick: (() -> Void)?
    private(set) var visible = false
    private(set) var size = NSSize.zero

    init() {
        let c = ClickView(); c.wantsLayer = true; c.action = { [weak self] in self?.onClick?() }
        panel.contentView = c
        box.wantsLayer = true
        box.layer!.backgroundColor = NSColor(srgbRed: 1, green: 0.985, blue: 0.955, alpha: 0.98).cgColor
        box.layer!.cornerRadius = 17; box.layer!.cornerCurve = .continuous
        box.layer!.shadowOpacity = 0.22; box.layer!.shadowRadius = 8; box.layer!.shadowOffset = CGSize(width: 0, height: -3)
        label.font = Self.font(14); label.textColor = NSColor(srgbRed: 0.17, green: 0.10, blue: 0.18, alpha: 1)
        label.isSelectable = false
        box.addSubview(label); c.addSubview(box)
    }
    static func font(_ s: CGFloat) -> NSFont {
        let f = NSFont.systemFont(ofSize: s, weight: .medium)
        return f.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: s) } ?? f
    }
    func show(_ text: String) {
        label.stringValue = text
        let fit = label.sizeThatFits(NSSize(width: 250, height: 1000)), w = ceil(fit.width) + 2, h = ceil(fit.height)
        let m: CGFloat = 12
        label.frame = NSRect(x: 14, y: 10, width: w, height: h)
        box.frame = NSRect(x: m, y: m, width: w + 28, height: h + 20)
        size = NSSize(width: box.frame.width + 2 * m, height: box.frame.height + 2 * m)
        panel.setContentSize(size)
        panel.orderFrontRegardless()
        visible = true
    }
    func hide() { if visible { visible = false; panel.orderOut(nil) } }
}

final class ClickView: NSView {
    var action: (() -> Void)?
    override func mouseDown(with e: NSEvent) { action?() }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
}

final class ChatBar: NSObject, NSTextFieldDelegate, NSWindowDelegate {
    static let size = NSSize(width: 304, height: 66)
    let panel = OverlayPanel(size: ChatBar.size)
    private let field = NSTextField(), send = NSButton()
    var onSend: ((String) -> Void)?
    var onClose: (() -> Void)?
    private(set) var visible = false
    private var tookFocus = false

    override init() {
        super.init()
        panel.takesKeys = true; panel.delegate = self
        let c = NSView(); c.wantsLayer = true; panel.contentView = c
        let pill = NSView(frame: NSRect(x: 12, y: 12, width: 280, height: 42)); pill.wantsLayer = true
        pill.layer!.backgroundColor = NSColor(srgbRed: 1, green: 0.985, blue: 0.955, alpha: 0.98).cgColor
        pill.layer!.cornerRadius = 21; pill.layer!.shadowOpacity = 0.25; pill.layer!.shadowRadius = 8; pill.layer!.shadowOffset = CGSize(width: 0, height: -3)
        field.frame = NSRect(x: 16, y: 11, width: 216, height: 20)
        field.isBordered = false; field.drawsBackground = false; field.focusRingType = .none
        field.font = SpeechBubble.font(14); field.textColor = NSColor(srgbRed: 0.17, green: 0.10, blue: 0.18, alpha: 1)
        field.placeholderAttributedString = NSAttributedString(string: "Message Mishti…", attributes: [.font: SpeechBubble.font(14), .foregroundColor: NSColor(white: 0.36, alpha: 1)])
        field.cell!.isScrollable = true; field.cell!.wraps = false
        field.delegate = self; field.appearance = NSAppearance(named: .aqua)
        send.frame = NSRect(x: 241, y: 6, width: 30, height: 30)
        send.isBordered = false; send.wantsLayer = true; send.layer!.cornerRadius = 15
        send.layer!.backgroundColor = NSColor(srgbRed: 0.11, green: 0.39, blue: 0.44, alpha: 1).cgColor
        send.image = NSImage(systemSymbolName: "arrow.up", accessibilityDescription: "Send")!.withSymbolConfiguration(.init(pointSize: 13, weight: .bold))
        send.contentTintColor = .white; send.target = self; send.action = #selector(submit)
        pill.addSubview(field); pill.addSubview(send); c.addSubview(pill)
    }
    var focused: Bool { panel.isKeyWindow }
    func open() {
        visible = true; panel.orderFrontRegardless(); panel.makeKey(); panel.makeFirstResponder(field)
        // If macOS didn't hand over the keyboard, take it properly so typing always lands here
        DispatchQueue.main.async { [self] in
            guard visible, !panel.isKeyWindow else { return }
            tookFocus = true; NSApp.activate(); panel.makeKeyAndOrderFront(nil); panel.makeFirstResponder(field)
        }
    }
    func close() {
        guard visible else { return }
        visible = false; panel.orderOut(nil); onClose?()
        if tookFocus { tookFocus = false; NSApp.deactivate() }   // give the keyboard back to the app you were in
    }
    @objc private func submit() {
        let t = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        field.stringValue = ""; onSend?(String(t.prefix(2000)))
    }
    func control(_ c: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        if sel == #selector(NSResponder.insertNewline(_:)) { submit(); return true }
        if sel == #selector(NSResponder.cancelOperation(_:)) { close(); return true }
        return false
    }
    func windowDidResignKey(_ n: Notification) { if field.stringValue.isEmpty { close() } }
}
