import AppKit

struct Win { let id: CGWindowID; let rect: CGRect }   // rect in AppKit screen coordinates

/// Positions of other apps' windows. Uses bounds only, which needs no Screen Recording permission.
final class World {
    private(set) var windows: [Win] = []   // front to back
    private var last: TimeInterval = 0

    func refresh(every interval: TimeInterval) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - last >= interval else { return }
        last = now
        let me = ProcessInfo.processInfo.processIdentifier
        let flip = NSScreen.screens.first?.frame.height ?? 0
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        windows = list.compactMap { w in
            guard (w[kCGWindowLayer as String] as? Int) == 0, (w[kCGWindowOwnerPID as String] as? Int32) != me,
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.1,
                  let id = w[kCGWindowNumber as String] as? CGWindowID,
                  let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b),
                  r.width > 240, r.height > 120 else { return nil }
            return Win(id: id, rect: CGRect(x: r.minX, y: flip - r.maxY, width: r.width, height: r.height))
        }
    }

    func window(_ id: CGWindowID) -> Win? { windows.first { $0.id == id } }

    func covered(_ p: CGPoint, above id: CGWindowID) -> Bool {
        for w in windows { if w.id == id { return false }; if w.rect.contains(p) { return true } }
        return false
    }

    func screen(at p: CGPoint) -> NSScreen {
        NSScreen.screens.first { $0.frame.insetBy(dx: -1, dy: -1).contains(p) } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    /// Window tops she could stand on: visible, with headroom, on the same screen.
    func perches(near p: CGPoint, height: CGFloat) -> [Win] {
        let s = screen(at: p).visibleFrame
        return windows.filter { w in
            w.rect.maxY + height < s.maxY && w.rect.maxY > s.minY + 60 && w.rect.midX > s.minX && w.rect.midX < s.maxX
                && !covered(CGPoint(x: w.rect.midX, y: w.rect.maxY - 4), above: w.id)
                && !covered(CGPoint(x: w.rect.midX, y: w.rect.maxY + 30), above: w.id)
        }
    }
}
