import Foundation

struct Reminder: Codable, Equatable { var at: Date; var say: String }
struct Turn: Codable { var user: String; var reply: String }
struct Store: Codable { var facts: [String] = []; var reminders: [Reminder] = []; var turns: [Turn] = [] }

final class Memory {
    static let folder: URL = {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Mishti")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return u
    }()
    let file: URL
    private(set) var store = Store()

    init(file: URL = Memory.folder.appendingPathComponent("memory.json")) {
        self.file = file
        guard let d = try? Data(contentsOf: file) else { return }
        if let s = try? JSONDecoder().decode(Store.self, from: d) { store = s }
        else { try? FileManager.default.moveItem(at: file, to: file.appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970))")) }
    }
    private func save() {
        guard let d = try? JSONEncoder().encode(store) else { return }
        try? d.write(to: file, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
    func add(turn: Turn, facts: [String], reminders: [Reminder]) {
        store.turns = (store.turns + [turn]).suffix(30)
        for f in facts where !store.facts.contains(where: { $0.caseInsensitiveCompare(f) == .orderedSame }) { store.facts.append(f) }
        store.facts = store.facts.suffix(80)
        store.reminders += reminders.filter { !store.reminders.contains($0) }
        save()
    }
    /// Removes entries by the 1-based numbers shown to the AI.
    func drop(reminders r: [Int], facts f: [Int]) {
        guard !r.isEmpty || !f.isEmpty else { return }
        store.reminders = store.reminders.enumerated().filter { !r.contains($0.offset + 1) }.map(\.element)
        store.facts = store.facts.enumerated().filter { !f.contains($0.offset + 1) }.map(\.element)
        save()
    }
    func takeDue(_ now: Date = Date()) -> Reminder? {
        guard let i = store.reminders.indices.filter({ store.reminders[$0].at <= now }).min(by: { store.reminders[$0].at < store.reminders[$1].at }) else { return nil }
        let r = store.reminders.remove(at: i); save(); return r
    }
    func forgetEverything() { store = Store(); save() }
}

/// Finds "tomorrow at 11", "in 20 minutes" and similar without any AI.
func localReminder(in text: String, now: Date = Date()) -> Reminder? {
    let low = text.lowercased()
    var when: Date?
    if let m = low.range(of: #"in (an?|\d+) (minute|min|hour|hr|day)s?"#, options: .regularExpression) {
        let p = low[m].split(separator: " "), n = Double(p[1]) ?? 1
        when = now.addingTimeInterval(n * (p[2].hasPrefix("m") ? 60 : p[2].hasPrefix("h") ? 3600 : 86400))
    } else if low.range(of: #"tomorrow|tonight|\bat \d|monday|tuesday|wednesday|thursday|friday|saturday|sunday"#, options: .regularExpression) != nil,
              let det = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) {
        when = det.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))?.date
        if let w = when, low.range(of: #"\d"#, options: .regularExpression) == nil, !low.contains("tonight") {
            when = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: w)
        }
    }
    guard let w = when, w > now else { return nil }
    return Reminder(at: w, say: "You told me: “\(text.trimmingCharacters(in: .whitespacesAndNewlines))” Well? It's time.")
}
