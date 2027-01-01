# iOS 13 监管模式工具（macOS）

给**已越狱的 iOS 13 设备**一键开启 / 关闭“监管模式（Supervised）”的原生 macOS 应用，并内置**延迟升级（DelayOTA）描述文件在线下载**与**不越狱开启监管（转载 / 移植自 Cowabunga Lite，仅 iOS 15.0 – 17.x）**。自带图形界面和命令行两种用法。

> GitHub 仓库：<https://github.com/ppppotato0321/iOS13-Supervisor> · 已编译成品（macOS 通用版 zip）在 [Releases](https://github.com/ppppotato0321/iOS13-Supervisor/releases) 下载，由 GitHub Actions 自动编译。

- 监管模式：通过 USB（usbmuxd）转发 SSH 连接到设备，修改 `CloudConfigurationDetails.plist` 中的 `IsSupervised` 键，写前自动备份本机、写后自动回读校验，并可自动重启设备让设置生效。
- 延迟升级：在线获取当前仍可延迟升级的 iOS / iPadOS / tvOS / macOS 版本列表，下载对应的 `.mobileconfig` 描述文件到本机（`~/Downloads/iOS13监管模式-延迟升级`）。
- 不越狱开启监管（v1.3.0 新增）：把开源项目 **Cowabunga Lite**（作者 leminlimez，GPL-3.0，v2.1.2）的“备份部分恢复”流程移植进本工具，不需要越狱、不需要 SSH 密码；按需求把最高系统版本设为 **iOS 17**（只允许 iOS 15.0 – 17.x，iOS 18 及以上直接拒绝）。

![界面截图](docs/screenshot.png)

> 截图为本机（macOS 15.8.4，深色外观）实际启动 `iOS13监管模式.app` 的画面：自动发现已连接的 iPhone SE，自下而上依次是“延迟升级描述文件（DelayOTA）”卡片和 v1.3.0 新增的“不越狱开启监管（Cowabunga Lite 移植）”卡片。

## 一、交付物

| 路径 | 说明 |
|---|---|
| `iOS13监管模式.app` | 可直接双击运行的 macOS 原生应用（x86_64 + arm64 通用二进制，已 ad-hoc 签名），内含 GUI 与命令行（版本 1.3.0）；仓库不存二进制，用 `build_app.sh` 或从 Releases 下载 |
| `build_app.sh` | 一键重新编译并组装 `.app`（`bash build_app.sh`；`UNIVERSAL=1 bash build_app.sh` 产出 Intel + Apple Silicon 通用版） |
| `scripts/fetch_vendor.sh` | 下载 Cowabunga Lite v2.1.2 官方发布包，把转载的 7 个二进制放进 `vendor/CowabungaLite`（带 SHA-256 校验） |
| `scripts/make_icon.sh` + `scripts/make_icon.swift` | 没有 `assets/AppIcon.icns` 时用代码生成应用图标（蓝底手机 + 盾牌 + 挂锁） |
| `.github/workflows/build-release.yml` | GitHub Actions：拉取 vendor → 跑自测 → 编译通用版 → 打包 zip 并发布 Release |
| `src/` | Swift 源码（AppKit，无第三方 Swift 依赖；用户态工具只有系统自带的 `ssh`、`curl` 级别） |
| `vendor/CowabungaLite/` | **转载自 Cowabunga Lite v2.1.2 的代码与二进制**（`CreateBackup.sh`、`ideviceinfo`、`idevicebackup2`、4 个动态库、`LICENSE` GPL-3.0 全文、`NOTICE.md` 署名与移植说明）；仓库只存文本，二进制由 `scripts/fetch_vendor.sh` 下载 |
| `tests/run_tests.sh` + `tests/main.swift` | 离线自测（238 项，不修改设备；未连接 USB 设备时自动跳过 4 项真机用例），夹具在 `tests/fixtures/` |
| `assets/` | 应用图标源文件与 `AppIcon.icns`（二进制不入库） |
| `docs/screenshot.png` | 实际运行截图 |

## 二、使用前提

**已越狱方式（iOS 13）：**

1. 设备是 **iOS 13（13.0–13.7）**，并且**已经越狱**（unc0ver / checkra1n 等），当前处于越狱环境。
2. 越狱环境里**已安装 OpenSSH**（Cydia / Sileo / Zebra 搜索 `OpenSSH` 安装），root 默认密码为 `alpine`。
3. 用 **USB 数据线**连接 Mac，手机解锁并点“信任此电脑”。
4. 原理上只修改设备上已有的配置文件，不抹机、不刷机；但**未越狱的普通 iOS 13 设备无法使用越狱方式**（没有 SSH，也没有权限改这个文件）。

**不越狱方式（转载 / 移植自 Cowabunga Lite）：**

1. 设备系统为 **iOS 15.0 – 17.x**（本工具按需求把最高版本设为 **iOS 17**；iOS 18 / 26 / 27 会直接拒绝，iOS 15 以下也不支持）。
2. 不需要越狱、不需要安装 OpenSSH / SSH 密码。
3. 用 **USB 数据线**连接 Mac，手机解锁并点“信任此电脑”，并**先关闭“查找我的 iPhone”**（`idevicebackup2 restore` 需要）。
4. 强烈建议先用访达 / iTunes 做一次 **整机备份**。

> 重启后越狱环境会退出（需要重新打开 unc0ver 等工具激活越狱），**监管模式会保留**，不会因为重新越狱而消失。

## 三、图形界面用法（推荐）

