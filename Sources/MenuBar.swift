import AppKit
import Combine
import SwiftUI

enum Item: String, CaseIterable, Identifiable {
    case cpu, gpu, memory, disk, network, temperature, awake
    var id: Self { self }

    var name: String {
        switch self {
        case .cpu: "CPU"
        case .gpu: "GPU"
        case .memory: "内存"
        case .disk: "存储"
        case .network: "网络"
        case .temperature: "温度与风扇"
        case .awake: "防休眠"
        }
    }

    var icon: String {
        switch self {
        case .cpu: "cpu"
        case .gpu: "display"
        case .memory: "memorychip"
        case .disk: "internaldrive"
        case .network: "network"
        case .temperature: "thermometer.medium"
        case .awake: "antenna.radiowaves.left.and.right"
        }
    }

    /// 上下两行，以及用来固定宽度的最宽数值（避免数字变化时状态栏抖动）。
    func block(_ s: Sample) -> (top: String, bottom: String, widest: String) {
        switch self {
        case .cpu: ("CPU", percent(s.cpu), "100%")
        case .gpu: ("GPU", percent(s.gpu), "100%")
        case .memory: ("RAM", percent(s.memory), "100%")
        case .disk: ("SSD", percent(s.disk), "100%")
        case .network: ("↑ " + speed(s.upload), "↓ " + speed(s.download), "↓ 888.8 MB/s")
        case .temperature: ("TEMP", degrees(s.cpuTemperature), "100°C")
        case .awake: ("", "", "") // 开关图标，没有数值
        }
    }

    /// 模板图片会自动适配深浅色状态栏。
    func image(_ s: Sample) -> NSImage {
        if self == .awake { return NSImage(systemSymbolName: icon, accessibilityDescription: nil)! }
        let block = block(s), isNetwork = self == .network
        let topFont = NSFont.monospacedDigitSystemFont(ofSize: isNetwork ? 8 : 7, weight: .medium)
        let bottomFont = NSFont.monospacedDigitSystemFont(ofSize: isNetwork ? 8 : 10, weight: .medium)
        func text(_ string: String, _ font: NSFont, alpha: CGFloat = 1) -> NSAttributedString {
            NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: NSColor.black.withAlphaComponent(alpha)])
        }
        let top = text(block.top, topFont, alpha: isNetwork ? 1 : 0.7), bottom = text(block.bottom, bottomFont)
        let width = ceil(max(top.size().width, text(block.widest, bottomFont).size().width))
        let image = NSImage(size: NSSize(width: width, height: 22), flipped: false) { _ in
            func x(_ line: NSAttributedString) -> CGFloat { isNetwork ? 0 : (width - line.size().width) / 2 }
            // 按字形可见高度（capHeight）居中，排版时下伸高度会取整；按行高居中会因为数字没有下伸部分而显得偏上。
            let gap: CGFloat = 3
            let bottomBaseline = (22 - topFont.capHeight - gap - bottomFont.capHeight) / 2
            let topBaseline = bottomBaseline + bottomFont.capHeight + gap
            bottom.draw(at: NSPoint(x: x(bottom), y: bottomBaseline + bottomFont.descender.rounded(.down)))
            top.draw(at: NSPoint(x: x(top), y: topBaseline + topFont.descender.rounded(.down)))
            return true
        }
        image.isTemplate = true
        return image
    }
}

final class MenuBarSettings: ObservableObject {
    @Published var isShown = false // 不用 @State：新 SDK 中它是宏，只装 Command Line Tools 时无法编译
    @Published var selected = Item.cpu // 当前面板对应的图标
    @Published private(set) var items: Set<Item> {
        didSet { UserDefaults.standard.set(items.map(\.rawValue), forKey: "menuBarItems") }
    }

    init() {
        let saved = (UserDefaults.standard.stringArray(forKey: "menuBarItems") ?? []).compactMap(Item.init)
        items = saved.isEmpty ? [.cpu, .memory, .network, .temperature, .awake] : Set(saved)
    }

