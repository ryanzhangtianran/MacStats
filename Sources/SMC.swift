import Foundation
import IOKit

/// AppleSMC 客户端：读取风扇转速与温度；写入需要 root，只由 FanHelper 使用。
final class SMC {
    private var conn: io_connect_t = 0
    private var infoCache: [UInt32: (type: UInt32, size: UInt32)] = [:]

    init?() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &conn) == kIOReturnSuccess else { return nil }
    }

    deinit { IOServiceClose(conn) }

    // 内核的 SMCKeyData_t 固定 80 字节；直接按偏移读写，避免 Swift 结构体填充与 C 不一致。
    private enum Offset {
        static let key = 0, dataSize = 28, dataType = 32, result = 40, command = 42, index = 44, bytes = 48
    }
    private enum Command: UInt8 { case read = 5, write = 6, keyAtIndex = 8, keyInfo = 9 }

    private func call(_ command: Command, key: UInt32 = 0, size: UInt32 = 0, index: UInt32 = 0,
                      bytes: [UInt8] = []) -> [UInt8]? {
        var input = [UInt8](repeating: 0, count: 80)
        var output = input
        input.withUnsafeMutableBytes {
            $0.storeBytes(of: key, toByteOffset: Offset.key, as: UInt32.self)
            $0.storeBytes(of: size, toByteOffset: Offset.dataSize, as: UInt32.self)
            $0.storeBytes(of: command.rawValue, toByteOffset: Offset.command, as: UInt8.self)
            $0.storeBytes(of: index, toByteOffset: Offset.index, as: UInt32.self)
            for (i, byte) in bytes.prefix(32).enumerated() { $0[Offset.bytes + i] = byte }
        }
        var outputSize = 80
        guard IOConnectCallStructMethod(conn, 2, input, 80, &output, &outputSize) == kIOReturnSuccess,
              output[Offset.result] == 0 else { return nil }
        return output
    }

    private func uint32(_ data: [UInt8], _ offset: Int) -> UInt32 {
        data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self) }
    }

    private static func code(_ s: String) -> UInt32 { s.utf8.reduce(0) { $0 << 8 | UInt32($1) } }

    func value(_ key: String) -> Double? {
        let code = Self.code(key)
        guard let info = info(code), let out = call(.read, key: code, size: info.size) else { return nil }
        return Self.decode(type: info.type, bytes: Array(out[Offset.bytes...].prefix(Int(info.size))))
    }

    /// 键的类型和长度不会变，缓存后每次读数少一次内核调用。
    private func info(_ code: UInt32) -> (type: UInt32, size: UInt32)? {
        if let cached = infoCache[code] { return cached }
        guard let out = call(.keyInfo, key: code) else { return nil }
        infoCache[code] = (uint32(out, Offset.dataType), uint32(out, Offset.dataSize))
        return infoCache[code]
    }

    func write(_ key: String, _ value: Double) -> Bool {
        let code = Self.code(key)
        guard let info = info(code), let bytes = Self.encode(type: info.type, value: value) else { return false }
        return call(.write, key: code, size: UInt32(bytes.count), bytes: bytes) != nil
    }

    /// 只支持 Apple 芯片风扇键用到的类型。
    static func encode(type: UInt32, value: Double) -> [UInt8]? {
        switch type {
        case code("flt "): withUnsafeBytes(of: Float(value).bitPattern.littleEndian) { Array($0) }
        case code("ui8 "): UInt8(exactly: value).map { [$0] }
        default: nil
        }
    }

    /// Apple 芯片：Tp/Te 为 CPU 性能核/能效核。
    // shortcut: 前缀只在 M4 上验证过，换用其他芯片（如 M3 的 Tf 键）时需补充。
    static func isCPUTemperature(_ key: String) -> Bool { key.hasPrefix("Tp") || key.hasPrefix("Te") }

    /// 断电的核心会报 0 左右的无效值，过滤掉。
    func temperatures(_ keys: [String]) -> [Double] {
        keys.compactMap { value($0) }.filter { (10...130).contains($0) }
    }

    /// 到 100°C 算过热，降到 90°C 以下才解除，避免在临界点反复切换。
    static func isOverheated(_ hottest: Double, was: Bool) -> Bool { hottest >= (was ? 90 : 100) }

    /// `flt ` 为小端（Apple 芯片），整数为大端。
    static func decode(type: UInt32, bytes: [UInt8]) -> Double? {
        let bigEndian = bytes.prefix(4).reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        switch (type, bytes.count) {
        case (code("flt "), 4): return Double(Float(bitPattern: bigEndian.byteSwapped))
        case (code("ui8 "), 1), (code("ui16"), 2), (code("ui32"), 4): return Double(bigEndian)
        default: return nil
        }
    }

    /// 全部以 T 开头的温度键。约两千次内核调用，只在启动时做一次。
    func temperatureKeys() -> [String] {
        guard let count = value("#KEY") else { return [] }
        return (0..<UInt32(count)).compactMap { index in
            guard let out = call(.keyAtIndex, index: index) else { return nil }
            let code = uint32(out, Offset.key)
            guard code >> 24 == 0x54 else { return nil }
            return String(bytes: [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: code >> $0) }, encoding: .ascii)
        }
    }
}
