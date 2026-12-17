import SceneKit

final class PetView: SCNView {
    weak var pet: Pet?
    private var downAt = CGPoint.zero, dragging = false
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override func mouseDown(with e: NSEvent) { downAt = NSEvent.mouseLocation; dragging = false }
    override func mouseDragged(with e: NSEvent) {
        let m = NSEvent.mouseLocation
        if !dragging && hypot(m.x - downAt.x, m.y - downAt.y) > 5 { dragging = true; pet?.grab() }
    }
    override func mouseUp(with e: NSEvent) { if dragging { pet?.letGo() } else { pet?.clicked() }; dragging = false }
    override func rightMouseDown(with e: NSEvent) { if let m = pet?.menu { NSMenu.popUpContextMenu(m, with: e, for: self) } }
}

/// Where she is, what she is doing, and how that looks.
final class Pet {
    enum Support: Equatable { case floor, window(CGWindowID) }
    enum State: Equatable {
        case idle, walk(CGFloat), hiding, jump, held, fall, sleep
        case peek(CGWindowID, right: Bool)   // looking out from behind a window's side
    }
    let character = Character(), world = World(), bubble = SpeechBubble(), chat = ChatBar()
    let panel: OverlayPanel, view: PetView
    var menu: NSMenu?
    var brain: Brain!, memory: Memory!

    private(set) var state = State.idle, support = Support.floor
    private(set) var pos = CGPoint(x: 600, y: 0)     // her feet, in screen points
    private var lastRect = CGRect.zero
    private var t: Float = 0, stateTime: Float = 0, nextAct: Float = 3
    private var pose = Pose(), goal = Pose(), sink: Float = 0, sinkGoal: Float = 0
    private var mood = Mood.neutral, moodUntil: Float = 0
    private var blinkAt: Float = 2, gaze = CGPoint.zero, wander = CGPoint.zero, wanderAt: Float = 0
    private var velocity = CGVector.zero, jumpFrom = CGPoint.zero, jumpTo = CGPoint.zero, jumpSupport = Support.floor
    private var speechUntil: Float = 0, talkUntil: Float = 0, waveUntil: Float = 0, sticky = false
    private var thinking = false, queue: [String] = [], dots = -1, partial: String?, shown: String?, petting: CGFloat = 0, lastMouse = CGPoint.zero, cooldown: [String: Float] = [:]
    private var clipEdge: CGFloat?, clipRight = true
    private var last = ProcessInfo.processInfo.systemUptime

    var quiet: Bool { get { UserDefaults.standard.bool(forKey: "quiet") } set { UserDefaults.standard.set(newValue, forKey: "quiet") } }
    var scale: CGFloat {
        get { let s = UserDefaults.standard.double(forKey: "scale"); return s == 0 ? 1 : s }
        set { UserDefaults.standard.set(newValue, forKey: "scale"); resize() }
    }
    private var H: CGFloat { 280 * scale }
    private var W: CGFloat { 260 * scale }
    private var unit: CGFloat { H / CGFloat(Character.viewHeight) }     // points per world unit
    private var tall: CGFloat { 2.1 * unit }
    private var busy: Bool { chat.visible || thinking || bubble.visible }

    init() {
        panel = OverlayPanel(size: NSSize(width: 250, height: 250))
        view = PetView(frame: NSRect(x: 0, y: 0, width: 250, height: 250))
        view.scene = character.scene; view.pointOfView = character.camera
        view.backgroundColor = .clear; view.antialiasingMode = .multisampling4X
        view.autoenablesDefaultLighting = false
        view.preferredFramesPerSecond = 30
        view.autoresizingMask = [.width, .height]
        panel.contentView = view; view.pet = self
        chat.onSend = { [weak self] in self?.send($0) }
        chat.onClose = { [weak self] in guard let self else { return }; self.nextAct = 5; self.speechUntil = max(self.speechUntil, self.t + 6) }
        bubble.onClick = { [weak self] in if self?.thinking == false { self?.endSpeech() } }
        let s = NSScreen.main!.visibleFrame
        pos = CGPoint(x: s.maxX - 320, y: s.minY)
        resize(); panel.ignoresMouseEvents = true
        sink = 2.6
    }
    func start() { panel.orderFrontRegardless() }
    private func resize() { panel.setContentSize(NSSize(width: W, height: H)) }