    func binding(_ item: Item) -> Binding<Bool> {
        Binding { self.items.contains(item) } set: { on in
            if on { self.items.insert(item) } else if !self.isLast(item) { self.items.remove(item) }
        }
    }

    /// 至少保留一项，否则没有入口能再打开面板。
    func isLast(_ item: Item) -> Bool { items == [item] }
}

/// 防休眠图标左键直接开关、右键打开面板；其余图标点击打开各自的面板。
/// 每一项是独立的状态栏图标：按住 ⌘ 拖动可单独调整位置，系统按 autosaveName 记住位置。
@MainActor
final class MenuBarController: NSObject, NSPopoverDelegate {
    private var popover = NSPopover()
    private let settings: MenuBarSettings
    private let power: Power
    private var statusItems: [Item: NSStatusItem] = [:]
    private var labels: [Item: String] = [:]
    private let makePanel: () -> NSViewController
    private var subscription: AnyCancellable?

    init(monitor: Monitor, settings: MenuBarSettings, power: Power, panel: some View) {
        self.settings = settings
        self.power = power
        makePanel = {
            let controller = NSHostingController(rootView: panel)
            controller.sizingOptions = .preferredContentSize
            return controller
        }
        super.init()
        subscription = monitor.$history.combineLatest(settings.$items, power.$keepNetwork).sink { [weak self] history, items, isAwake in
            MainActor.assumeIsolated { self?.update(history.last!, items, isAwake) }
        }
    }

    private func update(_ sample: Sample, _ items: Set<Item>, _ isAwake: Bool) {
        // 新图标会加在最左侧，倒序创建使初始顺序与设置页一致。
        for item in Item.allCases.reversed() {
            guard items.contains(item) else {
                if let removed = statusItems.removeValue(forKey: item) { NSStatusBar.system.removeStatusItem(removed) }
                labels[item] = nil
                continue
            }
            let statusItem = statusItems[item] ?? add(item)
            let block = item.block(sample)
            let label = item == .awake ? "\(isAwake)" : "\(item.name) \(block.top) \(block.bottom)"
            if labels[item] == label { continue } // 数值没变就不重绘
            labels[item] = label
            if item == .awake {
                statusItem.button?.appearsDisabled = !isAwake
                statusItem.button?.toolTip = "熄屏后不断网：\(isAwake ? "已开启" : "已关闭")"
                statusItem.button?.setAccessibilityLabel(statusItem.button?.toolTip)
            } else {
                statusItem.button?.image = item.image(sample)
                statusItem.button?.setAccessibilityLabel(label)
            }
        }
    }

    private func add(_ item: Item) -> NSStatusItem {
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = item.rawValue
        statusItem.button?.target = self
        statusItem.button?.action = #selector(clicked)
        if item == .awake {
            statusItem.button?.image = item.image(Sample())
            statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        statusItems[item] = statusItem
        return statusItem
    }

    @objc private func clicked(_ button: NSStatusBarButton) {
        guard let item = statusItems.first(where: { $0.value.button === button })?.key else { return }
        let event = NSApp.currentEvent
        let isSecondaryClick = event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true
        if item == .awake, !isSecondaryClick {
            power.keepNetwork.toggle()
            return
        }
        if popover.isShown, settings.selected == item { return popover.performClose(nil) }
        settings.selected = item
        settings.isShown = false
        // 每次新建：上一个弹窗还在关闭动画中时，复用它会让新面板一起消失。
        popover.close()
        popover = NSPopover()
        popover.behavior = .transient
        popover.delegate = self
        popover.contentViewController = makePanel()
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    /// 关闭后销毁面板，否则 SwiftUI 会在后台继续重绘图表。
    func popoverDidClose(_ notification: Notification) {
        (notification.object as? NSPopover)?.contentViewController = nil
    }
}
