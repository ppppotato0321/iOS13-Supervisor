import Foundation

// iOS13Supervisor 离线自测：不依赖真机 SSH，重点验证 plist 逻辑、备份逻辑、设备选择与 usbmux 通信。
// 编译运行：bash tests/run_tests.sh

var passed = 0
var failed = 0

func check(_ condition: Bool, _ name: String) {
    if condition {
        passed += 1
        print("  ✅ \(name)")
    } else {
        failed += 1
        print("  ❌ \(name)")
    }
}

func checkEqual<T: Equatable>(_ actual: T, _ expected: T, _ name: String) {
    if actual == expected {
        passed += 1
        print("  ✅ \(name)")
    } else {
        failed += 1
        print("  ❌ \(name)（期望 \(expected)，实际 \(actual)）")
    }
}

func parseDict(_ data: Data) -> [String: Any] {
    guard let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
          let dict = plist as? [String: Any] else { return [:] }
    return dict
}

// MARK: 1. 新建模板

print("\n[1] makeModifiedPlist：设备上原本没有 plist（新建模板）")
do {
    let data = try Supervisor.makeModifiedPlist(raw: nil, supervised: true, orgName: "测试组织")
    check(data.starts(with: Data("<?xml".utf8)), "新建输出为 XML 格式")
    let d = parseDict(data)
    checkEqual(d["IsSupervised"] as? Bool, true, "IsSupervised = true")
    checkEqual(d["OrganizationName"] as? String, "测试组织", "OrganizationName = 传入组织名")
    check(!((d["OrganizationMagic"] as? String) ?? "").isEmpty, "OrganizationMagic 自动生成且非空")
    checkEqual(d["AllowPairing"] as? Bool, true, "模板 AllowPairing = true")
    checkEqual(d["CloudConfigurationUIComplete"] as? Bool, true, "模板 CloudConfigurationUIComplete = true")
    checkEqual(d["ConfigurationWasApplied"] as? Bool, true, "模板 ConfigurationWasApplied = true")
    checkEqual(d["PostSetupProfileWasInstalled"] as? Bool, true, "模板 PostSetupProfileWasInstalled = true")
    checkEqual(d["ConfigurationSource"] as? Int, 0, "模板 ConfigurationSource = 0")
    check((d["SkipSetup"] as? [Any])?.isEmpty == true, "模板 SkipSetup 为空数组")
    check((d["SupervisorHostCertificates"] as? [Any])?.isEmpty == true, "模板 SupervisorHostCertificates 为空数组")

    let d2 = parseDict(try Supervisor.makeModifiedPlist(raw: nil, supervised: true, orgName: ""))
    checkEqual(d2["OrganizationName"] as? String, "个人监管", "未传组织名时回退为“个人监管”")

    let d3 = parseDict(try Supervisor.makeModifiedPlist(raw: nil, supervised: false, orgName: nil))
    checkEqual(d3["IsSupervised"] as? Bool, false, "supervised=false 时 IsSupervised = false")
    check(!((d3["OrganizationMagic"] as? String) ?? "").isEmpty, "supervised=false 的新建模板也带 OrganizationMagic")
}

// MARK: 2. 保留原有 XML 键

print("\n[2] makeModifiedPlist：已有 XML plist 时保留全部原有键")
do {
    let existing: [String: Any] = [
        "IsSupervised": false,
        "OrganizationName": "原组织",
        "CustomKey": "keep-me",
        "AllowPairing": true,
        "NumberKey": 42,
        "NestedKey": ["a": 1, "b": "x"],
    ]
    let xmlData = try PropertyListSerialization.data(fromPropertyList: existing, format: .xml, options: 0)

    let mod = try Supervisor.makeModifiedPlist(raw: xmlData, supervised: true, orgName: nil)
    check(mod.starts(with: Data("<?xml".utf8)), "仍输出 XML 格式")
    let d = parseDict(mod)
    checkEqual(d["IsSupervised"] as? Bool, true, "IsSupervised 由 false 改为 true")
    checkEqual(d["CustomKey"] as? String, "keep-me", "未知键 CustomKey 被保留")
    checkEqual(d["NumberKey"] as? Int, 42, "数字键 NumberKey 被保留")
    checkEqual((d["NestedKey"] as? [String: Any])?["b"] as? String, "x", "嵌套字典被保留")
    checkEqual(d["OrganizationName"] as? String, "原组织", "未传组织名时保留原有 OrganizationName")
    check(!((d["OrganizationMagic"] as? String) ?? "").isEmpty, "原文件缺少 OrganizationMagic 时自动补齐")

    let modOrg = try Supervisor.makeModifiedPlist(raw: mod, supervised: true, orgName: "新组织")
    checkEqual(parseDict(modOrg)["OrganizationName"] as? String, "新组织", "传入组织名时覆盖 OrganizationName")

    let modOff = try Supervisor.makeModifiedPlist(raw: mod, supervised: false, orgName: nil)
    let off = parseDict(modOff)
    checkEqual(off["IsSupervised"] as? Bool, false, "关闭监管：IsSupervised 改回 false")
    checkEqual(off["CustomKey"] as? String, "keep-me", "关闭后仍保留未知键")
    checkEqual(off["OrganizationName"] as? String, "原组织", "关闭监管时保留原有 OrganizationName")
}

// MARK: 3. 保留 binary 格式

print("\n[3] makeModifiedPlist：已有 binary plist 时保留 binary 格式")
do {
    let existing: [String: Any] = ["IsSupervised": false, "CustomKey": "keep-me", "OrganizationName": "二进制组织"]
    let binData = try PropertyListSerialization.data(fromPropertyList: existing, format: .binary, options: 0)
    check(binData.starts(with: Data("bplist".utf8)), "前置：输入确实为 binary plist")

    let mod = try Supervisor.makeModifiedPlist(raw: binData, supervised: true, orgName: nil)
    check(mod.starts(with: Data("bplist".utf8)), "输出仍为 binary 格式")
    let d = parseDict(mod)
    checkEqual(d["IsSupervised"] as? Bool, true, "binary: IsSupervised = true")
    checkEqual(d["CustomKey"] as? String, "keep-me", "binary: 未知键被保留")
    checkEqual(d["OrganizationName"] as? String, "二进制组织", "binary: 原组织名被保留")
}

