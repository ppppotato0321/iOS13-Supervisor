import Foundation

/// 命令行模式：直接运行 .app 内的可执行文件即可使用，例如：
///   iOS13监管模式.app/Contents/MacOS/iOS13Supervisor list
enum CLI {
    static let rebootNote = """
    已发送重启命令，设备正在重启。
    验证方法：设置 → 通用 → 关于本机，在设备名称下方会显示
      “此 iPhone 受监督。……可以监视您的互联网流量并定位此设备。”
    注意：重启后越狱环境会退出（需要重新打开 unc0ver 等工具激活越狱），监管模式本身会保留。
    """

    static let disableNote = """
    已发送重启命令，设备正在重启；重启后监管模式即关闭。
    注意：重启后越狱环境会退出，需要重新激活越狱。
    """

    static let helpText = """
    iOS 13 监管模式工具 —— 适用于已越狱 iOS 13 设备（macOS）

    图形界面：
      直接双击 iOS13监管模式.app（或运行本程序并加上 --gui）

    命令行：
      iOS13Supervisor list                                列出已连接的设备
      iOS13Supervisor status     [-d 设备] [-p 密码]      读取设备当前的监管状态
      iOS13Supervisor enable     [-d 设备] [-p 密码] [--org 组织名] [--no-reboot]
      iOS13Supervisor disable    [-d 设备] [-p 密码] [--no-reboot]
      iOS13Supervisor restore <备份.plist> [-d 设备] [-p 密码] [--no-reboot]
      iOS13Supervisor backups                             列出本机备份
      iOS13Supervisor delayota list                       在线获取仍可延迟升级（DelayOTA）的版本列表
      iOS13Supervisor delayota download <序号|版本>       下载对应描述文件到 ~/Downloads/iOS13监管模式-延迟升级
      iOS13Supervisor cowabunga info    [-d 设备]         [不越狱] 检查设备是否在 Cowabunga Lite 方式支持范围（iOS 15 – 17）
      iOS13Supervisor cowabunga enable  [-d 设备] [--org 组织名] [--prepare-only]
                                                          [不越狱] 用 Cowabunga Lite 方式开启监管（仅 iOS 15.0 – 17.x）
      iOS13Supervisor cowabunga disable [-d 设备] [--prepare-only]
                                                          [不越狱] 用 Cowabunga Lite 方式关闭监管
      iOS13Supervisor --help / --version

    说明：cowabunga 方式转载/移植自 Cowabunga Lite v2.1.2（作者 leminlimez，GPL-3.0，
    https://github.com/leminlimez/CowabungaLite），不需要越狱、不需要 SSH 密码；
    仅支持 iOS 15.0 – 17.x（最高 iOS 17，iOS 18 及以上直接拒绝），设备需已关闭“查找我的 iPhone”。

    通用选项：
      -d, --device    设备序号（从 1 开始）或 UDID / UDID 后缀，默认第一台
      -p, --password  设备的 root SSH 密码，默认 alpine
      --port          设备 SSH 端口，默认 22
      --org           开启监管时写入的组织名称（显示在“关于本机”的监管提示中）
      --no-reboot     写入配置后不自动重启设备
      --backup-dir    本机备份目录，默认 ~/Documents/iOS13监管模式备份
    """

    // MARK: 入口

