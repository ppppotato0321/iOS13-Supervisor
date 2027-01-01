import Foundation

// MARK: - 延迟升级（DelayOTA）描述文件

/// 延迟升级（DelayOTA）的一个可升级版本条目。
///
/// 数据来自 dhinakg 的公开页 https://dhinakg.github.io/delayed-otas.html
/// （页面 JS 读取的 JSON：https://dhinakg.github.io/check-pallas/minified-v3.json，
///  描述文件模板：https://dhinakg.github.io/check-pallas/template.mobileconfig）。
/// 原理：iOS 对受监督设备保留 90 天延迟窗口，安装带 forceDelayedSoftwareUpdates + enforcedSoftwareUpdateDelay
/// 的 .mobileconfig 后，设备会看到该窗口内仍可安装的旧版本系统。
struct DelayOTAVersion: Equatable {
    let section: String        // 分组标题，如 "iOS Legacy v4 (devices supporting up to iOS 18)"
    let name: String           // 如 "iOS 18.7.12 (22H390)"
    let delay: Int             // 写入描述文件的延迟天数（1–90）
    let latest: Bool           // 是否为该分支当前最新版（最新版不需要描述文件）
    let alternate: Bool        // 是否为备用方案（需要 iOS 14.5+）
    let imminent: Bool         // 是否即将过期
    let mdmOnly: Bool          // 是否仅 MDM 可用（不提供描述文件）
    let mdmAvailable: Bool     // 是否能与 MDM 一起使用（对普通用户无影响）
    let expiry: Date?          // 预计失效时间（UTC），最新版为 nil

    /// 名称里版本号之前的部分，例如 "iOS"、"iPadOS"、"macOS Tahoe"
    var platformName: String {
        let parsed = DelayOTAVersion.parseName(name)
        return parsed.platform.isEmpty ? name : parsed.platform
    }

    /// 版本号，例如 "18.7.12"
    var version: String { DelayOTAVersion.parseName(name).version }

    /// 编译号，例如 "22H390"
    var build: String { DelayOTAVersion.parseName(name).build }

    /// 是否提供描述文件下载：非最新版、非 MDM 专用、延迟天数有效。
    var downloadable: Bool { !latest && !mdmOnly && delay > 0 }

    /// 保存到本机时的文件名，例如 DelayOTA_iOS_18.7.12_22H390_delay53d.mobileconfig
    /// 备用（Alternate）分支条目会在末尾加 `_alternate`，提醒它与同延迟主分支条目是同一份描述文件。
    var fileName: String {
        let token = DelayOTAVersion.sanitize(platformName.isEmpty ? "iOS" : platformName)
        let ver = DelayOTAVersion.sanitize(version.isEmpty ? "unknown" : version)
        let b = DelayOTAVersion.sanitize(build.isEmpty ? "0" : build)
        let alt = alternate ? "_alternate" : ""
        return "DelayOTA_\(token)_\(ver)_\(b)_delay\(delay)d\(alt).mobileconfig"
    }

    /// 失效时间 + 剩余天数（取决于本机时区与当前时间）。
    func expiryText(now: Date = Date()) -> String {
        if latest { return "当前最新，无需描述文件" }
        guard let expiry = expiry else { return "有效期未知" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        let text = formatter.string(from: expiry)
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day],
                                           from: calendar.startOfDay(for: now),
                                           to: calendar.startOfDay(for: expiry)).day ?? 0
        if days < 0 { return "\(text)（已过期）" }
        if imminent { return "\(text)（剩 \(days) 天，即将过期）" }
        return "\(text)（剩 \(days) 天）"
    }

    /// 列表里显示的简要状态。
    func statusText(now: Date = Date()) -> String {
        if mdmOnly { return "仅 MDM 可用，不提供描述文件" }
        if latest { return "当前最新，无需描述文件" }
        var parts = ["延迟 \(delay) 天", expiryText(now: now)]
        if alternate { parts.append("备用(Alternate)分支，需 iOS 14.5+，与同延迟主分支共用同一份描述文件") }
        return parts.joined(separator: " · ")
    }

    /// 供命令行选择版本：支持名称片段、版本号、编译号或 "版本 (编译号)"。
    func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return false }
        if name.lowercased().contains(q) { return true }
        if !version.isEmpty, version.lowercased() == q { return true }
        if !build.isEmpty, build.lowercased() == q { return true }
        if !version.isEmpty, "\(version) (\(build))".lowercased().contains(q) { return true }
        return false
    }

    // MARK: 解析

    private static func sanitize(_ text: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: ".-")
        let scalars = text.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        var result = String(scalars)
        while result.contains("__") { result = result.replacingOccurrences(of: "__", with: "_") }
        return result.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
    }

    /// "iOS 18.7.12 (22H390)" -> ("iOS", "18.7.12", "22H390")
    static func parseName(_ name: String) -> (platform: String, version: String, build: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var build = ""
        var head = trimmed
        if trimmed.hasSuffix(")"), let open = trimmed.lastIndex(of: "(") {
            let inside = String(trimmed[trimmed.index(after: open)..<trimmed.index(before: trimmed.endIndex)])
            build = inside.trimmingCharacters(in: .whitespaces)
            head = String(trimmed[..<open]).trimmingCharacters(in: .whitespaces)
        }
        let parts = head.split(separator: " ").map(String.init)
        if let last = parts.last, let first = last.first, first.isNumber {
            return (parts.dropLast().joined(separator: " "), last, build)
        }
        return (head, "", build)
    }
}

