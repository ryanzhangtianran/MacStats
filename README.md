<h1 align="center">
  <img src="./icon/icon.png" alt="MacStats" width="128" />
  <br>
  MacStats
</h1>

macOS 状态栏监控工具：CPU、GPU、内存、存储、网络、温度与风扇，外加防休眠开关。

## 下载

到 [Releases](https://github.com/ryanzhangtianran/MacStats/releases) 下载 `.dmg`，打开后把 MacStats 拖到“应用程序”。支持 macOS 14+（Apple 芯片），温度和风扇只在 M4 上验证过。

应用未经 Apple 公证，首次打开会被拦下。不要选“移到废纸篓”，先关掉提示，再到“系统设置 › 隐私与安全性”点“仍要打开”。

## 功能

- 每一项是独立的状态栏图标，按住 ⌘ 拖动可调整位置，点击查看各自的面板；在设置里选择显示哪些。
- 温度面板里可以手动调节风扇转速，CPU 过热时自动全速。
- 防休眠图标：左键开关“熄屏后不断网”，右键打开面板。
- 屏幕常亮、立即熄屏、登录时启动。

## 风扇助手

第一次切到“手动”调速时，会要求输入密码，把一个以 root 运行的助手装到
`/Library/PrivilegedHelperTools/local.macstats.fan`，只有管理员账户能运行。助手有更新时会再要求一次。
App 退出或崩溃后，助手会恢复系统自动调速。

## 卸载

先退出 MacStats 并删除 App，再删除助手：

```sh
sudo rm /Library/PrivilegedHelperTools/local.macstats.fan
```

## 构建

需要 Command Line Tools（`xcode-select --install`），不需要 Xcode。

```sh
./build.sh                  # 生成 build/MacStats.app 并自检
./build.sh dmg              # 再打包成 .dmg
swift icon/make-icon.swift  # 修改图标后重新生成
```

## 发布

把 `Info.plist` 里的 `CFBundleShortVersionString` 改成新版本并提交，再推送带说明的标签，GitHub Actions 会自动构建并发布，标签说明就是更新内容：

```sh
git tag -a v1.0.2 -m "- 更新内容"
git push origin main v1.0.2
```