// MARK: 4. 非法输入

print("\n[4] makeModifiedPlist：非法输入应抛出中文错误")
do {
    var threw = false
    do {
        _ = try Supervisor.makeModifiedPlist(raw: Data("this is not a plist".utf8), supervised: true, orgName: nil)
    } catch {
        threw = true
        print("     ↳ \(error.localizedDescription)")
    }
    check(threw, "损坏数据抛出错误")

    var threwArray = false
    do {
        let arrData = try PropertyListSerialization.data(fromPropertyList: ["a", "b"], format: .xml, options: 0)
        _ = try Supervisor.makeModifiedPlist(raw: arrData, supervised: true, orgName: nil)
    } catch {
        threwArray = true
        print("     ↳ \(error.localizedDescription)")
    }
    check(threwArray, "数组 plist 抛出错误")
}

// MARK: 5. 设备选择与文本工具

print("\n[5] DeviceConnector.pick / 机型名称 / shellQuote")
do {
    let d1 = MuxDevice(deviceID: 1, udid: "00008120-000A1B2C3D4E5F60", connectionType: "USB")
    let d2 = MuxDevice(deviceID: 2, udid: "11111111-ABCDEF1234567890", connectionType: "Wi-Fi")

    checkEqual(try DeviceConnector.pick([d1, d2], selector: nil).deviceID, 1, "未指定设备时选第 1 台")
    checkEqual(try DeviceConnector.pick([d1, d2], selector: "2").deviceID, 2, "序号 2 选第 2 台")
    checkEqual(try DeviceConnector.pick([d1, d2], selector: d2.udid).deviceID, 2, "完整 UDID 匹配")
    checkEqual(try DeviceConnector.pick([d1, d2], selector: "1234567890").deviceID, 2, "UDID 后缀匹配")

    var threwOutOfRange = false
    do { _ = try DeviceConnector.pick([d1], selector: "3") } catch { threwOutOfRange = true }
    check(threwOutOfRange, "序号越界抛出错误")

    var threwEmpty = false
    do { _ = try DeviceConnector.pick([], selector: nil) } catch { threwEmpty = true }
    check(threwEmpty, "无设备时抛出错误")

    checkEqual(Supervisor.modelNames["iPhone12,8"], "iPhone SE（第二代）", "机型映射：iPhone12,8 → iPhone SE（第二代）")
    let info = DeviceInfo(modelId: "iPhone12,8", modelName: "iPhone SE（第二代）", iosVersion: "13.6", build: "17G68")
    checkEqual(info.summary(), "iPhone SE（第二代）（iPhone12,8） · iOS 13.6（17G68）", "DeviceInfo.summary() 文本")
    checkEqual(Supervisor.shellQuote("a'b c"), "'a'\\''b c'", "shellQuote 转义单引号")
}

// MARK: 6. 本地备份

