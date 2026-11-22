import AppKit

let app = NSApplication.shared
if let dir = Snapshot.outputDir {
    app.setActivationPolicy(.accessory)
    DispatchQueue.main.async { Snapshot.run(to: dir) }
    app.run()
}
let appDelegate = AppDelegate()
app.delegate = appDelegate
app.run()