1. 双击 `iOS13监管模式.app` 打开（首次若被 Gatekeeper 拦截：右键 → 打开；或终端执行 `xattr -cr "iOS13监管模式.app"`）。
2. 工具栏“设备”下拉框会自动列出已连接的设备（如 `1. 设备 00008120…3D4E5F60（USB）`）；没看到就点**刷新设备**。
3. 确认 **SSH 密码**（默认 `alpine`）和 **组织名称**（默认“个人设备”，会显示在“关于本机”的监管提示里）。
4. 点 **读取状态**：窗口里会显示设备型号、iOS 版本、`CloudConfigurationDetails.plist` 是否存在、当前 `IsSupervised` 值、属主 / 权限 / 大小。
5. 点 **开启监管模式** → 确认弹窗 → 程序依次完成：
   - 读取设备原文件并备份到 Mac 本机；
   - 写入 `IsSupervised = true`（保留原有的全部其他键和 XML / binary 格式；若原文件不存在则用内置模板新建）；
   - 回读校验必须为 `true`，否则报错；
   - 勾选了“写入配置后自动重启设备”（默认勾选）时发送 `reboot`。
6. 重启完成后在设备上验证：**设置 → 通用 → 关于本机**，设备名称下方会出现“此 iPhone 受监督。……可以监视您的互联网流量并定位此设备。”

其他按钮：

- **关闭监管模式**：把 `IsSupervised` 改回 `false` 并（可选）重启，同样先备份、后校验。
- **用备份恢复…**：选择一个本机备份的 `CloudConfigurationDetails.plist` 覆盖回设备（恢复前还会把设备当前状态再备份一次）。
- **打开备份文件夹**：在 Finder 中打开 `~/Documents/iOS13监管模式备份`。

### 延迟升级描述文件（DelayOTA）卡片

1. 先确保设备已开启监管模式（步骤 5）。
2. 点 **在线获取列表**：程序从 `dhinakg.github.io/delayed-otas` 拉取实时数据（主站失败时自动回退到 `raw.githubusercontent.com` 的 gh-pages 原始文件），下拉列表会列出全部**可下载**的版本，如
   `iOS Legacy v4｜iOS 18.7.12 (22H390)｜延迟 53 天｜2027-03-21 08:00（剩 78 天）`。
   - “当前最新”的版本不需要描述文件，不会出现在下拉列表里。
   - **备用（Alternate）分支**条目会在最前面加 `⚠ 备用分支(同延迟主分支：…)` 标记，选中时列表下方会显示橙色说明；在日志里也会单独提示这类条目的数量与含义（见下文“延迟升级（DelayOTA）描述文件”原理）。
3. 选好版本 → 点 **下载描述文件**：程序在线获取模板，把 `{DELAYPERIOD}` 替换为该版本的延迟天数并校验后，保存到
   `~/Downloads/iOS13监管模式-延迟升级/DelayOTA_<平台>_<版本>_<编译号>_delay<天数>d.mobileconfig`（备用分支条目末尾多一个 `_alternate`），并自动在访达中定位该文件；若选的是备用分支条目，日志会先给出橙色提醒（它和同延迟天数的主分支版本是同一个文件）。
4. 把 `.mobileconfig` 传到设备（隔空投送 AirDrop，或用“文件”/聊天工具发送），在设备上 **设置 → 已下载描述文件 → 安装**，按提示重启。
5. 设备上 **设置 → 通用 → 软件更新** 检查更新，应出现目标版本；安装更新即可（越狱设备升级前建议先清理越狱环境）。
6. **打开下载文件夹**：在 Finder 中打开下载目录。

> 延迟升级描述文件利用的是 Apple 给受监督设备保留的约 90 天延迟窗口，必须设备处于监管模式才会生效；Apple 可能随时关闭某个版本，以列表里显示的有效期为准。

### 不越狱开启监管（Cowabunga Lite 移植）卡片

> **转载 / 移植署名**：功能流程、SkipSetup 键值与 `CreateBackup.sh` 来自开源项目 **Cowabunga Lite**（作者 **leminlimez** 及贡献者，版本 **v2.1.2**，许可证 **GNU GPL-3.0**，项目地址 <https://github.com/leminlimez/CowabungaLite>）。完整转载清单与改动见 `vendor/CowabungaLite/NOTICE.md`，也可在窗口里点 **署名与来源** 查看。

1. 在窗口最上方“设备”下拉框选中要操作的设备（不需要 SSH 密码，也不需要越狱）。
2. 点 **检测兼容性**：程序调用 Cowabunga Lite 发行包自带的 `ideviceinfo` 读取设备名称 / 机型 / 系统版本，并判定是否在 **iOS 15.0 – 17.x** 范围内（日志里会显示设备信息、支持判定与来源署名）。
3. 确认上方 **组织名称**（必填，会写进 `OrganizationName`，显示在“关于本机”的监管提示里）。
4. 点 **不越狱开启监管** → 确认弹窗 → 程序依次完成：
   - 读取设备版本并做门禁校验，**低于 iOS 15 或高于 iOS 17 直接拒绝**（不会创建工作区）；
   - 在 `~/Documents/iOS13监管模式备份/Cowabunga/<UDID>/<时间>_cowabunga-enable/` 生成 `EnabledTweaks/` 下的 `CloudConfigurationDetails.plist`（`IsSupervised=true`、`OrganizationName`、`CloudConfigurationUIComplete=true`、42 项 `SkipSetup`）与 `com.apple.purplebuddy.plist`（`SetupDone=true`、`SetupFinishedAllSteps=true`、`UserChoseLanguage=true`）；
   - 运行 `CreateBackup.sh EnabledTweaks Backup` 生成 `Manifest.mbdb` 部分备份；
   - 运行 `idevicebackup2 -u <UDID> -s Backup restore --system --skip-apps .` 写回设备；
   - 写一份 `meta.json` 记录时间、设备、动作与转载署名。
5. 完成后设备会重启。重启后 **设置 → 通用 → 关于本机**，设备名称下方出现“此 iPhone 受监督……”即成功。
6. **iOS 17.2 及以上**重启后若出现 “iPhone Partially Set Up” 页面，请点 **Continue with Partial Setup**（不要点 Erase All Content and Settings）。

其他按钮：

- **不越狱关闭监管**：同样走上述流程，但写出 `IsSupervised=false`、空的 `OrganizationName`（工作区后缀 `_cowabunga-disable`）。
- **署名与来源**：弹出完整的转载署名（项目名、作者、版本、许可证、项目地址、转载的代码 / 二进制清单）。
- 卡片底部固定显示：`转载/移植自 Cowabunga Lite v2.1.2（作者 leminlimez · GPL-3.0）· https://github.com/leminlimez/CowabungaLite`。

