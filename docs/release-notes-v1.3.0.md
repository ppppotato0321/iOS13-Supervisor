# iOS13监管模式 v1.3.0（macOS）

适用于 macOS 12.0 及以上（Intel + Apple Silicon 通用版，ad-hoc 签名）的 iOS 监管模式工具。

## 功能

- **开启 / 关闭监管模式（iOS 13，越狱 + OpenSSH）**：通过 USB（usbmuxd）转发 SSH 修改 `CloudConfigurationDetails.plist` 的 `IsSupervised` 键；写前备份、写后回读校验，可自动重启设备生效。
- **延迟升级（DelayOTA）**：在线获取仍可延迟升级的 iOS / iPadOS / tvOS / macOS 版本列表（来自 dhinakg.github.io/delayed-otas），下载对应的 `.mobileconfig` 描述文件到 `~/Downloads/iOS13监管模式-延迟升级`。
- **不越狱开启监管（转载 / 移植自 Cowabunga Lite，仅 iOS 15.0 – 17.x）**：移植自 **Cowabunga Lite v2.1.2**（作者 leminlimez 及贡献者，GNU GPL-3.0，<https://github.com/leminlimez/CowabungaLite>）的“备份部分恢复”流程；按需求把最高支持版本设为 **iOS 17**（iOS 18 及以上直接拒绝）。
- 同时提供图形界面与命令行（`iOS13监管模式.app/Contents/MacOS/iOS13Supervisor`）。

## 下载与安装

1. 下载 `iOS13-Supervisor-v1.3.0-macOS-universal.zip`，用 `SHA256SUMS.txt` 校验 SHA-256。
2. 解压得到 `iOS13监管模式.app`，拖到「应用程序」。
3. 本应用为 ad-hoc 签名，首次打开若被 Gatekeeper 拦截：右键 → 打开，或终端执行：
   ```bash
   xattr -cr "/Applications/iOS13监管模式.app"
   ```

## 转载署名（GPL-3.0）

- **Cowabunga Lite** — 作者 leminlimez（及 Rory Madden、Avangelista 等贡献者），版本 v2.1.2，许可证 GNU GPL-3.0。
- 项目地址：<https://github.com/leminlimez/CowabungaLite>
- 本工具保留了原项目 `LICENSE` 全文，在 `vendor/CowabungaLite/NOTICE.md`、应用内「署名与来源」按钮、命令行 `--credits` 与每次运行日志中注明来源，并说明修改（只截取 SkipSetup / 监管最小流程 + 最高 iOS 17 门禁 + 演练模式）。
- 详细说明、测试记录与免责声明见仓库 README。