print("\n[6] saveBackup / listBackups")
do {
    let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("i13sup_test_\(UUID().uuidString.prefix(8))", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let cloud = Data("cloud-original-bytes".utf8)
    let aside = Data("aside-original-bytes".utf8)
    let info = DeviceInfo(modelId: "iPhone12,8", modelName: "iPhone SE（第二代）", iosVersion: "13.6", build: "17G68")
    let udid = "00008120-000A1B2C3D4E5F60"

    let f1 = try Supervisor.saveBackup(root: root, udid: udid, action: "enable", cloudRaw: cloud, setAsideRaw: aside, info: info)
    let f2 = try Supervisor.saveBackup(root: root, udid: udid, action: "enable", cloudRaw: cloud, setAsideRaw: nil, info: nil)
    let f3 = try Supervisor.saveBackup(root: root, udid: udid, action: "disable", cloudRaw: nil, setAsideRaw: nil, info: nil)

    check(f1.path != f2.path && f1.path != f3.path, "同一秒多次备份目录不冲突")
    check(f1.path.contains(udid), "备份路径包含 UDID")
    checkEqual(try Data(contentsOf: f1.appendingPathComponent("CloudConfigurationDetails.plist")), cloud, "备份的 cloud plist 内容一致")
    checkEqual(try Data(contentsOf: f1.appendingPathComponent("CloudConfigurationSetAsideDetails.plist")), aside, "备份的 setaside plist 内容一致")
    check(!FileManager.default.fileExists(atPath: f2.appendingPathComponent("CloudConfigurationSetAsideDetails.plist").path), "setAside 为 nil 时不写该文件")
    check(!FileManager.default.fileExists(atPath: f3.appendingPathComponent("CloudConfigurationDetails.plist").path), "cloud 原本不存在时只写 meta.json")

    let meta1 = (try? JSONSerialization.jsonObject(with: Data(contentsOf: f1.appendingPathComponent("meta.json")))) as? [String: Any]
    checkEqual(meta1?["action"] as? String, "enable", "meta.json action = enable")
    checkEqual(meta1?["ios_version"] as? String, "13.6", "meta.json ios_version = 13.6")
    checkEqual(meta1?["cloud_existed"] as? Bool, true, "meta.json cloud_existed = true")
    checkEqual(meta1?["setaside_existed"] as? Bool, true, "meta.json setaside_existed = true")

    let meta3 = (try? JSONSerialization.jsonObject(with: Data(contentsOf: f3.appendingPathComponent("meta.json")))) as? [String: Any]
    checkEqual(meta3?["cloud_existed"] as? Bool, false, "meta.json cloud_existed = false（原文件不存在）")

    let list = Supervisor.listBackups(root: root)
    checkEqual(list.count, 2, "listBackups 只列出 2 个 CloudConfigurationDetails.plist（忽略只有 meta 的目录）")
    check(Supervisor.listBackups(root: root.appendingPathComponent("not-exist")).isEmpty, "目录不存在时 listBackups 返回空数组")
}

// MARK: 7. usbmuxd 真机枚举

print("\n[7] usbmuxd 实际通信（只读枚举 + 端口探测）")
do {
    let devices = try MuxClient.listDevices()
    print("     ℹ️ 当前检测到 \(devices.count) 台设备：")
    for d in devices { print("        - DeviceID=\(d.deviceID) UDID=\(d.udid) 连接=\(d.linkName)") }
    if devices.isEmpty {
        print("     ⏭ 未连接 USB 设备，跳过 usbmux 枚举 / 端口探测用例")
    } else {
        check(true, "MuxClient.listDevices() 能列出 USB 设备")
        if let first = devices.first {
            let probe = MuxClient.probeDevicePort(deviceID: first.deviceID, port: 22)
            print("     ℹ️ probeDevicePort(DeviceID=\(first.deviceID), 22) -> ok=\(probe.ok)，\(probe.message)")
            check(probe.ok || !probe.message.isEmpty, "probeDevicePort 返回明确结果")

            if let fw = PortForwarder(deviceID: first.deviceID, remotePort: 22) {
                check(fw.localPort > 1024, "PortForwarder 在 127.0.0.1 随机高位端口监听（\(fw.localPort)）")
                fw.close()
                check(true, "PortForwarder.close() 正常返回")
            } else {
                check(false, "PortForwarder 初始化失败")
            }
        }
    }
} catch {
    check(false, "usbmux 通信异常：\(error.localizedDescription)")
}

// MARK: 8. 错误提示文案

print("\n[8] SSH 错误提示文案")
check(SSHController.portHint.contains("OpenSSH"), "portHint 提到 OpenSSH")
check(SSHController.authHint.contains("alpine"), "authHint 提到默认密码 alpine")
check(SSHController.timeoutHint.contains("超时"), "timeoutHint 为中文超时说明")

// MARK: 9. 延迟升级（DelayOTA）

print("\n[9] DelayOTA：目录解析 / 描述文件生成 / 下载保存")
do {
    let fixtures = ProcessInfo.processInfo.environment["I13SUP_FIXTURES"] ?? "tests/fixtures"
    let catalogURL = URL(fileURLWithPath: fixtures).appendingPathComponent("minified-v3.json")
    let templateURL = URL(fileURLWithPath: fixtures).appendingPathComponent("template.mobileconfig")

    if let catalogData = try? Data(contentsOf: catalogURL), let templateData = try? Data(contentsOf: templateURL) {
        // 非法数据
        var threwJSON = false
        do { _ = try DelayOTA.parseCatalog(Data("not json".utf8)) } catch { threwJSON = true }
        check(threwJSON, "非法 JSON 抛出错误")
        var threwEmptyJSON = false
        do { _ = try DelayOTA.parseCatalog(Data("{}".utf8)) } catch { threwEmptyJSON = true }
        check(threwEmptyJSON, "空 JSON 对象抛出错误")

        let catalog = try DelayOTA.parseCatalog(catalogData)
        checkEqual(catalog.sections.count, 15, "解析出 15 个分组")
        checkEqual(catalog.sections.first?.title, "iOS (devices supporting iOS 27)", "iOS 主分组排在最前")
        checkEqual(catalog.sections.last?.title, "macOS", "macOS 分组排在最后")
        check(catalog.updated != nil, "解析出数据更新时间 _date")
        checkEqual(catalog.all.count, 64, "共 64 个版本条目")
        checkEqual(catalog.downloadable.count, 43, "其中 43 个可下载描述文件")

        if let v = catalog.all.first(where: { $0.name == "iOS 18.7.12 (22H390)" }) {
            check(v.downloadable, "iOS 18.7.12 可下载")
            checkEqual(v.delay, 53, "延迟 53 天")
            checkEqual(v.version, "18.7.12", "解析版本号")
            checkEqual(v.build, "22H390", "解析编译号")
            checkEqual(v.platformName, "iOS", "解析平台名")
            check(!v.alternate, "非备用方案")
            check(v.expiry != nil, "解析失效时间")
            checkEqual(v.fileName, "DelayOTA_iOS_18.7.12_22H390_delay53d.mobileconfig", "文件名 DelayOTA_iOS_18.7.12_22H390_delay53d.mobileconfig")
            check(v.matches("18.7.12") && v.matches("22h390") && v.matches("18.7.12 (22H390)") && v.matches("iOS 18.7.12"), "matches 支持版本号/编译号/名称片段")
            check(!v.matches("17.0") && !v.matches(""), "matches 不误匹配")
        } else {
            check(false, "未找到 iOS 18.7.12 (22H390)")
        }

        if let latest = catalog.all.first(where: { $0.name == "iOS 18.7.13 (22H401)" }) {
            check(latest.latest && !latest.downloadable, "最新版标记 latest 且不可下载")
            check(latest.statusText().contains("最新"), "最新版状态文案")
            checkEqual(latest.expiryText(), "当前最新，无需描述文件", "最新版有效期文案")
        } else {
            check(false, "未找到 iOS 18.7.13 (22H401)")
        }

        if let alt = catalog.all.first(where: { $0.name == "iOS 26.7.3 (23H131)" }) {
            check(alt.alternate && !alt.mdmAvailable && alt.downloadable, "备用方案：alternate=true、mdmAvailable=false、仍可下载")
            check(alt.statusText().contains("14.5"), "备用方案状态文案提示需 iOS 14.5+")
            checkEqual(alt.fileName, "DelayOTA_iOS_26.7.3_23H131_delay53d_alternate.mobileconfig", "备用条目文件名带 _alternate")
            if let twin = catalog.primaryTwin(of: alt) {
                checkEqual(twin.name, "iOS 27.2.1 (24B156)", "26.7.3 的同延迟主分支是 27.2.1")
                checkEqual(twin.delay, alt.delay, "备用条目与主分支延迟天数相同")
                checkEqual(twin.expiry, alt.expiry, "备用条目与主分支失效时间相同")
            } else {
                check(false, "26.7.3 应能找到同延迟主分支")
            }
        } else {
            check(false, "未找到 iOS 26.7.3 (23H131)")
        }

        // 备用（Alternate）与同延迟主分支成对：26.7.1 ↔ 27.0.1、26.7.2 ↔ 27.2
        for (altName, twinName) in [("iOS 26.7.1 (23H30)", "iOS 27.0.1 (24A446)"),
                                    ("iOS 26.7.2 (23H128)", "iOS 27.2 (24B119)")] {
            if let a = catalog.all.first(where: { $0.name == altName }), let t = catalog.all.first(where: { $0.name == twinName }) {
                check(a.alternate && !t.alternate, "\(altName) 是备用、\(twinName) 是主分支")
                checkEqual(catalog.primaryTwin(of: a)?.name, twinName, "\(altName) 的同延迟主分支是 \(twinName)")
                if let note = catalog.alternateNote(for: a) {
                    check(note.contains(twinName) && note.contains("14.5"), "alternateNote 说明同延迟主分支与 iOS 14.5+ 限制")
                } else {
                    check(false, "\(altName) 应有备用说明")
                }
                let altProfile = try DelayOTA.buildProfile(template: templateData, delay: a.delay)
                let twinProfile = try DelayOTA.buildProfile(template: templateData, delay: t.delay)
                checkEqual(altProfile, twinProfile, "\(altName) 与 \(twinName) 生成的描述文件字节完全相同（只有 delay 值）")
            } else {
                check(false, "未找到备用/主分支配对：\(altName) / \(twinName)")
            }
        }
        if let v = catalog.all.first(where: { $0.name == "iOS 18.7.12 (22H390)" }) {
            check(catalog.primaryTwin(of: v) == nil, "非备用条目没有同延迟主分支配对")
            check(catalog.alternateNote(for: v) == nil, "非备用条目没有备用说明文案")
        }

        if let mac = catalog.all.first(where: { $0.name == "macOS Sequoia 15.8.4 (24H326)" }) {
            checkEqual(mac.platformName, "macOS Sequoia", "macOS 平台名解析")
            checkEqual(mac.version, "15.8.4", "macOS 版本号")
            checkEqual(mac.build, "24H326", "macOS 编译号")
            checkEqual(mac.fileName, "DelayOTA_macOS_Sequoia_15.8.4_24H326_delay18d.mobileconfig", "macOS 文件名")
        } else {
            check(false, "未找到 macOS Sequoia 15.8.4 (24H326)")
        }

        // expiryText 的剩余天数（与测试里用同样的日期算法，避免时区差异）
        let now = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 12))!
        if let v = catalog.all.first(where: { $0.name == "iOS 18.7.12 (22H390)" }), let expiry = v.expiry {
            let expected = Calendar.current.dateComponents([.day],
                                                           from: Calendar.current.startOfDay(for: now),
                                                           to: Calendar.current.startOfDay(for: expiry)).day ?? 0
            let text = v.expiryText(now: now)
            check(text.contains("2027-03-21"), "有效期文本包含 2027-03-21")
            check(text.contains("剩 \(expected) 天"), "剩余天数计算正确（剩 \(expected) 天）")
        }

        // 模板 -> 描述文件
        let profile = try DelayOTA.buildProfile(template: templateData, delay: 53)
        let pstr = String(decoding: profile, as: UTF8.self)
        check(!pstr.contains("{DELAYPERIOD}"), "模板占位符已全部替换")
        check(pstr.contains("OTA Delay - 53 Days"), "PayloadDisplayName 含“OTA Delay - 53 Days”")
        let pdict = parseDict(profile)
        checkEqual(pdict["PayloadType"] as? String, "Configuration", "PayloadType = Configuration")
        checkEqual(pdict["PayloadOrganization"] as? String, "Dhinak G", "PayloadOrganization = Dhinak G")
        if let contents = pdict["PayloadContent"] as? [[String: Any]], let first = contents.first {
            checkEqual((first["enforcedSoftwareUpdateDelay"] as? NSNumber)?.intValue, 53, "enforcedSoftwareUpdateDelay = 53")
            checkEqual((first["forceDelayedSoftwareUpdates"] as? NSNumber)?.boolValue, true, "forceDelayedSoftwareUpdates = true")
        } else {
            check(false, "PayloadContent 缺失")
        }

        // 非法延迟 / 非法模板
        var threwZero = false
        do { _ = try DelayOTA.buildProfile(template: templateData, delay: 0) } catch { threwZero = true }
        check(threwZero, "delay=0 抛出错误")
        var threwHigh = false
        do { _ = try DelayOTA.buildProfile(template: templateData, delay: 91) } catch { threwHigh = true }
        check(threwHigh, "delay=91 抛出错误")
        var threwBadTemplate = false
        do { _ = try DelayOTA.buildProfile(template: Data("<plist><dict></dict></plist>".utf8), delay: 30) } catch { threwBadTemplate = true }
        check(threwBadTemplate, "缺少占位符的模板抛出错误")

        // 保存到临时目录
        let tmpDir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("i13sup_delayota_\(UUID().uuidString.prefix(8))", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        if let v = catalog.all.first(where: { $0.name == "iOS 18.7.12 (22H390)" }) {
            let saved = try DelayOTA.downloadProfile(for: v, template: templateData, directory: tmpDir)
            checkEqual(saved.lastPathComponent, v.fileName, "保存文件名与 fileName 一致")
            let savedData = try Data(contentsOf: saved)
            checkEqual(savedData, profile, "保存内容与 buildProfile 输出一致")
            check(savedData.starts(with: Data("<?xml".utf8)), "保存的文件是 XML plist（.mobileconfig）")
            checkEqual(parseDict(savedData)["PayloadDisplayName"] as? String, "OTA Delay - 53 Days", "保存文件回读 PayloadDisplayName 正确")
        }

        // 备用条目的下载文件名
        if let alt = catalog.all.first(where: { $0.name == "iOS 26.7.1 (23H30)" }) {
            let savedAlt = try DelayOTA.downloadProfile(for: alt, template: templateData, directory: tmpDir)
            checkEqual(savedAlt.lastPathComponent, "DelayOTA_iOS_26.7.1_23H30_delay90d_alternate.mobileconfig", "备用条目保存文件名带 _alternate")
            let savedAltData = try Data(contentsOf: savedAlt)
            let twin90 = try DelayOTA.buildProfile(template: templateData, delay: 90)
            checkEqual(savedAltData, twin90, "26.7.1 保存内容与延迟 90 天描述文件一致（与 27.0.1 相同）")
        }

        // 最新版不提供下载
        if let latest = catalog.all.first(where: { $0.name == "iOS 18.7.13 (22H401)" }) {
            var threwLatest = false
            do {
                _ = try DelayOTA.downloadProfile(for: latest, template: templateData, directory: tmpDir)
            } catch {
                threwLatest = true
                print("     ↳ \(error.localizedDescription)")
            }
            check(threwLatest, "下载最新版抛出友好错误")
        }
    } else {
        check(false, "无法读取夹具文件（\(fixtures)）")
    }
} catch {
    check(false, "DelayOTA 测试异常：\(error.localizedDescription)")
}

