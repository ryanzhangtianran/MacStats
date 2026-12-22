import Foundation
import IOKit

struct Fan {
    var rpm, min, max: Double
    var isManual: Bool
}

struct Sample {
    var cpu = 0.0, cpuUser = 0.0, gpu: Double?        // 0...1
    var memoryApp: UInt64 = 0, memoryWired: UInt64 = 0, memoryCompressed: UInt64 = 0, swapUsed: UInt64 = 0
    var diskTotal: Int64 = 0, diskFree: Int64 = 0
    var download = 0.0, upload = 0.0                  // 字节/秒
    var cpuTemperature: Double?, cpuHotspot: Double?, gpuTemperature: Double?
    var fans: [Fan] = []

    /// 与“活动监视器”的“已使用内存”同口径。
    var memoryUsed: UInt64 { memoryApp + memoryWired + memoryCompressed }
    var memory: Double { Double(memoryUsed) / Double(ProcessInfo.processInfo.physicalMemory) }
    var disk: Double { diskTotal > 0 ? 1 - Double(diskFree) / Double(diskTotal) : 0 }
}

/// 每块网卡（按接口序号）的累计收发字节，只保留低 32 位。
typealias NetworkCounters = [UInt16: (received: UInt32, sent: UInt32)]

final class Monitor: ObservableObject {
    static let historyLength = 60
    @Published private(set) var history = [Sample()]
    var current: Sample { history.last! }

    private let smc = SMC()
    private let cpuKeys: [String], gpuKeys: [String]
    private var lastTicks: (user: UInt32, busy: UInt32, total: UInt32)
    private var lastNetwork: NetworkCounters
    private var lastTime = ProcessInfo.processInfo.systemUptime
    private var tick = 0
    private var timer: Timer?

    init() {
        let keys = smc?.temperatureKeys() ?? []
        cpuKeys = keys.filter(SMC.isCPUTemperature)
        gpuKeys = keys.filter { $0.hasPrefix("Tg") }
        lastTicks = Self.cpuTicks()
        lastNetwork = Self.networkBytes()
    }

    func start() {
        update()
        history.removeFirst() // 去掉占位的全零样本
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.update() }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func update() {
        var s = Sample()

        let ticks = Self.cpuTicks()
        let total = ticks.total &- lastTicks.total
        s.cpu = total > 0 ? Double(ticks.busy &- lastTicks.busy) / Double(total) : current.cpu
        s.cpuUser = total > 0 ? Double(ticks.user &- lastTicks.user) / Double(total) : current.cpuUser
        lastTicks = ticks

        let network = Self.networkBytes(), now = ProcessInfo.processInfo.systemUptime
        let traffic = Self.traffic(from: lastNetwork, to: network)
        if now > lastTime {
            s.download = Double(traffic.received) / (now - lastTime)
            s.upload = Double(traffic.sent) / (now - lastTime)
        }
        lastNetwork = network
        lastTime = now

        s.gpu = Self.gpuUsage()
        (s.memoryApp, s.memoryWired, s.memoryCompressed) = Self.memoryUsage()
        s.swapUsed = Self.swapUsed()

        // 温度和磁盘变化慢、读取开销大，每 3 次采样才读一次。
        if tick % 3 == 0 {
            // 含系统可自动清理的空间，与访达一致。
            if let volume = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]) {
                s.diskTotal = Int64(volume.volumeTotalCapacity ?? 0)
                s.diskFree = volume.volumeAvailableCapacityForImportantUsage ?? 0
            }
            let cpuTemperatures = smc?.temperatures(cpuKeys) ?? [], gpuTemperatures = smc?.temperatures(gpuKeys) ?? []
            s.cpuTemperature = Self.mean(cpuTemperatures)
            s.cpuHotspot = cpuTemperatures.max()
            s.gpuTemperature = Self.mean(gpuTemperatures)
        } else {
            (s.diskTotal, s.diskFree) = (current.diskTotal, current.diskFree)
            (s.cpuTemperature, s.cpuHotspot, s.gpuTemperature) = (current.cpuTemperature, current.cpuHotspot, current.gpuTemperature)
        }
        tick += 1

        if let smc, let count = smc.value("FNum") {
            s.fans = (0..<Int(count)).compactMap { i in
                guard let rpm = smc.value("F\(i)Ac"), let min = smc.value("F\(i)Mn"), let max = smc.value("F\(i)Mx") else { return nil }
                return Fan(rpm: rpm, min: min, max: max, isManual: smc.value("F\(i)Md") == 1)
            }
        }

        history = (history + [s]).suffix(Self.historyLength)
    }

    static func mean(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    /// 系统给普通进程的计数器会在 4GB 处回绕，&- 能得到正确增量；刚插上或拔掉的网卡不计。
    static func traffic(from old: NetworkCounters, to new: NetworkCounters) -> (received: UInt64, sent: UInt64) {
        new.reduce(into: (0, 0)) { sum, entry in
            guard let previous = old[entry.key] else { return }
            sum.0 += UInt64(entry.value.received &- previous.received)
            sum.1 += UInt64(entry.value.sent &- previous.sent)
        }
    }

    // MARK: - 系统接口

    private static let host = mach_host_self()

    private static func cpuTicks() -> (user: UInt32, busy: UInt32, total: UInt32) {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        _ = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        let (user, system, idle, nice) = info.cpu_ticks
        let busy = user &+ system &+ nice
        return (user &+ nice, busy, busy &+ idle)
    }

    private static func memoryUsage() -> (app: UInt64, wired: UInt64, compressed: UInt64) {
        var info = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return (0, 0, 0) }
        let page = UInt64(getpagesize())
        let app = UInt64(info.internal_page_count) - min(UInt64(info.internal_page_count), UInt64(info.purgeable_count))
        return (app * page, UInt64(info.wire_count) * page, UInt64(info.compressor_page_count) * page)
    }

    private static func swapUsed() -> UInt64 {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        return sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 ? usage.xsu_used : 0
    }

    private static func gpuUsage() -> Double? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOAccelerator"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        let stats = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString, nil, 0)?
            .takeRetainedValue() as? [String: Any]
        return (stats?["Device Utilization %"] as? Double).map { $0 / 100 }
    }

    /// 只统计 en*（以太网/Wi-Fi），否则 VPN 流量会重复计算。
    static func networkBytes() -> NetworkCounters {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, 6, nil, &length, nil, 0) == 0 else { return [:] }
        length += 4096 // 两次调用之间接口列表可能变长
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, 6, &buffer, &length, nil, 0) == 0 else { return [:] }

        var counters: NetworkCounters = [:], offset = 0
        buffer.withUnsafeBytes { raw in
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                guard header.ifm_msglen > 0 else { return }
                if Int32(header.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= length {
                    let message = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                    if if_indextoname(UInt32(message.ifm_index), &name) != nil, String(cString: name).hasPrefix("en") {
                        counters[message.ifm_index] = (UInt32(truncatingIfNeeded: message.ifm_data.ifi_ibytes),
                                                       UInt32(truncatingIfNeeded: message.ifm_data.ifi_obytes))
                    }
                }
                offset += Int(header.ifm_msglen)
            }
        }
        return counters
    }
}