    // MARK: Calling her and sending her away
    private(set) var away = false
    private var leaving = false
    var present: Bool { !away && !leaving }

    func toggle() { if present { leave() } else { come() } }

    /// Pops up near the cursor, with the chat ready unless she only has something to say.
    func come(chat open: Bool = true) {
        guard !present else { return }
        if away {
            let m = NSEvent.mouseLocation, s = world.screen(at: m).visibleFrame
            pos = CGPoint(x: min(s.maxX - 90 * scale, max(s.minX + 90 * scale, m.x)), y: s.minY)
            support = .floor; lastRect = .zero; sink = 2.6; pose = Pose()
        }
        away = false; leaving = false; clipEdge = nil
        enter(.idle); nextAct = 8; waveUntil = t + 1.8; setMood(.happy, 2)
        last = ProcessInfo.processInfo.systemUptime
        place(); panel.orderFrontRegardless()
        if open { openChat(); setMood(.happy, 2) }
    }
    /// Ducks out of sight, then stops drawing and lets Claude close.
    func leave() {
        guard present else { return }
        leaving = true; clipEdge = nil; waveUntil = 0
        enter(.idle); chat.close(); endSpeech()
    }

    // MARK: Interaction
    func clicked() {
        stateTime = 0
        if state == .sleep || state == .hiding || isPeeking { comeOut() }
        // A chat that lost the keyboard (text left in it) gets it back instead of closing
        if chat.visible && chat.focused { chat.close() } else { openChat() }
    }
    func openChat() {
        if !present { come(); return }
        if state == .hiding || state == .sleep || isPeeking { comeOut() }
        if case .walk = state { enter(.idle) }
        chat.open(); brain.warmUp(); setMood(.neutral, 1)
    }
    func grab() { chat.close(); clipEdge = nil; enter(.held); setMood(.annoyed, 3); if ready("grab", 40) { say(["Hey. Put me down.", "I have legs, you know.", "Unhand me."].randomElement()!, .annoyed) } }
    func letGo() { velocity = .zero; enter(.fall) }

    func send(_ text: String) {
        // Anything typed while she is thinking waits its turn
        if thinking { queue.append(text); return }
        thinking = true; talkUntil = 0; dots = -1; partial = nil; shown = nil
        let app = NSWorkspace.shared.frontmostApplication?.localizedName
        Task { @MainActor in
            let r = await brain.ask(text, app: app) { s in DispatchQueue.main.async { if self.thinking { self.partial = s } } }
            thinking = false; partial = nil
            if away { queue = []; brain.reset() }
            say(r.say, r.mood)
            speechUntil += 6
            if !queue.isEmpty { let next = queue.joined(separator: "\n"); queue = []; try? await Task.sleep(nanoseconds: UInt64(max(3, Double(r.say.count) * 0.06) * 1e9)); send(next) }
        }
    }
    func say(_ text: String, _ m: Mood = .neutral, sticky: Bool = false) {
        guard present else { return }
        bubble.show(text); self.sticky = sticky
        speechUntil = t + max(3.5, Float(text.count) * 0.085 + 2); talkUntil = t + min(4, Float(text.count) * 0.045)
        setMood(m, speechUntil - t)
    }
    private func endSpeech() { bubble.hide(); sticky = false; talkUntil = 0 }
    private func setMood(_ m: Mood, _ secs: Float) { mood = m; moodUntil = t + secs }
    private func ready(_ key: String, _ gap: Float) -> Bool {
        if quiet && key != "grab" { return false }
        if let c = cooldown[key], t < c { return false }
        cooldown[key] = t + gap; return true
    }
    func remind(_ r: Reminder) { come(chat: false); if state != .idle && state != .held && state != .fall { comeOut() }; waveUntil = t + 3; say(r.say, .smug, sticky: true) }
    func greet(_ s: String) { waveUntil = t + 2.5; say(s, .happy) }
    func appOpened(_ name: String) {
        guard present, !busy, state == .idle, t > 30, Float.random(in: 0...1) < 0.35, ready("app", 600) else { return }
        let l = name.lowercased()
        let line: String? = l.contains("xcode") || l.contains("code") || l.contains("terminal") || l.contains("eclipse") ? "Ah. Semicolons."
            : l.contains("figma") || l.contains("photoshop") || l.contains("canva") ? "Move it two pixels left. No. My left."
            : l.contains("word") || l.contains("pages") || l.contains("notes") ? "Writing something? I'll read over your shoulder."
            : l.contains("music") || l.contains("spotify") ? "Play something a plant would like."
            : l.contains("chrome") || l.contains("safari") ? "One tab. Let's see how long that lasts." : nil
        if let line { say(line, .smug) }
    }