// MARK: Cowabunga Lite 移植：免越狱开启监管

print("\n[Cowabunga Lite 移植] 署名与版本门禁")
do {
    checkEqual(Cowabunga.projectName, "Cowabunga Lite", "转载项目名称为 Cowabunga Lite")
    checkEqual(Cowabunga.authorName, "leminlimez", "转载作者为 leminlimez")
    checkEqual(Cowabunga.projectVersion, "v2.1.2", "转载版本为 v2.1.2")
    checkEqual(Cowabunga.licenseName, "GPL-3.0", "许可证为 GPL-3.0")
    check(Cowabunga.projectURL == "https://github.com/leminlimez/CowabungaLite", "项目地址指向 leminlimez/CowabungaLite")
    check(Cowabunga.creditShort.contains("Cowabunga Lite") && Cowabunga.creditShort.contains("leminlimez")
          && Cowabunga.creditShort.contains("GPL-3.0") && Cowabunga.creditShort.contains(Cowabunga.projectURL),
          "creditShort 包含项目名 / 作者 / 许可证 / 地址")
    check(Cowabunga.creditLong.contains("Cowabunga Lite") && Cowabunga.creditLong.contains("CreateBackup.sh")
          && Cowabunga.creditLong.contains("idevicebackup2") && Cowabunga.creditLong.contains("GPL-3.0"),
          "creditLong 包含项目名与转载的代码 / 二进制说明")
    checkEqual(Cowabunga.minSupportedMajor, 15, "最低支持主版本 = 15")
    checkEqual(Cowabunga.maxSupportedMajor, 17, "最高支持主版本 = 17（按需求把最高设置为 iOS 17）")

    checkEqual(Cowabunga.support(for: "15.0"), .supported, "iOS 15.0 支持")
    checkEqual(Cowabunga.support(for: "15.8.3"), .supported, "iOS 15.8.3 支持")
    checkEqual(Cowabunga.support(for: "16.7.10"), .supported, "iOS 16.7.10 支持")
    checkEqual(Cowabunga.support(for: "17.0"), .supported, "iOS 17.0 支持")
    checkEqual(Cowabunga.support(for: "17.6"), .supported, "iOS 17.6 支持（作者 lastTestedVersion）")
    checkEqual(Cowabunga.support(for: "17.7.2"), .supported, "iOS 17.7.2 支持（仍在 iOS 17 内）")
    checkEqual(Cowabunga.support(for: "13.6"), .tooOld, "iOS 13.6 不支持（< 15）")
    checkEqual(Cowabunga.support(for: "14.8.1"), .tooOld, "iOS 14.8.1 不支持（< 15）")
    checkEqual(Cowabunga.support(for: "18.0"), .tooNew, "iOS 18.0 拒绝（> 17）")
    checkEqual(Cowabunga.support(for: "18.7.12"), .tooNew, "iOS 18.7.12 拒绝（> 17）")
    checkEqual(Cowabunga.support(for: "26.1"), .tooNew, "iOS 26.1 拒绝（> 17）")
    checkEqual(Cowabunga.support(for: "27.0.1"), .tooNew, "iOS 27.0.1 拒绝（> 17）")
    checkEqual(Cowabunga.support(for: "abc"), .invalid, "非法版本号 → invalid")
    checkEqual(Cowabunga.support(for: ""), .invalid, "空版本号 → invalid")
    check(Cowabunga.support(for: "18.0").describe(version: "18.0").contains("iOS 17"), "拒绝说明写明最高 iOS 17")
    check(Cowabunga.support(for: "13.6").describe(version: "13.6").contains("iOS 13"), "拒绝说明提示 iOS 13 用越狱方式")

    checkEqual(Cowabunga.skipSetupScreens.count, 42, "SkipSetup 跳过项共 42 项（与 Cowabunga Lite 一致）")
    checkEqual(Cowabunga.skipSetupScreens.first, "WiFi", "SkipSetup 第一项为 WiFi")
    checkEqual(Cowabunga.skipSetupScreens.last, "UpdateCompleted", "SkipSetup 最后一项为 UpdateCompleted")
    checkEqual(Set(Cowabunga.skipSetupScreens).count, 42, "SkipSetup 42 项无重复")
    for key in ["AppStore", "Siri", "Passcode", "AppleID", "RestoreCompleted", "Welcome", "ActionButton"] {
        check(Cowabunga.skipSetupScreens.contains(key), "SkipSetup 包含 \(key)")
    }
    check(Cowabunga.cloudConfigurationRelativePath.hasSuffix("CloudConfigurationDetails.plist"), "CloudConfigurationDetails 相对路径正确")
    checkEqual(Cowabunga.purpleBuddyRelativePath, "ManagedPreferencesDomain/mobile/com.apple.purplebuddy.plist", "purplebuddy 相对路径与 Cowabunga Lite 一致")
}

