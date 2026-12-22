import Foundation

/// 以 root 运行的风扇助手：从标准输入读取目标转速（每次 1 字节，0–100%，取最新值）。
/// 标准输入关闭（App 退出或崩溃）时恢复系统自动调速。退出码：3 无 root 权限，4 传感器不可用，5 写入失败。
@main
enum FanHelper {
    static func main() {
        // 只靠标准输入关闭来退出，保证总能执行恢复。
        for sig in [SIGINT, SIGTERM, SIGHUP, SIGPIPE] { signal(sig, SIG_IGN) }
        guard setuid(0) == 0 else { exit(3) }
        guard let smc = SMC(), let count = smc.value("FNum"), count > 0 else { exit(4) }
        let fans = (0..<Int(count)).compactMap { i -> (id: Int, min: Double, max: Double)? in
            guard let min = smc.value("F\(i)Mn"), let max = smc.value("F\(i)Mx"), min > 0, max > min else { return nil }
            return (i, min, max)
        }
        let cpuKeys = smc.temperatureKeys().filter(SMC.isCPUTemperature)
        guard !fans.isEmpty else { exit(4) }

        func finish(_ code: Int32) -> Never {
            for fan in fans {
                for _ in 0..<10 {
                    if smc.write("F\(fan.id)Md", 0) { break }
                    usleep(100_000)
                }
            }
            exit(code)
        }

        var percent: UInt8?
        var overheated = false, failures = 0
        while true {
            var input = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
            if poll(&input, 1, 1000) > 0 {
                var buffer = [UInt8](repeating: 0, count: 256)
                let n = read(STDIN_FILENO, &buffer, buffer.count)
                if n <= 0 { finish(0) }
                percent = min(buffer[n - 1], 100)
            }
            guard let percent else { continue }

            // 过热时无视设定强制全速；读不到温度就不接管风扇。
            guard let hottest = smc.temperatures(cpuKeys).max() else { finish(4) }
            overheated = SMC.isOverheated(hottest, was: overheated)

            // 每轮都重写：睡眠唤醒后系统会收回控制权。
            let fraction = overheated ? 1 : Double(percent) / 100
            let ok = fans.allSatisfy {
                smc.write("F\($0.id)Md", 1) && smc.write("F\($0.id)Tg", $0.min + ($0.max - $0.min) * fraction)
            }
            failures = ok ? 0 : failures + 1
            if failures >= 5 { finish(5) }
        }
    }
}