    // MARK: States
    private var isPeeking: Bool { if case .peek = state { return true }; return false }
    private func enter(_ s: State) { state = s; stateTime = 0; if s != .hiding { sinkGoal = 0 } }
    private func comeOut() {
        if case let .peek(id, right) = state, let w = world.window(id) {
            clipEdge = nil; pos.x = right ? w.rect.maxX + W * 0.3 : w.rect.minX - W * 0.3
            enter(.fall); return
        }
        enter(.idle); nextAct = 6
    }
    private func jump(to p: CGPoint, _ s: Support) { jumpFrom = pos; jumpTo = p; jumpSupport = s; enter(.jump) }

    private func decide() {
        let s = world.screen(at: pos).visibleFrame
        let idleFor = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        if idleFor > 240 { enter(.sleep); return }
        let (lo, hi) = range()
        let roll = Float.random(in: 0...1)
        let perches = world.perches(near: pos, height: tall)
        let sides = world.windows.prefix(3).filter { $0.rect.maxX + 120 < s.maxX || $0.rect.minX - 120 > s.minX }
        if roll < 0.34, hi - lo > 80 {
            enter(.walk(min(hi, max(lo, pos.x + CGFloat.random(in: 90...420) * (Bool.random() ? 1 : -1)))))
        } else if roll < 0.52, let w = perches.randomElement(), support != .window(w.id) {
            let x = min(w.rect.maxX - 50, max(w.rect.minX + 50, CGFloat.random(in: w.rect.minX...w.rect.maxX)))
            jump(to: CGPoint(x: x, y: w.rect.maxY), .window(w.id))
        } else if roll < 0.60, support != .floor {
            let left = pos.x - lo < hi - pos.x
            let x = min(s.maxX - 70, max(s.minX + 70, (left ? lo : hi) + (left ? -90 : 90)))
            jump(to: CGPoint(x: x, y: s.minY), .floor)
        } else if roll < 0.74 {
            enter(.hiding)
        } else if roll < 0.84, support == .floor, let w = sides.randomElement() {
            let right = w.rect.maxX + 120 < s.maxX
            let y = min(w.rect.maxY - tall, max(w.rect.minY, w.rect.midY - tall / 2))
            if !world.covered(CGPoint(x: right ? w.rect.maxX - 3 : w.rect.minX + 3, y: y + tall * 0.7), above: w.id) {
                clipEdge = right ? w.rect.maxX : w.rect.minX; clipRight = right
                pos = CGPoint(x: clipEdge! + (right ? -1 : 1) * 90 * scale, y: y); enter(.peek(w.id, right: right))
            }
        } else if roll < 0.90 { waveUntil = t + 2 } else if ready("bored", 900) {
            say(["I counted your icons. Twice.", "I'm not bored. I'm observing.", "Water. Drink some.", "Blink. You forgot again."].randomElement()!, .neutral)
        }
    }

    private func range() -> (CGFloat, CGFloat) {
        if case let .window(id) = support, let w = world.window(id) { return (w.rect.minX + 35, w.rect.maxX - 35) }
        let s = world.screen(at: pos).visibleFrame
        return (s.minX + 60 * scale, s.maxX - 60 * scale)
    }

    // MARK: Frame update
    private var skip = false
    func tick() {
        if away { return }
        // Half rate while she is just standing there and the cursor is far away
        skip.toggle()
        let m = NSEvent.mouseLocation, calm = (state == .idle || state == .sleep) && !busy && waveUntil < t && hypot(m.x - pos.x, m.y - pos.y) > 620
        if calm && skip { return }
        let now = ProcessInfo.processInfo.systemUptime, dt = Float(min(0.1, now - last)); last = now
        step(dt: dt, mouse: NSEvent.mouseLocation)
    }