print("\n[Cowabunga Lite 移植] prepareWorkspace 生成两个 plist")
do {
    let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("i13sup_cow_\(UUID().uuidString.prefix(8))", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }

    // 开启监管 + 默认开启 SkipSetup
    let ws1 = root.appendingPathComponent("ws1", isDirectory: true)
    try Cowabunga.prepareWorkspace(at: ws1, settings: SupervisionSettings(supervised: true, organizationName: "测试企业"))
    let cloud1 = ws1.appendingPathComponent("EnabledTweaks").appendingPathComponent(Cowabunga.cloudConfigurationRelativePath)
    let buddy1 = ws1.appendingPathComponent("EnabledTweaks").appendingPathComponent(Cowabunga.purpleBuddyRelativePath)
    check(FileManager.default.fileExists(atPath: cloud1.path), "生成 EnabledTweaks/ConfigProfileDomain/Library/ConfigurationProfiles/CloudConfigurationDetails.plist")
    check(FileManager.default.fileExists(atPath: buddy1.path), "生成 EnabledTweaks/ManagedPreferencesDomain/mobile/com.apple.purplebuddy.plist")
    let c1 = parseDict((try? Data(contentsOf: cloud1)) ?? Data())
    checkEqual(c1["IsSupervised"] as? Bool, true, "IsSupervised = true")
    checkEqual(c1["OrganizationName"] as? String, "测试企业", "OrganizationName = 测试企业")
    checkEqual(c1["CloudConfigurationUIComplete"] as? Bool, true, "CloudConfigurationUIComplete = true")
    checkEqual((c1["SkipSetup"] as? [String]) ?? [], Cowabunga.skipSetupScreens, "SkipSetup 与 42 项列表一致")
    let b1 = parseDict((try? Data(contentsOf: buddy1)) ?? Data())
    checkEqual(b1["SetupDone"] as? Bool, true, "purplebuddy SetupDone = true")
    checkEqual(b1["SetupFinishedAllSteps"] as? Bool, true, "purplebuddy SetupFinishedAllSteps = true")
    checkEqual(b1["UserChoseLanguage"] as? Bool, true, "purplebuddy UserChoseLanguage = true")
    checkEqual(b1.count, 3, "purplebuddy 只有 3 个键（与 Cowabunga Lite 一致）")
    check(c1.count == 4, "CloudConfigurationDetails 只有 4 个键（SkipSetup / UIComplete / IsSupervised / OrganizationName）")

    // 关闭监管
    let ws2 = root.appendingPathComponent("ws2", isDirectory: true)
    try Cowabunga.prepareWorkspace(at: ws2, settings: SupervisionSettings(supervised: false, organizationName: ""))
    let c2 = parseDict((try? Data(contentsOf: ws2.appendingPathComponent("EnabledTweaks").appendingPathComponent(Cowabunga.cloudConfigurationRelativePath))) ?? Data())
    checkEqual(c2["IsSupervised"] as? Bool, false, "关闭监管：IsSupervised = false")
    checkEqual(c2["OrganizationName"] as? String, "", "关闭监管：OrganizationName 为空")
    checkEqual((c2["SkipSetup"] as? [String])?.count, 42, "关闭监管：SkipSetup 仍为 42 项")

    // skipSetup = false
    let ws3 = root.appendingPathComponent("ws3", isDirectory: true)
    try Cowabunga.prepareWorkspace(at: ws3, settings: SupervisionSettings(supervised: true, organizationName: "X", skipSetup: false))
    let c3 = parseDict((try? Data(contentsOf: ws3.appendingPathComponent("EnabledTweaks").appendingPathComponent(Cowabunga.cloudConfigurationRelativePath))) ?? Data())
    let b3 = parseDict((try? Data(contentsOf: ws3.appendingPathComponent("EnabledTweaks").appendingPathComponent(Cowabunga.purpleBuddyRelativePath))) ?? Data())
    checkEqual((c3["SkipSetup"] as? [String])?.isEmpty, true, "skipSetup=false：SkipSetup 为空数组")
    checkEqual(c3["CloudConfigurationUIComplete"] as? Bool, false, "skipSetup=false：CloudConfigurationUIComplete = false")
    check(b3.isEmpty, "skipSetup=false：purplebuddy 为空字典")

    // 重复调用会清掉旧的 EnabledTweaks
    let stray = ws1.appendingPathComponent("EnabledTweaks/stray.txt")
    try Data("x".utf8).write(to: stray)
    try Cowabunga.prepareWorkspace(at: ws1, settings: SupervisionSettings(supervised: true, organizationName: "测试企业"))
    check(!FileManager.default.fileExists(atPath: stray.path), "重新 prepare 会清空旧 EnabledTweaks")
}