    /// 若参数属于命令行模式则执行并返回退出码；否则返回 nil（交给图形界面）。
    static func maybeRun(_ args: [String]) -> Int32? {
        guard let first = args.first else { return nil }
        if first == "--gui" { return nil }
        let commands: Set<String> = ["list", "status", "enable", "disable", "restore", "backups", "delayota", "cowabunga", "help", "--help", "-h", "--version"]
        guard commands.contains(first) else { return nil }

        if first == "help" || first == "--help" || first == "-h" {
            print(helpText)
            return 0
        }
        if first == "--version" {
            print("iOS13监管模式 1.3.0")
            return 0
        }

        var options: [String: String] = [:]
        var flags = Set<String>()
        var positional: [String] = []
        let valueFlags: Set<String> = ["--device", "-d", "--password", "-p", "--port", "--org", "--backup-dir"]
        var i = 1
        while i < args.count {
            let item = args[i]
            if valueFlags.contains(item), i + 1 < args.count {
                options[item] = args[i + 1]
                i += 2
                continue
            }
            if item == "--no-reboot" || item == "--prepare-only" {
                flags.insert(item)
                i += 1
                continue
            }
            positional.append(item)
            i += 1
        }

        let device = options["--device"] ?? options["-d"]
        let password = options["--password"] ?? options["-p"] ?? "alpine"
        let port = Int(options["--port"] ?? "22") ?? 22
        let noReboot = flags.contains("--no-reboot")
        var backupRoot: URL? = nil
        if let dir = options["--backup-dir"], !dir.isEmpty {
            backupRoot = URL(fileURLWithPath: (dir as NSString).expandingTildeInPath, isDirectory: true)
        }

        return execute {
            switch first {
            case "list":
                return try cmdList()
            case "backups":
                return cmdBackups(backupRoot: backupRoot)
            case "delayota":
                return try cmdDelayOTA(action: positional.first ?? "list",
                                       query: positional.dropFirst().joined(separator: " "))
            case "cowabunga":
                return try cmdCowabunga(action: positional.first ?? "info",
                                        device: device,
                                        org: options["--org"] ?? "个人设备",
                                        prepareOnly: flags.contains("--prepare-only"),
                                        backupRoot: backupRoot)
            case "status":
                return try cmdStatus(device: device, password: password, port: port)
            case "enable":
                return try cmdEnable(device: device, password: password, port: port,
                                 org: options["--org"] ?? "", reboot: !noReboot, backupRoot: backupRoot)
            case "disable":
                return try cmdDisable(device: device, password: password, port: port, reboot: !noReboot, backupRoot: backupRoot)
            case "restore":
                guard let file = positional.first, !file.isEmpty else {
                    throw SupervisorError.message("请指定要恢复的备份文件路径。例如：restore ~/Documents/iOS13监管模式备份/…/CloudConfigurationDetails.plist")
                }
                return try cmdRestore(device: device, password: password, port: port, file: file, reboot: !noReboot, backupRoot: backupRoot)
            default:
                print(helpText)
                return 0
            }
        }
    }

    private static func execute(_ body: () throws -> Int32) -> Int32 {
        do {
            return try body()
        } catch {
            FileHandle.standardError.write(Data("[错误] \(error.localizedDescription)\n".utf8))
            return 1
        }
    }

    // MARK: 子命令

    private static func cmdList() throws -> Int32 {
        let devices = try MuxClient.listDevices()
        if devices.isEmpty {
            print("未检测到 iOS 设备。请用 USB 数据线连接手机并解锁屏幕。")
            return 0
        }
        print("已检测到 \(devices.count) 台设备：")
        for (index, device) in devices.enumerated() {
            print("  [\(index + 1)] \(device.udid)   连接方式: \(device.linkName)")
        }
        return 0
    }

    private static func cmdBackups(backupRoot: URL?) -> Int32 {
        let root = backupRoot ?? Supervisor.defaultBackupRoot
        let files = Supervisor.listBackups(root: root)
        if files.isEmpty {
            print("还没有备份文件（备份目录：\(root.path)）。")
            return 0
        }
        print("备份目录：\(root.path)")
        for file in files {
            let metaURL = file.deletingLastPathComponent().appendingPathComponent("meta.json")
            var action = ""
            if let data = try? Data(contentsOf: metaURL),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let value = obj["action"] as? String {
                action = value
            }
            print("  - \(file.path)  [\(action.isEmpty ? file.deletingLastPathComponent().lastPathComponent : action)]")
        }
        return 0
    }

    private static func cmdStatus(device: String?, password: String, port: Int) throws -> Int32 {
        let session = try DeviceConnector.openSession(selector: device, password: password, port: port)
        defer { session.close() }
        let info = Supervisor.getDeviceInfo(session.ssh)
        let status = try Supervisor.getStatus(session.ssh)
        print("设备型号：\(info.summary())")
        print("UDID：\(session.device.udid)")
        print(status.describe())
        return 0
    }

    private static func printResult(_ result: OpResult, rebootNote: String) {
        if result.already {
            print("设备当前已经是该状态，无需修改。")
        }
        if let restored = result.restoredFrom {
            print("已从备份恢复：\(restored)")
        }
        if let backup = result.backupPath {
            print("修改前的原文件已备份到：\(backup)")
        }
        print(result.status.describe())
        if result.rebooted {
            print("")
            print(rebootNote)
        }
    }

