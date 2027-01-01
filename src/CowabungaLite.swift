import Foundation

// MARK: - 不越狱开启监管模式（Cowabunga Lite 移植）
//
// 本模块把开源项目 Cowabunga Lite 的“免越狱开启监管模式（Enable Supervision）”流程移植到本工具。
//
// 来源署名（转载 / 移植）：
//   项目名称：Cowabunga Lite
//   作者    ：leminlimez（及 Rory Madden、Avangelista 等贡献者）
//   版本    ：v2.1.2（2024-07-02，原仓库已归档）
//   许可证  ：GNU GPL-3.0（见 vendor/CowabungaLite/LICENSE）
//   项目地址：https://github.com/leminlimez/CowabungaLite
//
// 转载的代码与二进制（vendor/CowabungaLite/，未修改）：
//   - CreateBackup.sh            ← Scripts/CreateBackup.sh（Rory Madden 2023）
//   - idevicebackup2 / ideviceinfo ← Cowabunga Lite v2.1.2 发行包（libimobiledevice 工具）
//   - Frameworks/*.dylib          ← libimobiledevice / libusbmuxd / libimobiledevice-glue / libplist
//
// 移植参考的 Cowabunga Lite 源码：
//   - Controllers/MainUtils.swift（setSupervision / setSkipSetup / setOrganizationName、FileLocation.skipSetup）
//   - Views/Tools/SupervisionView.swift（Enable Supervision / Organization Name / Skip Setup）
//   - DeviceManagement/DeviceManager.swift（applyTweaks：CreateBackup.sh + idevicebackup2 restore）
//   - FileFolders/Files/SkipSetup 下的 CloudConfigurationDetails.plist、com.apple.purplebuddy.plist
//
// 流程（与 Cowabunga Lite 相同）：
//   1. 生成 SkipSetup 文件（EnabledTweaks/ConfigProfileDomain/.../CloudConfigurationDetails.plist
//      与 EnabledTweaks/ManagedPreferencesDomain/mobile/com.apple.purplebuddy.plist）
//   2. 运行 CreateBackup.sh EnabledTweaks Backup 生成 Manifest.mbdb 部分备份
//   3. 运行 idevicebackup2 -u <UDID> -s Backup restore --system --skip-apps . 写回设备
//
// 本工具新增的限制：仅支持 iOS 15.0 – 17.x（按需求把最高版本设为 iOS 17），iOS 18 及以上直接拒绝。

enum CowabungaError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}

/// Cowabunga Lite 方式的系统版本支持判定。
enum CowabungaSupport: Equatable {
    case supported
    case tooOld
    case tooNew
    case invalid

    var isSupported: Bool { self == .supported }

    func describe(version: String) -> String {
        switch self {
        case .supported:
            return "iOS \(version)：在支持范围内（iOS 15.0 – 17.x，最高 iOS 17）"
        case .tooOld:
            return "iOS \(version)：低于最低要求 iOS 15.0，Cowabunga Lite 方式不支持（iOS 13 请用已越狱的“开启监管模式”）"
        case .tooNew:
            return "iOS \(version)：高于本工具设定的最高版本 iOS 17，已拒绝（iOS 18 及以上未验证）"
        case .invalid:
            return "无法识别系统版本“\(version)”"
        }
    }
}

/// 通过 ideviceinfo 读取到的设备信息（走 usbmuxd / lockdownd，不需要越狱）。
struct CowabungaDeviceInfo: Equatable {
    let udid: String
    let name: String
    let productType: String
    let version: String

    var support: CowabungaSupport { Cowabunga.support(for: version) }
    var supported: Bool { support.isSupported }

    func summary() -> String {
        let display = name.isEmpty ? productType : name
        return "\(display)（\(productType.isEmpty ? "未知机型" : productType)）· iOS \(version)"
    }
}

/// 写入 CloudConfigurationDetails.plist 的监管设置（对应 Cowabunga Lite 的三个开关）。
struct SupervisionSettings: Equatable {
    var supervised: Bool
    var organizationName: String
    var skipSetup: Bool = true
}