print("\n[Cowabunga Lite 移植] CreateBackup.sh 生成 Manifest.mbdb 部分备份")
do {
    check(Cowabunga.createBackupScriptURL() != nil, "能找到 CreateBackup.sh（I13SUP_COWABUNGA_DIR）")
    check(Cowabunga.toolURL("ideviceinfo") != nil, "能找到 ideviceinfo（I13SUP_COWABUNGA_BIN）")
    check(Cowabunga.toolURL("idevicebackup2") != nil, "能找到 idevicebackup2（I13SUP_COWABUNGA_BIN）")

    let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("i13sup_cowbkp_\(UUID().uuidString.prefix(8))", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try Cowabunga.prepareWorkspace(at: root, settings: SupervisionSettings(supervised: true, organizationName: "测试企业"))
    let backup = try Cowabunga.generateBackup(workspace: root)
    check(FileManager.default.fileExists(atPath: backup.appendingPathComponent("Manifest.mbdb").path), "生成 Backup/Manifest.mbdb")
    check(FileManager.default.fileExists(atPath: backup.appendingPathComponent("Info.plist").path), "生成 Backup/Info.plist")
    check(FileManager.default.fileExists(atPath: backup.appendingPathComponent("Status.plist").path), "生成 Backup/Status.plist")
    check(FileManager.default.fileExists(atPath: backup.appendingPathComponent("Manifest.plist").path), "生成 Backup/Manifest.plist")

    let entries = (try? FileManager.default.contentsOfDirectory(atPath: backup.path)) ?? []
    let dataFiles = entries.filter { $0 != "Manifest.mbdb" && $0 != "Info.plist" && $0 != "Status.plist" && $0 != "Manifest.plist" }
    checkEqual(dataFiles.count, 2, "Backup 里有两个 sha1 命名的数据文件（两个 plist）")
    check(dataFiles.allSatisfy { $0.count == 40 && $0.allSatisfy { "0123456789abcdef".contains($0) } }, "数据文件名为 40 位十六进制 sha1")
    check((try? Data(contentsOf: backup.appendingPathComponent("Manifest.mbdb")))?.starts(with: Data("mbdb".utf8)) == true, "Manifest.mbdb 以 mbdb 开头")
    let mbdb = (try? Data(contentsOf: backup.appendingPathComponent("Manifest.mbdb"))).flatMap { String(data: $0, encoding: .isoLatin1) } ?? ""
    check(mbdb.contains("SysSharedContainerDomain-systemgroup.com.apple.configurationprofiles"), "Manifest 使用 ConfigProfileDomain 映射域 SysSharedContainerDomain-systemgroup.com.apple.configurationprofiles")
    check(mbdb.contains("ManagedPreferencesDomain"), "Manifest 包含 ManagedPreferencesDomain")
    check(mbdb.contains("Library/ConfigurationProfiles/CloudConfigurationDetails.plist"), "Manifest 包含 CloudConfigurationDetails.plist 路径")
    check(mbdb.contains("mobile/com.apple.purplebuddy.plist"), "Manifest 包含 com.apple.purplebuddy.plist 路径")

    let info = parseDict((try? Data(contentsOf: backup.appendingPathComponent("Info.plist"))) ?? Data())
    check(info.isEmpty, "Info.plist 为空字典")
    let status = parseDict((try? Data(contentsOf: backup.appendingPathComponent("Status.plist"))) ?? Data())
    checkEqual(status["BackupState"] as? String, "new", "Status.plist BackupState = new")
    checkEqual(status["SnapshotState"] as? String, "finished", "Status.plist SnapshotState = finished")
    checkEqual(status["IsFullBackup"] as? Bool, false, "Status.plist IsFullBackup = false")
    checkEqual(status["Version"] as? String, "2.4", "Status.plist Version = 2.4")
    let manifest = parseDict((try? Data(contentsOf: backup.appendingPathComponent("Manifest.plist"))) ?? Data())
    checkEqual(manifest["Version"] as? String, "9.1", "Manifest.plist Version = 9.1")
    check((manifest["BackupKeyBag"] as? Data)?.isEmpty == false, "Manifest.plist 带 BackupKeyBag")
    check(manifest["Lockdown"] is [String: Any], "Manifest.plist Lockdown 为空字典")
    checkEqual(manifest["SystemDomainsVersion"] as? String, "20.0", "Manifest.plist SystemDomainsVersion = 20.0")

    // 数据文件内容 = 对应 EnabledTweaks plist
    let cloud = try Data(contentsOf: root.appendingPathComponent("EnabledTweaks").appendingPathComponent(Cowabunga.cloudConfigurationRelativePath))
    let buddy = try Data(contentsOf: root.appendingPathComponent("EnabledTweaks").appendingPathComponent(Cowabunga.purpleBuddyRelativePath))
    let saved = dataFiles.compactMap { try? Data(contentsOf: backup.appendingPathComponent($0)) }
    check(saved.contains(cloud), "一个数据文件内容等于 CloudConfigurationDetails.plist")
    check(saved.contains(buddy), "一个数据文件内容等于 com.apple.purplebuddy.plist")

    // 重新生成：数据文件名稳定（sha1 决定），Manifest.mbdb 每行记录数一致
    let backup2 = try Cowabunga.generateBackup(workspace: root)
    let entries2 = (try? FileManager.default.contentsOfDirectory(atPath: backup2.path)) ?? []
    checkEqual(Set(entries2), Set(entries), "重新生成备份文件名一致（脚本先 rm -rf 输出目录，不会累积）")
    let dataFiles2 = entries2.filter { $0 != "Manifest.mbdb" && $0 != "Info.plist" && $0 != "Status.plist" && $0 != "Manifest.plist" }
    checkEqual(entries2.count, 6, "重新生成后目录共 6 个文件（4 个元数据 + 2 个 sha1 数据文件）")
    checkEqual(dataFiles2.count, 2, "重新生成后仍然只有 2 个数据文件")
}

print("\n[Cowabunga Lite 移植] apply 完整流程（注入设备信息，仅演练不写设备）")
do {
    let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("i13sup_cowapply_\(UUID().uuidString.prefix(8))", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }

    // iOS 17.6：支持，prepareOnly 只生成工作区
    let info17 = CowabungaDeviceInfo(udid: "TEST-UDID-17", name: "Test iPhone", productType: "iPhone14,2", version: "17.6")
    var logs: [String] = []
    let result = try Cowabunga.apply(udid: info17.udid, supervised: true, organizationName: "测试组织", backupRoot: root, prepareOnly: true, deviceInfo: info17, log: { logs.append($0) })
    check(!result.restored, "prepareOnly=true 不执行 restore")
    check(result.settings == SupervisionSettings(supervised: true, organizationName: "测试组织", skipSetup: true), "settings 与传入一致")
    check(result.workspace.lastPathComponent.hasSuffix("_cowabunga-enable"), "工作区目录名以 _cowabunga-enable 结尾")
    check(result.workspace.path.hasPrefix(root.path), "工作区位于传入的 backupRoot 下")
    check(FileManager.default.fileExists(atPath: result.workspace.appendingPathComponent("Backup/Manifest.mbdb").path), "工作区已生成 Backup/Manifest.mbdb")
    check(logs.contains(where: { $0.contains("Cowabunga Lite") && $0.contains("leminlimez") }), "日志包含转载署名")
    check(logs.contains(where: { $0.contains("iOS 17.6") && $0.contains("支持") }), "日志写明 iOS 17.6 在支持范围")
    let metaURL = result.workspace.appendingPathComponent("meta.json")
    if let metaData = try? Data(contentsOf: metaURL), let meta = try? JSONSerialization.jsonObject(with: metaData) as? [String: Any] {
        checkEqual(meta["action"] as? String, "cowabunga-enable", "meta.json action = cowabunga-enable")
        checkEqual(meta["supervised"] as? Bool, true, "meta.json supervised = true")
        checkEqual(meta["ios_version"] as? String, "17.6", "meta.json ios_version = 17.6")
        checkEqual(meta["prepare_only"] as? Bool, true, "meta.json prepare_only = true")
        checkEqual(meta["restored"] as? Bool, false, "meta.json restored = false")
        check(((meta["credit"] as? String) ?? "").contains("Cowabunga Lite"), "meta.json 记录转载署名")
    } else {
        check(false, "meta.json 存在且可解析")
    }

    // iOS 16.5 关闭监管（演练）
    let info16 = CowabungaDeviceInfo(udid: "TEST-UDID-16", name: "Test iPhone", productType: "iPhone12,1", version: "16.5")
    let dis = try Cowabunga.apply(udid: info16.udid, supervised: false, organizationName: "", backupRoot: root, prepareOnly: true, deviceInfo: info16)
    check(dis.workspace.lastPathComponent.hasSuffix("_cowabunga-disable"), "关闭监管工作区以 _cowabunga-disable 结尾")
    let disCloud = dis.workspace.appendingPathComponent("EnabledTweaks").appendingPathComponent(Cowabunga.cloudConfigurationRelativePath)
    checkEqual(parseDict((try? Data(contentsOf: disCloud)) ?? Data())["IsSupervised"] as? Bool, false, "关闭监管生成的 plist IsSupervised = false")

    // 门禁：iOS 18 / 26 拒绝
    for bad in ["18.0", "18.7.12", "26.1", "27.0.1"] {
        let fake = CowabungaDeviceInfo(udid: "TEST-UDID-BAD", name: "Bad", productType: "iPhone17,1", version: bad)
        var threw = false
        var message = ""
        do {
            _ = try Cowabunga.apply(udid: fake.udid, supervised: true, organizationName: "x", backupRoot: root, prepareOnly: true, deviceInfo: fake)
        } catch {
            threw = true
            message = error.localizedDescription
        }
        check(threw, "iOS \(bad) 被拒绝")
        check(message.contains("iOS 17") && message.contains(bad), "iOS \(bad) 的拒绝信息写明最高 iOS 17")
        let dir = root.appendingPathComponent(fake.udid, isDirectory: true)
        check(!FileManager.default.fileExists(atPath: dir.path), "iOS \(bad) 被拒绝时不会创建工作区")
    }
    // 门禁：低于 15 拒绝
    for old in ["13.6", "14.8.1"] {
        let fake = CowabungaDeviceInfo(udid: "TEST-UDID-OLD", name: "Old", productType: "iPhone12,8", version: old)
        var message = ""
        do {
            _ = try Cowabunga.apply(udid: fake.udid, supervised: true, organizationName: "x", backupRoot: root, prepareOnly: true, deviceInfo: fake)
        } catch {
            message = error.localizedDescription
        }
        check(!message.isEmpty && message.contains("iOS 15.0"), "iOS \(old) 被拒绝并提示最低 iOS 15.0")
    }
}

print("\n[Cowabunga Lite 移植] 真机读取（若已连接设备）")
do {
    let devices = (try? MuxClient.listDevices()) ?? []
    if let device = devices.first {
        do {
            let info = try Cowabunga.queryDevice(udid: device.udid)
            print("     ↳ 真机：\(info.summary())")
            check(!info.version.isEmpty, "ideviceinfo 读到系统版本 \(info.version)")
            check(!info.productType.isEmpty, "ideviceinfo 读到机型 \(info.productType)")
            checkEqual(info.support, Cowabunga.support(for: info.version), "queryDevice.support 与版本号判定一致")
            checkEqual(info.udid, device.udid, "queryDevice 保留传入 UDID")
            var threwUnsupported = false
            if !info.supported {
                do {
                    _ = try Cowabunga.apply(udid: info.udid, supervised: true, organizationName: "测试", prepareOnly: true)
                } catch {
                    threwUnsupported = true
                    print("     ↳ 真机门禁：\(error.localizedDescription)")
                }
                check(threwUnsupported, "真机 iOS \(info.version) 不在 15–17 范围，apply 在写入前被拒绝")
            } else {
                print("     ↳ 真机在支持范围内：本测试只做只读检测，不执行写入")
            }
        } catch {
            check(false, "queryDevice 真机读取失败：\(error.localizedDescription)")
        }
    } else {
        print("  ⏭ 未连接设备，跳过 ideviceinfo 真机读取")
    }
}

// MARK: 汇总

print("\n========================================")
print("测试完成：通过 \(passed) 项，失败 \(failed) 项")
print("========================================")
exit(failed == 0 ? 0 : 1)
