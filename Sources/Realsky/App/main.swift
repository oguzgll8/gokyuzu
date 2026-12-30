// Realsky — entry point.

import AppKit

if let code = CLI.run(CommandLine.arguments) {
    exit(code)
}

// Single instance: a second launch asks the running copy to open its panel, then quits.
if AppDefaults.testSuite == nil, let id = Bundle.main.bundleIdentifier,
   NSRunningApplication.runningApplications(withBundleIdentifier: id)
    .contains(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
    DistributedNotificationCenter.default().postNotificationName(AppController.showPanelNotification,
                                                                 object: nil, userInfo: nil, deliverImmediately: true)
    exit(0)
}

let app = NSApplication.shared
let controller = AppController()
app.delegate = controller
app.setActivationPolicy(.accessory)
app.run()