## 四、命令行用法

`.app` 里的可执行文件本身就是命令行程序。为方便可先建别名：

```bash
alias i13sup="/Applications/iOS13监管模式.app/Contents/MacOS/iOS13Supervisor"
```

| 命令 | 说明 |
|---|---|
| `i13sup list` | 列出已连接设备（序号、UDID、USB/Wi-Fi） |
| `i13sup status [-d 设备] [-p 密码]` | 读取设备型号、iOS 版本与当前监管状态 |
| `i13sup enable [-d 设备] [-p 密码] [--org 组织名] [--no-reboot]` | 开启监管模式（先备份、回读校验、默认自动重启） |
| `i13sup disable [-d 设备] [-p 密码] [--no-reboot]` | 关闭监管模式 |
| `i13sup restore <备份.plist> [-d 设备] [-p 密码] [--no-reboot]` | 用指定备份文件恢复 |
| `i13sup backups` | 按时间列出本机所有备份 |
| `i13sup delayota list` | 在线获取仍可延迟升级的版本列表（可下载的带 `[n]` 序号） |
| `i13sup delayota download <序号\|版本>` | 下载描述文件；序号如 `8`，版本如 `18.7.12`、`22H390`、`"iOS 18.7.12"` |
| `i13sup delayota open` | 在访达中打开 `~/Downloads/iOS13监管模式-延迟升级` |
| `i13sup delayota help` | 延迟升级子命令帮助 |
| `i13sup cowabunga info [-d 设备]` | [不越狱] 用 `ideviceinfo` 读取设备信息并判定是否在 iOS 15.0 – 17.x 支持范围（支持退出码 0，不支持退出码 3） |
| `i13sup cowabunga enable [-d 设备] [--org 组织名] [--prepare-only] [--backup-dir 目录]` | [不越狱] 用 Cowabunga Lite 方式开启监管（转载/移植自 Cowabunga Lite v2.1.2，作者 leminlimez，GPL-3.0） |
| `i13sup cowabunga disable [-d 设备] [--org 组织名] [--prepare-only] [--backup-dir 目录]` | [不越狱] 用 Cowabunga Lite 方式关闭监管 |
| `i13sup cowabunga credits` | 打印完整的转载署名（项目名 / 作者 / 许可证 / 源码地址 / 转载清单） |
| `i13sup cowabunga help` | 不越狱子命令帮助 |
| `i13sup --help` / `--version` | 帮助 / 版本号（1.3.0） |

通用选项：

| 选项 | 默认 | 说明 |
|---|---|---|
| `-d, --device` | 第一台 | 设备序号（从 1 开始）、完整 UDID 或 UDID 后缀 |
| `-p, --password` | `alpine` | 设备 root 的 SSH 密码（仅越狱方式使用，`cowabunga` 不需要） |
| `--port` | `22` | 设备上的 SSH 端口（仅越狱方式使用） |
| `--org` | `个人设备` | `enable` 与 `cowabunga enable/disable`：写入的组织名称 |
| `--no-reboot` | 关 | 越狱方式：写入后不自动重启（需要自己手动重启才生效） |
| `--prepare-only` | 关 | 仅 `cowabunga enable/disable`：只生成工作区与 `Backup/`，**不写入设备**（演练） |
| `--backup-dir` | `~/Documents/iOS13监管模式备份` | 本机备份目录（`cowabunga` 工作区放在其下 `Cowabunga/<UDID>/`） |
| `--gui` | — | 强制打开图形界面 |

示例：

```bash
# 看设备
i13sup list
# 读状态（当前设备 22 端口被拒时会给出中文排查提示）
i13sup status -p alpine
# 开启监管，组织名“我的工作室”，写完自动重启
i13sup enable --org "我的工作室"
# 不重启，只写配置
i13sup enable --no-reboot
# 关闭监管
i13sup disable
# 列出并恢复某个备份
i13sup backups
i13sup restore ~/Documents/iOS13监管模式备份/00008120-000A1B2C3D4E5F60/20270102-003000_enable/CloudConfigurationDetails.plist
# 在线查看可延迟升级的版本，并按版本号下载描述文件
i13sup delayota list
i13sup delayota download 18.7.12
# 不越狱方式（Cowabunga Lite 移植）：检测兼容性 → 开启监管 → 关闭监管
i13sup cowabunga info
i13sup cowabunga enable --org "我的工作室"
i13sup cowabunga disable
# 演练：只生成本机 Backup，不写入设备
i13sup cowabunga enable --prepare-only
# 查看转载署名
i13sup cowabunga credits
```

## 五、原理与写入位置

### 监管模式

- 设备路径（iOS 13+）：
  ```
  /var/containers/Shared/SystemGroup/systemgroup.com.apple.configurationprofiles/Library/ConfigurationProfiles/CloudConfigurationDetails.plist
  ```
  其中的 `IsSupervised`（布尔值）决定设备是否处于监管模式。
- 若同目录存在 `CloudConfigurationSetAsideDetails.plist` 且里面带 `IsSupervised` 键，会一并同步修改。
- 修改方式：程序通过 usbmux 把设备 22 端口转发到本机 `127.0.0.1` 随机端口，用系统自带的 `/usr/bin/ssh` 登录 `root@127.0.0.1`（密码经临时 `SSH_ASKPASS` 脚本传入，脚本与密码文件权限 0600，用完即删）。
- 写文件时先上传到 `/tmp/.i13sup_<随机>`，再 `cat > 原文件` 原地覆盖以**保留原属主和权限**；原文件不存在时才复制并 `chown root:wheel` + `chmod 644`。
- 首次覆盖前会在设备原文件旁留一份 `CloudConfigurationDetails.plist.ios13sup.bak`。
- 写入后立即回读并解析校验 `IsSupervised` 是否符合预期；不符合直接报错。
- 重启（`reboot`）后 SpringBoard 重新读取该配置，监管状态生效。**必须重启才会生效**。

