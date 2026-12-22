import Foundation
import ServiceManagement

/// 防休眠与登录启动。防休眠断言随进程退出自动释放，不修改系统设置。
final class Power: ObservableObject {
    @Published var keepNetwork = UserDefaults.standard.bool(forKey: "keepNetwork") {
        didSet { UserDefaults.standard.set(keepNetwork, forKey: "keepNetwork"); apply() }
    }
    @Published var keepDisplay = UserDefaults.standard.bool(forKey: "keepDisplay") {
        didSet { UserDefaults.standard.set(keepDisplay, forKey: "keepDisplay"); apply() }
    }
    @Published private(set) var error: String?
    private var activity: NSObjectProtocol?

    init() { apply() }

    private func apply() {
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        var options: ProcessInfo.ActivityOptions = []
        if keepNetwork { options.insert(.idleSystemSleepDisabled) }
        if keepDisplay { options.insert(.idleDisplaySleepDisabled) }
        activity = options.isEmpty ? nil : ProcessInfo.processInfo.beginActivity(options: options, reason: "MacStats keep awake")
    }

    func sleepDisplay() {
        attempt { try Process.run(URL(fileURLWithPath: "/usr/bin/pmset"), arguments: ["displaysleepnow"]) }
    }

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            attempt { newValue ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() }
            if newValue, SMAppService.mainApp.status == .requiresApproval {
                error = "请在“系统设置 › 通用 › 登录项”中允许 MacStats"
            }
        }
    }

    private func attempt(_ action: () throws -> Any) {
        do { _ = try action(); error = nil } catch { self.error = error.localizedDescription }
    }
}