    func step(dt: Float, mouse: CGPoint) {
        t += dt; stateTime += dt
        let d = CGFloat(dt)
        let attached = { if case .window = support { return true }; return isPeeking }()
        world.refresh(every: attached ? 0.04 : 0.3)
        goal = Pose()

        // Stay attached to whatever she is standing on
        if [.idle, .hiding, .sleep].contains(state) || { if case .walk = state { return true }; return false }() {
            switch support {
            case .floor: pos.y += (world.screen(at: pos).visibleFrame.minY - pos.y) * min(1, d * 12)
            case let .window(id):
                if let w = world.window(id), !world.covered(CGPoint(x: pos.x, y: w.rect.maxY - 4), above: id),
                   w.rect.maxY + tall * 0.6 < world.screen(at: pos).visibleFrame.maxY {
                    if lastRect != .zero { pos.x += w.rect.minX - lastRect.minX }
                    pos.y = w.rect.maxY; lastRect = w.rect
                    if pos.x < w.rect.minX - 5 || pos.x > w.rect.maxX + 5 { velocity = .zero; enter(.fall) }
                    let close = CGPoint(x: w.rect.minX + 20, y: w.rect.maxY - 18)
                    if hypot(mouse.x - close.x, mouse.y - close.y) < 26, ready("close", 45) { waveUntil = t + 2; say("Don't you dare. I live here.", .surprised) }
                } else { velocity = .zero; enter(.fall); setMood(.surprised, 1.5) }
            }
        }

        switch state {
        case .idle:
            if !busy && waveUntil < t { nextAct -= dt; if nextAct <= 0 { nextAct = .random(in: 6...15); decide() } }
        case let .walk(x):
            let dir: CGFloat = x > pos.x ? 1 : -1
            pos.x += dir * 62 * scale * d
            goal.bodyYaw = Float(dir) * 1.15; goal.stride = 1; pose.step += dt * 9.5
            if abs(x - pos.x) < 3 || stateTime > 12 || busy { enter(.idle) }
        case .hiding:
            // Down, a long peek with only the sprout showing, then up
            sinkGoal = stateTime < 5 ? 1.92 : stateTime < 7.5 ? 1.25 : 0
            if stateTime > 8.2 || busy { comeOut(); if ready("hide", 500) && !busy { say("You didn't see me. Say it.", .smug) } }
        case let .peek(id, right):
            guard let w = world.window(id), stateTime < 11 else { comeOut(); break }
            clipEdge = right ? w.rect.maxX : w.rect.minX
            let s: CGFloat = right ? 1 : -1
            let out = stateTime < 9.5 ? smooth(0.3, 1.6, stateTime) : 1 - smooth(9.5, 10.6, stateTime)
            pos.x = clipEdge! + s * (CGFloat(out) * 108 - 90) * scale
            if lastRect != .zero && lastRect.size == w.rect.size { pos.y += w.rect.minY - lastRect.minY }
            lastRect = w.rect
            goal.lean = Float(-s) * 0.2; goal.headRoll = Float(-s) * 0.12
        case .jump:
            let dur: Float = 0.75, pre: Float = 0.22
            if stateTime < pre { goal.squash = 0.82 } else {
                let k = CGFloat(min(1, (stateTime - pre) / dur))
                let arc = 4 * k * (1 - k) * (70 + abs(jumpTo.y - jumpFrom.y) * 0.22)
                pos = CGPoint(x: jumpFrom.x + (jumpTo.x - jumpFrom.x) * k, y: jumpFrom.y + (jumpTo.y - jumpFrom.y) * k + arc)
                goal.squash = 1.08; goal.armL = 1.7; goal.armR = 1.7; goal.bodyYaw = jumpTo.x > jumpFrom.x ? 0.5 : -0.5
                if k >= 1 { land(jumpSupport) }
            }
        case .held:
            let vx = Float((mouse.x - lastMouse.x) / max(d, 0.001))
            pos = CGPoint(x: mouse.x, y: mouse.y - 1.45 * unit)
            goal.lean = simd_clamp(vx * 0.0006, -0.5, 0.5); goal.armL = 1.9; goal.armR = 1.9; goal.stride = 0.5; pose.step += dt * 8
            moodUntil = max(moodUntil, t + 0.3)
        case .fall:
            velocity.dy -= 2200 * d
            let from = pos.y; pos.y += velocity.dy * d
            goal.armL = 2.2; goal.armR = 2.2; goal.squash = 1.06
            let s = world.screen(at: CGPoint(x: pos.x, y: max(pos.y, from))).visibleFrame
            for w in world.perches(near: CGPoint(x: pos.x, y: from), height: tall * 0.6)
            where from >= w.rect.maxY && pos.y <= w.rect.maxY && pos.x > w.rect.minX && pos.x < w.rect.maxX {
                pos.y = w.rect.maxY; land(.window(w.id)); break
            }
            if state == .fall, pos.y <= s.minY { pos.y = s.minY; pos.x = min(s.maxX - 50, max(s.minX + 50, pos.x)); land(.floor) }
        case .sleep:
            goal.headPitch = 0.28; goal.headRoll = 0.16 + sin(t * 1.1) * 0.03
            setMood(.sleepy, 0.3)
            if CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) < 1.5 && stateTime > 3 {
                comeOut(); setMood(.surprised, 1); if ready("wake", 900) { say("I wasn't asleep. I was guarding.", .smug) }
            }
        }