内置模板（原文件不存在时新建）包含 `AllowPairing=true`、`CloudConfigurationUIComplete=true`、`ConfigurationWasApplied=true`、`ConfigurationSource=0`、`PostSetupProfileWasInstalled=true`、`IsSupervised=true`、`OrganizationName`、随机 UUID 的 `OrganizationMagic` 以及其他 `Organization*` / `SkipSetup` / `SupervisorHostCertificates` 字段。

### 延迟升级（DelayOTA）描述文件

- 数据来源：`https://dhinakg.github.io/delayed-otas.html`
  - 版本 JSON（页面每约 30 分钟刷新）：`https://dhinakg.github.io/check-pallas/minified-v3.json`
  - 描述文件模板：`https://dhinakg.github.io/check-pallas/template.mobileconfig`
  - 备用地址（主站失败时自动尝试）：`https://raw.githubusercontent.com/dhinakg/check-pallas/gh-pages/` 下的同名文件。
- 模板是一个 `PayloadType = Configuration` 的配置描述文件，内含一条 `com.apple.applicationaccess`（Restrictions）负载：
  - `forceDelayedSoftwareUpdates = true`（启用“推迟软件更新”限制）
  - `enforcedSoftwareUpdateDelay = N`（推迟 N 天，N 取 1–90；即该版本发布后第 N 天起设备才会看到它）
  - 显示名 `OTA Delay - N Days`，`PayloadOrganization = Dhinak G`
- 程序把模板里的 `{DELAYPERIOD}` 全部替换成该版本的 `delay` 值，并回读校验 `PayloadType`、两个关键键值是否正确，才写入文件。
- 该限制只在**受监督（Supervised）设备**上生效，所以本工具先做的“开启监管模式”正好是它的前置条件。Apple 为受监督设备保留约 90 天的延迟窗口，窗口内即使旧版已停止普通签名，设备仍可通过该描述文件看到并 OTA 升级到该版本。
- 列表里的“Latest available”条目（`latest=true`，`delay=0`）是当前最新版，不需要也不能用延迟描述文件；`mdm_only=true` 的条目仅 MDM 可用，也不提供下载；`alternate=true` 的“备用方案”需要 iOS 14.5+。
- **备用（Alternate）分支与主分支成对出现**：以 iOS 分组为例，`delay=90` 有 `iOS 27.0.1 (24A446)`（主分支）和 `iOS 26.7.1 (23H30)`（`alternate=true`，备用分支）；`delay=67` 有 `iOS 27.2 (24B119)` 与 `iOS 26.7.2 (23H128)`；`delay=53` 有 `iOS 27.2.1 (24B156)` 与 `iOS 26.7.3 (23H131)`。同一对里的两个条目延迟天数、失效时间完全相同，生成的描述文件**字节完全相同**（模板全文只有 `{DELAYPERIOD}` 一个变量，不含版本号；2027-01-02 实测线上模板：delay 90 → 6650 字节 `sha256=4b3f06e6936d740bb8531c9e34cf87a43e7a64da02a833d2c249ee75cba8f9a0`，delay 67 → 6650 字节 `sha256=2ddbb89c5078ad2ffd87decd87f1b88c9bf53dc93f5a1ef97c75094af282e834`）。
- **手机显示哪个版本，由设备向 Apple 更新服务器（Pallas，`gdmf.apple.com/v2/assets`）查询的结果决定，不由文件名决定**。设备装上描述文件后会带着 `DelayPeriod=N` 去查询。2027-01-02 用 iPhone SE2 的标识（`ProductType=iPhone12,8`、`HWModelStr=D79AP`、`Supervised=true`）实测：
  - 主受众（默认）：delay 90 → **27.0.1**（响应里同时带 `EnableAlternateAssetAudience=1`、`AlternateAssetAudienceUUID=c724cb61-e974-42d3-a911-ffd4dce11eda`）；delay 67 → **27.2**；delay 53 → 27.2.1；delay 18 → 27.3。
  - 备用受众（`c724cb61-…`，Apple 的“iOS security updates”受众）：delay 90 → **26.7.1**；delay 67 → **26.7.2**；delay 53 及更短 → 26.7.3。
  - 结论：26.7.x 是 iOS 27 机型的“安全更新备用分支”。只有会跟着 `AlternateAssetAudienceUUID` 去查备用受众的设备（dhinakg 页面标注 **Alternate - iOS/iPadOS 14.5+ required**）才会看到 26.7.x；iOS 13 设备不支持备用受众，只会显示主受众的 27.x。所以 iOS 13.6 上安装“26.7.1”的描述文件后软件更新显示 27.0.1、安装“26.7.2”的显示 27.2 是 Apple 服务器的正常行为，不是本工具生成文件出错。
- 从 v1.2.0 起：GUI 下拉列表与命令行 `delayota list` 会给备用条目加 `⚠ 备用分支` 标记并注明对应的同延迟主分支版本；选中 / 下载备用条目时，GUI 橙色说明、日志与命令行 `delayota download` 都会给出上述解释；备用条目的下载文件名带 `_alternate` 后缀，避免和主分支文件混淆。
- iOS 13–14.4 设备若确实想走旧分支：dhinakg 页面给 <iOS 14.5 设备的替代方案指向 <https://ios.cfw.guide/updating-blobless/>（需越狱，安装 Dahlia 插件 + Dallas 版本描述文件，把更新查询重定向到 Dallas 服务器）；这是另一套方法，不是普通 `.mobileconfig` 能做到的，本工具未集成也未在真机上验证。

### 不越狱开启监管（Cowabunga Lite 方式）

