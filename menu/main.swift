import AppKit

// Menu bar front end for sideload-watch.sh. The menu lists the apps from the config, and each
// item installs the latest build right away (forced mode) if an iPhone is reachable.
let home = NSHomeDirectory()
let watcherPath = home + "/.local/bin/sideload-watch.sh"
let logPath = home + "/.local/state/iphone-sideload/watch.log"

func childEnvironment() -> [String: String] {
    var env = ProcessInfo.processInfo.environment
    env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
    return env
}

final class MenuController: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var actionItems: [NSMenuItem] = []
    private var apps: [String] = []
    private var busy = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        setIcon("iphone")
        apps = configuredApps()

        let menu = NSMenu()
        if apps.isEmpty {
            let empty = NSMenuItem(title: "No apps configured (edit config.sh)", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        }
        for app in apps {
            let item = actionItem("Install \(app)", #selector(installOne(_:)))
            item.representedObject = app
            menu.addItem(item)
        }
        if apps.count > 1 {
            menu.addItem(actionItem("Install All", #selector(installAll)))
        }
        menu.addItem(.separator())
        let log = NSMenuItem(title: "Open Log", action: #selector(openLog), keyEquivalent: "l")
        log.target = self
        menu.addItem(log)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu
    }

    private func actionItem(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        actionItems.append(item)
        return item
    }

    private func setIcon(_ symbol: String) {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "iPhone Sideload")
        image?.isTemplate = true
        statusItem.button?.image = image
    }

    // Asks the watcher for the app names in the config (sideload-watch.sh --list).
    private func configuredApps() -> [String] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [watcherPath, "--list"]
        process.environment = childEnvironment()
        let pipe = Pipe()
        process.standardOutput = pipe
        do {
            try process.run()
        } catch {
            return []
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let text = String(data: data, encoding: .utf8) ?? ""
        return text.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
    }

    @objc private func installOne(_ sender: NSMenuItem) {
        if let app = sender.representedObject as? String { run([app]) }
    }

    @objc private func installAll() { run(apps) }

    @objc private func openLog() {
        NSWorkspace.shared.open(URL(fileURLWithPath: logPath))
    }

    private func run(_ names: [String]) {
        guard !busy, !names.isEmpty else { return }
        busy = true
        setBusy(true)
        DispatchQueue.global().async {
            for name in names {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/bin/bash")
                process.arguments = [watcherPath]
                var env = childEnvironment()
                env["SIDELOAD_FORCE"] = "1"
                env["SIDELOAD_ONLY"] = name
                process.environment = env
                do {
                    try process.run()
                    process.waitUntilExit()
                } catch {
                    break
                }
                // Non-zero means every app is blocked (no iPhone, no Apple login server); stop.
                if process.terminationStatus != 0 { break }
            }
            DispatchQueue.main.async {
                self.busy = false
                self.setBusy(false)
            }
        }
    }

    private func setBusy(_ working: Bool) {
        setIcon(working ? "arrow.triangle.2.circlepath" : "iphone")
        actionItems.forEach { $0.isEnabled = !working }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)   // menu bar only, no Dock icon
let controller = MenuController()     // kept alive for the app's lifetime
app.delegate = controller
app.run()