    private static func cmdEnable(device: String?, password: String, port: Int, org: String, reboot: Bool, backupRoot: URL?) throws -> Int32 {
        let session = try DeviceConnector.openSession(selector: device, password: password, port: port)
        defer { session.close() }
        let info = Supervisor.getDeviceInfo(session.ssh)
        print("设备型号：\(info.summary())")
        let result = try Supervisor.enableSupervision(session.ssh, udid: session.device.udid, orgName: org,
                                                      backupRoot: backupRoot, reboot: reboot, info: info)
        printResult(result, rebootNote: rebootNote)
        if !result.rebooted && result.changed {
            print("\n已写入配置，尚未重启。请手动重启设备使监管模式生效。")
        }
        return 0
    }

    private static func cmdDisable(device: String?, password: String, port: Int, reboot: Bool, backupRoot: URL?) throws -> Int32 {
        let session = try DeviceConnector.openSession(selector: device, password: password, port: port)
        defer { session.close() }
        let info = Supervisor.getDeviceInfo(session.ssh)
        let result = try Supervisor.disableSupervision(session.ssh, udid: session.device.udid,
                                                       backupRoot: backupRoot, reboot: reboot, info: info)
        printResult(result, rebootNote: disableNote)
        if !result.rebooted && result.changed {
            print("\n已写入配置，尚未重启。请手动重启设备使设置生效。")
        }
        return 0
    }

    private static func cmdRestore(device: String?, password: String, port: Int, file: String, reboot: Bool, backupRoot: URL?) throws -> Int32 {
        let session = try DeviceConnector.openSession(selector: device, password: password, port: port)
        defer { session.close() }
        let info = Supervisor.getDeviceInfo(session.ssh)
        let result = try Supervisor.restoreBackup(session.ssh, udid: session.device.udid, sourceFile: file,
                                                  backupRoot: backupRoot, reboot: reboot, info: info)
        printResult(result, rebootNote: rebootNote)
        if !result.rebooted {
            print("\n已恢复配置，尚未重启。请手动重启设备使设置生效。")
        }
        return 0
    }

    // MARK: 延迟升级（DelayOTA）

    private static let delayUsageText = """
    延迟升级（DelayOTA）子命令：
      iOS13Supervisor delayota list                 在线获取仍可延迟升级的版本列表（带序号）
      iOS13Supervisor delayota download <序号|版本> 下载对应 .mobileconfig 到 ~/Downloads/iOS13监管模式-延迟升级
          序号：list 输出里的 [n]；版本：如 18.7.12、22H390、"iOS 18.7.12"
      iOS13Supervisor delayota open                 在访达中打开下载目录

    数据来源：https://dhinakg.github.io/delayed-otas.html（版本 JSON + 描述文件模板）
    注意：延迟升级描述文件需要设备处于监管模式（可先用本工具 enable 开启），安装后重启设备，
          再到 设置 → 通用 → 软件更新 检查更新；Apple 可能随时关闭某个版本，以页面显示的有效期为准。
    备用分支：列表里标“备用分支”的条目与同延迟天数的主分支版本共用同一份描述文件（模板只填延迟天数，
          不含版本号）。手机显示哪个版本由设备向 Apple 更新服务器查询决定：备用分支需要 iOS 14.5 及以上，
          iOS 13 设备只会显示主分支版本（例如延迟 90 天显示 27.0.1；26.7.1 是它的备用分支）。
    """

