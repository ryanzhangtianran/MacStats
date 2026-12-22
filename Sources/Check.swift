import Foundation

/// `MacStats --check`：验证解码逻辑，并对真实硬件采样一次。
func selfCheck() {
    func type(_ s: String) -> UInt32 { s.utf8.reduce(0) { $0 << 8 | UInt32($1) } }
    precondition(SMC.decode(type: type("flt "), bytes: [0, 0, 0x80, 0x3F]) == 1)
    precondition(SMC.decode(type: type("ui16"), bytes: [1, 2]) == 258)
    precondition(SMC.decode(type: type("flt "), bytes: [0]) == nil)
    precondition(SMC.encode(type: type("flt "), value: 1) == [0, 0, 0x80, 0x3F])
    precondition(SMC.encode(type: type("ui8 "), value: 1) == [1] && SMC.encode(type: type("ui8 "), value: 256) == nil)
    precondition(!SMC.isOverheated(99, was: false) && SMC.isOverheated(100, was: false))
    precondition(SMC.isOverheated(90, was: true) && !SMC.isOverheated(89, was: true))
    // 接口 1 回绕，接口 2 刚插上
    let traffic = Monitor.traffic(from: [1: (.max - 9, 100)], to: [1: (10, 300), 2: (999, 999)])
    precondition(traffic.received == 20 && traffic.sent == 200)
    precondition(Monitor.mean([]) == nil)

    for text in [speed(0), speed(500), speed(123_400_000), bytes(0), bytes(500), bytes(UInt64(3) << 30)] {
        print(text, terminator: "  ")
        precondition(text.allSatisfy(\.isASCII), text)
    }
    print()

    let monitor = Monitor()
    Thread.sleep(forTimeInterval: 1)
    let start = Date()
    monitor.update()
    let elapsed = Date().timeIntervalSince(start)
    let s = monitor.current
    print(s)
    print("内存 \(percent(s.memory))，存储 \(percent(s.disk))，采样耗时 \(Int(elapsed * 1000)) ms")
    precondition((0...1).contains(s.cpu) && (0...1).contains(s.memory) && (0...1).contains(s.disk))
    precondition(s.memoryUsed > 0 && s.diskTotal > 0)
    print("自检通过")
}
