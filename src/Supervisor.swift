import Foundation

// MARK: - 错误与数据结构

enum SupervisorError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}

struct DeviceInfo {
    var modelId = ""
    var modelName = ""
    var iosVersion = ""
    var build = ""

    func summary() -> String {
        var name = modelName.isEmpty ? (modelId.isEmpty ? "未知型号" : modelId) : modelName
        if !modelId.isEmpty && modelId != name { name += "（\(modelId)）" }
        var version = iosVersion.isEmpty ? "系统版本未知" : "iOS \(iosVersion)"
        if !build.isEmpty { version += "（\(build)）" }
        return "\(name) · \(version)"
    }
}

struct DeviceStatus {
    var exists = false
    var supervised = false
    var organization = ""
    var format = ""
    var raw: Data? = nil
    var statText: String? = nil

    func describe() -> String {
        if !exists {
            return "文件状态：未找到 CloudConfigurationDetails.plist\n监管模式：未开启（点击“开启监管模式”会自动创建并写入）"
        }
        var lines: [String] = []
        lines.append("文件状态：存在（\(format.isEmpty ? "未知" : format) 格式）")
        lines.append("监管模式：\(supervised ? "已开启" : "未开启")（IsSupervised = \(supervised ? "true" : "false")）")
        lines.append("组织名称：\(organization.isEmpty ? "（未设置）" : organization)")
        if let stat = statText, !stat.isEmpty {
            lines.append("属主 / 权限 / 大小：\(stat)")
        }
        return lines.joined(separator: "\n")
    }
}

struct OpResult {
    var already = false
    var changed = false
    var backupPath: String? = nil
    var restoredFrom: String? = nil
    var status = DeviceStatus()
    var rebooted = false
}

// MARK: - 核心逻辑

/// 读取/修改设备上的监管配置文件（CloudConfigurationDetails.plist）。
///
/// 原理（iOS 13 越狱设备）：
///   /var/containers/Shared/SystemGroup/systemgroup.com.apple.configurationprofiles/
///       Library/ConfigurationProfiles/CloudConfigurationDetails.plist
/// 这个 plist 里的 IsSupervised 键决定设备是否处于“监管模式（Supervised）”。
/// 把它改成 true（并保持文件属主/权限不变），重启设备后生效；改回 false 并重启即可关闭。
enum Supervisor {
    static let profilesDir = "/var/containers/Shared/SystemGroup/systemgroup.com.apple.configurationprofiles/Library/ConfigurationProfiles"
    static let cloudPlist = profilesDir + "/CloudConfigurationDetails.plist"
    static let setAsidePlist = profilesDir + "/CloudConfigurationSetAsideDetails.plist"
    static let tempPrefix = "/tmp/.i13sup_"

    static var defaultBackupRoot: URL {
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Documents", isDirectory: true)
            .appendingPathComponent("iOS13监管模式备份", isDirectory: true)
    }

    /// 常见机型标识 -> 市场名称（找不到时直接显示机型标识）
    static let modelNames: [String: String] = [
        "iPhone11,2": "iPhone XS",
        "iPhone11,4": "iPhone XS Max",
        "iPhone11,6": "iPhone XS Max",
        "iPhone11,8": "iPhone XR",
        "iPhone12,1": "iPhone 11",
        "iPhone12,3": "iPhone 11 Pro",
        "iPhone12,5": "iPhone 11 Pro Max",
        "iPhone12,8": "iPhone SE（第二代）",
        "iPhone13,1": "iPhone 12 mini",
        "iPhone13,2": "iPhone 12",
        "iPhone13,3": "iPhone 12 Pro",
        "iPhone13,4": "iPhone 12 Pro Max",
        "iPhone14,2": "iPhone 13 Pro",
        "iPhone14,3": "iPhone 13 Pro Max",
        "iPhone14,4": "iPhone 13 mini",
        "iPhone14,5": "iPhone 13",
        "iPhone14,6": "iPhone SE（第三代）",
        "iPhone14,7": "iPhone 14",
        "iPhone14,8": "iPhone 14 Plus",
        "iPhone15,2": "iPhone 14 Pro",
        "iPhone15,3": "iPhone 14 Pro Max",
        "iPhone15,4": "iPhone 15",
        "iPhone15,5": "iPhone 15 Plus",
        "iPhone16,1": "iPhone 15 Pro",
        "iPhone16,2": "iPhone 15 Pro Max",
        "iPhone17,1": "iPhone 16 Pro",
        "iPhone17,2": "iPhone 16 Pro Max",
        "iPhone17,3": "iPhone 16",
        "iPhone17,4": "iPhone 16 Plus",
        "iPad11,6": "iPad（第 8 代）",
        "iPad11,7": "iPad（第 8 代）",
        "iPad8,9": "iPad Pro 11 英寸（第 2 代）",
        "iPad8,10": "iPad Pro 11 英寸（第 2 代）",
        "iPad8,11": "iPad Pro 12.9 英寸（第 4 代）",
        "iPad8,12": "iPad Pro 12.9 英寸（第 4 代）",
    ]