    private static func cmdDelayOTA(action: String, query: String) throws -> Int32 {
        let act = action.lowercased()
        switch act {
        case "list", "ls":
            let catalog = try DelayOTA.fetchCatalog()
            print("数据来源：\(DelayOTA.pageURL)")
            print("数据更新时间：\(catalog.updatedText())（本机时间）")
            let downloadable = catalog.downloadable
            print("共 \(catalog.all.count) 个版本，其中 \(downloadable.count) 个可下载延迟升级描述文件。")
            var index = 0
            for section in catalog.sections {
                print("\n【\(section.title)】")
                for item in section.items {
                    if item.downloadable {
                        index += 1
                        var line = String(format: "  [%2d] %@  ｜延迟 %d 天｜%@", index, item.name, item.delay, item.expiryText())
                        if item.alternate {
                            if let twin = catalog.primaryTwin(of: item) {
                                line += "｜⚠ 备用分支(需iOS 14.5+)，与「\(twin.name)」是同一份描述文件"
                            } else {
                                line += "｜⚠ 备用分支（需 iOS 14.5+）"
                            }
                        }
                        print(line)
                    } else {
                        print("       \(item.name)  ｜\(item.statusText())")
                    }
                }
            }
            print("\n下载：delayota download <序号|版本号|编译号>，例如 delayota download 1")
            if let first = downloadable.first?.version, !first.isEmpty {
                print("      例如：delayota download \(first)")
            }
            return 0

        case "download", "dl", "get":
            let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else {
                throw SupervisorError.message("请指定要下载的版本序号或版本号。先运行 delayota list 查看列表。\n例如：delayota download 1 或 delayota download 18.7.12")
            }
            let catalog = try DelayOTA.fetchCatalog()
            let downloadable = catalog.downloadable
            var chosen: DelayOTAVersion?
            if let number = Int(text), number >= 1, number <= downloadable.count {
                chosen = downloadable[number - 1]
            } else if let match = downloadable.first(where: { $0.matches(text) }) {
                chosen = match
            }
            guard let version = chosen else {
                if let item = catalog.all.first(where: { $0.matches(text) }) {
                    if item.latest {
                        throw SupervisorError.message("“\(item.name)”是当前最新可用版本，不需要延迟升级描述文件，直接在设备的 设置 → 通用 → 软件更新 里检查更新即可。")
                    }
                    if item.mdmOnly {
                        throw SupervisorError.message("“\(item.name)”仅 MDM 可用，不提供描述文件。")
                    }
                    throw SupervisorError.message("“\(item.name)”暂不提供下载（\(item.statusText())）。")
                }
                throw SupervisorError.message("找不到匹配的版本：\(text)。先运行 delayota list 查看可下载列表（序号、版本号或编译号）。")
            }
            let url = try DelayOTA.downloadProfile(for: version)
            let size = (try? Data(contentsOf: url).count) ?? 0
            print("已下载：\(url.path)")
            print("大小：\(size) 字节 · 延迟 \(version.delay) 天 · \(version.expiryText())")
            if let note = catalog.alternateNote(for: version) {
                print("\n⚠️ 注意：\(note)")
            }
            print("""

            下一步：
              1. 在访达里把这个 .mobileconfig 隔空投送（AirDrop）或用“文件”发到 iPhone / iPad；
              2. 设备上打开 设置 → 已下载描述文件 → 安装（需要已开启监管模式：可用本工具 enable 开启）；
              3. 重启设备（如描述文件要求），再到 设置 → 通用 → 软件更新 检查是否出现 \(version.version) 的更新。
              提示：越狱设备升级前建议先清理越狱环境；Apple 可能随时关闭该版本，请以有效期为准。
            """)
            return 0

        case "open":
            let dir = DelayOTA.defaultDownloadDir
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            _ = runProcess("/usr/bin/open", [dir.path])
            print("已打开下载目录：\(dir.path)")
            return 0

        case "help", "--help", "-h":
            print(delayUsageText)
            return 0

        default:
            print(delayUsageText)
            return 2
        }
    }

    // MARK: 不越狱开启监管（Cowabunga Lite 移植）

    private static let cowabungaUsageText = """
    不越狱开启监管（Cowabunga Lite 方式）子命令 —— 转载/移植自 Cowabunga Lite v2.1.2（作者 leminlimez，GPL-3.0）：
      iOS13Supervisor cowabunga info    [-d 设备]                    检查设备系统版本是否在支持范围（iOS 15.0 – 17.x）
      iOS13Supervisor cowabunga enable  [-d 设备] [--org 组织名] [--prepare-only] [--backup-dir 目录]
      iOS13Supervisor cowabunga disable [-d 设备] [--org 组织名] [--prepare-only] [--backup-dir 目录]
      iOS13Supervisor cowabunga credits                             显示转载项目的名称、作者、许可证与源码地址

    说明：
      · 不需要越狱、不需要 SSH 密码，但设备必须先关闭“查找我的 iPhone”并点“信任此电脑”；
      · 仅支持 iOS 15.0 – 17.x；按本工具设定，最高版本为 iOS 17，iOS 18 及以上直接拒绝；
      · 流程与 Cowabunga Lite 相同：生成 SkipSetup 文件 → CreateBackup.sh 生成 Manifest.mbdb 部分备份
        → idevicebackup2 restore --system --skip-apps 写回设备；完成后设备会重启；
      · iOS 17.2+ 重启后若出现 “iPhone Partially Set Up” 页面，点 “Continue with Partial Setup”
        （不要点 Erase All Content and Settings）；
      · --prepare-only 只生成工作区与 Backup 目录（存放在 ~/Documents/iOS13监管模式备份/Cowabunga/），不写入设备。
    """

