# MacStats

macOS 状态栏监控工具：CPU、GPU、内存、存储、网络、温度与风扇，外加防休眠开关。只在 M4 上验证过。

## 构建

需要 Command Line Tools（`xcode-select --install`），不需要 Xcode。

```sh
./build.sh                 # 生成 build/MacStats.app 并自检
open build/MacStats.app
```

## 风扇助手

第一次切到“手动”调速时，会要求输入密码，把一个以 root 运行的助手装到
`/Library/PrivilegedHelperTools/local.macstats.fan`。助手代码有改动时会再要求一次。
App 退出或崩溃后，助手会恢复系统自动调速。

## 卸载

先退出 MacStats 并删除 App，再删除助手：

```sh
sudo rm /Library/PrivilegedHelperTools/local.macstats.fan
```
