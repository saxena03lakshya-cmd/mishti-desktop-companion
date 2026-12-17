import AppKit

signal(SIGPIPE, SIG_IGN)   // a Claude process that quits must not take her down
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