struct CowabungaApplyResult {
    let info: CowabungaDeviceInfo
    let settings: SupervisionSettings
    let workspace: URL
    let restored: Bool
    let restoreOutput: String
}

enum Cowabunga {
    // MARK: 来源信息（署名用）

    static let projectName = "Cowabunga Lite"
    static let authorName = "leminlimez"
    static let projectURL = "https://github.com/leminlimez/CowabungaLite"
    static let projectVersion = "v2.1.2"
    static let licenseName = "GPL-3.0"

    /// 支持版本范围：最低 iOS 15.0，最高 iOS 17.x（按需求把最高版本设为 iOS 17）。
    static let minSupportedMajor = 15
    static let maxSupportedMajor = 17

    static let creditShort = "转载/移植自 Cowabunga Lite \(projectVersion)（作者 \(authorName) · \(licenseName)）· \(projectURL)"

    static let creditLong = """
    不越狱开启监管（Cowabunga Lite 方式）转载 / 移植自开源项目：

      项目名称：Cowabunga Lite
      作者    ：leminlimez（及 Rory Madden、Avangelista 等贡献者）
      版本    ：v2.1.2（2024-07-02，原仓库已归档）
      许可证  ：GNU GPL-3.0
      项目地址：https://github.com/leminlimez/CowabungaLite

      转载的代码 / 二进制（vendor/CowabungaLite/，未修改）：
        · CreateBackup.sh（Scripts/CreateBackup.sh，Rory Madden 2023）
        · idevicebackup2、ideviceinfo（v2.1.2 发行包内的 libimobiledevice 工具）
        · libimobiledevice-1.0.6 / libusbmuxd-2.0.6 / libimobiledevice-glue-1.0.0 / libplist-2.0.3 动态库

      移植参考的源码：
        · Controllers/MainUtils.swift（setSupervision / setSkipSetup / setOrganizationName）
        · Views/Tools/SupervisionView.swift（Enable Supervision / Organization Name / Skip Setup）
        · DeviceManagement/DeviceManager.swift（applyTweaks：CreateBackup.sh + idevicebackup2 restore）
        · FileFolders/Files/SkipSetup 下的 CloudConfigurationDetails.plist、com.apple.purplebuddy.plist

    本工具只截取 Skip Setup / Enable Supervision 的最小流程，并加入版本门禁：
    仅支持 iOS 15.0 – 17.x（最高 iOS 17），iOS 18 及以上直接拒绝。
    """

    // MARK: Skip Setup 值（移植自 Cowabunga Lite Controllers/MainUtils.swift）

    /// Cowabunga Lite `setSkipSetup(true)` 写入的 42 个跳过项。
    static let skipSetupScreens: [String] = [
        "WiFi", "Location", "Restore", "SIMSetup", "Android", "AppleID", "IntendedUser", "TOS",
        "Siri", "ScreenTime", "Diagnostics", "SoftwareUpdate", "Passcode", "Biometric", "Payment",
        "Zoom", "DisplayTone", "MessagingActivationUsingPhoneNumber", "HomeButtonSensitivity",
        "CloudStorage", "ScreenSaver", "TapToSetup", "Keyboard", "PreferredLanguage", "SpokenLanguage",
        "WatchMigration", "OnBoarding", "TVProviderSignIn", "TVHomeScreenSync", "Privacy", "TVRoom",
        "iMessageAndFaceTime", "AppStore", "Safety", "Multitasking", "ActionButton", "TermsOfAddress",
        "AccessibilityAppearance", "Welcome", "Appearance", "RestoreCompleted", "UpdateCompleted",
    ]

    /// 对应 Cowabunga Lite `MainUtils.FileLocation.skipSetup`。
    static let cloudConfigurationRelativePath = "ConfigProfileDomain/Library/ConfigurationProfiles/CloudConfigurationDetails.plist"
    /// 对应 Cowabunga Lite `MainUtils.FileLocation.skipSetup2`。
    static let purpleBuddyRelativePath = "ManagedPreferencesDomain/mobile/com.apple.purplebuddy.plist"

