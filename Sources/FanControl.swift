import Foundation

/// 手动调速。写 SMC 需要 root，因此首次使用时经系统密码框安装一个 setuid 助手；
/// 它只接受 0–100% 的转速，且只有管理员账户能运行。卸载方法见 README。
/// 手动状态不保存，每次启动都从系统自动调速开始。
final class FanControl: ObservableObject {
    @Published private(set) var isManual = false
    @Published private(set) var error: String?
    @Published var percent = 50.0 { didSet { send() } }

    private static let installed = "/Library/PrivilegedHelperTools/local.macstats.fan"
    private static let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/FanHelper").path
    private var process: Process?
    private var input: FileHandle?

    func setManual(_ on: Bool) {
        error = nil
        isManual = on
        guard on else { return stop() }
        guard !Self.isInstalled else { return start() }
        DispatchQueue.global().async {
            let failure = Self.install()
            DispatchQueue.main.async {
                if let failure {
                    self.stop() // 另一次安装可能已成功并启动了助手
                    self.isManual = false
                    self.error = failure
                } else if self.isManual { self.start() }
            }
        }
    }

    private static var isInstalled: Bool {
        var info = stat()
        return stat(installed, &info) == 0 && info.st_uid == 0 && info.st_mode & 0o7777 == 0o4750
            && FileManager.default.contentsEqual(atPath: installed, andPath: bundled)
    }

    /// 返回错误信息，成功为 nil。xattr：去掉随 App 继承的下载隔离标记，否则系统可能拦截助手。
    private static func install() -> String? {
        let script = """
        on run argv
            do shell script "/bin/mkdir -p /Library/PrivilegedHelperTools && /usr/bin/install -o root -g admin -m 4750 " & ¬
                quoted form of item 1 of argv & " " & quoted form of item 2 of argv & ¬
                " && /usr/bin/xattr -c " & quoted form of item 2 of argv ¬
                with prompt "MacStats 需要安装风扇控制助手。" with administrator privileges
        end run
        """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script, bundled, installed]
        do { try process.run() } catch { return error.localizedDescription }
        process.waitUntilExit()
        return process.terminationStatus == 0 && isInstalled ? nil : "未安装风扇助手，保持自动调速"
    }

    private func start() {
        guard process == nil else { return }
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: Self.installed)
        process.standardInput = pipe
        process.terminationHandler = { finished in
            DispatchQueue.main.async {
                guard self.process === finished else { return }
                self.stop()
                self.isManual = false
                self.error = "风扇控制失败（代码 \(finished.terminationStatus)），已停止手动调速"
            }
        }
        do { try process.run() } catch {
            isManual = false
            self.error = error.localizedDescription
            return
        }
        self.process = process
        input = pipe.fileHandleForWriting
        send()
    }

    /// 关闭管道，助手随即恢复自动调速并退出。
    private func stop() {
        process = nil
        try? input?.close()
        input = nil
    }

    private func send() { try? input?.write(contentsOf: Data([UInt8(percent.rounded())])) }
}