struct DelayOTASection: Equatable {
    let title: String
    let items: [DelayOTAVersion]
}

struct DelayOTACatalog {
    let updated: Date?
    let sections: [DelayOTASection]

    var all: [DelayOTAVersion] { sections.flatMap { $0.items } }
    var downloadable: [DelayOTAVersion] { all.filter { $0.downloadable } }

    func updatedText() -> String {
        guard let updated = updated else { return "未知" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: updated)
    }

    /// 分组的短名称，例如 "iOS Legacy v4 (devices supporting up to iOS 18)" -> "iOS Legacy v4"
    static func shortTitle(_ title: String) -> String {
        if let range = title.range(of: " (") {
            return String(title[..<range.lowerBound])
        }
        return title
    }

    /// 备用（Alternate）条目的“同延迟主分支”条目：同一分组、延迟天数相同、非备用、非最新、非 MDM 专用。
    /// 两者的描述文件内容字节完全相同（模板只填延迟天数），设备最终显示哪个版本由设备向 Apple 更新服务器查询决定。
    func primaryTwin(of version: DelayOTAVersion) -> DelayOTAVersion? {
        guard version.alternate else { return nil }
        return all.first {
            $0.alternate == false && $0.latest == false && $0.mdmOnly == false
                && $0.section == version.section && $0.delay == version.delay && $0.name != version.name
        }
    }

    /// 备用条目的解释文案；非备用条目返回 nil。
    func alternateNote(for version: DelayOTAVersion) -> String? {
        guard version.alternate else { return nil }
        let twin = primaryTwin(of: version)
        let twinText = twin.map { "主分支「\($0.name)」" } ?? "同延迟天数的主分支版本"
        return "“\(version.name)”是备用（Alternate）分支条目：它的描述文件与延迟 \(version.delay) 天的\(twinText)字节完全相同，手机显示哪个版本由设备向 Apple 更新服务器查询决定，而不是由文件名决定。只有支持“备用更新受众”的系统（iOS/iPadOS 14.5 及以上）才会看到备用分支版本；低于 iOS 14.5 的设备（例如 iOS 13.6）安装后只会显示\(twinText)。如果想升级的正是\(twinText)，下载这个条目和下载\(twinText)得到的是同一个文件。"
    }
}

enum DelayOTAError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}

enum DelayOTA {
    /// 数据来源页面（供界面 / 文档展示）
    static let pageURL = "https://dhinakg.github.io/delayed-otas.html"
    static let sourceName = "dhinakg.github.io/delayed-otas"

    /// 版本列表 JSON：优先 GitHub Pages 主站，失败时回退到 GitHub 仓库 gh-pages 分支的原始文件。
    static let dataURLs: [URL] = [
        URL(string: "https://dhinakg.github.io/check-pallas/minified-v3.json")!,
        URL(string: "https://raw.githubusercontent.com/dhinakg/check-pallas/gh-pages/minified-v3.json")!,
    ]

    /// 描述文件模板（其中 {DELAYPERIOD} 会被替换为延迟天数）。
    static let templateURLs: [URL] = [
        URL(string: "https://dhinakg.github.io/check-pallas/template.mobileconfig")!,
        URL(string: "https://raw.githubusercontent.com/dhinakg/check-pallas/gh-pages/template.mobileconfig")!,
    ]

    static let placeholder = "{DELAYPERIOD}"

    /// 下载目录：~/Downloads/iOS13监管模式-延迟升级
    static var defaultDownloadDir: URL {
        let base = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
        return base.appendingPathComponent("iOS13监管模式-延迟升级", isDirectory: true)
    }

    // MARK: 网络