- 来源：**Cowabunga Lite**（作者 leminlimez 等，v2.1.2，GPL-3.0，<https://github.com/leminlimez/CowabungaLite>，原仓库 2024-07-02 归档）。本工具按 GPL-3.0 保留其 `LICENSE` 并在 `vendor/CowabungaLite/NOTICE.md`、GUI 卡片、`--credits` 输出与每次运行的日志里署名。
- 流程与 Cowabunga Lite 的 `DeviceManager.applyTweaks()` 相同（只是用 Swift 重新组织了调用）：
  1. **生成 SkipSetup 文件**（对应其 `MainUtils.setSupervision` / `setSkipSetup` / `setOrganizationName`）：
     - `EnabledTweaks/ConfigProfileDomain/Library/ConfigurationProfiles/CloudConfigurationDetails.plist`：`IsSupervised`（布尔）、`OrganizationName`、`CloudConfigurationUIComplete`（= SkipSetup 开关，本工具固定 `true`）、`SkipSetup`（42 项，与 Cowabunga Lite 源码逐项一致：WiFi、Location、Restore、SIMSetup、Android、AppleID、IntendedUser、TOS、Siri、ScreenTime、Diagnostics、SoftwareUpdate、Passcode、Biometric、Payment、Zoom、DisplayTone、MessagingActivationUsingPhoneNumber、HomeButtonSensitivity、CloudStorage、ScreenSaver、TapToSetup、Keyboard、PreferredLanguage、SpokenLanguage、WatchMigration、OnBoarding、TVProviderSignIn、TVHomeScreenSync、Privacy、TVRoom、iMessageAndFaceTime、AppStore、Safety、Multitasking、ActionButton、TermsOfAddress、AccessibilityAppearance、Welcome、Appearance、RestoreCompleted、UpdateCompleted）。
     - `EnabledTweaks/ManagedPreferencesDomain/mobile/com.apple.purplebuddy.plist`：`SetupDone=true`、`SetupFinishedAllSteps=true`、`UserChoseLanguage=true`。
  2. **生成部分备份**：调用转载的 `CreateBackup.sh EnabledTweaks Backup`（cwd = 工作区）。脚本把 `ConfigProfileDomain` 映射为 `SysSharedContainerDomain-systemgroup.com.apple.configurationprofiles`，写出 `Manifest.mbdb`（旧式备份清单）、按 `sha1(域-路径)` 命名的数据文件，以及 `Info.plist`、`Status.plist`、`Manifest.plist`（含 `BackupKeyBag`、`SystemDomainsVersion=20.0`、`Version=9.1`）。
  3. **写回设备**：调用转载的 `idevicebackup2 -u <UDID> -s Backup restore --system --skip-apps .`（cwd = 工作区）。这是 Apple 未公开的“按备份还原系统域个别文件”路径，所以无需越狱。
- **版本门禁**（本工具新增，按需求）：`Cowabunga.support(for:)` 解析 `ProductVersion` 主版本号——`< 15` → 不支持（tooOld），`> 17` → 不支持（tooNew），`15–17` → 支持。Gate 在调用 `ideviceinfo` 之后、创建任何工作区之前执行，所以 iOS 18 / 26 / 27 与 iOS 13 / 14 设备不会被写入任何文件。
  - 说明：Cowabunga Lite 原版源码的检查是“最低 iOS 15、`lastTestedVersion = 17.6`（高于 17.6 只提示 YMMV 不拒绝）”；本工具按用户要求把最高版本硬性限制为 **iOS 17**，17.7.x 仍属于 iOS 17 所以可用，18.0 起拒绝。
- 本工具**没有**移植 Cowabunga Lite 的其他功能（主题、状态栏、定位、OTA Killer、内部选项等），也没有修改转载的任何脚本 / 二进制。

## 六、备份与回滚

- 本机备份目录：`~/Documents/iOS13监管模式备份/<UDID>/<yyyyMMdd-HHmmss>_<动作>/`
  - `CloudConfigurationDetails.plist`（修改前的原文件；原来不存在则没有）
  - `CloudConfigurationSetAsideDetails.plist`（存在时才有）
  - `meta.json`（时间、动作、UDID、机型、iOS 版本、原文件是否存在等）
- 动作包括 `enable`、`disable`、`before-restore`。
- 恢复方法：GUI 点“用备份恢复…”，或命令行 `i13sup restore <备份文件>`；恢复前也会自动再备份一次当前状态。
- 设备端回滚：原文件旁边保留的 `CloudConfigurationDetails.plist.ios13sup.bak`（只在首次修改时生成）。也可直接用“关闭监管模式”把 `IsSupervised` 改回 `false` 并重启。
- 抹机 / 刷机 / 恢复固件会清空设备上的所有配置，监管状态也随之消失，需要重新操作。
- 延迟升级描述文件只是普通配置描述文件，不用时在设备 **设置 → 通用 → 描述文件** 中移除即可。
- 不越狱方式（Cowabunga Lite）的工作区 / 记录目录：`~/Documents/iOS13监管模式备份/Cowabunga/<UDID>/<yyyyMMdd-HHmmss>_<cowabunga-enable|cowabunga-disable>/`
  - `EnabledTweaks/…`（生成的两个 plist）
  - `Backup/`（`Manifest.mbdb`、数据文件、`Info.plist`、`Status.plist`、`Manifest.plist`）
  - `meta.json`（时间、动作、UDID、设备、iOS 版本、是否演练、是否已写入、转载署名）
  - 回滚：用 GUI / CLI 的“不越狱关闭监管”再走一次流程即可（`IsSupervised=false`）；或直接用访达 / iTunes 的整机备份恢复（**最保险**）。本工具不会自动抹机。

## 七、常见问题

