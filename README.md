# DeepMind 原生 iOS 壳

WKWebView 加载 https://vm-jp3.tail6b378c.ts.net/ （DeepMind 复刻版），
原生震动桥：注入脚本把网页的 `navigator.vibrate(pattern)` 接到 iOS
Taptic Engine（UIImpactFeedbackGenerator），网页现有 haptic() 不用改就能真震。
另外暴露 `window.DeepMindNative.haptic('light'|'medium'|'heavy'|'selection'|'success'|'warning'|'error')`。

其他：登录态持久保存、下拉刷新、外部链接跳系统浏览器、JS 弹窗原生化、
相册/相机/麦克风权限文案已配。最低 iOS 16。

## 产出 IPA（二选一，都不用付费开发者账号）

### 路线 A：GitHub Actions 云端 Mac 编译（推荐，无 Mac 也行）
1. 把本目录推到一个 GitHub 仓库（公开仓 Actions 免费）。
2. Actions 页手动运行 "Build unsigned IPA"，或 push 到 main 自动跑。
3. 下载 artifact `DeepMind-unsigned-ipa`，里面是未签名 IPA。

### 路线 B：借到 Mac 时本地编译
```bash
./build-ipa.sh   # 产出 DeepMind-unsigned.ipa
```
或直接 Xcode 打开 DeepMind.xcodeproj，Signing 里选自己的免费 Apple ID，
连手机点 Run 就能装（7 天有效）。

## 免费签名安装（Windows 台式机就能做）
1. 台式机装 AltServer（altstore.io），手机装 AltStore，按官网步骤配对
   （需要数据线连一次，之后 Wi-Fi 自动续签）。
   也可以用 SideStore（sidestore.io），不用电脑常开，但要装 WireGuard 配置。
2. AltStore 里 + 号选 `DeepMind-unsigned.ipa`，用自己的 Apple ID 签名安装。
   Apple ID 密码只在 AltStore 官方界面里输，不要给任何人。
3. 手机 设置 → 通用 → VPN与设备管理 → 信任自己的开发者证书。

## 免费签名的限制（苹果规定，不是 App 的问题）
- 7 天过期：AltStore/SideStore 在同一 Wi-Fi 下会自动续签；过期打不开就重新签一次，数据不丢。
- 免费账号同时最多装 3 个自签 App。
- 没有推送通知权限（免费签名不支持 APNs），其他功能不受影响。
- 想省掉续签：苹果开发者年费 99 美元，或继续用网页版 PWA。

## 改地址
`DeepMind/ContentView.swift` 里 `homeURL` 一行。
