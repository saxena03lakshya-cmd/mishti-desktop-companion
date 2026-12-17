import AppKit
@main struct SnapshotMain { static func main() { _ = NSApplication.shared; renderSnapshots(to: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".") } }