| 现象 | 原因与解决 |
|---|---|
| `无法连接设备的 22 端口（SSH 未就绪）` | 设备没在越狱环境（重启后要重新打开 unc0ver 等工具点 Jailbreak）、没装 OpenSSH、或没解锁 / 数据线松动。装好 OpenSSH 后重新 `status`。 |
| `SSH 密码错误` | root 密码不是默认的 `alpine`（越狱后改过密码）。用 `-p` 或界面里的“SSH 密码”填当前密码。 |
| `SSH 连接超时` | 端口转发已建立但设备未响应，重新插拔数据线 / 重新越狱后再试。 |
| `未检测到 iOS 设备` | 换一根能传数据的线、解锁屏幕并在手机上点“信任”。同一台手机同时有 USB 和 Wi-Fi 记录时程序优先选 USB。 |
| 双击打不开 / 提示“已损坏” | 右键 → 打开；或在终端执行 `xattr -cr "iOS13监管模式.app"`。 |
| 重启后“设置”里看不到监管字样 | 确认已重启（不是只看程序日志）；确认 `读取状态` 显示 `IsSupervised = true`；极少数系统版本可能需要多等片刻等 SpringBoard 初始化完成。 |
| 重启后 SSH 又连不上 | 正常现象：重启后越狱环境退出，重新打开 unc0ver 激活越狱即可，监管状态不受影响。 |
| 点“在线获取列表”报错 / 超时 | 检查 Mac 能否访问 `dhinakg.github.io`（主站）或 `raw.githubusercontent.com`（备用）；程序会依次尝试两个地址，都失败时日志会显示各自原因。稍后重试即可。 |
| 描述文件装不上 / 提示需要监督 | 延迟升级描述文件要求设备已处于监管模式：先用本工具“开启监管模式”并重启，再安装描述文件。备用方案（Alternate）还要求 iOS 14.5 及以上。 |
| 下载了“iOS 26.7.1 / 26.7.2”的延迟描述文件，手机却提示 27.0.1 / 27.2 的更新 | 这不是文件下错或生成出错：26.7.1 / 26.7.2 是 `alternate=true` 的**备用（Alternate）安全更新分支**，它们的描述文件与主分支 27.0.1（延迟 90 天）/ 27.2（延迟 67 天）**字节完全相同**。描述文件只带“延迟 N 天”，手机显示哪个版本由设备向 Apple 服务器查询决定；备用分支需要 iOS 14.5+ 才会显示，iOS 13 设备只会显示主分支的 27.x。想升主分支就选不带“⚠ 备用分支”的条目（例如要升 27.0.1 就选 27.0.1）；在 iOS 13 上用普通延迟描述文件无法显示 26.7.x。 |
| iOS 13 设备想升到 26.7.x 旧分支怎么办 | 普通 `.mobileconfig` 做不到（iOS 13 不支持备用更新受众）。dhinakg 页面给 <iOS 14.5 设备的替代方案是越狱插件 Dahlia + Dallas（把更新查询重定向到 Dallas 服务器），步骤见 <https://ios.cfw.guide/updating-blobless/>；本工具未集成该方法。 |
| 列表里找不到想要的旧版本 | 延迟升级只能获取“当前仍在窗口期内”的版本（受监督设备约 90 天），过期版本无法再通过这种方式安装；“当前最新”的版本直接检查更新即可，不需要描述文件。 |
| 点“不越狱开启监管”提示 `Cowabunga Lite 方式不支持这台设备：iOS 18.0 …` / `iOS 13.6 …` | 本工具按需求把 Cowabunga Lite 方式限制为 **iOS 15.0 – 17.x**：低于 15 用已越狱方式（iOS 13），高于 17（iOS 18 / 26 / 27）不写入。判定用的是设备真实 `ProductVersion`，不看描述文件或机型。 |
| 点“不越狱开启监管”提示 `ideviceinfo 读取设备信息失败` | 确认设备已解锁并点“信任此电脑”；若提示需要密码请先解锁屏幕再点“检测兼容性”。 |
| `idevicebackup2 restore 失败` / 提示设备被锁定或未信任 | 先关闭“查找我的 iPhone”并解锁屏幕、保持数据线连接，重新运行；也可以先用 `--prepare-only` 演练，确认 `Backup/` 正常生成后再正式写入。 |
| 不越狱开启后重启出现 “iPhone Partially Set Up” 页面 | iOS 17.2 及以上的已知现象：点 **Continue with Partial Setup** 即可继续设置（不要点 Erase All Content and Settings）。这是 Cowabunga Lite 原版就有的提示，见其 issue #94。 |
| 开启后设置里没有监管字样 | 一定要重启设备才会生效；重启后看 **设置 → 通用 → 关于本机** 设备名称下方是否出现“此 iPhone 受监督……”。 |
| 不越狱方式支持哪些功能？ | 只移植了 **Skip Setup + Enable Supervision + Organization Name**（42 项 SkipSetup 固定开启），不包含 Cowabunga Lite 的主题 / 状态栏 / 定位 / OTA Killer 等其他功能。 |

## 八、重新构建与自测

需要 macOS 12+ 和命令行工具（`xcode-select --install`，提供 `swiftc`）。

```bash
git clone https://github.com/ppppotato0321/iOS13-Supervisor.git
cd iOS13-Supervisor
bash scripts/fetch_vendor.sh   # 下载 Cowabunga Lite v2.1.2 的 7 个转载文件（SHA-256 校验）
bash tests/run_tests.sh        # 运行离线自测（238 项；没连 USB 设备时自动跳过 4 项真机用例）
UNIVERSAL=1 bash build_app.sh  # 编译并生成 iOS13监管模式.app（x86_64 + arm64 通用版）
```

（没有 `assets/AppIcon.icns` 时可先运行 `bash scripts/make_icon.sh` 生成图标；也可以直接使用 GitHub Actions 自动编译并发布到 Releases 的 zip。）