    // MARK: 版本门禁

    /// 解析 "17.6" / "17.6.1" / "26.1" 这类版本号。
    static func parseMajor(_ version: String) -> Int? {
        let trimmed = version.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let head = trimmed.split(separator: ".").first else { return nil }
        let digits = head.prefix(while: { $0.isNumber })
        guard !digits.isEmpty else { return nil }
        return Int(digits)
    }

    static func support(for version: String) -> CowabungaSupport {
        guard let major = parseMajor(version) else { return .invalid }
        if major < minSupportedMajor { return .tooOld }
        if major > maxSupportedMajor { return .tooNew }
        return .supported
    }

    // MARK: 路径

    /// Cowabunga Lite 文件所在目录：App 内为 Contents/Resources/CowabungaLite 或 vendor/CowabungaLite。
    static func vendorDir() -> URL? {
        let fm = FileManager.default
        if let env = ProcessInfo.processInfo.environment["I13SUP_COWABUNGA_DIR"], !env.isEmpty {
            let url = URL(fileURLWithPath: (env as NSString).expandingTildeInPath, isDirectory: true)
            if fm.fileExists(atPath: url.path) { return url }
        }
        if let res = Bundle.main.resourceURL?.appendingPathComponent("CowabungaLite", isDirectory: true),
           fm.fileExists(atPath: res.path) {
            return res
        }
        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("vendor/CowabungaLite", isDirectory: true)
        if fm.fileExists(atPath: cwd.path) { return cwd }
        return nil
    }

    /// 可执行工具位置：I13SUP_COWABUNGA_BIN（测试用）→ 与主程序同目录（.app/Contents/MacOS/idevicebackup2，动态库在 ../Frameworks）→ vendor 目录。
    static func toolURL(_ name: String, vendor: URL? = nil) -> URL? {
        let fm = FileManager.default
        if let bin = ProcessInfo.processInfo.environment["I13SUP_COWABUNGA_BIN"], !bin.isEmpty {
            let candidate = URL(fileURLWithPath: (bin as NSString).expandingTildeInPath, isDirectory: true).appendingPathComponent(name)
            if fm.isExecutableFile(atPath: candidate.path) { return candidate }
        }
        if let exeDir = Bundle.main.executableURL?.deletingLastPathComponent() {
            let candidate = exeDir.appendingPathComponent(name)
            if fm.isExecutableFile(atPath: candidate.path) { return candidate }
        }
        if let vendor = vendor ?? vendorDir() {
            let candidate = vendor.appendingPathComponent(name)
            if fm.isExecutableFile(atPath: candidate.path) { return candidate }
        }
        return nil
    }

    static func createBackupScriptURL(vendor: URL? = nil) -> URL? {
        guard let vendor = vendor ?? vendorDir() else { return nil }
        let script = vendor.appendingPathComponent("CreateBackup.sh")
        return FileManager.default.fileExists(atPath: script.path) ? script : nil
    }

