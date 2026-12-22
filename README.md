<div align="center">
  <img src="./icon/icon.png" alt="MacStats" width="128" />
  <h1>MacStats</h1>
  <p>轻量的 macOS 状态栏监控工具，可以调风扇，也能让 Mac 熄屏后不断网。</p>
  <p>
    <a href="https://github.com/ryanzhangtianran/MacStats/releases/latest"><img src="https://img.shields.io/github/v/release/ryanzhangtianran/MacStats?label=%E7%89%88%E6%9C%AC" alt="最新版本" /></a>
    <img src="https://img.shields.io/badge/macOS-14%2B-blue" alt="macOS 14+" />
    <img src="https://img.shields.io/badge/Apple%20%E8%8A%AF%E7%89%87-arm64-blue" alt="Apple 芯片" />
  </p>
</div>

![状态栏图标、CPU 面板、温度与风扇面板和设置](./docs/preview.png)

## 功能

| 项目 | 状态栏显示 | 点开后 |
| :-- | :-- | :-- |
| CPU、GPU | 使用率 | 历史曲线；CPU 另有用户和系统占比 |
| 内存 | 使用率 | App、联动、已压缩和交换的用量 |
| 存储 | 使用率 | 已用、可用和总容量 |
| 网络 | 上传和下载速度 | 历史曲线 |
| 温度与风扇 | CPU 平均温度 | CPU 最热点、GPU 温度、风扇转速和手动调速 |
| 防休眠 | 开关状态 | 左键直接开关，右键打开面板 |

- **独立图标**：每一项都是单独的状态栏图标，按住 ⌘ 拖动可调整位置，在设置里选择显示哪些。
- **风扇调速**：自动或手动切换。CPU 达到 100°C 时强制全速，退出 App 后恢复系统自动调速。
- **熄屏后不断网**：屏幕照常熄灭，系统保持唤醒。另有屏幕常亮、立即熄屏和登录时启动。

## 下载

需要 macOS 14 或更高版本，仅支持 Apple 芯片。温度和风扇只在 M4 上验证过。

### Homebrew（推荐）

```sh
brew trust --tap ryanzhangtianran/tap
brew install --cask ryanzhangtianran/tap/macstats
```

第一行是信任这个安装源，只需执行一次。以后用 `brew upgrade` 更新。

### 安装包

从 [Releases](https://github.com/ryanzhangtianran/MacStats/releases/latest) 下载 `.dmg`，打开后把 MacStats 拖到“应用程序”。

### 首次打开

MacStats 没有经过 Apple 公证，首次打开可能被系统拦下。这时**不要选“移到废纸篓”**：

1. 关掉提示。
2. 打开“系统设置 › 隐私与安全性”，找到 MacStats，点“仍要打开”。

## 常见问题

**为什么调风扇要输入密码？**

写入风扇转速需要 root 权限。第一次切到“手动”时，MacStats 会安装一个只负责调速的小助手，位置是 `/Library/PrivilegedHelperTools/local.macstats.fan`，只有管理员账户能运行。只看温度和转速不需要它。App 更新后可能要再输一次密码。

**合上笔记本盖子还能保持联网吗？**

不能保证。防休眠只阻止闲置时的自动休眠，合盖或手动选择“睡眠”时系统仍会休眠。

**怎么卸载？**

用 Homebrew 安装的，助手会一并删除：

```sh
brew uninstall --cask macstats
```

手动安装的，先退出并删除 MacStats，再删除助手：

```sh
sudo rm /Library/PrivilegedHelperTools/local.macstats.fan
```

## 开发

需要 Command Line Tools（`xcode-select --install`），不需要 Xcode。

```sh
./build.sh                  # 生成 build/MacStats.app 并自检
./build.sh dmg              # 再打包成 .dmg
swift icon/make-icon.swift  # 修改图标后重新生成
```

发布新版本：把 `Info.plist` 里的 `CFBundleShortVersionString` 改成新版本号并提交，再推送带说明的标签。GitHub Actions 会自动构建、签名并发布，标签说明就是更新内容。

```sh
git tag -a v1.2.3 -m "- 更新内容"
git push origin main v1.2.3
```
