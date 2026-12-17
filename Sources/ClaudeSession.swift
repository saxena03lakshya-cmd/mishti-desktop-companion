import Foundation

/// One Claude process kept running for the length of a conversation, so replies skip the startup cost.
/// It has no tools, no project settings and saves no session.
final class ClaudeSession: @unchecked Sendable {
    private let q = DispatchQueue(label: "mishti.claude")
    private var process: Process?, input: FileHandle?, buffer = Data(), text = ""
    private var waiting: CheckedContinuation<String?, Never>?, onPartial: ((String) -> Void)?
    private var turns = 0, request = 0, idle: DispatchWorkItem?, model = ""

    /// Starts Claude if needed. Returns true when this is a fresh conversation.
    @discardableResult
    func warm(path: String, model: String, system: String) -> Bool {
        q.sync {
            if let p = process, p.isRunning, turns < 25, self.model == model { scheduleIdle(); return turns == 0 }
            shutDown()
            let p = Process(), i = Pipe(), o = Pipe()
            p.executableURL = URL(fileURLWithPath: path)
            p.arguments = ["-p", "--model", model, "--effort", "low", "--tools", "", "--strict-mcp-config", "--setting-sources", "",
                           "--no-session-persistence", "--input-format", "stream-json", "--output-format", "stream-json",
                           "--verbose", "--include-partial-messages", "--system-prompt", system]
            var env = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("CLAUDE") }
            env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
            env["MAX_THINKING_TOKENS"] = "0"; env["CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC"] = "1"
            p.environment = env; p.currentDirectoryURL = Memory.folder
            p.standardInput = i; p.standardOutput = o; p.standardError = FileHandle.nullDevice
            o.fileHandleForReading.readabilityHandler = { [weak self, weak p] h in
                let d = h.availableData
                if d.isEmpty { h.readabilityHandler = nil }
                self?.q.async { guard let self, let p, self.process === p else { return }; d.isEmpty ? self.shutDown() : self.receive(d) }
            }
            guard (try? p.run()) != nil else { return true }
            process = p; input = i.fileHandleForWriting; self.model = model; turns = 0; buffer = Data()
            scheduleIdle()
            return true
        }
    }

    func send(_ message: String, onPartial: ((String) -> Void)?) async -> String? {
        await withCheckedContinuation { c in
            q.async {
                guard self.process?.isRunning == true, self.waiting == nil, let input = self.input,
                      var line = try? JSONSerialization.data(withJSONObject: ["type": "user", "message": ["role": "user", "content": message]]) else { c.resume(returning: nil); return }
                line.append(10)
                self.waiting = c; self.onPartial = onPartial; self.text = ""; self.turns += 1; self.request += 1
                let id = self.request
                do { try input.write(contentsOf: line) } catch { self.shutDown(); return }
                self.q.asyncAfter(deadline: .now() + 25) { if self.request == id, self.waiting != nil { self.shutDown() } }
            }
        }
    }

    func stop() { q.sync { shutDown() } }

    private func receive(_ d: Data) {
        buffer.append(d)
        while let nl = buffer.firstIndex(of: 10) {
            let line = buffer[buffer.startIndex..<nl]; buffer = Data(buffer[(nl + 1)...])
            guard let o = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
            if o["type"] as? String == "stream_event", let delta = (o["event"] as? [String: Any])?["delta"] as? [String: Any], let t = delta["text"] as? String {
                text += t
                if let say = Self.partialSay(text) { onPartial?(say) }
            } else if o["type"] as? String == "result" {
                finish(o["is_error"] as? Bool == true ? nil : o["result"] as? String); scheduleIdle()
            }
        }
    }
    private func finish(_ r: String?) { let w = waiting; waiting = nil; onPartial = nil; w?.resume(returning: r) }
    private func shutDown() {
        idle?.cancel(); try? input?.close(); input = nil
        if let p = process, p.isRunning { p.terminate() }
        process = nil; finish(nil)
    }
    /// Frees the memory after ten quiet minutes; the next chat starts it again.
    private func scheduleIdle() {
        idle?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.shutDown() }
        idle = w; q.asyncAfter(deadline: .now() + 600, execute: w)
    }

    /// The readable part of "say" from JSON that is still arriving.
    static func partialSay(_ s: String) -> String? {
        guard let r = s.range(of: #""say"\s*:\s*""#, options: .regularExpression) else { return nil }
        var out = "", esc = false
        for ch in s[r.upperBound...] {
            if esc { out.append(ch == "n" ? "\n" : ch); esc = false; if ch == "u" { out.removeLast(); break } }
            else if ch == "\\" { esc = true } else if ch == "\"" { break } else { out.append(ch) }
        }
        return out.isEmpty ? nil : out
    }
}
