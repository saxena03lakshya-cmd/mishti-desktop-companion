import Foundation
var bad = 0
func check(_ n: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", n); if !ok { bad += 1 } }
@main struct T { static func main() async {
    let f = FileManager.default.temporaryDirectory.appendingPathComponent("mishti-\(UUID()).json")
    let cal = Calendar.current, now = Date()
    let a = localReminder(in: "remind me to stretch in 20 minutes", now: now)
    check("in 20 minutes", a != nil && abs(a!.at.timeIntervalSince(now) - 1200) < 2)
    let b = localReminder(in: "I have an interview tomorrow at 11 am. Don't forget.", now: now)
    check("tomorrow at 11", b != nil && cal.isDateInTomorrow(b!.at) && cal.component(.hour, from: b!.at) == 11)
    let c = localReminder(in: "I have an exam tomorrow", now: now)
    check("tomorrow without a time is 9am", c != nil && cal.isDateInTomorrow(c!.at) && cal.component(.hour, from: c!.at) == 9)
    check("plain chat sets nothing", localReminder(in: "I got the job!", now: now) == nil)
    check("parses fenced JSON", Brain.parse("```json\n{\"say\":\"hm\",\"mood\":\"smug\"}\n```")?.mood == .smug)
    check("rejects junk", Brain.parse("hello") == nil)
    check("drops past reminders", Brain.parse("{\"say\":\"x\",\"reminders\":[{\"at\":\"2020-01-01T09:00\",\"say\":\"y\"}]}")!.reminders.isEmpty)
    let m = Memory(file: f)
    m.add(turn: Turn(user: "u", reply: "r"), facts: ["Likes chai", "likes chai"], reminders: [Reminder(at: now.addingTimeInterval(-5), say: "due"), Reminder(at: now.addingTimeInterval(999), say: "later")])
    let m2 = Memory(file: f)
    check("memory survives restart, no duplicates", m2.store.facts == ["Likes chai"] && m2.store.reminders.count == 2)
    check("due reminder fires once", m2.takeDue()?.say == "due" && m2.takeDue() == nil)
    let brain = Brain(memory: m2)
    let old = brain.mode; brain.mode = .claude
    check("partial text", ClaudeSession.partialSay("{\"say\":\"a \\\"b\\\" c") == "a \"b\" c" && ClaudeSession.partialSay("{\"sa") == nil)
    brain.warmUp(); try? await Task.sleep(nanoseconds: 2_000_000_000)
    for q in ["I have a job interview tomorrow at 11. Don't forget.", "My friend got a job today!", "You're not employed.", "what do you know about me?"] {
        let t = Date(); var first: Double?
        let r = await brain.ask(q, app: "Notes") { _ in if first == nil { first = Date().timeIntervalSince(t) } }
        print(String(format: "     first words %.1fs, done %.1fs", first ?? -1, Date().timeIntervalSince(t)), q, "->", r.say, "[\(r.mood)]", r.reminders.map { "\($0.at): \($0.say)" })
    }
    check("interview reminder survives unrelated chat", m2.store.reminders.contains { cal.isDateInTomorrow($0.at) })
    let before = m2.store.reminders.count
    print("     cancel ->", await brain.ask("Cancel the interview reminder, it's already done.", app: nil).say)
    check("Claude cancels a reminder", m2.store.reminders.count < before)
    for q in ["hi", "I'm tired today", "tell me a joke"] {
        let t = Date(); var first: Double?
        let r = await brain.ask(q, app: nil) { _ in if first == nil { first = Date().timeIntervalSince(t) } }
        print(String(format: "     first words %.1fs, done %.1fs", first ?? -1, Date().timeIntervalSince(t)), q, "->", r.say)
    }
    m2.forgetEverything(); brain.reset()
    let g = await brain.ask("What drink do I like? If you don't know, say exactly: no idea", app: nil)
    print("     after forgetting ->", g.say)
    check("forgotten facts are gone", !g.say.lowercased().contains("chai"))
    brain.reset()
    brain.mode = old
    try? FileManager.default.removeItem(at: f)
    print(bad == 0 ? "ALL PASSED" : "\(bad) FAILED"); exit(bad == 0 ? 0 : 1)
} }
