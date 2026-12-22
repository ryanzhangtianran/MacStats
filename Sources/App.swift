import AppKit

@main
enum Main {
    static func main() {
        if CommandLine.arguments.contains("--check") { return selfCheck() }
        signal(SIGPIPE, SIG_IGN) // 风扇助手意外退出时，写管道不应杀死 App
        MainActor.assumeIsolated {
            // 已有实例在运行时直接退出，避免两个副本同时控制电源和风扇。
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            if running.contains(where: { $0 != .current }) { return }
            let monitor = Monitor(), settings = MenuBarSettings(), power = Power()
            let panel = Panel(monitor: monitor, power: power, settings: settings, fan: FanControl())
            let app = NSApplication.shared
            app.setActivationPolicy(.accessory)
            let controller = MenuBarController(monitor: monitor, settings: settings, power: power, panel: panel)
            monitor.start()
            withExtendedLifetime(controller) { app.run() }
        }
    }
}
