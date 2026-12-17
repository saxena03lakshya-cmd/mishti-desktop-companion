import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

struct Reply { var say: String; var mood: Mood = .neutral; var facts: [String] = []; var reminders: [Reminder] = []; var cancel: [Int] = []; var forget: [Int] = [] }

enum BrainMode: String, CaseIterable {
    case auto, apple, claude, offline
    var title: String {
        switch self {
        case .auto: return "Automatic (on-device if available, otherwise Claude)"
        case .apple: return "On this Mac only (Apple Intelligence)"
        case .claude: return "Claude (uses your Claude Code login)"
        case .offline: return "No AI (reminders and simple replies)"
        }
    }
}

final class Brain {
    var mode: BrainMode {
        get { BrainMode(rawValue: UserDefaults.standard.string(forKey: "brain") ?? "") ?? .auto }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "brain") }
    }
    let memory: Memory
    private let session = ClaudeSession()
    /// Sonnet starts answering in about half the time; Haiku uses less of the plan.
    var lighter: Bool { get { UserDefaults.standard.bool(forKey: "lighter") } set { UserDefaults.standard.set(newValue, forKey: "lighter"); session.stop() } }
    private var useApple: Bool { mode == .apple || (mode == .auto && Self.appleAvailable) }

    /// Gets Claude ready while the user is still typing.
    func warmUp() {
        guard !useApple, mode != .offline, let p = Self.claudePath else { return }
        DispatchQueue.global(qos: .userInitiated).async { self.session.warm(path: p, model: self.lighter ? "haiku" : "sonnet", system: Self.persona) }
    }
    /// Drops the running conversation, so forgotten things are really gone.
    func reset() { session.stop() }
    init(memory: Memory) { self.memory = memory }

    static var appleAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(macOS 26, *) { return SystemLanguageModel.default.isAvailable }
        #endif
        return false
    }
    static let claudePath: String? = ["\(NSHomeDirectory())/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
        .first { FileManager.default.isExecutableFile(atPath: $0) }

    private static func stamp() -> DateFormatter {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd'T'HH:mm"; return f
    }

    static let persona = """
        You are Mishti, a tiny girl with a pink fluffy hair and a leaf sprout on her head who lives on the user's Mac desktop. You stand on their windows, get bored, hide behind things, and judge them a little. Voice: deadpan, dry, brief, secretly caring. When something really matters to the user, be sincere. Use their language: English, Hindi or Hinglish. Never claim to have done things on the computer; you can only talk, remember and remind.
        Reply ONLY with one JSON object and nothing else:
        {"say":"your reply, under 25 words unless they ask a real question, then up to 60","mood":"neutral|happy|annoyed|surprised|sleepy|sad|smug","remember":["new durable facts about the user, third person, absolute dates; usually empty"],"reminders":[{"at":"YYYY-MM-DDTHH:MM","say":"what you will say to them at that time"}],"cancel":[numbers of listed reminders to remove],"forget":[numbers of listed facts that are now wrong]}
        Cancel a reminder ONLY when they explicitly ask you to, or explicitly say that same event is done or called off, and say in your reply that you removed it. Never cancel on a guess; ask instead.
        Create a reminder when they ask for one, or mention a dated event worth following up. For an event, choose a time shortly before it. If no time was given, use 09:00 that day. Never repeat a reminder that is already listed.
        Each message starts with a [Context] block from the app, then the user's words after [Message]. Never mention the block. Always write "say" first.
        """

    /// What she needs to know right now; sent with each message.
    func context(app: String?, history: Bool) -> String {
        let f = Self.stamp(), day = DateFormatter(); day.locale = Locale(identifier: "en_US_POSIX"); day.dateFormat = "EEEE"
        let s = memory.store, now = Date()
        func numbered(_ l: [String]) -> String { l.enumerated().map { "\($0.offset + 1)) \($0.element)" }.joined(separator: "; ") }
        return """
        Now: \(f.string(from: now)), \(day.string(from: now)).\(app.map { " The app they have open: \($0)." } ?? "")
        What you remember: \(s.facts.isEmpty ? "nothing yet" : numbered(s.facts))
        Reminders already set: \(s.reminders.isEmpty ? "none" : numbered(s.reminders.map { "\(f.string(from: $0.at)) \($0.say)" }))
        \(history ? "Earlier chat:\n" + s.turns.suffix(10).map { "User: \($0.user)\nYou: \($0.reply)" }.joined(separator: "\n") : "")
        """
    }

    static func parse(_ raw: String) -> Reply? {
        guard let a = raw.firstIndex(of: "{"), let b = raw.lastIndex(of: "}"), a < b,
              let o = try? JSONSerialization.jsonObject(with: Data(raw[a...b].utf8)) as? [String: Any],
              let say = o["say"] as? String, !say.isEmpty else { return nil }
        let f = stamp()
        let rem = (o["reminders"] as? [[String: Any]] ?? []).compactMap { r -> Reminder? in
            guard let t = r["at"] as? String, let d = f.date(from: String(t.prefix(16))), d > Date(), let s = r["say"] as? String else { return nil }
            return Reminder(at: d, say: s)
        }
        return Reply(say: say, mood: Mood(rawValue: o["mood"] as? String ?? "") ?? .neutral, facts: o["remember"] as? [String] ?? [], reminders: rem,
                     cancel: o["cancel"] as? [Int] ?? [], forget: o["forget"] as? [Int] ?? [])
    }

    /// Always produces a reply; falls back to the offline one when the chosen AI fails.
    func ask(_ text: String, app: String?, onPartial: ((String) -> Void)? = nil) async -> Reply {
        var reply: Reply?, failure: String?
        if useApple {
            if Self.appleAvailable { reply = await apple(text, Self.persona + "\n[Context]\n" + context(app: app, history: true)) } else { failure = "Apple Intelligence is switched off, so I'm only half awake." }
        } else if mode != .offline {
            if let p = Self.claudePath { reply = await claude(p, text, app, onPartial); if reply == nil { failure = "I couldn't reach Claude. Offline brain it is." } }
            else { failure = "I can't find Claude on this Mac." }
        }
        var out = reply ?? offline(text)
        if reply == nil {
            if let r = localReminder(in: text) { out.reminders = [r] }
            if let failure { out.say = out.reminders.isEmpty ? failure : "\(failure) I did save the reminder." }
        }
        memory.drop(reminders: out.cancel, facts: out.forget)
        memory.add(turn: Turn(user: text, reply: out.say), facts: out.facts, reminders: out.reminders)
        return out
    }

    private func offline(_ text: String) -> Reply {
        let l = text.lowercased()
        func has(_ w: String...) -> Bool { w.contains { l.contains($0) } }
        if let r = localReminder(in: text) {
            let f = DateFormatter(); f.dateStyle = .medium; f.timeStyle = .short
            return Reply(say: "Fine. \(f.string(from: r.at)). I'll remember, since you won't.", mood: .smug)
        }
        if has("thank") { return Reply(say: "Don't make it weird.", mood: .happy) }
        if has("got the job", "passed", "won", "finished") { return Reply(say: "I'm not surprised. I'm a little proud.", mood: .happy) }
        if has("sad", "tired", "stress", "bad day") { return Reply(say: "Sit. Drink water. I'll stand here and be small near you.", mood: .sad) }
        if has("hi", "hello", "hey") { return Reply(say: "Oh. You again. Good.", mood: .neutral) }
        return Reply(say: ["Hm.", "Noted. Judged, too.", "I'd say more, but my AI is off.", "Interesting. To you."].randomElement()!, mood: .neutral)
    }

    private func apple(_ text: String, _ prompt: String) async -> Reply? {
        #if canImport(FoundationModels)
        if #available(macOS 26, *) {
            guard let r = try? await LanguageModelSession(instructions: prompt).respond(to: text) else { return nil }
            if var parsed = Self.parse(r.content) {
                if parsed.reminders.isEmpty, let l = localReminder(in: text) { parsed.reminders = [l] }
                return parsed
            }
            return r.content.contains("{") ? nil : Reply(say: r.content)
        }
        #endif
        return nil
    }

    private func claude(_ path: String, _ text: String, _ app: String?, _ onPartial: ((String) -> Void)?) async -> Reply? {
        let fresh = session.warm(path: path, model: lighter ? "haiku" : "sonnet", system: Self.persona)
        guard let raw = await session.send("[Context]\n\(context(app: app, history: fresh))\n[Message]\n\(text)", onPartial: onPartial) else { return nil }
        let plain = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return Self.parse(raw) ?? (plain.isEmpty || plain.contains("{") ? nil : Reply(say: plain))
    }
}