    /// 同步 GET，返回响应体。失败抛出带中文说明的 DelayOTAError。
    static func httpGet(_ url: URL, timeout: TimeInterval = 15) throws -> Data {
        let semaphore = DispatchSemaphore(value: 0)
        var resultData: Data?
        var resultError: Error?
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
        request.setValue("iOS13Supervisor/1.2 (macOS)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json, application/xml, */*", forHTTPHeaderField: "Accept")
        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            if let error = error {
                resultError = DelayOTAError.message(error.localizedDescription)
            } else if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                resultError = DelayOTAError.message("HTTP \(http.statusCode)")
            } else {
                resultData = data ?? Data()
            }
            semaphore.signal()
        }
        task.resume()
        if semaphore.wait(timeout: .now() + timeout + 5) == .timedOut {
            task.cancel()
            throw DelayOTAError.message("请求超时（\(url.host ?? "网络")）")
        }
        if let error = resultError {
            throw DelayOTAError.message(error.localizedDescription)
        }
        let data = resultData ?? Data()
        if data.isEmpty {
            throw DelayOTAError.message("服务器返回了空内容")
        }
        return data
    }

    /// 在线获取延迟升级版本列表。
    static func fetchCatalog(timeout: TimeInterval = 15) throws -> DelayOTACatalog {
        var errors: [String] = []
        for url in dataURLs {
            do {
                let data = try httpGet(url, timeout: timeout)
                return try parseCatalog(data)
            } catch {
                errors.append("\(url.host ?? url.absoluteString)：\(error.localizedDescription)")
            }
        }
        throw DelayOTAError.message("在线获取延迟升级列表失败。\n" +
                                    errors.map { "· \($0)" }.joined(separator: "\n") +
                                    "\n请检查网络连接后重试（来源：\(pageURL)）。")
    }

    /// 在线获取描述文件模板（带 {DELAYPERIOD} 占位符的 .mobileconfig）。
    static func fetchTemplate(timeout: TimeInterval = 15) throws -> Data {
        var errors: [String] = []
        for url in templateURLs {
            do {
                let data = try httpGet(url, timeout: timeout)
                guard let text = String(data: data, encoding: .utf8), text.contains(placeholder) else {
                    throw DelayOTAError.message("模板内容异常（缺少 \(placeholder) 占位符）")
                }
                _ = try buildProfile(template: data, delay: 1)   // 预校验模板可用
                return data
            } catch {
                errors.append("\(url.host ?? url.absoluteString)：\(error.localizedDescription)")
            }
        }
        throw DelayOTAError.message("在线获取描述文件模板失败。\n" +
                                    errors.map { "· \($0)" }.joined(separator: "\n") +
                                    "\n请检查网络连接后重试。")
    }

    // MARK: 解析

    static func parseISO(_ text: String) -> Date? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFraction.date(from: text) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: text)
    }

    static func parseCatalog(_ data: Data) throws -> DelayOTACatalog {
        let rootObject: Any
        do {
            rootObject = try JSONSerialization.jsonObject(with: data, options: [])
        } catch {
            throw DelayOTAError.message("延迟升级数据不是有效的 JSON：\(error.localizedDescription)")
        }
        guard let root = rootObject as? [String: Any], !root.isEmpty else {
            throw DelayOTAError.message("延迟升级数据格式异常。")
        }

        var updated: Date?
        if let dateText = root["_date"] as? String {
            updated = parseISO(dateText)
        }

        var sections: [DelayOTASection] = []
        for (key, value) in root where key != "_date" {
            guard let rawItems = value as? [[String: Any]] else { continue }
            var items: [DelayOTAVersion] = []
            for dict in rawItems {
                guard let name = dict["name"] as? String, !name.isEmpty else { continue }
                let delay = (dict["delay"] as? NSNumber)?.intValue ?? 0
                let latest = (dict["latest"] as? NSNumber)?.boolValue ?? false
                let alternate = (dict["alternate"] as? NSNumber)?.boolValue ?? false
                let imminent = (dict["imminent"] as? NSNumber)?.boolValue ?? false
                let mdmOnly = (dict["mdm_only"] as? NSNumber)?.boolValue ?? false
                let mdmAvailable = (dict["mdm_available"] as? NSNumber)?.boolValue ?? true
                let expiry: Date? = (dict["date"] as? String).flatMap { parseISO($0) }
                items.append(DelayOTAVersion(section: key, name: name, delay: delay, latest: latest,
                                             alternate: alternate, imminent: imminent, mdmOnly: mdmOnly,
                                             mdmAvailable: mdmAvailable, expiry: expiry))
            }
            if !items.isEmpty {
                sections.append(DelayOTASection(title: key, items: items))
            }
        }
        guard !sections.isEmpty else {
            throw DelayOTAError.message("延迟升级数据里没有任何版本条目。")
        }
        sections.sort { a, b in
            let ra = sectionRank(a.title)
            let rb = sectionRank(b.title)
            if ra.platform != rb.platform { return ra.platform < rb.platform }
            if ra.legacy != rb.legacy { return ra.legacy < rb.legacy }
            return a.title < b.title
        }
        return DelayOTACatalog(updated: updated, sections: sections)
    }

    /// 分组排序：iOS → iPadOS → tvOS → macOS；非 Legacy 在前，Legacy 按 vN 从高到低，无编号的 Legacy 最后。
    static func sectionRank(_ title: String) -> (platform: Int, legacy: Int) {
        let lower = title.lowercased()
        let platform: Int
        if lower.hasPrefix("ios ") || lower == "ios" || lower.hasPrefix("ios(") {
            platform = 0
        } else if lower.hasPrefix("ipados") {
            platform = 1
        } else if lower.hasPrefix("tvos") {
            platform = 2
        } else if lower.hasPrefix("macos") {
            platform = 3
        } else {
            platform = 4
        }
        var legacy = 0
        if lower.contains("legacy") {
            legacy = 100
            if let range = title.range(of: "v[0-9]+", options: .regularExpression) {
                let number = Int(title[range].dropFirst()) ?? 1
                legacy = 100 - number
            }
        }
        return (platform, legacy)
    }

    // MARK: 生成描述文件

    /// 把模板里的 {DELAYPERIOD} 替换为指定天数，并校验生成的 plist 确实是延迟升级限制描述文件。
    static func buildProfile(template: Data, delay: Int) throws -> Data {
        guard delay >= 1 && delay <= 90 else {
            throw DelayOTAError.message("延迟天数无效：\(delay)（有效范围 1–90 天）。")
        }
        guard let text = String(data: template, encoding: .utf8), text.contains(placeholder) else {
            throw DelayOTAError.message("描述文件模板格式异常：缺少 \(placeholder) 占位符。")
        }
        let filled = text.replacingOccurrences(of: placeholder, with: String(delay))
        guard let data = filled.data(using: .utf8) else {
            throw DelayOTAError.message("无法生成描述文件数据。")
        }
        let plist: Any
        do {
            plist = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        } catch {
            throw DelayOTAError.message("生成的描述文件不是合法 plist：\(error.localizedDescription)")
        }
        guard let dict = plist as? [String: Any],
              (dict["PayloadType"] as? String) == "Configuration",
              let contents = dict["PayloadContent"] as? [[String: Any]],
              let first = contents.first,
              ((first["forceDelayedSoftwareUpdates"] as? NSNumber)?.boolValue ?? false) == true,
              ((first["enforcedSoftwareUpdateDelay"] as? NSNumber)?.intValue ?? -1) == delay else {
            throw DelayOTAError.message("模板校验失败：不是预期的延迟升级（DelayOTA）限制描述文件。")
        }
        return data
    }

    /// 下载指定版本的描述文件到本机；template 为 nil 时先在线获取模板。
    /// 返回保存后的文件路径。
    @discardableResult
    static func downloadProfile(for version: DelayOTAVersion,
                                template: Data? = nil,
                                directory: URL? = nil,
                                timeout: TimeInterval = 15) throws -> URL {
        guard version.downloadable else {
            if version.latest {
                throw DelayOTAError.message("“\(version.name)”是当前最新可用版本，不需要延迟升级描述文件，直接在设备上 设置 → 通用 → 软件更新 检查更新即可。")
            }
            if version.mdmOnly {
                throw DelayOTAError.message("“\(version.name)”仅 MDM 可用，不提供描述文件。")
            }
            throw DelayOTAError.message("“\(version.name)”没有可下载的延迟升级描述文件（延迟天数 \(version.delay)）。")
        }
        let templateData = try template ?? fetchTemplate(timeout: timeout)
        let profile = try buildProfile(template: templateData, delay: version.delay)
        let dir = directory ?? defaultDownloadDir
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            throw DelayOTAError.message("无法创建下载目录 \(dir.path)：\(error.localizedDescription)")
        }
        let destination = dir.appendingPathComponent(version.fileName)
        do {
            try profile.write(to: destination, options: .atomic)
        } catch {
            throw DelayOTAError.message("保存描述文件失败：\(error.localizedDescription)")
        }
        return destination
    }
}