    /// 当设备上原本没有 CloudConfigurationDetails.plist 时使用的完整模板。
    static let defaultTemplate: [String: Any] = [
        "AllowPairing": true,
        "AwaitDeviceConfigured": false,
        "CloudConfigurationUIComplete": true,
        "ConfigurationSource": 0,
        "ConfigurationURL": "",
        "ConfigurationWasApplied": true,
        "IsMDMUnremovable": 0,
        "IsMandatory": false,
        "IsMultiUser": false,
        "IsSupervised": false,
        "OrganizationAddress": "N/A",
        "OrganizationAddressLine1": "N/A",
        "OrganizationAddressLine2": "N/A",
        "OrganizationCity": "N/A",
        "OrganizationCountry": "N/A",
        "OrganizationDepartment": "N/A",
        "OrganizationEmail": "noreply@localhost.localdomain",
        "OrganizationMagic": "",
        "OrganizationName": "",
        "OrganizationPhone": "N/A",
        "OrganizationSupportPhone": "N/A",
        "OrganizationZipCode": "N/A",
        "PostSetupProfileWasInstalled": true,
        "SkipSetup": [Any](),
        "SupervisorHostCertificates": [Any](),
    ]

    // MARK: 小工具

    static func shellQuote(_ text: String) -> String {
        return "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func errText(_ data: Data) -> String {
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func errText(_ text: String) -> String {
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: 设备信息

    static func getDeviceInfo(_ ssh: SSHController) -> DeviceInfo {
        var info = DeviceInfo()
        if let res = try? ssh.run("sysctl -n hw.model 2>/dev/null"), res.code == 0 {
            info.modelId = String(decoding: res.out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let res = try? ssh.run("cat /System/Library/CoreServices/SystemVersion.plist"), res.code == 0 {
            if let plist = try? PropertyListSerialization.propertyList(from: res.out, options: [], format: nil),
               let dict = plist as? [String: Any] {
                info.iosVersion = (dict["ProductVersion"] as? String) ?? ""
                info.build = (dict["ProductBuildVersion"] as? String) ?? ""
            }
        }
        if info.modelId.isEmpty {
            info.modelName = "未知型号"
        } else {
            info.modelName = modelNames[info.modelId] ?? info.modelId
        }
        return info
    }

    // MARK: 读写设备文件

    /// 读取设备文件原始字节；文件不存在返回 nil。
    static func readRemoteFile(_ ssh: SSHController, _ path: String) throws -> Data? {
        let q = shellQuote(path)
        let cmd = "if [ -f \(q) ]; then printf 'I13SUP_FILE\\n'; cat \(q); else printf 'I13SUP_NONE\\n'; fi"
        let res = try ssh.run(cmd)
        if res.code != 0 {
            throw SupervisorError.message("读取 \(path) 失败：\(errText(res.err).isEmpty ? "退出码 \(res.code)" : errText(res.err))")
        }
        let out = res.out
        let noneMarker = Data("I13SUP_NONE".utf8)
        if out.starts(with: noneMarker) { return nil }
        let fileMarker = Data("I13SUP_FILE\n".utf8)
        if out.starts(with: fileMarker) {
            return Data(out.dropFirst(fileMarker.count))
        }
        throw SupervisorError.message("读取 \(path) 时返回了无法识别的内容。")
    }

    /// 返回设备文件的 "属主:组 | 权限 | 大小" 文本。
    static func statRemote(_ ssh: SSHController, _ path: String) -> String? {
        guard let res = try? ssh.run("stat -f '%Su:%Sg | %Lp | %z' \(shellQuote(path)) 2>/dev/null"), res.code == 0 else {
            return nil
        }
        let text = String(decoding: res.out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    // MARK: plist 处理

    /// 基于原始 plist 数据生成修改后的 plist 数据。
    ///
    /// - raw 为 nil：使用内置模板新建；
    /// - raw 存在：保留所有原有键，只改 IsSupervised（以及需要时的 OrganizationName / Magic），
    ///   并尽量保持原有的 XML / 二进制格式。
    static func makeModifiedPlist(raw: Data?, supervised: Bool, orgName: String?) throws -> Data {
        var dict: [String: Any]
        var format: PropertyListSerialization.PropertyListFormat = .xml

        if let raw = raw {
            let plist: Any
            do {
                plist = try PropertyListSerialization.propertyList(from: raw, options: [], format: nil)
            } catch {
                throw SupervisorError.message("CloudConfigurationDetails.plist 解析失败：\(error.localizedDescription)")
            }
            guard let existing = plist as? [String: Any] else {
                throw SupervisorError.message("CloudConfigurationDetails.plist 内容不是字典，格式异常。")
            }
            dict = existing
            let binaryMarker = Data("bplist".utf8)
            format = raw.starts(with: binaryMarker) ? .binary : .xml
        } else {
            dict = defaultTemplate
            dict["OrganizationMagic"] = UUID().uuidString
            dict["OrganizationName"] = "个人监管"
            format = .xml
        }

        dict["IsSupervised"] = supervised

        if supervised {
            if let org = orgName, !org.isEmpty {
                dict["OrganizationName"] = org
            }
            if (dict["OrganizationName"] as? String ?? "").isEmpty {
                dict["OrganizationName"] = "个人监管"
            }
            if (dict["OrganizationMagic"] as? String ?? "").isEmpty {
                dict["OrganizationMagic"] = UUID().uuidString
            }
        }

        do {
            return try PropertyListSerialization.data(fromPropertyList: dict, format: format, options: 0)
        } catch {
            throw SupervisorError.message("生成新的 plist 失败：\(error.localizedDescription)")
        }
    }

    /// 读取设备当前的监管状态。
    static func getStatus(_ ssh: SSHController) throws -> DeviceStatus {
        guard let raw = try readRemoteFile(ssh, cloudPlist) else {
            return DeviceStatus()
        }
        let plist: Any
        do {
            plist = try PropertyListSerialization.propertyList(from: raw, options: [], format: nil)
        } catch {
            throw SupervisorError.message("设备上的 CloudConfigurationDetails.plist 无法解析：\(error.localizedDescription)")
        }
        guard let dict = plist as? [String: Any] else {
            throw SupervisorError.message("设备上的 CloudConfigurationDetails.plist 内容异常。")
        }

        var status = DeviceStatus()
        status.exists = true
        if let b = dict["IsSupervised"] as? Bool {
            status.supervised = b
        } else if let n = dict["IsSupervised"] as? NSNumber {
            status.supervised = n.boolValue
        }
        status.organization = (dict["OrganizationName"] as? String) ?? ""
        status.format = raw.starts(with: Data("bplist".utf8)) ? "binary" : "xml"
        status.raw = raw
        status.statText = statRemote(ssh, cloudPlist)
        return status
    }

    // MARK: 写入

    /// 把新的 plist 数据写到设备的 dest 路径。
    ///
    /// 已存在：原地覆盖（cat > 文件），保留原文件的属主和权限；首次覆盖前保存 .ios13sup.bak。
    /// 不存在：复制并设置 root:wheel 644。
    static func applyPlist(_ ssh: SSHController, dest: String, data: Data) throws {
        let tmp = tempPrefix + String(UUID().uuidString.prefix(10))
        let (rc, err) = try ssh.writeFile(tmp, data: data)
        if rc != 0 {
            throw SupervisorError.message("上传新配置到设备失败：\(errText(err).isEmpty ? "退出码 \(rc)" : errText(err))")
        }

        let script = "D=\(shellQuote(dest)); T=\(shellQuote(tmp)); " +
            "if [ -f \"$D\" ]; then " +
            "if [ ! -f \"$D.ios13sup.bak\" ]; then cp -p \"$D\" \"$D.ios13sup.bak\" 2>/dev/null || true; fi; " +
            "if ! cat \"$T\" > \"$D\"; then rm -f \"$T\"; exit 1; fi; " +
            "else " +
            "if ! cp \"$T\" \"$D\"; then rm -f \"$T\"; exit 1; fi; " +
            "chown root:wheel \"$D\" 2>/dev/null || true; chmod 644 \"$D\" 2>/dev/null || true; " +
            "fi; rm -f \"$T\""

        let res = try ssh.run(script)
        if res.code != 0 {
            throw SupervisorError.message("写入 \(dest) 失败：\(errText(res.err).isEmpty ? "远程命令退出码 \(res.code)" : errText(res.err))")
        }
    }

    /// 重启设备。设备重启时连接会断开，这里忽略返回结果。
    static func rebootDevice(_ ssh: SSHController) {
        _ = try? ssh.run("reboot", timeout: 6)
    }

    // MARK: 备份

    private static func timestamp(_ format: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter.string(from: Date())
    }

    /// 把修改前的原始文件保存到 Mac 本地，返回备份目录。
    @discardableResult
    static func saveBackup(root: URL, udid: String, action: String, cloudRaw: Data?, setAsideRaw: Data?, info: DeviceInfo?) throws -> URL {
        let fm = FileManager.default
        let safeUDID = udid.isEmpty ? "unknown" : String(udid.map { ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") ? $0 : "_" })
        let stamp = timestamp("yyyyMMdd-HHmmss")
        let base = root.appendingPathComponent(safeUDID, isDirectory: true)
        var folder = base.appendingPathComponent("\(stamp)_\(action)", isDirectory: true)
        var counter = 1
        while fm.fileExists(atPath: folder.path) {
            counter += 1
            folder = base.appendingPathComponent("\(stamp)_\(action)_\(counter)", isDirectory: true)
        }
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            if let cloudRaw = cloudRaw {
                try cloudRaw.write(to: folder.appendingPathComponent("CloudConfigurationDetails.plist"))
            }
            if let setAsideRaw = setAsideRaw {
                try setAsideRaw.write(to: folder.appendingPathComponent("CloudConfigurationSetAsideDetails.plist"))
            }
            var meta: [String: Any] = [
                "udid": udid,
                "created_at": timestamp("yyyy-MM-dd HH:mm:ss"),
                "action": action,
                "cloud_existed": cloudRaw != nil,
                "setaside_existed": setAsideRaw != nil,
            ]
            if let info = info {
                meta["device"] = info.summary()
                meta["device_model_id"] = info.modelId
                meta["ios_version"] = info.iosVersion
                meta["ios_build"] = info.build
            }
            let json = try JSONSerialization.data(withJSONObject: meta, options: [.prettyPrinted, .sortedKeys])
            try json.write(to: folder.appendingPathComponent("meta.json"))
        } catch {
            throw SupervisorError.message("保存本地备份失败：\(error.localizedDescription)")
        }
        return folder
    }

    /// 按时间倒序列出本地备份的 CloudConfigurationDetails.plist 文件。
    static func listBackups(root: URL? = nil) -> [URL] {
        let base = root ?? defaultBackupRoot
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: base, includingPropertiesForKeys: [.contentModificationDateKey], options: [], errorHandler: nil) else {
            return []
        }
        var files: [(URL, Date)] = []
        for case let url as URL in enumerator {
            if url.lastPathComponent == "CloudConfigurationDetails.plist" {
                let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date.distantPast
                files.append((url, date))
            }
        }
        files.sort { $0.1 > $1.1 }
        return files.map { $0.0 }
    }

    // MARK: 对外操作

    static func enableSupervision(_ ssh: SSHController,
                                  udid: String,
                                  orgName: String = "",
                                  backupRoot: URL? = nil,
                                  reboot: Bool = true,
                                  info: DeviceInfo? = nil) throws -> OpResult {
        let root = backupRoot ?? defaultBackupRoot
        let status = try getStatus(ssh)
        if status.exists && status.supervised {
            return OpResult(already: true, changed: false, backupPath: nil, restoredFrom: nil, status: status, rebooted: false)
        }

        let setAsideRaw = try readRemoteFile(ssh, setAsidePlist)
        let backupFolder = try saveBackup(root: root, udid: udid, action: "enable", cloudRaw: status.raw, setAsideRaw: setAsideRaw, info: info)

        try applyPlist(ssh, dest: cloudPlist, data: try makeModifiedPlist(raw: status.raw, supervised: true, orgName: orgName))

        // 如果设备上存在“暂存”配置文件且带有 IsSupervised 键，一并改为 true
        if let setAsideRaw = setAsideRaw,
           let plist = try? PropertyListSerialization.propertyList(from: setAsideRaw, options: [], format: nil),
           let dict = plist as? [String: Any], dict["IsSupervised"] != nil {
            try? applyPlist(ssh, dest: setAsidePlist, data: try makeModifiedPlist(raw: setAsideRaw, supervised: true, orgName: orgName))
        }

        let check = try getStatus(ssh)
        guard check.exists && check.supervised else {
            throw SupervisorError.message("写入后回读校验失败：IsSupervised 仍不是 true，请检查设备文件权限。")
        }

        var result = OpResult(already: false, changed: true, backupPath: backupFolder.path, restoredFrom: nil, status: check, rebooted: false)
        if reboot {
            rebootDevice(ssh)
            result.rebooted = true
        }
        return result
    }

    static func disableSupervision(_ ssh: SSHController,
                                   udid: String,
                                   backupRoot: URL? = nil,
                                   reboot: Bool = true,
                                   info: DeviceInfo? = nil) throws -> OpResult {
        let root = backupRoot ?? defaultBackupRoot
        let status = try getStatus(ssh)
        guard status.exists else {
            throw SupervisorError.message("设备上没有 CloudConfigurationDetails.plist，当前无需关闭监管模式。")
        }
        if !status.supervised {
            return OpResult(already: true, changed: false, backupPath: nil, restoredFrom: nil, status: status, rebooted: false)
        }

        let setAsideRaw = try readRemoteFile(ssh, setAsidePlist)
        let backupFolder = try saveBackup(root: root, udid: udid, action: "disable", cloudRaw: status.raw, setAsideRaw: setAsideRaw, info: info)

        try applyPlist(ssh, dest: cloudPlist, data: try makeModifiedPlist(raw: status.raw, supervised: false, orgName: nil))

        if let setAsideRaw = setAsideRaw,
           let plist = try? PropertyListSerialization.propertyList(from: setAsideRaw, options: [], format: nil),
           let dict = plist as? [String: Any], dict["IsSupervised"] != nil {
            try? applyPlist(ssh, dest: setAsidePlist, data: try makeModifiedPlist(raw: setAsideRaw, supervised: false, orgName: nil))
        }

        let check = try getStatus(ssh)
        guard !check.supervised else {
            throw SupervisorError.message("写入后回读校验失败：IsSupervised 仍为 true。")
        }

        var result = OpResult(already: false, changed: true, backupPath: backupFolder.path, restoredFrom: nil, status: check, rebooted: false)
        if reboot {
            rebootDevice(ssh)
            result.rebooted = true
        }
        return result
    }

    static func restoreBackup(_ ssh: SSHController,
                              udid: String,
                              sourceFile: String,
                              backupRoot: URL? = nil,
                              reboot: Bool = true,
                              info: DeviceInfo? = nil) throws -> OpResult {
        let expanded = (sourceFile as NSString).expandingTildeInPath
        let srcURL = URL(fileURLWithPath: expanded)
        guard FileManager.default.fileExists(atPath: srcURL.path) else {
            throw SupervisorError.message("找不到备份文件：\(expanded)")
        }
        guard let data = try? Data(contentsOf: srcURL) else {
            throw SupervisorError.message("无法读取备份文件：\(expanded)")
        }
        let plist: Any
        do {
            plist = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        } catch {
            throw SupervisorError.message("所选文件不是有效的 plist，无法恢复：\(error.localizedDescription)")
        }
        guard let dict = plist as? [String: Any] else {
            throw SupervisorError.message("所选文件内容不是 plist 字典，无法恢复。")
        }
        let expectedSupervised = (dict["IsSupervised"] as? Bool) ?? false

        let root = backupRoot ?? defaultBackupRoot
        let status = try getStatus(ssh)
        let setAsideRaw = try readRemoteFile(ssh, setAsidePlist)
        let backupFolder = try saveBackup(root: root, udid: udid, action: "before-restore", cloudRaw: status.raw, setAsideRaw: setAsideRaw, info: info)

        try applyPlist(ssh, dest: cloudPlist, data: data)

        let check = try getStatus(ssh)
        guard check.supervised == expectedSupervised else {
            throw SupervisorError.message("恢复后回读校验失败，请检查设备文件权限。")
        }

        var result = OpResult(already: false, changed: true, backupPath: backupFolder.path, restoredFrom: srcURL.path, status: check, rebooted: false)
        if reboot {
            rebootDevice(ssh)
            result.rebooted = true
        }
        return result
    }
}
