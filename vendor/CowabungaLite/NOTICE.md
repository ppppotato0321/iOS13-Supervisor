# Cowabunga Lite —— 转载 / 移植来源说明

本目录下的文件取自开源项目 **Cowabunga Lite**，用于本工具的“不越狱开启监管模式（Cowabunga Lite 方式）”功能。

| 项目 | 内容 |
|---|---|
| 项目名称 | **Cowabunga Lite** |
| 作者 | **leminlimez**（以及 Rory Madden、Avangelista 等贡献者） |
| 版本 | **v2.1.2**（2024-07-02 发布，原仓库已归档） |
| 许可证 | **GNU GPL-3.0**（见同目录 `LICENSE`） |
| 项目地址 | <https://github.com/leminlimez/CowabungaLite> |
| 发行包 | <https://github.com/leminlimez/CowabungaLite/releases/tag/v2.1.2>（`MacOS_12_Cowabunga_Lite.zip`） |

## 转载的代码与二进制文件（未修改）

| 本目录文件 | 来源（Cowabunga Lite v2.1.2） | 说明 |
|---|---|---|
| `CreateBackup.sh` | `Scripts/CreateBackup.sh`（发行包 `Contents/Resources/CreateBackup.sh`，文件字节一致） | Rory Madden 2023；把 `EnabledTweaks` 下的文件生成 `Manifest.mbdb` 旧式部分备份 |
| `idevicebackup2` | 发行包 `Contents/Resources/idevicebackup2` | libimobiledevice 工具（universal x86_64 + arm64），执行 `restore --system --skip-apps` |
| `ideviceinfo` | 发行包 `Contents/Resources/ideviceinfo` | libimobiledevice 工具，用于读取设备名称 / 机型 / 系统版本 |
| `Frameworks/libimobiledevice-1.0.6.dylib` | 发行包 `Contents/Frameworks/` | libimobiledevice 1.0.6 |
| `Frameworks/libusbmuxd-2.0.6.dylib` | 发行包 `Contents/Frameworks/` | libusbmuxd 2.0.6 |
| `Frameworks/libimobiledevice-glue-1.0.0.dylib` | 发行包 `Contents/Frameworks/` | libimobiledevice-glue 1.0.0 |
| `Frameworks/libplist-2.0.3.dylib` | 发行包 `Contents/Frameworks/` | libplist 2.0.3 |

## 移植 / 参考的源码位置（Swift 重写）

| Cowabunga Lite 源码 | 本工具对应实现 |
|---|---|
| `Controllers/MainUtils.swift`（`setSupervision` / `getSupervisionEnabled` / `setSkipSetup` / `setOrganizationName`、`FileLocation.skipSetup` / `skipSetup2` 路径、42 项 `SkipSetup` 列表） | `src/CowabungaLite.swift` 的 `Cowabunga.prepareWorkspace` / `SupervisionSettings` / `skipSetupScreens` |
| `Views/Tools/SupervisionView.swift`（Enable Supervision / Organization Name / Skip Setup 开关） | GUI 新卡片“不越狱开启监管（Cowabunga Lite 移植）”与 CLI `cowabunga enable/disable/info` |
| `DeviceManagement/DeviceManager.swift`（`applyTweaks`：`CreateBackup.sh EnabledTweaks Backup` + `idevicebackup2 -u <UDID> -s Backup restore --system --skip-apps .`） | `Cowabunga.generateBackup` / `Cowabunga.restoreBackup` / `Cowabunga.apply` |
| `FileFolders/Files/SkipSetup/.../CloudConfigurationDetails.plist`、`.../com.apple.purplebuddy.plist` | `Cowabunga.prepareWorkspace` 生成的同名 plist（键值一致） |

## 本工具的改动

- 只截取 **Skip Setup + Enable Supervision + Organization Name** 的最小流程，不包含 Cowabunga Lite 的主题、状态栏、定位、OTA Killer 等其他功能。
- 增加版本门禁：仅允许 **iOS 15.0 – 17.x**（按本工具要求把最高版本设为 **iOS 17**），iOS 18 及以上直接拒绝；iOS 15 以下不支持。
- 增加“仅生成备份、不写入设备”的演练模式、工作区与 `meta.json` 记录（均在 `~/Documents/iOS13监管模式备份/Cowabunga/`）。

> Cowabunga Lite 以 GNU GPL-3.0 发布；本工具按其许可证要求保留 `LICENSE` 并在此注明来源与修改。