        // Attention: the cursor when it is near, otherwise whatever is interesting
        let eye = CGPoint(x: pos.x, y: pos.y + 1.3 * unit)
        let dx = mouse.x - eye.x, dy = mouse.y - eye.y, dist = hypot(dx, dy)
        var look = wander
        if chat.visible && !thinking { look = CGPoint(x: chat.panel.frame.midX > pos.x ? 0.45 : -0.45, y: 0) }
        else if thinking { look = CGPoint(x: 0.5, y: 0.7) }
        else if dist < 620 { look = CGPoint(x: max(-1, min(1, dx / 260)), y: max(-1, min(1, dy / 260))) }
        if t > wanderAt { wanderAt = t + .random(in: 1.5...5); wander = CGPoint(x: .random(in: -0.8...0.8), y: .random(in: -0.3...0.4)) }
        if state != .sleep {
            gaze.x += (look.x - gaze.x) * min(1, d * 12); gaze.y += (look.y - gaze.y) * min(1, d * 12)
            goal.headYaw += Float(look.x) * 0.6 - goal.bodyYaw * 0.25; goal.headPitch += Float(-look.y) * 0.28
            goal.headRoll += thinking ? 0.12 : 0
        }

        // Stroking her head makes her happy
        let over = hit(mouse)
        if over && mouse.y > pos.y + 1.25 * unit && state != .held { petting += min(40, hypot(mouse.x - lastMouse.x, mouse.y - lastMouse.y)) }
        petting = max(0, petting - 130 * d)
        if petting > 380 { petting = 200; setMood(.happy, 2.5); goal.headRoll += 0.1; if ready("pet", 120) && !busy { say(["Acceptable.", "…Continue.", "Mind the leaf."].randomElement()!, .happy) } }
        lastMouse = mouse
        if state != .held && panel.ignoresMouseEvents == over { panel.ignoresMouseEvents = !over }

        if waveUntil > t { goal.armR = 2.35 + sin(t * 13) * 0.28 }
        goal.squash *= 1 + sin(t * 2.1) * 0.008       // breathing
        if !present { if bubble.visible { bubble.hide() } }
        else if thinking, let p = partial {
            if p != shown { shown = p; bubble.show(p); talkUntil = t + 0.3 }
        } else if thinking {
            let n = Int(t * 2.5) % 3
            if n != dots { dots = n; bubble.show(["●  ○  ○", "○  ●  ○", "○  ○  ●"][n]) }
        } else if bubble.visible && !sticky && !chat.visible && t > speechUntil { bubble.hide() }   // replies stay while the chat is open
        if t > moodUntil { mood = .neutral }