    /// 本机工作区 / 记录目录：~/Documents/iOS13监管模式备份/Cowabunga
    static var defaultBackupRoot: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents", isDirectory: true)
        return docs.appendingPathComponent("iOS13监管模式备份", isDirectory: true)
            .appendingPathComponent("Cowabunga", isDirectory: true)
    }

    // MARK: 运行外部工具

    /// 同步运行外部命令并收集输出（stdout + stderr 合并），支持超时与实时回调。
    static func runTool(_ executable: URL, arguments: [String], workingDirectory: URL? = nil,
                        timeout: TimeInterval = 300, onOutput: ((String) -> Void)? = nil) throws -> (exitCode: Int32, output: String) {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        if let wd = workingDirectory { process.currentDirectoryURL = wd }
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        process.standardInput = FileHandle.nullDevice

        let lock = NSLock()
        var collected = Data()
        let append: (Data) -> Void = { chunk in
            guard !chunk.isEmpty else { return }
            lock.lock()
            collected.append(chunk)
            lock.unlock()
            if let cb = onOutput, let text = String(data: chunk, encoding: .utf8), !text.isEmpty {
                cb(text)
            }
        }
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            append(data)
        }
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        do {
            try process.run()
        } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            throw CowabungaError.message("无法启动 \(executable.lastPathComponent)：\(error.localizedDescription)")
        }
        var timedOut = false
        if done.wait(timeout: .now() + timeout) == .timedOut {
            timedOut = true
            process.terminate()
            if done.wait(timeout: .now() + 3) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                _ = done.wait(timeout: .now() + 2)
            }
        }
        pipe.fileHandleForReading.readabilityHandler = nil
        append(pipe.fileHandleForReading.readDataToEndOfFile())
        lock.lock()
        let output = String(decoding: collected, as: UTF8.self)
        lock.unlock()
        if timedOut {
            throw CowabungaError.message("\(executable.lastPathComponent) 运行超时（\(Int(timeout)) 秒）已终止。\n输出末尾：\n\(tailText(output))")
        }
        return (process.terminationStatus, output)
    }

    private static func tailText(_ text: String, maxLines: Int = 12) -> String {
        let lines = text.split(whereSeparator: { $0 == "\n" || $0 == "\r" }).map(String.init)
        return lines.suffix(maxLines).joined(separator: "\n")
    }

    // MARK: 设备查询

    /// 用 Cowabunga Lite 发行包里的 ideviceinfo 读取设备名称 / 机型 / 系统版本（不需要越狱、不需要 SSH）。
    static func queryDevice(udid: String, timeout: TimeInterval = 30) throws -> CowabungaDeviceInfo {
        guard let tool = toolURL("ideviceinfo") else {
            throw CowabungaError.message("找不到 ideviceinfo 工具（应位于 App 的 Contents/MacOS/ 或 vendor/CowabungaLite/）。")
        }
        let result = try runTool(tool, arguments: ["-u", udid], timeout: timeout)
        if result.exitCode != 0 {
            throw CowabungaError.message("ideviceinfo 读取设备信息失败（退出码 \(result.exitCode)）。\n输出：\n\(tailText(result.output))\n请确认设备已解锁、已点“信任”，并关闭“查找我的 iPhone”后重试。")
        }
        var map: [String: String] = [:]
        for line in result.output.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            guard let range = line.range(of: ": ") else { continue }
            let key = String(line[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
            let value = String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !key.isEmpty, map[key] == nil { map[key] = value }
        }
        guard let version = map["ProductVersion"], !version.isEmpty else {
            throw CowabungaError.message("ideviceinfo 没有返回 ProductVersion。输出：\n\(tailText(result.output))")
        }
        return CowabungaDeviceInfo(udid: udid,
                                   name: map["DeviceName"] ?? "",
                                   productType: map["ProductType"] ?? "",
                                   version: version)
    }

    // MARK: 生成 SkipSetup 文件

    /// 按 Cowabunga Lite 的逻辑生成 EnabledTweaks 下的两个 plist：
    ///   - ConfigProfileDomain/.../CloudConfigurationDetails.plist（SkipSetup 42 项、CloudConfigurationUIComplete、IsSupervised、OrganizationName）
    ///   - ManagedPreferencesDomain/mobile/com.apple.purplebuddy.plist（SetupDone / SetupFinishedAllSteps / UserChoseLanguage）
    static func prepareWorkspace(at workspace: URL, settings: SupervisionSettings) throws {
        let fm = FileManager.default
        let enabled = workspace.appendingPathComponent("EnabledTweaks", isDirectory: true)
        let backup = workspace.appendingPathComponent("Backup", isDirectory: true)
        try fm.createDirectory(at: workspace, withIntermediateDirectories: true)
        for dir in [enabled, backup] where fm.fileExists(atPath: dir.path) {
            try fm.removeItem(at: dir)
        }
        let cloudURL = enabled.appendingPathComponent(cloudConfigurationRelativePath)
        let buddyURL = enabled.appendingPathComponent(purpleBuddyRelativePath)
        try fm.createDirectory(at: cloudURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.createDirectory(at: buddyURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        let cloud: [String: Any] = [
            "SkipSetup": settings.skipSetup ? skipSetupScreens : [String](),
            "CloudConfigurationUIComplete": settings.skipSetup,
            "IsSupervised": settings.supervised,
            "OrganizationName": settings.organizationName,
        ]
        let cloudData = try PropertyListSerialization.data(fromPropertyList: cloud, format: .xml, options: 0)
        try cloudData.write(to: cloudURL, options: .atomic)

        var buddy: [String: Any] = [:]
        if settings.skipSetup {
            buddy = ["SetupDone": true, "SetupFinishedAllSteps": true, "UserChoseLanguage": true]
        }
        let buddyData = try PropertyListSerialization.data(fromPropertyList: buddy, format: .xml, options: 0)
        try buddyData.write(to: buddyURL, options: .atomic)
    }

    // MARK: 生成部分备份（CreateBackup.sh）

    /// 运行 Cowabunga Lite 的 CreateBackup.sh <indir> <outdir>，把 EnabledTweaks 生成 Backup（Manifest.mbdb 旧式部分备份）。
    @discardableResult
    static func generateBackup(workspace: URL, vendor: URL? = nil, timeout: TimeInterval = 120,
                               onOutput: ((String) -> Void)? = nil) throws -> URL {
        guard let script = createBackupScriptURL(vendor: vendor) else {
            throw CowabungaError.message("找不到 Cowabunga Lite 的 CreateBackup.sh（应位于 App 的 Contents/Resources/CowabungaLite/ 或 vendor/CowabungaLite/）。")
        }
        let result = try runTool(URL(fileURLWithPath: "/bin/sh"), arguments: [script.path, "EnabledTweaks", "Backup"],
                                 workingDirectory: workspace, timeout: timeout, onOutput: onOutput)
        if result.exitCode != 0 {
            throw CowabungaError.message("CreateBackup.sh 执行失败（退出码 \(result.exitCode)）。\n输出：\n\(tailText(result.output))")
        }
        let backupDir = workspace.appendingPathComponent("Backup", isDirectory: true)
        for name in ["Manifest.mbdb", "Info.plist", "Status.plist", "Manifest.plist"] {
            let file = backupDir.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: file.path) else {
                throw CowabungaError.message("CreateBackup.sh 没有生成 Backup/\(name)。")
            }
        }
        return backupDir
    }

    // MARK: 写回设备（idevicebackup2 restore）

    /// 运行 Cowabunga Lite 发行包里的 idevicebackup2：
    ///   idevicebackup2 -u <UDID> -s Backup restore --system --skip-apps .
    static func restoreBackup(udid: String, workspace: URL, timeout: TimeInterval = 600,
                              onOutput: ((String) -> Void)? = nil) throws -> String {
        guard let tool = toolURL("idevicebackup2") else {
            throw CowabungaError.message("找不到 idevicebackup2 工具（应位于 App 的 Contents/MacOS/ 或 vendor/CowabungaLite/）。")
        }
        let result = try runTool(tool, arguments: ["-u", udid, "-s", "Backup", "restore", "--system", "--skip-apps", "."],
                                 workingDirectory: workspace, timeout: timeout, onOutput: onOutput)
        if result.exitCode != 0 {
            throw CowabungaError.message("idevicebackup2 restore 失败（退出码 \(result.exitCode)）。\n输出末尾：\n\(tailText(result.output))")
        }
        return result.output
    }

    // MARK: 完整流程

    /// 完整流程：读取设备 → 版本门禁（15.0–17.x）→ 生成 SkipSetup 文件 → CreateBackup.sh → idevicebackup2 restore。
    /// prepareOnly = true 时只做到生成 Backup 为止（演练，不碰设备）。
    /// deviceInfo 仅供测试注入，正常调用不传（自动用 ideviceinfo 读取）。
    @discardableResult
    static func apply(udid: String, supervised: Bool, organizationName: String,
                      backupRoot: URL? = nil, prepareOnly: Bool = false, timeout: TimeInterval = 600,
                      deviceInfo: CowabungaDeviceInfo? = nil,
                      log: ((String) -> Void)? = nil) throws -> CowabungaApplyResult {
        let say: (String) -> Void = { log?($0) }
        say("[\(projectName) 方式] 转载/移植自 \(projectName) \(projectVersion)（作者 \(authorName) · \(licenseName)）")

        let info: CowabungaDeviceInfo
        if let provided = deviceInfo {
            info = provided
        } else {
            info = try queryDevice(udid: udid)
        }
        say("设备：\(info.summary())（UDID \(udid)）")
        say(info.support.describe(version: info.version))
        guard info.supported else {
            throw CowabungaError.message("Cowabunga Lite 方式不支持这台设备：\(info.support.describe(version: info.version))\n（本工具把最高支持版本设为 iOS \(maxSupportedMajor)；iOS 13 设备请用已越狱的“开启监管模式”。）")
        }

        let settings = SupervisionSettings(supervised: supervised, organizationName: organizationName, skipSetup: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: Date())
        let action = supervised ? "cowabunga-enable" : "cowabunga-disable"
        let root = backupRoot ?? defaultBackupRoot
        let workspace = root.appendingPathComponent(udid, isDirectory: true).appendingPathComponent("\(stamp)_\(action)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
        } catch {
            throw CowabungaError.message("无法创建工作区 \(workspace.path)：\(error.localizedDescription)")
        }
        say("工作区：\(workspace.path)")
        if prepareOnly { say("演练模式（--prepare-only）：只生成 Backup，不会写入设备。") }

        say("① 生成 SkipSetup 文件（CloudConfigurationDetails.plist / com.apple.purplebuddy.plist）…")
        try prepareWorkspace(at: workspace, settings: settings)
        say("   IsSupervised=\(supervised ? "true" : "false") · OrganizationName=\(organizationName.isEmpty ? "（空）" : organizationName) · SkipSetup=\(skipSetupScreens.count) 项")

        say("② 运行 CreateBackup.sh 生成部分备份（Manifest.mbdb）…")
        let backupDir = try generateBackup(workspace: workspace) { chunk in
            log?(chunk.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        let files = (try? FileManager.default.contentsOfDirectory(atPath: backupDir.path)) ?? []
        say("   已生成 Backup/（\(files.count) 个文件）：\(files.sorted().joined(separator: ", "))")

        var restored = false
        var restoreOutput = ""
        if prepareOnly {
            say("③ 已跳过 idevicebackup2 restore（演练模式）。")
        } else {
            say("③ 运行 idevicebackup2 restore --system --skip-apps 写回设备…（期间请保持数据线连接、不要锁屏）")
            restoreOutput = try restoreBackup(udid: udid, workspace: workspace, timeout: timeout) { chunk in
                log?(chunk.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            restored = true
        }

        // 记录 meta.json（含转载署名）
        let meta: [String: Any] = [
            "action": action,
            "date": ISO8601DateFormatter().string(from: Date()),
            "udid": udid,
            "device": info.summary(),
            "ios_version": info.version,
            "product_type": info.productType,
            "supervised": supervised,
            "skip_setup": true,
            "organization_name": organizationName,
            "prepare_only": prepareOnly,
            "restored": restored,
            "credit": "\(projectName) \(projectVersion) by \(authorName) (\(licenseName)) — \(projectURL)",
        ]
        if let data = try? JSONSerialization.data(withJSONObject: meta, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: workspace.appendingPathComponent("meta.json"), options: .atomic)
        }
        return CowabungaApplyResult(info: info, settings: settings, workspace: workspace, restored: restored, restoreOutput: restoreOutput)
    }
}
