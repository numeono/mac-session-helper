// Disposable processes with unique IDs. This links only bundle verification
// and the launch controller, never the actual helper, prompt or vault code.
import AppKit

@main @MainActor final class LaunchTest: NSObject, NSApplicationDelegate {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = LaunchTest()
        app.delegate = delegate
        app.run()
    }
    private var controller: AutoFillController?
    private var owner: NSRunningApplication?
    private var deadline = Date().addingTimeInterval(12)
    private var stopping = false
    private var opening = false
    private var didReopen = false
    private var window: NSWindow?
    private var delayedExit = false
    private var previousChild: pid_t?
    private var leaving = false
    private var foreground: Bool { Bundle.main.object(forInfoDictionaryKey: "TestForeground") as? Bool == true }
    private let root = URL(fileURLWithPath: Bundle.main.object(forInfoDictionaryKey: "TestBundleRoot") as! String, isDirectory: true)
    private lazy var marker = root.deletingLastPathComponent().appendingPathComponent("started")
    private lazy var pair = Companion(parent: root,
        parentID: Bundle.main.object(forInfoDictionaryKey: "TestParentID") as! String,
        childID: Bundle.main.object(forInfoDictionaryKey: "TestChildID") as! String)

    func applicationDidFinishLaunching(_ notification: Notification) {
        if Bundle.main.bundleIdentifier == pair.parentID {
            guard pair.isValid, !pair.conflictingChild else { exit(11) }
            guard pair.matches(.current, url: pair.parent, id: pair.parentID),
                  !pair.matches(.current, url: pair.child, id: pair.childID) else { exit(12) }
            if CommandLine.arguments.contains("--restarted") {
                let live = NSRunningApplication.runningApplications(withBundleIdentifier: pair.childID)
                    .filter { !$0.isTerminated }
                guard live.count == 1, let app = live.first,
                      pair.matches(app, url: pair.child, id: pair.childID) else { exit(18) }
                previousChild = app.processIdentifier
            }
            controller = AutoFillController(pair: pair)
            controller?.open(settings: false)
            if previousChild != nil {
                try! Data().write(to: marker.appendingPathExtension("release"))
            }
        } else {
            guard CommandLine.arguments.dropFirst().elementsEqual(["--background"]),
                  let parent = pair.trustedParent() else { exit(13) }
            owner = parent
            delayedExit = FileManager.default.fileExists(atPath: marker.appendingPathExtension("hold").path)
            do { try Data("ready".utf8).write(to: marker, options: .atomic) }
            catch { exit(14) }
        }
        poll()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard foreground, owner != nil else { return true }
        didReopen = true
        let host = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 340, height: 100),
                            styleMask: [.titled], backing: .buffered, defer: false)
        host.title = "Mac Session Helper test · No input needed"
        host.contentView = NSTextField(labelWithString: "Checking window activation…")
        host.center()
        window = host
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        host.makeKeyAndOrderFront(nil)
        host.orderFrontRegardless()
        return true
    }

    func poll() {
        if Date() > deadline { exit(15) }
        if let controller {
            let children = NSRunningApplication.runningApplications(withBundleIdentifier: pair.childID)
                .filter { !$0.isTerminated }
            if stopping && children.isEmpty {
                print("PASS nested background launch, child validation of parent, exact signed path and clean shutdown")
                NSApp.terminate(nil)
                return
            }
            if !stopping && FileManager.default.fileExists(atPath: marker.path) {
                guard children.count == 1,
                      pair.matches(children[0], url: pair.child, id: pair.childID) else { exit(16) }
                if CommandLine.arguments.contains("--depart") { exit(0) }
                if let previousChild {
                    guard children[0].processIdentifier != previousChild else { exit(19) }
                    print("PASS restart waited for the old process and launched a new signed child")
                }
                if foreground && !opening {
                    guard !controller.setupOpen else { exit(17) }
                    opening = true
                    controller.open(settings: true)
                } else if !foreground || (controller.setupOpen &&
                    FileManager.default.fileExists(atPath: marker.appendingPathExtension("focused").path)) {
                    if foreground { print("PASS opening settings reactivates the same background process and brings its window to the front") }
                    stopping = true
                    controller.stop()
                }
            }
        } else if delayedExit {
            if !leaving && FileManager.default.fileExists(atPath: marker.appendingPathExtension("release").path) {
                leaving = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) { NSApp.terminate(nil) }
            }
        } else if didReopen && window?.isKeyWindow == true && window?.isVisible == true && NSApp.isActive {
            try! Data("focused".utf8).write(to: marker.appendingPathExtension("focused"), options: .atomic)
            didReopen = false
        } else if owner?.isTerminated != false {
            NSApp.terminate(nil)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.poll() }
    }
}