自测覆盖：模板新建、已有 XML plist 保留全部原有键、已有 binary plist 保留格式、非法输入报错、设备选择（序号 / UDID / 后缀）、机型名称映射、`shellQuote`、本机备份与 `listBackups`、真实 usbmux 设备枚举与端口探测、端口转发器初始化、SSH 提示文案，以及 **DelayOTA**：目录 JSON 解析（15 个分组 / 64 个版本 / 43 个可下载）、版本号与编译号解析、有效期剩余天数、versions `matches` 匹配、模板占位符替换与 plist 校验、非法 delay / 非法模板报错、下载保存与最新版拒绝下载，以及 **备用分支**：`primaryTwin` 同延迟主分支配对（26.7.1↔27.0.1、26.7.2↔27.2、26.7.3↔27.2.1）、`alternateNote` 说明文案、备用条目与主分支生成描述文件字节相同、备用条目文件名带 `_alternate` 及下载保存。DelayOTA 测试使用 `tests/fixtures/` 里的真实线上数据快照，不依赖网络。
v1.3.0 新增 **Cowabunga Lite 移植** 用例（118 项）：转载署名文案（项目名 / 作者 / 版本 / GPL-3.0 / 地址）、版本门禁（15.0–17.7.x 支持；13.6 / 14.8.1 tooOld；18.0 / 18.7.12 / 26.1 / 27.0.1 tooNew；非法版本 invalid；`maxSupportedMajor == 17`）、42 项 SkipSetup 列表完整且无重复、`prepareWorkspace` 两个 plist 的全部键（监管开 / 关 / skipSetup=false 三种组合）、`CreateBackup.sh` 真实执行产物（`Manifest.mbdb` 魔数与域映射、`Info/Status/Manifest.plist` 键值、2 个 sha1 数据文件内容等于两个 plist、重复生成不累积）、`apply` 演练模式（注入设备信息，iOS 17.6 / 16.5 生成工作区与 `meta.json`；iOS 18 / 26 / 27 与 13 / 14 在工作区创建前被拒绝；日志带转载署名），以及已连接真机的 `ideviceinfo` 读取与门禁拒绝路径。

## 九、测试情况说明（如实记录）

- ✅ 编译通过：`build_app.sh` 产出 `build/iOS13Supervisor` 与 `iOS13监管模式.app`（1.3.0，x86_64 Mach-O，ad-hoc 签名；`Contents/Frameworks/` 内 4 个动态库与 `Contents/MacOS/ideviceinfo`、`idevicebackup2` 已逐个签名；`codesign --verify --deep --strict` 通过）。
- ✅ 自测通过：`bash tests/run_tests.sh` → **238 项全部通过**（v1.1.0 时 104 项，v1.2.0 时 120 项，v1.3.0 新增 118 项 Cowabunga Lite 移植用例）。
- ✅ 转载工具可用性：App 内 `Contents/MacOS/ideviceinfo -u 00008120-000A1B2C3D4E5F60` 通过 `@executable_path/../Frameworks` 正常加载 4 个动态库并读回 `DeviceName: iPhone`、`ProductType: iPhone12,8`、`ProductVersion: 13.6`；`idevicebackup2 -h` 正常输出用法。
- ✅ Cowabunga 门禁真机验证（2027-01-02，所连 iPhone SE2 iOS 13.6）：`cowabunga info` 输出“低于最低要求 iOS 15.0 … 不支持”，退出码 3；`cowabunga enable --prepare-only` 在创建工作区前被拒绝（退出码 1），错误信息写明“本工具把最高支持版本设为 iOS 17”。
- ✅ 演练模式（`apply(... prepareOnly: true)`，注入 iOS 17.6 / 16.5 设备信息）：在临时目录完整生成 `EnabledTweaks/` 两个 plist、`Backup/`（`Manifest.mbdb` 等 6 个文件）与 `meta.json`，不调用 `idevicebackup2 restore`。
- ✅ GUI 启动验收：`open iOS13监管模式.app` 正常显示主窗口（见 `docs/screenshot.png`，窗口 840×900 在 1792×1120 屏幕上完整显示），新卡片三个动作按钮、署名行与原有卡片均正常；`/Applications/iOS13监管模式.app` 已替换为同版本并验证 `--version` / `cowabunga info`。
- ⚠️ **未做 iOS 15–17 真机端到端写入测试**：本机当前只有一台 iOS 13.6 设备（被新门禁拒绝），因此 `idevicebackup2 restore --system` 真正写回设备 → 重启 → “关于本机”出现受监督字样 这一段**未在本机实测**，需在一台 iOS 15.0 – 17.x 真机上验证（操作前请整机备份并关闭“查找我的 iPhone”）。
- ⚠️ GUI 里的按钮未做自动化点击测试（系统未授予辅助功能权限），但它们调用的是与命令行 / 自测完全相同并通过的 `Cowabunga.queryDevice / apply` 与 `DelayOTA.*` 方法。
- ✅ Pallas 实测（2027-01-02，联网查询 `https://gdmf.apple.com/v2/assets`，iPhone SE2 标识 `iPhone12,8` / `D79AP`，`Supervised=true`，解 JWS 中段 base64url JSON）：主受众 delay None/90/67/53/18/7/1 → 27.3.1 / 27.0.1 / 27.2 / 27.2.1 / 27.3 / 27.3.1 / 27.3.1（其中 delay 90/67/53 的响应带 `EnableAlternateAssetAudience=1` 与 `AlternateAssetAudienceUUID=c724cb61-e974-42d3-a911-ffd4dce11eda`）；备用受众 `c724cb61-…` 下 delay 90/67/53/18/7/1 → 26.7.1 / 26.7.2 / 26.7.3 / 26.7.3 / 26.7.3 / 26.7.3。这正是“26.7.1/26.7.2 描述文件装到 iOS 13 上显示 27.0.1/27.2”的原因。
- ✅ 真实设备枚举：`list` 与自测中 `MuxClient.listDevices()` 识别到已连接的 iPhone（UDID `00008120-000A1B2C3D4E5F60`，USB）。
- ✅ 监管错误路径：该设备当前 22 端口无服务监听（未激活越狱 / 未装 OpenSSH），`status` 和 GUI 会给出中文排查提示，程序不会崩溃。
- ✅ DelayOTA 实测（联网）：`delayota list` 获取到 2027-01-01 15:39 的数据（64 个版本，43 个可下载）；`delayota download 18.7.12` 成功生成
  `~/Downloads/iOS13监管模式-延迟升级/DelayOTA_iOS_18.7.12_22H390_delay53d.mobileconfig`（6650 字节，`plutil -lint` 通过，`enforcedSoftwareUpdateDelay=53`、`forceDelayedSoftwareUpdates=true`、`PayloadDisplayName="OTA Delay - 53 Days"`）；`delayota download 18.7.13`（最新版）给出中文说明并拒绝下载。