    private static func resolveDeviceUDID(_ query: String?) throws -> String {
        let devices = try MuxClient.listDevices()
        if devices.isEmpty {
            throw SupervisorError.message("未检测到 iOS 设备。请用 USB 数据线连接手机并解锁屏幕，然后重试。")
        }
        if let query = query, !query.isEmpty {
            if let number = Int(query), number >= 1, number <= devices.count {
                return devices[number - 1].udid
            }
            if let match = devices.first(where: { $0.udid == query || $0.udid.hasSuffix(query) }) {
                return match.udid
            }
            throw SupervisorError.message("找不到匹配的设备：\(query)。运行 list 查看已连接设备。")
        }
        return devices[0].udid
    }

    private static func cmdCowabunga(action: String, device: String?, org: String, prepareOnly: Bool, backupRoot: URL?) throws -> Int32 {
        let act = action.lowercased()
        switch act {
        case "info", "check":
            let udid = try resolveDeviceUDID(device)
            print("设备 UDID：\(udid)")
            let info = try Cowabunga.queryDevice(udid: udid)
            print("设备信息：\(info.summary())")
            print("支持判定：\(info.support.describe(version: info.version))")
            if info.supported {
                print("√ 可以用 Cowabunga Lite 方式（不越狱）开启 / 关闭监管模式。")
            } else {
                print("× 不能使用 Cowabunga Lite 方式。")
            }
            print("来源：\(Cowabunga.creditShort)")
            return info.supported ? 0 : 3

        case "enable", "on", "disable", "off":
            let udid = try resolveDeviceUDID(device)
            let supervised = (act == "enable" || act == "on")
            print("Cowabunga Lite 方式（转载/移植自 Cowabunga Lite \(Cowabunga.projectVersion) · \(Cowabunga.authorName) · \(Cowabunga.licenseName)）")
            print("操作：\(supervised ? "开启监管模式" : "关闭监管模式")\(prepareOnly ? "（演练：只生成 Backup，不写入设备）" : "")")
            let orgName = org.trimmingCharacters(in: .whitespacesAndNewlines)
            let result = try Cowabunga.apply(udid: udid, supervised: supervised, organizationName: orgName,
                                             backupRoot: backupRoot, prepareOnly: prepareOnly,
                                             log: { line in print(line) })
            print("")
            if result.restored {
                print("✔ 已用 Cowabunga Lite 方式\(supervised ? "开启" : "关闭")监管模式（写入设备完成）。")
                print("""
                设备会重启。重启后：
                  · 设置 → 通用 → 关于本机，设备名称下方会显示“此 iPhone 受监督。…”（关闭监管则消失）；
                  · iOS 17.2 及以上若出现 “iPhone Partially Set Up” 页面，请点 “Continue with Partial Setup”；
                  · 到 设置 → 通用 → 软件更新 检查更新（延迟升级描述文件需要设备已处于监管模式）。
                  如果设备没有自动重启，请手动重启一次再查看。
                """)
            } else {
                print("✔ 演练完成：已生成 Backup 工作区（未写入设备）。")
                print("   确认无误后去掉 --prepare-only 再运行一次即可写入设备。")
            }
            print("工作区 / 记录：\(result.workspace.path)")
            print("来源：\(Cowabunga.creditShort)")
            return 0

        case "credits", "about", "license":
            print(Cowabunga.creditLong)
            return 0

        case "help", "--help", "-h":
            print(cowabungaUsageText)
            return 0

        default:
            print(cowabungaUsageText)
            return 2
        }
    }
}
