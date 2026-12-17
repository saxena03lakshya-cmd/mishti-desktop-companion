import AppKit
import Carbon.HIToolbox
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let memory: Memory
    init(memory: Memory = Memory()) { self.memory = memory; super.init() }
    var pet: Pet!, brain: Brain!, item: NSStatusItem!, timer: Timer?
    let menu = NSMenu()

    func applicationDidFinishLaunching(_ n: Notification) {
        brain = Brain(memory: memory)
        pet = Pet(); pet.brain = brain; pet.memory = memory; pet.menu = menu
        menu.delegate = self
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "leaf.fill", accessibilityDescription: "Mishti")
        item.menu = menu
        installEditMenu()
        pet.start()
        let t = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] _ in self?.pet.tick() }
        RunLoop.main.add(t, forMode: .common); timer = t
        let r = Timer(timeInterval: 10, repeats: true) { [weak self] _ in self?.checkReminders() }
        RunLoop.main.add(r, forMode: .common)
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            if let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, let name = a.localizedName { self?.pet.appOpened(name) }
        }
        registerHotKey()
        let first = !UserDefaults.standard.bool(forKey: "met")
        UserDefaults.standard.set(true, forKey: "met")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            self?.pet.greet(first ? "I'm Mishti. I live here now. Click me to talk, drag me if you must." : "You're back. Good.")
        }
    }

    private func checkReminders() {
        guard !pet.bubble.visible, !pet.chat.visible,
              CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) < 60,
              let r = memory.takeDue() else { return }
        pet.remind(r)
    }

    // Mac-wide shortcuts; these need no permission
    static let shortcuts: [(name: String, key: Int, mods: Int)] = [
        ("⌘A", kVK_ANSI_A, cmdKey), ("⇧⌘A", kVK_ANSI_A, cmdKey | shiftKey), ("⌃⌥A", kVK_ANSI_A, controlKey | optionKey)
    ]
    var shortcut: Int {
        get { min(max(0, UserDefaults.standard.integer(forKey: "shortcut")), Self.shortcuts.count - 1) }
        set { UserDefaults.standard.set(newValue, forKey: "shortcut"); registerToggle() }
    }
    private var toggleRef: EventHotKeyRef?
    private(set) var toggleStatus: OSStatus = -1

    private func registerHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)), ref: EventHotKeyRef?
        InstallEventHandler(GetApplicationEventTarget(), { _, event, me in
            let app = Unmanaged<AppDelegate>.fromOpaque(me!).takeUnretainedValue()
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let toggles = id.id == 2
            DispatchQueue.main.async { if toggles { app.pet.toggle() } else { app.talk() } }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
        RegisterEventHotKey(UInt32(kVK_ANSI_M), UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x4D534854, id: 1), GetApplicationEventTarget(), 0, &ref)
        registerToggle()
    }
    private func registerToggle() {
        if let r = toggleRef { UnregisterEventHotKey(r); toggleRef = nil }
        let s = Self.shortcuts[shortcut]
        toggleStatus = RegisterEventHotKey(UInt32(s.key), UInt32(s.mods), EventHotKeyID(signature: 0x4D534854, id: 2), GetApplicationEventTarget(), 0, &toggleRef)
        if toggleStatus != noErr { pet.say("Something else is using \(s.name). Pick another shortcut from my menu.", .sad) }
    }

    // Gives the chat field working copy, paste and undo
    private func installEditMenu() {
        let main = NSMenu(), holder = NSMenuItem(), edit = NSMenu(title: "Edit")
        for (t, s, k) in [("Undo", "undo:", "z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
            edit.addItem(withTitle: t, action: Selector((s)), keyEquivalent: k)
        }
        holder.submenu = edit; main.addItem(holder); NSApp.mainMenu = main
    }

    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems()
        func add(_ t: String, _ a: Selector, on: Bool = false, to: NSMenu? = nil, value: Any? = nil) {
            let i = NSMenuItem(title: t, action: a, keyEquivalent: ""); i.target = self; i.state = on ? .on : .off; i.representedObject = value; (to ?? m).addItem(i)
        }
        func sub(_ t: String) -> NSMenu { let i = NSMenuItem(title: t, action: nil, keyEquivalent: ""), s = NSMenu(); i.submenu = s; m.addItem(i); return s }
        add((pet.present ? "Hide Mishti" : "Call Mishti") + "  (\(Self.shortcuts[shortcut].name))", #selector(togglePet))
        add("Talk to Mishti  (⌃⌥M)", #selector(talk))
        add("What She Remembers…", #selector(showMemory))
        m.addItem(.separator())
        let size = sub("Size")
        for (n, v) in [("Small", 0.75), ("Medium", 1.0), ("Large", 1.35)] { add(n, #selector(setSize(_:)), on: pet.scale == v, to: size, value: v) }
        let k = sub("Call/Hide Shortcut")
        for (i, c) in Self.shortcuts.enumerated() { add(i == 0 ? "\(c.name) (replaces Select All)" : c.name, #selector(setShortcut(_:)), on: shortcut == i, to: k, value: i) }
        let b = sub("Brain")
        for k in BrainMode.allCases { add(k.title, #selector(setBrain(_:)), on: brain.mode == k, to: b, value: k.rawValue) }
        b.addItem(.separator())
        add("Use Less of My Claude Plan (slower)", #selector(toggleLighter), on: brain.lighter, to: b)
        add("Quiet Mode", #selector(toggleQuiet), on: pet.quiet)
        add("Open at Login", #selector(toggleLogin), on: SMAppService.mainApp.status == .enabled)
        m.addItem(.separator())
        add("Quit Mishti", #selector(quit))
    }
    @objc func togglePet() { pet.toggle() }
    @objc func setShortcut(_ i: NSMenuItem) { shortcut = i.representedObject as! Int }
    @objc func talk() { if !(pet.chat.visible && pet.chat.focused) { pet.openChat() } }
    @objc func setSize(_ i: NSMenuItem) { pet.scale = i.representedObject as! Double }
    @objc func setBrain(_ i: NSMenuItem) { brain.mode = BrainMode(rawValue: i.representedObject as! String)!; brain.reset() }
    @objc func toggleLighter() { brain.lighter.toggle() }
    @objc func toggleQuiet() { pet.quiet.toggle() }
    @objc func toggleLogin() {
        do { if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() } }
        catch { pet.say("macOS wouldn't let me change that.", .sad) }
    }
    @objc func quit() { NSApp.terminate(nil) }
    @objc func showMemory() {
        let f = DateFormatter(); f.dateStyle = .medium; f.timeStyle = .short
        let s = memory.store, a = NSAlert()
        a.messageText = "What Mishti remembers"
        a.informativeText = (s.facts.isEmpty ? "Nothing yet." : s.facts.map { "• \($0)" }.joined(separator: "\n"))
            + (s.reminders.isEmpty ? "" : "\n\nReminders\n" + s.reminders.sorted { $0.at < $1.at }.map { "• \(f.string(from: $0.at)): \($0.say)" }.joined(separator: "\n"))
        a.addButton(withTitle: "Done"); a.addButton(withTitle: "Forget Everything")
        NSApp.activate()
        guard a.runModal() == .alertSecondButtonReturn else { return }
        let c = NSAlert(); c.messageText = "Forget everything?"; c.informativeText = "This deletes her memories, reminders and chat history. It can't be undone."
        c.addButton(withTitle: "Cancel"); c.addButton(withTitle: "Forget")
        if c.runModal() == .alertSecondButtonReturn { memory.forgetEverything(); brain.reset(); pet.say("Who are you?", .surprised) }
    }
}
