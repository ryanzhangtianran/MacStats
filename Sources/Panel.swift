import Charts
import SwiftUI

func percent(_ v: Double?) -> String { v.map { "\(Int(($0 * 100).rounded()))%" } ?? "—" }
func degrees(_ v: Double?) -> String { v.map { "\(Int($0.rounded()))°C" } ?? "—" }
func bytes(_ v: some BinaryInteger, _ style: ByteCountFormatStyle.Style = .memory) -> String {
    // 固定英文单位，否则中文系统会显示“字节”。
    Int64(v).formatted(.byteCount(style: style, spellsOutZero: false).locale(Locale(identifier: "en_US")))
}
/// 最小单位为 kB，避免低速时在 bytes 与 kB 之间跳动。
func speed(_ v: Double) -> String { (v < 1000 ? String(format: "%.1f kB", v / 1000) : bytes(Int64(v), .file)) + "/s" }

/// 点击某个状态栏图标后的面板：只显示该项自己的内容，右上角进入统一设置。
struct Panel: View {
    @ObservedObject var monitor: Monitor
    @ObservedObject var power: Power
    @ObservedObject var settings: MenuBarSettings
    @ObservedObject var fan: FanControl

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                Text(settings.isShown ? "设置" : settings.selected.name).font(.title3.weight(.semibold))
                HStack {
                    Image(systemName: settings.isShown ? "gauge.medium" : settings.selected.icon)
                        .foregroundStyle(.secondary).accessibilityHidden(true)
                    Spacer()
                    Button { settings.isShown.toggle() } label: {
                        Image(systemName: settings.isShown ? "checkmark" : "gearshape").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(settings.isShown ? "完成" : "设置")
                }
            }
            .padding(.bottom, 4)
            if settings.isShown { settingsPage } else { details(monitor.current) }
        }
        .padding(16)
        .frame(width: 280)
    }

    @ViewBuilder private func details(_ s: Sample) -> some View {
        switch settings.selected {
        case .cpu:
            chart(\.cpu, max: 1)
            row("使用率", percent(s.cpu))
            row("用户", percent(s.cpuUser))
            row("系统", percent(s.cpu - s.cpuUser))
        case .gpu:
            chart(\.gpuOrZero, max: 1)
            row("使用率", percent(s.gpu))
        case .memory:
            chart(\.memory, max: 1)
            row("已用", "\(bytes(s.memoryUsed)) / \(bytes(ProcessInfo.processInfo.physicalMemory))")
            row("App 内存", bytes(s.memoryApp))
            row("联动内存", bytes(s.memoryWired))
            row("已压缩", bytes(s.memoryCompressed))
            row("交换", bytes(s.swapUsed))
        case .disk:
            ProgressView(value: s.disk).accessibilityHidden(true)
            row("已用", "\(bytes(s.diskTotal - s.diskFree, .file))（\(percent(s.disk))）")
            row("可用", bytes(s.diskFree, .file))
            row("总容量", bytes(s.diskTotal, .file))
        case .network:
            chart(\.traffic, max: max(monitor.history.map(\.traffic).max() ?? 0, 1024))
            row("下载", speed(s.download))
            row("上传", speed(s.upload))
        case .temperature:
            chart(\.cpuTemperatureOrZero, max: 110)
            row("CPU 平均", degrees(s.cpuTemperature))
            row("CPU 最热点", degrees(s.cpuHotspot))
            row("GPU 平均", degrees(s.gpuTemperature))
            Divider()
            fans(s.fans)
        case .awake:
            powerToggles
        }
    }

    @ViewBuilder private func fans(_ fans: [Fan]) -> some View {
        if fans.isEmpty { Text("这台 Mac 没有风扇").foregroundStyle(.secondary) }
        ForEach(Array(fans.enumerated()), id: \.offset) { index, item in
            row("风扇 \(index + 1)", "\(Int(item.rpm)) RPM")
            ProgressView(value: min(max(item.rpm / item.max, 0), 1)).accessibilityHidden(true)
        }
        if let first = fans.first {
            Picker("调速方式", selection: Binding { fan.isManual } set: { fan.setManual($0) }) {
                Text("自动").tag(false)
                Text("手动").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if fan.isManual {
                // 多风扇时按各自转速范围的同一百分比调节，这里显示第一个风扇的目标值。
                Slider(value: $fan.percent, in: 0...100) { Text("转速") }.labelsHidden()
                Text(first.isManual ? "目标 \(Int(first.min + (first.max - first.min) * fan.percent / 100)) RPM · CPU 过热时自动全速" : "正在接管风扇…")
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
        }
        if let error = fan.error { Text(error).font(.caption).foregroundStyle(.red) }
    }

    @ViewBuilder private var settingsPage: some View {
        Text("状态栏显示").font(.headline)
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 8) {
            ForEach(Item.allCases) { item in
                Toggle(item.name, isOn: settings.binding(item)).frame(maxWidth: .infinity, alignment: .leading)
                    .disabled(settings.isLast(item))
            }
        }
        Text("按住 ⌘ 拖动状态栏上的图标可调整位置").font(.caption).foregroundStyle(.secondary)
        Divider()
        Text("电源与启动").font(.headline)
        powerToggles
        Toggle("登录时启动", isOn: $power.launchAtLogin)
        if let error = power.error { Text(error).font(.caption).foregroundStyle(.red) }
        Divider()
        HStack {
            Button("立即熄屏", action: power.sleepDisplay)
            Spacer()
            Button("退出 MacStats") { NSApp.terminate(nil) }
        }
    }

    @ViewBuilder private var powerToggles: some View {
        Toggle("熄屏后不断网（阻止系统休眠）", isOn: $power.keepNetwork)
        Toggle("屏幕常亮", isOn: $power.keepDisplay)
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).fontWeight(.medium).monospacedDigit()
        }
    }

    private func chart(_ value: KeyPath<Sample, Double>, max: Double) -> some View {
        // 靠右对齐：最新的点始终在右边缘。
        let start = Monitor.historyLength - monitor.history.count
        return Chart(Array(monitor.history.enumerated()), id: \.offset) { index, sample in
            AreaMark(x: .value("时间", start + index), y: .value("值", sample[keyPath: value])).opacity(0.3)
            LineMark(x: .value("时间", start + index), y: .value("值", sample[keyPath: value]))
        }
        .chartXScale(domain: 0...(Monitor.historyLength - 1))
        .chartYScale(domain: 0...max)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .frame(height: 56)
        .accessibilityHidden(true) // 数值已在下方各行
    }
}

private extension Sample {
    var gpuOrZero: Double { gpu ?? 0 }
    var cpuTemperatureOrZero: Double { cpuTemperature ?? 0 }
    var traffic: Double { download + upload }
}