- ⚠️ **越狱方式未做真机端到端测试**：本机所连设备当前未在越狱 + OpenSSH 状态（usbmux `Connect` 22 端口返回“连接被拒绝”），因此“开启监管 → 重启 → 关于本机出现受监督字样”以及“把下载的描述文件安装到设备并延迟升级”需要在已越狱并装好 OpenSSH 的真机上验证。
- ⚠️ GUI 里的“在线获取列表 / 下载描述文件”按钮未做自动化点击测试（系统未授予辅助功能权限），但它们调用的是与命令行完全相同并通过实测的 `DelayOTA.fetchCatalog / fetchTemplate / downloadProfile`。

## 十、目录结构

```
iOS13监管模式/
├── iOS13监管模式.app/          # 成品应用
│   └── Contents/
│       ├── MacOS/iOS13Supervisor、ideviceinfo、idevicebackup2   # 主程序 + Cowabunga Lite 发行包工具（转载）
│       ├── Frameworks/         # libimobiledevice / libusbmuxd / libimobiledevice-glue / libplist 动态库（转载）
│       └── Resources/CowabungaLite/{CreateBackup.sh, LICENSE, NOTICE.md}
├── build_app.sh                # 构建脚本（编译、复制 vendor、逐个签名；UNIVERSAL=1 出通用版）
├── scripts/
│   ├── fetch_vendor.sh         # 下载 Cowabunga Lite v2.1.2 转载文件并校验 SHA-256
│   ├── make_icon.swift         # 代码画图标（1024 PNG）
│   └── make_icon.sh            # 生成 iconset → assets/AppIcon.icns
├── .github/workflows/build-release.yml  # GitHub Actions：自测 + 通用版编译 + 发布 Release
├── src/
│   ├── USBMux.swift            # usbmuxd 协议客户端（ListDevices / Connect）+ 本地端口转发
│   ├── SSHController.swift     # 调用系统 ssh + SSH_ASKPASS 密码认证、命令执行、上传/下载
│   ├── Supervisor.swift        # plist 读写/模板/回读校验、备份、开启/关闭/恢复
│   ├── DelayOTA.swift          # 延迟升级：在线目录解析、描述文件模板填充与校验、下载保存
│   ├── CowabungaLite.swift     # v1.3.0：Cowabunga Lite 移植（版本门禁、SkipSetup plist、CreateBackup、idevicebackup2 restore）
│   ├── Session.swift           # 设备选择、端口探测、会话管理
│   ├── CLI.swift               # 命令行子命令与帮助（含 delayota、cowabunga）
│   ├── MainController.swift    # AppKit 主界面（含 DelayOTA 卡片、不越狱监管卡片）
│   ├── AppDelegate.swift       # 菜单栏与生命周期
│   └── main.swift              # 入口：先 CLI，否则启动 GUI
├── vendor/CowabungaLite/       # 转载自 Cowabunga Lite v2.1.2（GPL-3.0）：NOTICE.md、LICENSE、CreateBackup.sh、ideviceinfo、idevicebackup2、Frameworks/*.dylib
├── tests/
│   ├── main.swift              # 自测用例（238 项）
│   ├── run_tests.sh            # 编译并运行自测（组装测试用运行时目录并设置 I13SUP_COWABUNGA_*）
│   └── fixtures/               # 延迟升级数据/模板快照（minified-v3.json、template.mobileconfig）
├── assets/                     # AppIcon_raw.png / AppIcon.png / AppIcon.icns
├── docs/screenshot.png         # 运行截图（v1.3.0）
├── build/                      # 编译产物（二进制、测试程序、test_runtime）
└── README.md
```

## 十一、说明与免责

- 本工具仅用于**你自己的设备**。修改系统配置文件有风险（写错 / 断电可能导致配置损坏），程序已做本机备份、设备端 `.ios13sup.bak` 备份和写后回读校验，但仍建议操作前用 iTunes / 访达做一次整机备份。
- “不越狱开启监管”部分转载 / 移植自 **Cowabunga Lite**（作者 leminlimez 等，v2.1.2，GNU GPL-3.0，<https://github.com/leminlimez/CowabungaLite>）。按 GPL-3.0 要求：本工具保留了原项目的 `LICENSE` 全文，在 `vendor/CowabungaLite/NOTICE.md`、应用内“署名与来源”按钮、命令行 `--credits` 与每次运行日志中注明原作者、版本、许可证与源码地址，并说明了本工具的修改（只截取 SkipSetup / 监管最小流程 + 增加最高 iOS 17 门禁 + 演练模式）。转载的脚本与二进制未做任何修改。
- 不越狱方式依赖 Apple 未公开的备份还原行为，**只按需求在 iOS 15.0 – 17.x 范围内放行**（iOS 18 及以上、iOS 15 以下都会拒绝；不要用 `--prepare-only` 以外的任何方式绕过门禁）。Cowabunga Lite 原仓库已于 2024-07 归档，Nugget 作者曾提醒 Apple 在 iOS 27 修补了部分还原行为并可能导致数据丢失，请务必先整机备份。
- 开启监管后系统会限制部分操作（如不能随意移除描述文件、抹掉内容与设置入口受限等），这是监管模式的正常行为；需要时用本工具“关闭监管模式”并重启即可恢复。
- 延迟升级的版本列表和有效期由第三方页面 `dhinakg.github.io/delayed-otas` 实时探测 Apple Pallas 服务得出，本工具只做在线获取与模板填充，不保证任何版本一定可安装；升级前请自行确认目标版本与你设备、越狱状态的兼容性。
- 仅针对 iOS 13 越狱环境验证了监管配置路径与格式；不越狱方式的 iOS 15–17 写入流程未在本机真机端到端验证（见“测试情况说明”）；DelayOTA 描述文件本身是通用 Apple 配置描述文件，但本工具未在除本机外的设备上测试。