        // Ease towards the goal pose
        func ease(_ k: WritableKeyPath<Pose, Float>, _ rate: Float) { pose[keyPath: k] += (goal[keyPath: k] - pose[keyPath: k]) * min(1, dt * rate) }
        ease(\.headYaw, 8); ease(\.headPitch, 8); ease(\.headRoll, 7); ease(\.bodyYaw, 8); ease(\.lean, 9)
        ease(\.armL, 12); ease(\.armR, 14); ease(\.squash, 16); ease(\.stride, 10)
        if leaving { sinkGoal = 2.6; nextAct = 9 }
        sink += (sinkGoal - sink) * min(1, dt * (leaving ? 9 : 5))
        if leaving && sink > 2.5 {
            leaving = false; away = true; panel.ignoresMouseEvents = true; panel.orderOut(nil)
            if !thinking { brain.reset() }
        }

        if t > blinkAt + 0.16 { blinkAt = t + .random(in: 1.8...5.5) }
        let blink = t > blinkAt ? CGFloat(1 - abs((t - blinkAt) / 0.08 - 1)) : 0
        let talk = t < talkUntil ? CGFloat(abs(sin(t * 15)) * 0.7 + 0.2) : 0
        character.setFace(mood, blink: blink * 1.2, gaze: gaze, talking: talk)
        character.apply(pose, dt: dt)
        place()
    }

    private func land(_ s: Support) {
        support = s; lastRect = .zero; velocity = .zero; pose.squash = 0.72; enter(.idle); nextAct = .random(in: 5...10)
    }

    /// True when the cursor is on her (or within a few points of her), tested against the real 3D model,
    /// so clicks on her hair, hem and hands are never lost to the window behind her.
    private static let hitOptions: [SCNHitTestOption: Any] = [.searchMode: SCNHitTestSearchMode.any.rawValue, .ignoreHiddenNodes: true]
    private func hit(_ m: CGPoint) -> Bool {
        if let e = clipEdge, clipRight ? m.x < e : m.x > e { return false }
        let f = panel.frame
        guard f.insetBy(dx: -6, dy: -6).contains(m) else { return false }
        let p = CGPoint(x: m.x - f.minX, y: m.y - f.minY), r: CGFloat = 5
        for o in [CGPoint.zero, CGPoint(x: r, y: 0), CGPoint(x: -r, y: 0), CGPoint(x: 0, y: r), CGPoint(x: 0, y: -r)]
        where !view.hitTest(CGPoint(x: p.x + o.x, y: p.y + o.y), options: Self.hitOptions).isEmpty { return true }
        return false
    }

    private func move(_ w: NSWindow, _ p: NSPoint) {
        if abs(w.frame.minX - p.x) > 0.25 || abs(w.frame.minY - p.y) > 0.25 { w.setFrameOrigin(p) }
    }

    private func place() {
        var ox = pos.x - W / 2
        if let e = clipEdge { ox = clipRight ? e : e - W }
        character.root.position = SCNVector3(CGFloat((pos.x - (ox + W / 2)) / unit), CGFloat(-sink), 0)
        move(panel, NSPoint(x: ox, y: pos.y - 0.05 * unit))
        let s = world.screen(at: pos).visibleFrame
        let rightSide = pos.x + 0.8 * unit + ChatBar.size.width < s.maxX
        func side(_ w: CGFloat) -> CGFloat { rightSide ? pos.x + 0.72 * unit : pos.x - 0.72 * unit - w }
        func clampY(_ y: CGFloat, _ h: CGFloat) -> CGFloat { min(s.maxY - h, max(s.minY, y)) }
        if chat.visible { move(chat.panel, NSPoint(x: side(ChatBar.size.width), y: clampY(pos.y + 0.45 * unit, 66))) }
        if bubble.visible {
            let base = pos.y + (chat.visible ? 0.45 * unit + 54 : 1.15 * unit)
            move(bubble.panel, NSPoint(x: side(bubble.size.width), y: clampY(base, bubble.size.height)))
        }
    }

    #if DEBUG_TOUR
    func force(_ s: State) { enter(s) }
    func forceJump(to w: Win) { jump(to: CGPoint(x: w.rect.midX, y: w.rect.maxY), .window(w.id)) }
    func forcePeek(_ w: Win, right: Bool) { clipEdge = right ? w.rect.maxX : w.rect.minX; clipRight = right; pos.y = w.rect.midY - tall / 2; enter(.peek(w.id, right: right)) }
    #endif
}
