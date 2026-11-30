import AppKit

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(DebugSnapshot.isActive ? .accessory : .regular)
app.run()
